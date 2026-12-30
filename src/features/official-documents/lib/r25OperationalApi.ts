import {supabase} from "@/lib/supabaseClient";
import {validDraftScope,isUuid,isRecord} from "./pedagogicalBulletinDraftModel";
import {parseDossier,parseSubject,command,type OperationalRole,type PedagogicalScope,type PedagogicalAction,type Read} from "./r25OperationalModel";
export const operationalR25Enabled=()=>import.meta.env.VITE_R25_OPERATIONAL_ENABLED==="true";
function scopeArgs(s:PedagogicalScope,subjectId:string|null){
 if(!validDraftScope(s)||!isUuid(s.studentId)||(subjectId!==null&&!isUuid(subjectId)))throw Error("R25_SCOPE");
 return {p_school:s.schoolId,p_year:s.schoolYearId,p_class:s.classId,p_period:s.periodId,p_student:s.studentId,p_subject:subjectId};
}
function gate(){if(!operationalR25Enabled())throw Error("R25_DISABLED");}
export async function readOperational(s:PedagogicalScope,role:OperationalRole,actorId:string,subjectId:string|null,signal:AbortSignal):Promise<Read>{
 gate();if(!isUuid(actorId)||(role==="subject")!==(subjectId!==null))throw Error("R25_ACTOR");
 const {data,error}=await supabase.rpc("schoolnet_r25_operational_pedagogy",{...scopeArgs(s,subjectId),p_action:role==="subject"?"read_subject":"read_dossier"}).abortSignal(signal);
 if(error)throw error;
 return subjectId===null?parseDossier(data,s):parseSubject(data,s,subjectId,actorId);
}
export async function executeOperational(s:PedagogicalScope,role:OperationalRole,subjectId:string|null,r:Read,action:PedagogicalAction,body:string,signal:AbortSignal):Promise<void>{
 gate();
 const {data,error}=await supabase.rpc("schoolnet_r25_operational_pedagogy",{...scopeArgs(s,subjectId),...command(role,r,action,body)}).abortSignal(signal);
 if(error)throw error;
 if(!isRecord(data)||!isUuid(data.dossierId)||!isUuid(data.eventId)||data.action!==action)throw Error("R25_RESULT_UNCONFIRMED");
}
export function operationalError(e:unknown):string{
 const x=e as {message?:string;code?:string};
 if(x.code==="40001")return "Les données ont changé. Actualisez le dossier avant toute nouvelle décision.";
 if(x.message?.includes("DOSSIER_ALREADY_EXISTS"))return "Ce bulletin existe dans le circuit historique. Il reste consultable dans son parcours d’origine.";
 if(x.message?.includes("CURRICULUM_NOT_APPROVED"))return "Le programme officiel des matières doit être approuvé pour cette période.";
 if(x.message?.includes("YEAR_NOT_OPEN")||x.code==="PGRST202"||x.message==="R25_DISABLED")return "Le circuit R2.5 n’est pas encore ouvert pour cette année.";
 if(x.message?.includes("TEACHING_ASSIGNMENT_INVALID"))return "Vérifiez les affectations des enseignants pour toutes les matières attendues.";
 if(x.message?.includes("NO_CURRENT_OFFICIAL_ENROLLMENT"))return "L'inscription officielle de l’élève doit être vérifiée.";
 return "Le circuit R2.5 est indisponible pour ce dossier. Vérifiez vos habilitations et le périmètre.";
}
