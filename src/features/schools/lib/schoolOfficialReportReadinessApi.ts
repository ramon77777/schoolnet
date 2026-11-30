import { supabase } from "@/lib/supabaseClient";
import {
  isOfficialReportReadiness, validOfficialReportScope,
  type OfficialReportReadiness, type OfficialReportScope,
} from "./schoolOfficialReportReadinessModel";

export function isOfficialReportReadinessPending(error: unknown): boolean {
  const e = (error ?? {}) as { code?: unknown; message?: unknown };
  const message = typeof e.message === "string" ? e.message.toLowerCase() : "";
  return e.code === "PGRST202" || e.code === "42883" ||
    (message.includes("schoolnet_school_official_report_readiness") &&
      (message.includes("schema cache") || message.includes("could not find") ||
       message.includes("does not exist")));
}
/**
 * Only an aggregated RPC is allowed. The official C.3-C preview contains
 * names and averages and MUST NOT be sent to this bulletin-readiness UI.
 * V1 report_cards, generate_report_card and publish_admin_report_card stay separate.
 */
export async function readOfficialReportReadiness(
  scope: OfficialReportScope,
): Promise<OfficialReportReadiness> {
  if (!validOfficialReportScope(scope))
    throw new Error("Périmètre scolaire invalide.");
  const { data, error } = await supabase.rpc(
    "schoolnet_school_official_report_readiness", {
      p_school_id: scope.schoolId,
      p_period_id: scope.periodId,
      p_class_id: scope.classId,
    },
  );
  if (error) throw error;
  if (!isOfficialReportReadiness(data, scope))
    throw new Error("Préparation de bulletin non conforme ou hors établissement.");
  return data;
}
