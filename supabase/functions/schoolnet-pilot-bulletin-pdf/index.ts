import {createClient} from "npm:@supabase/supabase-js@2.90.1";
import {createHash} from "node:crypto";
import {Buffer} from "node:buffer";
import {renderHostedPilotBulletin} from "./schoolnetPrivatePdf.mjs";
import {renderProfessionalPilotBulletin} from "./schoolnetProfessionalPdf.mjs";
const PROFESSIONAL="SCHOOLNET_PROFESSIONAL_A4_V1";

const PROJECT="https://anttmbhaphkhmkoqsofd.supabase.co";
const ADMIN="616cd60a-5d06-4451-8e85-9fcc583f2774";
const BUCKET="schoolnet-v2-pilot-private-pdf";
const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const SHA=/^[0-9a-f]{64}$/;
const allowedOrigins=new Set(["http://localhost:5173","http://127.0.0.1:5173"]);
const baseHeaders={"Cache-Control":"private, no-store","X-Content-Type-Options":"nosniff","Vary":"Origin"};
function headers(origin:string){return {...baseHeaders,"Access-Control-Allow-Origin":origin,
 "Access-Control-Allow-Headers":"authorization, apikey, content-type, x-client-info",
 "Access-Control-Allow-Methods":"POST, OPTIONS","Access-Control-Expose-Headers":"content-type,content-length"};}
