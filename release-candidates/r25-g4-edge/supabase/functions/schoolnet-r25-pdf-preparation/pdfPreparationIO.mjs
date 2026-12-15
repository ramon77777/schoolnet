import {BUCKET,bounded,identityFromVerifiedUser} from "./publication.mjs";
import {isR25PreparationPath} from "./pdfPreparation.mjs";
export const EXPECTED_PROJECT="https://anttmbhaphkhmkoqsofd.supabase.co";
export function createPdfPreparationIO({url,anon,service,enabled,fetchImpl=fetch}){
 const project=typeof url==="string"?url.replace(/\/$/,""):"";
 function ready(){if(project!==EXPECTED_PROJECT||enabled!=="true"||typeof anon!=="string"||!anon.trim()||typeof service!=="string"||!service.trim()||anon===service)throw Error("UNAVAILABLE");}
 const headers=(key,token)=>({apikey:key,Authorization:"Bearer "+token,"Cache-Control":"no-cache"});
 const privileged=()=>headers(service,service);
 function send(path,opts){ready();return fetchImpl(project+path,{...opts,redirect:"error",signal:AbortSignal.timeout(15000)});}
 async function object(res,max){if(!(res instanceof Response)||!res.ok||res.redirected)return null;const v=JSON.parse(new TextDecoder("utf-8",{fatal:true}).decode(await bounded(res.body,max)));return v&&typeof v==="object"&&!Array.isArray(v)?v:null;}
 const objectPath=(bucket,path)=>{if(bucket!==BUCKET||!isR25PreparationPath(path))throw Error("UNAVAILABLE");return bucket+"/"+path.split("/").map(encodeURIComponent).join("/");};
 return {
  async verifyUser(token){const user=await object(await send("/auth/v1/user",{method:"GET",headers:headers(anon,token)}),65536);return identityFromVerifiedUser(token,user);},
  async privateBucket(){
   const b=await object(await send("/storage/v1/bucket/"+BUCKET,{method:"GET",headers:privileged()}),16384);
   return !!b&&b.id===BUCKET&&b.public===false&&Number(b.file_size_limit)===1048576&&Array.isArray(b.allowed_mime_types)&&b.allowed_mime_types.length===1&&b.allowed_mime_types[0]==="application/pdf";
  },
  async worker(input,actor,action,p,fp,bytes){
   if(!["source","reserve","inspect","register","visa"].includes(action))throw Error("UNAVAILABLE");
   let hex=null;if(bytes!==null){if(!(bytes instanceof Uint8Array)||bytes.byteLength<500||bytes.byteLength>1048576)throw Error("UNAVAILABLE");hex="\\x"+Array.from(bytes,b=>b.toString(16).padStart(2,"0")).join("");}
   const body={p_school:input.schoolId,p_case:input.caseId,p_version:input.caseVersion,p_action:action,p_actor:actor.actorId,p_session:actor.sessionId,p_exp:actor.exp,p_sha:p?.sha256??null,p_bytes:p?.bytes??null,p_fingerprint:fp,p_content:hex};
   return object(await send("/rest/v1/rpc/schoolnet_bulletin_r25_pdf_worker",{method:"POST",headers:{...privileged(),"Content-Type":"application/json","Content-Profile":"public","Accept-Profile":"public"},body:JSON.stringify(body)}),action==="source"?8388608:8192);
  },
  async uploadOnce(bucket,path,bytes){
   if(!(bytes instanceof Uint8Array)||bytes.byteLength<500||bytes.byteLength>1048576)throw Error("UNAVAILABLE");
   const res=await send("/storage/v1/object/"+objectPath(bucket,path),{method:"POST",headers:{...privileged(),"Content-Type":"application/pdf","x-upsert":"false","Cache-Control":"0"},body:bytes});
   if(res.redirected||(!res.ok&&![400,409].includes(res.status)))throw Error("UNAVAILABLE");
   await res.body?.cancel(); // never treat response alone as proof
  },
  download(bucket,path){return send("/storage/v1/object/authenticated/"+objectPath(bucket,path),{method:"GET",headers:privileged()});}
 };
}
