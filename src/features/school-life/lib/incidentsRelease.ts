// 6.B.4 — release only on the intended production build; sandbox remains opt-in.
const S6B_PRODUCTION_RELEASED = true;
export function incidentRelease(projectUrl: string, enabled: string | undefined, isProductionBuild = false) {
  const url = projectUrl.replace(/\/$/, "");
  return (url === "https://onqlsvphmrqhelislpry.supabase.co" && enabled === "true") ||
    (S6B_PRODUCTION_RELEASED && isProductionBuild && url === "https://anttmbhaphkhmkoqsofd.supabase.co");
}
export const INCIDENTS_RELEASED = incidentRelease(
  String(import.meta.env?.VITE_SUPABASE_URL ?? ""), import.meta.env?.VITE_SCHOOLNET_S6B_ENABLED,
  import.meta.env?.PROD === true,
);
