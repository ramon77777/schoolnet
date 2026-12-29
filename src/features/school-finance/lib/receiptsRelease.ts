import {PAYMENTS_RELEASED} from "./paymentsRelease";
export function receiptsRelease(url:string,payments:boolean,flag:string|undefined){return payments&&url.replace(/\/$/,"")==="https://onqlsvphmrqhelislpry.supabase.co"&&flag==="true";}
export const RECEIPTS_RELEASED=receiptsRelease(String(import.meta.env?.VITE_SUPABASE_URL??""),PAYMENTS_RELEASED,import.meta.env?.VITE_SCHOOLNET_S7D_ENABLED);
