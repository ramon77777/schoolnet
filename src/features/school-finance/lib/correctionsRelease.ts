import {FINANCIAL_CONTROL_RELEASED} from "./financialControlRelease";
export function correctionsRelease(url:string,control:boolean,flag:string|undefined){return control&&url.replace(/\/$/,"")==="https://onqlsvphmrqhelislpry.supabase.co"&&flag==="true";}
export const CORRECTIONS_RELEASED=correctionsRelease(String(import.meta.env?.VITE_SUPABASE_URL??""),FINANCIAL_CONTROL_RELEASED,import.meta.env?.VITE_SCHOOLNET_S7F_ENABLED);
