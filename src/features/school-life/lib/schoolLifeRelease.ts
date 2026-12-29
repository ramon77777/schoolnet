// 6.A.5: release only on the intended production project; keep the sandbox opt-in.
const S6A_PRODUCTION_RELEASED = true;
const projectUrl = String(import.meta.env.VITE_SUPABASE_URL ?? "").replace(/\/$/, "");
export const SCHOOL_LIFE_RELEASED =
  (projectUrl === "https://onqlsvphmrqhelislpry.supabase.co" &&
    import.meta.env.VITE_SCHOOLNET_S6A_ENABLED === "true") ||
  (S6A_PRODUCTION_RELEASED && import.meta.env.PROD &&
    projectUrl === "https://anttmbhaphkhmkoqsofd.supabase.co");
