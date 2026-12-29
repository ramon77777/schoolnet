import {TARIFFS_RELEASED} from "./tariffsRelease";
export function claimsRelease(url:string,tariffs:boolean,flag:string|undefined){
 return tariffs&&url.replace(/\/$/,"")==="https://onqlsvphmrqhelislpry.supabase.co"&&flag==="true";
}
export const CLAIMS_RELEASED=claimsRelease(String(import.meta.env?.VITE_SUPABASE_URL??""),TARIFFS_RELEASED,import.meta.env?.VITE_SCHOOLNET_S7B_ENABLED);
