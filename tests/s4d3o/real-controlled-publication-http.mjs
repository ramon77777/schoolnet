import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {spawn,spawnSync} from "node:child_process";
import {randomUUID,createHash} from "node:crypto";
const creds=JSON.parse(readFileSync(
 new URL("../s4d3l/.lab-credentials.local",import.meta.url),"utf8"));
const env=readFileSync(new URL("../../.env.s4d3l.local",import.meta.url),"utf8");
const API=env.match(/^VITE_SUPABASE_URL=(.+)$/m)?.[1];
const ANON=env.match(/^VITE_SUPABASE_ANON_KEY=(.+)$/m)?.[1];
assert.equal(API,"http://127.0.0.1:55421");
assert.ok(ANON);
const DB="supabase_db_schoolnet_s4c3c35_full_auth_http_ci";
const BUCKET="schoolnet-v8-s4d6-private-lab";
const DOWNLOAD="http://127.0.0.1:55977/v8/s4d7/bulletin/";
const CASEID=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
function sql(command,shouldFail=false){
 const r=spawnSync("docker",["exec","-i",DB,"psql","-At","-X","-U","postgres",
  "-d","postgres","-v","ON_ERROR_STOP=1","-c",command],
  {encoding:"utf8",timeout:20_000});
 if(shouldFail){assert.notEqual(r.status,0,"Direct write should be blocked");return "";}
 assert.equal(r.status,0,"Isolated PostgreSQL query failed");
 return (r.stdout||"").trim();
}
function worker(caseId){
 return spawnSync(process.execPath,[
  "scripts/schoolnet-v8-s4d6-private-pdf.mjs","--case-id",caseId
 ],{cwd:new URL("../..",import.meta.url).pathname,encoding:"utf8",timeout:120_000});
}
async function signin(user){
 const r=await fetch(API+"/auth/v1/token?grant_type=password",{
  method:"POST",headers:{apikey:ANON,"Content-Type":"application/json"},
  body:JSON.stringify(user),signal:AbortSignal.timeout(20_000),
 });
 const body=await r.json();assert.equal(r.status,200,"Local JWT sign-in failed");
 assert.ok(body.access_token);
 return {id:body.user.id,jwt:body.access_token};
}
async function rpc(jwt,name,body){
 const r=await fetch(API+"/rest/v1/rpc/"+name,{
  method:"POST",headers:{apikey:ANON,Authorization:"Bearer "+jwt,
    "Content-Type":"application/json"},
  body:JSON.stringify(body),signal:AbortSignal.timeout(20_000),
 });
 return {status:r.status,data:await r.json().catch(()=>null)};
}
function ok(r){
 assert.ok(r.status>=200&&r.status<300,"Expected 2xx, received "+r.status+
  " / "+String(r.data?.code||""));
 return r.data;
}
function denied(r){
 assert.ok([400,401,403,404,409,422].includes(r.status),
   "Expected access denial, received "+r.status);
}
const read=(jwt,caseId)=>rpc(jwt,"schoolnet_v8_s4d7_read_document",{
 p_case_id:caseId,
});
const change=(jwt,caseId,action,version,key=randomUUID(),reason=null)=>
 rpc(jwt,"schoolnet_v8_s4d7_publication_transition",{
  p_case_id:caseId,p_action:action,p_expected_version:version,
  p_idempotency_key:key,p_reason:reason,
 });
async function gatewayStart(){
 const child=spawn(process.execPath,[
  "scripts/schoolnet-v8-s4d7-private-gateway.mjs"
 ],{cwd:new URL("../..",import.meta.url).pathname,stdio:["ignore","pipe","pipe"]});
 await new Promise((resolve,reject)=>{
  const timeout=setTimeout(()=>reject(Error("S4D7_LOCAL_GATEWAY_START_TIMEOUT")),20000);
  const ready=buf=>{
   if(String(buf).includes("S4D7_LOCAL_PRIVATE_GATEWAY_READY")){
    clearTimeout(timeout);resolve();
   }
  };
  child.stdout.on("data",ready);
  child.once("exit",code=>{
   clearTimeout(timeout);
   reject(Error("S4D7_LOCAL_GATEWAY_EARLY_EXIT_"+code));
  });
 });
 return child;
}
async function file(jwt,caseId){
 const headers=jwt?{Authorization:"Bearer "+jwt}:{};
 const r=await fetch(DOWNLOAD+caseId,{
  method:"GET",headers,signal:AbortSignal.timeout(20_000),
 });
 return {status:r.status,headers:r.headers,data:Buffer.from(await r.arrayBuffer())};
}

