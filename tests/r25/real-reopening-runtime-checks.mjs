// Actual PostgREST and original JWTs; invoked exclusively by the local CI fixture.
import assert from "node:assert/strict";
import {randomUUID} from "node:crypto";
import {parsePedPage,parsePedDetail,parsePedRevision,attachPedRevision,pedCommand,parsePedMutation,canPreparePed,parsePedAppreciationPage,appreciationAction} from "../../src/features/official-documents/lib/r25PedagogicalModel.ts";
const p="schoolnet_bulletin_r25_pedagogical_",a="schoolnet_bulletin_r25_admin_",n="schoolnet_private.";
const specs=[["revision_reopen_read","uuid,uuid,integer"],["approval_reopen","uuid,uuid,uuid,integer,text,uuid,uuid,uuid,uuid,text"],["read","uuid,uuid"],["list","uuid,uuid,integer"],["appreciation_read","uuid,uuid,uuid,uuid"],["appreciation_write","uuid,uuid,uuid,uuid,text"],["council_write","uuid,uuid,text,uuid,text,jsonb,text"],["revision_submit","uuid,uuid,uuid,integer,text,text,text,boolean"],["revision_approve","uuid,uuid,uuid,integer,integer,text,text"]];
const functions=[...specs.flatMap(([name,s])=>["public."+p+name+"("+s+")",n+"r25_api_pedagogical_"+name+"("+s+")"]),"public."+a+"circuit_reopen_read(uuid,uuid)",n+"r25_api_admin_circuit_reopen_read(uuid,uuid)"];
const deny=x=>assert.ok([400,401,403,404,409,422].includes(x.status),"Expected denial: "+x.status);
const lit=s=>"'"+String(s).replaceAll("'","''")+"'";
async function fixture({qa,exec,school,registered},work){
 assert.equal(process.env.CI,"true");assert.ok(qa&&typeof qa.rpc==="function");
 const core={p_school:school.slice(1,-1),p_scope:registered},args={...core,p_revision:null};
 const acl=()=>assert.equal(exec("SELECT count(*) FROM unnest(ARRAY['anon','authenticated','service_role']) r CROSS JOIN unnest(ARRAY["+functions.map(lit).join(",")+"]) f WHERE has_function_privilege(r,to_regprocedure(f),'EXECUTE')"),"0");
 const usage=exec("SELECT has_schema_privilege('authenticated','schoolnet_private','USAGE')")==="t";
 const access=on=>exec("BEGIN; "+(on&&!usage?"GRANT USAGE ON SCHEMA schoolnet_private TO authenticated; ":"")+functions.map(f=>(on?"GRANT EXECUTE ON FUNCTION ":"REVOKE EXECUTE ON FUNCTION ")+f+(on?" TO authenticated;":" FROM authenticated;")).join(" ")+(!on&&!usage?" REVOKE USAGE ON SCHEMA schoolnet_private FROM authenticated;":"")+" NOTIFY pgrst,'reload schema'; COMMIT;");
 const call=async(who,name,body)=>{const result=await qa.rpc(who,p+name,body);assert.equal(result.status,200,name+" HTTP "+result.status+" "+String(result.data?.code??""));return result.data;};
 const read=async(who,selected=null)=>{
  const rows=await call(who,"list",{p_school:core.p_school,p_after:null,p_limit:50});
  const entry=parsePedPage(rows,core.p_school,who===6?"teacher":"approver",null).find(x=>x.scopeId===registered);assert.ok(entry);
  const raw=await call(who,"revision_reopen_read",{...args,p_revision:selected});
  const r=parsePedRevision(raw,entry,selected);
  if(selected!==null)return r;
  return attachPedRevision(parsePedDetail(await call(who,"read",core),entry,r),r);
 };
 const mutate=async(who,d,action,key=randomUUID())=>{const cmd=pedCommand(d,action,key),data=await call(who,cmd.endpoint,cmd.body);parsePedMutation(data,d,action);return {cmd,data};};
 acl();access(true);
 try{
  // Wait only for the dedicated local PostgREST schema cache to reload.
  for(let i=0;i<30;i++){const probe=await qa.rpc(7,p+"list",{p_school:core.p_school,p_after:null,p_limit:50});if(probe.status===200)break;assert.ok(i<29,"PostgREST schema cache");await new Promise(r=>setTimeout(r,300));}
  return await work({core,args,call,read,mutate});
 }finally{access(false);acl();}
}
export async function testReopeningHttp(x){
 return fixture(x,async({core,args,call,read,mutate})=>{
  const {qa,exec,cid,ready,revision,bid}=x;
  for(const who of ["anon","service",5,8,9])deny(await qa.rpc(who,p+"revision_reopen_read",args));
  const d=await read(7);assert.equal(d.revision.reopening.state,"withdrawn");assert.equal(d.revision.reopening.canReopen,true);
  assert.equal(d.revision.reopening.bindingId,bid);assert.equal(d.revision.documentRevision,revision);assert.equal(d.submittedDigest,ready.digest);
  const teacher=await read(6);assert.equal(teacher.revision.reopening.canReopen,false);assert.equal(canPreparePed(teacher),false);
  const action={kind:"approval_reopen",reason:"QA erreur après approbation"},key=randomUUID(),cmd=pedCommand(d,action,key);
  for(const who of [5,6,8,9])deny(await qa.rpc(who,p+cmd.endpoint,cmd.body));
  deny(await qa.rpc(7,p+cmd.endpoint,{...cmd.body,p_version:3*revision-1}));deny(await qa.rpc(7,p+cmd.endpoint,{...cmd.body,p_withdrawn:null}));
  const admin=await qa.rpc(8,a+"circuit_reopen_read",core);assert.equal(admin.status,200);assert.equal(admin.data.reopeningCount,0);
  deny(await qa.rpc(7,a+"circuit_reopen_read",core));
  const {data:first}=await mutate(7,d,action,key);assert.equal(first.replayed,false);
  const replay=await call(7,cmd.endpoint,cmd.body);parsePedMutation(replay,d,action);assert.equal(replay.replayed,true);assert.equal(replay.authorizationId,first.authorizationId);
  deny(await qa.rpc(7,p+cmd.endpoint,{...cmd.body,p_key:randomUUID()}));
  const reopened=await read(6);assert.equal(reopened.revision.reopening.state,"authorized");assert.equal(canPreparePed(reopened),true);assert.equal(reopened.revision.reopening.history[0].authorizationId,first.authorizationId);
  const after=await qa.rpc(8,a+"circuit_reopen_read",core);assert.equal(after.status,200);assert.equal(after.data.reopenedRevision,revision);assert.equal(after.data.reopeningCount,1);
  assert.equal(reopened.caseId,cid.slice(1,-1));assert.equal(reopened.revision.canResubmit,false);
  assert.deepEqual(reopened.revision.frozenPreview,d.revision.frozenPreview);
  console.log("PASS R25 actual HTTP first authorization, replay, wrong actor/version/withdrawal denial, frozen projection and Super Admin supervision");
  return {cmd,authorizationId:first.authorizationId,frozen:d.revision.frozenPreview,digest:d.submittedDigest};
 });
}
export async function testResubmissionHttp(x){
 return fixture(x,async({core,read,call,mutate})=>{
  const {qa,exec,cid,revision,bid,opening}=x;
  const tables=[["school_bulletin_v2_snapshots","r25_scope_id="+lit(core.p_scope)+" AND document_revision<="+revision,"document_revision"],["school_bulletin_v2_events","case_id="+cid+" AND to_version<="+3*revision,"to_version"],["school_bulletin_publication_bindings","case_id="+cid,"document_revision"],["school_bulletin_publication_final_events","binding_id="+lit(bid),"created_at,id"],["school_bulletin_r25_family_grants","binding_id="+lit(bid),"id"],["school_bulletin_v2_pdf_artifacts","case_id="+cid,"document_revision"],["school_bulletin_v2_pilot_visas","artifact_id IN(SELECT id FROM "+n+"school_bulletin_v2_pdf_artifacts WHERE case_id="+cid+")","id"],["school_bulletin_r25_approval_reopenings","case_id="+cid,"document_revision"]];
  const freeze=()=>tables.map(([t,w,o])=>exec("SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY "+o+"),'[]'::jsonb)::text FROM "+n+t+" t WHERE "+w));
  const original=freeze();
  let d=await read(6);
  assert.equal(d.revision.reopening.history[0].authorizationId,opening.authorizationId);
  const page=parsePedAppreciationPage(await call(6,"appreciation_read",{...core,p_subject:null,p_before:null}),core.p_school,core.p_scope,null,null);
  await mutate(6,d,appreciationAction(page,"QA correction HTTP après publication R"+revision));
  d=await read(6);assert.equal(d.council.state,"stale");assert.equal(d.revision.canResubmit,false);
  const decision=d.council.decision;assert.ok(decision);let appr=await read(7);
  await mutate(7,appr,{kind:"council",action:"returned",decision:null,reason:"QA conseil à reconfirmer après correction HTTP"});
  d=await read(6);await mutate(6,d,{kind:"council",action:"proposed",decision,reason:null});
  appr=await read(7);await mutate(7,appr,{kind:"council",action:"confirmed",decision:null,reason:null});
  d=await read(6);assert.equal(d.revision.canResubmit,true);
  const {data:submitted,cmd}=await mutate(6,d,{kind:"revision_submit",ack:d.revision.requiresAttendanceAck});
  assert.equal(submitted.documentRevision,revision+1);assert.equal(submitted.version,3*revision+2);
  const replay=await call(6,cmd.endpoint,cmd.body);assert.equal(replay.replayed,true);
  deny(await qa.rpc(6,p+"appreciation_write",{...core,p_subject:null,p_expected:null,p_body:"QA forbidden"}));
  const historical=await read(6,revision);assert.deepEqual(historical.frozenPreview,opening.frozen);assert.equal(historical.selectedDigest,opening.digest);
  appr=await read(7);assert.equal(appr.revision.canApprove,true);assert.equal(appr.revision.events[3*revision].fromState,"approved");
  const {data:approved}=await mutate(7,appr,{kind:"revision_approve"});
  assert.equal(approved.documentRevision,revision+1);assert.equal(approved.version,3*(revision+1));
  const next=await read(7);assert.equal(next.revision.reopening.state,"unbound");assert.equal(next.revision.canPrepare,false);
  assert.deepEqual(freeze(),original);assert.equal(exec("SELECT count(*) FROM "+n+"school_bulletin_publication_bindings WHERE case_id="+cid+" AND document_revision="+(revision+1)),"0");
  const admin=await qa.rpc(8,a+"circuit_reopen_read",core);assert.equal(admin.status,200);assert.equal(admin.data.reopeningCount,1);assert.equal(admin.data.reopenedRevision,null);
  console.log("PASS R25 HTTP correction, reconfirmation, resubmission, approval, exact historical rows, no new binding or family grant");
 });
}
export async function verifyClosedReopeningHttp(x){
 return fixture(x,async({args})=>{
  deny(await x.qa.rpc(7,p+"approval_reopen",x.opening.cmd.body));deny(await x.qa.rpc(7,p+"revision_reopen_read",args));
 });
}
