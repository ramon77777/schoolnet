import {supabase} from "@/lib/supabaseClient";
import {isHostedPilot} from "./pedagogicalBulletinPilotApi";
import {isUuid,type DraftScope} from "./pedagogicalBulletinDraftModel";
import {isHostedSubjectVisas,type HostedSubjectVisas,type SubjectVisaRow} from "./hostedSubjectVisaModel";
function args(scope:DraftScope,studentId:string,subjectId:string|null){
 if(!isHostedPilot(scope,studentId)||subjectId!==null&&!isUuid(subjectId))throw Error("Périmètre pilote indisponible.");
 return {p_school_id:scope.schoolId,p_period_id:scope.periodId,p_class_id:scope.classId,p_student_id:studentId,p_subject_id:subjectId};
}
export async function readHostedSubjectVisas(scope:DraftScope,studentId:string,subjectId:string|null):Promise<HostedSubjectVisas>{
 const {data,error}=await supabase.rpc("schoolnet_bulletin_v2_pilot_subject_visas",args(scope,studentId,subjectId));
 if(error)throw error;
 if(!isHostedSubjectVisas(data,scope,studentId,subjectId))throw Error("Registre des visas non conforme.");
 return data;
}
export async function actHostedSubjectVisa(scope:DraftScope,studentId:string,subjectId:string,row:SubjectVisaRow,action:"signed"|"revoked"){
 if(row.subjectId!==subjectId||!row.expectedDigest||!/^[0-9a-f]{64}$/.test(row.expectedDigest)||action==="signed"&&!row.canSign||action==="revoked"&&!row.canRevoke)throw Error("Visa non autorisé.");
 const {data,error}=await supabase.rpc("schoolnet_bulletin_v2_pilot_subject_visa_action",{...args(scope,studentId,subjectId),p_action:action,p_expected_digest:row.expectedDigest,p_expected_event_id:row.lastEventId});
 if(error)throw error;
 if(!data||data.action!==action||!isUuid(data.eventId))throw Error("Visa non confirmé.");
}
