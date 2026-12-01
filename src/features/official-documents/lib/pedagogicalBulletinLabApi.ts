import {supabase} from "@/lib/supabaseClient";
import {isS4D3LLocalLab} from "./schoolBulletinLocalLabGuard";
import {isUuid,validDraftScope,type DraftScope} from "./pedagogicalBulletinDraftModel";
import {isPedagogicalCaseRead,isPedagogicalTransition,type PedagogicalCaseRead,type PedagogicalCase,type PedagogicalDecision} from "./pedagogicalBulletinLabModel";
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
 if(e.message==="S4G4B2_OBSOLETE_SOURCE")return "Les sources du bulletin ont changé. Demandez une correction plutôt qu'une approbation.";
 if(e.code==="42501")return "Action refusée : vérifiez les résultats, les appréciations, le mandat et l'état du dossier.";
 return "Opération non confirmée. Actualisez le dossier avant de recommencer.";
}
