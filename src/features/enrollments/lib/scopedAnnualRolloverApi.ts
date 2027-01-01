// Minimal central read. The existing school RLS remains authoritative.
import { supabase } from "@/lib/supabaseClient";
import { countedRows } from "./schoolYearRecovery";
export type AnnualSchoolLabel={id:string;name:string;status:string};
export async function readAnnualSchoolLabels():Promise<AnnualSchoolLabel[]> {
  const response=await supabase.from("schoolnet_schools").select("id,name,status",{count:"exact"});
  return countedRows<AnnualSchoolLabel>(response);
}
