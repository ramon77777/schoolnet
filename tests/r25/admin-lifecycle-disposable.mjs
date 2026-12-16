// Candidate administration qualification. Temporary grants in disposable
// transactions or the isolated local Supabase fixture ONLY.
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {parseAdminPage,parseAdminCircuit,adminDocumentRevision,adminCircuitActions} from "../../src/features/official-documents/lib/r25PublicationUiModel.ts";
const spec={"scope":{"path":"supabase/proposals/r25f1a_scope_admin_CANDIDATE_ONLY.sql","endpoints":{"open_scope":{"sig":"uuid,uuid,uuid,uuid,uuid,uuid,integer,integer,text","params":["p_school","p_period","p_class","p_student","p_principal","p_approver","p_configuration_version","p_days","p_reason"]},"scope_list":{"sig":"uuid,uuid,integer","params":["p_school","p_after","p_limit"]},"context_options":{"sig":"uuid,integer,uuid,integer","params":["p_school","p_configuration_version","p_after","p_limit"]},"student_options":{"sig":"uuid,integer,uuid,uuid,uuid,integer","params":["p_school","p_configuration_version","p_curriculum","p_principal","p_after","p_limit"]},"staff_options":{"sig":"uuid,uuid,integer","params":["p_school","p_after","p_limit"]}},"extra":"supabase/proposals/r25f1b1_scope_discovery_CANDIDATE_ONLY.sql"},"circuit":{"path":"supabase/proposals/r25f1a_circuit_admin_CANDIDATE_ONLY.sql","endpoints":{"bind_open":{"sig":"uuid,uuid,uuid,integer,integer,uuid,uuid,integer,text","params":["p_school","p_scope","p_case","p_case_version","p_configuration_version","p_authorizer","p_publisher","p_days","p_reason"]},"circuit_read":{"sig":"uuid,uuid","params":["p_school","p_scope"]},"abandon":{"sig":"uuid,uuid,uuid,uuid,uuid,text","params":["p_school","p_case","p_binding","p_expected","p_key","p_reason"]},"close_scope":{"sig":"uuid,uuid,text","params":["p_school","p_scope","p_reason"]},"emergency_withdraw":{"sig":"uuid,uuid,uuid,uuid,uuid,text","params":["p_school","p_case","p_binding","p_expected","p_key","p_reason"]}}},"family":{"path":"supabase/proposals/r25f1a_family_admin_CANDIDATE_ONLY.sql","endpoints":{"family_grant":{"sig":"uuid,uuid,uuid,text,uuid,integer,text","params":["p_school","p_binding","p_recipient","p_role","p_link","p_days","p_reason"]},"family_revoke":{"sig":"uuid,uuid,text","params":["p_school","p_grant","p_reason"]},"family_list":{"sig":"uuid,uuid,uuid,integer","params":["p_school","p_binding","p_after","p_limit"]},"recipient_options":{"sig":"uuid,uuid,uuid,integer","params":["p_school","p_binding","p_after","p_limit"]}},"extra":"supabase/proposals/r25f1b1_family_discovery_CANDIDATE_ONLY.sql"}},n="schoolnet_private.",pub="schoolnet_bulletin_r25_admin_";
const funcs=group=>Object.entries(spec[group].endpoints).flatMap(([name,v])=>["public."+pub+name+"("+v.sig+")",n+"r25_api_admin_"+name+"("+v.sig+")"]);
const grant=group=>funcs(group).map(f=>"GRANT EXECUTE ON FUNCTION "+f+" TO authenticated;").join(" ");
const revoke=group=>funcs(group).map(f=>"REVOKE EXECUTE ON FUNCTION "+f+" FROM authenticated;").join(" ");
const val=q=>q.slice(1,-1),uuid=v=>assert.match(v,/^[a-f0-9-]{36}$/);
export function assertAdminClosed(exec,group){
 assert.equal(exec("SELECT count(*) FROM unnest(ARRAY['anon','authenticated','service_role']) r CROSS JOIN unnest(ARRAY["+funcs(group).map(f=>"'"+f+"'").join(",")+"]) f WHERE has_function_privilege(r,to_regprocedure(f),'EXECUTE')"),"0");
}
export function installAdmin(exec,group){
 exec(readFileSync(spec[group].path,"utf8"));if(spec[group].extra)exec(readFileSync(spec[group].extra,"utf8"));
 if(group==="circuit")exec(readFileSync("supabase/proposals/r25f2c2c3b_revision_admin_circuit_CANDIDATE_ONLY.sql","utf8"));
 if(group==="family")exec(readFileSync("supabase/proposals/r25f2c2c3b_revision_family_discovery_CANDIDATE_ONLY.sql","utf8"));
 assertAdminClosed(exec,group);
 assert.equal(exec("SELECT count(*) FROM unnest(ARRAY["+funcs(group).map(f=>"'"+f+"'").join(",")+"]) f JOIN pg_proc p ON p.oid=to_regprocedure(f) JOIN pg_namespace s ON s.oid=p.pronamespace WHERE (s.nspname='public' AND p.prosecdef) OR (s.nspname='schoolnet_private' AND (NOT p.prosecdef OR NOT 'search_path=pg_catalog'=ANY(p.proconfig)))"),"0");
}
function recipe(x,group){
 const {exec,claims}=x;
 const setup="BEGIN; GRANT USAGE ON SCHEMA schoolnet_private TO authenticated; "+grant(group);
 const call=(who,query)=>"SET LOCAL ROLE authenticated; "+claims(who)+query+"; RESET ROLE;";
 const run=(who,query,denial)=>exec(setup+call(who,query)+"ROLLBACK;",denial);
 const select=(name,...args)=>"SELECT public."+pub+name+"("+args.join(",")+")";
 return {setup,call,run,select};
}
export function testScopeAdmin(x){
 const {exec,claims,q,lit,school,period,cl,student,mandate,approver}=x;
 installAdmin(exec,"scope");const {setup,call,run,select}=recipe(x,"scope");
 const open=(days=7,app=approver,p=period)=>select("open_scope",school,p,cl,student,mandate,app,1,days,lit("QA scope with policy"));
 const list=select("scope_list",school,"NULL",50);
 const count="SELECT jsonb_build_object('scopes',(SELECT count(*) FROM "+n+"school_bulletin_r25_pedagogical_scopes),'policies',(SELECT count(*) FROM "+n+"school_bulletin_v2_policy_versions));";
 const empty=()=>assert.deepEqual(JSON.parse(exec(count)),{scopes:0,policies:0});
 empty();
 exec("BEGIN; SET LOCAL ROLE authenticated; "+claims(8)+list+"; ROLLBACK;",/42501/);
 for(const who of [5,6,7,9]){run(who,open(),/R25_CONFIG_DENIED/);run(who,list,/R25_ADMIN_DENIED/);}
 run(8,open(8),/R25_PED_SCOPE_INVALID/);run(8,open(7,q(6)),/R25_PED_SCOPE_DENIED/);run(8,open(7,approver,q(99)),/R25_PED_SCOPE_DENIED/);
 run(8,select("scope_list",school,"NULL",51),/R25_ADMIN_LIST_INVALID/);
 assert.deepEqual(JSON.parse(run(8,list)),[]);
 const contexts=select("context_options",school,1,"NULL",50),staff=select("staff_options",school,"NULL",50);
 const options=JSON.parse(run(8,contexts));assert.equal(options.length,1);assert.equal(options[0].principalId,val(mandate));assert.equal(options[0].subjectCount,1);
 const curriculum=lit(options[0].curriculumId),students=select("student_options",school,1,curriculum,mandate,"NULL",50);
 assert.deepEqual(JSON.parse(run(8,students)).map(v=>v.studentId),[val(student)]);
 assert.deepEqual(JSON.parse(run(8,select("context_options",school,1,curriculum,50))),[]);
 assert.deepEqual(JSON.parse(run(8,select("context_options",school,2,"NULL",50))),[]);
 assert.deepEqual(JSON.parse(run(8,select("context_options",q(26),1,"NULL",50))),[]);
 assert.deepEqual(JSON.parse(run(8,select("student_options",school,1,curriculum,mandate,student,50))),[]);
 run(8,select("student_options",q(26),1,curriculum,mandate,"NULL",50),/R25_ADMIN_SCOPE_MISMATCH/);
 run(8,select("student_options",school,1,curriculum,q(99),"NULL",50),/R25_ADMIN_SCOPE_MISMATCH/);
 run(8,select("context_options",school,1,"NULL",51),/R25_ADMIN_LIST_INVALID/);
 assert.deepEqual(JSON.parse(run(8,staff)).map(v=>v.userId),[val(approver)]);
 for(const who of [5,6,7,9])for(const cmd of [contexts,students,staff])run(who,cmd,/R25_CONFIG_DENIED/);
 for(const query of [contexts,students,staff])exec("BEGIN; SET LOCAL ROLE authenticated; "+claims(8)+query+"; ROLLBACK;",/42501/);
 assert.deepEqual(JSON.parse(exec(setup+" UPDATE public.schoolnet_school_teacher_subject_assignments SET revoked_at=clock_timestamp(); "+call(8,contexts)+"ROLLBACK;")),[]);
 assert.deepEqual(JSON.parse(exec(setup+" UPDATE auth.users SET banned_until=clock_timestamp()+interval '1 hour' WHERE id="+student+"; "+call(8,students)+"ROLLBACK;")),[]);
 assert.deepEqual(JSON.parse(exec(setup+" UPDATE public.schoolnet_school_memberships SET revoked_at=clock_timestamp() WHERE user_id="+approver+"; "+call(8,staff)+"ROLLBACK;")),[]);
 assert.deepEqual(JSON.parse(run(8,open()+"; "+contexts)),[]);
 console.log("PASS R25 ADMIN DISCOVERY: exact context, active student and staff, bounded cursor and exclusion of invalid or foreign assignments");
 const result=JSON.parse(run(8,open()));uuid(result.scopeId);uuid(result.policyId);assert.equal(result.specimenOnly,true);
 const rows=JSON.parse(run(8,open()+"; "+list));assert.equal(rows.length,1);assert.equal(rows[0].scopeValid,true);assert.equal(rows[0].caseId,null);uuid(rows[0].policyId);
 run(8,open()+"; "+open(),/R25_ADMIN_SCOPE_EXISTS/);empty();
 // Inject a failure at policy insertion after the scope was created.
 exec(setup+" CREATE FUNCTION schoolnet_private.qa_policy_fail() RETURNS trigger LANGUAGE plpgsql AS $$BEGIN RAISE EXCEPTION 'QA_POLICY_FAILURE';END$$; CREATE TRIGGER qa_policy_fail BEFORE INSERT ON "+n+"school_bulletin_v2_policy_versions FOR EACH ROW EXECUTE FUNCTION schoolnet_private.qa_policy_fail(); "+call(8,open())+"ROLLBACK;",/QA_POLICY_FAILURE/);
 empty();assertAdminClosed(exec,"scope");
 console.log("PASS R25 ADMIN SCOPE: Super Admin-only, exact config and roster, atomic scope/policy rollback, bounded discovery, no grants");
}
export function testCircuitAdmin(x){
 const {exec,claims,q,lit,school,cid,registered,mode,revision=1}=x,caseVersion=3*revision;
 installAdmin(exec,"circuit");const {run,select}=recipe(x,"circuit");
 const authz=mode==="simplified"?7:40,publisher=mode==="simplified"?7:41;
 const open=(days=7,au=authz,pu=publisher,scope=lit(registered))=>select("bind_open",school,scope,cid,caseVersion,1,q(au),q(pu),days,lit("QA atomic circuit"));
 const read=select("circuit_read",school,lit(registered));
 const count="SELECT jsonb_build_object('bindings',(SELECT count(*) FROM "+n+"school_bulletin_publication_bindings),'windows',(SELECT count(*) FROM "+n+"school_bulletin_publication_windows),'pending',(SELECT count(*) FROM "+n+"school_bulletin_publication_pending_events),'closed',(SELECT count(*) FROM "+n+"school_bulletin_r25_scope_closures))";
 const empty=()=>assert.deepEqual(JSON.parse(exec(count)),{bindings:0,windows:0,pending:0,closed:0});
 empty();run(7,open(),/R25_CONFIG_DENIED/);run(7,read,/R25_ADMIN_DENIED/);
 run(8,open(7,authz,publisher,q(99)),/R25_ADMIN_SCOPE_MISMATCH/);
 run(8,mode==="simplified"?open(7,40,41):open(7,7,7),/R25_BINDING_SEPARATION/);
 run(8,open(0),/R25_WINDOW_INVALID/);empty(); // late failure, no orphan binding
 const before=JSON.parse(run(8,read));assert.equal(before.caseId,val(cid));assert.equal(before.bindingId,null);
 const result=JSON.parse(run(8,open()));uuid(result.bindingId);assert.ok(result.windowUntil);
 const linked=JSON.parse(run(8,open()+"; "+read));assert.equal(linked.mode,mode);uuid(linked.bindingId);assert.equal(linked.latestFinalId,null);
 const bid="(SELECT id FROM "+n+"school_bulletin_publication_bindings WHERE case_id="+cid+")";
 // Resolve the exact binding via the authorized read facade, not a private
 // table lookup under authenticated.
 const bound="("+read.replace(/^SELECT /,"")+"->>'bindingId')::uuid";
 const abandon=select("abandon",school,cid,bound,"NULL",q(75),lit("QA abandon"));
 const close=select("close_scope",school,lit(registered),lit("QA close"));
 run(8,open()+"; "+close,/R25_SCOPE_ACTIVE_PUBLICATION/);
 const end=JSON.parse(run(8,open()+"; "+abandon+"; "+close+"; "+read));assert.equal(end.latestPendingAction,"abandon");assert.equal(end.closed,true);
 run(7,select("emergency_withdraw",school,cid,q(99),q(98),q(97),lit("QA denied")),/R25_ADMIN_DENIED/);
 void bid;empty();assertAdminClosed(exec,"circuit");
 console.log("PASS R25 ADMIN CIRCUIT: atomic roster/window, late failure rollback, exact read, explicit abandon then close");
}
export function testFamilyAdmin(x){
 const {exec,q,lit,school,bid}=x;
 installAdmin(exec,"family");const {setup,call,run,select}=recipe(x,"family");
 const issue=(who,role,link,days=7)=>select("family_grant",school,lit(bid),q(who),lit(role),link,days,lit("QA family grant"));
 const list=select("family_list",school,lit(bid),"NULL",50);
 const cnt=()=>assert.equal(exec("SELECT count(*) FROM "+n+"school_bulletin_r25_family_grants"),"0");
 cnt();run(7,issue(9,"parent",q(60)),/R25_CONFIG_DENIED/);run(9,list,/R25_ADMIN_DENIED/);
 run(8,issue(62,"parent",q(60)),/R25_FAMILY_UNAVAILABLE/);run(8,issue(5,"student","NULL",8),/R25_FAMILY_GRANT_INVALID/);
 const recipients=select("recipient_options",school,lit(bid),"NULL",50);
 const options=JSON.parse(run(8,recipients));assert.deepEqual(options.map(v=>v.recipientId),[val(q(5)),val(q(9))]);assert.equal(options[0].parentLinkId,null);assert.equal(options[1].parentLinkId,val(q(60)));
 assert.deepEqual(JSON.parse(run(8,select("recipient_options",school,lit(bid),q(9),50))),[]);
 run(9,recipients,/R25_CONFIG_DENIED/);
 run(8,select("recipient_options",q(26),lit(bid),"NULL",50),/R25_ADMIN_SCOPE_MISMATCH/);
 assert.deepEqual(JSON.parse(run(8,issue(9,"parent",q(60))+"; "+recipients)).map(v=>v.recipientId),[val(q(5))]);
 assert.deepEqual(JSON.parse(exec(setup+" DELETE FROM public.parent_links WHERE id="+q(60)+"; "+call(8,recipients)+"ROLLBACK;")).map(v=>v.recipientId),[val(q(5))]);
 console.log("PASS R25 ADMIN RECIPIENT OPTIONS: current child and exact parent link, no duplicate grant");
 const granted=JSON.parse(run(8,issue(9,"parent",q(60))));uuid(granted.grantId);
 const items=JSON.parse(run(8,issue(9,"parent",q(60))+"; "+list));assert.equal(items.length,1);assert.equal(items[0].recipientId,val(q(9)));assert.equal(items[0].revokedAt,null);
 const gid="("+list.replace(/^SELECT /,"")+"->0->>'grantId')::uuid";
 const revokeCall=select("family_revoke",school,gid,lit("QA revoke"));
 const revoked=JSON.parse(run(8,issue(9,"parent",q(60))+"; "+revokeCall+"; "+list));assert.ok(revoked[0].revokedAt);
 run(8,issue(9,"parent",q(60))+"; "+revokeCall+"; "+issue(9,"parent",q(60)),/R25_FAMILY_GRANT_EXISTS/);
 cnt();assertAdminClosed(exec,"family");
 console.log("PASS R25 ADMIN FAMILY: exact recipient/parent link, recorded grants, revocation and no regrant");
}
export async function withAdminHttp(qa,exec,group,body,probe){
 const name=n=>pub+n;
 const denial=r=>assert.ok([400,401,403,404,409,422].includes(r.status),"Unexpected denial HTTP "+r.status+" "+String(r.data?.code??""));
 assertAdminClosed(exec,group);denial(await qa.rpc(8,name(probe.name),probe.args));
 exec("BEGIN; GRANT USAGE ON SCHEMA schoolnet_private TO authenticated; "+grant(group)+" NOTIFY pgrst,'reload schema'; COMMIT;");
 try{
  for(let i=0;i<30;i++){
   const r=await qa.rpc(8,name(probe.name),probe.args);
   if(r.status===200)break;
   assert.ok(r.status===404||r.data?.code==="PGRST202","Unexpected probe HTTP "+r.status+" "+String(r.data?.code??""));assert.ok(i<29);await new Promise(r=>setTimeout(r,500));
  }
  for(const who of [5,6,7,9,"anon","service"])denial(await qa.rpc(who,name(probe.name),probe.args));
  const call=async(endpoint,args)=>{const res=await qa.rpc(8,name(endpoint),args);assert.equal(res.status,200,"Admin "+endpoint+" HTTP "+res.status+" "+String(res.data?.code??""));return res.data;};
  const reject=async(who,endpoint,args)=>denial(await qa.rpc(who,name(endpoint),args));
  return await body(call,reject);
 }finally{exec("BEGIN; "+revoke(group)+" NOTIFY pgrst,'reload schema'; COMMIT;");assertAdminClosed(exec,group);}
}
export async function openScopeThroughHttp(x){
 const {qa,exec,school,period,cl,student,mandate,approver}=x;
 const args={p_school:val(school),p_period:val(period),p_class:val(cl),p_student:val(student),p_principal:val(mandate),p_approver:val(approver),p_configuration_version:1,p_days:7,p_reason:"QA HTTP scope and policy"};
 const list={p_school:val(school),p_after:null,p_limit:50};
 return withAdminHttp(qa,exec,"scope",async(call,reject)=>{
  assert.deepEqual(await call("scope_list",list),[]);
  const discover={...list,p_configuration_version:1};
  const contexts=await call("context_options",discover);assert.equal(contexts.length,1);assert.equal(contexts[0].principalId,args.p_principal);
  const students={...discover,p_curriculum:contexts[0].curriculumId,p_principal:args.p_principal};
  assert.deepEqual((await call("student_options",students)).map(v=>v.studentId),[args.p_student]);
  assert.deepEqual((await call("staff_options",list)).map(v=>v.userId),[args.p_approver]);
  await reject(7,"context_options",discover);await reject(7,"student_options",students);await reject("service","staff_options",list);
  await reject(8,"student_options",{...students,p_principal:"a1000000-0000-4000-8000-000000000099"});
  await reject(7,"open_scope",args);await reject(8,"open_scope",{...args,p_days:8});
  const result=await call("open_scope",args);uuid(result.scopeId);uuid(result.policyId);
  const rows=await call("scope_list",list);assert.equal(rows.length,1);assert.equal(rows[0].scopeId,result.scopeId);assert.equal(rows[0].policyId,result.policyId);assert.equal(rows[0].caseId,null);
  assert.deepEqual(await call("context_options",discover),[]);
  await reject(8,"open_scope",args);
  console.log("PASS R25 REAL ADMIN SCOPE: original JWT, committed scope and policy, exact read, no duplicate");
  return result;
 },{name:"scope_list",args:list});
}
export async function openCircuitThroughHttp(x){
 const {qa,exec,q,school,cid,registered,mode,revision=1,publisher=41}=x;
 const args={p_school:val(school),p_scope:registered,p_case:val(cid),p_case_version:3*revision,p_configuration_version:1,p_authorizer:val(q(mode==="simplified"?7:40)),p_publisher:val(q(mode==="simplified"?7:publisher)),p_days:7,p_reason:"QA HTTP roster and window"};
 const read={p_school:args.p_school,p_scope:registered};
 const list={p_school:args.p_school,p_after:null,p_limit:50};
 const scope=await withAdminHttp(qa,exec,"scope",async call=>{const rows=parseAdminPage("scope_list",await call("scope_list",list),{schoolId:args.p_school},null);const selected=rows.find(s=>s.scopeId===registered);assert.ok(selected);assert.equal(adminDocumentRevision(selected),revision);assert.equal(selected.caseState,"approved");return selected;},{name:"scope_list",args:list});
 return withAdminHttp(qa,exec,"circuit",async(call,reject)=>{
  const before=parseAdminCircuit(await call("circuit_read",read),scope);assert.equal(before.bindingId,null);assert.equal(adminCircuitActions(before,true).bind,true);
  await reject(7,"bind_open",args);await reject(8,"bind_open",{...args,p_days:0});await reject(8,"bind_open",{...args,p_case_version:args.p_case_version+3});
  assert.equal((await call("circuit_read",read)).bindingId,null);
  const result=await call("bind_open",args);uuid(result.bindingId);assert.ok(result.windowUntil);
  const row=parseAdminCircuit(await call("circuit_read",read),scope);assert.equal(adminCircuitActions(row,true).grant,true);assert.equal(row.bindingId,result.bindingId);assert.equal(row.windowUntil,result.windowUntil);assert.equal(row.mode,mode);assert.equal(row.caseVersion,args.p_case_version);
  await reject(8,"close_scope",{p_school:args.p_school,p_scope:registered,p_reason:"QA premature close"});
  console.log("PASS R25 REAL ADMIN CIRCUIT: original JWT, atomic roster and window, rollback invalid duration");
  return result;
 },{name:"circuit_read",args:read});
}
export async function grantFamilyThroughHttp(x){
 const {qa,exec,q,school,bid}=x;
 const list={p_school:val(school),p_binding:bid,p_after:null,p_limit:50};
 const grant=(who,role,link)=>({p_school:val(school),p_binding:bid,p_recipient:val(q(who)),p_role:role,p_link:link,p_days:7,p_reason:"QA HTTP family grant"});
 return withAdminHttp(qa,exec,"family",async(call,reject)=>{
  assert.deepEqual(await call("family_list",list),[]);
  const recipients=await call("recipient_options",list);assert.deepEqual(recipients.map(v=>v.recipientId),[val(q(5)),val(q(9))].sort());assert.equal(recipients.find(v=>v.recipientId===val(q(9))).parentLinkId,val(q(60)));assert.equal(recipients.find(v=>v.recipientId===val(q(5))).parentLinkId,null);
  await reject(7,"recipient_options",list);await reject("service","recipient_options",list);
  await reject(7,"family_grant",grant(9,"parent",val(q(60))));
  await reject(8,"family_grant",grant(62,"parent",val(q(60))));
  const parent=await call("family_grant",grant(9,"parent",val(q(60)))),student=await call("family_grant",grant(5,"student",null));
  const rows=await call("family_list",list);assert.equal(rows.length,2);assert.deepEqual(new Set(rows.map(r=>r.grantId)),new Set([parent.grantId,student.grantId]));
  assert.deepEqual(await call("recipient_options",list),[]);
  await reject(8,"family_grant",grant(9,"parent",val(q(60))));
  console.log("PASS R25 REAL ADMIN FAMILY: original JWT, exact student and parent grants before publication");
  return {pg:parent.grantId,sg:student.grantId};
 },{name:"family_list",args:list});
}
