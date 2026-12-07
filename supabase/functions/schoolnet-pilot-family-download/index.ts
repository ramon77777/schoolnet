// Candidate only: no deployment until the full publication stack and test access
// have been authorized. Keep the existing PDF generation Edge function unchanged.
import {createClient} from "npm:@supabase/supabase-js@2.90.1";
import {createFamilyDownloadHandler,BUCKET} from "./familyDownload.mjs";
const PROJECT="https://anttmbhaphkhmkoqsofd.supabase.co";
const url=Deno.env.get("SUPABASE_URL")?.replace(/\/$/,"");
const anon=Deno.env.get("SUPABASE_ANON_KEY");
const service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
function ready(){
 if(url!==PROJECT||!anon||!service)throw new Error("UNAVAILABLE");
 return {url,anon,service};
}
const client=(token:string)=>{
 const cfg=ready();
 return createClient(cfg.url,cfg.anon,{auth:{persistSession:false,autoRefreshToken:false},global:{headers:{Authorization:"Bearer "+token}}});
};
Deno.serve(createFamilyDownloadHandler({
 async verifyUser(token:string){
  const {data,error}=await client(token).auth.getUser(token);
  return error?null:data.user?.id??null;
 },
 async readProof(token:string,input:{caseId:string;publicationId:string}){
  const {data,error}=await client(token).rpc("schoolnet_bulletin_v2_pilot_family_download_proof",{p_case:input.caseId,p_publication:input.publicationId});
  return error?null:data;
 },
 async download(bucket:string,path:string){
  const cfg=ready();
  if(bucket!==BUCKET||path.length>400||! /^[a-f0-9/.-]+$/.test(path)||path.includes(".."))throw new Error("UNAVAILABLE");
  // Only this server holds the secret key. No signed URLs, redirects or direct
  // Storage policy grants for families; stream is bounded by familyDownload.
  return fetch(cfg.url+"/storage/v1/object/authenticated/"+BUCKET+"/"+path.split("/").map(encodeURIComponent).join("/"),{method:"GET",headers:{apikey:cfg.service,Authorization:"Bearer "+cfg.service,"Cache-Control":"no-cache"},redirect:"error",signal:AbortSignal.timeout(15000)});
 }
}));
