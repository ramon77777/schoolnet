// Operational document route, separate from the unchanged specimen handler.
// A read-only administrative download; no Storage write, public URL or publication.
import {ORIGIN,bounded,verifiedBytes,identityFromVerifiedUser} from "./publication.mjs";
const keys=["schoolId","schoolYearId","classId","periodId","studentId","snapshotId"];
const uuid=v=>typeof v==="string"&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(v);
const hash=v=>typeof v==="string"&&/^[0-9a-f]{64}$/.test(v);
const object=v=>v&&typeof v==="object"&&!Array.isArray(v);
const exact=(v,names)=>object(v)&&Object.keys(v).length===names.length&&names.every(k=>Object.hasOwn(v,k));
const need=x=>{if(!x)throw Error("R25_OPERATIONAL_PDF_UNAVAILABLE");};
const headers={"Cache-Control":"private, no-store, max-age=0","Pragma":"no-cache","X-Content-Type-Options":"nosniff","Vary":"Origin"};
const cors={...headers,"Access-Control-Allow-Origin":ORIGIN,"Access-Control-Allow-Headers":"authorization, apikey, content-type, x-client-info","Access-Control-Allow-Methods":"POST, OPTIONS","Access-Control-Expose-Headers":"content-type, content-length, x-schoolnet-sha256"};
const error=(status=403)=>new Response(JSON.stringify({error:"R25_OPERATIONAL_PDF_UNAVAILABLE"}),{status,headers:{...cors,"Content-Type":"application/json"}});
export function isOperationalPreviewPath(url){return new URL(url).pathname.endsWith("/schoolnet-r25-pdf-preparation/operational");}
function sourceOf(v,p){
 need(exact(v,["source","expected","sourceText"])&&exact(v.expected,[...keys,"caseId","sourceDigest","documentRevision","documentKind"])&&
  keys.every(k=>v.expected[k]===p[k])&&uuid(v.expected.caseId)&&hash(v.expected.sourceDigest)&&v.expected.documentKind==="OPERATIONAL_UNSIGNED"&&Number.isInteger(v.expected.documentRevision)&&v.expected.documentRevision>=1&&v.expected.documentRevision<=50&&
  object(v.source)&&v.source.caseState==="approved"&&Object.keys(v.expected).every(k=>v.source[k]===v.expected[k])&&
  typeof v.sourceText==="string"&&new TextEncoder().encode(v.sourceText).length<=2097152);
 return v;
}
export function createOperationalPreviewHandler(io,render){
 return async req=>{
  if(req.headers.get("origin")!==ORIGIN)return new Response("Access denied",{status:403,headers});
  if(req.method==="OPTIONS")return new Response(null,{status:204,headers:cors});
  if(req.method!=="POST")return error(405);
  try{
   need(io.enabled()===true&&!req.signal.aborted);
   const auth=req.headers.get("authorization")??"";
   need(/^Bearer [A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(auth)&&auth.length<=16007);
   need(req.headers.get("content-type")?.split(";")[0].trim().toLowerCase()==="application/json");
   const p=JSON.parse(new TextDecoder("utf-8",{fatal:true}).decode(await bounded(req.body,2048)));
   need(exact(p,keys)&&keys.every(k=>uuid(p[k])));
   const token=auth.slice(7),actor=await io.verifyUser(token);
   need(object(actor)&&uuid(actor.actorId)&&uuid(actor.sessionId)&&Number.isSafeInteger(actor.exp));
   const src=sourceOf(await io.source(p,token),p);
   const rendered=render(src.source,src.expected,src.sourceText);
   need(rendered.bytes instanceof Uint8Array&&rendered.bytes.byteLength>=500&&rendered.bytes.byteLength<=1048576&&hash(rendered.sha256));
   const bytes=await verifiedBytes(new Response(new Uint8Array(rendered.bytes),{headers:{"Content-Type":"application/pdf"}}),{sha256:rendered.sha256,bytes:rendered.bytes.byteLength});
   // Another authorization + exact source query after rendering. No PDF if
   // the session, administrative role or source changed while rendering.
   const after=sourceOf(await io.source(p,token),p);
   need(!req.signal.aborted&&src.sourceText===after.sourceText&&src.source.photoBase64===after.source.photoBase64&&
    src.expected.sourceDigest===after.expected.sourceDigest&&JSON.stringify(actor)===JSON.stringify(await io.verifyUser(token)));
   return new Response(bytes,{status:200,headers:{...cors,"Content-Type":"application/pdf","Content-Length":String(bytes.byteLength),
    "Content-Disposition":'attachment; filename="SCHOOLNET-bulletin-a-signer.pdf"',"x-schoolnet-sha256":rendered.sha256}});
  }catch{return error();}
 };
}
const PROD="https://anttmbhaphkhmkoqsofd.supabase.co";
export function createOperationalPreviewIO({url,anon,enabled,fetchImpl=fetch}){
 const project=typeof url==="string"?url.replace(/\/$/,""):"";
 const ready=()=>project===PROD&&enabled==="true"&&typeof anon==="string"&&anon.trim().length>0;
 const hdr=token=>({apikey:anon,Authorization:"Bearer "+token,"Cache-Control":"no-cache"});
 async function send(path,method,token,body,max){
  need(ready());const res=await fetchImpl(project+path,{method,headers:{...hdr(token),...(body?{"Content-Type":"application/json","Content-Profile":"public","Accept-Profile":"public"}:{})},
   ...(body?{body:JSON.stringify(body)}:{}),redirect:"error",signal:AbortSignal.timeout(20000)});
  need(res instanceof Response&&res.ok&&!res.redirected);
  const raw=JSON.parse(new TextDecoder("utf-8",{fatal:true}).decode(await bounded(res.body,max)));
  need(object(raw));return raw;
 }
 return {enabled:ready,
  async verifyUser(token){return identityFromVerifiedUser(token,await send("/auth/v1/user","GET",token,null,65536));},
  source(p,token){return send("/rest/v1/rpc/schoolnet_r25_operational_document","POST",token,{
   p_action:"source",p_school:p.schoolId,p_year:p.schoolYearId,p_class:p.classId,p_period:p.periodId,p_student:p.studentId,p_expected_snapshot:p.snapshotId
  },8388608);}
 };
}
