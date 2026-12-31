import {financeReleased,financeRpc} from "../lib/financeMode";
import {supabase} from "@/lib/supabaseClient";
import {FINANCIAL_CONTROL_RELEASED} from "../lib/financialControlRelease";
import {isDashboard,PAGE_SIZE,type Dashboard,type Filter} from "../lib/financialControlModel";
import type {ClaimScope} from "./claimsApi";
import {tariffError} from "./tariffsApi";
export async function financialDashboard(s:ClaimScope,f:Filter):Promise<Dashboard>{
 if(!financeReleased(s.mode,FINANCIAL_CONTROL_RELEASED))throw new Error("Module indisponible.");
 const {data,error}=await supabase.rpc(financeRpc("schoolnet_s7e_dashboard",s.mode),{p_school:s.school,p_year:s.year,p_status:f.status,p_search:f.search,p_limit:PAGE_SIZE,p_offset:f.offset});
 if(error)throw error;if(!isDashboard(data,s,f))throw new Error("Suivi non confirmé.");return data;
}
export function financialError(e:unknown){if(e&&typeof e==="object"&&"code" in e&&e.code==="PT409")return "Incohérence financière : suivi indisponible. Aucune donnée n’a été modifiée.";return tariffError(e);}
