import test from "node:test";
import assert from "node:assert/strict";
import {createHash} from "node:crypto";
import {createPublicationHandler,identityFromVerifiedUser,pathFor,BUCKET,ORIGIN,isR25ObjectPath} from "../../supabase/proposals/r25-publication-edge/publication.mjs";
import {createPublicationIO,EXPECTED_PROJECT} from "../../supabase/proposals/r25-publication-edge/publicationIO.mjs";
const id=n=>"a1000000-0000-4000-8000-"+String(n).padStart(12,"0"),bytes=new TextEncoder().encode("%PDF-1.4"+"X".repeat(987)+"%%EOF"),sha=createHash("sha256").update(bytes).digest("hex");
const actor={actorId:id(7),sessionId:id(8),exp:Math.floor(Date.now()/1000)+3600};
const makeToken=(claims={sub:actor.actorId,session_id:actor.sessionId,exp:actor.exp,role:"authenticated"})=>Buffer.from('{"alg":"HS256","typ":"JWT"}').toString("base64url")+"."+Buffer.from(JSON.stringify(claims)).toString("base64url")+".fixture_signature";
const token=makeToken(),input={schoolId:id(1),caseId:id(2),bindingId:id(3),action:"publish",configurationVersion:1,caseVersion:3,expectedEventId:null,sha256:sha,operationKey:id(9)};
const manifest={...input,schoolYearId:id(4),classId:id(5),periodId:id(6),revision:1,sourceDigest:"b".repeat(64),fingerprint:"c".repeat(64),bytes:1000,replayed:false,specimenOnly:true};
const result={bindingId:input.bindingId,caseId:input.caseId,eventId:id(10),action:"published",replayed:false};
const request=(body=input,extra={},method="POST")=>new Request("https://fixture.invalid/publication",{method,headers:{Origin:ORIGIN,Authorization:"Bearer "+token,"Content-Type":"application/json",...extra},...(method==="POST"?{body:JSON.stringify(body)}:{})});
const file=(content=bytes,headers={})=>new Response(content,{headers:{"Content-Type":"application/pdf","Content-Length":String(content.length),...headers}});
function harness(overrides={}){
 const calls=[];let reads=0,users=0;const revision=overrides.revision??1,exactManifest={...manifest,revision,caseVersion:3*revision};
 const h=createPublicationHandler({
  verifyUser:async t=>{calls.push("auth");assert.equal(t,token);return overrides.auth?overrides.auth(++users):actor;},
  readProof:async(t,i)=>{calls.push("proof");assert.equal(t,token);return overrides.proof?overrides.proof(++reads,i):{...exactManifest,...i};},
  download:async(b,p)=>{calls.push("download");assert.equal(b,BUCKET);assert.equal(p,pathFor(exactManifest));return overrides.file?overrides.file():file();},
  commit:async(i,u,b)=>{calls.push("commit");assert.deepEqual(u,actor);assert.deepEqual(b,bytes);return overrides.commit?overrides.commit(i):result;}
 });
 return {h,calls};
}
test("strict verified identity contract, never trust decoded claims alone",()=>{
 assert.deepEqual(identityFromVerifiedUser(token,{id:actor.actorId,is_anonymous:false}),actor);
 for(const user of [null,{id:id(11)},{id:actor.actorId,is_anonymous:true}])assert.throws(()=>identityFromVerifiedUser(token,user));
 for(const patch of [{role:"service_role"},{session_id:null},{exp:actor.exp-86400},{exp:actor.exp+86400},{is_anonymous:true}]){
  const t=makeToken({sub:actor.actorId,session_id:actor.sessionId,exp:actor.exp,role:"authenticated",...patch});
  assert.throws(()=>identityFromVerifiedUser(t,{id:actor.actorId}));
 }
});
test("publish and advanced finalize: verify twice, exact file, single commit",async()=>{
 for(const i of [input,{...input,action:"finalize",expectedEventId:id(12)}]){
  const {h,calls}=harness();const r=await h(request(i));assert.equal(r.status,200);assert.deepEqual(await r.json(),result);assert.match(r.headers.get("cache-control"),/private, no-store/);assert.deepEqual(calls,["auth","proof","download","auth","proof","commit"]);
 }
});
test("strict request and origin, no client identity, file, path, version or extra fields",async()=>{
 const {h,calls}=harness();
 for(const bad of [{...input,p_actor:actor.actorId},{...input,bytes:"%PDF-"},{...input,objectPath:pathFor(manifest)},{...input,configurationVersion:0},{...input,action:"authorize"},{...input,action:"finalize"},{...input,padding:"x".repeat(3000)},null])assert.equal((await h(request(bad))).status,400);
 for(const origin of ["http://localhost:5173",ORIGIN+".evil.test",""])assert.equal((await h(request(input,{Origin:origin}))).status,403);
 assert.equal((await h(request(input,{Authorization:"Bearer bad"}))).status,401);
 assert.equal((await h(request(input,{},"GET"))).status,405);
 assert.equal((await h(request(input,{},"OPTIONS"))).status,204);
 assert.deepEqual(calls,[]);
});
test("wrong manifest, storage bytes, or changed second proof/identity never commit",async()=>{
 const invalid=[{...manifest,revision:2},{...manifest,specimenOnly:false},{...manifest,sha256:"d".repeat(64)},{...manifest,objectPath:"secret"},{...manifest,bytes:1048577},{...manifest,bindingId:id(99)}];
 for(const p of invalid){const {h,calls}=harness({proof:()=>p});assert.notEqual((await h(request())).status,200);assert.ok(!calls.includes("commit"));}
 for(const opts of [
  {file:()=>file(new TextEncoder().encode("%PDF-1.4"+"Y".repeat(987)+"%%EOF"))},
  {file:()=>file(bytes,{"Content-Type":"text/html"})},
  {file:()=>file(bytes,{"Content-Length":"999"})},
  {file:()=>file(new Uint8Array(1001),{"Content-Length":"1000"})},
  {auth:n=>n===1?actor:{...actor,sessionId:id(99)}},
  {proof:n=>n===1?manifest:{...manifest,fingerprint:"d".repeat(64)}},
  {proof:n=>n===1?manifest:null}
 ]){const {h,calls}=harness(opts);assert.notEqual((await h(request())).status,200);assert.ok(!calls.includes("commit"));}
});
test("commit response lost or invalid: explicitly unconfirmed, no blind retry",async()=>{
 for(const commit of [()=>{throw Error("network lost");},()=>({...result,caseId:id(99)}),()=>null]){
  const {h,calls}=harness({commit});const r=await h(request());assert.equal(r.status,409);assert.deepEqual(await r.json(),{error:"PUBLICATION_UNCONFIRMED"});assert.equal(calls.filter(c=>c==="commit").length,1);
 }
 const {h,calls}=harness({proof:()=>({...manifest,replayed:true}),commit:()=>({...result,replayed:true})});
 assert.equal((await (await h(request())).json()).replayed,true);assert.equal(calls.filter(c=>c==="commit").length,1);
});
test("real fetch adapter contract: verified original bearer, private path, server-only bytea commit",async()=>{
 const calls=[];
 const fetchImpl=async(url,opts)=>{
  calls.push({url,opts});
  if(url.endsWith("/auth/v1/user"))return Response.json({id:actor.actorId,is_anonymous:false});
  if(url.endsWith("_file_proof"))return Response.json(manifest);
  if(url.includes("/storage/"))return file();
  if(url.endsWith("_worker_commit"))return Response.json(result);
  throw Error("unexpected request");
 };
 const h=createPublicationHandler(createPublicationIO({url:EXPECTED_PROJECT,anon:"qa-anon",service:"qa-service",enabled:"true",fetchImpl}));
 const r=await h(request());assert.equal(r.status,200);assert.deepEqual(await r.json(),result);
 assert.equal(calls.length,6);
 for(const i of [0,1,3,4]){assert.equal(calls[i].opts.headers.Authorization,"Bearer "+token);assert.equal(calls[i].opts.headers.apikey,"qa-anon");assert.equal(calls[i].opts.redirect,"error");}
 for(const i of [2,5]){assert.equal(calls[i].opts.headers.Authorization,"Bearer qa-service");assert.equal(calls[i].opts.headers.apikey,"qa-service");assert.equal(calls[i].opts.redirect,"error");}
 assert.equal(calls[2].url,EXPECTED_PROJECT+"/storage/v1/object/authenticated/"+BUCKET+"/"+pathFor(manifest));
 const proofArgs=JSON.parse(calls[1].opts.body);assert.deepEqual(proofArgs,{p_school:input.schoolId,p_case:input.caseId,p_binding:input.bindingId,p_action:input.action,p_configuration_version:1,p_case_version:3,p_expected:null,p_sha:sha,p_key:input.operationKey});
 assert.deepEqual(JSON.parse(calls[5].opts.body),{...proofArgs,p_actor:actor.actorId,p_session:actor.sessionId,p_exp:actor.exp,p_content:"\\x"+Buffer.from(bytes).toString("hex")});
});
test("wrong target, disabled worker, failed GoTrue verification and legacy path fail closed",async()=>{
 let calls=0;const fetchImpl=async()=>{calls++;throw Error("unexpected network");};
 for(const [url,enabled] of [[EXPECTED_PROJECT,"false"],[EXPECTED_PROJECT+".evil.test","true"],["http://localhost:54321","true"]]){
  const h=createPublicationHandler(createPublicationIO({url,anon:"a",service:"s",enabled,fetchImpl}));assert.equal((await h(request())).status,403);
 }
 const io=createPublicationIO({url:EXPECTED_PROJECT,anon:"a",service:"s",enabled:"true",fetchImpl});
 assert.equal(isR25ObjectPath(pathFor(manifest)),true);
 for(const path of [pathFor(manifest).slice(4),pathFor(manifest).replace("revision-1","revision-51"),"../secret"])assert.throws(()=>io.download(BUCKET,path));
 assert.equal(calls,0);
 const noUser=createPublicationHandler(createPublicationIO({url:EXPECTED_PROJECT,anon:"a",service:"s",enabled:"true",fetchImpl:async()=>{calls++;return new Response(null,{status:401});}}));
 assert.equal((await noUser(request())).status,403);assert.equal(calls,1);
});

