import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {randomUUID,createHash} from "node:crypto";
import {spawn,spawnSync} from "node:child_process";
import {createClient} from "@supabase/supabase-js";
const credentials=JSON.parse(readFileSync(new URL("../s4d3l/.lab-credentials.local",import.meta.url),"utf8"));
const env=readFileSync(new URL("../../.env.s4d3l.local",import.meta.url),"utf8");
const api=env.match(/^VITE_SUPABASE_URL=(.+)$/m)?.[1],anon=env.match(/^VITE_SUPABASE_ANON_KEY=(.+)$/m)?.[1];
assert.equal(api,"http://127.0.0.1:55421");assert.ok(anon);assert.match(env,/^VITE_SCHOOLNET_S4G4B_LAB=1$/m);
const scope={p_school_id:"00000000-0000-4000-8000-000000000010",p_class_id:"00000000-0000-4000-8000-000000000030",p_period_id:"00000000-0000-4000-8000-000000000040"};
const math="00000000-0000-4000-8000-000000000050",fr="00000000-0000-4000-8000-000000000051";
async function http(path,token,body){
 const r=await fetch(api+path,{method:"POST",headers:{apikey:anon,Authorization:"Bearer "+token,"Content-Type":"application/json",Origin:"http://localhost:5174"},body:JSON.stringify(body),signal:AbortSignal.timeout(20000)});
 return {status:r.status,data:await r.json().catch(()=>null)};
}
function ok(r){assert.ok(r.status>=200&&r.status<300,"Expected 2xx, got "+r.status+" "+String(r.data?.code??"")+" "+String(r.data?.message??""));return r.data;}
function deny(r){assert.ok([400,401,403,404,409,422].includes(r.status),"Expected denial, got "+r.status);}
async function login(name){const d=ok(await http("/auth/v1/token?grant_type=password",anon,credentials[name]));assert.ok(d.access_token&&d.user?.id);return {id:d.user.id,jwt:d.access_token};}
const rpc=(u,n,b)=>http("/rest/v1/rpc/"+n,u.jwt,b);
test("S4-G.4-B: genuine local JWT submission, correction, resubmission and separated approval",async t=>{
 const [teacher,admin,decider,parent,student,other,visaUser,foreignAdmin,publisher,otherStudent,foreignStudent]=await Promise.all(["teacher","requester","decisionMaker","parent","studentA1","teacherB","visa","otherSchool","publisher","studentA3","studentB1"].map(login));
 const args={...scope,p_student_id:student.id};
 const read=u=>rpc(u,"schoolnet_bulletin_v2_prototype_pedagogical_case",args);
 const submit=(u,key=randomUUID())=>rpc(u,"schoolnet_bulletin_v2_prototype_principal_submit",{...args,p_idempotency_key:key});
 const save=(u,subject,expected,body)=>rpc(u,"schoolnet_bulletin_save_draft",{...args,p_subject_id:subject,p_expected_id:expected,p_body:body});
 let cid,firstMath,firstSnapshot,latestMath,firstHash,emissionSha;
 const family=u=>rpc(u,"schoolnet_v8_s4d8_my_documents",{});
 const document=u=>rpc(u,"schoolnet_v8_s4d7_read_document",{p_case_id:cid});
 const withdraw=(u,version,reason,key=randomUUID())=>rpc(u,"schoolnet_v8_s4d7_publication_transition",{p_case_id:cid,p_action:"publication_revoked",p_expected_version:version,p_idempotency_key:key,p_reason:reason});
 const visaRead=u=>rpc(u,"schoolnet_bulletin_v2_prototype_visa_controls",{p_case_id:cid});
 const emissionRead=u=>rpc(u,"schoolnet_bulletin_v2_prototype_emission_controls",{p_case_id:cid});
 const authorize=(u,version,sha,key=randomUUID())=>rpc(u,"schoolnet_bulletin_v2_prototype_authorize_visa",{p_case_id:cid,p_expected_version:version,p_pdf_sha256:sha,p_idempotency_key:key});
 const worker=()=>spawnSync(process.execPath,["scripts/schoolnet-v8-s4d6-private-pdf.mjs","--case-id",cid,"--pedagogical"],{encoding:"utf8",timeout:120000});
 const db=sql=>{
  const r=spawnSync("docker",["exec","-i","supabase_db_schoolnet_s4c3c35_full_auth_http_ci","psql","-X","-At","-U","postgres","-d","postgres","-v","ON_ERROR_STOP=1","-c",sql],{encoding:"utf8",timeout:20000});
  assert.equal(r.status,0,"Isolated SQL failed");return r.stdout.trim();
 };
 const BUCKET="schoolnet-v8-s4d6-private-lab";
 const decide=(u,action,version,reason=null)=>rpc(u,"schoolnet_bulletin_v2_prototype_pedagogical_decide",{p_case_id:cid,p_action:action,p_expected_version:version,p_idempotency_key:randomUUID(),p_reason:reason});
 const resubmit=(u,version)=>rpc(u,"schoolnet_bulletin_v2_prototype_principal_resubmit",{p_case_id:cid,p_expected_version:version,p_idempotency_key:randomUUID()});
 const gateway=spawn(process.execPath,["scripts/schoolnet-v8-s4d7-private-gateway.mjs"],{stdio:["ignore","pipe","pipe"]});
 t.after(()=>{gateway.kill();});
 await new Promise((resolve,reject)=>{
  const timer=setTimeout(()=>reject(Error("G5C_GATEWAY_TIMEOUT")),20000);
  gateway.stdout.on("data",b=>{if(String(b).includes("S4D7_LOCAL_PRIVATE_GATEWAY_READY")){clearTimeout(timer);resolve();}});
  gateway.once("exit",code=>{clearTimeout(timer);reject(Error("G5C_GATEWAY_EXIT_"+code));});
 });

 const adminPdf=async(u,action,version,sha=null)=>{
  const r=await fetch("http://127.0.0.1:55977/v8/s4g5/"+action+"/"+cid+"/"+version+(sha?"/"+sha:""),{method:action==="preview"?"GET":"POST",headers:{Authorization:"Bearer "+u.jwt,Origin:"http://localhost:5174"},signal:AbortSignal.timeout(150000)});
  return {status:r.status,headers:r.headers,data:Buffer.from(await r.arrayBuffer())};
 };
 await t.test("live role and class authorization",async()=>{
  const a=ok(await read(admin));assert.equal(a.case,null);assert.equal(a.canSubmit,false);assert.equal(a.canDecide,false);
  const p=ok(await read(teacher));assert.equal(p.canSubmit,true);assert.equal(p.canDecide,false);
  deny(await read(parent));deny(await read(student));deny(await read(other));deny(await submit(admin));deny(await submit(teacher));
 });
 await t.test("teacher saves own complete contributions",async()=>{
  firstMath=ok(await save(teacher,math,null,"Excellent travail fictif")).id;
  ok(await save(teacher,fr,null,"Bon travail fictif"));ok(await save(teacher,null,null,"Synthèse initiale fictive"));
  deny(await save(admin,math,firstMath,"Interdit"));
 });
 await t.test("principal submits exactly one immutable revision",async()=>{
  const key=randomUUID(),r=ok(await submit(teacher,key));cid=r.caseId;assert.equal(r.version,2);
  assert.equal(ok(await submit(teacher,key)).replayed,true);
  const v=ok(await read(decider));assert.equal(v.case.documentRevision,1);assert.equal(v.case.state,"submitted");assert.equal(v.canDecide,true);
  firstSnapshot=v.case.snapshot;
  assert.notEqual(worker().status,0,"Submitted case must not produce a PDF");
  assert.equal(firstSnapshot.comments.length,3);assert.equal("sourceEvidenceDigest" in firstSnapshot,false);
  deny(await decide(teacher,"approval_granted",2));deny(await decide(admin,"approval_granted",2));deny(await decide(decider,"correction_requested",2,null));
 });
 await t.test("separate reviewer requests a motivated correction",async()=>{
  const r=ok(await decide(decider,"correction_requested",2,"Préciser l'appréciation fictive"));assert.equal(r.version,3);
  const readback=ok(await read(teacher));assert.equal(readback.case.state,"correction_requested");
  assert.deepEqual(readback.case.snapshot,firstSnapshot);assert.equal(readback.case.history.at(-1).reason,"Préciser l'appréciation fictive");
  assert.equal((await resubmit(teacher,3)).status,422);
 });
 await t.test("new appreciation becomes a new submitted revision",async()=>{
  latestMath=ok(await save(teacher,math,firstMath,"Excellent travail fictif, précision ajoutée")).id;
  assert.deepEqual(ok(await read(admin)).case.snapshot,firstSnapshot);
  deny(await resubmit(admin,3));
  const r=ok(await resubmit(teacher,3));assert.equal(r.caseId,cid);assert.equal(r.version,5);
  const v=ok(await read(decider));assert.equal(v.case.documentRevision,2);assert.equal(v.case.history.length,5);
  assert.ok(v.case.snapshot.comments.some(c=>c.body==="Excellent travail fictif, précision ajoutée"));
  deny(await decide(decider,"approval_granted",2));
 });
 await t.test("approval is separate and cannot activate publication",async()=>{
  const r=ok(await decide(decider,"approval_granted",5));assert.equal(r.state,"approved");assert.equal(r.version,6);
  const v=ok(await read(admin));assert.equal(v.case.documentRevision,2);assert.equal(v.case.state,"approved");assert.equal(v.case.history.length,6);
  deny(await decide(decider,"publication_authorized",6));deny(await read(parent));deny(await read(student));
  assert.equal(ok(await visaRead(visaUser)).pdf,null);
  deny(await authorize(visaUser,6,"a".repeat(64)));
  deny(await rpc(decider,"schoolnet_bulletin_v2_prototype_transition",{p_case_id:cid,p_action:"publication_authorized",p_expected_version:6,p_idempotency_key:randomUUID(),p_reason:null}));
 });
 await t.test("approved revision generates one private PDF and immutable manifest",async()=>{
  assert.equal(ok(await emissionRead(decider)).canPrepare,true);
  assert.equal(ok(await emissionRead(visaUser)).canPrepare,false);
  assert.equal(ok(await emissionRead(admin)).canPrepare,false);
  for(const u of [teacher,parent,student,foreignAdmin])deny(await emissionRead(u));
  assert.equal((await adminPdf(admin,"prepare",6)).status,403);
  assert.equal((await adminPdf(decider,"prepare",5)).status,403);
  const first=await adminPdf(decider,"prepare",6);assert.equal(first.status,200,first.data.toString());assert.equal(JSON.parse(first.data.toString()).pdfPrepared,true);
  assert.equal(first.headers.get("access-control-allow-origin"),"http://localhost:5174");
  const repeated=worker();assert.equal(repeated.status,0);assert.match(repeated.stdout,/ALREADY_PREPARED/);
  assert.equal(db("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_pdf_artifacts"),"1");
  assert.equal(db("SELECT public::text FROM storage.buckets WHERE id='"+BUCKET+"'"),"false");
  assert.equal(db("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_publications"),"0");
  const manifest=JSON.parse(db("SELECT jsonb_build_object('path',object_path,'hash',pdf_sha256,'revision',document_revision,'bytes',bytes) FROM schoolnet_private.school_bulletin_v2_pdf_artifacts"));
  assert.equal(manifest.revision,2);firstHash=manifest.hash;
  assert.equal(ok(await emissionRead(decider)).canPrepare,false);
  for(const u of [decider,visaUser,publisher]){
   assert.equal(ok(await emissionRead(u)).canPreview,true);
   const preview=await adminPdf(u,"preview",6,firstHash);assert.equal(preview.status,200);
   assert.match(preview.headers.get("cache-control"),/no-store/);
   assert.equal(createHash("sha256").update(preview.data).digest("hex"),firstHash);
  }
  for(const u of [admin,teacher,parent,student,foreignAdmin])assert.equal((await adminPdf(u,"preview",6,firstHash)).status,403);
  assert.equal((await adminPdf(visaUser,"preview",5,firstHash)).status,403);
  assert.equal((await adminPdf(visaUser,"preview",6,"f".repeat(64))).status,403);
  // Read with the local worker service identity only for content verification.
  const status=spawnSync("supabase",["status","-o","env"],{cwd:"tests/s4c3c35-supabase-ci",encoding:"utf8",timeout:20000});
  assert.equal(status.status,0);
  const service=status.stdout.match(/^SERVICE_ROLE_KEY="?([^"\r\n]+)"?$/m)?.[1];assert.ok(service);
  const storage=createClient(api,service,{auth:{persistSession:false,autoRefreshToken:false}});
  const result=await storage.storage.from(BUCKET).download(manifest.path);assert.equal(result.error,null);
  const bytes=Buffer.from(await result.data.arrayBuffer());assert.equal(bytes.length,manifest.bytes);
  assert.equal(createHash("sha256").update(bytes).digest("hex"),manifest.hash);
  const raw=bytes.toString("latin1");
  const decoded=Array.from(raw.matchAll(/<([0-9a-f]*)> Tj ET/g),m=>Buffer.from(m[1],"hex").toString("latin1")).join(" ");
  assert.match(decoded,/Excellent travail fictif, précision ajoutée/);assert.match(decoded,/Synthèse initiale fictive/);assert.match(raw,/NON SIGNE/);
  for(const u of [teacher,admin,decider,parent,student,other,visaUser,foreignAdmin]){
   const direct=await fetch(api+"/storage/v1/object/authenticated/"+BUCKET+"/"+manifest.path,{headers:{apikey:anon,Authorization:"Bearer "+u.jwt},signal:AbortSignal.timeout(20000)});
   assert.equal(direct.ok,false);
  }
 });
 await t.test("visa eligibility is scoped to distinct role and exact private PDF",async()=>{
  const v=ok(await visaRead(visaUser));assert.equal(v.canAuthorize,true);assert.equal(v.pdf.sha256,firstHash);assert.equal(v.sourceReady,true);
  assert.deepEqual(Object.keys(v.pdf).sort(),["bytes","preparedAt","sha256"]);
  assert.equal(ok(await visaRead(admin)).canAuthorize,false);assert.equal(ok(await visaRead(decider)).canAuthorize,false);
  for(const u of [teacher,parent,student,foreignAdmin])deny(await visaRead(u));
  for(const u of [teacher,parent,student,admin,decider,foreignAdmin])deny(await authorize(u,6,firstHash));
  deny(await authorize(visaUser,5,firstHash));deny(await authorize(visaUser,6,"f".repeat(64)));
 });
 await t.test("source changed after approval blocks even a prepared PDF retry",async()=>{
  ok(await save(teacher,math,latestMath,"Appréciation modifiée après approbation"));
  const stale=worker();assert.notEqual(stale.status,0);
  assert.equal(ok(await visaRead(visaUser)).sourceReady,false);
  assert.equal(ok(await emissionRead(visaUser)).canPreview,false);
  deny(await authorize(visaUser,6,firstHash));
  assert.equal(db("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_pdf_artifacts"),"1");
  assert.equal(db("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_publications"),"0");
 });

 await t.test("reviewer reopens approved revision and preserves old PDF",async()=>{
  deny(await decide(visaUser,"correction_requested",6,"Corriger après approbation"));
  const r=ok(await decide(decider,"correction_requested",6,"Appréciation modifiée après approbation"));assert.equal(r.version,7);
  const next=ok(await resubmit(teacher,7));assert.equal(next.version,9);
  assert.equal(ok(await decide(decider,"approval_granted",9)).version,10);
  assert.equal(worker().status,0);
  assert.equal(db("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_pdf_artifacts"),"2");
  assert.equal(db("SELECT pdf_sha256 FROM schoolnet_private.school_bulletin_v2_pdf_artifacts WHERE document_revision=2"),firstHash);
 });
 await t.test("visa requires current grant, correct PDF and records one immutable event",async()=>{
  const v=ok(await visaRead(visaUser));assert.equal(v.version,10);assert.equal(v.documentRevision,3);assert.notEqual(v.pdf.sha256,firstHash);
  const sha=v.pdf.sha256,key=randomUUID();
  deny(await authorize(visaUser,10,firstHash));
  db("UPDATE schoolnet_private.school_bulletin_v2_grants SET revoked_at=now() WHERE user_id='"+visaUser.id+"' AND capability='authorize_publication'");
  assert.equal(ok(await visaRead(visaUser)).canAuthorize,false);
  deny(await authorize(visaUser,10,sha,key));
  db("UPDATE schoolnet_private.school_bulletin_v2_grants SET revoked_at=NULL WHERE user_id='"+visaUser.id+"' AND capability='authorize_publication'");
  const r=ok(await authorize(visaUser,10,sha,key));assert.equal(r.version,11);assert.equal(r.state,"authorized_for_publication");assert.equal(r.replayed,false);
  assert.equal(ok(await authorize(visaUser,10,sha,key)).replayed,true);
  deny(await authorize(visaUser,10,firstHash,key));
  const after=ok(await read(admin));assert.equal(after.case.state,"authorized_for_publication");assert.equal(after.case.history.length,11);
  assert.match(after.case.history.at(-1).reason,new RegExp("pdf_sha256="+sha+"$"));
  assert.equal(ok(await visaRead(visaUser)).canAuthorize,false);
  assert.equal(db("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_publications"),"0");
  deny(await read(parent));deny(await read(student));
  deny(await rpc(visaUser,"schoolnet_bulletin_v2_prototype_transition",{p_case_id:cid,p_action:"publication_executed",p_expected_version:11,p_idempotency_key:randomUUID(),p_reason:null}));
  const reopened=ok(await decide(decider,"correction_requested",11,"Retour en correction après visa fictif"));assert.equal(reopened.version,12);
  deny(await authorize(visaUser,10,sha,key));
  assert.equal(db("SELECT (publication_authorizer_id IS NULL)::text FROM schoolnet_private.school_bulletin_v2_cases WHERE id='"+cid+"'"),"true");
  assert.equal(db("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_pdf_artifacts"),"2");
  assert.equal(db("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_publications"),"0");
 });

 const emit=async(u,version,sha,key=randomUUID())=>{
  const r=await fetch("http://127.0.0.1:55977/v8/s4g5/publish/"+cid+"/"+version+"/"+sha+"/"+key,
   {method:"POST",headers:{Authorization:"Bearer "+u.jwt},signal:AbortSignal.timeout(30000)});
  return {status:r.status,data:await r.json().catch(()=>null)};
 };
 const file=async(u)=>{
  const r=await fetch("http://127.0.0.1:55977/v8/s4d7/bulletin/"+cid,{headers:{Authorization:"Bearer "+u.jwt},signal:AbortSignal.timeout(20000)});
  return {status:r.status,headers:r.headers,data:Buffer.from(await r.arrayBuffer())};
 };
 await t.test("new revision remains invisible to family until actual emission",async()=>{
  ok(await save(teacher,math,ok(await rpc(teacher,"schoolnet_bulletin_draft_current",{...args,p_subject_id:math})).draft.id,"Dernière appréciation fictive pour diffusion"));
  assert.equal(ok(await resubmit(teacher,12)).version,14);
  assert.equal(ok(await decide(decider,"approval_granted",14)).version,15);
  assert.equal(worker().status,0);
  const v=ok(await visaRead(visaUser));emissionSha=v.pdf.sha256;
  deny(await emit(publisher,15,emissionSha));
  assert.equal(ok(await authorize(visaUser,15,emissionSha)).version,16);
  assert.equal(ok(await emissionRead(publisher)).canPublish,true);
  assert.equal(ok(await emissionRead(visaUser)).canPublish,false);
  assert.deepEqual(ok(await family(parent)).documents,[]);assert.deepEqual(ok(await family(student)).documents,[]);
  deny(await document(parent));assert.equal((await file(student)).status,403);
  for(const u of [teacher,admin,decider,visaUser,foreignAdmin,parent,student])deny(await emit(u,16,emissionSha));
  deny(await emit(publisher,15,emissionSha));deny(await emit(publisher,16,"f".repeat(64)));
  deny(await rpc(publisher,"schoolnet_v8_s4d7_publication_transition",{p_case_id:cid,p_action:"publication_executed",p_expected_version:16,p_idempotency_key:randomUUID(),p_reason:null}));
  assert.equal(db("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_publications"),"0");
 });
 await t.test("revoked authority and changed private bytes prevent emission",async()=>{
  db("UPDATE schoolnet_private.school_bulletin_v2_grants SET revoked_at=now() WHERE user_id='"+visaUser.id+"' AND capability='authorize_publication'");
  deny(await emit(publisher,16,emissionSha));
  db("UPDATE schoolnet_private.school_bulletin_v2_grants SET revoked_at=NULL WHERE user_id='"+visaUser.id+"' AND capability='authorize_publication'");
  db("UPDATE schoolnet_private.school_bulletin_v2_grants SET revoked_at=now() WHERE user_id='"+publisher.id+"' AND capability='execute_publication'");
  deny(await emit(publisher,16,emissionSha));
  db("UPDATE schoolnet_private.school_bulletin_v2_grants SET revoked_at=NULL WHERE user_id='"+publisher.id+"' AND capability='execute_publication'");
  const status=spawnSync("supabase",["status","-o","env"],{cwd:"tests/s4c3c35-supabase-ci",encoding:"utf8",timeout:20000});
  assert.equal(status.status,0);
  const service=status.stdout.match(/^SERVICE_ROLE_KEY="?([^"\r\n]+)"?$/m)?.[1];assert.ok(service);
  const storage=createClient(api,service,{auth:{persistSession:false,autoRefreshToken:false}});
  const path=db("SELECT object_path FROM schoolnet_private.school_bulletin_v2_pdf_artifacts WHERE document_revision=4");
  const original=await storage.storage.from(BUCKET).download(path);assert.equal(original.error,null);
  const bytes=Buffer.from(await original.data.arrayBuffer());const altered=Buffer.from(bytes);altered[altered.length-10]^=1;
  try{
   assert.equal((await storage.storage.from(BUCKET).upload(path,altered,{upsert:true,contentType:"application/pdf"})).error,null);
   deny(await emit(publisher,16,emissionSha));
   assert.equal(db("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_publications"),"0");
  }finally{
   assert.equal((await storage.storage.from(BUCKET).upload(path,bytes,{upsert:true,contentType:"application/pdf"})).error,null);
  }
 });
 await t.test("concurrent source writer blocks emission until it releases the lock",async()=>{
  const writer=spawn("docker",["exec","-i","supabase_db_schoolnet_s4c3c35_full_auth_http_ci","psql","-X","-qAt","-U","postgres","-d","postgres","-v","ON_ERROR_STOP=1"],{stdio:["pipe","pipe","pipe"]});
  try{
   const ready=new Promise((resolve,reject)=>{
    const timeout=setTimeout(()=>reject(Error("G5C_WRITER_TIMEOUT")),10000);
    writer.stdout.on("data",b=>{if(String(b).includes("G5C_LOCK_HELD")){clearTimeout(timeout);resolve();}});
    writer.once("exit",code=>{clearTimeout(timeout);reject(Error("G5C_WRITER_EXIT_"+code));});
   });
   writer.stdin.write("BEGIN; LOCK TABLE public.assessment_submissions IN ROW EXCLUSIVE MODE; SELECT 'G5C_LOCK_HELD';\n");
   await ready;deny(await emit(publisher,16,emissionSha));
   assert.equal(db("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_publications"),"0");
  }finally{
   const closed=new Promise(resolve=>writer.once("exit",resolve));
   writer.stdin.end("ROLLBACK;\n");await closed;
  }
 });
 await t.test("authorized emission, exact private PDF and live family revocation",async()=>{
  const key=randomUUID(),r=ok(await emit(publisher,16,emissionSha,key));assert.equal(r.state,"published");assert.equal(r.version,17);
  assert.equal(ok(await emit(publisher,16,emissionSha,key)).replayed,true);
  const published=ok(await emissionRead(publisher));assert.equal(published.state,"published");assert.equal(published.canPublish,false);assert.equal(published.canWithdraw,true);assert.ok(published.publishedAt);
  assert.equal(ok(await emissionRead(admin)).canWithdraw,false);
  assert.equal((await adminPdf(publisher,"preview",17,emissionSha)).status,200);
  deny(await emit(publisher,16,emissionSha));assert.equal(db("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_publications"),"1");
  for(const u of [parent,student]){
   const docs=ok(await family(u)).documents;assert.equal(docs.length,1);assert.equal(docs[0].documentRevision,4);
   assert.equal(docs[0].pdfSha256,emissionSha);assert.equal("objectPath" in docs[0],false);
   assert.equal(ok(await document(u)).pdfSha256,emissionSha);
   const got=await file(u);assert.equal(got.status,200);assert.match(got.headers.get("cache-control"),/no-store/);
   assert.equal(createHash("sha256").update(got.data).digest("hex"),emissionSha);
  }
  for(const u of [otherStudent,foreignStudent,teacher,admin,decider,visaUser,publisher]){
   deny(await document(u));assert.equal((await file(u)).status,403);
  }
  assert.deepEqual(ok(await family(otherStudent)).documents,[]);assert.deepEqual(ok(await family(foreignStudent)).documents,[]);
  db("DELETE FROM public.parent_links WHERE parent_id='"+parent.id+"' AND student_id='"+student.id+"'");
  assert.deepEqual(ok(await family(parent)).documents,[]);deny(await document(parent));assert.equal((await file(parent)).status,403);
  assert.equal((await file(student)).status,200);
  db("INSERT INTO public.parent_links(parent_id,student_id) VALUES('"+parent.id+"','"+student.id+"')");
  assert.equal((await file(parent)).status,200);
  deny(await withdraw(admin,17,"Retrait fictif"));deny(await withdraw(publisher,17,null));
  assert.equal(ok(await withdraw(publisher,17,"Retrait du spécimen fictif")).state,"withdrawn");
  const removed=ok(await emissionRead(publisher));assert.equal(removed.state,"withdrawn");assert.equal(removed.canWithdraw,false);assert.equal(removed.canPreview,false);assert.ok(removed.withdrawnAt);
  assert.equal((await adminPdf(publisher,"preview",18,emissionSha)).status,403);
  for(const u of [student,parent]){
   assert.deepEqual(ok(await family(u)).documents,[]);deny(await document(u));assert.equal((await file(u)).status,403);
  }
  deny(await emit(publisher,16,emissionSha,key));
  assert.equal(db("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_publications WHERE withdrawn_at IS NOT NULL"),"1");
  assert.equal(db("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_pdf_artifacts"),"3");
 });

});
