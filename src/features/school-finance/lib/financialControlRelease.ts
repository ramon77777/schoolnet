import {RECEIPTS_RELEASED} from "./receiptsRelease";
export function financialControlRelease(url:string,receipts:boolean,flag:string|undefined){return receipts&&url.replace(/\/$/,"")==="https://onqlsvphmrqhelislpry.supabase.co"&&flag==="true";}
export const FINANCIAL_CONTROL_RELEASED=financialControlRelease(String(import.meta.env?.VITE_SUPABASE_URL??""),RECEIPTS_RELEASED,import.meta.env?.VITE_SCHOOLNET_S7E_ENABLED);
