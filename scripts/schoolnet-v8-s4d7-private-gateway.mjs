// SCHOOLNET V8 S4-D.7 — disposable local-only PDF download gateway.
// NEVER import this server in Vite. No signed URLs or service_role exposed.
// A request requires JWT GoTrue + live DB reader RPC + private artifact hash.
import {createServer} from "node:http";
import {spawnSync} from "node:child_process";
import {createHash} from "node:crypto";
import {fileURLToPath} from "node:url";
import {join} from "node:path";
import {createClient} from "@supabase/supabase-js";

const ROOT=fileURLToPath(new URL("../",import.meta.url));
const FIX=join(ROOT,"tests","s4c3c35-supabase-ci");
const API="http://127.0.0.1:55421";
const PORT=55977;
const CONTAINER="supabase_db_schoolnet_s4c3c35_full_auth_http_ci";
const BUCKET="schoolnet-v8-s4d6-private-lab";
const UUID="[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}";
const ROUTE=new RegExp("^/v8/s4d7/bulletin/("+UUID+")$","i");
const PREPARE=new RegExp("^/v8/s4d8/prepare/("+UUID+")$","i");
const LAB_ORIGINS=new Set(["http://localhost:5174","http://127.0.0.1:5174"]);
const SHA=/^[0-9a-f]{64}$/;
const IDENT=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
function run(exe,args,opts={}){
 const proc=spawnSync(exe,args,{
  cwd:opts.cwd||ROOT,encoding:"utf8",input:opts.input,
  timeout:30_000,maxBuffer:2_000_000,
  ...(process.platform==="win32"&&exe.endsWith(".cmd")?{shell:true}:{}),
 });
 if(proc.error||proc.status!==0)throw Error("S4D7_LOCAL_RUNTIME_UNAVAILABLE");
 return proc.stdout.trim();
}
function readStatus(output){
 const map={};
 for(const line of output.split(/\r?\n/)){
  const m=line.match(/^([A-Z_]+)=(.*)$/);
  if(m)map[m[1]]=m[2].replace(/^["']|["']$/g,"");
 }
 return map;
}
function boot(){
 let status;
 try{status=run(process.platform==="win32"?"supabase.exe":"supabase",
  ["status","-o","env"],{cwd:FIX});}
 catch{status=run(process.platform==="win32"?"npx.cmd":"npx",
  ["--yes","supabase@2.122.1","status","-o","env"],{cwd:FIX});}
 const vars=readStatus(status);
 if(vars.API_URL!==API||!vars.ANON_KEY||!vars.SERVICE_ROLE_KEY)
  throw Error("S4D7_DISPOSABLE_SUPABASE_REQUIRED");
 if(!run("docker",["ps","--format","{{.Names}}"]).split(/\r?\n/).includes(CONTAINER))
  throw Error("S4D7_DISPOSABLE_CONTAINER_REQUIRED");
 return vars;
}
const config=boot();
const service=createClient(API,config.SERVICE_ROLE_KEY,{
 auth:{autoRefreshToken:false,persistSession:false,detectSessionInUrl:false},
});
function cors(origin){
 return origin?{"Access-Control-Allow-Origin":origin,"Vary":"Origin"}:{};
}
function headers(res,code,origin=""){
 res.writeHead(code,{
  ...cors(origin),
  "Cache-Control":"private, no-store, no-cache, must-revalidate, max-age=0",
  "Pragma":"no-cache","Expires":"0",
  "Referrer-Policy":"no-referrer",
  "X-Content-Type-Options":"nosniff",
  "X-Robots-Tag":"noindex, nofollow",
  "Content-Security-Policy":"default-src 'none'; sandbox",
 });
}
async function liveRead(jwt,caseId){
 const bearer={"apikey":config.ANON_KEY,Authorization:"Bearer "+jwt};
 const userResponse=await fetch(API+"/auth/v1/user",{
  headers:bearer,signal:AbortSignal.timeout(12_000),
 });
 if(!userResponse.ok)return null;
 const identity=await userResponse.json().catch(()=>null);
 if(!identity||!IDENT.test(identity.id||""))return null;
 const rpcResponse=await fetch(API+
  "/rest/v1/rpc/schoolnet_v8_s4d7_read_document",{
  method:"POST",
  headers:{...bearer,"Content-Type":"application/json"},
  body:JSON.stringify({p_case_id:caseId}),
  signal:AbortSignal.timeout(12_000),
 });
 if(!rpcResponse.ok)return null;
 const data=await rpcResponse.json().catch(()=>null);
 if(!data||data.caseId!==caseId||data.documentStatus!=="published"||
    !SHA.test(data.pdfSha256||"")||!Number.isInteger(data.bytes)||
    data.bytes<500||data.bytes>1_048_576)return null;
 return data;
}
function trustedPrivatePath(caseId,verified){
 // No untrusted caller can choose the file path. Private Postgres lookup is
 // only AFTER the JWT's live family/school authorization succeeds.
 if(!IDENT.test(caseId))throw Error("S4D7_INVALID_DOCUMENT_ID");
 const sql="SELECT jsonb_build_object("+
  "'path',a.object_path,'sha256',a.pdf_sha256,'bytes',a.bytes,"+
  "'revision',a.document_revision,'caseId',a.case_id)"+
  " FROM schoolnet_private.school_bulletin_v2_pdf_artifacts a"+
  " JOIN schoolnet_private.school_bulletin_v2_cases c ON c.id=a.case_id"+
  " AND c.school_id=a.school_id AND c.snapshot_id=a.snapshot_id"+
  " AND c.document_revision=a.document_revision AND c.state='published'"+
  " JOIN schoolnet_private.school_bulletin_v2_publications p"+
  " ON p.school_id=a.school_id AND p.case_id=a.case_id"+
  " AND p.withdrawn_at IS NULL AND p.artifact_ref=a.object_path"+
  " AND p.artifact_digest=a.pdf_sha256"+
  " WHERE a.case_id='"+caseId+"'::uuid AND a.bucket_id='"+BUCKET+"'"+
  " AND a.status='prepared' LIMIT 1;";
 const out=run("docker",["exec","-i",CONTAINER,"psql","-X","-At","-U",
  "postgres","-d","postgres","-v","ON_ERROR_STOP=1","-c",sql]);
 let data;
 try{data=JSON.parse(out.split(/\r?\n/).find(x=>x.startsWith("{"))||"");}
 catch{throw Error("S4D7_PRIVATE_ARTIFACT_NOT_FOUND");}
 if(data.caseId!==caseId||data.sha256!==verified.pdfSha256||
    data.bytes!==verified.bytes||data.revision!==verified.documentRevision||
    typeof data.path!=="string"||data.path.length>400||
    !/^[a-z0-9/.-]+$/i.test(data.path)||data.path.includes(".."))
   throw Error("S4D7_ARTIFACT_METADATA_CONFLICT");
 return data.path;
}

async function liveAdminPrepare(jwt,caseId){
 const bearer={apikey:config.ANON_KEY,Authorization:"Bearer "+jwt};
 const user=await fetch(API+"/auth/v1/user",{
  headers:bearer,signal:AbortSignal.timeout(12000),
 });
 if(!user.ok)return null;
 const who=await user.json().catch(()=>null);
 if(!who||!IDENT.test(who.id||""))return null;
 const result=await fetch(API+"/rest/v1/rpc/schoolnet_v8_s4d8_admin_controls",{
  method:"POST",headers:{...bearer,"Content-Type":"application/json"},
  body:JSON.stringify({p_case_id:caseId}),signal:AbortSignal.timeout(12000),
 });
 if(!result.ok)return null;
 const data=await result.json().catch(()=>null);
 if(!data||data.caseId!==caseId||data.state!=="authorized_for_publication"||
    data.canPrepare!==true)return null;
 return data;
}
async function preparePrivateLabPdf(res,origin,caseId,jwt){
 try{
  // A service key never enters the browser; the server checks a real JWT
  // and current execute_publication mandate before invoking the worker.
  const allowed=await liveAdminPrepare(jwt,caseId);
  if(!allowed){headers(res,403,origin);res.end("Access denied");return;}
  const prepared=spawnSync(process.execPath,[
    "scripts/schoolnet-v8-s4d6-private-pdf.mjs","--case-id",caseId
  ],{cwd:ROOT,encoding:"utf8",timeout:120000,maxBuffer:200000});
  if(prepared.error||prepared.status!==0){
   headers(res,503,origin);res.end("PDF unavailable");return;
  }
  const after=await liveAdminPrepare(jwt,caseId);
  if(!after||after.pdfPrepared!==true){
   headers(res,503,origin);res.end("PDF not verified");return;
  }
  res.writeHead(200,{
   ...cors(origin),
   "Content-Type":"application/json; charset=utf-8",
   "Cache-Control":"no-store","X-Content-Type-Options":"nosniff",
  });
  res.end(JSON.stringify({caseId,pdfPrepared:true}));
 }catch{
  headers(res,503,origin);res.end("PDF unavailable");
 }
}

const server=createServer(async(req,res)=>{
 const host=req.headers.host||"";
 const pathname=new URL(req.url||"/","http://127.0.0.1:"+PORT);
 const match=ROUTE.exec(pathname.pathname);
 const prepareMatch=PREPARE.exec(pathname.pathname);
 const auth=req.headers.authorization||"";
 const origin=req.headers.origin||"";
 const trustedOrigin=origin===""||LAB_ORIGINS.has(origin);
 const isRoute=Boolean(match||prepareMatch);
 const trustedHost=host==="127.0.0.1:"+PORT;
 if(req.method==="OPTIONS"){
  if(!origin||!trustedOrigin||!trustedHost||pathname.search||!isRoute){
   headers(res,403);res.end("Access denied");return;
  }
  res.writeHead(204,{
   ...cors(origin),
   "Access-Control-Allow-Methods":prepareMatch?"POST, OPTIONS":"GET, OPTIONS",
   "Access-Control-Allow-Headers":"Authorization",
   "Access-Control-Max-Age":"0",
   "Access-Control-Allow-Private-Network":"true",
   "Cache-Control":"no-store",
  });
  res.end();return;
 }
 if(!trustedHost||!trustedOrigin||pathname.search||!isRoute||
  !/^Bearer [A-Za-z0-9._-]{50,8000}$/.test(auth)||
  !(req.method==="GET"&&match||req.method==="POST"&&prepareMatch)){
  headers(res,403);res.end("Access denied");return;
 }
 const caseId=(match||prepareMatch)[1].toLowerCase(),jwt=auth.slice(7);
 if(prepareMatch){
  if(req.headers["content-length"]&&req.headers["content-length"]!=="0"){
   headers(res,403,origin);res.end("Access denied");return;
  }
  await preparePrivateLabPdf(res,origin,caseId,jwt);return;
 }
 try{
  const allowed=await liveRead(jwt,caseId);
  if(!allowed){headers(res,403,origin);res.end("Access denied");return;}
  const path=trustedPrivatePath(caseId,allowed);
  const {data:blob,error}=await service.storage.from(BUCKET).download(path);
  if(error||!blob)throw Error("S4D7_PRIVATE_READ_FAILED");
  const bytes=Buffer.from(await blob.arrayBuffer());
  const digest=createHash("sha256").update(bytes).digest("hex");
  if(digest!==allowed.pdfSha256||bytes.length!==allowed.bytes)
    throw Error("S4D7_PRIVATE_PDF_TAMPERED");
  // Recheck family relationship and withdrawal AFTER reading private bytes,
  // so revoked links cannot keep using a cached earlier permission decision.
  const again=await liveRead(jwt,caseId);
  if(!again||again.pdfSha256!==digest||again.documentRevision!==allowed.documentRevision){
   headers(res,403,origin);res.end("Access denied");return;
  }
  res.writeHead(200,{
   ...cors(origin),
   "Content-Type":"application/pdf",
   "Content-Length":String(bytes.length),
   "Content-Disposition":'attachment; filename="schoolnet-lab-'+caseId+'.pdf"',
   "Cache-Control":"private, no-store, no-cache, must-revalidate, max-age=0",
   "Pragma":"no-cache","Expires":"0",
   "Referrer-Policy":"no-referrer",
   "X-Content-Type-Options":"nosniff","X-Robots-Tag":"noindex, nofollow",
  });
  res.end(bytes);
 }catch{
  headers(res,503,origin);res.end("Document unavailable");
 }
});
server.listen(PORT,"127.0.0.1",()=>{
 console.log("S4D7_LOCAL_PRIVATE_GATEWAY_READY 127.0.0.1:"+PORT);
});
