// Candidate publication transport: verified user JWT, private bytes, server
// receipt, same user JWT for final atomic write. No secrets or network here.
import {BUCKET,pathFor,verifyDownload} from "../schoolnet-pilot-family-download/familyDownload.mjs";
const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const SHA=/^[0-9a-f]{64}$/;
const ADMIN="616cd60a-5d06-4451-8e85-9fcc583f2774";
const ORIGINS=new Set(["http://localhost:5173","http://127.0.0.1:5173"]);
const PRIVATE={"Cache-Control":"private, no-store","X-Content-Type-Options":"nosniff","Vary":"Origin"};
const isUUID=x=>typeof x==="string"&&UUID.test(x);
const isSHA=x=>typeof x==="string"&&SHA.test(x);
class Denied extends Error{constructor(status){super("PUBLICATION_UNAVAILABLE");this.status=status;}}
function must(v,status=409){if(!v)throw new Denied(status);}
function headers(origin){return {...PRIVATE,"Access-Control-Allow-Origin":origin,"Access-Control-Allow-Headers":"authorization, apikey, content-type, x-client-info","Access-Control-Allow-Methods":"POST, OPTIONS"};}
function json(origin,status,value){return new Response(JSON.stringify(value),{status,headers:{...headers(origin),"Content-Type":"application/json; charset=utf-8"}});}
async function body(req){
 const reader=req.body?.getReader();must(reader,400);
 const chunks=[];let n=0;
 try{
  while(true){const {done,value}=await reader.read();if(done)break;n+=value.length;if(n>2048){await reader.cancel();throw new Denied(400);}chunks.push(value);}
  const b=new Uint8Array(n);let pos=0;for(const x of chunks){b.set(x,pos);pos+=x.length;}
  return JSON.parse(new TextDecoder("utf-8",{fatal:true}).decode(b));
 }catch{throw new Denied(400);}finally{reader.releaseLock();}
}
function validatedManifest(x,p){
 must(x&&typeof x==="object"&&!Array.isArray(x)&&x.caseId===p.caseId&&x.version===p.version&&x.requestId===p.requestId&&x.sha256===p.sha256);
 for(const k of ["caseId","requestId","schoolId","schoolYearId","classId","periodId"])must(isUUID(x[k]));
 for(const k of ["sha256","sourceDigest","fingerprint"])must(isSHA(x[k]));
 must(Number.isSafeInteger(x.revision)&&x.revision>=2&&x.revision<=50&&Number.isSafeInteger(x.bytes)&&x.bytes>=500&&x.bytes<=1048576);
 return {caseId:x.caseId,version:x.version,requestId:x.requestId,schoolId:x.schoolId,schoolYearId:x.schoolYearId,classId:x.classId,periodId:x.periodId,revision:x.revision,sourceDigest:x.sourceDigest,sha256:x.sha256,bytes:x.bytes,fingerprint:x.fingerprint};
}
function checkedSession(x){
 must(x?.actor===ADMIN&&isUUID(x.session)&&Number.isSafeInteger(x.exp)&&x.exp>Math.floor(Date.now()/1000)&&x.exp<=Math.floor(Date.now()/1000)+86400,403);
 return {actor:x.actor,session:x.session,exp:x.exp};
}
function hex(bytes){
 // PostgREST bytea wire representation. Never place binary data in logs.
 let out="\\x";for(const b of bytes)out+=b.toString(16).padStart(2,"0");return out;
}
export function createPublicationHandler(io){
 return async req=>{
  const origin=req.headers.get("origin")??"";
  if(!ORIGINS.has(origin))return new Response("Access denied",{status:403,headers:PRIVATE});
  if(req.method==="OPTIONS")return new Response(null,{status:204,headers:headers(origin)});
  if(req.method!=="POST")return json(origin,405,{error:"PUBLICATION_UNAVAILABLE"});
  try{
   const auth=req.headers.get("authorization")??"";must(/^Bearer [^\s]{1,16000}$/.test(auth),401);
   must(req.headers.get("content-type")?.split(";")[0].trim().toLowerCase()==="application/json",400);
   const token=auth.slice(7),p=await body(req);
   must(p&&typeof p==="object"&&!Array.isArray(p)&&Object.keys(p).sort().join(",")==="caseId,idempotencyKey,previousEventId,requestId,sha256,version"
    &&isUUID(p.caseId)&&isUUID(p.requestId)&&isUUID(p.idempotencyKey)&&(p.previousEventId===null||isUUID(p.previousEventId))
    &&isSHA(p.sha256)&&Number.isSafeInteger(p.version)&&p.version>=1&&p.version<=200,400);
   const session=checkedSession(await io.verifyUser(token));
   const manifest=validatedManifest(await io.preflight(token,p),p);
   const bytes=await verifyDownload(await io.download(BUCKET,pathFor(manifest)),manifest);
   const again=checkedSession(await io.verifyUser(token));must(JSON.stringify(again)===JSON.stringify(session),403);
   const raw=hex(bytes);
   // The only service-key RPC is receipt issuance, which cannot publish.
   // Keep the random receipt server-side and bind it to the original session.
   const receipt=await io.issueReceipt(session,p,raw);
   must(isUUID(receipt?.receiptId)&&typeof receipt.expiresAt==="string"&&Date.parse(receipt.expiresAt)>Date.now());
   const result=await io.finalize(token,receipt.receiptId,raw);
   must(result?.caseId===p.caseId&&isUUID(result.eventId)&&result.revision===manifest.revision&&result.status==="published_specimen"&&typeof result.replayed==="boolean"&&result.recipientAccessRequiresVerification===true);
   return json(origin,200,{caseId:result.caseId,eventId:result.eventId,revision:result.revision,status:result.status,replayed:result.replayed,recipientAccessRequiresVerification:true});
  }catch(e){return json(origin,e instanceof Denied?e.status:409,{error:"PUBLICATION_UNAVAILABLE"});}
 };
}
