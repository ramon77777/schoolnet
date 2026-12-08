import test from "node:test";
import assert from "node:assert/strict";
import {createHash} from "node:crypto";
import {createFamilyDownloadHandler,pathFor,BUCKET,isPilotObjectPath} from "../../supabase/functions/schoolnet-pilot-family-download/familyDownload.mjs";
const id=n=>"00000000-0000-4000-8000-"+String(n).padStart(12,"0");
const content=new TextEncoder().encode("%PDF-1.4"+"X".repeat(987)+"%%EOF");
const sha=createHash("sha256").update(content).digest("hex");
const proof={caseId:id(1),publicationId:id(2),schoolId:id(3),schoolYearId:id(4),classId:id(5),periodId:id(6),revision:3,sourceDigest:"a".repeat(64),sha256:sha,bytes:1000,fingerprint:"b".repeat(64)};
const input={caseId:proof.caseId,publicationId:proof.publicationId};
const origin="http://localhost:5173";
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
 assert.equal(r.headers.get("Content-Disposition"),'attachment; filename="schoolnet-bulletin-specimen-R3.pdf"');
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
 for(const raw of [{...proof,caseId:id(8)},{...proof,publicationId:id(8)},{...proof,sourceDigest:"../"},{...proof,bytes:1048577}]){
  const h=harness({readProof:async()=>raw});assert.ok([403,409].includes((await h.handler(req())).status));assert.ok(!h.calls.some(c=>c[0]==="download"));
 }
});

test("deterministic private Storage path allows the actual revision filename and nothing else",()=>{
 const path=pathFor(proof);assert.equal(isPilotObjectPath(path),true);
 for(const invalid of [path.replace("revision-3","revision-1"),path.replace("revision-3","revision-51"),path.replace("revision-3","revision-03"),path.replace(".pdf",".html"),path+"/file",path.replace(proof.caseId,".."),path.replace(proof.caseId,"a"),path.replace(".pdf","%2e%2epdf"),"/"+path,path+"?token=x",null])assert.equal(isPilotObjectPath(invalid),false);
});
