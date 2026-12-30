import {CLAIMS_RELEASED} from "./claimsRelease";
export function paymentsRelease(url:string,claims:boolean,flag:string|undefined,pilotFlag?:string){return claims&&(url.replace(/\/$/,"")==="https://onqlsvphmrqhelislpry.supabase.co"||(url.replace(/\/$/,"")==="https://anttmbhaphkhmkoqsofd.supabase.co"&&pilotFlag==="true"))&&flag==="true";}
export const PAYMENTS_RELEASED=paymentsRelease(String(import.meta.env?.VITE_SUPABASE_URL??""),CLAIMS_RELEASED,import.meta.env?.VITE_SCHOOLNET_S7C_ENABLED,import.meta.env?.VITE_SCHOOLNET_S7_PILOT_ENABLED);
