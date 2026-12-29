// 6.C — controlled production release. Decisions remain disabled without an approved server-side catalogue.
const S6C_PRODUCTION_RELEASED = true;
export function instructionRelease(url: string, incidentFlag: string | undefined, flag: string | undefined, isProductionBuild = false) {
  const project = url.replace(/\/$/, "");
  return (project === "https://onqlsvphmrqhelislpry.supabase.co" && incidentFlag === "true" && flag === "true") ||
    (S6C_PRODUCTION_RELEASED && isProductionBuild && project === "https://anttmbhaphkhmkoqsofd.supabase.co");
}
export const INSTRUCTION_RELEASED = instructionRelease(
  String(import.meta.env?.VITE_SUPABASE_URL ?? ""),
  import.meta.env?.VITE_SCHOOLNET_S6B_ENABLED,
  import.meta.env?.VITE_SCHOOLNET_S6C_ENABLED,
  import.meta.env?.PROD === true,
);