function json(origin:string,status:number,data:Record<string,unknown>){return new Response(JSON.stringify(data),{status,headers:{...headers(origin),"Content-Type":"application/json; charset=utf-8"}});}
class Denied extends Error{constructor(public status:number){super("PILOT_PDF_DENIED");}}
function assert(x:unknown,status=409):asserts x{if(!x)throw new Denied(status);}
async function body(req:Request){
 assert(req.headers.get("content-type")?.toLowerCase().startsWith("application/json"),400);
 const reader=req.body?.getReader();assert(reader,400);
 const decoder=new TextDecoder("utf-8",{fatal:true});let size=0,txt="";
 try{
  while(true){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;
   if(size>4096){await reader.cancel();throw new Denied(400);}txt+=decoder.decode(value,{stream:true});}
  txt+=decoder.decode();return JSON.parse(txt);
 }catch{throw new Denied(400);}
 finally{reader.releaseLock();}
}
function claimsOf(token:string){
 try{
  const parts=token.split(".");assert(parts.length===3&&token.length<16384,401);
  return JSON.parse(Buffer.from(parts[1],"base64url").toString("utf8"));
 }catch{throw new Denied(401);}
}
Deno.serve(async(req:Request)=>{
 const origin=req.headers.get("origin")??"";
 if(!allowedOrigins.has(origin))return new Response("Access denied",{status:403,headers:baseHeaders});
 if(req.method==="OPTIONS")return new Response(null,{status:204,headers:headers(origin)});
 if(req.method!=="POST")return json(origin,405,{error:"METHOD"});
 try{
  const url=Deno.env.get("SUPABASE_URL")?.replace(/\/$/,"");
  const secret=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  assert(url===PROJECT&&secret,503);
  const authorization=req.headers.get("authorization");assert(authorization?.startsWith("Bearer "),401);
  const token=authorization!.slice(7);const claims=claimsOf(token);
  // GoTrue verifies signature/expiration. Decode claims only after verification
  // to bind its identity to a real, live session in the SQL bridge.
  const service=createClient(url,secret,{auth:{persistSession:false,autoRefreshToken:false}});
  const verify=async()=>{
   const {data,error}=await service.auth.getUser(token);
   assert(!error&&data.user&&data.user.id===ADMIN&&claims.sub===data.user.id&&claims.role==="authenticated"
    &&typeof claims.session_id==="string"&&UUID.test(claims.session_id)&&Number.isSafeInteger(claims.exp)&&claims.exp>Math.floor(Date.now()/1000),403);
   return data.user.id;
  };
  const actor=await verify();
  const input=await body(req);
  assert(input&&typeof input==="object"&&!Array.isArray(input)&&["prepare","preview","visa"].includes(input.action)
   &&typeof input.caseId==="string"&&UUID.test(input.caseId)&&Number.isSafeInteger(input.version)&&input.version>=1&&input.version<=200,400);
  const preparing=input.action==="prepare",keys=Object.keys(input).sort().join(",");
  const professional=input.format===PROFESSIONAL;
  assert(keys===(professional?(preparing?"action,caseId,format,version":"action,bytes,caseId,format,sha256,version"):(preparing?"action,caseId,version":"action,bytes,caseId,sha256,version")),400);
  if(!preparing)assert(typeof input.sha256==="string"&&SHA.test(input.sha256)&&Number.isSafeInteger(input.bytes)&&input.bytes>=500&&input.bytes<=1048576,400);
  const worker=async(action:string,sha:string|null=null,bytes:number|null=null,fp:string|null=null)=>{
   const {data,error}=await service.rpc(professional?"schoolnet_bulletin_v2_pilot_professional_pdf_worker":"schoolnet_bulletin_v2_pilot_pdf_worker",{
    p_actor:actor,p_session:claims.session_id,p_exp:claims.exp,p_case_id:input.caseId,p_expected_version:input.version,
    p_action:action,p_pdf_sha256:sha,p_bytes:bytes,p_fingerprint:fp,...(professional?{p_format:PROFESSIONAL}:{})});
   assert(!error&&data&&typeof data==="object",error?.code==="42501"?403:409);
   return data;
  };
  const bucket=async(create:boolean)=>{
   let r=await service.storage.getBucket(BUCKET);
   if(r.error&&create){
    await service.storage.createBucket(BUCKET,{public:false,fileSizeLimit:1048576,allowedMimeTypes:["application/pdf"]});
    r=await service.storage.getBucket(BUCKET);
   }
   const d=r.data;
   assert(!r.error&&d?.id===BUCKET&&d.public===false&&Number(d.file_size_limit)===1048576&&Array.isArray(d.allowed_mime_types)&&d.allowed_mime_types.length===1&&d.allowed_mime_types[0]==="application/pdf");
  };
  const checkPath=(path:unknown)=>{
   assert(typeof path==="string"&&path.length<=400&&/^[a-z0-9/.-]+$/.test(path)&&!path.includes(".."));
   return path;
  };
  const download=async(path:string,sha:string,n:number)=>{
   const {data,error}=await service.storage.from(BUCKET).download(checkPath(path));
   assert(!error&&data&&data.size===n&&n>=500&&n<=1048576);
   const bytes=Buffer.from(await data.arrayBuffer());
   assert(bytes.length===n&&bytes.subarray(0,5).toString("ascii")==="%PDF-"&&createHash("sha256").update(bytes).digest("hex")===sha);
   return bytes;
  };
  if(preparing){
   const src=await worker("source");
   // A retry after a committed manifest is handled by refreshing controls.
   assert(src.exists===false&&src.source?.caseId===input.caseId);
   const {bytes,sha256,info}=professional?renderProfessionalPilotBulletin(src.source):renderHostedPilotBulletin(src.source);
   assert(SHA.test(sha256)&&bytes.length>=500&&bytes.length<=1048576);
   const path=checkPath([info.schoolId,info.schoolYearId,info.classId,info.periodId,info.caseId,
    "revision-"+info.documentRevision+"-"+info.sourceDigest+"-"+sha256+".pdf"].join("/"));
   await bucket(true);
   if(professional){
    await verify();
    const reserved=await worker("reserve",sha256,bytes.length);
    assert(reserved.reserved===true&&reserved.path===path&&reserved.sha256===sha256&&reserved.bytes===bytes.length);
   }
   // Never upsert or replace an immutable object. Concurrent/retry uploads
   // may encounter an existing object; only exact verified bytes are accepted.
   await service.storage.from(BUCKET).upload(path,new Uint8Array(bytes),{contentType:"application/pdf",cacheControl:"0",upsert:false});
   const inspected=await worker("inspect",sha256,bytes.length);
   assert(inspected.path===path&&SHA.test(inspected.fingerprint)&&inspected.sha256===sha256&&inspected.bytes===bytes.length);
   await download(path,sha256,bytes.length);
   await verify();
   const registered=await worker("register",sha256,bytes.length,inspected.fingerprint);
   assert(registered.caseId===input.caseId&&registered.version===input.version&&registered.pdfPrepared===true);
   return json(origin,200,registered);
  }
  const sha=input.sha256,n=input.bytes;
  const inspected=await worker("preview",sha,n);
  assert(inspected.sha256===sha&&inspected.bytes===n&&SHA.test(inspected.fingerprint));
  await bucket(false);
  const bytes=await download(inspected.path,sha,n);
  await verify();
  if(input.action==="visa"){
   const result=await worker("visa",sha,n,inspected.fingerprint);
   assert(result.caseId===input.caseId&&result.version===input.version&&typeof result.visaAt==="string"&&Number.isFinite(Date.parse(result.visaAt)));
   return json(origin,200,result);
  }
  const after=await worker("preview",sha,n);
  assert(after.path===inspected.path&&after.fingerprint===inspected.fingerprint&&after.sha256===sha&&after.bytes===n);
  return new Response(new Uint8Array(bytes),{status:200,headers:{...headers(origin),"Content-Type":"application/pdf",
   "Content-Disposition":'attachment; filename="schoolnet-bulletin-specimen.pdf"',"Content-Length":String(n)}});
 }catch(e){
  // Do not leak JWT, private paths, PDF bytes, student details or SQL errors.
  return json(origin,e instanceof Denied?e.status:409,{error:"PILOT_PDF_UNAVAILABLE"});
 }
});
