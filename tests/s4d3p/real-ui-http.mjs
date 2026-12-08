import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {spawn,spawnSync} from "node:child_process";
import {createHash,randomUUID} from "node:crypto";

// Runs AFTER the S4-D.7 integration on the SAME disposable Supabase.
// A3 is withdrawn, A1 remains authorized with a real frozen approved snapshot.
const raw=readFileSync(new URL("../s4d3l/.lab-credentials.local",import.meta.url),"utf8");
const creds=JSON.parse(raw);
const env=readFileSync(new URL("../../.env.s4d3l.local",import.meta.url),"utf8");
const API=env.match(/^VITE_SUPABASE_URL=(.+)$/m)?.[1];
const ANON=env.match(/^VITE_SUPABASE_ANON_KEY=(.+)$/m)?.[1];
assert.equal(API,"http://127.0.0.1:55421");assert.ok(ANON);
const HOST="http://127.0.0.1:55977",ORIGIN="http://localhost:5174";
const DB="supabase_db_schoolnet_s4c3c35_full_auth_http_ci";
const HEX=/^[0-9a-f]{64}$/;
const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function sql(command,expectedFailure=false){
 const p=spawnSync("docker",["exec","-i",DB,"psql","-At","-X",
  "-U","postgres","-d","postgres","-v","ON_ERROR_STOP=1","-c",command],
  {encoding:"utf8",timeout:20_000});
 if(expectedFailure){assert.notEqual(p.status,0);return "";}
 assert.equal(p.status,0,"Disposable database test failed");
 return (p.stdout||"").trim();
}
async function login(info){
 const response=await fetch(API+"/auth/v1/token?grant_type=password",{
  method:"POST",headers:{apikey:ANON,"Content-Type":"application/json"},
  body:JSON.stringify(info),signal:AbortSignal.timeout(20_000),
 });
 assert.equal(response.status,200,"Disposable GoTrue login failed");
 const data=await response.json();return {jwt:data.access_token,id:data.user.id};
}
async function rpc(jwt,method,payload={}){
 const r=await fetch(API+"/rest/v1/rpc/"+method,{
  method:"POST",headers:{apikey:ANON,"Authorization":"Bearer "+jwt,
   "Content-Type":"application/json"},
  body:JSON.stringify(payload),signal:AbortSignal.timeout(20_000),
 });
 return {status:r.status,body:await r.json().catch(()=>null)};
}
function ok(r){assert.ok(r.status>=200&&r.status<300,"Expected 2xx got "+r.status);
 return r.body;}
function denied(r){assert.ok([400,401,403,404,409,422].includes(r.status),
 "Expected rejection got "+r.status);}
const list=jwt=>rpc(jwt,"schoolnet_v8_s4d8_my_documents");
const controls=(jwt,id)=>rpc(jwt,"schoolnet_v8_s4d8_admin_controls",{p_case_id:id});
const transition=(jwt,id,action,version,reason=null)=>rpc(jwt,
 "schoolnet_v8_s4d7_publication_transition",{
  p_case_id:id,p_action:action,p_expected_version:version,
  p_idempotency_key:randomUUID(),p_reason:reason,
 });
async function waitGateway(){
 const child=spawn(process.execPath,[
  "scripts/schoolnet-v8-s4d7-private-gateway.mjs",
 ],{cwd:new URL("../..",import.meta.url).pathname,stdio:["ignore","pipe","pipe"]});
 await new Promise((resolve,reject)=>{
  const timer=setTimeout(()=>reject(Error("S4D8_LOCAL_GATEWAY_START_TIMEOUT")),20_000);
  child.stdout.on("data",chunk=>{
   if(String(chunk).includes("S4D7_LOCAL_PRIVATE_GATEWAY_READY")){
    clearTimeout(timer);resolve();
   }
  });
  child.once("exit",code=>{
   clearTimeout(timer);reject(Error("S4D8_GATEWAY_EARLY_EXIT_"+code));
  });
 });
 return child;
}
async function gateway(method,path,jwt,origin=ORIGIN){
 const headers={Origin:origin};
 if(jwt)headers.Authorization="Bearer "+jwt;
 const r=await fetch(HOST+path,{
  method,headers,cache:"no-store",signal:AbortSignal.timeout(30_000),
 });
 const contentType=r.headers.get("content-type")||"";
 return {status:r.status,headers:r.headers,
  body:contentType.includes("application/pdf")?Buffer.from(await r.arrayBuffer()):
       contentType.includes("application/json")?await r.json():
       await r.text()};
}

