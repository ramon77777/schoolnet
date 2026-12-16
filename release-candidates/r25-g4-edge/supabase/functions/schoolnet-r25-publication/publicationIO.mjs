// Fixed project and opt-in. Caller JWT only for Auth/read proof; legacy
// service key only for private Storage and the exact service-only commit.
// No dynamic destination, signed URL, browser-provided bytes or role claims.
import {BUCKET,isR25ObjectPath,identityFromVerifiedUser,bounded} from "./publication.mjs";
export const EXPECTED_PROJECT="https://anttmbhaphkhmkoqsofd.supabase.co";
const rpcArgs=i=>({p_school:i.schoolId,p_case:i.caseId,p_binding:i.bindingId,p_action:i.action,p_configuration_version:i.configurationVersion,p_case_version:i.caseVersion,p_expected:i.expectedEventId,p_sha:i.sha256,p_key:i.operationKey});
export function createPublicationIO({url,anon,service,enabled,fetchImpl=fetch}){
 const project=typeof url==="string"?url.replace(/\/$/,""):"";
 function ready(){
  if(project!==EXPECTED_PROJECT||enabled!=="true"||typeof anon!=="string"||!anon.trim()||typeof service!=="string"||!service.trim()||anon===service)throw Error("UNAVAILABLE");
 }
 const headers=(key,token)=>({apikey:key,Authorization:"Bearer "+token,"Cache-Control":"no-store",Accept:"application/json"});
 function send(path,opts){ready();return fetchImpl(project+path,{...opts,redirect:"error",signal:AbortSignal.timeout(15000)});}
 async function object(response,max){
  if(!(response instanceof Response)||!response.ok||response.redirected)return null;
  const data=JSON.parse(new TextDecoder("utf-8",{fatal:true}).decode(await bounded(response.body,max)));
  return data&&typeof data==="object"&&!Array.isArray(data)?data:null;
 }
 // Await send before object parsing (the network cannot supply a trusted
 // identity merely by returning decoded JWT claims).
 async function callRpc(name,key,token,body){return object(await send("/rest/v1/rpc/"+name,{method:"POST",headers:{...headers(key,token),"Content-Type":"application/json","Content-Profile":"public","Accept-Profile":"public"},body:JSON.stringify(body)}),8192);}
 return {
  async verifyUser(token){
   const user=await object(await send("/auth/v1/user",{method:"GET",headers:headers(anon,token)}),65536);
   return identityFromVerifiedUser(token,user);
  },
  readProof(token,input){return callRpc("schoolnet_bulletin_r25_operator_file_proof",anon,token,rpcArgs(input));},
  download(bucket,path){
   ready();if(bucket!==BUCKET||!isR25ObjectPath(path))throw Error("UNAVAILABLE");
   return send("/storage/v1/object/authenticated/"+BUCKET+"/"+path.split("/").map(encodeURIComponent).join("/"),{method:"GET",headers:{apikey:service,Authorization:"Bearer "+service,"Cache-Control":"no-cache"}});
  },
  commit(input,actor,bytes){
   ready();if(!(bytes instanceof Uint8Array)||bytes.byteLength<500||bytes.byteLength>1048576)throw Error("UNAVAILABLE");
   const hex=Array.from(bytes,n=>n.toString(16).padStart(2,"0")).join("");
   return callRpc("schoolnet_bulletin_r25_operator_worker_commit",service,service,{...rpcArgs(input),p_actor:actor.actorId,p_session:actor.sessionId,p_exp:actor.exp,p_content:"\\x"+hex});
  }
 };
}
