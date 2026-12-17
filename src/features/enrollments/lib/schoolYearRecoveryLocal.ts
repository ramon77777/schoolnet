import { supabase } from "@/lib/supabaseClient";
import { allowLocalRecovery, createRecoverySubmit, type RecoverySubmit } from "./schoolYearRecoveryTransport";

export function localRecoverySubmit(): RecoverySubmit | undefined {
  const allowed = () => typeof window !== "undefined" && allowLocalRecovery(
    import.meta.env.DEV, window.location.origin,
    import.meta.env.VITE_SUPABASE_URL, import.meta.env.VITE_SCHOOLNET_LOT5D_RECOVERY_TEST,
  );
  if (!allowed()) return undefined;
  return createRecoverySubmit(async () => {
    const { data, error } = await supabase.auth.getSession();
    return error ? undefined : data.session?.access_token;
  }, allowed);
}
