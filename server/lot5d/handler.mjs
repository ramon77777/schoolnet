// Dormant production endpoint; Vercel enables it only after separate authorization.
// HTTP contract shared with CI; authority is the database, not the client.
const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const fields=["operation","source","student","sourceYear","sourceClass","targetYear","decision","targetClass","effectiveOn"];
const date=v=>typeof v==="string"&&/^\d{4}-\d{2}-\d{2}$/.test(v)&&Number.isFinite(+new Date(v+"T00:00:00Z"))&&new Date(v+"T00:00:00Z").toISOString().slice(0,10)===v;
const valid=b=>b&&typeof b==="object"&&!Array.isArray(b)&&Object.keys(b).length===fields.length&&fields.every(k=>Object.hasOwn(b,k))&&fields.slice(0,6).every(k=>typeof b[k]==="string"&&UUID.test(b[k]))&&((["re_enroll","repeat"].includes(b.decision)&&typeof b.targetClass==="string"&&UUID.test(b.targetClass)&&date(b.effectiveOn))||(b.decision==="leave"&&b.targetClass===null&&b.effectiveOn===null));
const codes={401:"session",403:"forbidden",404:"not_found",405:"method",409:"conflict",413:"size",415:"media_type",422:"invalid",503:"unavailable"};
const reply=(status,data={error:codes[status]})=>new Response(JSON.stringify(data),{status,headers:{"content-type":"application/json; charset=utf-8","cache-control":"no-store","x-content-type-options":"nosniff","referrer-policy":"no-referrer"}});
async function body(request){
 if(!request.body)throw Object.assign(Error(),{status:422});
 const reader=request.body.getReader();let n=0;const chunks=[];
 try{while(true){const {done,value}=await reader.read();if(done)break;n+=value.byteLength;if(n>4096){await reader.cancel();throw Object.assign(Error(),{status:413});}chunks.push(value);}}
 finally{reader.releaseLock();}
 try{return JSON.parse(new TextDecoder("utf-8",{fatal:true}).decode(Buffer.concat(chunks)));}catch{throw Object.assign(Error(),{status:422});}
}
export function createHandler({enabled=false,origin,authUrl,anonKey,pool}){
 return async function handle(request){
  try{
   if(!enabled)return reply(404);
   if(new URL(request.url).pathname!=="/api/lot5d/recovery")return reply(404);
   if(request.method!=="POST")return reply(405);
   if(request.headers.get("origin")!==origin)return reply(403);
   if(request.headers.get("content-type")?.split(";")[0]!=="application/json")return reply(415);
   if(Number(request.headers.get("content-length"))>4096)return reply(413);
   const token=/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/.exec(request.headers.get("authorization")??"")?.[1];
   if(!token||token.length>8192)return reply(401);
   const b=await body(request);if(!valid(b))return reply(422);
   const auth=await fetch(authUrl,{headers:{authorization:"Bearer "+token,apikey:anonKey},redirect:"error",signal:AbortSignal.timeout(5000)});
   if(!auth.ok)return reply(auth.status>=500?503:401);
   let c,u;try{u=await auth.json();c=JSON.parse(Buffer.from(token.split(".")[1],"base64url").toString("utf8"));}catch{return reply(401);}
   if(!u||typeof u!=="object"||Array.isArray(u)||!c||typeof c!=="object"||Array.isArray(c)||typeof u.id!=="string"||!UUID.test(u.id)||c.sub!==u.id||typeof c.session_id!=="string"||!UUID.test(c.session_id)||c.role!=="authenticated"||c.aud!=="authenticated"||c.is_anonymous===true||u.is_anonymous===true||!Number.isSafeInteger(c.exp)||c.exp<=Date.now()/1000)return reply(401);
   const values=[u.id,c.session_id,c.exp,b.operation,b.source,b.student,b.sourceYear,b.sourceClass,b.targetYear,b.decision,b.targetClass,b.effectiveOn];
   const {rows}=await pool.query("SELECT schoolnet_private.recover_lot5d_release($1::uuid,$2::uuid,$3::bigint,$4::uuid,$5::uuid,$6::uuid,$7::uuid,$8::uuid,$9::uuid,$10::text,$11::uuid,$12::date) AS receipt",values);
   if(rows.length!==1||!rows[0].receipt)return reply(503);
   return reply(200,rows[0].receipt);
  }catch(e){return reply(e.status===413?413:e.status===422?422:({P0401:401,"42501":403,"23505":409,"22023":422})[e.code]??503);}
 };
}
