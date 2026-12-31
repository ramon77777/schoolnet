import type { Config } from './gateway.ts';
export const BUCKET = 'schoolnet-incident-evidence';
export const MAX_BYTES = 5242880;
const MAX_BODY=4*Math.ceil(MAX_BYTES/3)+4096;
const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const MIME = ['application/pdf','image/jpeg','image/png'];
const starts=(b:Uint8Array,magic:number[])=>magic.every((n,i)=>b[i]===n);
function matches(b:Uint8Array,m:string) {
  return m==='application/pdf'?starts(b,[37,80,68,70,45]):
  m==='image/png'?starts(b,[137,80,78,71,13,10,26,10]):
  m==='image/jpeg'&&starts(b,[255,216,255])&&b[b.length-2]===255&&b[b.length-1]===217;
}
async function body(req:Request) {
 const reader=req.body?.getReader(); if(!reader)throw Error('body');
 let len=0; const chunks:Uint8Array[]=[];
 try { while(true){const x=await reader.read();if(x.done)break;len+=x.value.length;if(len>MAX_BODY){await reader.cancel();throw Error('limit');}chunks.push(x.value);} } finally {reader.releaseLock();}
 const bytes=new Uint8Array(len);let at=0;for(const c of chunks){bytes.set(c,at);at+=c.length;}
 return JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(bytes));
}
export function createUploadGateway(c:Config,http:typeof fetch=fetch) {
 const valid=c.origin===c.expectedOrigin&&/^https:\/\/[a-z0-9]+\.supabase\.co$/.test(c.origin)&&!!c.publicKey&&!!c.serverKey&&c.buckets.length===1&&c.buckets[0]===BUCKET;
 return async(req:Request):Promise<Response>=>{
 const headers=new Headers({'Cache-Control':'private, no-store, max-age=0','CDN-Cache-Control':'no-store','Surrogate-Control':'no-store','X-Content-Type-Options':'nosniff','Referrer-Policy':'no-referrer','Vary':'Origin, Authorization, apikey','Content-Type':'application/json'});
 const reply=(status:number,data:unknown)=>new Response(JSON.stringify(data),{status,headers});
 const error=(status:number,message:string)=>reply(status,{error:message});
 const origin=req.headers.get('origin');
 if(origin&&c.webOrigins.includes(origin)){
  headers.set('Access-Control-Allow-Origin',origin);headers.set('Access-Control-Allow-Methods','POST, OPTIONS');
  headers.set('Access-Control-Allow-Headers','authorization, apikey, content-type, x-client-info, x-retry-count, traceparent, tracestate, baggage');
 }
 if(!valid)return error(503,'Service indisponible');
 if(origin&&!c.webOrigins.includes(origin))return error(403,'Accès refusé');
 if(req.method==='OPTIONS')return new Response(null,{status:204,headers});
 if(req.method!=='POST')return error(405,'Méthode non autorisée');
 const auth=req.headers.get('Authorization')??'';
 if(auth.length>16384||!/^Bearer [A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/i.test(auth))return error(401,'Connexion requise');
 if(!req.headers.get('Content-Type')?.toLowerCase().startsWith('application/json'))return error(415,'Requête invalide');
 if(Number(req.headers.get('Content-Length')||0)>MAX_BODY)return error(413,'Pièce trop grande');
 let v;try{v=await body(req)}catch{return error(400,'Requête invalide');}
 if(!v||typeof v!=='object'||Array.isArray(v)||Object.keys(v).length!==5)return error(400,'Requête invalide');
 const {incident_id,operation_id,label,mime,content_base64}=v;
 if(typeof incident_id!=='string'||!UUID.test(incident_id)||typeof operation_id!=='string'||!UUID.test(operation_id)
 // eslint-disable-next-line no-control-regex -- Reject ASCII/C1 control characters and path separators in file labels.
 ||typeof label!=='string'||label.trim()!==label||[...label].length<1||[...label].length>120||/[\x00-\x1f\x7f-\x9f/\\]/u.test(label)
 ||!MIME.includes(mime)||typeof content_base64!=='string'||content_base64.length>4*Math.ceil(MAX_BYTES/3)
 ||content_base64.length%4!==0||!/^[A-Za-z0-9+/]*={0,2}$/.test(content_base64))return error(400,'Pièce invalide');
 let bytes:Uint8Array;try{const s=atob(content_base64);if(btoa(s)!==content_base64)throw Error('noncanonical');bytes=Uint8Array.from(s,c=>c.charCodeAt(0));}catch{return error(400,'Pièce invalide');}
 if(!bytes.length||bytes.length>MAX_BYTES)return error(413,'Pièce trop grande');
 if(!matches(bytes,mime))return error(415,'Format de pièce invalide');
 try{
 const sha256=Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',bytes)),n=>n.toString(16).padStart(2,'0')).join('');
 const rpc=(name:string,data:unknown)=>http(c.origin+'/rest/v1/rpc/schoolnet_s6b_evidence_'+name,{method:'POST',headers:{apikey:c.publicKey,Authorization:auth,'Content-Type':'application/json','Cache-Control':'no-store'},body:JSON.stringify(data),redirect:'error',cache:'no-store',signal:AbortSignal.timeout(12000)});
 const refused=async(r:Response)=>{await r.body?.cancel();return error(r.status===409?409:r.status===400?400:r.status===401||r.status===403?403:503,'Accès refusé ou pièce indisponible');};
 const r=await rpc('reserve',{p_incident_id:incident_id,p_operation_id:operation_id,p_label:label,p_mime:mime,p_size:bytes.length,p_sha256:sha256});
 if(!r.ok)return refused(r);
 const e=await r.json();
 if(!e||typeof e.id!=='string'||!UUID.test(e.id)||e.path!=='evidence/'+e.id||!['reserved','ready'].includes(e.state))return error(503,'Service indisponible');
 if(e.state==='reserved'){
  // Only exact DB-issued path and immutable create. Never upsert/overwrite.
  const sr=await http(c.origin+'/storage/v1/object/'+BUCKET+'/'+e.path,{method:'POST',headers:{apikey:c.serverKey,Authorization:'Bearer '+c.serverKey,'Content-Type':mime,'x-upsert':'false','Cache-Control':'max-age=0'},body:bytes,redirect:'error',cache:'no-store',signal:AbortSignal.timeout(45000)});
  await sr.body?.cancel();
  // On duplicate or lost acknowledgement, the finalizer confirms the existing immutable object.
 }
 const fr=await rpc('finalize',{p_incident_id:incident_id,p_operation_id:operation_id,p_sha256:sha256});
 if(!fr.ok)return refused(fr);
 const result=await fr.json();
 if(result?.id!==e.id||result?.state!=='ready'||typeof result?.replayed!=='boolean')return error(503,'Service indisponible');
 return reply(200,{id:e.id,state:'ready',replayed:result.replayed});
 }catch{return error(503,'Service indisponible');}
 };
}
