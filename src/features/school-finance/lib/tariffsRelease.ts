// Production requires an explicit pilot flag; RPC scope remains independently gated.
export function tariffsRelease(url:string,flag:string|undefined,pilotFlag?:string) {
  return (url.replace(/\/$/,"")==="https://onqlsvphmrqhelislpry.supabase.co"||(url.replace(/\/$/,"")==="https://anttmbhaphkhmkoqsofd.supabase.co"&&pilotFlag==="true"))&&flag==="true";
}
export const TARIFFS_RELEASED=tariffsRelease(String(import.meta.env?.VITE_SUPABASE_URL??""),import.meta.env?.VITE_SCHOOLNET_S7A_ENABLED,import.meta.env?.VITE_SCHOOLNET_S7_PILOT_ENABLED);
