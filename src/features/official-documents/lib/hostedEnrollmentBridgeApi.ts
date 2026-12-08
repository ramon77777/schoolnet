import {supabase} from "@/lib/supabaseClient";
import {isHostedPilot} from "./pedagogicalBulletinPilotApi";
import {type DraftScope} from "./pedagogicalBulletinDraftModel";
import {isEnrollmentRead,validEnrollmentInput,type EnrollmentRead,type AdmissionType} from "./hostedEnrollmentBridgeModel";
async function call(scope:DraftScope,studentId:string,action:"read"|"create",day:string|null,type:AdmissionType|null){
 if(!isHostedPilot(scope,studentId))throw Error("Périmètre pilote indisponible");
 const {data,error}=await supabase.rpc("schoolnet_bulletin_v2_pilot_enrollment",{p_school_id:scope.schoolId,p_period_id:scope.periodId,p_class_id:scope.classId,p_student_id:studentId,p_action:action,p_enrolled_on:day,p_admission_type:type});
 if(error)throw error;
 if(!isEnrollmentRead(data,scope,studentId))throw Error("Registre non conforme");
 return data;
}
export const readEnrollmentBridge=(scope:DraftScope,studentId:string)=>call(scope,studentId,"read",null,null);
export async function createEnrollmentBridge(scope:DraftScope,studentId:string,current:EnrollmentRead,day:string,type:AdmissionType){
 if(!isEnrollmentRead(current,scope,studentId)||!validEnrollmentInput(current,day,type))throw Error("Inscription non autorisée");
 const next=await call(scope,studentId,"create",day,type);
 if(next.state!=="registered"||next.enrolledOn!==day||next.admissionType!==type||!next.enrollmentNumber)throw Error("Inscription à revérifier");
 return next;
}
