import {BUCKET,ORIGIN,bounded,verifiedBytes,identityFromVerifiedUser} from "../schoolnet-r25-publication/publication.mjs";
const PROD="https://anttmbhaphkhmkoqsofd.supabase.co";
const uuid=x=>typeof x==="string"&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(x);
const sha=x=>typeof x==="string"&&/^[0-9a-f]{64}$/.test(x);
const object=x=>!!x&&typeof x==="object"&&!Array.isArray(x);
const requireOk=x=>{if(!x)throw Error("R25_RELEASE_UNAVAILABLE");};
const keys=["schoolId","schoolYearId","classId","periodId","caseId","snapshotId"];
const pathOf=(expected,requestId,digest)=>{
 requireOk(keys.every(k=>uuid(expected[k]))&&uuid(requestId)&&sha(digest));
 return "r25-operational/"+keys.map(k=>expected[k]).join("/")+"/"+requestId+"/"+digest+".pdf";
};
const pathValid=p=>typeof p==="string"&&/^r25-operational\/(?:[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\/){7}[0-9a-f]{64}\.pdf$/.test(p);
const headers={"Cache-Control":"private, no-store, max-age=0","Pragma":"no-cache","X-Content-Type-Options":"nosniff","Vary":"Origin"};
const cors={...headers,"Access-Control-Allow-Origin":ORIGIN,"Access-Control-Allow-Headers":"authorization, apikey, content-type, x-client-info","Access-Control-Allow-Methods":"POST, OPTIONS","Access-Control-Expose-Headers":"content-type, content-length, x-schoolnet-sha256"};
const json=(x,status=200)=>new Response(JSON.stringify(x),{status,headers:{...cors,"Content-Type":"application/json"}});
const same=(a,b)=>JSON.stringify(a)===JSON.stringify(b);
function source(raw,input){
 requireOk(object(raw)&&object(raw.source)&&object(raw.expected)&&raw.requestId===input.requestId&&raw.expected.caseId===input.dossierId&&raw.expected.documentKind==="OPERATIONAL_UNSIGNED"&&keys.every(k=>uuid(raw.expected[k]))&&sha(raw.expected.sourceDigest)&&Number.isInteger(raw.expected.documentRevision)&&raw.expected.documentRevision>=1&&raw.expected.documentRevision<=50&&typeof raw.sourceText==="string"&&new TextEncoder().encode(raw.sourceText).length<=2097152);
 return raw;
}
export function createOperationalReleaseHandler(mode,io,render){
 return async req=>{
  if(req.headers.get("origin")!==ORIGIN)return new Response("Access denied",{status:403,headers});
  if(req.method==="OPTIONS")return new Response(null,{status:204,headers:cors});
  if(req.method!=="POST")return json({error:"R25_RELEASE_UNAVAILABLE"},405);
  try{
   requireOk(io.enabled()&&!req.signal.aborted);
   const auth=req.headers.get("authorization")??"";
   requireOk(/^Bearer [A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(auth)&&auth.length<=16007&&req.headers.get("content-type")?.split(";")[0].trim().toLowerCase()==="application/json");
   const token=auth.slice(7),p=JSON.parse(new TextDecoder("utf-8",{fatal:true}).decode(await bounded(req.body,1024)));
   const names=mode==="publication"?["dossierId","requestId"]:["publicationId"];
   requireOk(object(p)&&Object.keys(p).length===names.length&&names.every(k=>uuid(p[k])));
   const actor=await io.verifyUser(token);
   requireOk(object(actor)&&uuid(actor.actorId)&&uuid(actor.sessionId)&&Number.isSafeInteger(actor.exp)&&actor.exp>Date.now()/1000);
   if(mode==="publication"){
    const s=source(await io.source(p,token),p);
    const pdf=render(s.source,s.expected,s.sourceText);
    requireOk(pdf.bytes instanceof Uint8Array&&sha(pdf.sha256)&&pdf.bytes.byteLength>=500&&pdf.bytes.byteLength<=1048576);
    const path=pathOf(s.expected,p.requestId,pdf.sha256);
    // Recheck authorization before upload. Never overwrite an existing object.
    requireOk(!req.signal.aborted&&same(actor,await io.verifyUser(token))&&same(s,source(await io.source(p,token),p)));
    await io.upload(path,pdf.bytes);
    const bytes=await verifiedBytes(await io.download(path),{sha256:pdf.sha256,bytes:pdf.bytes.byteLength});
    requireOk(!req.signal.aborted&&same(actor,await io.verifyUser(token))&&same(s,source(await io.source(p,token),p)));
    const result=await io.commit(p,actor,bytes);
    requireOk(object(result)&&uuid(result.publicationId)&&result.sha256===pdf.sha256);
    return json(result);
   }
   const proof=await io.proof(p,token);
   requireOk(object(proof)&&proof.publicationId===p.publicationId&&pathValid(proof.path)&&sha(proof.sha256)&&sha(proof.fingerprint)&&Number.isInteger(proof.bytes)&&proof.bytes>=500&&proof.bytes<=1048576);
   const bytes=await verifiedBytes(await io.download(proof.path),proof);
   requireOk(!req.signal.aborted&&same(actor,await io.verifyUser(token))&&same(proof,await io.proof(p,token)));
   return new Response(bytes,{status:200,headers:{...cors,"Content-Type":"application/pdf","Content-Disposition":'attachment; filename="SCHOOLNET-bulletin.pdf"',"Content-Length":String(bytes.byteLength),"x-schoolnet-sha256":proof.sha256}});
  }catch{return json({error:"R25_RELEASE_UNAVAILABLE"},403);}
 };
}
export function createOperationalReleaseIO({url,anon,service,enabled,fetchImpl=fetch}){
 const project=typeof url==="string"?url.replace(/\/$/,""):"";
 const ready=()=>project===PROD&&enabled==="true"&&typeof anon==="string"&&anon.length>0&&typeof service==="string"&&service.length>0&&anon!==service;
 const hdr=(key,token)=>({apikey:key,Authorization:"Bearer "+token,"Cache-Control":"no-store"});
 const send=(path,opts)=>{requireOk(ready());return fetchImpl(project+path,{...opts,redirect:"error",signal:AbortSignal.timeout(20000)});};
 const parse=async(res,max)=>{requireOk(res.ok&&!res.redirected);return JSON.parse(new TextDecoder("utf-8",{fatal:true}).decode(await bounded(res.body,max)));};
 const rpc=async(name,body,key,token,max=8192)=>parse(await send("/rest/v1/rpc/"+name,{method:"POST",headers:{...hdr(key,token),"Content-Type":"application/json","Content-Profile":"public","Accept-Profile":"public"},body:JSON.stringify(body)}),max);
 function storagePath(path){requireOk(pathValid(path));return "/storage/v1/object/"+BUCKET+"/"+path.split("/").map(encodeURIComponent).join("/");}
 return {enabled:ready,
  async verifyUser(token){return identityFromVerifiedUser(token,await parse(await send("/auth/v1/user",{method:"GET",headers:hdr(anon,token)}),65536));},
  source(p,token){return rpc("schoolnet_r25_operational_publication",{p_action:"source",p_dossier:p.dossierId,p_request:p.requestId},anon,token,8388608);},
  proof(p,token){return rpc("schoolnet_r25_operational_family",{p_publication:p.publicationId},anon,token);},
  async upload(path,bytes){
   const res=await send(storagePath(path),{method:"POST",headers:{...hdr(service,service),"Content-Type":"application/pdf","x-upsert":"false"},body:bytes});
   // Supabase may return 400/409 on a retry. ONLY exact readback can authorize commit.
   requireOk(!res.redirected&&(res.ok||res.status===409||res.status===400));
  },
  download(path){const p=storagePath(path).replace("/object/","/object/authenticated/");return send(p,{method:"GET",headers:hdr(service,service)});},
  commit(p,actor,bytes){
   requireOk(bytes instanceof Uint8Array&&bytes.byteLength>=500&&bytes.byteLength<=1048576);
   const hex=Array.from(bytes,n=>n.toString(16).padStart(2,"0")).join("");
   return rpc("schoolnet_r25_operational_publish_worker",{p_dossier:p.dossierId,p_request:p.requestId,p_actor:actor.actorId,p_session:actor.sessionId,p_exp:actor.exp,p_content:"\\x"+hex},service,service);
  }
 };
}
