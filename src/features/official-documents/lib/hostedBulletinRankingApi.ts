import {supabase} from "@/lib/supabaseClient";
import {isHostedPilot} from "./pedagogicalBulletinPilotApi";
import {type DraftScope} from "./pedagogicalBulletinDraftModel";
import {isHostedBulletinRanking,type HostedBulletinRanking} from "./hostedBulletinRankingModel";
export async function readHostedRanking(scope:DraftScope,studentId:string,subjectIds:readonly string[]):Promise<HostedBulletinRanking>{
 if(!isHostedPilot(scope,studentId))throw Error("Périmètre pilote indisponible.");
 const {data,error}=await supabase.rpc("schoolnet_bulletin_v2_pilot_ranking",{p_school_id:scope.schoolId,p_period_id:scope.periodId,p_class_id:scope.classId,p_student_id:studentId});
 if(error)throw error;
 if(!isHostedBulletinRanking(data,scope,studentId,subjectIds))throw Error("Classement non conforme. Actualisez le dossier.");
 return data;
}
