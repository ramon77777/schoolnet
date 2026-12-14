// Actual local GoTrue, PostgREST, Storage and Edge Runtime. This replaces
// only the owner-driven publication segment in the generated runtime fixture;
// the original disconnected SQL assertions are not changed.
import assert from "node:assert/strict";
import {randomUUID} from "node:crypto";
import {parseOperatorPage,parseOperatorControls,operatorCommand,parseOperatorResult} from "../../src/features/official-documents/lib/r25PublicationUiModel.ts";
const n="schoolnet_private.",pub="schoolnet_bulletin_r25_",spec={"operator_list":{"sig":"uuid,uuid,integer","role":"authenticated"},"operator_controls":{"sig":"uuid,uuid,uuid","role":"authenticated"},"operator_transition":{"sig":"uuid,uuid,uuid,text,integer,integer,uuid,text,uuid,text","role":"authenticated"},"operator_file_proof":{"sig":"uuid,uuid,uuid,text,integer,integer,uuid,text,uuid","role":"authenticated"},"operator_worker_commit":{"sig":"uuid,uuid,uuid,text,integer,integer,uuid,text,uuid,uuid,uuid,bigint,bytea","role":"service_role"}};
const gates=Object.entries(spec).flatMap(([name,v])=>[n+"r25_api_"+name+"("+v.sig+")","public."+pub+name+"("+v.sig+")"].map(f=>({f,role:v.role})));
const deny=r=>assert.ok([400,401,403,404,409,422].includes(r.status),"Unexpected denial HTTP "+r.status);
const value=q=>q.slice(1,-1);
function acl(exec,open){
 exec("BEGIN; "+(open?"GRANT USAGE ON SCHEMA schoolnet_private TO authenticated,service_role; ":"")+gates.map(({f,role})=>(open?"GRANT EXECUTE ON FUNCTION ":"REVOKE EXECUTE ON FUNCTION ")+f+(open?" TO ":" FROM ")+role+";").join(" ")+" NOTIFY pgrst,'reload schema'; COMMIT;");
 const wanted=open?"10":"0";
 assert.equal(exec("SELECT count(*) FROM (VALUES "+gates.map(({f,role})=>"('"+f+"','"+role+"')").join(",")+") x(f,r) WHERE has_function_privilege(r,to_regprocedure(f),'EXECUTE')"),wanted);
 assert.equal(exec("SELECT count(*) FROM (VALUES "+gates.map(({f,role})=>"('"+f+"','"+role+"')").join(",")+") x(f,wanted) CROSS JOIN unnest(ARRAY['anon','authenticated','service_role']) r WHERE r<>wanted AND has_function_privilege(r,to_regprocedure(f),'EXECUTE')"),"0");
}
export async function publishThroughEdge({qa,exec,owner,lit,school,cid,bid,mode,sha,revision=1,previous=null,publisher=41}){
 const caseVersion=3*revision;
 const params={p_school:value(school),p_case:value(cid),p_binding:bid};
 const query={p_school:params.p_school,p_after:null,p_limit:50};
 let selectedEntry;
 const controls=async who=>{
  const r=await qa.rpc(who,pub+"operator_controls",params);assert.equal(r.status,200,"Operator controls HTTP "+r.status+" "+String(r.data?.code??""));return parseOperatorControls(r.data,selectedEntry);
 };
 const filter=previous===null?"":" WHERE binding_id="+lit(bid);
 const counters=()=>JSON.parse(exec("SELECT jsonb_build_object('pending',(SELECT count(*) FROM "+n+"school_bulletin_publication_pending_events"+filter+"),'final',(SELECT count(*) FROM "+n+"school_bulletin_publication_final_events"+filter+"),'receipts',(SELECT count(*) FROM "+n+"school_bulletin_publication_receipts"+filter+"),'commands',(SELECT count(*) FROM "+n+"school_bulletin_r25_simplified_commands"+filter+"))"));
 const input={schoolId:params.p_school,caseId:params.p_case,bindingId:bid,action:mode==="simplified"?"publish":"finalize",configurationVersion:1,caseVersion,expectedEventId:null,sha256:sha,operationKey:randomUUID()};
 const edge=(who=7,body=input,options={})=>qa.callEdge(who,body,{name:"schoolnet-r25-publication-local-qa",...options});
 const proofArgs=()=>({...params,p_action:input.action,p_configuration_version:input.configurationVersion,p_case_version:input.caseVersion,p_expected:input.expectedEventId,p_sha:sha,p_key:input.operationKey});
 const transition=async(who,action,previous)=>{
  const r=await qa.rpc(who,pub+"operator_transition",{...params,p_action:action,p_configuration_version:1,p_case_version:caseVersion,p_expected:previous,p_sha:sha,p_key:randomUUID(),p_reason:null});
  assert.equal(r.status,200,"Operator transition HTTP "+r.status+" "+String(r.data?.code??""));return r.data;
 };
 const checkSuccess=async response=>{
  assert.equal(response.status,200,"Actual publication Edge HTTP "+response.status);
  assert.match(response.headers.get("cache-control")??"",/private, no-store/);
  const result=await response.json();assert.deepEqual(Object.keys(result).sort(),["bindingId","caseId","eventId","action","replayed"].sort());
  assert.equal(result.bindingId,bid);assert.equal(result.caseId,params.p_case);assert.equal(result.action,"published");return parseOperatorResult(result,selectedEntry,input.action);
 };
 deny(await qa.rpc(7,pub+"operator_controls",params)); // closed before temporary activation
 acl(exec,true);
 try{
  for(let i=0;i<30;i++){
   const res=await qa.rpc(7,pub+"operator_list",query);
   if(res.status===200){const rows=parseOperatorPage(res.data,params.p_school,null);assert.equal(rows.length,previous===null?1:2);selectedEntry=rows.find(x=>x.bindingId===bid);assert.ok(selectedEntry);assert.equal(selectedEntry.revision,revision);assert.equal(selectedEntry.caseVersion,caseVersion);
    if(previous!==null){const old=rows.find(x=>x.bindingId===previous.bindingId);assert.ok(old);assert.equal(old.caseId,selectedEntry.caseId);assert.equal(old.revision,revision-1);const resOld=await qa.rpc(7,pub+"operator_controls",{...params,p_binding:old.bindingId});assert.equal(resOld.status,200);const oldControls=parseOperatorControls(resOld.data,old);assert.equal(oldControls.status,"withdrawn");assert.ok(Object.values(oldControls.capabilities).every(v=>v===false));}
    break;}
   assert.ok(res.data?.code==="PGRST202"||res.status===404,"Unexpected API status "+res.status+" "+String(res.data?.code??""));
   assert.ok(i<29);await new Promise(r=>setTimeout(r,500));
  }
  if(previous!==null){deny(await edge(7,{...input,bindingId:previous.bindingId,caseVersion:3*(revision-1),sha256:previous.sha256}));if(mode==="advanced")deny(await qa.rpc(41,pub+"operator_controls",params));}
  const first=await controls(7);assert.equal(first.status,"ready");assert.equal(first.mode,mode);assert.equal(first.revision,revision);assert.equal(first.caseVersion,caseVersion);
  deny(await qa.rpc(5,pub+"operator_list",query));deny(await qa.rpc("anon",pub+"operator_controls",params));deny(await qa.rpc("service",pub+"operator_controls",params));
  // A syntactically valid probe must reach the exact bundle project guard.
  const closed=await edge(7,{...input,action:"publish"},{name:"schoolnet-r25-publication-closed"});assert.equal(closed.status,403);
  assert.equal((await edge(7,input,{raw:true,method:"OPTIONS"})).status,204);
  assert.equal((await edge(7,input,{raw:true,origin:"https://untrusted.example"})).status,403);
  for(const who of [null,"bad"])assert.equal((await edge(who)).status,401);
  if(mode==="advanced"){
   assert.equal(first.capabilities.publish,false);
   deny(await edge(7,{...input,action:"publish"}));
   const authorized=await transition(40,"authorize",null);assert.equal(authorized.action,"authorize");
   assert.equal((await controls(publisher)).capabilities.request,true);
   const requested=await transition(publisher,"request",authorized.eventId);assert.equal(requested.action,"request");input.expectedEventId=requested.eventId;
   assert.equal((await controls(7)).capabilities.finalize,true);
  }else{assert.equal(first.capabilities.publish,true);}
  const current=await controls(7);assert.deepEqual(operatorCommand(selectedEntry,current,input.action,input.operationKey,"").body,input);
  const start=counters();assert.deepEqual(start,{pending:mode==="advanced"?2:0,final:0,receipts:0,commands:0});
  for(const who of new Set([5,6,8,9,40,41,62,...(mode==="advanced"?[publisher]:[])]))deny(await edge(who));
  deny(await edge(7,{...input,actorId:value(qa.q(7))}));
  deny(await edge(7,{...input,p_content:"fake"}));
  deny(await edge(7,{...input,sha256:"a".repeat(64)}));
  deny(await edge(7,{...input,caseVersion:caseVersion+1}));
  if(revision===2)deny(await edge(7,{...input,caseVersion:3}));
  deny(await edge(7,{...input,revision}));
  const exact=await qa.rpc(7,pub+"operator_file_proof",proofArgs());assert.equal(exact.status,200);assert.equal(exact.data.revision,revision);
  deny(await qa.rpc(7,pub+"operator_worker_commit",{...proofArgs(),p_actor:value(qa.q(7)),p_session:value(qa.session(7)),p_exp:qa.user(7).claims.exp,p_content:"\\x00"}));
  const session=qa.session(7),prior=exec("SELECT coalesce(not_after::text,'NULL') FROM auth.sessions WHERE id="+session);
  exec("UPDATE auth.sessions SET not_after=clock_timestamp()-interval '1 minute' WHERE id="+session);
  try{deny(await edge());}finally{exec("UPDATE auth.sessions SET not_after="+(prior==="NULL"?"NULL":lit(prior)+"::timestamptz")+" WHERE id="+session);}
  assert.deepEqual(counters(),start);
  // Real final pedagogical recomputation fails inside the service transaction
  // after any new simplified pending/receipt writes; verify full rollback.
  assert.equal(exec("SELECT count(*) FROM public.assessment_submissions"),"1");
  const score=exec("SELECT score FROM public.assessment_submissions");assert.match(score,/^\d+(\.\d+)?$/);assert.notEqual(Number(score),15);
  exec("UPDATE public.assessment_submissions SET score=15;");
  try{const stale=await edge();assert.equal(stale.status,409);assert.deepEqual(await stale.json(),{error:"PUBLICATION_UNCONFIRMED"});assert.deepEqual(counters(),start);}
  finally{exec("UPDATE public.assessment_submissions SET score="+score+";");}
  const published=await checkSuccess(await edge());assert.equal(published.replayed,false);
  assert.deepEqual(counters(),{pending:2,final:1,receipts:1,commands:mode==="simplified"?1:0});
  if(mode==="simplified"){const replay=await checkSuccess(await edge());assert.equal(replay.replayed,true);assert.equal(replay.eventId,published.eventId);}
  else deny(await edge());
  deny(await edge(7,{...input,operationKey:randomUUID()}));
  assert.deepEqual(counters(),{pending:2,final:1,receipts:1,commands:mode==="simplified"?1:0});
  const terminal=await controls(7);assert.equal(terminal.status,"published");assert.equal(terminal.publicationId,published.eventId);
  const pending=JSON.parse(exec("SELECT jsonb_agg(jsonb_build_object('eventId',id,'action',action) ORDER BY sequence_no) FROM "+n+"school_bulletin_publication_pending_events WHERE binding_id="+lit(bid)));
  assert.deepEqual(pending.map(x=>x.action),["authorize","request"]);
  console.log("PASS R25 REAL PUBLICATION EDGE: "+mode+", actual JWT/RPC/Storage/Edge, stale-source atomic rollback, exact commit and retry, no browser service privilege");
  return {authorized:pending[0],requested:pending[1],published};
 }finally{acl(exec,false);}
}
