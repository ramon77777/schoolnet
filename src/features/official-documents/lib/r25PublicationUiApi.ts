import {supabase} from "@/lib/supabaseClient";
import {SCHOOLNET_R25_RELEASED} from "./r25PublicationRelease";
import {R25_PROJECT,r25UiEnabled,allowedR25Viewer,parseSchools,allowedSchools,parseConfig,parseHistory,configurationCommand,validateConfigurationWrite,sameConfig,parseDocuments,parseProof,sameProof,type R25Role,type R25Viewer,type R25Config,type R25Mode,type R25Document} from "./r25PublicationUiModel";
import {isUuid,parseOperatorPage,parseOperatorControls,sameOperatorControls,operatorCommand,parseOperatorResult,R25_OPERATOR_PAGE_SIZE,type R25OperatorEntry,type R25OperatorControls,type R25Action} from "./r25PublicationUiModel";
import {parsePdfStatus,samePdfStatus,pdfPreparationCommand,parsePdfMutation,type R25PdfStatus,type R25PdfMutation} from "./r25PublicationUiModel";
export function canOpenR25Ui(user:R25Viewer|null|undefined,role:R25Role){
 return typeof window!=="undefined"&&allowedR25Viewer(user,role)&&r25UiEnabled({released:SCHOOLNET_R25_RELEASED,prod:import.meta.env.PROD,dev:import.meta.env.DEV,origin:window.location.origin,url:String(import.meta.env.VITE_SUPABASE_URL??"")});
}
const stop=(signal:AbortSignal)=>{if(signal.aborted)throw Error("SESSION_CHANGED");};
const requireViewer=(viewer:R25Viewer,role:R25Role,signal:AbortSignal)=>{stop(signal);if(!canOpenR25Ui(viewer,role))throw Error("UNAVAILABLE");};
async function verify(viewer:R25Viewer,role:R25Role,token:string,signal:AbortSignal){
 requireViewer(viewer,role,signal);
 const {data,error}=await supabase.auth.getUser(token);
 const current=await supabase.auth.getSession();
 requireViewer(viewer,role,signal);
 if(error||data.user?.id!==viewer.id||current.error||current.data.session?.user.id!==viewer.id||current.data.session?.access_token!==token)throw Error("SESSION_CHANGED");
}
async function session(viewer:R25Viewer,role:R25Role,signal:AbortSignal){
 requireViewer(viewer,role,signal);
 const {data,error}=await supabase.auth.getSession();
 if(error||!data.session?.access_token||data.session.user.id!==viewer.id)throw Error("SESSION_CHANGED");
 const token=data.session.access_token;await verify(viewer,role,token,signal);return token;
}
const knownErrors=new Set(["R25_CONFIG_VERSION_CONFLICT","R25_CONFIG_UNCHANGED","R25_CONFIG_BOUND_CIRCUIT","R25_PED_ACTIVE_SCOPE","R25_CONFIG_DENIED","R25_FAMILY_UNAVAILABLE"]);
async function request(token:string,path:string,body:Record<string,unknown>|null,signal:AbortSignal,pdf=false,timeoutMs=pdf?60000:20000):Promise<unknown>{
 stop(signal);
 const controller=new AbortController(),abort=()=>controller.abort();
 signal.addEventListener("abort",abort,{once:true});
 if(signal.aborted)abort();
 const timer=window.setTimeout(abort,timeoutMs);
 try{
  const response=await fetch(R25_PROJECT+path,{method:body===null?"GET":"POST",mode:"cors",cache:"no-store",credentials:"omit",redirect:"error",headers:{apikey:String(import.meta.env.VITE_SUPABASE_ANON_KEY??""),Authorization:"Bearer "+token,"Content-Type":"application/json"},...(body===null?{}:{body:JSON.stringify(body)}),signal:controller.signal});
  if(!response.ok){
   let e:unknown=null;
   if(!pdf){try{e=await response.json();}catch{/* do not expose server response */}}
   const info=e as {code?:unknown;message?:unknown}|null;
   if(typeof info?.message==="string"&&knownErrors.has(info.message))throw Error(info.message);
   if(info?.code==="PGRST202"||response.status===404)throw Error("UNAVAILABLE");
   throw Error("SERVER_REFUSED");
  }
  if(!pdf)return await response.json() as unknown;
  if(response.headers.get("content-type")?.split(";")[0].trim().toLowerCase()!=="application/pdf"||!response.body)throw Error("PDF_INVALID");
  const reader=response.body.getReader(),chunks:Uint8Array[]=[];let total=0;
  try{
   while(true){const {done,value}=await reader.read();if(done)break;total+=value.byteLength;if(total>1048576){await reader.cancel();throw Error("PDF_INVALID");}chunks.push(value);}
  }finally{reader.releaseLock();}
  const buffer=new ArrayBuffer(total),bytes=new Uint8Array(buffer);let offset=0;for(const chunk of chunks){bytes.set(chunk,offset);offset+=chunk.byteLength;}
  return buffer;
 }finally{clearTimeout(timer);signal.removeEventListener("abort",abort);}
}
const rpc=(token:string,name:string,body:Record<string,unknown>,signal:AbortSignal)=>request(token,"/rest/v1/rpc/"+name,body,signal);
type ConfigRole="admin"|"school_admin";
type FamilyRole="parent"|"student";
const readConfig=(token:string,schoolId:string,role:ConfigRole,signal:AbortSignal)=>rpc(token,"schoolnet_bulletin_publication_configuration",{p_school:schoolId},signal).then(v=>parseConfig(v,schoolId,role));
export async function readR25Schools(viewer:R25Viewer,role:ConfigRole,signal:AbortSignal){
 const token=await session(viewer,role,signal);
 // Existing RLS-protected school catalog only; no new table permissions.
 const rows=parseSchools(await request(token,"/rest/v1/schoolnet_schools?select=id,code,name,status&status=eq.active&order=name.asc&limit=1000",null,signal));
 const result=role==="admin"?rows:allowedSchools(rows,await request(token,"/rest/v1/schoolnet_school_memberships?select=school_id,user_id,member_role,status,revoked_at&user_id=eq."+encodeURIComponent(viewer.id)+"&member_role=eq.school_admin&status=eq.active&revoked_at=is.null&limit=1000",null,signal),viewer.id);
 await verify(viewer,role,token,signal);return result;
}
export async function readR25Config(viewer:R25Viewer,role:ConfigRole,schoolId:string,signal:AbortSignal){
 const token=await session(viewer,role,signal);
 const config=await readConfig(token,schoolId,role,signal);
 const history=role==="admin"?parseHistory(await rpc(token,"schoolnet_bulletin_publication_config_history",{p_school:schoolId,p_before_version:null,p_limit:20},signal),config):[];
 await verify(viewer,role,token,signal);return {config,history};
}
export async function saveR25Config(viewer:R25Viewer,current:R25Config,mode:R25Mode,reason:string,signal:AbortSignal){
 const command=configurationCommand(current,mode,reason);
 const token=await session(viewer,"admin",signal);
 const fresh=await readConfig(token,current.schoolId,"admin",signal);
 if(!sameConfig(current,fresh))throw Error("CONFIG_CHANGED");
 await verify(viewer,"admin",token,signal);
 // No automatic replay. Server owns version checking and the active-circuit fence.
 const result=validateConfigurationWrite(await rpc(token,"schoolnet_bulletin_publication_configure",command,signal),current,mode);
 await verify(viewer,"admin",token,signal);return result;
}
export async function readR25Documents(viewer:R25Viewer,role:FamilyRole,signal:AbortSignal){
 const token=await session(viewer,role,signal);
 const result=parseDocuments(await rpc(token,"schoolnet_bulletin_r25_family_list",{},signal));
 await verify(viewer,role,token,signal);return result;
}
export async function downloadR25Document(viewer:R25Viewer,role:FamilyRole,doc:R25Document,signal:AbortSignal):Promise<Blob>{
 parseDocuments([doc]);
 const token=await session(viewer,role,signal);
 const args={p_case:doc.caseId,p_publication:doc.publicationId};
 const before=parseProof(await rpc(token,"schoolnet_bulletin_r25_family_download_proof",args,signal),doc);
 const raw=await request(token,"/functions/v1/schoolnet-r25-family-download",{caseId:doc.caseId,publicationId:doc.publicationId},signal,true);
 if(!(raw instanceof ArrayBuffer)||raw.byteLength!==before.bytes||new TextDecoder().decode(new Uint8Array(raw,0,5))!=="%PDF-")throw Error("PDF_INVALID");
 const sha=Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",raw)),n=>n.toString(16).padStart(2,"0")).join("");
 if(sha!==before.sha256)throw Error("PDF_INVALID");
 const after=parseProof(await rpc(token,"schoolnet_bulletin_r25_family_download_proof",args,signal),doc);
 if(!sameProof(before,after))throw Error("CONTROLS_CHANGED");
 await verify(viewer,role,token,signal);
 return new Blob([raw],{type:"application/pdf"});
}
export function r25UiError(cause:unknown){
 const m=cause instanceof Error?cause.message:"";
 if(m==="R25_PED_ACTIVE_SCOPE"||m==="R25_CONFIG_BOUND_CIRCUIT")return "Un circuit est encore ouvert. Son retrait ou son abandon, puis sa clôture, sont nécessaires avant le changement de mode.";
 if(["CONFIG_CHANGED","R25_CONFIG_VERSION_CONFLICT","R25_CONFIG_UNCHANGED","CONTROLS_CHANGED"].includes(m))return "La configuration ou les droits ont changé. Actualisez les informations avant de continuer.";
 if(m==="SESSION_CHANGED")return "La session a changé. Reconnectez-vous ou actualisez la page.";
 if(m==="UNAVAILABLE")return "Ce service R2.5 n’est pas encore disponible.";
 if(m==="R25_FAMILY_UNAVAILABLE")return "Ce bulletin n’est plus disponible pour votre compte.";
 return "Opération non confirmée. Actualisez les informations et vérifiez vos habilitations.";
}

