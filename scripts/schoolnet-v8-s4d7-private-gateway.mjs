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
const EMIT=new RegExp("^/v8/s4g5/publish/("+UUID+")/([1-9][0-9]{0,2})/([0-9a-f]{64})/("+UUID+")$","i");
const PED_PREPARE=new RegExp("^/v8/s4g5/prepare/("+UUID+")/([1-9][0-9]{0,2})$","i");
const PED_PREVIEW=new RegExp("^/v8/s4g5/preview/("+UUID+")/([1-9][0-9]{0,2})/([0-9a-f]{64})$","i");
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


async function verifyEmissionSession(jwt){
 const resp=await fetch(API+"/auth/v1/user",{headers:{apikey:config.ANON_KEY,Authorization:"Bearer "+jwt},signal:AbortSignal.timeout(12000)});
 if(!resp.ok)return null;
 const who=await resp.json().catch(()=>null);
 let claims;try{claims=JSON.parse(Buffer.from(jwt.split(".")[1]||"","base64url").toString("utf8"));}catch{return null;}
 if(!who||!IDENT.test(who.id||"")||claims.sub!==who.id||claims.role!=="authenticated"||!IDENT.test(claims.session_id||"")
 ||!Number.isSafeInteger(claims.exp)||claims.exp<=Math.floor(Date.now()/1000))return null;
 return {id:who.id,session:claims.session_id,exp:claims.exp};
}
function ownerEmissionCall(actor,caseId,version,sha,key,fingerprint=null){
 // Every interpolated value is verified and bounded. No path or actor supplied
 // by a browser. SQL remains in the dedicated loopback Docker database.
 if(!IDENT.test(actor.id)||!IDENT.test(actor.session)||!IDENT.test(caseId)||!IDENT.test(key)||
 !SHA.test(sha)||!Number.isSafeInteger(version)||version<1||version>200||!Number.isSafeInteger(actor.exp)||
 (fingerprint!==null&&!SHA.test(fingerprint)))throw Error("S4G5C_INVALID_ARGUMENTS");
 const name=fingerprint===null?"s4g5c_candidate":"s4g5c_commit_verified_pdf";
 const args=["'"+caseId+"'::uuid",version,"'"+sha+"'","'"+key+"'","'"+actor.session+"'::uuid",actor.exp,...(fingerprint===null?[]:["'"+fingerprint+"'"])].join(",");
 const sql="BEGIN; SET LOCAL lock_timeout='3s'; SET LOCAL statement_timeout='10s'; "+
 "DO $actor$ BEGIN PERFORM set_config('request.jwt.claim.sub','"+actor.id+"',true); END $actor$; "+
 "SELECT schoolnet_private."+name+"("+args+"); COMMIT;";
 const out=run("docker",["exec","-i",CONTAINER,"psql","-X","-qAt","-U","postgres","-d","postgres","-v","ON_ERROR_STOP=1","-c",sql]);
 const line=out.split(/\r?\n/).find(x=>x.startsWith("{"));
 if(!line)throw Error("S4G5C_EMISSION_NOT_CONFIRMED");
 return JSON.parse(line);
}
async function emitPedagogicalPdf(res,origin,match,jwt){
 try{
  const caseId=match[1].toLowerCase(),version=Number(match[2]),sha=match[3].toLowerCase(),key=match[4].toLowerCase();
  const actor=await verifyEmissionSession(jwt);
  if(!actor){headers(res,403,origin);res.end("Access denied");return;}
  // Read metadata only after the owner helper checks the actual JWT identity,
  // current mandates, approved sources and exact visa. No public write RPC.
  const candidate=ownerEmissionCall(actor,caseId,version,sha,key);
  if(candidate.caseId!==caseId||candidate.sha256!==sha||!SHA.test(candidate.objectFingerprint||"")||
   !Number.isInteger(candidate.bytes)||candidate.bytes<500||candidate.bytes>1048576||
   typeof candidate.path!=="string"||candidate.path.length>400||!(/^[a-z0-9/.-]+$/i).test(candidate.path)||candidate.path.includes(".."))
   throw Error("S4G5C_BAD_MANIFEST");
  const {data:blob,error}=await service.storage.from(BUCKET).download(candidate.path);
  if(error||!blob)throw Error("S4G5C_PRIVATE_PDF_UNAVAILABLE");
  const bytes=Buffer.from(await blob.arrayBuffer());
  if(bytes.length!==candidate.bytes||createHash("sha256").update(bytes).digest("hex")!==sha||
   bytes.subarray(0,5).toString("ascii")!=="%PDF-")throw Error("S4G5C_PRIVATE_PDF_TAMPERED");
  const again=await verifyEmissionSession(jwt);
  if(!again||again.id!==actor.id||again.session!==actor.session){headers(res,403,origin);res.end("Access denied");return;}
  const result=ownerEmissionCall(again,caseId,version,sha,key,candidate.objectFingerprint);
  if(result.caseId!==caseId||result.state!=="published"||result.version!==version+1||typeof result.replayed!=="boolean")
   throw Error("S4G5C_EMISSION_NOT_CONFIRMED");
  res.writeHead(200,{...cors(origin),"Content-Type":"application/json; charset=utf-8","Cache-Control":"no-store","X-Content-Type-Options":"nosniff"});
  res.end(JSON.stringify(result));
 }catch{
  // Never send private paths, SQL details, keys or object data on failure.
  headers(res,409,origin);res.end("Publication unavailable or access denied");
 }
}
async function livePedagogicalAdmin(jwt,caseId,version){
 const actor=await verifyEmissionSession(jwt);
 if(!actor)return null;
 const resp=await fetch(API+"/rest/v1/rpc/schoolnet_bulletin_v2_prototype_emission_controls",{
  method:"POST",headers:{apikey:config.ANON_KEY,Authorization:"Bearer "+jwt,"Content-Type":"application/json"},
  body:JSON.stringify({p_case_id:caseId}),signal:AbortSignal.timeout(12000)});
 if(!resp.ok)return null;
 const data=await resp.json().catch(()=>null);
 if(!data||data.caseId!==caseId||data.version!==version||!Number.isInteger(data.documentRevision))return null;
 return {actor,data};
}
function adminPrivatePath(caseId,verified){
 if(!IDENT.test(caseId)||!SHA.test(verified.pdf?.sha256||"")||!Number.isInteger(verified.version)||!Number.isInteger(verified.documentRevision))throw Error("S4G5C2_INVALID_MANIFEST");
 const query="SELECT a.object_path FROM schoolnet_private.school_bulletin_v2_pdf_artifacts a JOIN schoolnet_private.school_bulletin_v2_cases c ON c.id=a.case_id AND c.school_id=a.school_id AND c.snapshot_id=a.snapshot_id AND c.document_revision=a.document_revision JOIN storage.objects o ON o.bucket_id=a.bucket_id AND o.name=a.object_path JOIN storage.buckets b ON b.id=o.bucket_id AND NOT b.public WHERE c.id='"+caseId+"'::uuid AND c.row_version="+verified.version+" AND a.document_revision="+verified.documentRevision+" AND a.bucket_id='"+BUCKET+"' AND a.pdf_sha256='"+verified.pdf.sha256+"';";
 const path=run("docker",["exec","-i",CONTAINER,"psql","-X","-qAt","-U","postgres","-d","postgres","-v","ON_ERROR_STOP=1","-c",query]);
 if(!path||path.length>400||!/^[a-z0-9/.-]+$/i.test(path)||path.includes(".."))throw Error("S4G5C2_INVALID_PRIVATE_PATH");
 return path;
}
async function pedagogicalAdminPdf(res,origin,match,jwt,preview){
 try{
  const caseId=match[1].toLowerCase(),version=Number(match[2]);
  const allowed=await livePedagogicalAdmin(jwt,caseId,version);
  if(!allowed||(preview?!allowed.data.canPreview:!allowed.data.canPrepare)){headers(res,403,origin);res.end("Access denied");return;}
  if(!preview){
   const prepared=spawnSync(process.execPath,["scripts/schoolnet-v8-s4d6-private-pdf.mjs","--case-id",caseId,"--pedagogical","--expected-version",String(version),"--actor",allowed.actor.id],{cwd:ROOT,encoding:"utf8",timeout:120000,maxBuffer:200000});
   if(prepared.error||prepared.status!==0)throw Error("S4G5C2_PREPARATION_FAILED");
   const after=await livePedagogicalAdmin(jwt,caseId,version);
   if(!after||after.actor.id!==allowed.actor.id||!after.data.canPreview||!after.data.pdf)throw Error("S4G5C2_PREPARATION_NOT_CONFIRMED");
   res.writeHead(200,{...cors(origin),"Content-Type":"application/json; charset=utf-8","Cache-Control":"no-store"});
   res.end(JSON.stringify({caseId,version,pdfPrepared:true}));return;
  }
  const sha=match[3].toLowerCase(),pdf=allowed.data.pdf;
  if(!pdf||pdf.sha256!==sha||!Number.isInteger(pdf.bytes)||pdf.bytes<500||pdf.bytes>1048576){headers(res,403,origin);res.end("Access denied");return;}
  const {data:blob,error}=await service.storage.from(BUCKET).download(adminPrivatePath(caseId,allowed.data));
  if(error||!blob)throw Error("S4G5C2_PRIVATE_READ_FAILED");
  const bytes=Buffer.from(await blob.arrayBuffer());
  if(bytes.length!==pdf.bytes||createHash("sha256").update(bytes).digest("hex")!==sha||bytes.subarray(0,5).toString("ascii")!=="%PDF-")throw Error("S4G5C2_PDF_TAMPERED");
  const again=await livePedagogicalAdmin(jwt,caseId,version);
  if(!again||again.actor.id!==allowed.actor.id||!again.data.canPreview||again.data.pdf?.sha256!==sha||again.data.pdf.bytes!==bytes.length){headers(res,403,origin);res.end("Access denied");return;}
  res.writeHead(200,{...cors(origin),"Content-Type":"application/pdf","Content-Length":String(bytes.length),"Cache-Control":"private, no-store","X-Content-Type-Options":"nosniff","Content-Disposition":'attachment; filename="schoolnet-specimen.pdf"'});
  res.end(bytes);
 }catch{headers(res,409,origin);res.end("PDF unavailable or access denied");}
}
const server=createServer(async(req,res)=>{
 const host=req.headers.host||"";
 const pathname=new URL(req.url||"/","http://127.0.0.1:"+PORT);
 const match=ROUTE.exec(pathname.pathname);
 const prepareMatch=PREPARE.exec(pathname.pathname);
 const emitMatch=EMIT.exec(pathname.pathname);
 const pedPrepare=PED_PREPARE.exec(pathname.pathname),pedPreview=PED_PREVIEW.exec(pathname.pathname);
 const auth=req.headers.authorization||"";
 const origin=req.headers.origin||"";
 const trustedOrigin=origin===""||LAB_ORIGINS.has(origin);
 const isRoute=Boolean(match||prepareMatch||emitMatch||pedPrepare||pedPreview);
 const trustedHost=host==="127.0.0.1:"+PORT;
 if(req.method==="OPTIONS"){
  if(!origin||!trustedOrigin||!trustedHost||pathname.search||!isRoute){
   headers(res,403);res.end("Access denied");return;
  }
  res.writeHead(204,{
   ...cors(origin),
   "Access-Control-Allow-Methods":prepareMatch||emitMatch||pedPrepare?"POST, OPTIONS":"GET, OPTIONS",
   "Access-Control-Allow-Headers":"Authorization",
   "Access-Control-Max-Age":"0",
   "Access-Control-Allow-Private-Network":"true",
   "Cache-Control":"no-store",
  });
  res.end();return;
 }
 if(!trustedHost||!trustedOrigin||pathname.search||!isRoute||
  !/^Bearer [A-Za-z0-9._-]{50,8000}$/.test(auth)||
  !(req.method==="GET"&&(match||pedPreview)||req.method==="POST"&&(prepareMatch||emitMatch||pedPrepare))){
  headers(res,403);res.end("Access denied");return;
 }
 const caseId=(match||prepareMatch||emitMatch||pedPrepare||pedPreview)[1].toLowerCase(),jwt=auth.slice(7);
 if(pedPrepare||pedPreview){
  if(req.headers["transfer-encoding"]||(req.headers["content-length"]&&req.headers["content-length"]!=="0")){headers(res,403,origin);res.end("Access denied");return;}
  await pedagogicalAdminPdf(res,origin,pedPrepare||pedPreview,jwt,Boolean(pedPreview));return;
 }
 if(emitMatch){
  if(req.headers["transfer-encoding"]||(req.headers["content-length"]&&req.headers["content-length"]!=="0")){headers(res,403,origin);res.end("Access denied");return;}
  await emitPedagogicalPdf(res,origin,emitMatch,jwt);return;
 }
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
