import test from "node:test";
import assert from "node:assert/strict";
import {createHash} from "node:crypto";
import {createPdfPreparationHandler,preparationPathFor,isR25PreparationPath} from "../../supabase/proposals/r25-publication-edge/pdfPreparation.mjs";
import {createPdfPreparationIO,EXPECTED_PROJECT} from "../../supabase/proposals/r25-publication-edge/pdfPreparationIO.mjs";
import {BUCKET,ORIGIN,pathFor,isR25ObjectPath} from "../../supabase/proposals/r25-publication-edge/publication.mjs";
const id=n=>"a1000000-0000-4000-8000-"+String(n).padStart(12,"0"),bytes=new TextEncoder().encode("%PDF-1.4"+"X".repeat(987)+"%%EOF"),sha=createHash("sha256").update(bytes).digest("hex");
const actor={actorId:id(7),sessionId:id(8),exp:Math.floor(Date.now()/1000)+3600},token=Buffer.from('{"alg":"HS256"}').toString("base64url")+"."+Buffer.from(JSON.stringify({sub:actor.actorId,session_id:actor.sessionId,exp:actor.exp,role:"authenticated"})).toString("base64url")+".fixture";
const expected={schoolId:id(1),caseId:id(2),schoolYearId:id(3),classId:id(4),periodId:id(5),studentId:id(6),snapshotId:id(9),sourceDigest:"a".repeat(64),documentRevision:1};
const source={caseId:id(2),caseVersion:3,source:{...expected,caseState:"approved",projection:{}},expected,sourceText:"{}",reservationSha256:null,reservationBytes:null,artifactId:null,visaId:null,specimenOnly:true};
const file={sha256:sha,bytes:bytes.length,path:pathFor({...expected,sha256:sha})},artifact=id(10),visa=id(11),fp="b".repeat(64);
const base={schoolId:id(1),caseId:id(2),caseVersion:3},prepared={...base,action:"prepare"},read={...base,artifactId:artifact,sha256:sha,bytes:bytes.length,action:"preview"};
const req=(body=prepared,patch={})=>new Request("https://fixture.invalid/pdf",{method:"POST",headers:{Origin:ORIGIN,Authorization:"Bearer "+token,"Content-Type":"application/json",...patch},body:JSON.stringify(body)});
const response=(b=bytes)=>new Response(b,{headers:{"Content-Type":"application/pdf","Content-Length":String(b.length)}});
const render=()=>({bytes,sha256:sha});
function fixture(opts={}){
 const calls=[],rev=opts.revision??1,caseVersion=3*rev,revisionExpected={...expected,documentRevision:rev},revisionFile={...file,path:preparationPathFor({...revisionExpected,sha256:sha})};let s={...source,caseVersion,expected:revisionExpected,source:{...source.source,...revisionExpected},...(opts.registered?{artifactId:artifact,reservationSha256:sha,reservationBytes:bytes.length}:{})},inspects=0,auths=0;
 const io={
  verifyUser:async()=>{calls.push("auth");return opts.auth?opts.auth(++auths):actor;},
  privateBucket:async()=>{calls.push("bucket");return opts.bucket!==false;},
  worker:async(i,a,action,p,f,b)=>{
   calls.push(action);assert.deepEqual(a,actor);
   if(action==="source")return opts.source??s;
   assert.deepEqual(p,revisionFile);
   if(action==="reserve"){s={...s,reservationSha256:sha,reservationBytes:bytes.length};return {caseId:base.caseId,caseVersion,...revisionFile,reserved:true};}
   if(action==="inspect")return {caseId:base.caseId,caseVersion,...revisionFile,fingerprint:opts.changed&&++inspects===2?"c".repeat(64):fp,artifactId:s.artifactId,visaId:s.visaId};
   assert.equal(f,fp);assert.deepEqual(b,bytes);
   const replayed=action==="register"?s.artifactId!==null:s.visaId!==null;
   s={...s,artifactId:artifact,...(action==="visa"?{visaId:visa}:{})};
   return {caseId:base.caseId,caseVersion,artifactId:s.artifactId,visaId:s.visaId,sha256:sha,bytes:bytes.length,action,replayed,specimenOnly:true};
  },
  uploadOnce:async(b,p,data)=>{calls.push("upload");assert.equal(b,BUCKET);assert.equal(p,revisionFile.path);assert.deepEqual(data,bytes);},
  download:async()=>{calls.push("download");return opts.badBytes?response(new Uint8Array(bytes.length)):response();}
 };
 return {h:createPdfPreparationHandler(io,render),calls};
}
test("prepare reserves before no-overwrite upload, rereads bytes, registers but never visas",async()=>{
 const {h,calls}=fixture();const r=await h(req());assert.equal(r.status,200);const body=await r.json();assert.equal(body.artifactId,artifact);assert.equal(body.visaId,null);assert.equal(body.action,"register");assert.equal(Object.hasOwn(body,"path"),false);assert.match(r.headers.get("cache-control"),/no-store/);
 assert.ok(calls.indexOf("reserve")<calls.indexOf("upload"));assert.ok(calls.indexOf("download")<calls.indexOf("register"));assert.equal(calls.filter(x=>x==="inspect").length,2);assert.ok(!calls.includes("visa"));
});
test("registered preparation replay never uploads or replaces, status is sanitized",async()=>{
 const {h,calls}=fixture({registered:true});const status=await (await h(req({...base,action:"status"}))).json();assert.deepEqual(Object.keys(status).sort(),["caseId","caseVersion","artifactId","visaId","sha256","bytes","specimenOnly"].sort());
 const result=await (await h(req())).json();assert.equal(result.replayed,true);assert.ok(!calls.includes("upload"));
});
test("preview returns original bytes only after both proofs; visa distinct",async()=>{
 const {h,calls}=fixture({registered:true});const r=await h(req(read));assert.equal(r.status,200);assert.match(r.headers.get("content-type"),/application\/pdf/);assert.deepEqual(new Uint8Array(await r.arrayBuffer()),bytes);assert.ok(!calls.includes("register")&&!calls.includes("visa"));
 const s=await h(req({...read,action:"visa"}));assert.equal(s.status,200);assert.equal((await s.json()).visaId,visa);assert.equal((await (await h(req({...read,action:"visa"}))).json()).replayed,true);
});
test("strict browser input and scope, no data, identity, path, source or automatic visa",async()=>{
 const {h,calls}=fixture();
 for(const v of [{...prepared,actorId:actor.actorId},{...prepared,source:{}},{...prepared,path:file.path},{...prepared,bytes:1000},{...prepared,action:"register"},{...read,artifactId:"bad"},null])assert.equal((await h(req(v))).status,400);
 assert.equal((await h(req(prepared,{Origin:"https://evil.invalid"}))).status,403);assert.equal((await h(req(prepared,{Authorization:"Bearer bad"}))).status,401);assert.deepEqual(calls,[]);
 assert.notEqual((await h(req({...read,action:"visa"}))).status,200);assert.ok(!calls.includes("visa"));
});
test("changed proof or corrupt bytes or public bucket fail closed; uncertain writes never auto-repeat",async()=>{
 for(const opts of [{registered:true,changed:true},{registered:true,badBytes:true},{registered:true,bucket:false},{registered:true,auth:n=>n===1?actor:{...actor,sessionId:id(99)}}]){
  const {h,calls}=fixture(opts);assert.notEqual((await h(req({...read,action:"visa"}))).status,200);assert.ok(!calls.includes("visa"));
 }
 const {h,calls}=fixture({badBytes:true});const r=await h(req());assert.equal(r.status,409);assert.deepEqual(await r.json(),{error:"PDF_RESULT_UNCONFIRMED"});assert.equal(calls.filter(x=>x==="upload").length,1);assert.ok(!calls.includes("register"));
});
test("adapter enforces fixed project and keys, no upsert; verified auth and service-only RPC",async()=>{
 const calls=[],fetchImpl=async(url,opts)=>{calls.push({url,opts});if(url.endsWith("/auth/v1/user"))return Response.json({id:actor.actorId,is_anonymous:false});if(url.includes("/bucket/"))return Response.json({id:BUCKET,public:false,file_size_limit:1048576,allowed_mime_types:["application/pdf"]});if(url.includes("/rpc/"))return Response.json({ok:true});return new Response(null,{status:200});};
 const io=createPdfPreparationIO({url:EXPECTED_PROJECT,anon:"qa-anon",service:"qa-service",enabled:"true",fetchImpl});
 assert.deepEqual(await io.verifyUser(token),actor);assert.equal(await io.privateBucket(),true);
 await io.worker(prepared,actor,"register",file,fp,bytes);await io.uploadOnce(BUCKET,file.path,bytes);await io.download(BUCKET,file.path);
 assert.equal(calls[0].opts.headers.Authorization,"Bearer "+token);assert.equal(calls[0].opts.headers.apikey,"qa-anon");
 for(const c of calls.slice(1)){assert.equal(c.opts.headers.Authorization,"Bearer qa-service");assert.equal(c.opts.redirect,"error");}
 assert.equal(calls[3].opts.headers["x-upsert"],"false");assert.equal(calls[3].opts.method,"POST");
 assert.deepEqual(JSON.parse(calls[2].opts.body),{p_school:base.schoolId,p_case:base.caseId,p_version:3,p_action:"register",p_actor:actor.actorId,p_session:actor.sessionId,p_exp:actor.exp,p_sha:sha,p_bytes:bytes.length,p_fingerprint:fp,p_content:"\\x"+Buffer.from(bytes).toString("hex")});
 for(const url of [EXPECTED_PROJECT+".evil","http://localhost:54321"]){const bad=createPdfPreparationIO({url,anon:"a",service:"s",enabled:"true",fetchImpl});await assert.rejects(bad.verifyUser(token));}
 const off=createPdfPreparationIO({url:EXPECTED_PROJECT,anon:"a",service:"s",enabled:"false",fetchImpl});await assert.rejects(off.verifyUser(token));assert.equal(calls.length,5);
});

