import {supabase} from "@/lib/supabaseClient";
import {isHostedPilot} from "./pedagogicalBulletinPilotApi";
import {type DraftScope,isUuid} from "./pedagogicalBulletinDraftModel";
import {type PedagogicalCase,isPedagogicalTransition} from "./pedagogicalBulletinLabModel";
import {isProfessionalReadiness,type ProfessionalReadiness} from "./hostedProfessionalModel";
export async function readHostedProfessional(scope:DraftScope,studentId:string,row:PedagogicalCase):Promise<ProfessionalReadiness>{
 if(!isHostedPilot(scope,studentId))throw Error("Périmètre pilote indisponible.");
 const {data,error}=await supabase.rpc("schoolnet_bulletin_v2_pilot_professional_readiness",{p_school_id:scope.schoolId,p_period_id:scope.periodId,p_class_id:scope.classId,p_student_id:studentId});
 if(error)throw error;
 if(!isProfessionalReadiness(data,scope,studentId,row))throw Error("Révision professionnelle non conforme.");
 return data;
}
export async function submitHostedProfessional(scope:DraftScope,studentId:string,row:PedagogicalCase,current:ProfessionalReadiness,ackUnknown:boolean,key:string){
 if(!isHostedPilot(scope,studentId)||!isProfessionalReadiness(current,scope,studentId,row)||!current.canSubmit||!current.digest||!isUuid(key)||ackUnknown!==(current.attendanceState==="no_sessions"))throw Error("Soumission non autorisée.");
 const {data,error}=await supabase.rpc("schoolnet_bulletin_v2_pilot_professional_resubmit",{p_case_id:row.caseId,p_expected_version:row.version,p_idempotency_key:key,p_expected_digest:current.digest,p_ack_unknown:ackUnknown});
 if(error)throw error;
 if(!isPedagogicalTransition(data)||data.caseId!==row.caseId||data.state!=="submitted"||data.version!==row.version+2)throw Error("Nouvelle révision non confirmée.");
}
