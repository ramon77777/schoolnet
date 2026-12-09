// R2.5 candidate only. Fixed hosted project, explicit opt-in required.
 // No credentials returned, no browser-selected paths, no redirects.
import {BUCKET,isR25ObjectPath} from "./familyDownload.mjs";
export const EXPECTED_PROJECT="https://anttmbhaphkhmkoqsofd.supabase.co";
export function createFamilyIO({url,anon,service,enabled,fetchImpl=fetch}){
 const project=typeof url==="string"?url.replace(/\/$/,""):"";
 function ready(){
  if(project!==EXPECTED_PROJECT||enabled!=="true"||typeof anon!=="string"||!anon.trim()||typeof service!=="string"||!service.trim()||anon===service)throw new Error("UNAVAILABLE");
 }
 function userHeaders(token){return {apikey:anon,Authorization:"Bearer "+token,"Cache-Control":"no-store",Accept:"application/json"};}
 function send(path,options){ready();return fetchImpl(project+path,{...options,redirect:"error",signal:AbortSignal.timeout(15000)});}
 async function json(response){
  if(!(response instanceof Response)||!response.ok||response.redirected)return null;
  const body=await response.json();return body&&typeof body==="object"&&!Array.isArray(body)?body:null;
 }
 return {
  async verifyUser(token){
   const user=await json(await send("/auth/v1/user",{method:"GET",headers:userHeaders(token)}));
   return user&&user.is_anonymous!==true?user.id??null:null;
  },
  async readProof(token,input){
   return json(await send("/rest/v1/rpc/schoolnet_bulletin_r25_family_download_proof",{method:"POST",headers:{...userHeaders(token),"Content-Type":"application/json","Content-Profile":"public","Accept-Profile":"public"},body:JSON.stringify({p_case:input.caseId,p_publication:input.publicationId})}));
  },
  async download(bucket,path){
   ready();
   if(bucket!==BUCKET||!isR25ObjectPath(path))throw new Error("UNAVAILABLE");
   return send("/storage/v1/object/authenticated/"+BUCKET+"/"+path.split("/").map(encodeURIComponent).join("/"),{method:"GET",headers:{apikey:service,Authorization:"Bearer "+service,"Cache-Control":"no-cache"}});
  }
 };
}
