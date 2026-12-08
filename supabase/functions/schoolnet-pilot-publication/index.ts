// Candidate, not deployed. Existing PDF generation and family download are unchanged.
import {createClient} from "npm:@supabase/supabase-js@2.90.1";
import {Buffer} from "node:buffer";
import {createPublicationHandler} from "./publicationTransport.mjs";
import {isPilotObjectPath} from "../schoolnet-pilot-family-download/familyDownload.mjs";
const PROJECT="https://anttmbhaphkhmkoqsofd.supabase.co",BUCKET="schoolnet-v2-pilot-private-pdf";
const url=Deno.env.get("SUPABASE_URL")?.replace(/\/$/,"");
const anon=Deno.env.get("SUPABASE_ANON_KEY"),secret=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
function config(){if(url!==PROJECT||!anon||!secret)throw Error("UNAVAILABLE");return {url,anon,secret};}
const opts={auth:{persistSession:false,autoRefreshToken:false}};
function user(token:string){const c=config();return createClient(c.url,c.anon,{...opts,global:{headers:{Authorization:"Bearer "+token}}});}
function service(){const c=config();return createClient(c.url,c.secret,opts);}
type Input={caseId:string;version:number;requestId:string;sha256:string;previousEventId:string|null;idempotencyKey:string};
type SessionProof={actor:string;session:string;exp:number};
Deno.serve(createPublicationHandler({
 async verifyUser(token:string){
  const {data,error}=await user(token).auth.getUser(token);
  if(error||!data.user)return null;
  try{
   const pieces=token.split(".");if(pieces.length!==3)return null;
   const claims=JSON.parse(Buffer.from(pieces[1],"base64url").toString("utf8"));
   if(claims.sub!==data.user.id||claims.role!=="authenticated")return null;
   return {actor:data.user.id,session:claims.session_id,exp:claims.exp};
  }catch{return null;}
 },
 async preflight(token:string,p:Input){
  const {data,error}=await user(token).rpc("schoolnet_bulletin_v2_pilot_publication_preflight",{p_case:p.caseId,p_version:p.version,p_request:p.requestId,p_sha:p.sha256});
  return error?null:data;
 },
 async download(bucket:string,path:string){
  const c=config();
  if(bucket!==BUCKET||!isPilotObjectPath(path))throw Error("UNAVAILABLE");
  return fetch(c.url+"/storage/v1/object/authenticated/"+BUCKET+"/"+path.split("/").map(encodeURIComponent).join("/"),{method:"GET",headers:{apikey:c.secret,Authorization:"Bearer "+c.secret,"Cache-Control":"no-cache"},redirect:"error",signal:AbortSignal.timeout(15000)});
 },
 async issueReceipt(session:SessionProof,p:Input,raw:string){
  const {data,error}=await service().rpc("schoolnet_bulletin_v2_pilot_publication_file_receipt",{p_actor:session.actor,p_session:session.session,p_exp:session.exp,p_case:p.caseId,p_version:p.version,p_request:p.requestId,p_sha:p.sha256,p_expected:p.previousEventId,p_key:p.idempotencyKey,p_content:raw});
  return error?null:data;
 },
 async finalize(token:string,receiptId:string,raw:string){
  const {data,error}=await user(token).rpc("schoolnet_bulletin_v2_pilot_publication_finalize",{p_receipt:receiptId,p_content:raw});
  return error?null:data;
 }
}));
