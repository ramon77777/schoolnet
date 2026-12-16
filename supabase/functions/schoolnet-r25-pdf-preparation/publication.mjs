// R2.5 candidate only. Pure HTTP handler; adapter owns all trusted I/O.
// No browser-supplied identity, storage path or file content.
export const BUCKET="schoolnet-v2-pilot-private-pdf";
export const ORIGIN="https://schoolnet-snowy.vercel.app";
const UUID=/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/;
const SHA=/^[a-f0-9]{64}$/;
const MAX=1048576;
const PRIVATE={"Cache-Control":"private, no-store, max-age=0","Pragma":"no-cache","X-Content-Type-Options":"nosniff","Vary":"Origin"};
const isUUID=x=>typeof x==="string"&&UUID.test(x);
const isSHA=x=>typeof x==="string"&&SHA.test(x);
const obj=x=>!!x&&typeof x==="object"&&!Array.isArray(x);
const exact=(x,names)=>obj(x)&&Object.keys(x).sort().join(",")===names.split(",").sort().join(",");
const version=x=>Number.isSafeInteger(x)&&x>=1&&x<=2147483647;
const revision=x=>Number.isSafeInteger(x)&&x>=1&&x<=50;
const isAction=x=>x==="publish"||x==="finalize";
class Denied extends Error{constructor(status){super("PUBLICATION_UNAVAILABLE");this.status=status;}}
function must(value,status=409){if(!value)throw new Denied(status);}
function cors(){return {...PRIVATE,"Access-Control-Allow-Origin":ORIGIN,"Access-Control-Allow-Headers":"authorization, apikey, content-type, x-client-info","Access-Control-Allow-Methods":"POST, OPTIONS"};}
function json(body,status=200){return new Response(JSON.stringify(body),{status,headers:{...cors(),"Content-Type":"application/json; charset=utf-8"}});}
export async function bounded(body,max){
 must(body,400);const reader=body.getReader(),chunks=[];let n=0;
 try{
  while(true){const {done,value}=await reader.read();if(done)break;must(value instanceof Uint8Array);n+=value.byteLength;if(n>max){await reader.cancel();throw new Denied(409);}chunks.push(value);}
  const out=new Uint8Array(n);let i=0;for(const chunk of chunks){out.set(chunk,i);i+=chunk.byteLength;}return out;
 }finally{reader.releaseLock();}
}
const inputKeys="schoolId,caseId,bindingId,action,configurationVersion,caseVersion,expectedEventId,sha256,operationKey";
export function parseInput(raw){
 must(exact(raw,inputKeys)&&[raw.schoolId,raw.caseId,raw.bindingId,raw.operationKey].every(isUUID)&&isAction(raw.action)&&version(raw.configurationVersion)&&version(raw.caseVersion)&&(raw.expectedEventId===null||isUUID(raw.expectedEventId))&&isSHA(raw.sha256),400);
 if(raw.action==="finalize")must(isUUID(raw.expectedEventId),400);
 return {schoolId:raw.schoolId,caseId:raw.caseId,bindingId:raw.bindingId,action:raw.action,configurationVersion:raw.configurationVersion,caseVersion:raw.caseVersion,expectedEventId:raw.expectedEventId,sha256:raw.sha256,operationKey:raw.operationKey};
}
// This is NOT JWT verification. The adapter calls GoTrue /auth/v1/user first
// with this exact token, and passes only its verified user response here.
// Never call with a browser-supplied or unverified user object.
export function identityFromVerifiedUser(token,user,now=Math.floor(Date.now()/1000)){
 must(typeof token==="string"&&/^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(token)&&token.length<=16000&&obj(user)&&isUUID(user.id)&&user.is_anonymous!==true,403);
 let claims;
 try{
  const payload=token.split(".")[1];
  const bin=atob(payload.replaceAll("-","+").replaceAll("_","/")+"=".repeat((4-payload.length%4)%4));
  claims=JSON.parse(new TextDecoder("utf-8",{fatal:true}).decode(Uint8Array.from(bin,c=>c.charCodeAt(0))));
 }catch{throw new Denied(403);}
 must(obj(claims)&&claims.sub===user.id&&claims.role==="authenticated"&&claims.is_anonymous!==true&&isUUID(claims.session_id)&&Number.isSafeInteger(claims.exp)&&claims.exp>now&&claims.exp<=now+86400,403);
 return {actorId:user.id,sessionId:claims.session_id,exp:claims.exp};
}
function identity(v){
 const now=Math.floor(Date.now()/1000);
 must(exact(v,"actorId,sessionId,exp")&&isUUID(v.actorId)&&isUUID(v.sessionId)&&Number.isSafeInteger(v.exp)&&v.exp>now&&v.exp<=now+86400,403);
 return {actorId:v.actorId,sessionId:v.sessionId,exp:v.exp};
}
const proofKeys=inputKeys+",schoolYearId,classId,periodId,revision,sourceDigest,fingerprint,bytes,replayed,specimenOnly";
export function parseProof(raw,input){
 must(exact(raw,proofKeys),403);
 for(const k of inputKeys.split(","))must(raw[k]===input[k],409);
 must([raw.schoolYearId,raw.classId,raw.periodId].every(isUUID)&&revision(raw.revision)&&input.caseVersion===3*raw.revision&&isSHA(raw.sourceDigest)&&isSHA(raw.fingerprint)&&Number.isSafeInteger(raw.bytes)&&raw.bytes>=500&&raw.bytes<=MAX&&raw.specimenOnly===true&&typeof raw.replayed==="boolean");
 must(input.action==="publish"||raw.replayed===false);
 return {...input,schoolYearId:raw.schoolYearId,classId:raw.classId,periodId:raw.periodId,revision:raw.revision,sourceDigest:raw.sourceDigest,fingerprint:raw.fingerprint,bytes:raw.bytes,replayed:raw.replayed,specimenOnly:true};
}
export function pathFor(p){
 const r=p.revision??p.documentRevision;
 must(revision(r)&&(p.revision===undefined||p.documentRevision===undefined||p.revision===p.documentRevision));
 const path=["r25",p.schoolId,p.schoolYearId,p.classId,p.periodId,p.caseId,"revision-"+r+"-"+p.sourceDigest+"-"+p.sha256+".pdf"].join("/");
 must(isR25ObjectPath(path));return path;
}
export function isR25ObjectPath(path){
 if(typeof path!=="string"||path.length>400)return false;
 const parts=path.split("/");
 return parts.length===7&&parts[0]==="r25"&&parts.slice(1,6).every(isUUID)&&/^revision-([1-9]|[1-4][0-9]|50)-[a-f0-9]{64}-[a-f0-9]{64}\.pdf$/.test(parts[6]);
}
export async function verifiedBytes(response,p){
 must(response instanceof Response&&response.status===200&&!response.redirected);
 must(response.headers.get("content-type")?.split(";")[0].trim().toLowerCase()==="application/pdf");
 const length=response.headers.get("content-length");
 if(length!==null)must(/^\d+$/.test(length)&&Number(length)===p.bytes);
 const bytes=await bounded(response.body,p.bytes);
 must(bytes.byteLength===p.bytes&&new TextDecoder().decode(bytes.subarray(0,5))==="%PDF-");
 const sha=Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",bytes)),v=>v.toString(16).padStart(2,"0")).join("");
 must(sha===p.sha256);return bytes;
}
export function parseResult(raw,input){
 must(exact(raw,"bindingId,caseId,eventId,action,replayed")&&raw.bindingId===input.bindingId&&raw.caseId===input.caseId&&isUUID(raw.eventId)&&raw.action==="published"&&typeof raw.replayed==="boolean"&&(input.action==="publish"||!raw.replayed));
 return {bindingId:raw.bindingId,caseId:raw.caseId,eventId:raw.eventId,action:"published",replayed:raw.replayed};
}
export function createPublicationHandler(io){
 return async req=>{
  if(req.headers.get("origin")!==ORIGIN)return new Response("Access denied",{status:403,headers:PRIVATE});
  if(req.method==="OPTIONS")return new Response(null,{status:204,headers:cors()});
  if(req.method!=="POST")return json({error:"PUBLICATION_UNAVAILABLE"},405);
  let committing=false;
  try{
   const authorization=req.headers.get("authorization")??"";
   must(/^Bearer [A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(authorization)&&authorization.length<=16007,401);
   const token=authorization.slice(7);
   must(req.headers.get("content-type")?.split(";")[0].trim().toLowerCase()==="application/json",400);
   let raw;try{raw=JSON.parse(new TextDecoder("utf-8",{fatal:true}).decode(await bounded(req.body,2048)));}catch{throw new Denied(400);}
   const input=parseInput(raw),actor=identity(await io.verifyUser(token));
   const before=parseProof(await io.readProof(token,input),input);
   must(!req.signal.aborted,403);
   const path=pathFor(before);must(isR25ObjectPath(path));
   const bytes=await verifiedBytes(await io.download(BUCKET,path),before);
   const afterActor=identity(await io.verifyUser(token));must(JSON.stringify(actor)===JSON.stringify(afterActor),403);
   const after=parseProof(await io.readProof(token,input),input);
   must(JSON.stringify(before)===JSON.stringify(after),409);
   must(!req.signal.aborted,403);
   // The commit can succeed even if its response is lost. Never claim rollback
   // from a transport failure, never retry automatically. Re-read controls.
   committing=true;
   return json(parseResult(await io.commit(input,actor,bytes),input));
  }catch(e){
   return committing?json({error:"PUBLICATION_UNCONFIRMED"},409):json({error:"PUBLICATION_UNAVAILABLE"},e instanceof Denied?e.status:403);
  }
 };
}
