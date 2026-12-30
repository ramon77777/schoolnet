import {TARIFFS_RELEASED} from "./tariffsRelease";
export function claimsRelease(url:string,tariffs:boolean,flag:string|undefined,pilotFlag?:string){
 return tariffs&&(url.replace(/\/$/,"")==="https://onqlsvphmrqhelislpry.supabase.co"||(url.replace(/\/$/,"")==="https://anttmbhaphkhmkoqsofd.supabase.co"&&pilotFlag==="true"))&&flag==="true";
}
export const CLAIMS_RELEASED=claimsRelease(String(import.meta.env?.VITE_SUPABASE_URL??""),TARIFFS_RELEASED,import.meta.env?.VITE_SCHOOLNET_S7B_ENABLED,import.meta.env?.VITE_SCHOOLNET_S7_PILOT_ENABLED);
