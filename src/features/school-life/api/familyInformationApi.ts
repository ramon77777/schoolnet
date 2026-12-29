import {supabase} from "@/lib/supabaseClient";
import {FAMILY_INFORMATION_RELEASED} from "../lib/familyInformationRelease";

export const FAMILY_EVENT="schoolnet_s6d:published";
export const FAMILY_PATH="/app/parent/school-information";
export type ParentRecipient={parent_id:string;parent_link_id:string;name:string};
export type FamilyNotice={id:string;parent_id:string;name:string;summary:string;state:"published"|"withdrawn";published_at:string;read_at:string|null;withdrawn_at:string|null;withdrawal_reason:string|null;access_active:boolean};
export type StaffInformation={enabled:boolean;decision_version:number|null;parents:ParentRecipient[];notices:FamilyNotice[]};
export type ParentNotice={id:string;child_name:string;school_name:string;published_at:string;read_at:string|null};
export type ParentDetail=ParentNotice&{decision_date:string;decision_state:"accepted"|"rejected";summary:string};
function record(v:unknown):v is Record<string,unknown>{return v!==null&&typeof v==="object"&&!Array.isArray(v);}
async function rpc(name:string,args:Record<string,unknown>){
  if(!FAMILY_INFORMATION_RELEASED)throw new Error("Module indisponible.");
  const {data,error}=await supabase.rpc(name,args);
  if(error)throw error;
  return data as unknown;
}
export async function staffInformation(id:string):Promise<StaffInformation>{
 const d=await rpc("schoolnet_s6d_staff_get",{p_incident_id:id});
 if(!record(d)||typeof d.enabled!=="boolean"||!Array.isArray(d.parents)||!Array.isArray(d.notices))throw new Error("Périmètre non confirmé.");
 return d as unknown as StaffInformation;
}
export async function publishInformation(id:string,noticeId:string,version:number,link:string,summary:string){
 const d=await rpc("schoolnet_s6d_publish",{p_incident_id:id,p_notice_id:noticeId,p_decision_version:version,p_parent_link_id:link,p_summary:summary});
 if(!record(d)||d.id!==noticeId||d.state!=="published")throw new Error("Publication non confirmée.");
}
export async function withdrawInformation(id:string,noticeId:string,reason:string){
 const d=await rpc("schoolnet_s6d_withdraw",{p_incident_id:id,p_notice_id:noticeId,p_reason:reason});
 if(!record(d)||d.id!==noticeId||d.state!=="withdrawn")throw new Error("Retrait non confirmé.");
}
export async function parentInformation(offset:number):Promise<ParentNotice[]>{
 const d=await rpc("schoolnet_s6d_parent_list",{p_limit:30,p_offset:offset});
 if(!Array.isArray(d)||d.some(x=>!record(x)||typeof x.id!=="string"||typeof x.child_name!=="string"))throw new Error("Réponse non confirmée.");
 return d as ParentNotice[];
}
export async function openParentInformation(id:string):Promise<ParentDetail>{
 const d=await rpc("schoolnet_s6d_parent_open",{p_notice_id:id});
 if(!record(d)||d.id!==id||typeof d.summary!=="string"||typeof d.read_at!=="string")throw new Error("Information non confirmée.");
 return d as unknown as ParentDetail;
}