export async function readR25OperatorPage(viewer:R25Viewer,schoolId:string,after:string|null,signal:AbortSignal){
 if(!isUuid(schoolId)||(after!==null&&!isUuid(after)))throw Error("OPERATOR_INVALID");
 const token=await session(viewer,"school_admin",signal);
 const rows=parseOperatorPage(await rpc(token,"schoolnet_bulletin_r25_operator_list",{p_school:schoolId,p_after:after,p_limit:R25_OPERATOR_PAGE_SIZE},signal),schoolId,after);
 await verify(viewer,"school_admin",token,signal);return rows;
}
const readOperatorControls=(token:string,entry:R25OperatorEntry,signal:AbortSignal)=>rpc(token,"schoolnet_bulletin_r25_operator_controls",{p_school:entry.schoolId,p_case:entry.caseId,p_binding:entry.bindingId},signal).then(v=>parseOperatorControls(v,entry));
export async function readR25OperatorControls(viewer:R25Viewer,entry:R25OperatorEntry,signal:AbortSignal){
 const token=await session(viewer,"school_admin",signal);
 const result=await readOperatorControls(token,entry,signal);
 await verify(viewer,"school_admin",token,signal);return result;
}
export async function executeR25OperatorAction(viewer:R25Viewer,entry:R25OperatorEntry,current:R25OperatorControls,action:R25Action,key:string,reason:string,signal:AbortSignal){
 // The confirmed command must match freshly returned, server-computed controls.
 // Do not substitute a new event/version if another actor changed the circuit.
 operatorCommand(entry,current,action,key,reason);
 const token=await session(viewer,"school_admin",signal);
 const fresh=await readOperatorControls(token,entry,signal);
 if(!sameOperatorControls(current,fresh))throw Error("CONTROLS_CHANGED");
 const plan=operatorCommand(entry,fresh,action,key,reason);
 await verify(viewer,"school_admin",token,signal);
 try{
  // Exactly one mutation. Browser sends only the narrow command; no bytes,
  // privileged credential or claimed actor. Any lost response is uncertain.
  const raw=plan.kind==="edge"?await request(token,"/functions/v1/schoolnet-r25-publication",plan.body,signal,false,95000):await rpc(token,"schoolnet_bulletin_r25_operator_transition",plan.body,signal);
  const result=parseOperatorResult(raw,entry,action);
  await verify(viewer,"school_admin",token,signal);return result;
 }catch{throw Error("PUBLICATION_UNCONFIRMED");}
}
export function r25OperatorError(cause:unknown){
 const m=cause instanceof Error?cause.message:"";
 if(m==="PUBLICATION_UNCONFIRMED")return "Résultat non confirmé. La commande a pu être enregistrée. Relisez l’état du dossier avant toute nouvelle action ; aucune relance automatique n’a été effectuée.";
 if(m==="OPERATOR_ACTION_DENIED")return "Cette action n’est plus autorisée pour ce dossier.";
 if(m==="OPERATOR_REASON_INVALID")return "Renseignez un motif de 5 à 500 caractères.";
 return r25UiError(cause);
}

