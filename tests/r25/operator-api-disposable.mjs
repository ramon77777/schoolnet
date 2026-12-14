// Isolated SQL ACL recipe; opening only the intended gates inside ROLLBACK.
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
const n="schoolnet_private.",pub="public.schoolnet_bulletin_r25_",spec={"operator_list":{"sig":"uuid,uuid,integer","role":"authenticated"},"operator_controls":{"sig":"uuid,uuid,uuid","role":"authenticated"},"operator_transition":{"sig":"uuid,uuid,uuid,text,integer,integer,uuid,text,uuid,text","role":"authenticated"},"operator_file_proof":{"sig":"uuid,uuid,uuid,text,integer,integer,uuid,text,uuid","role":"authenticated"},"operator_worker_commit":{"sig":"uuid,uuid,uuid,text,integer,integer,uuid,text,uuid,uuid,uuid,bigint,bytea","role":"service_role"}};
const functions=Object.entries(spec).flatMap(([k,v])=>[n+"r25_api_"+k+"("+v.sig+")",pub+k+"("+v.sig+")"]);
const grant=Object.entries(spec).flatMap(([k,v])=>[n+"r25_api_"+k+"("+v.sig+")",pub+k+"("+v.sig+")"].map(f=>"GRANT EXECUTE ON FUNCTION "+f+" TO "+v.role+";")).join(" ");
export function testOperatorAPI({exec,owner,claims,q,lit,school,cid,bid,mode,sha,content,wrong,control,revision=1}){
 const caseVersion=3*revision;
 exec(readFileSync("supabase/proposals/r25d2b1_operator_api_CANDIDATE_ONLY.sql","utf8"));
 exec(readFileSync("supabase/proposals/r25f2c2c3b_revision_operator_api_CANDIDATE_ONLY.sql","utf8"));
 const setup="BEGIN; GRANT USAGE ON SCHEMA schoolnet_private TO authenticated,service_role; "+grant+" ";
 const call=(who,query)=>"SET LOCAL ROLE authenticated; "+claims(who)+query+"; RESET ROLE;";
 const worker=query=>"SET LOCAL ROLE service_role; SELECT set_config('request.jwt.claims','{\"role\":\"service_role\"}',true); "+query+"; RESET ROLE;";
 const run=(who,query,denial)=>exec(setup+call(who,query)+"ROLLBACK;",denial);
 const service=(query,denial)=>exec(setup+worker(query)+"ROLLBACK;",denial);
 const byteLength=Number(exec("SELECT octet_length("+content+")"));
 const list="SELECT "+pub+"operator_list("+school+",NULL,50)";
 const controls="SELECT "+pub+"operator_controls("+[school,cid,lit(bid)].join(",")+")";
 const args=[school,cid,lit(bid)],expected="NULL",key=q(80);
 const proof=(action="publish",prev=expected,k=key,cv=1,version=caseVersion,digest=sha)=>"SELECT "+pub+"operator_file_proof("+[...args,lit(action),cv,version,prev,lit(digest),k].join(",")+")";
 const transition=(action,prev,k,digest="NULL",reason="NULL",cv=1,version=caseVersion)=>"SELECT "+pub+"operator_transition("+[...args,lit(action),cv,version,prev,digest,k,reason].join(",")+")";
 const commit=(action,prev,k,who=7,body=content,sess=null,cv=1,version=caseVersion,digest=sha)=>"SELECT "+pub+"operator_worker_commit("+[...args,lit(action),cv,version,prev,lit(digest),k,q(who),sess??"(SELECT id FROM auth.sessions WHERE user_id="+q(who)+" LIMIT 1)","extract(epoch from clock_timestamp()+interval '30 minutes')::bigint",body].join(",")+")";
 // Query actual session UUID as owner for service role, not via auth schema ACL.
 const sess=who=>lit(exec("SELECT id FROM auth.sessions WHERE user_id="+q(who)+" LIMIT 1"));
 const invoke=(action,prev,k,who=7,body=content,session=sess(who),cv=1,version=caseVersion,digest=sha)=>commit(action,prev,k,who,body,session,cv,version,digest);
 const dormant=()=>assert.equal(exec("SELECT count(*) FROM unnest(ARRAY['anon','authenticated','service_role']) r CROSS JOIN unnest(ARRAY["+functions.map(f=>lit(f)).join(",")+"]) f WHERE has_function_privilege(r,to_regprocedure(f),'EXECUTE')"),"0");
 dormant();
 assert.equal(exec("SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname LIKE 'schoolnet_bulletin_r25_operator_%' AND p.prosecdef"),"0");
 assert.equal(exec("SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='schoolnet_private' AND p.proname LIKE 'r25_api_operator_%' AND p.prosecdef AND 'search_path=pg_catalog'=ANY(p.proconfig)"),"5");
 exec("BEGIN; SET LOCAL ROLE authenticated; "+claims(7)+list+"; ROLLBACK;",/42501/);
 const items=JSON.parse(run(7,list));assert.equal(items.length,1);assert.equal(items[0].bindingId,bid);assert.equal(items[0].revision,revision);assert.equal(items[0].caseVersion,caseVersion);assert.equal(items[0].mode,mode);assert.equal(items[0].specimenOnly,true);assert.ok(items[0].studentName);
 assert.deepEqual(Object.keys(items[0]).sort(),["bindingId","caseId","caseVersion","className","configurationVersion","mode","periodName","revision","schoolId","schoolYearName","specimenOnly","studentName"].sort());
 assert.deepEqual(JSON.parse(run(7,"SELECT "+pub+"operator_list("+school+","+lit(bid)+",50)")),[]);
 run(7,"SELECT "+pub+"operator_list("+school+",NULL,51)",/R25_OPERATOR_LIST_INVALID/);
 assert.deepEqual(JSON.parse(run(7,controls)),control(7));
 run(6,list,/R25_CONFIG_DENIED|R25_OPERATOR_DENIED/);run(8,list,/R25_OPERATOR_DENIED/);
 run(7,"SELECT "+pub+"operator_controls("+school+","+cid+","+q(99)+")",/R25_OPERATOR_DENIED/);
 run(7,"SELECT schoolnet_private.r25_operator_controls("+args.join(",")+")",/42501/);
 run(7,"SELECT count(*) FROM schoolnet_private.school_bulletin_publication_bindings",/42501/);
 exec(setup+"SET LOCAL ROLE anon; "+list+"; ROLLBACK;",/42501/);
 service(controls,/42501/);
 run(7,invoke("publish",expected,key),/42501/);
 service(invoke("publish",expected,key,7,content,q(99)),/S4G6B25_SESSION_DENIED/);
 const count="SELECT jsonb_build_object('pending',(SELECT count(*) FROM "+n+"school_bulletin_publication_pending_events),'final',(SELECT count(*) FROM "+n+"school_bulletin_publication_final_events),'receipts',(SELECT count(*) FROM "+n+"school_bulletin_publication_receipts),'commands',(SELECT count(*) FROM "+n+"school_bulletin_r25_simplified_commands))";
 const empty=()=>assert.deepEqual(JSON.parse(exec(count)),{pending:0,final:0,receipts:0,commands:0});
 if(mode==="simplified"){
  assert.deepEqual(JSON.parse(run(40,list)),[]);
  const file=JSON.parse(run(7,proof()));assert.equal(file.sha256,sha);assert.equal(file.bytes,byteLength);assert.equal(file.specimenOnly,true);assert.equal(file.replayed,false);assert.equal(file.operationKey,key.slice(1,-1));assert.equal(Object.hasOwn(file,"objectPath"),false);
  run(7,proof("publish",expected,key,2),/R25_OPERATOR_CHANGED/);
  run(7,proof("publish",expected,key,1,caseVersion+3),/R25_OPERATOR_CHANGED/);
  assert.equal(file.revision,revision);
  run(7,proof("publish",q(99)),/R25_OPERATOR_CHANGED/);
  run(40,proof(),/R25_OPERATOR_DENIED/);
  run(7,transition("authorize",expected,key,lit(sha)),/R25_OPERATOR_ACTION_DENIED/);
  service(invoke("publish",expected,key,7,wrong),/R25_FILE_MISMATCH/);empty();
  service(invoke("publish",expected,key,40),/R25_OPERATOR_DENIED|R25_BINDING_ACTOR/);empty();
  const result=JSON.parse(service(invoke("publish",expected,key)));assert.equal(result.action,"published");assert.equal(result.replayed,false);assert.equal(result.bindingId,bid);
  const replay=JSON.parse(exec(setup+worker(invoke("publish",expected,key))+worker(invoke("publish",expected,key))+"ROLLBACK;"));assert.equal(replay.replayed,true);
  const restored=exec(setup+worker(invoke("publish",expected,key))+"SELECT auth.jwt()->>'role'; ROLLBACK;");assert.equal(restored,"service_role");
  const tally=JSON.parse(exec(setup+worker(invoke("publish",expected,key))+count+"; ROLLBACK;"));assert.deepEqual(tally,{pending:2,final:1,receipts:1,commands:1});
  const terminal=setup+worker(invoke("publish",expected,key))+"SELECT set_config('qa.published',(SELECT id::text FROM "+n+"school_bulletin_publication_final_events WHERE binding_id="+lit(bid)+" AND action='published'),true);";
  const withdrawn=call(7,transition("withdraw","current_setting('qa.published')::uuid",q(81),"NULL","'QA withdrawal'"));
  const result2=JSON.parse(exec(terminal+withdrawn+"ROLLBACK;"));assert.equal(result2.action,"withdrawn");
  exec(terminal+withdrawn+worker(invoke("publish",expected,key))+"ROLLBACK;",/R25_OPERATOR_CHANGED|R25_OPERATOR_ACTION_DENIED/);
  const after=JSON.parse(exec(setup+worker(invoke("publish",expected,key))+call(7,controls)+"ROLLBACK;"));assert.equal(after.status,"published");
  empty();
 }else{
  assert.equal(JSON.parse(run(40,list)).length,1);assert.equal(JSON.parse(run(41,list)).length,1);
  service(invoke("publish",expected,key),/R25_OPERATOR_ACTION_DENIED/);
  run(7,transition("authorize",expected,key,lit(sha)),/R25_OPERATOR_ACTION_DENIED/);
  run(40,transition("authorize",expected,key,lit(sha),"NULL",2),/R25_OPERATOR_CHANGED/);
  const auth=transition("authorize",expected,key,lit(sha)),prev="(SELECT id FROM "+n+"school_bulletin_publication_pending_events WHERE binding_id="+lit(bid)+" AND action='authorize')",reqId="(SELECT id FROM "+n+"school_bulletin_publication_pending_events WHERE binding_id="+lit(bid)+" AND action='request')";
  // Store expected IDs in transaction-local settings AS OWNER, then call
  // the actual authenticated facades; no private-table privilege to clients.
  const remember=(name,sql)=>"SELECT set_config('qa."+name+"',("+sql+"),true);";
  const aId="current_setting('qa.authorized')::uuid",rId="current_setting('qa.requested')::uuid";
  const flow=setup+call(40,auth)+remember("authorized",prev.slice(1,-1).replace("SELECT id ","SELECT id::text "))+call(41,transition("request",aId,q(81),lit(sha)))+remember("requested",reqId.slice(1,-1).replace("SELECT id ","SELECT id::text "));
  const file=JSON.parse(exec(flow+call(7,proof("finalize",rId,q(82)))+"ROLLBACK;"));assert.equal(file.action,"finalize");assert.equal(file.revision,revision);assert.equal(file.bytes,byteLength);
  exec(flow+call(40,proof("finalize",rId,q(82)))+"ROLLBACK;",/R25_BINDING_ACTOR/);
  const result=JSON.parse(exec(flow+worker(invoke("finalize",rId,q(82)))+"ROLLBACK;"));assert.equal(result.action,"published");assert.equal(result.replayed,false);
  const tally=JSON.parse(exec(flow+worker(invoke("finalize",rId,q(82)))+count+"; ROLLBACK;"));assert.deepEqual(tally,{pending:2,final:1,receipts:1,commands:0});
  empty();
 }
 dormant();
 console.log("PASS R25 OPERATOR API: "+mode+", paginated exact roster, authenticated controls/commands, service-only byte commit, actual session, atomic publication, closed ACLs");
}