test("S4-D.8: real UI read models and localhost CORS with JWT & private PDFs",async t=>{
 const admin=await login(creds.requester);
 const approver=await login(creds.decisionMaker);
 const parent=await login(creds.parent);
 const studentA1=await login(creds.studentA1);
 const studentA3=await login(creds.studentA3);
 const studentB=await login(creds.studentB1);
 const teacher=await login(creds.teacher);
 const caseA1=sql("SELECT c.id FROM schoolnet_private.school_bulletin_v2_cases c"+
  " JOIN public.profiles student ON student.id=c.student_id"+
  " WHERE student.full_name LIKE '%A1%' AND c.state='authorized_for_publication' LIMIT 1;");
 const caseA3=sql("SELECT c.id FROM schoolnet_private.school_bulletin_v2_cases c"+
  " JOIN public.profiles student ON student.id=c.student_id"+
  " WHERE student.full_name LIKE '%A3%' AND c.state='withdrawn' LIMIT 1;");
 assert.match(caseA1,UUID);assert.match(caseA3,UUID);
 let gatewayProcess;
 await t.test("no publication means no listing, revoked A3 never listed",async()=>{
  for(const [jwt,role] of [[parent.jwt,"parent"],[studentA1.jwt,"student"],
    [studentA3.jwt,"student"],[studentB.jwt,"student"]]){
   const rows=ok(await list(jwt));
   assert.equal(rows.viewerRole,role);assert.deepEqual(rows.documents,[]);
  }
  for(const jwt of [admin.jwt,approver.jwt,teacher.jwt])denied(await list(jwt));
  denied(await controls(parent.jwt,caseA1));
  denied(await controls(studentA1.jwt,caseA1));
  denied(await controls(approver.jwt,randomUUID()));
 });
 await t.test("admin readiness respects live scoped publication capability",async()=>{
  // S4-D.5 explicitly revoked the requester's sole submit mandate.
  // Even a school_admin role cannot read admin controls without a live grant.
  denied(await controls(admin.jwt,caseA1));
  const ready=ok(await controls(approver.jwt,caseA1));
  assert.equal(ready.version,4);assert.equal(ready.documentRevision,1);
  assert.equal(ready.canPrepare,true);assert.equal(ready.canPublish,false);
  assert.equal(ready.canWithdraw,false);
 });
 try{
  gatewayProcess=await waitGateway();
  await t.test("CORS preflight allows ONLY exact Vite localhost origin",async()=>{
   const opt=await fetch(HOST+"/v8/s4d7/bulletin/"+caseA1,{
    method:"OPTIONS",
    headers:{Origin:ORIGIN,"Access-Control-Request-Method":"GET",
     "Access-Control-Request-Headers":"authorization"},
    signal:AbortSignal.timeout(10_000),
   });
   assert.equal(opt.status,204);
   assert.equal(opt.headers.get("access-control-allow-origin"),ORIGIN);
   assert.match(opt.headers.get("access-control-allow-headers")||"",/Authorization/i);
   const malicious=await gateway("GET","/v8/s4d7/bulletin/"+caseA1,
    parent.jwt,"https://untrusted.example");
   assert.equal(malicious.status,403);
   assert.equal(malicious.headers.get("access-control-allow-origin"),null);
   const optPrepare=await fetch(HOST+"/v8/s4d8/prepare/"+caseA1,{
    method:"OPTIONS",headers:{Origin:ORIGIN,
     "Access-Control-Request-Method":"POST",
     "Access-Control-Request-Headers":"authorization"},
   });
   assert.equal(optPrepare.status,204);
   assert.match(optPrepare.headers.get("access-control-allow-methods")||"",/POST/);
  });
  await t.test("web UI could prepare PDF ONLY through authorized localhost server",async()=>{
   assert.equal((await gateway("POST","/v8/s4d8/prepare/"+caseA1,admin.jwt)).status,403);
   assert.equal((await gateway("POST","/v8/s4d8/prepare/"+caseA1,parent.jwt)).status,403);
   const prepared=await gateway("POST","/v8/s4d8/prepare/"+caseA1,approver.jwt);
   assert.equal(prepared.status,200);
   assert.deepEqual(prepared.body,{caseId:caseA1,pdfPrepared:true});
   const duplicate=await gateway("POST","/v8/s4d8/prepare/"+caseA1,approver.jwt);
   assert.equal(duplicate.status,200);
   const can=ok(await controls(approver.jwt,caseA1));
   assert.equal(can.pdfPrepared,true);assert.equal(can.canPublish,true);
   assert.equal(sql("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_pdf_artifacts"),"2");
   assert.equal((await gateway("GET","/v8/s4d7/bulletin/"+caseA1,parent.jwt)).status,403);
  });
  await t.test("publication makes only A1 visible to owner; not to unlinked parent",async()=>{
   denied(await transition(admin.jwt,caseA1,"publication_executed",4));
   const published=ok(await transition(approver.jwt,caseA1,"publication_executed",4));
   assert.equal(published.state,"published");assert.equal(published.version,5);
   const own=ok(await list(studentA1.jwt));
   assert.equal(own.documents.length,1);
   assert.equal(own.documents[0].caseId,caseA1);
   assert.equal(own.documents[0].studentId,studentA1.id);
   assert.equal(own.documents[0].documentRevision,1);
   assert.equal(own.documents[0].documentStatus,"published");
   assert.match(own.documents[0].pdfSha256,HEX);
   assert.ok(!Object.hasOwn(own.documents[0],"objectPath"));
   assert.deepEqual(ok(await list(parent.jwt)).documents,[]);
   assert.deepEqual(ok(await list(studentA3.jwt)).documents,[]);
   assert.deepEqual(ok(await list(studentB.jwt)).documents,[]);
  });
  await t.test("verified parent_links grants exactly A1, and download hash matches DB",async()=>{
   sql("INSERT INTO public.parent_links(parent_id,student_id) VALUES ('"+
    parent.id+"','"+studentA1.id+"');");
   const listing=ok(await list(parent.jwt)).documents;
   assert.equal(listing.length,1);assert.equal(listing[0].caseId,caseA1);
   const expected=listing[0].pdfSha256;
   for(const jwt of [parent.jwt,studentA1.jwt]){
    const response=await gateway("GET","/v8/s4d7/bulletin/"+caseA1,jwt);
    assert.equal(response.status,200);
    assert.equal(response.headers.get("access-control-allow-origin"),ORIGIN);
    assert.match(response.headers.get("cache-control")||"",/no-store/);
    assert.equal(response.headers.get("content-type"),"application/pdf");
    assert.ok(response.body.subarray(0,5).equals(Buffer.from("%PDF-")));
    assert.equal(createHash("sha256").update(response.body).digest("hex"),expected);
   }
   assert.equal((await gateway("GET","/v8/s4d7/bulletin/"+caseA1,studentB.jwt)).status,403);
  });
  await t.test("parent link removal and reactivation instantly change listing and PDF access",async()=>{
   sql("DELETE FROM public.parent_links WHERE parent_id='"+parent.id+
    "' AND student_id='"+studentA1.id+"';");
   assert.deepEqual(ok(await list(parent.jwt)).documents,[]);
   assert.equal((await gateway("GET","/v8/s4d7/bulletin/"+caseA1,parent.jwt)).status,403);
   assert.equal((await gateway("GET","/v8/s4d7/bulletin/"+caseA1,studentA1.jwt)).status,200);
   sql("INSERT INTO public.parent_links(parent_id,student_id) VALUES ('"+
    parent.id+"','"+studentA1.id+"');");
   assert.equal(ok(await list(parent.jwt)).documents.length,1);
  });
  await t.test("school suspension invalidates both parent and student lists",async()=>{
   sql("UPDATE public.schoolnet_school_memberships SET status='revoked',revoked_at=now()"+
    " WHERE user_id='"+studentA1.id+"' AND member_role='student';");
   assert.deepEqual(ok(await list(parent.jwt)).documents,[]);
   assert.deepEqual(ok(await list(studentA1.jwt)).documents,[]);
   assert.equal((await gateway("GET","/v8/s4d7/bulletin/"+caseA1,parent.jwt)).status,403);
   sql("UPDATE public.schoolnet_school_memberships SET status='active',revoked_at=NULL"+
    " WHERE user_id='"+studentA1.id+"' AND member_role='student';");
  });
  await t.test("UI admin withdraw requires restored explicit mandate, reason and version",async()=>{
   assert.equal(ok(await controls(approver.jwt,caseA1)).canWithdraw,false);
   denied(await transition(approver.jwt,caseA1,"publication_revoked",5,
    "Retrait fictif avec habilitation supprimée"));
   sql("UPDATE schoolnet_private.school_bulletin_v2_grants SET revoked_at=NULL"+
    " WHERE user_id='"+approver.id+"' AND capability='withdraw';");
   assert.equal(ok(await controls(approver.jwt,caseA1)).canWithdraw,true);
   denied(await transition(approver.jwt,caseA1,"publication_revoked",5,""));
   const withdrawn=ok(await transition(approver.jwt,caseA1,"publication_revoked",5,
    "Retrait simulé après contrôle administratif V8"));
   assert.equal(withdrawn.state,"withdrawn");assert.equal(withdrawn.version,6);
   assert.deepEqual(ok(await list(parent.jwt)).documents,[]);
   assert.deepEqual(ok(await list(studentA1.jwt)).documents,[]);
   for(const jwt of [parent.jwt,studentA1.jwt])
    assert.equal((await gateway("GET","/v8/s4d7/bulletin/"+caseA1,jwt)).status,403);
   const status=ok(await controls(approver.jwt,caseA1));
   assert.equal(status.state,"withdrawn");assert.equal(status.canPublish,false);
   assert.equal(status.canWithdraw,false);assert.ok(status.withdrawnAt);
   assert.equal(sql("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_events"+
    " WHERE case_id='"+caseA1+"' AND action='publication_revoked'"),"1");
   assert.equal(sql("SELECT count(*) FROM storage.objects"+
    " WHERE bucket_id='schoolnet-v8-s4d6-private-lab'"),"2");
  });
 }finally{
  if(gatewayProcess){gatewayProcess.kill("SIGTERM");}
 }
});
