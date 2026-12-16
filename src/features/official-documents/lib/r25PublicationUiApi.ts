import {parsePedPage,parsePedDetail,pedCommand,parsePedMutation,samePedDetail,parsePedAppreciationPage,parsePedRevision,attachPedRevision,canPreparePed,PED_PAGE_SIZE,type PedEntry,type PedDetail,type PedAction} from "./r25PedagogicalModel";
import {supabase} from "@/lib/supabaseClient";
import {SCHOOLNET_R25_RELEASED} from "./r25PublicationRelease";
import {R25_PROJECT,r25UiEnabled,allowedR25Viewer,parseSchools,allowedSchools,parseConfig,parseHistory,configurationCommand,validateConfigurationWrite,sameConfig,parseDocuments,parseProof,sameProof,type R25Role,type R25Viewer,type R25Config,type R25Mode,type R25Document} from "./r25PublicationUiModel";
import {isUuid,parseOperatorPage,parseOperatorControls,sameOperatorControls,operatorCommand,parseOperatorResult,R25_OPERATOR_PAGE_SIZE,type R25OperatorEntry,type R25OperatorControls,type R25Action} from "./r25PublicationUiModel";
import {parsePdfStatus,samePdfStatus,pdfPreparationCommand,parsePdfMutation,pedPdfEntry,type R25PdfEntry,type R25PdfStatus,type R25PdfMutation} from "./r25PublicationUiModel";
import {parseAdminSchools,parseAdminPage,adminCursor,R25_ADMIN_PAGE_SIZE,R25_ADMIN_LIST_MAX,parseAdminCircuit,sameAdminRow,adminCommand,parseAdminMutation,type R25AdminSchool,type R25AdminScope,type R25AdminListKind,type R25AdminListContext,type R25AdminLists,type R25AdminContext,type R25AdminPlan,type R25AdminCircuit} from "./r25PublicationUiModel";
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
export type R25PedPdfContext={entry:PedEntry;detail:PedDetail};
async function verifyPdfContext(viewer:R25Viewer,token:string,entry:R25PdfEntry,signal:AbortSignal,context?:R25PedPdfContext){
 await verify(viewer,"school_admin",token,signal);
 if(!context){if(entry.revision!==1)throw Error("PDF_INVALID");return;}
 if(requirePedEntry(viewer,context.entry)!=="school_admin")throw Error("PDF_ACTION_DENIED");
 const expected=pedPdfEntry(context.entry,context.detail,null);
 if(!expected||expected.schoolId!==entry.schoolId||expected.caseId!==entry.caseId||expected.caseVersion!==entry.caseVersion||expected.revision!==entry.revision)throw Error("PDF_INVALID");
 const fresh=await readPed(token,context.entry,signal);
 if(!samePedDetail(context.detail,fresh)||!pedPdfEntry(context.entry,fresh,null))throw Error("CONTROLS_CHANGED");
 await verify(viewer,"school_admin",token,signal);
}
const readPdfStatus=(token:string,entry:R25PdfEntry,signal:AbortSignal)=>request(token,pdfPreparationPath,pdfPreparationCommand(entry,"status"),signal,false,45000).then(v=>parsePdfStatus(v,entry));
export async function readR25PdfPreparation(viewer:R25Viewer,entry:R25PdfEntry,signal:AbortSignal,context?:R25PedPdfContext){
 const token=await session(viewer,"school_admin",signal);
 await verifyPdfContext(viewer,token,entry,signal,context);
 const status=await readPdfStatus(token,entry,signal);
 await verifyPdfContext(viewer,token,entry,signal,context);return status;
}
export async function executeR25PdfPreparation(viewer:R25Viewer,entry:R25PdfEntry,current:R25PdfStatus,action:R25PdfMutation,signal:AbortSignal,context?:R25PedPdfContext){
 pdfPreparationCommand(entry,action,current);
 const token=await session(viewer,"school_admin",signal);
 await verifyPdfContext(viewer,token,entry,signal,context);
 const fresh=await readPdfStatus(token,entry,signal);
 if(!samePdfStatus(current,fresh))throw Error("CONTROLS_CHANGED");
 const command=pdfPreparationCommand(entry,action,fresh);
 await verifyPdfContext(viewer,token,entry,signal,context);
 try{
  // One explicit mutation only; no privileged credentials or client bytes.
  const result=parsePdfMutation(await request(token,pdfPreparationPath,command,signal,false,180000),entry,fresh,action);
  await verifyPdfContext(viewer,token,entry,signal,context);
  return result;
 }catch{throw Error("PDF_RESULT_UNCONFIRMED");}
}
export async function previewR25PreparedPdf(viewer:R25Viewer,entry:R25PdfEntry,current:R25PdfStatus,signal:AbortSignal,context?:R25PedPdfContext):Promise<Blob>{
 pdfPreparationCommand(entry,"preview",current);
 const token=await session(viewer,"school_admin",signal);
 await verifyPdfContext(viewer,token,entry,signal,context);
 const fresh=await readPdfStatus(token,entry,signal);
 if(!samePdfStatus(current,fresh))throw Error("CONTROLS_CHANGED");
 const raw=await request(token,pdfPreparationPath,pdfPreparationCommand(entry,"preview",fresh),signal,true,120000);
 if(!(raw instanceof ArrayBuffer)||raw.byteLength!==fresh.bytes||raw.byteLength<500||new TextDecoder().decode(new Uint8Array(raw,0,5))!=="%PDF-")throw Error("PDF_INVALID");
 const sha=Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",raw)),n=>n.toString(16).padStart(2,"0")).join("");
 if(sha!==fresh.sha256)throw Error("PDF_INVALID");
 const after=await readPdfStatus(token,entry,signal);
 if(!samePdfStatus(fresh,after))throw Error("CONTROLS_CHANGED");
 await verifyPdfContext(viewer,token,entry,signal,context);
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

export async function readR25AdminSchools(viewer:R25Viewer,signal:AbortSignal){
 const token=await session(viewer,"admin",signal);
 const rows=parseAdminSchools(await request(token,"/rest/v1/schoolnet_schools?select=id,code,name,status&status=in.(active,suspended)&order=name.asc&limit=1000",null,signal));
 await verify(viewer,"admin",token,signal);return rows;
}
const adminRpc=(token:string,name:R25AdminListKind|"circuit_read"|"circuit_reopen_read"|R25AdminPlan["kind"],body:Record<string,unknown>,signal:AbortSignal)=>rpc(token,"schoolnet_bulletin_r25_admin_"+name,body,signal);
async function adminList<K extends R25AdminListKind>(token:string,kind:K,ctx:R25AdminListContext,signal:AbortSignal):Promise<R25AdminLists[K][]>{
 const rows:R25AdminLists[K][]=[];let after:string|null=null;
 // Bound the entire UI collection, not just each RPC. A truncated list
 // must never be treated as exhaustive for selection or a mutation.
 for(let page=0;page<=R25_ADMIN_LIST_MAX/R25_ADMIN_PAGE_SIZE;page++){
  const body:Record<string,unknown>={p_school:ctx.schoolId,p_after:after,p_limit:R25_ADMIN_PAGE_SIZE};
  if(kind==="context_options"||kind==="student_options")body.p_configuration_version=ctx.configurationVersion;
  if(kind==="student_options"){body.p_curriculum=ctx.curriculumId;body.p_principal=ctx.principalId;}
  if(kind==="recipient_options"||kind==="family_list")body.p_binding=ctx.bindingId;
  const batch:R25AdminLists[K][]=parseAdminPage<K>(kind,await adminRpc(token,kind,body,signal),ctx,after);
  rows.push(...batch);
  if(rows.length>R25_ADMIN_LIST_MAX)throw Error("ADMIN_LIST_LIMIT");
  if(batch.length<R25_ADMIN_PAGE_SIZE)return rows;
  after=adminCursor(kind,batch[batch.length-1]);
 }
 throw Error("ADMIN_LIST_LIMIT");
}
async function readAdminList<K extends R25AdminListKind>(viewer:R25Viewer,kind:K,ctx:R25AdminListContext,signal:AbortSignal){
 const token=await session(viewer,"admin",signal),rows=await adminList(token,kind,ctx,signal);
 await verify(viewer,"admin",token,signal);return rows;
}
export const readR25AdminScopes=(viewer:R25Viewer,schoolId:string,signal:AbortSignal)=>readAdminList(viewer,"scope_list",{schoolId},signal);
export const readR25AdminStaff=(viewer:R25Viewer,schoolId:string,signal:AbortSignal)=>readAdminList(viewer,"staff_options",{schoolId},signal);
const studentContext=(c:R25AdminContext)=>({schoolId:c.schoolId,configurationVersion:c.configurationVersion,curriculumId:c.curriculumId,principalId:c.principalId});
const familyContext=(c:R25AdminCircuit)=>{if(!isUuid(c.bindingId))throw Error("ADMIN_INVALID");return {schoolId:c.schoolId,bindingId:c.bindingId,studentId:c.studentId};};
export const readR25AdminStudents=(viewer:R25Viewer,context:R25AdminContext,signal:AbortSignal)=>readAdminList(viewer,"student_options",studentContext(context),signal);
export const readR25AdminRecipients=(viewer:R25Viewer,circuit:R25AdminCircuit,signal:AbortSignal)=>readAdminList(viewer,"recipient_options",familyContext(circuit),signal);
export const readR25AdminGrants=(viewer:R25Viewer,circuit:R25AdminCircuit,signal:AbortSignal)=>readAdminList(viewer,"family_list",familyContext(circuit),signal);
export async function readR25AdminOpening(viewer:R25Viewer,school:R25AdminSchool,signal:AbortSignal){
 if(school.status!=="active")throw Error("ADMIN_INVALID");
 const token=await session(viewer,"admin",signal),config=await readConfig(token,school.id,"admin",signal);
 const contexts=config.configured?await adminList(token,"context_options",{schoolId:school.id,configurationVersion:config.version},signal):[];
 const staff=contexts.length?await adminList(token,"staff_options",{schoolId:school.id},signal):[];
 await verify(viewer,"admin",token,signal);return {config,contexts,staff};
}
const readAdminCircuit=(token:string,scope:R25AdminScope,signal:AbortSignal)=>adminRpc(token,"circuit_reopen_read",{p_school:scope.schoolId,p_scope:scope.scopeId},signal).then(v=>{const result=parseAdminCircuit(v,scope);if(result.reopeningCount===undefined)throw Error("ADMIN_INVALID");return result;});
export async function readR25AdminCircuit(viewer:R25Viewer,scope:R25AdminScope,signal:AbortSignal){
 const token=await session(viewer,"admin",signal),result=await readAdminCircuit(token,scope,signal);
 await verify(viewer,"admin",token,signal);return result;
}
export async function executeR25Admin(viewer:R25Viewer,plan:R25AdminPlan,reason:string,days:number,key:string,signal:AbortSignal){
 const command=adminCommand(plan,reason,days,key);
 const token=await session(viewer,"admin",signal);
 // Re-read the exact selected objects under the original token. Never
 // update a confirmed command to use a newer configuration or event.
 const contains=(rows:object[],item:object)=>{if(!rows.some(r=>sameAdminRow(r,item)))throw Error("CONTROLS_CHANGED");};
 if(plan.kind==="open_scope"){
  const fresh=await readConfig(token,plan.school.id,"admin",signal);
  if(!sameConfig(fresh,plan.config))throw Error("CONTROLS_CHANGED");
  contains(await adminList(token,"context_options",{schoolId:plan.school.id,configurationVersion:fresh.version},signal),plan.context);
  contains(await adminList(token,"student_options",studentContext(plan.context),signal),plan.student);
  contains(await adminList(token,"staff_options",{schoolId:plan.school.id},signal),plan.approver);
 }else{
  const fresh=await readAdminCircuit(token,plan.scope,signal);
  if(!sameAdminRow(fresh,plan.circuit))throw Error("CONTROLS_CHANGED");
  if(plan.kind==="bind_open"){
   const staff=await adminList(token,"staff_options",{schoolId:plan.school.id},signal);
   contains(staff,plan.authorizer);contains(staff,plan.publisher);
   if(!staff.some(s=>s.userId===fresh.approverId))throw Error("CONTROLS_CHANGED");
  }
  if(plan.kind==="family_grant")contains(await adminList(token,"recipient_options",familyContext(fresh),signal),plan.recipient);
  if(plan.kind==="family_revoke")contains(await adminList(token,"family_list",familyContext(fresh),signal),plan.grant);
 }
 await verify(viewer,"admin",token,signal);
 try{
  parseAdminMutation(await adminRpc(token,command.endpoint,command.body,signal),plan);
  await verify(viewer,"admin",token,signal);
 }catch{throw Error("ADMIN_UNCONFIRMED");}
}
export function r25AdminError(cause:unknown){
 const m=cause instanceof Error?cause.message:"";
 if(m==="ADMIN_UNCONFIRMED")return "Résultat non confirmé. Une décision a pu être enregistrée. Relisez le circuit avant toute nouvelle action ; aucune relance automatique.";
 if(m==="ADMIN_LIST_LIMIT")return "La liste dépasse la limite de 500 éléments. Aucune sélection partielle n’est autorisée.";
 if(m==="ADMIN_INVALID"||m==="ADMIN_COMMAND_INVALID")return "Les références ou la décision ne correspondent pas au circuit attendu. Relisez les données.";
 return r25UiError(cause);
}

type PedViewerRole="teacher"|"school_admin";
const pedRole=(viewer:R25Viewer):PedViewerRole=>{if(viewer.role!=="teacher"&&viewer.role!=="school_admin")throw Error("UNAVAILABLE");return viewer.role;};
export async function readR25PedSchools(viewer:R25Viewer,signal:AbortSignal){
 const role=pedRole(viewer),token=await session(viewer,role,signal);
 const schools=parseSchools(await request(token,"/rest/v1/schoolnet_schools?select=id,code,name,status&status=eq.active&order=name.asc&limit=1000",null,signal));
 const raw=await request(token,"/rest/v1/schoolnet_school_memberships?select=school_id,user_id,member_role,status,revoked_at&user_id=eq."+encodeURIComponent(viewer.id)+"&member_role=eq."+role+"&status=eq.active&revoked_at=is.null&limit=1000",null,signal);
 if(!Array.isArray(raw)||raw.length>=1000||!raw.every(v=>v&&typeof v==="object"&&Object.keys(v).sort().join(",")==="member_role,revoked_at,school_id,status,user_id"&&isUuid(v.school_id)&&v.user_id===viewer.id&&v.member_role===role&&v.status==="active"&&v.revoked_at===null))throw Error("PED_INVALID");
 const ids=new Set(raw.map(v=>v.school_id as string));
 await verify(viewer,role,token,signal);return schools.filter(s=>ids.has(s.id));
}
const pedagogicalRpc=(token:string,name:string,body:Record<string,unknown>,signal:AbortSignal)=>rpc(token,"schoolnet_bulletin_r25_pedagogical_"+name,body,signal);
export async function readR25PedPage(viewer:R25Viewer,schoolId:string,after:string|null,signal:AbortSignal){
 if(!isUuid(schoolId)||(after!==null&&!isUuid(after)))throw Error("PED_INVALID");
 const role=pedRole(viewer),token=await session(viewer,role,signal);
 const rows=parsePedPage(await pedagogicalRpc(token,"list",{p_school:schoolId,p_after:after,p_limit:PED_PAGE_SIZE},signal),schoolId,role==="teacher"?"teacher":"approver",after);
 await verify(viewer,role,token,signal);return rows;
}
const readRevision=(token:string,entry:PedEntry,revision:number|null,signal:AbortSignal)=>pedagogicalRpc(token,"revision_reopen_read",{p_school:entry.schoolId,p_scope:entry.scopeId,p_revision:revision},signal).then(v=>{const result=parsePedRevision(v,entry,revision);if(!result.reopening)throw Error("PED_INVALID");return result;});
async function readPed(token:string,entry:PedEntry,signal:AbortSignal){
 const raw=await pedagogicalRpc(token,"read",{p_school:entry.schoolId,p_scope:entry.scopeId},signal);
 if(raw&&typeof raw==="object"&&"caseId" in raw&&raw.caseId!==null){const r=await readRevision(token,entry,null,signal);return attachPedRevision(parsePedDetail(raw,entry,r),r);}
 return parsePedDetail(raw,entry);
}
export async function readR25PedRevision(viewer:R25Viewer,entry:PedEntry,current:PedDetail,revision:number,signal:AbortSignal){
 const role=requirePedEntry(viewer,entry),token=await session(viewer,role,signal);
 if(!current.revision||!Number.isInteger(revision)||revision<1||revision>=current.revision.documentRevision)throw Error("PED_INVALID");
 const fresh=await readPed(token,entry,signal);
 if(!samePedDetail(current,fresh))throw Error("CONTROLS_CHANGED");
 const result=await readRevision(token,entry,revision,signal),r=fresh.revision;
 if(!r||result.caseId!==r.caseId||result.caseVersion!==r.caseVersion||result.documentRevision!==r.documentRevision||result.submittedDigest!==r.submittedDigest||result.liveDigest!==r.liveDigest||JSON.stringify(result.events)!==JSON.stringify(r.events)||JSON.stringify(result.revisions)!==JSON.stringify(r.revisions)||JSON.stringify(result.reopening?.history)!==JSON.stringify(r.reopening?.history)||result.reopening?.state!==r.reopening?.state||result.reopening?.bindingId!==r.reopening?.bindingId||result.reopening?.abandonedEventId!==r.reopening?.abandonedEventId||result.reopening?.withdrawnEventId!==r.reopening?.withdrawnEventId)throw Error("CONTROLS_CHANGED");
 await verify(viewer,role,token,signal);return result;
}
const requirePedEntry=(viewer:R25Viewer,entry:PedEntry)=>{const role=pedRole(viewer);if(entry.actorRole!==(role==="teacher"?"teacher":"approver"))throw Error("PED_INVALID");return role;};
export async function readR25PedDetail(viewer:R25Viewer,entry:PedEntry,signal:AbortSignal){
 const role=requirePedEntry(viewer,entry),token=await session(viewer,role,signal);
 const result=await readPed(token,entry,signal);await verify(viewer,role,token,signal);return result;
}
const readAppreciation=(token:string,entry:PedEntry,subjectId:string|null,before:string|null,signal:AbortSignal)=>pedagogicalRpc(token,"appreciation_read",{p_school:entry.schoolId,p_scope:entry.scopeId,p_subject:subjectId,p_before:before},signal).then(v=>parsePedAppreciationPage(v,entry.schoolId,entry.scopeId,subjectId,before));
export async function readR25PedAppreciation(viewer:R25Viewer,entry:PedEntry,detail:PedDetail,subjectId:string|null,before:string|null,signal:AbortSignal){
 const role=requirePedEntry(viewer,entry);
 if(role!=="teacher"||detail.actorRole!=="teacher"||detail.schoolId!==entry.schoolId||detail.scopeId!==entry.scopeId||!canPreparePed(detail)||(subjectId!==null&&!detail.subjects.some(s=>s.subjectId===subjectId))||(before!==null&&!isUuid(before)))throw Error("PED_INVALID");
 const token=await session(viewer,role,signal);
 const result=await readAppreciation(token,entry,subjectId,before,signal);
 await verify(viewer,role,token,signal);return result;
}
export async function executeR25PedAction(viewer:R25Viewer,entry:PedEntry,current:PedDetail,action:PedAction,key:string,signal:AbortSignal){
 const role=requirePedEntry(viewer,entry),token=await session(viewer,role,signal);
 const fresh=await readPed(token,entry,signal);
 if(!samePedDetail(current,fresh))throw Error("CONTROLS_CHANGED");
 const command=pedCommand(fresh,action,key);
 if(action.kind==="appreciation"){
  const head=await readAppreciation(token,entry,action.subjectId,null,signal);
  if(!head.canWrite||(head.current?.eventId??null)!==action.expected||(head.current?.body??null)!==action.previousBody)throw Error("CONTROLS_CHANGED");
 }
 await verify(viewer,role,token,signal);
 parsePedMutation(await pedagogicalRpc(token,command.endpoint,command.body,signal),fresh,action);
 await verify(viewer,role,token,signal);
}
