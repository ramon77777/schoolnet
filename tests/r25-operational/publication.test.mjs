import {test} from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {createOperationalReleaseHandler,createOperationalReleaseIO} from "../../supabase/functions/_shared/r25OperationalRelease.mjs";
import {renderR25OperationalBulletin} from "../../supabase/functions/schoolnet-r25-pdf-preparation/schoolnetR25OperationalPdf.mjs";
import {ORIGIN} from "../../supabase/functions/schoolnet-r25-publication/publication.mjs";
const f=JSON.parse(readFileSync(new URL("./isolated-source-fixture.json",import.meta.url),"utf8"));
const id="8a020000-0000-4000-8000-000000000001",sid="8a020009-0000-4000-8000-000000000001";
const pub="8a020000-0000-4000-8000-000000000002",requestId="8a020000-0000-4000-8000-000000000003";
const actor={actorId:id,sessionId:sid,exp:Math.floor(Date.now()/1000)+600},input={dossierId:f.expected.caseId,requestId};
const src={...f,requestId};
const pdf=renderR25OperationalBulletin(f.source,f.expected,f.sourceText);
const path="r25-operational/"+["schoolId","schoolYearId","classId","periodId","caseId","snapshotId"].map(k=>f.expected[k]).join("/")+"/"+requestId+"/"+pdf.sha256+".pdf";
const proof={publicationId:pub,path,sha256:pdf.sha256,bytes:pdf.bytes.byteLength,fingerprint:"a".repeat(64)};
const req=(body,origin=ORIGIN)=>new Request(ORIGIN+"/operational",{method:"POST",headers:{origin,authorization:"Bearer abc.def.ghi","content-type":"application/json"},body:JSON.stringify(body)});
const response=(bytes=pdf.bytes)=>new Response(new Uint8Array(bytes),{headers:{"content-type":"application/pdf"}});
function defaults(overrides={}){
 const calls=[];
 const io={enabled:()=>true,verifyUser:async()=>actor,source:async()=>src,proof:async()=>proof,
  upload:async(p,b)=>{assert.equal(p,path);assert.equal(b.byteLength,pdf.bytes.byteLength);calls.push("upload");},
  download:async p=>{assert.equal(p,path);calls.push("download");return response();},
  commit:async(p,a,b)=>{assert.deepEqual(p,input);assert.deepEqual(a,actor);assert.deepEqual(new Uint8Array(b),new Uint8Array(pdf.bytes));calls.push("commit");return {publicationId:pub,sha256:pdf.sha256};},...overrides};
 return {io,calls};
}
test("actual renderer bytes uploaded, verified and committed in order",async()=>{
 const {io,calls}=defaults();const r=await createOperationalReleaseHandler("publication",io,renderR25OperationalBulletin)(req(input));
 assert.equal(r.status,200);assert.deepEqual(calls,["upload","download","commit"]);assert.equal((await r.json()).publicationId,pub);
});
test("no publication with source/session changes or failed byte proof",async()=>{
 let n=0;const bad=defaults({source:async()=>++n===3?{...src,sourceText:"changed"}:src});
 assert.equal((await createOperationalReleaseHandler("publication",bad.io,renderR25OperationalBulletin)(req(input))).status,403);assert.deepEqual(bad.calls,["upload","download"]);
 const other=defaults({download:async()=>response(new Uint8Array(pdf.bytes.byteLength))});
 assert.equal((await createOperationalReleaseHandler("publication",other.io,renderR25OperationalBulletin)(req(input))).status,403);assert.deepEqual(other.calls,["upload"]);
 let a=0;const revoked=defaults({verifyUser:async()=>++a===2?null:actor});
 assert.equal((await createOperationalReleaseHandler("publication",revoked.io,renderR25OperationalBulletin)(req(input))).status,403);assert.deepEqual(revoked.calls,[]);
});
test("explicit whitelist, feature flag and origin denial",async()=>{
 const {io,calls}=defaults();const h=createOperationalReleaseHandler("publication",io,renderR25OperationalBulletin);
 assert.equal((await h(req({...input,actorId:id}))).status,403);assert.equal((await h(req(input,"https://wrong.example"))).status,403);
 assert.equal((await createOperationalReleaseHandler("publication",{...io,enabled:()=>false},renderR25OperationalBulletin)(req(input))).status,403);assert.deepEqual(calls,[]);
});
test("family delivers private PDF only after repeated proof and verified actor",async()=>{
 const {io,calls}=defaults();const r=await createOperationalReleaseHandler("family",io)(req({publicationId:pub}));
 assert.equal(r.status,200);assert.equal(r.headers.get("x-schoolnet-sha256"),pdf.sha256);assert.match(r.headers.get("cache-control"),/no-store/);assert.equal((await r.arrayBuffer()).byteLength,pdf.bytes.byteLength);assert.deepEqual(calls,["download"]);
});
test("withdrawal or revoked session DURING storage read returns no PDF",async()=>{
 let n=0;const {io}=defaults({proof:async()=>++n===1?proof:null});
 const r=await createOperationalReleaseHandler("family",io)(req({publicationId:pub}));assert.equal(r.status,403);assert.match(r.headers.get("content-type"),/json/);
 let a=0;const revoked=defaults({verifyUser:async()=>++a===1?actor:null});
 assert.equal((await createOperationalReleaseHandler("family",revoked.io)(req({publicationId:pub}))).status,403);
});
test("family rejects untrusted object path, wrong file and caller-provided path",async()=>{
 const {io,calls}=defaults({proof:async()=>({...proof,path:"../../secret"})});
 assert.equal((await createOperationalReleaseHandler("family",io)(req({publicationId:pub}))).status,403);assert.deepEqual(calls,[]);
 assert.equal((await createOperationalReleaseHandler("family",defaults().io)(req({publicationId:pub,path}))).status,403);
 const wrong=defaults({download:async()=>response(new Uint8Array(pdf.bytes.byteLength))});assert.equal((await createOperationalReleaseHandler("family",wrong.io)(req({publicationId:pub}))).status,403);
});
test("production adapter uses immutable private upload and correct key separation",async()=>{
 const calls=[];const io=createOperationalReleaseIO({url:"https://anttmbhaphkhmkoqsofd.supabase.co",anon:"anon",service:"secret",enabled:"true",fetchImpl:async(url,o)=>{
  calls.push({url,o});return new Response(JSON.stringify({}),{headers:{"content-type":"application/json"}});
 }});
 await io.upload(path,pdf.bytes);await io.proof({publicationId:pub},"caller");await io.commit(input,actor,pdf.bytes);
 assert.equal(calls[0].o.headers["x-upsert"],"false");assert.equal(calls[0].o.headers.Authorization,"Bearer secret");assert.equal(calls[1].o.headers.Authorization,"Bearer caller");assert.equal(calls[2].o.headers.Authorization,"Bearer secret");assert.match(JSON.parse(calls[2].o.body).p_content,/^\\x255044462d/);
 const sandbox=createOperationalReleaseIO({url:"https://onqlsvphmrqhelislpry.supabase.co",anon:"a",service:"s",enabled:"true"});assert.equal(sandbox.enabled(),false);
});