const pdfPreparationPath="/functions/v1/schoolnet-r25-pdf-preparation";
const readPdfStatus=(token:string,entry:R25OperatorEntry,signal:AbortSignal)=>request(token,pdfPreparationPath,pdfPreparationCommand(entry,"status"),signal,false,45000).then(v=>parsePdfStatus(v,entry));
export async function readR25PdfPreparation(viewer:R25Viewer,entry:R25OperatorEntry,signal:AbortSignal){
 const token=await session(viewer,"school_admin",signal);
 const status=await readPdfStatus(token,entry,signal);
 await verify(viewer,"school_admin",token,signal);return status;
}
export async function executeR25PdfPreparation(viewer:R25Viewer,entry:R25OperatorEntry,current:R25PdfStatus,action:R25PdfMutation,signal:AbortSignal){
 pdfPreparationCommand(entry,action,current);
 const token=await session(viewer,"school_admin",signal),fresh=await readPdfStatus(token,entry,signal);
 if(!samePdfStatus(current,fresh))throw Error("CONTROLS_CHANGED");
 const command=pdfPreparationCommand(entry,action,fresh);
 await verify(viewer,"school_admin",token,signal);
 try{
  // One explicit mutation only; no privileged credentials or client bytes.
  const result=parsePdfMutation(await request(token,pdfPreparationPath,command,signal,false,180000),entry,fresh,action);
  await verify(viewer,"school_admin",token,signal);
  return result;
 }catch{throw Error("PDF_RESULT_UNCONFIRMED");}
}
export async function previewR25PreparedPdf(viewer:R25Viewer,entry:R25OperatorEntry,current:R25PdfStatus,signal:AbortSignal):Promise<Blob>{
 pdfPreparationCommand(entry,"preview",current);
 const token=await session(viewer,"school_admin",signal),fresh=await readPdfStatus(token,entry,signal);
 if(!samePdfStatus(current,fresh))throw Error("CONTROLS_CHANGED");
 const raw=await request(token,pdfPreparationPath,pdfPreparationCommand(entry,"preview",fresh),signal,true,120000);
 if(!(raw instanceof ArrayBuffer)||raw.byteLength!==fresh.bytes||raw.byteLength<500||new TextDecoder().decode(new Uint8Array(raw,0,5))!=="%PDF-")throw Error("PDF_INVALID");
 const sha=Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",raw)),n=>n.toString(16).padStart(2,"0")).join("");
 if(sha!==fresh.sha256)throw Error("PDF_INVALID");
 const after=await readPdfStatus(token,entry,signal);
 if(!samePdfStatus(fresh,after))throw Error("CONTROLS_CHANGED");
 await verify(viewer,"school_admin",token,signal);
 return new Blob([raw],{type:"application/pdf"});
}
export function r25PdfPreparationError(cause:unknown){
 const m=cause instanceof Error?cause.message:"";
 if(m==="PDF_RESULT_UNCONFIRMED")return "Résultat non confirmé. Une réservation, un fichier ou une décision a pu être enregistré. Relisez l’état avant toute nouvelle action. Aucune relance automatique.";
 if(m==="PDF_INVALID")return "Le fichier ou ses références ne correspondent pas au dossier. Aucun aperçu ni visa n’est autorisé.";
 if(m==="PDF_ACTION_DENIED")return "Cette action n’est pas disponible pour ce dossier.";
 if(m==="SERVER_REFUSED")return "Préparation indisponible pour ce dossier. Seul l’approbateur habilité d’un dossier valide peut y accéder.";
 return r25UiError(cause);
}
