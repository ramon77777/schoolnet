// Isolated EXT-C gateway: reuses the verified GoTrue + private pg design of
// the historical recovery candidate. No production route or connection.
import {createServer} from "node:http";
import {Pool} from "pg";
const origin="http://127.0.0.1:5173", auth="http://127.0.0.1:9999/user", path="/api/lot5d/annual";
const uuid=v=>typeof v==="string"&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(v);
const obj=v=>v!==null&&typeof v==="object"&&!Array.isArray(v);
const keys=(v,k)=>obj(v)&&Object.keys(v).length===k.length&&k.every(x=>Object.hasOwn(v,x));
export function validAnnualRequest(b){
 if(!keys(b,["name","args"])||!obj(b.args))return false;
 const a=b.args;
 switch(b.name){
 case "annual_bootstrap_v9":return keys(a,[]);
 case "annual_rollover_list_v9":return keys(a,["p_target","p_after","p_limit"])&&uuid(a.p_target)&&(a.p_after===null||uuid(a.p_after))&&Number.isSafeInteger(a.p_limit)&&a.p_limit>=1&&a.p_limit<=100;
 case "annual_rollover_ready_v9":return keys(a,["p_source","p_target"])&&uuid(a.p_source)&&uuid(a.p_target);
 case "annual_rollover_action_v9":
  if(!keys(a,["p_enrollment","p_target","p_action","p_version","p_decision","p_class","p_note"])||!uuid(a.p_enrollment)||!uuid(a.p_target)||!Number.isSafeInteger(a.p_version)||a.p_version<0||a.p_version>=2147483647)return false;
  if(a.p_action==="propose")return ["re_enroll","repeat","leave"].includes(a.p_decision)&&(a.p_decision==="leave"?a.p_class===null:uuid(a.p_class))&&a.p_note===null;
  if(!["approve","confirm","decline","withdraw","verify"].includes(a.p_action)||a.p_decision!==null||a.p_class!==null)return false;
  return a.p_action==="verify"?typeof a.p_note==="string"&&a.p_note.trim().length>=10&&a.p_note.trim().length<=1000:a.p_note===null;
 default:return false;
 }
}
const codes={401:"session",403:"forbidden",404:"not_found",405:"method",409:"conflict",413:"size",415:"media_type",422:"invalid",503:"unavailable"};
const send=(res,status,data={error:codes[status]})=>{res.writeHead(status,{"content-type":"application/json; charset=utf-8","cache-control":"no-store","x-content-type-options":"nosniff","referrer-policy":"no-referrer"});res.end(JSON.stringify(data));};
export async function verifyAnnualIdentity(token){
 let response;
 try{response=await fetch(auth,{headers:{authorization:"Bearer "+token},redirect:"error",signal:AbortSignal.timeout(5000)});}catch{return {status:503};}
 if(!response.ok)return {status:response.status>=500?503:401};
 try{
  const user=await response.json(),c=JSON.parse(Buffer.from(token.split(".")[1],"base64url").toString("utf8"));
  if(!uuid(user.id)||c.sub!==user.id||!uuid(c.session_id)||c.role!=="authenticated"||c.aud!=="authenticated"||c.is_anonymous===true||user.is_anonymous===true||!Number.isSafeInteger(c.exp)||c.exp<=Date.now()/1000)return {status:401};
  return {actor:user.id,session:c.session_id,expiry:c.exp};
 }catch{return {status:401};}
}
async function readBody(req){
 const chunks=[];let size=0;
 for await(const chunk of req){size+=chunk.length;if(size>4096)throw Object.assign(Error("size"),{status:413});chunks.push(chunk);}
 try{return JSON.parse(new TextDecoder("utf-8",{fatal:true}).decode(Buffer.concat(chunks)));}catch{throw Object.assign(Error("json"),{status:422});}
}
export function annualHandler({identity=verifyAnnualIdentity,query}){
 return async(req,res)=>{
  try{
   if(req.url!==path)return send(res,404);
   if(req.method!=="POST")return send(res,405);
   if(req.headers.origin!==origin)return send(res,403);
   if(req.headers["content-type"]?.split(";")[0]!=="application/json")return send(res,415);
   if(Number(req.headers["content-length"])>4096)return send(res,413);
   const token=/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/.exec(req.headers.authorization??"")?.[1];
   if(!token||token.length>8192)return send(res,401);
   const body=await readBody(req);if(!validAnnualRequest(body))return send(res,422);
   const id=await identity(token);if(id.status)return send(res,id.status);
   const {rows}=await query("SELECT schoolnet_private.annual_session_dispatch_v9($1::uuid,$2::uuid,$3::bigint,$4::text,$5::jsonb) AS result",[id.actor,id.session,id.expiry,body.name,JSON.stringify(body.args)]);
   if(rows.length!==1||rows[0].result==null)return send(res,503);
   return send(res,200,rows[0].result);
  }catch(e){return send(res,e.status===413?413:e.status===422?422:({P0401:401,"42501":403,"40001":409,"23505":409,"22023":422,"22P02":422})[e.code]??503);}
 };
}
export function guardAnnualEnvironment(e=process.env){
 if(e.CI!=="true"||e.SCHOOLNET_ANNUAL_RECIPE!=="disposable-ci"||
 e.PGHOST!=="127.0.0.1"||e.PGPORT!=="5432"||e.PGDATABASE!=="schoolnet_lot5d_ci"||
 ["SUPABASE_ACCESS_TOKEN","SUPABASE_DB_URL","DATABASE_URL","SUPABASE_PROJECT_ID","SUPABASE_SERVICE_ROLE_KEY","VITE_SUPABASE_URL","PGSERVICE","PGOPTIONS"].some(k=>e[k]))throw Error("Disposable annual gateway refused");
}
export async function startAnnualGateway(){
 guardAnnualEnvironment();
 const pool=new Pool({host:"127.0.0.1",port:5432,database:"schoolnet_lot5d_ci",user:"lot5d_annual_gateway_ci",password:"annual_gateway_fixture_only",max:3,statement_timeout:8000,connectionTimeoutMillis:3000});
 const server=createServer(annualHandler({query:pool.query.bind(pool)}));
 server.requestTimeout=15000;server.headersTimeout=10000;
 await new Promise((r,j)=>{server.once("error",j);server.listen(8787,"127.0.0.1",r);});
 return {server,close:async()=>{await new Promise(r=>server.close(r));await pool.end();}};
}
