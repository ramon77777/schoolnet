import {CLAIMS_RELEASED} from "./claimsRelease";
export function paymentsRelease(url:string,claims:boolean,flag:string|undefined){return claims&&url.replace(/\/$/,"")==="https://onqlsvphmrqhelislpry.supabase.co"&&flag==="true";}
export const PAYMENTS_RELEASED=paymentsRelease(String(import.meta.env?.VITE_SUPABASE_URL??""),CLAIMS_RELEASED,import.meta.env?.VITE_SCHOOLNET_S7C_ENABLED);
