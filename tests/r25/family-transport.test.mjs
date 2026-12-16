import test from "node:test";
import assert from "node:assert/strict";
import {createHash} from "node:crypto";
import {createFamilyDownloadHandler,pathFor,BUCKET,isR25ObjectPath} from "../../supabase/proposals/r25-family-edge/familyDownload.mjs";
const id=n=>"00000000-0000-4000-8000-"+String(n).padStart(12,"0");
const content=new TextEncoder().encode("%PDF-1.4"+"X".repeat(987)+"%%EOF");
const sha=createHash("sha256").update(content).digest("hex");
const proof={caseId:id(1),publicationId:id(2),schoolId:id(3),schoolYearId:id(4),classId:id(5),periodId:id(6),revision:1,specimenOnly:true,sourceDigest:"a".repeat(64),sha256:sha,bytes:1000,fingerprint:"b".repeat(64)};
const input={caseId:proof.caseId,publicationId:proof.publicationId};
const origin="https://schoolnet-snowy.vercel.app";
const req=(body=input,headers={},method="POST")=>new Request("http://localhost/download",{method,headers:{Origin:origin,Authorization:"Bearer fictitious-session","Content-Type":"application/json",...headers},...(method==="POST"?{body:JSON.stringify(body)}:{})});
function harness(overrides={}){
 const calls=[];
 const handler=createFamilyDownloadHandler({
  verifyUser:async token=>{calls.push(["auth",token]);return id(7);},
  readProof:async (token,x)=>{calls.push(["proof",token,x]);return {...proof};},
  download:async (bucket,path)=>{calls.push(["download",bucket,path]);return new Response(content,{headers:{"Content-Type":"application/pdf","Content-Length":"1000"}});},
  ...overrides
 });
 return {handler,calls};
}
test("authorized family receives exact bytes only after second auth and manifest check",async()=>{
 const h=harness();const r=await h.handler(req());assert.equal(r.status,200);
 assert.equal(r.headers.get("Cache-Control"),"private, no-store, max-age=0");
 assert.equal(r.headers.get("Content-Disposition"),'attachment; filename="schoolnet-bulletin-specimen-R1.pdf"');
 assert.deepEqual(new Uint8Array(await r.arrayBuffer()),content);
 assert.deepEqual(h.calls.map(x=>x[0]),["auth","proof","download","auth","proof"]);
 assert.deepEqual(h.calls[2],["download",BUCKET,pathFor(proof)]);
});
test("foreign origin, missing token, client path and unauthorized manifest never access storage",async()=>{
 const h=harness();
 for(const [request,status] of [[req(input,{Origin:"https://foreign.example"}),403],[req(input,{Authorization:""}),401],[req({...input,path:"secret"}),400],[req(input,{},"GET"),405],[req({...input,caseId:"../"}),400]]){
  assert.equal((await h.handler(request)).status,status);
 }
 assert.equal(h.calls.length,0);
 const denied=harness({readProof:async()=>null});assert.equal((await denied.handler(req())).status,403);assert.ok(!denied.calls.some(c=>c[0]==="download"));
});
test("revocation during read, changed manifest and replaced account stop delivery",async()=>{
 let calls=0;let h=harness({readProof:async()=>++calls===1?proof:null});assert.equal((await h.handler(req())).status,403);
 calls=0;h=harness({readProof:async()=>++calls===1?proof:{...proof,fingerprint:"c".repeat(64)}});assert.equal((await h.handler(req())).status,409);
 calls=0;h=harness({verifyUser:async()=>++calls===1?id(7):id(8)});assert.equal((await h.handler(req())).status,403);
});
test("wrong bytes, size, content-type and oversized stream rejected",async()=>{
 const changed=content.slice();changed[20]=89;
 const make=(b,ct="application/pdf",extra={})=>new Response(b,{headers:{"Content-Type":ct,...extra}});
 for(const response of [make(changed),make(content.slice(0,-1)),make(content,"text/html"),make(new Uint8Array(1001)),make(content,"application/pdf",{"Content-Length":"999"})]){
  const h=harness({download:async()=>response});const r=await h.handler(req());assert.equal(r.status,409);assert.deepEqual(await r.json(),{error:"BULLETIN_UNAVAILABLE"});
 }
});
test("a manifest for a different case or revision identity is denied before file access",async()=>{
 for(const raw of [{...proof,caseId:id(8)},{...proof,publicationId:id(8)},{...proof,sourceDigest:"../"},{...proof,bytes:1048577},{...proof,specimenOnly:false},{...proof,revision:51},{...proof,revision:0},{...proof,revision:"2"},{...proof,objectPath:"secret"}]){
  const h=harness({readProof:async()=>raw});assert.ok([403,409].includes((await h.handler(req())).status));assert.ok(!h.calls.some(c=>c[0]==="download"));
 }
});

