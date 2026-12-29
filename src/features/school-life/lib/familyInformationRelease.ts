// 6.D is installed technically, but the production interface remains locked pending approved communication rules.
import {instructionRelease} from "./instructionRelease";
export function familyInformationRelease(url:string,b:string|undefined,c:string|undefined,d:string|undefined){
  return instructionRelease(url,b,c)&&d==="true";
}
export const FAMILY_INFORMATION_RELEASED=familyInformationRelease(
  String(import.meta.env?.VITE_SUPABASE_URL??""),import.meta.env?.VITE_SCHOOLNET_S6B_ENABLED,
  import.meta.env?.VITE_SCHOOLNET_S6C_ENABLED,import.meta.env?.VITE_SCHOOLNET_S6D_ENABLED,
);
