// CI only. Use the same exact API contracts in disconnected SQL and in
// the real local Supabase runtime with original authenticated user JWTs.
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {parsePedPage,parsePedDetail,parsePedAppreciationPage,parsePedRevision,attachPedRevision} from "../../src/features/official-documents/lib/r25PedagogicalModel.ts";
const spec={"list":{"sig":"uuid,uuid,integer","params":["p_school","p_after","p_limit"]},"read":{"sig":"uuid,uuid","params":["p_school","p_scope"]},"identity_write":{"sig":"uuid,uuid,uuid,jsonb,text,text","params":["p_school","p_scope","p_expected","p_data","p_photo_action","p_photo_base64"]},"subject_write":{"sig":"uuid,uuid,uuid,text,text,uuid","params":["p_school","p_scope","p_subject","p_action","p_digest","p_previous"]},"council_write":{"sig":"uuid,uuid,text,uuid,text,jsonb,text","params":["p_school","p_scope","p_action","p_expected_event","p_expected_digest","p_decision","p_reason"]},"submit":{"sig":"uuid,uuid,text,text,boolean","params":["p_school","p_scope","p_key","p_expected_digest","p_ack_unknown"]},"approve":{"sig":"uuid,uuid,uuid,integer,text,text","params":["p_school","p_scope","p_case","p_version","p_key","p_expected_digest"]}},prefix="schoolnet_bulletin_r25_pedagogical_",priv="schoolnet_private.r25_api_pedagogical_";
spec.appreciation_read={sig:"uuid,uuid,uuid,uuid",params:["p_school","p_scope","p_subject","p_before"]};
spec.appreciation_write={sig:"uuid,uuid,uuid,uuid,text",params:["p_school","p_scope","p_subject","p_expected","p_body"]};
spec.revision_read={sig:"uuid,uuid,integer",params:["p_school","p_scope","p_revision"]};
spec.revision_decide={sig:"uuid,uuid,uuid,integer,text,text,text,text",params:["p_school","p_scope","p_case","p_version","p_digest","p_action","p_key","p_reason"]};
spec.revision_submit={sig:"uuid,uuid,uuid,integer,text,text,text,boolean",params:["p_school","p_scope","p_case","p_version","p_previous_digest","p_live_digest","p_key","p_ack_unknown"]};
spec.revision_approve={sig:"uuid,uuid,uuid,integer,integer,text,text",params:["p_school","p_scope","p_case","p_revision","p_version","p_key","p_expected_digest"]};
const funcs=Object.entries(spec).flatMap(([name,v])=>["public."+prefix+name+"("+v.sig+")",priv+name+"("+v.sig+")"]);
const grant=funcs.map(f=>"GRANT EXECUTE ON FUNCTION "+f+" TO authenticated;").join(" "),revoke=funcs.map(f=>"REVOKE EXECUTE ON FUNCTION "+f+" FROM authenticated;").join(" ");
function assertClosed(exec){
 assert.equal(exec("SELECT count(*) FROM unnest(ARRAY['anon','authenticated','service_role']) r CROSS JOIN unnest(ARRAY["+funcs.map(f=>"'"+f+"'").join(",")+"]) f WHERE has_function_privilege(r,to_regprocedure(f),'EXECUTE')"),"0");
}
const denial=r=>assert.ok([400,401,403,404,409,422].includes(r.status),"Unexpected HTTP "+r.status+" "+String(r.data?.code??""));
export async function openPedagogicalRecipe({exec,claims,lit,q,school,registered,qa=null}){
 exec(readFileSync("supabase/proposals/r25f2a_pedagogical_api_CANDIDATE_ONLY.sql","utf8"));
 exec(readFileSync("supabase/proposals/r25f2b2_appreciations_CANDIDATE_ONLY.sql","utf8"));
 exec(readFileSync("supabase/proposals/r25f2c1_revision_submission_CANDIDATE_ONLY.sql","utf8"));
 exec(readFileSync("supabase/proposals/r25f2c2a_revision_approval_CANDIDATE_ONLY.sql","utf8"));
 exec(readFileSync("supabase/proposals/r25f2c2b_revision_ui_CANDIDATE_ONLY.sql","utf8"));
 assertClosed(exec);
 assert.equal(exec("SELECT count(*) FROM unnest(ARRAY["+funcs.map(f=>"'"+f+"'").join(",")+"]) f JOIN pg_proc p ON p.oid=to_regprocedure(f) JOIN pg_namespace s ON s.oid=p.pronamespace WHERE (s.nspname='public' AND p.prosecdef) OR (s.nspname='schoolnet_private' AND (NOT p.prosecdef OR NOT 'search_path=pg_catalog'=ANY(p.proconfig)))"),"0");
 const core={p_school:school.slice(1,-1),p_scope:registered},list={p_school:core.p_school,p_after:null,p_limit:50};
 const value=v=>v===null?"NULL":typeof v==="number"||typeof v==="boolean"?String(v):typeof v==="object"?lit(JSON.stringify(v))+"::jsonb":lit(v);
 const statement=(name,args)=>"SELECT public."+prefix+name+"("+spec[name].params.map(k=>{assert.ok(Object.hasOwn(args,k),k);return value(args[k]);}).join(",")+");";
 const asRole=(who,name,args)=>"BEGIN; SET LOCAL ROLE authenticated; "+claims(who)+statement(name,args)+" COMMIT;";
 const entries=new Map();
 const call=async(who,name,args)=>{
  let raw;
  if(qa){const result=await qa.rpc(who,prefix+name,args);assert.equal(result.status,200,"Pedagogical "+name+" HTTP "+result.status+" "+String(result.data?.code??""));raw=result.data;}
  else raw=JSON.parse(exec(asRole(who,name,args)));
  if(name==="list"){
   const parsed=parsePedPage(raw,args.p_school,who===6?"teacher":"approver",args.p_after);
   for(const row of parsed)entries.set(who+"|"+row.scopeId,row);
  }
  if(name==="read"){
   const entry=entries.get(who+"|"+args.p_scope);assert.ok(entry,"The frontend only reads a selected listed scope");
   parsePedDetail(raw,entry);
  }
  if(name==="appreciation_read")parsePedAppreciationPage(raw,args.p_school,args.p_scope,args.p_subject,args.p_before);
  if(name==="revision_read"){
   const entry=entries.get(who+"|"+args.p_scope);assert.ok(entry);const revision=parsePedRevision(raw,entry,args.p_revision);
   if(args.p_revision===null){const detail=await call(who,"read",{p_school:args.p_school,p_scope:args.p_scope});attachPedRevision(parsePedDetail(detail,entry),revision);}

  }
  return raw;
 };
 const reject=async(who,name,args,expected=/42501|PT409|22023/)=>{
  if(qa)denial(await qa.rpc(who,prefix+name,args));
  else exec(asRole(who,name,args),expected);
 };
 const close=()=>{exec("BEGIN; "+revoke+(qa?" NOTIFY pgrst,'reload schema';":"")+" COMMIT;");assertClosed(exec);};
 await reject(6,"read",core);
 await reject(6,"appreciation_read",{...core,p_subject:null,p_before:null});
 await reject(6,"revision_read",{...core,p_revision:null});
 await reject(7,"revision_approve",{...core,p_case:q(99).slice(1,-1),p_revision:2,p_version:5,p_key:"qa-denied",p_expected_digest:"a".repeat(64)});
 await reject(6,"appreciation_write",{...core,p_subject:null,p_expected:null,p_body:"QA denied"});
 exec("BEGIN; GRANT USAGE ON SCHEMA schoolnet_private TO authenticated; "+grant+(qa?" NOTIFY pgrst,'reload schema';":"")+" COMMIT;");
 try{
  if(qa)for(let i=0;i<30;i++){const res=await qa.rpc(6,prefix+"list",list);if(res.status===200)break;assert.ok(res.status===404||res.data?.code==="PGRST202","Unexpected pedagogical list HTTP "+res.status+" "+String(res.data?.code??""));assert.ok(i<29);await new Promise(r=>setTimeout(r,500));}
  for(const [who,actorRole] of [[6,"teacher"],[7,"approver"]]){
   const rows=await call(who,"list",list);assert.equal(rows.length,1);assert.equal(rows[0].scopeId,registered);assert.equal(rows[0].actorRole,actorRole);assert.equal(rows[0].caseId,null);assert.equal(rows[0].specimenOnly,true);
   assert.deepEqual(await call(who,"list",{...list,p_after:registered}),[]);
   assert.deepEqual(await call(who,"list",{...list,p_school:q(26).slice(1,-1)}),[]);
   await reject(who,"read",{...core,p_school:q(26).slice(1,-1)});await reject(who,"read",{...core,p_scope:q(99).slice(1,-1)});
  }
  for(const who of [5,8,9,...(qa?["anon","service"]:[])]){
   await reject(who,"read",core);await reject(who,"list",list);
   await reject(who,"appreciation_read",{...core,p_subject:null,p_before:null});
   await reject(who,"revision_read",{...core,p_revision:null});
   await reject(who,"revision_approve",{...core,p_case:q(99).slice(1,-1),p_revision:2,p_version:5,p_key:"qa-denied",p_expected_digest:"a".repeat(64)});
   await reject(who,"appreciation_write",{...core,p_subject:null,p_expected:null,p_body:"QA denied"});
  }
  await reject(6,"list",{...list,p_limit:51});
  console.log("PASS R25 PEDAGOGICAL API DISCOVERY: "+(qa?"actual JWT HTTP":"SQL ACL")+", original nominated actors, strict school and scope, bounded cursor and closed default access");
  return {call,reject,close,core,list};
 }catch(e){close();throw e;}
}
