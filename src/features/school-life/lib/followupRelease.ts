// 6.E can track administrative reminders in production without opening 6.D communication.
import {familyInformationRelease} from "./familyInformationRelease";
export function followupRelease(url:string,b:string|undefined,c:string|undefined,d:string|undefined,e:string|undefined,isProductionBuild=false){
 const sandbox=familyInformationRelease(url,b,c,d)&&e==="true";
 const production=isProductionBuild&&url.replace(/\/$/,"")==="https://anttmbhaphkhmkoqsofd.supabase.co";
 return sandbox||production;
}
export const FOLLOWUP_RELEASED=followupRelease(
 String(import.meta.env?.VITE_SUPABASE_URL??""),import.meta.env?.VITE_SCHOOLNET_S6B_ENABLED,import.meta.env?.VITE_SCHOOLNET_S6C_ENABLED,
 import.meta.env?.VITE_SCHOOLNET_S6D_ENABLED,import.meta.env?.VITE_SCHOOLNET_S6E_ENABLED,import.meta.env?.PROD===true,
);