test("deterministic private Storage path allows the actual revision filename and nothing else",()=>{
 const path=pathFor(proof);assert.equal(isR25ObjectPath(path),true);
 for(const invalid of [path.replace("revision-1","revision-0"),path.replace("revision-1","revision-51"),path.replace("revision-1","revision-01"),path.slice(4),path.replace(".pdf",".html"),path+"/file",path.replace(proof.caseId,".."),path.replace(proof.caseId,"a"),path.replace(".pdf","%2e%2epdf"),"/"+path,path+"?token=x",null])assert.equal(isR25ObjectPath(invalid),false);
});

test("no localhost or preview origin; bounded input and preflight",async()=>{
 const h=harness();
 for(const foreign of ["http://localhost:5173","https://schoolnet-preview.vercel.app","https://schoolnet-snowy.vercel.app.evil.test",""])assert.equal((await h.handler(req(input,{Origin:foreign}))).status,403);
 assert.equal((await h.handler(req({...input,padding:"x".repeat(2000)}))).status,400);
 const pre=await h.handler(req(input,{},"OPTIONS"));assert.equal(pre.status,204);assert.equal(pre.headers.get("Access-Control-Allow-Origin"),origin);
 assert.equal(h.calls.length,0);
});
import {createFamilyIO,EXPECTED_PROJECT} from "../../supabase/proposals/r25-family-edge/familyIO.mjs";
test("actual adapter contract keeps caller token on Auth/RPC and secret only on derived Storage path",async()=>{
 const calls=[];
 const fakeFetch=async (url,opts)=>{
  calls.push({url,opts});
  if(url.endsWith("/auth/v1/user"))return Response.json({id:id(7),is_anonymous:false});
  if(url.includes("/rpc/"))return Response.json(proof);
  return new Response(content,{headers:{"Content-Type":"application/pdf","Content-Length":"1000"}});
 };
 const io=createFamilyIO({url:EXPECTED_PROJECT,anon:"qa-anon",service:"qa-service",enabled:"true",fetchImpl:fakeFetch});
 const handler=createFamilyDownloadHandler(io),r=await handler(req());
 assert.equal(r.status,200);assert.deepEqual(new Uint8Array(await r.arrayBuffer()),content);
 assert.equal(calls.length,5);
 for(const i of [0,1,3,4]){assert.equal(calls[i].opts.headers.Authorization,"Bearer fictitious-session");assert.equal(calls[i].opts.headers.apikey,"qa-anon");assert.equal(calls[i].opts.redirect,"error");}
 assert.equal(calls[1].url,EXPECTED_PROJECT+"/rest/v1/rpc/schoolnet_bulletin_r25_family_download_proof");
 assert.deepEqual(JSON.parse(calls[1].opts.body),{p_case:input.caseId,p_publication:input.publicationId});
 assert.equal(calls[2].url,EXPECTED_PROJECT+"/storage/v1/object/authenticated/"+BUCKET+"/"+pathFor(proof));
 assert.equal(calls[2].opts.headers.Authorization,"Bearer qa-service");
 assert.equal(calls[2].opts.headers.apikey,"qa-service");
 assert.equal(calls[2].opts.redirect,"error");
 assert.ok(![...r.headers.values()].some(x=>x.includes("qa-service")||x.includes(pathFor(proof))));
});
test("disabled or wrong project never invokes network; bad path cannot access privileged storage",async()=>{
 let calls=0;const fetchImpl=async()=>{calls++;throw Error("unexpected network");};
 for(const [url,enabled] of [[EXPECTED_PROJECT,"false"],["http://127.0.0.1:54321","true"],[EXPECTED_PROJECT+".evil.test","true"]]){
  const h=createFamilyDownloadHandler(createFamilyIO({url,enabled,anon:"qa-anon",service:"qa-service",fetchImpl}));
  assert.equal((await h(req())).status,403);
 }
 const io=createFamilyIO({url:EXPECTED_PROJECT,enabled:"true",anon:"qa-anon",service:"qa-service",fetchImpl});
 await assert.rejects(io.download(BUCKET,pathFor(proof).slice(4)));
 await assert.rejects(io.download("other",pathFor(proof)));
 assert.equal(calls,0);
});

test("R2/R50 download uses server-selected publication reference and exact revision; changed proof fails closed",async()=>{
 for(const revision of [2,50]){
  const revised={...proof,revision},h=harness({readProof:async()=>revised});
  const r=await h.handler(req());assert.equal(r.status,200);assert.equal(r.headers.get("content-disposition"),'attachment; filename="schoolnet-bulletin-specimen-R'+revision+'.pdf"');
  assert.deepEqual(new Uint8Array(await r.arrayBuffer()),content);assert.deepEqual(h.calls.find(x=>x[0]==="download"),["download",BUCKET,pathFor(revised)]);
  assert.ok(isR25ObjectPath(pathFor(revised)));assert.notEqual(pathFor(revised),pathFor(proof));
  let reads=0;const changed=harness({readProof:async()=>++reads===1?revised:proof});
  assert.equal((await changed.handler(req())).status,409);
  const spoof=harness({readProof:async()=>revised});assert.equal((await spoof.handler(req({...input,revision}))).status,400);assert.equal(spoof.calls.length,0);
 }
 for(const revision of [0,51,1.5,"2",undefined])assert.throws(()=>pathFor({...proof,revision}));
});
