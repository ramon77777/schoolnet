// Standalone HTTP candidate, only on the disposable CI runner.
// Never place under Vercel api/ or deploy this test adapter.
import {createServer} from "node:http";
import {execFile} from "node:child_process";
import {promisify} from "node:util";
const execute=promisify(execFile);
const ORIGIN="http://127.0.0.1:5173";
const AUTH="http://127.0.0.1:9999";
const PATH="/api/lot5d/recovery";
const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const fields=["operation","source","student","sourceYear","sourceClass","targetYear","decision","targetClass","effectiveOn"];
const ids=fields.slice(0,6);
const validDate=value=>{
 if(typeof value!=="string"||!/^\d{4}-\d{2}-\d{2}$/.test(value))return false;
 const d=new Date(value+"T00:00:00Z");return Number.isFinite(+d)&&d.toISOString().slice(0,10)===value;
};
export function validRequest(body){
 return body!==null&&typeof body==="object"&&!Array.isArray(body)&&
  Object.keys(body).length===fields.length&&fields.every(k=>Object.hasOwn(body,k))&&
  ids.every(k=>typeof body[k]==="string"&&UUID.test(body[k]))&&
  ((["re_enroll","repeat"].includes(body.decision)&&typeof body.targetClass==="string"&&
     UUID.test(body.targetClass)&&validDate(body.effectiveOn))||
    (body.decision==="leave"&&body.targetClass===null&&body.effectiveOn===null));
}
function respond(res,status,body){
 res.writeHead(status,{"Content-Type":"application/json; charset=utf-8","Cache-Control":"no-store",
  "X-Content-Type-Options":"nosniff","Referrer-Policy":"no-referrer"});
 res.end(JSON.stringify(body));
}
const codes={401:"session",403:"forbidden",404:"not_found",405:"method",409:"conflict",413:"size",
 415:"media_type",422:"invalid",503:"unavailable"};
function deny(res,status){respond(res,status,{error:codes[status]});}
async function readBody(req){
 const chunks=[];let size=0;
 for await(const chunk of req){
  size+=chunk.length;if(size>4096)throw Object.assign(Error("size"),{status:413});
  chunks.push(chunk);
 }
 try{return JSON.parse(Buffer.concat(chunks).toString("utf8"));}catch{throw Object.assign(Error("json"),{status:422});}
}
async function identity(token){
 // The payload is read ONLY after GoTrue has verified the token on the network.
 let response;
 try{response=await fetch(AUTH+"/user",{headers:{authorization:"Bearer "+token},
     redirect:"error",signal:AbortSignal.timeout(5000)});}catch{return {status:503};}
 if(!response.ok)return {status:response.status>=500?503:401};
 try{
  const user=await response.json();
  const c=JSON.parse(Buffer.from(token.split(".")[1],"base64url").toString("utf8"));
  if(!UUID.test(user.id??"")||c.sub!==user.id||!UUID.test(c.session_id??"")||
    c.role!=="authenticated"||c.aud!=="authenticated"||c.is_anonymous===true||
    user.is_anonymous===true||!Number.isSafeInteger(c.exp)||c.exp<=Date.now()/1000)return {status:401};
  return {actor:user.id,session:c.session_id,expiry:c.exp};
 }catch{return {status:401};}
}
function guard(){
 const e=process.env;
 if(e.CI!=="true"||e.SCHOOLNET_RECOVERY_GATEWAY!=="disposable-ci"||
 e.PGHOST!=="127.0.0.1"||e.PGPORT!=="5432"||e.PGDATABASE!=="schoolnet_lot5d_recovery_ci"||
 e.PGUSER!=="postgres"||e.PGPASSWORD!=="schoolnet_fixture_only"||
 ["SUPABASE_ACCESS_TOKEN","SUPABASE_DB_URL","DATABASE_URL","SUPABASE_PROJECT_ID","SUPABASE_SERVICE_ROLE_KEY","VITE_SUPABASE_URL","PGSERVICE","PGOPTIONS"].some(k=>e[k]))
 throw Error("Disposable recovery gateway refused");
}
async function commit(id,body){
 // Every interpolated literal is restricted to a UUID, ISO date, integer or
 // enum above. No browser-provided SQL, actor, role, token or connection URL.
 const uuid=v=>v===null?"NULL":"'"+v+"'::uuid";
 const date=v=>v===null?"NULL":"'"+v+"'::date";
 const q="SELECT schoolnet_private.recover_lot5d_from_session("+
  [uuid(id.actor),uuid(id.session),String(id.expiry),uuid(body.operation),uuid(body.source),
   uuid(body.student),uuid(body.sourceYear),uuid(body.sourceClass),uuid(body.targetYear),
   "'"+body.decision+"'",uuid(body.targetClass),date(body.effectiveOn)].join(",")+")";
 try{
  const {stdout}=await execute("psql",["-X","-qAt","-v","ON_ERROR_STOP=1","-v","VERBOSITY=verbose","-c",q],
   {timeout:12000,maxBuffer:16384,env:{PGHOST:"127.0.0.1",PGPORT:"5432",PGDATABASE:"schoolnet_lot5d_recovery_ci",
    PGUSER:process.env.SCHOOLNET_RECOVERY_BROWSER==="catalog-ci"?"lot5d_browser_gateway":"postgres",PGPASSWORD:process.env.SCHOOLNET_RECOVERY_BROWSER==="catalog-ci"?"browser_fixture_only":"schoolnet_fixture_only",PGCONNECT_TIMEOUT:"3",PGOPTIONS:"-c statement_timeout=8000",PATH:process.env.PATH}});
  return {status:200,result:JSON.parse(stdout.trim())};
 }catch(e){
  const sqlstate=String(e.stderr??"").match(/ERROR:\s+([\dA-Z]{5}):/)?.[1];
  return {status:({P0401:401,"42501":403,"23505":409,"22023":422})[sqlstate]??503};
 }
}
export async function startRecoveryGateway(){
 guard();
 return new Promise((resolve,reject)=>{
  const server=createServer(async(req,res)=>{
   try{
    if(req.url!==PATH)return deny(res,404);
    if(req.method!=="POST")return deny(res,405);
    if(req.headers.origin!==ORIGIN)return deny(res,403);
    if(req.headers["content-type"]?.split(";")[0]!=="application/json")return deny(res,415);
    if(Number(req.headers["content-length"])>4096)return deny(res,413);
    const token=/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/.exec(req.headers.authorization??"")?.[1];
    if(!token||token.length>8192)return deny(res,401);
    const id=await identity(token);if(id.status)return deny(res,id.status);
    const body=await readBody(req);
    if(!validRequest(body))return deny(res,422);
    const result=await commit(id,body);
    if(result.status!==200)return deny(res,result.status);
    return respond(res,200,result.result);
   }catch(e){if(!res.headersSent)deny(res,e.status??503);}
  });
  server.requestTimeout=15000;server.headersTimeout=10000;
  server.once("error",reject);
  server.listen(8787,"127.0.0.1",()=>resolve(server));
 });
}