test("R2/R50 exact publication proofs derive the matching path; invalid version never commits",async()=>{
 for(const revision of [2,50]){
  const command={...input,caseVersion:3*revision};
  const {h,calls}=harness({revision});const r=await h(request(command));assert.equal(r.status,200);assert.deepEqual(await r.json(),result);
  assert.deepEqual(calls,["auth","proof","download","auth","proof","commit"]);
  const p=pathFor({...manifest,revision,caseVersion:3*revision});assert.ok(isR25ObjectPath(p));assert.ok(p.includes("/revision-"+revision+"-"));assert.notEqual(p,pathFor(manifest));
  for(const wrong of [1,51,0,"2",2.5]){
   if(wrong===revision)continue;
   const x=harness({revision,proof:()=>({...manifest,...command,revision:wrong})});assert.notEqual((await x.h(request(command))).status,200);assert.ok(!x.calls.includes("download"));assert.ok(!x.calls.includes("commit"));
  }
  const changed=harness({revision,proof:n=>({...manifest,...command,revision:n===1?revision:1})});
  assert.notEqual((await changed.h(request(command))).status,200);assert.ok(!changed.calls.includes("commit"));
 }
 for(const bad of [0,51,2.5,"2",undefined])assert.throws(()=>pathFor({...manifest,revision:bad}));
 assert.throws(()=>pathFor({...manifest,revision:2,documentRevision:1}));
 assert.equal(isR25ObjectPath(pathFor(manifest).replace("revision-1","revision-01")),false);
});
