import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {spawnSync} from "node:child_process";
import {randomUUID} from "node:crypto";

// Runs AFTER original S4-D.3l and S4-D.5 JWT tests in the same disposable Docker.
// NEVER writes PDFs or secrets to this repository and never contacts hosted Supabase.
const ROOT=new URL("../../",import.meta.url);
const raw=readFileSync(new URL("../s4d3l/.lab-credentials.local",import.meta.url),"utf8");
const credentials=JSON.parse(raw);
const env=readFileSync(new URL("../../.env.s4d3l.local",import.meta.url),"utf8");
const API=env.match(/^VITE_SUPABASE_URL=(.+)$/m)?.[1];
const ANON=env.match(/^VITE_SUPABASE_ANON_KEY=(.+)$/m)?.[1];
assert.equal(API,"http://127.0.0.1:55421");
assert.ok(ANON);
const DB="supabase_db_schoolnet_s4c3c35_full_auth_http_ci";
const BUCKET="schoolnet-v8-s4d6-private-lab";
const STUDENT="00000000-0000-4000-8000-0000000000b0";

function db(sql,fail=false){
 const r=spawnSync("docker",["exec","-i",DB,"psql","-At","-X",
  "-U","postgres","-d","postgres","-v","ON_ERROR_STOP=1","-c",sql],{
  encoding:"utf8",timeout:20_000,
 });
 if(fail){assert.notEqual(r.status,0,"Write must be refused");return;}
 assert.equal(r.status,0,"Disposable SQL failed");
 return r.stdout.trim();
}
function worker(caseId){
 return spawnSync(process.execPath,["scripts/schoolnet-v8-s4d6-private-pdf.mjs",
  "--case-id",caseId],{
  cwd:new URL("../..",import.meta.url).pathname,
  encoding:"utf8",timeout:120_000,
 });
}
async function auth(){
 const r=await fetch(API+"/auth/v1/token?grant_type=password",{
  method:"POST",headers:{"apikey":ANON,"Content-Type":"application/json"},
  body:JSON.stringify(credentials.requester),signal:AbortSignal.timeout(20_000),
 });
 const data=await r.json();assert.equal(r.status,200);
 assert.ok(data.access_token);return data.access_token;
}
function denied(status){assert.ok([400,401,403,404,409,422].includes(status),
 "Direct PDF request must be denied; received HTTP "+status);}
const object=(bucket,path)=>BUCKET+"/"+path;

