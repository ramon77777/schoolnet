import {supabase} from "@/lib/supabaseClient";
import {isHostedPilot} from "./pedagogicalBulletinPilotApi";
import {isUuid,type DraftScope} from "./pedagogicalBulletinDraftModel";
import {isHostedCouncilRead,isCouncilDecision,type HostedCouncilRead,type CouncilAction,type CouncilDecision} from "./hostedCouncilModel";
function args(scope:DraftScope,studentId:string){
 if(!isHostedPilot(scope,studentId))throw Error("Périmètre pilote indisponible.");
 return {p_school_id:scope.schoolId,p_period_id:scope.periodId,p_class_id:scope.classId,p_student_id:studentId};
}
export async function readHostedCouncil(scope:DraftScope,studentId:string):Promise<HostedCouncilRead>{
 const {data,error}=await supabase.rpc("schoolnet_bulletin_v2_pilot_council",args(scope,studentId));
 if(error)throw error;
 if(!isHostedCouncilRead(data,scope,studentId))throw Error("Relevé non conforme.");
 return data;
}
export async function actHostedCouncil(scope:DraftScope,studentId:string,view:HostedCouncilRead,action:CouncilAction,decision:CouncilDecision|null,reason:string|null){
 if(!isHostedCouncilRead(view,scope,studentId))throw Error("Relevé non conforme.");
 const allowed={proposed:view.canPropose,confirmed:view.canConfirm,returned:view.canReturn}[action];
 if(!allowed||(action==="proposed"?!isCouncilDecision(decision):decision!==null)
 ||(action==="returned"?typeof reason!=="string"||reason.trim().length<5||reason.trim().length>2000:reason!==null)
 ||action!=="returned"&&!view.expectedDigest)throw Error("Action non autorisée.");
 const {data,error}=await supabase.rpc("schoolnet_bulletin_v2_pilot_council_action_auto",{...args(scope,studentId),p_action:action,p_expected_event_id:view.eventId,
 p_expected_digest:action==="returned"?null:view.expectedDigest,p_decision:decision,p_reason:reason});
 if(error)throw error;
 if(!data||data.action!==action||!isUuid(data.eventId))throw Error("Action non confirmée.");
}
