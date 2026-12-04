import {supabase} from "@/lib/supabaseClient";
import {isS4D3LLocalLab} from "./schoolBulletinLocalLabGuard";
import {isUuid,validDraftScope,type DraftScope} from "./pedagogicalBulletinDraftModel";
import {isPedagogicalCaseRead,isPedagogicalTransition,isVisaControls,isEmissionControls,type EmissionControls,type VisaControls,type PedagogicalCaseRead,type PedagogicalCase,type PedagogicalDecision} from "./pedagogicalBulletinLabModel";
export function isPedagogicalLab():boolean{
 return typeof window!=="undefined"&&import.meta.env.VITE_SCHOOLNET_S4G4B_LAB==="1"
 &&isS4D3LLocalLab({dev:import.meta.env.DEV,explicitLabOptIn:import.meta.env.VITE_SCHOOLNET_S4D3L_LAB,
 locationHostname:window.location.hostname,supabaseUrl:String(import.meta.env.VITE_SUPABASE_URL??"")})
 &&new URLSearchParams(window.location.search).get("schoolnet_s4g4b_lab")==="1";
}
function scopeArgs(s:DraftScope,student:string){
 if(!isPedagogicalLab()||!validDraftScope(s)||!isUuid(student))throw new Error("Laboratoire désactivé.");
 return {p_school_id:s.schoolId,p_period_id:s.periodId,p_class_id:s.classId,p_student_id:student};
}
export async function readPedagogicalLabCase(s:DraftScope,student:string):Promise<PedagogicalCaseRead>{
 const {data,error}=await supabase.rpc("schoolnet_bulletin_v2_prototype_pedagogical_case",scopeArgs(s,student));
 if(error)throw error;
 if(!isPedagogicalCaseRead(data,s,student))throw new Error("Dossier hors périmètre.");
 return data;
}
export async function actPedagogicalLab(s:DraftScope,student:string,row:PedagogicalCase|null,action:"submit"|"resubmit"|PedagogicalDecision,reason:string|null,key:string){
 const args=scopeArgs(s,student);
 if(!isUuid(key))throw new Error("Clé invalide.");
 if(action==="submit"){
  if(row)throw new Error("Dossier existant.");
  const {data,error}=await supabase.rpc("schoolnet_bulletin_v2_prototype_principal_submit",{...args,p_idempotency_key:key});
  if(error)throw error;if(!isPedagogicalTransition(data))throw new Error("Soumission non confirmée.");
 }else{
  if(!row||!isUuid(row.caseId)||!Number.isSafeInteger(row.version))throw new Error("Version invalide.");
  const params={p_case_id:row.caseId,p_expected_version:row.version,p_idempotency_key:key};
  const result=action==="resubmit"?await supabase.rpc("schoolnet_bulletin_v2_prototype_principal_resubmit",params)
   :await supabase.rpc("schoolnet_bulletin_v2_prototype_pedagogical_decide",{...params,p_action:action,p_reason:reason});
  if(result.error)throw result.error;
  if(!isPedagogicalTransition(result.data)||result.data.caseId!==row.caseId)throw new Error("Décision non confirmée.");
 }
}
export function pedagogicalLabError(cause:unknown){
 const e=(cause??{}) as {code?:string;message?:string};
 if(e.code==="PT422")return "Aucune nouvelle donnée à soumettre. Corrigez le dossier avant de réessayer.";
 if(e.code==="PT409"||e.code==="40001"||e.code==="23505")return "Le dossier a changé. Actualisez sa version.";
 if(e.message==="S4G4B2_OBSOLETE_SOURCE"||e.message==="S4G5A_OBSOLETE_SOURCE")return "Les sources du bulletin ont changé. Demandez une correction plutôt qu'une approbation.";
 if(e.code==="42501")return "Action refusée : vérifiez les résultats, les appréciations, le mandat et l'état du dossier.";
 return "Opération non confirmée. Actualisez le dossier avant de recommencer.";
}

export async function readVisaControls(s:DraftScope,student:string,row:PedagogicalCase):Promise<VisaControls>{
 scopeArgs(s,student);
 if(!isUuid(row.caseId))throw new Error("Dossier invalide.");
 const {data,error}=await supabase.rpc("schoolnet_bulletin_v2_prototype_visa_controls",{p_case_id:row.caseId});
 if(error)throw error;
 if(!isVisaControls(data,row))throw new Error("Le dossier a changé. Actualisez.");
 return data;
}
export async function authorizeVisa(s:DraftScope,student:string,row:PedagogicalCase,visa:VisaControls,key:string){
 scopeArgs(s,student);
 if(!isVisaControls(visa,row)||!visa.canAuthorize||!visa.pdf||!isUuid(key))throw new Error("Visa non autorisé.");
 const {data,error}=await supabase.rpc("schoolnet_bulletin_v2_prototype_authorize_visa",{p_case_id:row.caseId,p_expected_version:row.version,p_pdf_sha256:visa.pdf.sha256,p_idempotency_key:key});
 if(error)throw error;
 if(!isPedagogicalTransition(data)||data.caseId!==row.caseId||data.state!=="authorized_for_publication")throw new Error("Visa non confirmé.");
}

