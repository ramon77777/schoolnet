export type Config = {
  origin: string; expectedOrigin: string; publicKey: string; serverKey: string;
  rpc: string; buckets: readonly string[]; webOrigins: readonly string[];
};
export function createGateway(config: Config, http: typeof fetch = fetch) {
  const baseHeaders = {"Cache-Control":"private, no-store, max-age=0", "CDN-Cache-Control":"no-store", "Surrogate-Control":"no-store", "Pragma":"no-cache", "Expires":"0", "X-Content-Type-Options":"nosniff", "Referrer-Policy":"no-referrer", "Vary":"Origin, Authorization, apikey"};
  const validConfig = config.origin === config.expectedOrigin && /^https:\/\/[a-z0-9]+\.supabase\.co$/.test(config.origin) && !!config.publicKey && !!config.serverKey && /^[a-z0-9_]+$/.test(config.rpc);
  const boundedBody = async (req: Request): Promise<unknown> => {
    const reader = req.body?.getReader(); if (!reader) throw Error("body");
    let n=0; const chunks: Uint8Array[]=[];
    try { while (true) { const {done,value}=await reader.read(); if(done)break; n+=value.byteLength; if(n>4096){await reader.cancel();throw Error("size");} chunks.push(value); } }
    finally { reader.releaseLock(); }
    const bytes=new Uint8Array(n); let at=0; for(const c of chunks){bytes.set(c,at);at+=c.length;}
    return JSON.parse(new TextDecoder("utf-8",{fatal:true}).decode(bytes));
  };
  return async (req: Request): Promise<Response> => {
    const origin=req.headers.get("Origin");
    const allowedOrigin=!!origin&&config.webOrigins.includes(origin);
    const headers = new Headers(baseHeaders);
    if(allowedOrigin){headers.set("Access-Control-Allow-Origin",origin!);headers.set("Access-Control-Allow-Methods","POST, OPTIONS");headers.set("Access-Control-Allow-Headers","authorization, apikey, content-type, x-client-info, x-retry-count, traceparent, tracestate, baggage");}
    const reply=(status:number,message:string)=>{const h=new Headers(headers);h.set("Content-Type","application/json");return new Response(JSON.stringify({error:message}),{status,headers:h});};
    if(!validConfig) return reply(503,"Service indisponible");
    if(origin&&!allowedOrigin)return reply(403,"Accès refusé");
    if(req.method==="OPTIONS")return new Response(null,{status:204,headers});
    if(req.method!=="POST")return reply(405,"Méthode non autorisée");
    const authorization=req.headers.get("Authorization")??"";
    if(authorization.length>16384||!/^Bearer [A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/i.test(authorization))return reply(401,"Connexion requise");
    if(!req.headers.get("Content-Type")?.toLowerCase().startsWith("application/json"))return reply(415,"Requête invalide");
    if(Number(req.headers.get("Content-Length")||0)>4096)return reply(413,"Requête trop grande");
    let body:unknown;try{body=await boundedBody(req);}catch{return reply(400,"Requête invalide");}
    if(!body||typeof body!=="object"||Array.isArray(body)||Object.keys(body).length!==2)return reply(400,"Requête invalide");
    const {bucket,path} = body as Record<string, unknown>;
    if(typeof bucket!=="string"||!config.buckets.includes(bucket)||typeof path!=="string"||path.length<1||path.length>1024||path.split("/").some(s=>!s||s==="."||s===".."||!/^[A-Za-z0-9_.() -]+$/.test(s)))return reply(400,"Référence invalide");
    const authorize=async()=>{const r=await http(config.origin+"/rest/v1/rpc/"+config.rpc,{method:"POST",headers:{apikey:config.publicKey,Authorization:authorization,"Content-Type":"application/json","Cache-Control":"no-store"},body:JSON.stringify({p_bucket:bucket,p_name:path}),redirect:"error",cache:"no-store",signal:AbortSignal.timeout(10000)});if(!r.ok){await r.body?.cancel();return false;}return await r.json()===true;};
    try{
      if(!await authorize())return reply(403,"Accès refusé ou document indisponible");
      // Fixed origin and approved bucket/path only. Never forward the server key,
      // a signed URL, or provider headers to the caller. Stream, don't buffer the asset.
      const address=config.origin+"/storage/v1/object/authenticated/"+bucket+"/"+path.split("/").map(encodeURIComponent).join("/");
      const upstream=await http(address,{method:"GET",headers:{apikey:config.serverKey,Authorization:"Bearer "+config.serverKey,"Cache-Control":"no-store"},redirect:"error",cache:"no-store",signal:AbortSignal.timeout(120000)});
      if(upstream.status!==200||!upstream.body){await upstream.body?.cancel();return reply(403,"Accès refusé ou document indisponible");}
      // Re-evaluate before beginning transfer, including session revocation while opening Storage.
      if(!await authorize()){await upstream.body.cancel();return reply(403,"Accès refusé ou document indisponible");}
      headers.set("Content-Type","application/octet-stream");headers.set("Content-Disposition","attachment");
      return new Response(upstream.body,{status:200,headers});
    }catch{return reply(503,"Service indisponible");}
  };
}
