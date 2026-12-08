// Local, read-only Storage backup. Never run with real credentials in CI.
import { createHash } from "node:crypto";
import { mkdir, mkdtemp, readFile, writeFile, lstat, realpath } from "node:fs/promises";
import { resolve, join } from "node:path";
import { fileURLToPath } from "node:url";
const ROOT = "D:\\SCHOOLNET_BACKUPS_PRIVES";
const ORIGIN = "https://anttmbhaphkhmkoqsofd.supabase.co";
const PROJECT = "anttmbhaphkhmkoqsofd";
const PILOT = "schoolnet-v2-pilot-private-pdf";
const hash = bytes => createHash("sha256").update(bytes).digest("hex");
const fail = code => { throw new Error(code); };
function requireValue(condition, code) { if (!condition) fail(code); }
const order = (a,b)=>a<b?-1:a>b?1:0;
const MAX_OBJECT_BYTES = 256*1024*1024;
const MAX_TOTAL_BYTES = 2*1024*1024*1024;
function safeSegment(name) {
  requireValue(typeof name==="string" && name.length>0 && name.length<=1024 &&
    !name.includes("/") && !name.includes("\\") && !name.includes("\0") &&
    name!=="." && name!=="..","STORAGE_PATH_UNSUPPORTED");
  return name;
}
export async function inventory(storage) {
  const {data:buckets,error}=await storage.listBuckets();
  requireValue(!error&&Array.isArray(buckets)&&buckets.length<=100,"STORAGE_BUCKET_LIST_FAILED");
  const bucketIds=new Set(), fileIds=new Set(), paths=new Set(), files=[], summaries=[];
  let totalBytes=0, folders=0;
  for (const bucket of [...buckets].sort((a,b)=>order(a.id,b.id))) {
    const name=safeSegment(bucket.id);
    requireValue(!bucketIds.has(name)&&typeof bucket.public==="boolean","STORAGE_BUCKET_INVALID");
    bucketIds.add(name);
    const summary={bucket:name,public:bucket.public,objects:0,bytes:0};
    summaries.push(summary);
    const visit=async(prefix,depth)=>{
      requireValue(depth<=32&&++folders<=10000,"STORAGE_FOLDER_LIMIT");
      let completed=false;
      for(let offset=0;offset<100000;offset+=100){
        const {data,error}=await storage.from(name).list(prefix,{limit:100,offset,sortBy:{column:"name",order:"asc"}});
        requireValue(!error&&Array.isArray(data)&&data.length<=100,"STORAGE_LIST_FAILED");
        for(const item of data){
          const segment=safeSegment(item.name);
          const path=prefix?prefix+"/"+segment:segment;
          if(item.id===null){await visit(path,depth+1);continue}
          const size=Number(item.metadata?.size);
          requireValue(typeof item.id==="string"&&item.id.length>0&&
            !fileIds.has(item.id)&&!paths.has(name+"\0"+path)&&
            item.metadata?.size!==null&&item.metadata?.size!==undefined&&Number.isSafeInteger(size)&&
            size>=0&&size<=MAX_OBJECT_BYTES&&typeof item.updated_at==="string","STORAGE_OBJECT_INVALID");
          fileIds.add(item.id);paths.add(name+"\0"+path);
          totalBytes+=size;
          requireValue(files.length<1000&&totalBytes<=MAX_TOTAL_BYTES,"STORAGE_SIZE_LIMIT");
          files.push({bucket:name,path,id:item.id,bytes:size,updatedAt:item.updated_at,etag:String(item.metadata?.eTag??item.metadata?.etag??""),contentType:String(item.metadata?.mimetype??"")});
          summary.objects++;summary.bytes+=size;
        }
        if(data.length<100){completed=true;break}
      }
      requireValue(completed,"STORAGE_PAGE_LIMIT");
    };
    await visit("",0);
  }
  files.sort((a,b)=>order(a.bucket+"\0"+a.path,b.bucket+"\0"+b.path));
  return {buckets:summaries,files,totalBytes};
}
export async function copySnapshot(storage,directory,expected){
  // The caller supplies a new private directory; no existing backup overwritten.
  const a=await inventory(storage);
  requireValue(a.buckets.length===expected.buckets&&a.files.length===expected.objects&&a.totalBytes===expected.bytes,"STORAGE_INVENTORY_CHANGED");
  requireValue(a.files.filter(f=>f.bucket===PILOT).length===expected.pilot,"STORAGE_PILOT_COUNT_CHANGED");
  const objectDir=join(directory,"objects");
  await mkdir(objectDir);
  const manifest=[];
  for(const row of a.files){
    const {data,error}=await storage.from(row.bucket).download(row.path);
    requireValue(!error&&data&&typeof data.arrayBuffer==="function","STORAGE_DOWNLOAD_FAILED");
    requireValue(data.size===row.bytes,"STORAGE_REMOTE_SIZE_MISMATCH");
    const bytes=Buffer.from(await data.arrayBuffer());
    requireValue(bytes.length===row.bytes,"STORAGE_REMOTE_SIZE_MISMATCH");
    const sha256=hash(bytes);
    if(row.bucket===PILOT){
      const suffix=row.path.match(/-([a-f0-9]{64})\.pdf$/);
      requireValue(suffix?.[1]===sha256&&bytes.subarray(0,5).toString("ascii")==="%PDF-","STORAGE_PILOT_HASH_MISMATCH");
    }
    const filename=hash(row.bucket+"\0"+row.path)+".bin";
    const local=join(objectDir,filename);
    await writeFile(local,bytes,{flag:"wx",mode:0o600});
    const saved=await readFile(local);
    requireValue(saved.length===row.bytes&&hash(saved)===sha256,"STORAGE_LOCAL_HASH_MISMATCH");
    manifest.push({...row,file:"objects/"+filename,sha256});
  }
  const b=await inventory(storage);
  requireValue(JSON.stringify(a)===JSON.stringify(b),"STORAGE_INVENTORY_CHANGED_DURING_COPY");
  const out={format:"SCHOOLNET_STORAGE_BACKUP_V1",project:PROJECT,createdAt:new Date().toISOString(),buckets:a.buckets,totalBytes:a.totalBytes,files:manifest};
  const bytes=Buffer.from(JSON.stringify(out,null,2)+"\n","utf8");
  await writeFile(join(directory,"manifest.json"),bytes,{flag:"wx",mode:0o600});
  await writeFile(join(directory,"manifest.sha256"),hash(bytes)+"  manifest.json\n",{flag:"wx",mode:0o600});
  return {objects:manifest.length,bytes:a.totalBytes,pilot:manifest.filter(f=>f.bucket===PILOT).length};
}
function storageOnlyFetch(input,init={}){
  const url=new URL(typeof input==="string"||input instanceof URL?input:input.url);
  const method=(init.method??(input instanceof Request?input.method:"GET")).toUpperCase();
  requireValue(url.origin===ORIGIN&&!url.username&&!url.password&&(
    method==="GET"&&(/^\/storage\/v1\/bucket\/?$/.test(url.pathname)||url.pathname.startsWith("/storage/v1/object/"))||
    method==="POST"&&url.pathname.startsWith("/storage/v1/object/list/")
  ),"STORAGE_REQUEST_REFUSED");
  return fetch(input,{...init,redirect:"error",cache:"no-store",signal:AbortSignal.timeout(120000)});
}
async function main(){
  requireValue(process.platform==="win32"&&process.env.CI!=="true"&&!process.stdin.isTTY,"PRIVATE_WINDOWS_STDIN_ONLY");
  requireValue(process.argv.length===2,"NO_COMMAND_LINE_CREDENTIALS");
  const root=await lstat(ROOT);
  requireValue(root.isDirectory()&&!root.isSymbolicLink()&&(await realpath(ROOT)).toLowerCase()===resolve(ROOT).toLowerCase(),"PRIVATE_DIRECTORY_REQUIRED");
  let key="";
  for await(const part of process.stdin){key+=part.toString("utf8");requireValue(key.length<=8192,"INVALID_KEY")}
  key=key.trim();
  const parts=key.split(".");
  requireValue(parts.length===3&&parts.every(p=>/^[A-Za-z0-9_-]+$/.test(p)),"LEGACY_SERVICE_ROLE_REQUIRED");
  let payload;try{payload=JSON.parse(Buffer.from(parts[1],"base64url").toString("utf8"))}catch{fail("LEGACY_SERVICE_ROLE_REQUIRED")}
  requireValue(payload.role==="service_role"&&payload.ref===PROJECT,"WRONG_PROJECT_OR_ROLE");
  const {createClient}=await import("@supabase/supabase-js");
  const client=createClient(ORIGIN,key,{auth:{persistSession:false,autoRefreshToken:false,detectSessionInUrl:false},global:{fetch:storageOnlyFetch}});
  key="";
  const directory=await mkdtemp(join(ROOT,"STORAGE_20261208_"));
  const result=await copySnapshot(client.storage,directory,{buckets:8,objects:27,bytes:87688081,pilot:3});
  console.log("STORAGE_BACKUP_VERIFIED="+result.objects+"/27");
  console.log("STORAGE_BYTES_VERIFIED="+result.bytes);
  console.log("PILOT_PRIVATE_PDF_SHA256_OK="+result.pilot+"/3");
  console.log("STORAGE_RESTORE_NOT_YET_VALIDATED");
  console.log("DO_NOT_SHARE_PRIVATE_BACKUP_OR_MANIFEST");
}
if(process.argv[1]&&resolve(process.argv[1])===resolve(fileURLToPath(import.meta.url))){
 main().catch(e=>{
  // Never print remote messages, object paths, stack traces or credential text.
  const msg=typeof e?.message==="string"&&/^[A-Z][A-Z0-9_]{3,80}$/.test(e.message)?e.message:"PRIVATE_STORAGE_BACKUP_FAILED";
  console.error("STORAGE_BACKUP_NOT_VALIDATED="+msg);
  process.exitCode=1;
 });
}
