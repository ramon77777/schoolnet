import { supabase } from "@/lib/supabaseClient";
import { INCIDENTS_RELEASED } from "../lib/incidentsRelease";
import type { RosterEntry } from "./observationsApi";
import { assertEvidenceFile, encodeEvidence, EVIDENCE_BUCKET, isEvidencePath, type EvidenceMime } from "../lib/incidentEvidence";

export type { RosterEntry };
export type IncidentState = "draft" | "submitted" | "returned" | "taken_in_charge";
export type IncidentSeverity = "low" | "moderate" | "high";
export type IncidentAction = "create" | "edit" | "submit" | "return" | "take_charge";
export type Incident = {
  id: string; student_assignment_id: string; school_id: string; class_id: string;
  student_id: string; student_name: string; school_name: string; class_name: string;
  year_name: string; year_current: boolean; occurred_on: string; body: string;
  state: IncidentState; row_version: number; review_reason: string | null;
  created_at: string; updated_at: string; author_name: string;
  severity: IncidentSeverity | null; responsible_name: string | null; taken_at: string | null;
};
export type IncidentEvent = {
  version: number; action: IncidentAction; state: IncidentState;
  at: string; reason: string | null;
};
type Content = { occurred_on: string; body: string };
export type IncidentCommand =
  | ({ action: "create"; id: string; assignment_id: string } & Content)
  | ({ action: "edit"; id: string; version: number } & Content)
  | { action: "submit"; id: string; version: number }
  | { action: "take_charge"; id: string; version: number; severity: IncidentSeverity }
  | { action: "return"; id: string; version: number; reason: string };
export type IncidentEvidence = {
  id: string; label: string; mime: EvidenceMime; byte_size: number;
  state: "ready" | "withdrawn"; path: string | null;
  ready_at: string; withdrawn_at: string | null;
};
type IncidentResult = { id: string; state: IncidentState; row_version: number; replayed: boolean };
type EvidenceResult = { id: string; state: "ready" | "withdrawn"; replayed: boolean };
function checkRelease() {
  if (!INCIDENTS_RELEASED) throw new Error("Module indisponible dans cet environnement.");
}
async function rpc<T>(name: string, args: Record<string, unknown>): Promise<T> {
  checkRelease();
  const { data, error } = await supabase.rpc(name, args);
  if (error) throw error;
  if (data === null || data === undefined) throw new Error("Réponse du serveur indisponible.");
  return data as T;
}
export const listIncidents = (offset = 0, limit = 50) =>
  rpc<Incident[]>("schoolnet_s6b_list", { p_class_id: null, p_limit: limit, p_offset: offset });
export const getIncidentRoster = (offset = 0, limit = 100) =>
  rpc<RosterEntry[]>("schoolnet_s6a_roster", { p_class_id: null, p_limit: limit, p_offset: offset });
export const getIncidentHistory = (id: string) =>
  rpc<IncidentEvent[]>("schoolnet_s6b_history", { p_id: id });
export function applyIncidentCommand(command: IncidentCommand) {
  const args: Record<string, unknown> = { p_action: command.action, p_id: command.id };
  if (command.action === "create") args.p_assignment_id = command.assignment_id;
  else args.p_expected_version = command.version;
  if (command.action === "create" || command.action === "edit") {
    args.p_occurred_on = command.occurred_on;
    args.p_body = command.body.trim();
  }
  if (command.action === "return") args.p_reason = command.reason.trim();
  if (command.action === "take_charge") args.p_severity = command.severity;
  return rpc<IncidentResult>("schoolnet_s6b_command", args);
}
export const listIncidentEvidence = (incidentId: string) =>
  rpc<IncidentEvidence[]>("schoolnet_s6b_evidence_list", { p_incident_id: incidentId });
export const withdrawIncidentEvidence = (incidentId: string, evidenceId: string) =>
  rpc<EvidenceResult>("schoolnet_s6b_evidence_withdraw", { p_incident_id: incidentId, p_evidence_id: evidenceId });
export async function uploadIncidentEvidence(incidentId: string, operationId: string, file: File) {
  checkRelease();
  assertEvidenceFile(file);
  const content_base64 = await encodeEvidence(file);
  // Only the JWT-verified incident gateway; no Storage API, no direct public URL.
  const { data, error } = await supabase.functions.invoke<EvidenceResult>("schoolnet-incident-file?op=upload", {
    method: "POST", body: { incident_id: incidentId, operation_id: operationId, label: file.name.trim(), mime: file.type, content_base64 },
  });
  if (error) throw error;
  if (!data || data.state !== "ready" || typeof data.id !== "string" || typeof data.replayed !== "boolean") throw new Error("Dépôt non confirmé.");
  return data;
}
export async function downloadIncidentEvidence(evidence: IncidentEvidence) {
  checkRelease();
  if (evidence.state !== "ready" || !isEvidencePath(evidence.id, evidence.path)) throw new Error("Pièce indisponible.");
  const { data, error } = await supabase.functions.invoke<Blob>("schoolnet-incident-file", {
    method: "POST", body: { bucket: EVIDENCE_BUCKET, path: evidence.path },
  });
  if (error) throw error;
  if (!(data instanceof Blob) || data.size !== evidence.byte_size) throw new Error("Pièce indisponible.");
  return data;
}
function codeOf(error: unknown) {
  return typeof error === "object" && error !== null && "code" in error ? String(error.code) : "";
}
function statusOf(error: unknown) {
  if (typeof error !== "object" || error === null || !("context" in error)) return 0;
  const context = error.context;
  return context instanceof Response ? context.status : 0;
}
export function accessDenied(error: unknown) {
  return ["42501", "PGRST301", "PGRST303"].includes(codeOf(error)) || [401, 403].includes(statusOf(error));
}
export function incidentError(error: unknown) {
  if (accessDenied(error)) return "Accès refusé ou habilitation expirée. Actualisez votre espace.";
  if (["PT409", "40001"].includes(codeOf(error)) || statusOf(error) === 409) return "Le dossier ou la pièce a changé, la réservation a expiré ou la limite est atteinte. Actualisez avant de poursuivre.";
  if (codeOf(error) === "22023" || [400, 413, 415].includes(statusOf(error))) return "Action ou fichier non valide. Vérifiez les champs, le format et la taille.";
  return "Le serveur n’a pas confirmé l’opération. Actualisez avant de recommencer.";
}
