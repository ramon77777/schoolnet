// R2.5 dormant candidate, derived from the existing qualified R2 HTTP core.
// Shared HTTP contract, no environment, network, keys or persistent cache.
const UUID=/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/;
const SHA=/^[a-f0-9]{64}$/;
export const BUCKET="schoolnet-v2-pilot-private-pdf";
const ORIGINS=new Set(["https://schoolnet-snowy.vercel.app"]);
const PRIVATE={"Cache-Control":"private, no-store, max-age=0","Pragma":"no-cache","X-Content-Type-Options":"nosniff","Vary":"Origin"};
const isUUID=x=>typeof x==="string"&&UUID.test(x);
const isSHA=x=>typeof x==="string"&&SHA.test(x);
class Denied extends Error{constructor(status){super("BULLETIN_UNAVAILABLE");this.status=status;}}
function must(value,status=409){if(!value)throw new Denied(status);}
function headers(origin){return {...PRIVATE,"Access-Control-Allow-Origin":origin,"Access-Control-Allow-Headers":"authorization, apikey, content-type, x-client-info","Access-Control-Allow-Methods":"POST, OPTIONS","Access-Control-Expose-Headers":"content-type,content-length,content-disposition"};}
function error(origin,status){return new Response(JSON.stringify({error:"BULLETIN_UNAVAILABLE"}),{status,headers:{...headers(origin),"Content-Type":"application/json; charset=utf-8"}});}
async function bounded(body,max){
 must(body,400);const reader=body.getReader(),chunks=[];let n=0;
 try{
  while(true){const {done,value}=await reader.read();if(done)break;must(value instanceof Uint8Array);n+=value.length;if(n>max){await reader.cancel();throw new Denied(409);}chunks.push(value);}
  const out=new Uint8Array(n);let i=0;for(const chunk of chunks){out.set(chunk,i);i+=chunk.length;}return out;
 }finally{reader.releaseLock();}
}
function manifest(raw,input){
 must(raw&&typeof raw==="object"&&!Array.isArray(raw)&&raw.caseId===input.caseId&&raw.publicationId===input.publicationId,403);
 for(const k of ["caseId","publicationId","schoolId","schoolYearId","classId","periodId"])must(isUUID(raw[k]));
 for(const k of ["sourceDigest","sha256","fingerprint"])must(isSHA(raw[k]));
 must(raw.specimenOnly===true&&Number.isSafeInteger(raw.revision)&&raw.revision>=1&&raw.revision<=50&&Number.isSafeInteger(raw.bytes)&&raw.bytes>=500&&raw.bytes<=1048576);
 must(Object.keys(raw).sort().join(",")==="bytes,caseId,classId,fingerprint,periodId,publicationId,revision,schoolId,schoolYearId,sha256,sourceDigest,specimenOnly");
 // Canonical projection excludes unexpected server fields. All fields relevant
 // to authorization and file identity must match after the download.
 return {caseId:raw.caseId,publicationId:raw.publicationId,schoolId:raw.schoolId,schoolYearId:raw.schoolYearId,classId:raw.classId,periodId:raw.periodId,revision:raw.revision,sourceDigest:raw.sourceDigest,sha256:raw.sha256,bytes:raw.bytes,fingerprint:raw.fingerprint,specimenOnly:true};
}
export function pathFor(m){
 must(Number.isSafeInteger(m.revision)&&m.revision>=1&&m.revision<=50);
 const path=["r25",m.schoolId,m.schoolYearId,m.classId,m.periodId,m.caseId,"revision-"+m.revision+"-"+m.sourceDigest+"-"+m.sha256+".pdf"].join("/");
 must(isR25ObjectPath(path));return path;
}
export function isR25ObjectPath(path){
 if(typeof path!=="string"||path.length>400)return false;
 const parts=path.split("/");
 if(parts.length!==7||parts[0]!=="r25"||!parts.slice(1,6).every(isUUID))return false;
 return /^revision-([1-9]|[1-4][0-9]|50)-[a-f0-9]{64}-[a-f0-9]{64}\.pdf$/.test(parts[6]);
}

export async function verifyDownload(response,m){
 must(response instanceof Response&&response.status===200&&!response.redirected);
 must(response.headers.get("content-type")?.split(";")[0].trim().toLowerCase()==="application/pdf");
 const length=response.headers.get("content-length");
 if(length!==null)must(/^\d+$/.test(length)&&Number(length)===m.bytes);
 const bytes=await bounded(response.body,m.bytes);
 must(bytes.length===m.bytes&&new TextDecoder().decode(bytes.subarray(0,5))==="%PDF-");
 const hash=Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",bytes)),v=>v.toString(16).padStart(2,"0")).join("");
 must(hash===m.sha256);return bytes;
}
// Only the Edge adapter supplies verified GoTrue, original-JWT RPC and private
// Storage I/O. No request fields can choose a bucket, path or a user identity.
export function createFamilyDownloadHandler(io){
 return async req=>{
  const origin=req.headers.get("origin")??"";
  if(!ORIGINS.has(origin))return new Response("Access denied",{status:403,headers:PRIVATE});
  if(req.method==="OPTIONS")return new Response(null,{status:204,headers:headers(origin)});
  if(req.method!=="POST")return error(origin,405);
  try{
   const authorization=req.headers.get("authorization")??"";
   must(/^Bearer [^\s]{1,16000}$/.test(authorization),401);
   const token=authorization.slice(7);
   must(req.headers.get("content-type")?.split(";")[0].trim().toLowerCase()==="application/json",400);
   let input;try{input=JSON.parse(new TextDecoder("utf-8",{fatal:true}).decode(await bounded(req.body,1024)));}catch{throw new Denied(400);}
   must(input&&typeof input==="object"&&!Array.isArray(input)&&Object.keys(input).sort().join(",")==="caseId,publicationId"&&isUUID(input.caseId)&&isUUID(input.publicationId),400);
   const actor=await io.verifyUser(token);must(isUUID(actor),403);
   const before=manifest(await io.readProof(token,input),input);
   must(!req.signal.aborted,403);
   const bytes=await verifyDownload(await io.download(BUCKET,pathFor(before)),before);
   // A revoked/expired session, parent link, access grant or publication must
   // prevent delivery even if it changed while the object was being read.
   must(await io.verifyUser(token)===actor,403);
   const after=manifest(await io.readProof(token,input),input);
   must(JSON.stringify(before)===JSON.stringify(after),409);
   must(!req.signal.aborted,403);
   return new Response(bytes,{status:200,headers:{...headers(origin),"Content-Type":"application/pdf","Content-Length":String(bytes.length),"Content-Disposition":'attachment; filename="schoolnet-bulletin-specimen-R'+before.revision+'.pdf"'}});
  }catch(e){return error(origin,e instanceof Denied?e.status:403);}
 };
}