test("S4-D.7: REAL JWT publication, private family PDF and immediate withdrawal",async t=>{
 const requester=await signin(creds.requester);
 const approver=await signin(creds.decisionMaker);
 const parent=await signin(creds.parent);
 const student=await signin(creds.studentA3);
 const otherStudent=await signin(creds.studentA1);
 const foreignStudent=await signin(creds.studentB1);
 const teacher=await signin(creds.teacher);

 const caseId=sql("SELECT c.id FROM schoolnet_private.school_bulletin_v2_cases c"+
  " JOIN public.profiles pupil ON pupil.id=c.student_id"+
  " WHERE pupil.full_name LIKE '%A3%' AND c.state='authorized_for_publication'"+
  " AND c.document_revision=2 LIMIT 1;");
 assert.match(caseId,CASEID);
 const original=sql("SELECT row_version FROM schoolnet_private.school_bulletin_v2_cases"+
  " WHERE id='"+caseId+"';");
 assert.equal(original,"7");
 let sha;
 await t.test("no approval shortcut: missing mandate, missing PDF, unpublished access",async()=>{
  denied(await change(requester.jwt,caseId,"publication_executed",7));
  denied(await change(approver.jwt,caseId,"publication_executed",7));
  denied(await read(parent.jwt,caseId));
  denied(await read(student.jwt,caseId));
  denied(await read(teacher.jwt,caseId));
  assert.equal(sql("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_publications"),"0");
 });
 await t.test("private A4 PDF is prepared once by trusted local worker",()=>{
  const w=worker(caseId);
  assert.equal(w.status,0,"S4D7_APPROVED_PDF_PREPARATION_FAILED");
  assert.match(w.stdout,/S4D6_PRIVATE_PDF_PREPARED/);
  assert.equal(sql("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_pdf_artifacts"),"1");
  assert.equal(sql("SELECT count(*) FROM storage.objects WHERE bucket_id='"+BUCKET+"'"),"1");
  assert.equal(sql("SELECT public::text FROM storage.buckets WHERE id='"+BUCKET+"'"),"false");
  sha=sql("SELECT pdf_sha256 FROM schoolnet_private.school_bulletin_v2_pdf_artifacts"+
    " WHERE case_id='"+caseId+"';");
  assert.match(sha,/^[0-9a-f]{64}$/);
 });
 const publishKey=randomUUID();
 await t.test("only explicitly mandated actor publishes approved and authorized revision",async()=>{
  denied(await change(requester.jwt,caseId,"publication_executed",7));
  denied(await change(teacher.jwt,caseId,"publication_executed",7));
  const result=ok(await change(approver.jwt,caseId,"publication_executed",7,publishKey));
  assert.equal(result.state,"published");assert.equal(result.version,8);
  const replay=ok(await change(approver.jwt,caseId,"publication_executed",7,publishKey));
  assert.equal(replay.replayed,true);
  denied(await change(approver.jwt,caseId,"publication_executed",7));
  const r=sql("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_publications"+
   " WHERE case_id='"+caseId+"' AND withdrawn_at IS NULL;");
  assert.equal(r,"1");
  assert.equal(sql("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_events"+
   " WHERE case_id='"+caseId+"' AND action='publication_executed'"),"1");
 });
 await t.test("reader JWT authorization uses current parent_links, school and pupil",async()=>{
  const p=ok(await read(parent.jwt,caseId));
  assert.equal(p.documentRevision,2);
  assert.equal(p.documentStatus,"published");
  assert.equal(p.pdfSha256,sha);
  assert.equal(ok(await read(student.jwt,caseId)).studentId,student.id);
  for(const jwt of [requester.jwt,approver.jwt,teacher.jwt,otherStudent.jwt,foreignStudent.jwt]){
   denied(await read(jwt,caseId));
  }
  denied(await rpc(parent.jwt,"schoolnet_v8_s4d7_read_document",{
   p_case_id:randomUUID(),
  }));
 });
 let gateway;
 try{
  gateway=await gatewayStart();
  await t.test("private gateway serves checksum-verified PDF, never a signed Storage URL",async()=>{
   for(const jwt of [null,requester.jwt,otherStudent.jwt,foreignStudent.jwt,teacher.jwt]){
    const response=await file(jwt,caseId);
    assert.equal(response.status,403);
   }
   for(const jwt of [parent.jwt,student.jwt]){
    const response=await file(jwt,caseId);
    assert.equal(response.status,200);
    assert.equal(response.headers.get("content-type"),"application/pdf");
    assert.match(response.headers.get("cache-control")||"",/no-store/);
    assert.match(response.headers.get("content-disposition")||"",/attachment/);
    assert.ok(response.data.subarray(0,5).equals(Buffer.from("%PDF-")));
    assert.equal(createHash("sha256").update(response.data).digest("hex"),sha);
   }
   // No direct access to Storage, even for a published family PDF.
   const path=sql("SELECT object_path FROM schoolnet_private.school_bulletin_v2_pdf_artifacts"+
    " WHERE case_id='"+caseId+"';");
   const direct=await fetch(API+"/storage/v1/object/authenticated/"+BUCKET+"/"+path,{
    headers:{apikey:ANON,Authorization:"Bearer "+parent.jwt},
    signal:AbortSignal.timeout(15_000),
   });
   denied({status:direct.status});
   const sign=await fetch(API+"/storage/v1/object/sign/"+BUCKET+"/"+path,{
    method:"POST",headers:{apikey:ANON,Authorization:"Bearer "+parent.jwt,
     "Content-Type":"application/json"},body:JSON.stringify({expiresIn:120}),
    signal:AbortSignal.timeout(15_000),
   });
   denied({status:sign.status});
  });
  await t.test("removing parent_links revokes same valid JWT immediately",async()=>{
   const n=sql("WITH removed AS (DELETE FROM public.parent_links"+
    " WHERE parent_id='"+parent.id+"' AND student_id='"+student.id+"'"+
    " RETURNING 1) SELECT count(*) FROM removed;");
   assert.equal(n,"1");
   denied(await read(parent.jwt,caseId));
   assert.equal((await file(parent.jwt,caseId)).status,403);
   assert.equal((await file(student.jwt,caseId)).status,200);
   sql("INSERT INTO public.parent_links(parent_id,student_id) VALUES ('"+
    parent.id+"','"+student.id+"');");
   assert.equal((await file(parent.jwt,caseId)).status,200);
  });
  await t.test("suspending student's membership revokes student AND parent immediately",async()=>{
   sql("UPDATE public.schoolnet_school_memberships"+
     " SET status='revoked',revoked_at=now() WHERE user_id='"+student.id+"'"+
     " AND member_role='student';");
   denied(await read(parent.jwt,caseId));
   denied(await read(student.jwt,caseId));
   assert.equal((await file(parent.jwt,caseId)).status,403);
   assert.equal((await file(student.jwt,caseId)).status,403);
   sql("UPDATE public.schoolnet_school_memberships"+
     " SET status='active',revoked_at=NULL WHERE user_id='"+student.id+"'"+
     " AND member_role='student';");
  });
  const withdrawKey=randomUUID();
  await t.test("withdrawal reason, distinct mandate and immutable audit",async()=>{
   denied(await change(requester.jwt,caseId,"publication_revoked",8,randomUUID(),
    "Retrait fictif dû à une correction"));
   denied(await change(approver.jwt,caseId,"publication_revoked",8,randomUUID(),""));
   const r=ok(await change(approver.jwt,caseId,"publication_revoked",8,withdrawKey,
    "Retrait fictif du document de laboratoire"));
   assert.equal(r.state,"withdrawn");assert.equal(r.version,9);
   assert.equal(ok(await change(approver.jwt,caseId,"publication_revoked",8,withdrawKey)).replayed,true);
   assert.equal(sql("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_publications"+
    " WHERE case_id='"+caseId+"' AND withdrawn_at IS NOT NULL"),"1");
   assert.equal(sql("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_events"+
    " WHERE case_id='"+caseId+"' AND action='publication_revoked'"+
    " AND reason='Retrait fictif du document de laboratoire'"),"1");
   sql("UPDATE schoolnet_private.school_bulletin_v2_publications SET artifact_ref='wrong'"+
     " WHERE case_id='"+caseId+"';",true);
  });
  await t.test("withdrawn document inaccessible to family and cannot be republished",async()=>{
   denied(await read(parent.jwt,caseId));
   denied(await read(student.jwt,caseId));
   assert.equal((await file(parent.jwt,caseId)).status,403);
   assert.equal((await file(student.jwt,caseId)).status,403);
   denied(await change(approver.jwt,caseId,"publication_executed",9));
   assert.equal(sql("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_events"+
    " WHERE case_id='"+caseId+"' AND action='publication_executed'"),"1");
   assert.equal(sql("SELECT count(*) FROM storage.objects WHERE bucket_id='"+BUCKET+"'"),"1");
  });
  await t.test("revoking withdrawal mandate also blocks replay on old JWT",async()=>{
   sql("UPDATE schoolnet_private.school_bulletin_v2_grants SET revoked_at=now()"+
    " WHERE school_id=(SELECT school_id FROM schoolnet_private.school_bulletin_v2_cases"+
    " WHERE id='"+caseId+"') AND user_id='"+approver.id+"'"+
    " AND capability='withdraw';");
   denied(await change(approver.jwt,caseId,"publication_revoked",8,withdrawKey));
   assert.equal(sql("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_events"+
    " WHERE case_id='"+caseId+"' AND action='publication_revoked'"),"1");
  });
 }finally{
  if(gateway){gateway.kill("SIGTERM");}
 }
});