export async function readEmissionControls(s:DraftScope,student:string,row:PedagogicalCase):Promise<EmissionControls>{
 scopeArgs(s,student);
 if(!isUuid(row.caseId))throw new Error("Dossier invalide.");
 const {data,error}=await supabase.rpc("schoolnet_bulletin_v2_prototype_emission_controls",{p_case_id:row.caseId});
 if(error)throw error;
 if(!isEmissionControls(data,row))throw new Error("Dossier modifié.");
 return data;
}
const privateGateway="http://127.0.0.1:55977/v8/s4g5/";
async function localAdminToken(viewerId:string){
 if(!isPedagogicalLab()||!isUuid(viewerId))throw new Error("Laboratoire désactivé.");
 const {data:u,error:ue}=await supabase.auth.getUser();
 const {data:s,error:se}=await supabase.auth.getSession();
 if(ue||se||u.user?.id!==viewerId||s.session?.user.id!==viewerId||!s.session.access_token)throw new Error("Session modifiée.");
 return s.session.access_token;
}
export async function executeEmission(s:DraftScope,student:string,row:PedagogicalCase,controls:EmissionControls,viewerId:string,action:"prepare"|"preview"|"publish"|"withdraw",reason:string,key:string):Promise<Blob|null>{
 scopeArgs(s,student);
 if(!isUuid(row.caseId)||!isUuid(key)||!isEmissionControls(controls,row))throw new Error("Version invalide.");
 const permitted={prepare:controls.canPrepare,preview:controls.canPreview,publish:controls.canPublish,withdraw:controls.canWithdraw}[action];
 if(!permitted)throw new Error("Action non autorisée.");
 const token=await localAdminToken(viewerId);
 if(action==="withdraw"){
  if(reason.trim().length<5||reason.trim().length>2000)throw new Error("Motif obligatoire.");
  const {data,error}=await supabase.rpc("schoolnet_v8_s4d7_publication_transition",{p_case_id:row.caseId,p_action:"publication_revoked",p_expected_version:row.version,p_idempotency_key:key,p_reason:reason.trim()});
  if(error)throw error;
  if(!isPedagogicalTransition(data)||data.caseId!==row.caseId||data.state!=="withdrawn"||data.version!==row.version+1)throw new Error("Retrait non confirmé.");
  return null;
 }
 const pdf=controls.pdf;
 if(action!=="prepare"&&!pdf)throw new Error("PDF absent.");
 const route=action+"/"+row.caseId+"/"+row.version+(action==="prepare"?"":"/"+pdf!.sha256)+(action==="publish"?"/"+key:"");
 const response=await fetch(privateGateway+route,{method:action==="preview"?"GET":"POST",headers:{Authorization:"Bearer "+token},credentials:"omit",cache:"no-store",signal:AbortSignal.timeout(action==="prepare"?150000:30000)});
 if(!response.ok)throw new Error("Action refusée ou passerelle locale indisponible.");
 if(action==="preview"){
  if(!response.headers.get("content-type")?.includes("application/pdf"))throw new Error("Format invalide.");
  const bytes=await response.arrayBuffer();
  if(bytes.byteLength!==pdf!.bytes||bytes.byteLength>1048576||new TextDecoder().decode(bytes.slice(0,5))!=="%PDF-")throw new Error("PDF non conforme.");
  const digest=Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",bytes))).map(b=>b.toString(16).padStart(2,"0")).join("");
  if(digest!==pdf!.sha256)throw new Error("Empreinte non conforme.");
  await localAdminToken(viewerId);
  return new Blob([bytes],{type:"application/pdf"});
 }
 const result:unknown=await response.json();
 if(action==="prepare"){
  const v=result as {caseId?:string;version?:number;pdfPrepared?:boolean}|null;
  if(!v||v.caseId!==row.caseId||v.version!==row.version||v.pdfPrepared!==true)throw new Error("PDF non confirmé.");
 }else if(!isPedagogicalTransition(result)||result.caseId!==row.caseId||result.state!=="published"||result.version!==row.version+1)throw new Error("Publication non confirmée.");
 return null;
}
