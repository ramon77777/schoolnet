import { supabase } from "@/lib/supabaseClient";
import { isSchoolAttendanceOverview,
  type SchoolAttendanceOverview } from "./schoolAttendanceOverviewModel";

export function schoolAttendanceRpcPending(cause:unknown):boolean {
 const e=cause as {code?:string;message?:string}|null;
 const m=(e?.message||"").toLowerCase();
 return e?.code==="PGRST202"||
  (m.includes("schoolnet_school_attendance_overview")&&
   (m.includes("schema cache")||m.includes("could not find")));
}

/** A school admin must never query V1 attendance_records directly:
 * existing RLS restricts this read to assigned teachers, students and parents.
 * Only the new aggregate RPC may be used for S4-D.1.
 */
export async function getSchoolAttendanceOverview(
 schoolId:string,
):Promise<SchoolAttendanceOverview>{
 if(!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(schoolId))
  throw new Error("Identifiant d'établissement invalide.");
 const {data,error}=await supabase.rpc("schoolnet_school_attendance_overview",
  {p_school_id:schoolId});
 if(error)throw error;
 if(!isSchoolAttendanceOverview(data,schoolId))
  throw new Error("Synthèse des présences non conforme ou hors établissement.");
 return data;
}
