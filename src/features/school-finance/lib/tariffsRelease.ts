// 7.A candidate: exact sandbox only; no production activation.
export function tariffsRelease(url:string,flag:string|undefined) {
  return url.replace(/\/$/,"")==="https://onqlsvphmrqhelislpry.supabase.co"&&flag==="true";
}
export const TARIFFS_RELEASED=tariffsRelease(String(import.meta.env?.VITE_SUPABASE_URL??""),import.meta.env?.VITE_SCHOOLNET_S7A_ENABLED);
