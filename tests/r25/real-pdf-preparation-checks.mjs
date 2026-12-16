// Actual preparation Edge creates the only object, with no fixture upload.
// Independent Node renderer produces the expected bytes; all lifecycle steps
// are genuine Auth/PostgREST/Storage/Edge calls in the disposable project.
import assert from "node:assert/strict";
import {pdfWorkerName,pdfWorkerFunctions,pdfWorkerTable,grantPdfWorker,revokePdfWorker,assertPdfWorkerClosed} from "./pdf-worker-disposable.mjs";
const deny=r=>assert.ok([400,401,403,404,409,422].includes(r.status),"Unexpected HTTP "+r.status+" "+String(r.data?.code??""));
export async function prepareThroughEdge({qa,exec,lit,school,cid,rendered,path,revision=1,prior=null,onPrepared=async()=>{}}){
 const caseVersion=3*revision;
 const n="schoolnet_private.",a=n+"school_bulletin_v2_pdf_artifacts",v=n+"school_bulletin_v2_pilot_visas";
 const input={schoolId:school.slice(1,-1),caseId:cid.slice(1,-1),caseVersion,action:"prepare"};
 const edge=(who=7,body=input,opts={})=>qa.callEdge(who,body,{name:"schoolnet-r25-pdf-preparation-local-qa",...opts});
 const absoluteCounts=()=>JSON.parse(exec("SELECT jsonb_build_object('reservation',(SELECT count(*) FROM "+pdfWorkerTable+"),'objects',(SELECT count(*) FROM storage.objects),'manifest',(SELECT count(*) FROM "+a+"),'visa',(SELECT count(*) FROM "+v+"))"));
 const empty={reservation:0,objects:0,manifest:0,visa:0};
 const baseline=prior===null?empty:{reservation:1,objects:1,manifest:1,visa:1};
 assert.deepEqual(absoluteCounts(),baseline);
 const counts=()=>{const x=absoluteCounts();return Object.fromEntries(Object.keys(baseline).map(k=>[k,x[k]-baseline[k]]));};
 const checked=async(body,who=7)=>{const r=await edge(who,body);assert.equal(r.status,200,"PDF Edge "+body.action+" HTTP "+r.status);assert.match(r.headers.get("cache-control")??"",/private, no-store/);return r.json();};
 const auth=qa.user(7).claims;
 const src={p_school:input.schoolId,p_case:input.caseId,p_version:caseVersion,p_action:"source",p_actor:auth.sub,p_session:auth.session_id,p_exp:auth.exp,p_sha:null,p_bytes:null,p_fingerprint:null,p_content:null};
 assertPdfWorkerClosed(exec);assert.deepEqual(counts(),empty);deny(await qa.rpc("service",pdfWorkerName,src));
 exec("BEGIN; GRANT USAGE ON SCHEMA schoolnet_private TO service_role; "+grantPdfWorker+" NOTIFY pgrst,'reload schema'; COMMIT;");
 try{
  for(let i=0;i<30;i++){const r=await qa.rpc("service",pdfWorkerName,src);if(r.status===200)break;assert.ok(r.status===404||r.data?.code==="PGRST202");assert.ok(i<29);await new Promise(r=>setTimeout(r,500));}
  for(const who of [7,6,5,"anon"])deny(await qa.rpc(who,pdfWorkerName,src));
  assert.equal((await edge(7,input,{name:"schoolnet-r25-pdf-preparation-closed"})).status,403);
  assert.equal((await edge(7,input,{raw:true,method:"OPTIONS"})).status,204);
  assert.equal((await edge(7,input,{raw:true,origin:"https://evil.invalid"})).status,403);
  for(const who of [null,"bad"])assert.equal((await edge(who)).status,401);
  for(const who of [5,6,8,9,40,41,62])deny(await edge(who));
  deny(await edge(7,{...input,caseVersion:caseVersion+1}));deny(await edge(7,{...input,actorId:auth.sub}));deny(await edge(7,{...input,p_content:"fake"}));
  const status=await checked({...input,action:"status"});assert.deepEqual(status,{caseId:input.caseId,caseVersion,artifactId:null,visaId:null,sha256:null,bytes:null,specimenOnly:true});
  const session=qa.session(7),priorSessionExpiry=exec("SELECT coalesce(not_after::text,'NULL') FROM auth.sessions WHERE id="+session);
  exec("UPDATE auth.sessions SET not_after=clock_timestamp()-interval '1 minute' WHERE id="+session);
  try{deny(await edge());}finally{exec("UPDATE auth.sessions SET not_after="+(priorSessionExpiry==="NULL"?"NULL":lit(priorSessionExpiry)+"::timestamptz")+" WHERE id="+session);}
  const score=exec("SELECT score FROM public.assessment_submissions");assert.match(score,/^\d+(\.\d+)?$/);assert.notEqual(Number(score),15);
  exec("UPDATE public.assessment_submissions SET score=15;");
  try{deny(await edge());assert.deepEqual(counts(),empty);}finally{exec("UPDATE public.assessment_submissions SET score="+score+";");}
  // No data is written if the private bucket's policy is invalid.
  exec("UPDATE storage.buckets SET public=true WHERE id='schoolnet-v2-pilot-private-pdf';");
  try{deny(await edge());assert.deepEqual(counts(),empty);}finally{exec("UPDATE storage.buckets SET public=false WHERE id='schoolnet-v2-pilot-private-pdf';");}
  const manifest=await checked(input);assert.equal(manifest.action,"register");assert.equal(manifest.replayed,false);assert.equal(manifest.visaId,null);
  assert.equal(manifest.sha256,rendered.sha256);assert.equal(manifest.bytes,rendered.bytes.length);
  assert.deepEqual(counts(),{reservation:1,objects:1,manifest:1,visa:0});
  assert.equal(exec("SELECT count(*) FROM storage.objects o JOIN "+pdfWorkerTable+" r ON r.case_id="+cid+" WHERE r.document_revision="+revision+" AND o.name="+lit(path)+" AND o.created_at>=r.created_at"),"1");
  const fp=exec("SELECT schoolnet_private.s4g6b_object_fingerprint("+lit(path)+","+rendered.bytes.length+")");
  assert.match(fp,/^[a-f0-9]{64}$/);
  const replay=await checked(input);assert.equal(replay.replayed,true);assert.equal(replay.artifactId,manifest.artifactId);
  assert.equal(exec("SELECT schoolnet_private.s4g6b_object_fingerprint("+lit(path)+","+rendered.bytes.length+")"),fp);
  const preview={...input,action:"preview",artifactId:manifest.artifactId,sha256:manifest.sha256,bytes:manifest.bytes};
  const raw=await edge(7,preview);assert.equal(raw.status,200);assert.equal(raw.headers.get("content-type"),"application/pdf");assert.match(raw.headers.get("content-disposition")??"",new RegExp("R"+revision+"\\.pdf"));assert.match(raw.headers.get("cache-control"),/no-store/);assert.deepEqual(Buffer.from(await raw.arrayBuffer()),rendered.bytes);
  await qa.assertPrivate(7,path);await qa.assertPrivate(5,path);
  for(const who of [5,6,8,40,41])deny(await edge(who,preview));
  deny(await edge(7,{...preview,sha256:"a".repeat(64),action:"visa"}));
  deny(await edge(7,{...preview,artifactId:"a1000000-0000-4000-8000-000000000099",action:"visa"}));
  assert.deepEqual(counts(),{reservation:1,objects:1,manifest:1,visa:0});
  await onPrepared({manifest,preview});
  if(prior!==null){deny(await edge(7,{...input,caseVersion:3*(revision-1)}));deny(await edge(7,{...preview,artifactId:prior.artifactId,sha256:prior.sha256,bytes:prior.bytes,action:"visa"}));}
  const visa=await checked({...preview,action:"visa"});assert.equal(visa.action,"visa");assert.ok(visa.visaId);assert.equal(visa.replayed,false);assert.equal(visa.artifactId,manifest.artifactId);
  const after=await checked({...preview,action:"visa"});assert.equal(after.replayed,true);assert.equal(after.visaId,visa.visaId);
  const again=await edge(7,preview);assert.equal(again.status,200);assert.deepEqual(Buffer.from(await again.arrayBuffer()),rendered.bytes);
  assert.equal(exec("SELECT schoolnet_private.s4g6b_object_fingerprint("+lit(path)+","+rendered.bytes.length+")"),fp);
  assert.deepEqual(counts(),{reservation:1,objects:1,manifest:1,visa:1});
  assert.equal(exec("SELECT document_revision FROM "+pdfWorkerTable+" WHERE case_id="+cid+" AND document_revision="+revision),String(revision));
  if(revision===2){deny(await edge(7,{...input,caseVersion:3}));deny(await edge(9,preview));}
  if(prior===null)qa.rememberPreparedBytes(rendered.bytes);
  assert.ok(qa.bytes instanceof Uint8Array,"First PDF reference must remain available");
  if(prior===null)assert.deepEqual(Buffer.from(qa.bytes),Buffer.from(rendered.bytes));
  console.log("PASS R25 REAL PDF PREPARATION EDGE: actual private upload AFTER reservation, approved render, preview exact bytes, distinct visa, exact replay, denied actors/stale source/public bucket; original file remains revision-bound");
  return {manifest,visa,fp};
 }finally{exec("BEGIN; "+revokePdfWorker+" NOTIFY pgrst,'reload schema'; COMMIT;");assertPdfWorkerClosed(exec);}
}
