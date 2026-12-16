// R2.5 candidate. The trusted server alone sees frozen source/photo, path,
// privileged credentials and bytes; no client-selected actor or file.
import {BUCKET,ORIGIN,bounded,verifiedBytes} from "./publication.mjs";
const UUID=/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/;
const SHA=/^[a-f0-9]{64}$/;
const uuid=v=>typeof v==="string"&&UUID.test(v),hash=v=>typeof v==="string"&&SHA.test(v);
const obj=v=>!!v&&typeof v==="object"&&!Array.isArray(v);
const exact=(v,k)=>obj(v)&&Object.keys(v).sort().join(",")===k.split(",").sort().join(",");
const version=v=>Number.isSafeInteger(v)&&v>=1&&v<=2147483647;
const size=v=>Number.isSafeInteger(v)&&v>=500&&v<=1048576;
const revision=v=>Number.isSafeInteger(v)&&v>=1&&v<=50;
// Separate path validation: the publication/family transports remain R1-only.
export function isR25PreparationPath(path){
 if(typeof path!=="string"||path.length>400)return false;
 const parts=path.split("/");
 return parts.length===7&&parts[0]==="r25"&&parts.slice(1,6).every(uuid)&&/^revision-([1-9]|[1-4][0-9]|50)-[a-f0-9]{64}-[a-f0-9]{64}\.pdf$/.test(parts[6]);
}
export function preparationPathFor(p){
 const path=["r25",p.schoolId,p.schoolYearId,p.classId,p.periodId,p.caseId,"revision-"+p.documentRevision+"-"+p.sourceDigest+"-"+p.sha256+".pdf"].join("/");
 if(!revision(p.documentRevision)||!isR25PreparationPath(path))throw Error("PDF_UNAVAILABLE");
 return path;
}
const nilUuid=v=>v===null||uuid(v);
const headers={"Cache-Control":"private, no-store, max-age=0","Pragma":"no-cache","X-Content-Type-Options":"nosniff","Vary":"Origin"};
const cors=()=>({...headers,"Access-Control-Allow-Origin":ORIGIN,"Access-Control-Allow-Headers":"authorization, apikey, content-type, x-client-info","Access-Control-Allow-Methods":"POST, OPTIONS","Access-Control-Expose-Headers":"content-type, content-length"});
const json=(v,status=200)=>new Response(JSON.stringify(v),{status,headers:{...cors(),"Content-Type":"application/json; charset=utf-8"}});
class Denied extends Error{constructor(status=409){super("PDF_UNAVAILABLE");this.status=status;}}
const need=(v,status=409)=>{if(!v)throw new Denied(status);};
function identity(v){
 const now=Math.floor(Date.now()/1000);
 need(exact(v,"actorId,sessionId,exp")&&uuid(v.actorId)&&uuid(v.sessionId)&&Number.isSafeInteger(v.exp)&&v.exp>now&&v.exp<=now+86400,403);
 return {actorId:v.actorId,sessionId:v.sessionId,exp:v.exp};
}
function inputOf(v){
 need(obj(v)&&["status","prepare","preview","visa"].includes(v.action),400);
 const read=v.action==="preview"||v.action==="visa";
 need(exact(v,"schoolId,caseId,caseVersion,action"+(read?",artifactId,sha256,bytes":""))&&uuid(v.schoolId)&&uuid(v.caseId)&&version(v.caseVersion),400);
 if(read)need(uuid(v.artifactId)&&hash(v.sha256)&&size(v.bytes),400);
 return v;
}
function sourceOf(v,i){
 need(exact(v,"caseId,caseVersion,source,expected,sourceText,reservationSha256,reservationBytes,artifactId,visaId,specimenOnly")&&v.caseId===i.caseId&&v.caseVersion===i.caseVersion&&v.specimenOnly===true,403);
 const e=v.expected;
 need(exact(e,"schoolId,schoolYearId,classId,periodId,studentId,caseId,snapshotId,sourceDigest,documentRevision")&&e.schoolId===i.schoolId&&e.caseId===i.caseId&&[e.schoolYearId,e.classId,e.periodId,e.studentId,e.snapshotId].every(uuid)&&revision(e.documentRevision)&&i.caseVersion===3*e.documentRevision&&hash(e.sourceDigest));
 need(obj(v.source)&&v.source.caseState==="approved"&&Object.keys(e).every(k=>v.source[k]===e[k])&&typeof v.sourceText==="string"&&new TextEncoder().encode(v.sourceText).length<=2097152);
 need((v.reservationSha256===null&&v.reservationBytes===null)||(hash(v.reservationSha256)&&size(v.reservationBytes)));
 need(nilUuid(v.artifactId)&&nilUuid(v.visaId)&&(!v.artifactId||hash(v.reservationSha256))&&(!v.visaId||uuid(v.artifactId)));
 return v;
}
function statusOf(v){return {caseId:v.caseId,caseVersion:v.caseVersion,artifactId:v.artifactId,visaId:v.visaId,sha256:v.reservationSha256,bytes:v.reservationBytes,specimenOnly:true};}
function checkFile(v,i,p){
 need(exact(v,"caseId,caseVersion,sha256,bytes,path,fingerprint,artifactId,visaId")&&v.caseId===i.caseId&&v.caseVersion===i.caseVersion&&v.sha256===p.sha256&&v.bytes===p.bytes&&v.path===p.path&&hash(v.fingerprint)&&nilUuid(v.artifactId)&&nilUuid(v.visaId)&&(!v.visaId||v.artifactId));
 return {caseId:v.caseId,caseVersion:v.caseVersion,sha256:v.sha256,bytes:v.bytes,path:v.path,fingerprint:v.fingerprint,artifactId:v.artifactId,visaId:v.visaId};
}
const fileArgs=(sha256,bytes,path)=>({sha256,bytes,path});
function descriptor(src,sha,n){
 const path=preparationPathFor({...src.expected,sha256:sha});need(hash(sha)&&size(n)&&isR25PreparationPath(path));return fileArgs(sha,n,path);
}
function resultOf(v,i,p,action,artifactId=null){
 need(exact(v,"artifactId,visaId,sha256,bytes,action,replayed,caseId,caseVersion,specimenOnly")&&v.caseId===i.caseId&&v.caseVersion===i.caseVersion&&v.sha256===p.sha256&&v.bytes===p.bytes&&v.action===action&&v.specimenOnly===true&&uuid(v.artifactId)&&nilUuid(v.visaId)&&typeof v.replayed==="boolean");
 if(artifactId!==null)need(v.artifactId===artifactId);
 if(action==="visa")need(uuid(v.visaId));
 return {caseId:v.caseId,caseVersion:v.caseVersion,artifactId:v.artifactId,visaId:v.visaId,sha256:v.sha256,bytes:v.bytes,action:v.action,replayed:v.replayed,specimenOnly:true};
}
export function createPdfPreparationHandler(io,render){
 return async req=>{
  if(req.headers.get("origin")!==ORIGIN)return new Response("Access denied",{status:403,headers});
  if(req.method==="OPTIONS")return new Response(null,{status:204,headers:cors()});
  if(req.method!=="POST")return json({error:"PDF_UNAVAILABLE"},405);
  let mutation=false;
  try{
   const auth=req.headers.get("authorization")??"";
   need(/^Bearer [A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(auth)&&auth.length<=16007,401);
   need(req.headers.get("content-type")?.split(";")[0].trim().toLowerCase()==="application/json",400);
   let raw;try{raw=JSON.parse(new TextDecoder("utf-8",{fatal:true}).decode(await bounded(req.body,2048)));}catch{throw new Denied(400);}
   const i=inputOf(raw),token=auth.slice(7),actor=identity(await io.verifyUser(token));
   const reverify=async()=>{need(!req.signal.aborted,403);need(JSON.stringify(identity(await io.verifyUser(token)))===JSON.stringify(actor),403);};
   const worker=(action,p=null,fp=null,bytes=null)=>io.worker(i,actor,action,p,fp,bytes);
   const src=sourceOf(await worker("source"),i);
   if(i.action==="status"){await reverify();return json(statusOf(src));}
   // Never upload into an absent/misconfigured/public bucket. No auto-create.
   need(await io.privateBucket()===true);
   if(i.action==="prepare"){
    const rendered=render(src.source,src.expected,src.sourceText);
    need(rendered?.bytes instanceof Uint8Array&&size(rendered.bytes.byteLength)&&hash(rendered.sha256));
    const p=descriptor(src,rendered.sha256,rendered.bytes.byteLength);
    if(src.reservationSha256!==null)need(src.reservationSha256===p.sha256&&src.reservationBytes===p.bytes);
    // Independently check the actual renderer output, not merely its claimed SHA.
    await verifiedBytes(new Response(new Uint8Array(rendered.bytes),{headers:{"Content-Type":"application/pdf"}}),p);
    await reverify();
    mutation=true;
    const reserved=await worker("reserve",p);
    need(exact(reserved,"caseId,caseVersion,sha256,bytes,path,reserved")&&reserved.caseId===i.caseId&&reserved.caseVersion===i.caseVersion&&reserved.sha256===p.sha256&&reserved.bytes===p.bytes&&reserved.path===p.path&&reserved.reserved===true);
    await reverify();need(await io.privateBucket()===true);
    // Do not upload a registered file again (even if missing). A prior
    // incomplete attempt may have uploaded the exact reserved object.
    // Never overwrite. Existing-object responses must still pass full proof.
    if(src.artifactId===null)await io.uploadOnce(BUCKET,p.path,rendered.bytes);
    const before=checkFile(await worker("inspect",p),i,p);
    if(src.artifactId!==null)need(before.artifactId===src.artifactId);
    const bytes=await verifiedBytes(await io.download(BUCKET,p.path),p);
    await reverify();need(await io.privateBucket()===true);
    const after=checkFile(await worker("inspect",p),i,p);
    need(JSON.stringify(before)===JSON.stringify(after));
    const result=resultOf(await worker("register",p,after.fingerprint,bytes),i,p,"register",after.artifactId);
    await reverify();return json(result);
   }
   need(src.artifactId===i.artifactId&&src.reservationSha256===i.sha256&&src.reservationBytes===i.bytes);
   const p=descriptor(src,i.sha256,i.bytes);
   const before=checkFile(await worker("inspect",p),i,p);
   need(before.artifactId===i.artifactId&&before.visaId===src.visaId);
   const bytes=await verifiedBytes(await io.download(BUCKET,p.path),p);
   await reverify();need(await io.privateBucket()===true);
   const after=checkFile(await worker("inspect",p),i,p);
   need(JSON.stringify(before)===JSON.stringify(after));
   if(i.action==="preview"){
    await reverify();
    return new Response(bytes,{status:200,headers:{...cors(),"Content-Type":"application/pdf","Content-Length":String(bytes.byteLength),"Content-Disposition":'attachment; filename="SCHOOLNET-Specimen-R25-R'+src.expected.documentRevision+'.pdf"'}});
   }
   mutation=true;
   const result=resultOf(await worker("visa",p,after.fingerprint,bytes),i,p,"visa",i.artifactId);
   await reverify();return json(result);
  }catch(e){return mutation?json({error:"PDF_RESULT_UNCONFIRMED"},409):json({error:"PDF_UNAVAILABLE"},e instanceof Denied?e.status:403);}
 };
}
