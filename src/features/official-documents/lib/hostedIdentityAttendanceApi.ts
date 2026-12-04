import {supabase} from "@/lib/supabaseClient";
import {isHostedPilot} from "./pedagogicalBulletinPilotApi";
import {type DraftScope} from "./pedagogicalBulletinDraftModel";
import {isHostedIdentityAttendance,type HostedIdentityAttendance} from "./hostedIdentityAttendanceModel";
export async function readHostedIdentityAttendance(scope:DraftScope,studentId:string):Promise<HostedIdentityAttendance>{
 if(!isHostedPilot(scope,studentId))throw Error("Périmètre pilote indisponible.");
 const {data,error}=await supabase.rpc("schoolnet_bulletin_v2_pilot_identity_attendance",{p_school_id:scope.schoolId,p_period_id:scope.periodId,p_class_id:scope.classId,p_student_id:studentId});
 if(error)throw error;
 if(!isHostedIdentityAttendance(data,scope,studentId))throw Error("Projection non conforme.");
 return data;
}