test("R2 preparation uses the same exact revision path as the candidate publication transport",async()=>{
 const revised={...prepared,caseVersion:6},preview={...read,caseVersion:6};
 const {h,calls}=fixture({revision:2});
 const m=await h(req(revised));assert.equal(m.status,200);assert.equal((await m.json()).visaId,null);
 const p=await h(req(preview));assert.equal(p.status,200);assert.match(p.headers.get("content-disposition"),/R2\.pdf/);
 assert.deepEqual(new Uint8Array(await p.arrayBuffer()),bytes);
 const v=await h(req({...preview,action:"visa"}));assert.equal(v.status,200);assert.equal((await v.json()).visaId,visa);
 assert.equal(calls.filter(x=>x==="upload").length,1);
 assert.notEqual((await h(req(prepared))).status,200);
 const p2=preparationPathFor({...expected,documentRevision:2,sha256:sha});
 assert.ok(isR25PreparationPath(p2));assert.equal(isR25ObjectPath(p2),true);assert.equal(p2,pathFor({...expected,documentRevision:2,sha256:sha}));assert.notEqual(p2,pathFor({...expected,sha256:sha}));
 for(const bad of [0,51,"2",2.5])assert.throws(()=>preparationPathFor({...expected,documentRevision:bad,sha256:sha}));
 assert.equal(isR25PreparationPath(p2.replace("revision-2","revision-02")),false);
});
test("R2 IO allows exact preparation path only, never traversal or out-of-range revisions",async()=>{
 const seen=[],io=createPdfPreparationIO({url:EXPECTED_PROJECT,anon:"qa-anon",service:"qa-service",enabled:"true",fetchImpl:async(url,opts)=>{seen.push({url,opts});return new Response(null,{status:200});}});
 const p=preparationPathFor({...expected,documentRevision:2,sha256:sha});await io.uploadOnce(BUCKET,p,bytes);await io.download(BUCKET,p);
 assert.equal(seen[0].opts.headers["x-upsert"],"false");assert.ok(seen.every(x=>x.url.includes("/revision-2-")));
 for(const bad of [p.replace("revision-2","revision-51"),p.replace("revision-2","revision-02"),"../secret"])assert.throws(()=>io.download(BUCKET,bad));
});
