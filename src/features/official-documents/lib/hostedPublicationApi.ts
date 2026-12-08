import {supabase} from "@/lib/supabaseClient";
import {SCHOOLNET_PUBLICATION_RELEASED} from "./hostedPublicationRelease";
import {PILOT_URL,publicationPilotEnabled,allowedViewer,parseControls,parseDocuments,parseDownloadProof,planPublication,validateCommandResult,type PilotViewer,type PilotRole,type Controls,type PublicationAction,type PilotDocument} from "./hostedPublicationModel";
const PREFIX="schoolnet_bulletin_v2_pilot_";
export function isPublicationPilotEnabled(){
 return typeof window!=="undefined"&&publicationPilotEnabled({dev:import.meta.env.DEV,prod:import.meta.env.PROD,productionReleased:SCHOOLNET_PUBLICATION_RELEASED,optIn:import.meta.env.VITE_SCHOOLNET_PUBLICATION_PILOT,origin:window.location.origin,url:String(import.meta.env.VITE_SUPABASE_URL??"")});
}
export function canOpenPublicationPilot(user:PilotViewer|null|undefined,role:PilotRole){
 return isPublicationPilotEnabled()&&allowedViewer(user,role);
}
const stop=(signal:AbortSignal)=>{if(signal.aborted)throw Error("SESSION_CHANGED");};
async function currentToken(viewer:PilotViewer,role:PilotRole,signal:AbortSignal){
 stop(signal);
 if(!canOpenPublicationPilot(viewer,role))throw Error("PILOT_UNAVAILABLE");
 const {data,error}=await supabase.auth.getSession();
 if(error||!data.session?.access_token||data.session.user.id!==viewer.id)throw Error("SESSION_CHANGED");
 const token=data.session.access_token;
 await verifySameSession(viewer,role,token,signal);
 return token;
}
async function verifySameSession(viewer:PilotViewer,role:PilotRole,token:string,signal:AbortSignal){
 stop(signal);
 if(!canOpenPublicationPilot(viewer,role))throw Error("PILOT_UNAVAILABLE");
 const {data,error}=await supabase.auth.getUser(token);
 const current=await supabase.auth.getSession();
 stop(signal);
 // A changed token (even a refresh) forces a new explicit read; no silent
 // replay of a potentially committed operation with another JWT.
 if(error||data.user?.id!==viewer.id||current.error||current.data.session?.user.id!==viewer.id||current.data.session?.access_token!==token)throw Error("SESSION_CHANGED");
}
async function post(token:string,path:string,body:Record<string,unknown>,signal:AbortSignal){
 stop(signal);
 const controller=new AbortController();
 const abort=()=>controller.abort();
 signal.addEventListener("abort",abort,{once:true});
 const timer=window.setTimeout(abort,45000);
 try{
  const response=await fetch(PILOT_URL+path,{method:"POST",mode:"cors",cache:"no-store",credentials:"omit",redirect:"error",headers:{apikey:String(import.meta.env.VITE_SUPABASE_ANON_KEY??""),Authorization:"Bearer "+token,"Content-Type":"application/json"},body:JSON.stringify(body),signal:controller.signal});
  if(!response.ok)throw Error("SERVER_REFUSED");
  // Read the bounded endpoint's body before clearing the request timeout.
  if(path==="/functions/v1/schoolnet-pilot-family-download"){
   if(response.headers.get("content-type")?.split(";")[0].trim().toLowerCase()!=="application/pdf")throw Error("PDF_INVALID");
   const reader=response.body?.getReader();
   if(!reader)throw Error("PDF_INVALID");
   const chunks:Uint8Array[]=[];let total=0;
   try{
    while(true){const {done,value}=await reader.read();if(done)break;total+=value.byteLength;if(total>1048576){await reader.cancel();throw Error("PDF_INVALID");}chunks.push(value);}
   }finally{reader.releaseLock();}
   const bytes=new Uint8Array(total);let offset=0;for(const c of chunks){bytes.set(c,offset);offset+=c.byteLength;}
   return bytes;
  }
  return await response.json() as unknown;
 }finally{clearTimeout(timer);signal.removeEventListener("abort",abort);}
}
const rpc=(token:string,name:string,body:Record<string,unknown>,signal:AbortSignal)=>post(token,"/rest/v1/rpc/"+PREFIX+name,body,signal);
export async function readPublicationControls(viewer:PilotViewer,signal:AbortSignal){
 const token=await currentToken(viewer,"school_admin",signal);
 const result=parseControls(await rpc(token,"publication_controls",{},signal));
 await verifySameSession(viewer,"school_admin",token,signal);
 return result;
}
export async function executePublication(viewer:PilotViewer,shown:Controls,action:PublicationAction,reason:string,signal:AbortSignal){
 const key=crypto.randomUUID(),planned=planPublication(shown,action,reason,key,Date.now());
 const token=await currentToken(viewer,"school_admin",signal);
 const latest=parseControls(await rpc(token,"publication_controls",{},signal));
 if(!latest.available)throw Error("CONTROLS_CHANGED");
 const fresh=planPublication(latest,action,reason,key,Date.now());
 if(JSON.stringify(fresh)!==JSON.stringify(planned))throw Error("CONTROLS_CHANGED");
 await verifySameSession(viewer,"school_admin",token,signal);
 const result=await (fresh.kind==="rpc"?rpc(token,fresh.endpoint,fresh.body,signal):post(token,"/functions/v1/"+fresh.endpoint,fresh.body,signal));
 validateCommandResult(result,fresh);
 await verifySameSession(viewer,"school_admin",token,signal);
}
export async function readPublishedDocuments(viewer:PilotViewer,role:"parent"|"student",signal:AbortSignal){
 const token=await currentToken(viewer,role,signal);
 const docs=parseDocuments(await rpc(token,"my_published_bulletins",{},signal));
 await verifySameSession(viewer,role,token,signal);
 return docs;
}
export async function downloadPublishedDocument(viewer:PilotViewer,role:"parent"|"student",doc:PilotDocument,signal:AbortSignal):Promise<Blob>{
 parseDocuments([doc]);
 const token=await currentToken(viewer,role,signal);
 const args={p_case:doc.caseId,p_publication:doc.publicationId};
 const before=parseDownloadProof(await rpc(token,"family_download_proof",args,signal),doc);
 const raw=await post(token,"/functions/v1/schoolnet-pilot-family-download",{caseId:doc.caseId,publicationId:doc.publicationId},signal);
 if(!(raw instanceof Uint8Array)||raw.byteLength!==before.bytes||new TextDecoder().decode(raw.subarray(0,5))!=="%PDF-")throw Error("PDF_INVALID");
 // Use a plain ArrayBuffer for browser crypto/Blob across TS versions.
 const buffer=new ArrayBuffer(raw.byteLength);new Uint8Array(buffer).set(raw);
 const sha=Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",buffer)),x=>x.toString(16).padStart(2,"0")).join("");
 if(sha!==before.sha256)throw Error("PDF_INVALID");
 const after=parseDownloadProof(await rpc(token,"family_download_proof",args,signal),doc);
 if(JSON.stringify(before)!==JSON.stringify(after))throw Error("CONTROLS_CHANGED");
 await verifySameSession(viewer,role,token,signal);
 return new Blob([buffer],{type:"application/pdf"});
}
export function publicationUiError(error:unknown){
 const message=error instanceof Error?error.message:"";
 if(message==="CONTROLS_CHANGED"||message==="ACTION_NOT_AVAILABLE")return "Le bulletin ou les autorisations ont changé. Consultez l’état actualisé avant de continuer.";
 if(message==="SESSION_CHANGED")return "La session a changé. Actualisez la page ou reconnectez-vous avant de continuer.";
 return "Opération non confirmée. Vérifiez l’état actualisé et vos droits. Le service de publication peut être indisponible.";
}
