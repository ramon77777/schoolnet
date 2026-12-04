import {supabase} from "@/lib/supabaseClient";
import {isAnnualId,isAnnualPreview,type AnnualScope,type AnnualPreview} from "./schoolOfficialAnnualAverageModel";
export async function readAnnualPreview(scope:AnnualScope):Promise<AnnualPreview>{
 if(!Object.values(scope).every(isAnnualId))throw new Error("Périmètre annuel invalide.");
 const {data,error}=await supabase.rpc("schoolnet_school_annual_general_preview",{
  p_school_id:scope.schoolId,p_school_year_id:scope.schoolYearId,p_class_id:scope.classId});
 if(error)throw error;
 if(!isAnnualPreview(data,scope))throw new Error("Réponse annuelle non conforme.");
 return data;
}
