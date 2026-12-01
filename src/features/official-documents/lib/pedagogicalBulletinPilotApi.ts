import {supabase} from "@/lib/supabaseClient";
import {type DraftScope,isUuid} from "./pedagogicalBulletinDraftModel";
import {isPedagogicalCaseRead,isPedagogicalTransition,type PedagogicalCaseRead,type PedagogicalCase,type PedagogicalDecision} from "./pedagogicalBulletinLabModel";

const scopeIds={schoolId:"815e981c-b28a-4007-8f1a-7c5d53b7923e",schoolYearId:"9583e1c8-528e-42f8-ac43-197da5a988d0",classId:"87c9efab-0a3d-4926-b713-cea0e35c0e32",periodId:"1908827c-7349-442c-9ff8-8ff33835636e"};
const pilotStudent="3610b265-040c-48b8-8a52-15da7d2185be";
export function isHostedPilot(s:DraftScope,student:string){
 return import.meta.env.DEV&&typeof window!=="undefined"&&["localhost","127.0.0.1"].includes(window.location.hostname)
 &&String(import.meta.env.VITE_SUPABASE_URL??"").replace(/\/$/,"")==="https://anttmbhaphkhmkoqsofd.supabase.co"
 &&student===pilotStudent&&s.schoolId===scopeIds.schoolId&&s.schoolYearId===scopeIds.schoolYearId&&s.classId===scopeIds.classId&&s.periodId===scopeIds.periodId;
}
function args(s:DraftScope,student:string){
 if(!isHostedPilot(s,student))throw new Error("Périmètre pilote indisponible.");
 return {p_school_id:s.schoolId,p_period_id:s.periodId,p_class_id:s.classId,p_student_id:student};
}
const pilotStates=["submitted","correction_requested","refused","approved"];
export async function readPilotCase(s:DraftScope,student:string):Promise<PedagogicalCaseRead>{
 const {data,error}=await supabase.rpc("schoolnet_bulletin_v2_pilot_pedagogical_case",args(s,student));
 if(error)throw error;
 if(!isPedagogicalCaseRead(data,s,student)||data.case&&!pilotStates.includes(data.case.state))throw new Error("Dossier hors périmètre.");
 return data;
}
export async function activatePilot(s:DraftScope,student:string){
 const {data,error}=await supabase.rpc("schoolnet_bulletin_v2_pilot_activate",args(s,student));
 if(error)throw error;
 if(!data||data.activated!==true||!isUuid(data.mandateId))throw new Error("Activation non confirmée.");
}
export async function actPilot(s:DraftScope,student:string,row:PedagogicalCase|null,action:"submit"|"resubmit"|PedagogicalDecision,reason:string|null,key:string){
 const scope=args(s,student);
 if(!isUuid(key))throw new Error("Clé invalide.");
 if(action==="submit"){
  if(row)throw new Error("Dossier déjà existant.");
  const {data,error}=await supabase.rpc("schoolnet_bulletin_v2_pilot_principal_submit",{...scope,p_idempotency_key:key});
  if(error)throw error;
  if(!isPedagogicalTransition(data)||data.state!=="submitted")throw new Error("Soumission non confirmée.");
 }else{
  if(!row||!isUuid(row.caseId)||!Number.isSafeInteger(row.version)||!pilotStates.includes(row.state))throw new Error("Version invalide.");
  const params={p_case_id:row.caseId,p_expected_version:row.version,p_idempotency_key:key};
  const result=action==="resubmit"?await supabase.rpc("schoolnet_bulletin_v2_pilot_principal_resubmit",params):await supabase.rpc("schoolnet_bulletin_v2_pilot_pedagogical_decide",{...params,p_action:action,p_reason:reason});
  if(result.error)throw result.error;
  if(!isPedagogicalTransition(result.data)||result.data.caseId!==row.caseId||!pilotStates.includes(result.data.state))throw new Error("Action non confirmée.");
 }
}
export function pilotError(cause:unknown){
 const e=(cause??{}) as {code?:string;message?:string};
 if(e.code==="PT422")return "Aucune nouvelle donnée enregistrée à soumettre.";
 if(e.message==="S4G6A_ALREADY_ACTIVATED_OR_MANDATE_EXISTS")return "Le pilote a déjà été activé ou un mandat existe. Actualisez les habilitations.";
 if(e.code==="PT409"||e.code==="23505"||e.code==="40001")return "Le dossier a changé. Actualisez.";
 if(e.message==="S4G4B2_OBSOLETE_SOURCE")return "Les sources ont changé. Demandez une correction.";
 if(e.code==="42501")return "Action refusée : vérifiez les mandats, le périmètre et les appréciations enregistrées.";
 return "Opération non confirmée. Actualisez le dossier.";
}