test("S4-D.6: private PDF generated only from approved revision 2, no family visibility",async t=>{
 const schoolCase=db("SELECT c.id FROM schoolnet_private.school_bulletin_v2_cases c"+
  " JOIN public.profiles student ON student.id=c.student_id"+
  " WHERE c.state='authorized_for_publication' AND c.document_revision=2"+
  " AND student.full_name LIKE '%A3%' LIMIT 1;");
 assert.match(schoolCase,/^[0-9a-f-]{36}$/);
 const jwt=await auth();
 let path,record;
 await t.test("preflight refuses unknown or unapproved case",()=>{
  assert.notEqual(worker(randomUUID()).status,0);
 });
 await t.test("worker creates one private PDF and immutable manifest",()=>{
  const r=worker(schoolCase);
  assert.equal(r.status,0,"Trusted local PDF worker failed, safe diagnostic: "+
   ([...(r.stderr||"").matchAll(/(?:S4D6_[A-Z_]+|Error \[ERR_[A-Z_]+\]|TypeError: [^\n]{0,100}|SyntaxError: [^\n]{0,100})/g)]
    .map(match=>match[0]).slice(0,5).join(" | ")||"no-code"));
  assert.match(r.stdout,/S4D6_PRIVATE_PDF_PREPARED/);
  const raw=db("SELECT jsonb_build_object("+
   "'path',a.object_path,'sha256',a.pdf_sha256,'bytes',a.bytes,"+
   "'revision',a.document_revision,'sourceDigest',a.source_digest,"+
   "'snapshotId',a.snapshot_id,'caseId',a.case_id)"+
   " FROM schoolnet_private.school_bulletin_v2_pdf_artifacts a"+
   " WHERE a.case_id='"+schoolCase+"';");
  record=JSON.parse(raw);
  path=record.path;
  assert.equal(record.caseId,schoolCase);
  assert.equal(record.revision,2);
  assert.match(record.sha256,/^[0-9a-f]{64}$/);
  assert.match(record.sourceDigest,/^[0-9a-f]{64}$/);
  assert.match(path,/^00000000-0000-4000-8000-/);
  assert.ok(path.endsWith(".pdf"));
  assert.ok(record.bytes>700);
  assert.equal(db("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_pdf_artifacts"),"1");
  assert.equal(db("SELECT count(*) FROM storage.objects WHERE bucket_id='"+BUCKET+"'"),"1");
  assert.equal(db("SELECT public::text FROM storage.buckets WHERE id='"+BUCKET+"'"),"false");
 });
 await t.test("anon and authenticated clients cannot download private PDF",async()=>{
  for(const token of [ANON,jwt]){
   const r=await fetch(API+"/storage/v1/object/authenticated/"+BUCKET+"/"+path,{
    headers:{apikey:ANON,Authorization:"Bearer "+token},
    signal:AbortSignal.timeout(20_000),
   });
   denied(r.status);
   const signed=await fetch(API+"/storage/v1/object/sign/"+BUCKET+"/"+path,{
    method:"POST",headers:{apikey:ANON,Authorization:"Bearer "+token,
     "Content-Type":"application/json"},
    body:JSON.stringify({expiresIn:60}),signal:AbortSignal.timeout(20_000),
   });
   denied(signed.status);
  }
  const pub=await fetch(API+"/storage/v1/object/public/"+BUCKET+"/"+path,{
   signal:AbortSignal.timeout(20_000),
  });
  denied(pub.status);
 });
 await t.test("untrusted JWT cannot upload a forged PDF into private bucket",async()=>{
  const r=await fetch(API+"/storage/v1/object/"+BUCKET+"/unauthorized.pdf",{
   method:"POST",headers:{apikey:ANON,Authorization:"Bearer "+jwt,
    "Content-Type":"application/pdf"},
   body:Buffer.from("%PDF-1.4\nuntrusted\n"),signal:AbortSignal.timeout(20_000),
  });
  denied(r.status);
  assert.equal(db("SELECT count(*) FROM storage.objects WHERE bucket_id='"+BUCKET+"'"),"1");
 });
 await t.test("second worker call verifies same stored bytes, never overwrites",()=>{
  const r=worker(schoolCase);
  assert.equal(r.status,0);
  assert.match(r.stdout,/S4D6_PRIVATE_PDF_ALREADY_PREPARED/);
  assert.equal(db("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_pdf_artifacts"),"1");
  assert.equal(db("SELECT count(*) FROM storage.objects WHERE bucket_id='"+BUCKET+"'"),"1");
  assert.equal(db("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_events"+
   " WHERE case_id='"+schoolCase+"' AND action='publication_executed'"),"0");
  assert.equal(db("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_publications"),"0");
  assert.equal(db("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_cases"+
   " WHERE state='published'"),"0");
 });
 await t.test("historical PDF ledger cannot be rewritten or deleted even by db owner",()=>{
  db("UPDATE schoolnet_private.school_bulletin_v2_pdf_artifacts SET bytes=0"+
   " WHERE case_id='"+schoolCase+"'",true);
  db("DELETE FROM schoolnet_private.school_bulletin_v2_pdf_artifacts"+
   " WHERE case_id='"+schoolCase+"'",true);
  assert.equal(db("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_pdf_artifacts"),"1");
 });
 await t.test("a later change to frozen source blocks any further generation",()=>{
  const result=db("WITH changed AS (UPDATE public.assessment_submissions SET score=13"+
   " WHERE student_id=(SELECT student_id FROM schoolnet_private.school_bulletin_v2_cases"+
   " WHERE id='"+schoolCase+"') AND status='published' AND score=12 RETURNING 1)"+
   " SELECT count(*) FROM changed;");
  assert.equal(result,"1");
  const r=worker(schoolCase);
  assert.notEqual(r.status,0);
  assert.equal(db("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_pdf_artifacts"),"1");
  assert.equal(db("SELECT count(*) FROM storage.objects WHERE bucket_id='"+BUCKET+"'"),"1");
 });
});
