import test from "node:test";
import assert from "node:assert/strict";
import {createHash} from "node:crypto";
import {createPublicationHandler} from "../../supabase/functions/schoolnet-pilot-publication/publicationTransport.mjs";
const id=n=>"00000000-0000-4000-8000-"+String(n).padStart(12,"0");
const admin="616cd60a-5d06-4451-8e85-9fcc583f2774";
const session={actor:admin,session:id(9),exp:Math.floor(Date.now()/1000)+3600};
const content=new TextEncoder().encode("%PDF-1.4"+"X".repeat(987)+"%%EOF");
const sha=createHash("sha256").update(content).digest("hex");
const input={caseId:id(1),version:11,requestId:id(2),sha256:sha,previousEventId:null,idempotencyKey:id(10)};
const proof={caseId:input.caseId,version:11,requestId:input.requestId,schoolId:id(3),schoolYearId:id(4),classId:id(5),periodId:id(6),revision:3,sourceDigest:"a".repeat(64),sha256:sha,bytes:1000,fingerprint:"b".repeat(64)};
const req=(body=input,headers={})=>new Request("http://localhost/publication",{method:"POST",headers:{Origin:"http://localhost:5173",Authorization:"Bearer fictitious-session","Content-Type":"application/json",...headers},body:JSON.stringify(body)});
const result={caseId:input.caseId,eventId:id(11),revision:3,status:"published_specimen",replayed:false,recipientAccessRequiresVerification:true};
function harness(overrides={}){
 const calls=[];
 const handler=createPublicationHandler({
  verifyUser:async token=>{calls.push(["auth",token]);return session;},
  preflight:async(token,p)=>{calls.push(["proof",token,p]);return proof;},
  download:async(bucket,path)=>{calls.push(["download",bucket,path]);return new Response(content,{headers:{"Content-Type":"application/pdf","Content-Length":"1000"}});},
  issueReceipt:async(s,p,raw)=>{calls.push(["receipt",s,p,raw]);return {receiptId:id(12),expiresAt:new Date(Date.now()+60000).toISOString()};},
  finalize:async(token,r,raw)=>{calls.push(["finalize",token,r,raw]);return result;},
  ...overrides
 });
 return {handler,calls};
}
test("publication uses server-read bytes, short receipt and original JWT, without receipt in response",async()=>{
 const h=harness(),r=await h.handler(req());assert.equal(r.status,200);assert.deepEqual(await r.json(),result);
 assert.deepEqual(h.calls.map(x=>x[0]),["auth","proof","download","auth","receipt","finalize"]);
 assert.equal(h.calls[4][3],"\\x"+Buffer.from(content).toString("hex"));assert.equal(h.calls[5][3],h.calls[4][3]);
 assert.equal(h.calls[5][1],"fictitious-session");assert.equal(h.calls[5][2],id(12));assert.equal(r.headers.get("Cache-Control"),"private, no-store");
});
test("non-approver, foreign origin, client-supplied bytes/path or missing key denied before server read",async()=>{
 let h=harness({verifyUser:async()=>({...session,actor:id(7)})});assert.equal((await h.handler(req())).status,403);assert.equal(h.calls.length,0);
 h=harness();
 for(const r of [req(input,{Origin:"https://foreign.example"}),req({...input,path:"secret"}),req({...input,bytes:"raw"}),req({...input,idempotencyKey:null})])assert.ok([400,403].includes((await h.handler(r)).status));
 assert.equal(h.calls.length,0);
});
test("wrong file or changed session never issues a receipt",async()=>{
 const bad=content.slice();bad[40]=89;let h=harness({download:async()=>new Response(bad,{headers:{"Content-Type":"application/pdf"}})});
 assert.equal((await h.handler(req())).status,409);assert.ok(!h.calls.some(c=>c[0]==="receipt"));
 let n=0;h=harness({verifyUser:async()=>++n===1?session:{...session,session:id(15)}});
 assert.equal((await h.handler(req())).status,403);assert.ok(!h.calls.some(c=>c[0]==="receipt"));
});
test("missing/expired receipt or finalization refusal does not claim publication",async()=>{
 for(const receipt of [null,{receiptId:id(12),expiresAt:new Date(Date.now()-1000).toISOString()}]){
  const h=harness({issueReceipt:async()=>receipt});assert.equal((await h.handler(req())).status,409);assert.ok(!h.calls.some(c=>c[0]==="finalize"));
 }
 const h=harness({finalize:async()=>null});const r=await h.handler(req());assert.equal(r.status,409);assert.deepEqual(await r.json(),{error:"PUBLICATION_UNAVAILABLE"});
});
