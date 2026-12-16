// Stage/run only in CI. Pin and adapt the already-qualified fixture source,
// not the candidate SQL. No changes to original tests or deployed functions.
import assert from "node:assert/strict";
import {writeFileSync,unlinkSync} from "node:fs";
import {dirname,join} from "node:path";
import {fileURLToPath,pathToFileURL} from "node:url";
import {pinned,stage,once} from "./real-family-runtime-kit.mjs";
assert.equal(process.env.CI,"true");
if(process.argv[2]==="stage"){stage();}
else if(process.argv[2]==="run"){
 assert.ok(["simplified","advanced"].includes(process.env.SCHOOLNET_R25_PED_MODE));
 assert.equal(process.env.SCHOOLNET_R25_FULL_CIRCUIT,"true");
 pinned("tests/r25/pedagogical-api-disposable.mjs");
 pinned("src/features/official-documents/lib/r25PedagogicalModel.ts");
 let runner=pinned("tests/r25/pedagogical-writers-disposable.mjs"),helper=pinned("tests/r25/scoped-publication-disposable.mjs");
 const start=runner.indexOf("const id=process.env.SCHOOLNET_R25_PED_CONTAINER;"),end=runner.indexOf("const school=q(1)",start);
 assert.ok(start>=0&&end>start);
 runner=runner.slice(0,start)+'import {openLocalFixture} from "./real-family-runtime-kit.mjs";\nconst qa=await openLocalFixture();\nconst {exec,q,session,claims}=qa;\nconst read=p=>readFileSync(p,"utf8"),mig=p=>read("supabase/migrations/"+p),lit=s=>"\'"+String(s).replaceAll("\'","\'\'")+"\'";\n'+runner.slice(end);
 const ss=runner.indexOf("const session=n=>"),se=runner.indexOf("const owner=",ss);
 assert.ok(ss>=0&&se>ss);runner=runner.slice(0,ss)+runner.slice(se);
 const authStart=runner.indexOf("exec(\x60CREATE ROLE anon NOLOGIN;"),authEnd=runner.indexOf("const schema=read(",authStart);
 assert.ok(authStart>=0&&authEnd>authStart);runner=runner.slice(0,authStart)+runner.slice(authEnd);
 const fakeAuth='"INSERT INTO auth.users(id,email_confirmed_at) VALUES("+q(n)+",now()); INSERT INTO auth.sessions VALUES("+session(n)+","+q(n)+",now()+interval \'1 hour\'); INSERT INTO public.profiles';
 runner=once(runner,fakeAuth,'"INSERT INTO public.profiles');
 helper=once(helper,fakeAuth,'"INSERT INTO public.profiles');
 runner=once(runner,'const priorDef=exec(', 'exec("REVOKE ALL ON ALL TABLES IN SCHEMA public FROM PUBLIC,anon,authenticated,service_role;");\nconst priorDef=exec(');
 runner=once(runner,"import('./scoped-publication-disposable.mjs')","import('./.r25-real-publication-generated.mjs')");
 runner=once(runner," testPublication({exec,"," await testPublication({qa,exec,");
 runner=once(runner,'import {testScopeAdmin} from "./admin-lifecycle-disposable.mjs";','import {testScopeAdmin,openScopeThroughHttp} from "./admin-lifecycle-disposable.mjs";');
 runner=once(runner,'const registered=exec(owner(8,register));','const scopeOpened=await openScopeThroughHttp({qa,exec,school,period,cl,student,mandate,approver});\nconst registered=scopeOpened.scopeId;');
 runner=once(runner,'const pol=exec(owner(8,activate));','const pol=scopeOpened.policyId;');
 runner=once(runner,'openPedagogicalRecipe({exec,claims,lit,q,school,registered})','openPedagogicalRecipe({qa,exec,claims,lit,q,school,registered})');
 helper=once(helper,'import {testCircuitAdmin} from "./admin-lifecycle-disposable.mjs";','import {testCircuitAdmin,openCircuitThroughHttp} from "./admin-lifecycle-disposable.mjs";');
 helper=once(helper,' const bid=exec(owner(8,bind(authz,publisher)));',' const circuitOpened=await openCircuitThroughHttp({qa,exec,q,school,cid,registered,mode,revision});\n const bid=circuitOpened.bindingId;');
 helper=once(helper,' exec(owner(8,window));',' // Window already committed atomically by the real admin HTTP command.');
 helper=once(helper,'import {familyBefore,familyPublished,familyWithdrawn} from "./family-access-disposable.mjs";','import {familyBefore,familyPublished,familyWithdrawn,beforeWithdrawal} from "./real-family-runtime-checks.mjs";');
 helper=once(helper,"export function testPublication({exec,","export async function testPublication({qa,exec,");
 const storageStart=helper.indexOf(' exec("CREATE SCHEMA storage;'),storageEnd=helper.indexOf(' exec(cut(pdf,',storageStart);
 assert.ok(storageStart>=0&&storageEnd>storageStart);helper=helper.slice(0,storageStart)+helper.slice(storageEnd);
 // Keep all disconnected SQL tests intact. In the real runtime, replace the
 // fixture upload + owner/RPC preparation segment with actual Edge calls.
 helper=once(helper,'import {installPdfWorker,testPdfWorker} from "./pdf-worker-disposable.mjs";','import {installPdfWorker,testPdfWorker} from "./pdf-worker-disposable.mjs";\nimport {prepareThroughEdge} from "./real-pdf-preparation-checks.mjs";');
 const prepStart=helper.indexOf(' exec("INSERT INTO storage.objects('),prepEnd=helper.indexOf(' // Never permit a legacy artifact/visa',prepStart);
 assert.ok(prepStart>=0&&prepEnd>prepStart);
 helper=helper.slice(0,prepStart)+' const {manifest,visa,fp}=await prepareThroughEdge({qa,exec,lit,school,cid,rendered,path,revision});\n assert.equal(JSON.parse(exec(owner(7,write("register",fp)))).replayed,true);\n exec("BEGIN; UPDATE storage.objects SET version=\'00000000-0000-4000-8000-000000000077\'; "+claims(7)+write("visa",fp)+"; ROLLBACK;",/R25_PDF_OBJECT_CHANGED/);\n assert.equal(JSON.parse(exec(owner(7,write("visa",fp)))).replayed,true);\n'+helper.slice(prepEnd);
 helper=once(helper,' const family=familyBefore({exec,',' const family=await familyBefore({qa,path,exec,');
 helper=once(helper,' const familyAfter=familyPublished(family,published);',' const familyAfter=await familyPublished(family,published);');
 helper=once(helper,' const who=mode==="advanced"?8:publisher;\n assert.equal(JSON.parse(exec(owner(who,withdraw))).action,"withdrawn");',' const who=mode==="advanced"?8:publisher;\n await beforeWithdrawal(familyAfter,()=>assert.equal(JSON.parse(exec(owner(who,withdraw))).action,"withdrawn"));\n assert.equal(JSON.parse(exec(owner(who,withdraw))).action,"withdrawn");');
 helper=once(helper," familyWithdrawn(familyAfter);"," await familyWithdrawn(familyAfter);");
 // Use real operator HTTP calls for the committed publication. All original
 // SQL-only and temporary-ACL assertions ran in testOperatorCommand first.
 helper=once(helper,'import {testOperatorCommand} from "./operator-command-disposable.mjs";','import {testOperatorCommand} from "./operator-command-disposable.mjs";\nimport {publishThroughEdge} from "./real-publication-runtime-checks.mjs";');
 const pubStart=helper.indexOf(' const authorized=JSON.parse(exec(owner(authz,op("authorize",null,50,sha))));'),pubEnd=helper.indexOf(' const familyAfter=await familyPublished(family,published);',pubStart);
 assert.ok(pubStart>=0&&pubEnd>pubStart);
 helper=helper.slice(0,pubStart)+' const {authorized,requested,published}=await publishThroughEdge({qa,exec,owner,lit,school,cid,bid,mode,sha,revision});\n const close="SELECT schoolnet_private.r25_close_ped_scope("+school+","+lit(registered)+",\'QA terminal closure\')";\n'+helper.slice(pubEnd);
 helper=once(helper,' exec(owner(7,finalize()),/R25_RECEIPT_DENIED|R25_FINAL_TERMINAL/);\n','');
 helper=once(helper,'import {reopenProbe} from "./post-approval-reopen-disposable.mjs";','import {reopenProbe} from "./post-approval-reopen-disposable.mjs";\nimport {testReopeningHttp,verifyClosedReopeningHttp,testResubmissionHttp} from "./real-reopening-runtime-checks.mjs";\nimport {testRepublicationHttp} from "./real-republication-runtime-checks.mjs";');
 helper=once(helper," reopen.withdrawn(bid);"," const opening=await testReopeningHttp({qa,exec,school,cid,registered,ready,revision,bid});");
 helper=once(helper," testPostApprovalResubmit({exec,owner,claims,q,lit,school,cid,registered,ready,revision,bid,published,mode});"," testPostApprovalResubmit({exec,owner,claims,q,lit,school,cid,registered,ready,revision,bid,published,mode});\n await testResubmissionHttp({qa,exec,school,cid,registered,revision,bid,opening});\n await testRepublicationHttp({qa,exec,owner,lit,q,school,cid,registered,mode,revision,bid,oldPath:path,oldPdf:rendered,oldManifest:manifest,oldVisa:visa,oldFamily:familyAfter,verify});");
 helper=once(helper," reopen.closed();"," await verifyClosedReopeningHttp({qa,exec,school,registered,opening});");
 helper=once(helper,'AND document_revision=1"),historical);assert.equal(exec("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_snapshots WHERE r25_scope_id="+lit(registered)),"2");','AND document_revision=1"),historical);assert.equal(exec("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_snapshots WHERE r25_scope_id="+lit(registered)),"3");');
 helper=once(helper,'FROM "+e),"published,withdrawn");','FROM "+e),"published,withdrawn,published,withdrawn");');
 helper=once(helper,'FROM "+rr),"1");','FROM "+rr),"2");');
 helper=once(helper,'FROM "+b),"1");','FROM "+b),"2");');
 pinned("supabase/proposals/r25f2c3c_reopening_api_CANDIDATE_ONLY.sql");pinned("tests/r25/real-reopening-runtime-checks.mjs");
 pinned("supabase/proposals/r25f3a_republication_pdf_fence_CANDIDATE_ONLY.sql");pinned("tests/r25/real-republication-runtime-checks.mjs");
 const root=dirname(fileURLToPath(import.meta.url)),r=join(root,".r25-real-writers-generated.mjs"),h=join(root,".r25-real-publication-generated.mjs");
 const written=[];
 try{
  for(const [path,content] of [[r,runner],[h,helper]]){writeFileSync(path,content,{flag:"wx"});written.push(path);}
  await import(pathToFileURL(r).href);
  console.log("PASS R25 REAL SUPABASE FAMILY HTTP: "+process.env.SCHOOLNET_R25_PED_MODE+"; actual Auth/PostgREST/Storage/Edge, true pedagogical/document chain; actual rendered PDF, no hosted data or access.");
 }finally{for(const path of written.reverse())unlinkSync(path);}
}else throw Error("Use stage or run");
