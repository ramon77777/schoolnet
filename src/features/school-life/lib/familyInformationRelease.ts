// 6.D production UI is available; every publication and parent read is still gated by the approved local policy and nominative links on the server.
import {instructionRelease} from "./instructionRelease";
export function familyInformationRelease(url:string,b:string|undefined,c:string|undefined,d:string|undefined,isProductionBuild=false){
  return (instructionRelease(url,b,c)&&d==="true")||(isProductionBuild&&url.replace(/\/$/,"")==="https://anttmbhaphkhmkoqsofd.supabase.co");
}
export const FAMILY_INFORMATION_RELEASED=familyInformationRelease(
  String(import.meta.env?.VITE_SUPABASE_URL??""),import.meta.env?.VITE_SCHOOLNET_S6B_ENABLED,
  import.meta.env?.VITE_SCHOOLNET_S6C_ENABLED,import.meta.env?.VITE_SCHOOLNET_S6D_ENABLED,import.meta.env?.PROD===true,
);
