import { supabase } from "@/lib/supabaseClient";
import { SCHOOL_LIFE_RELEASED } from "../lib/schoolLifeRelease";

export type ObservationKind = "observation" | "encouragement";
export type ObservationState = "draft" | "submitted" | "returned" | "validated";
export type ObservationAction = "create" | "edit" | "submit" | "return" | "validate";
export type RosterEntry = {
  assignment_id: string; school_id: string; class_id: string; student_id: string;
  student_name: string; school_name: string; class_name: string; year_name: string;
  starts_on: string; ends_on: string;
};
export type Observation = {
  id: string; student_assignment_id: string; school_id: string; class_id: string;
  student_id: string; student_name: string; school_name: string; class_name: string;
  year_name: string; year_current: boolean; kind: ObservationKind; occurred_on: string;
  body: string; state: ObservationState; row_version: number; review_reason: string | null;
  created_at: string; updated_at: string; validated_at: string | null; author_name: string;
};
export type ObservationEvent = {
  version: number; action: ObservationAction; state: ObservationState;
  at: string; reason: string | null;
};
type Content = { kind: ObservationKind; occurred_on: string; body: string };
export type ObservationCommand =
  | ({ action: "create"; id: string; assignment_id: string } & Content)
  | ({ action: "edit"; id: string; version: number } & Content)
  | { action: "submit" | "validate"; id: string; version: number }
  | { action: "return"; id: string; version: number; reason: string };
export type ObservationResult = { id: string; state: ObservationState; row_version: number; replayed: boolean };

function checkRelease() {
  if (!SCHOOL_LIFE_RELEASED) throw new Error("Module indisponible dans cet environnement.");
}
async function rpc<T>(name: string, args: Record<string, unknown>): Promise<T> {
  checkRelease();
  const { data, error } = await supabase.rpc(name, args);
  if (error) throw error;
  if (data === null || data === undefined) throw new Error("Réponse du serveur indisponible.");
  return data as T;
}
export const listObservations = (offset = 0, limit = 50) =>
  rpc<Observation[]>("schoolnet_s6a_list", { p_class_id: null, p_limit: limit, p_offset: offset });
export const getObservationRoster = (offset = 0, limit = 100) =>
  rpc<RosterEntry[]>("schoolnet_s6a_roster", { p_class_id: null, p_limit: limit, p_offset: offset });
export const getObservationHistory = (id: string) =>
  rpc<ObservationEvent[]>("schoolnet_s6a_history", { p_id: id });

export function applyObservationCommand(command: ObservationCommand) {
  const args: Record<string, unknown> = { p_action: command.action, p_id: command.id };
  if (command.action === "create") args.p_assignment_id = command.assignment_id;
  else args.p_expected_version = command.version;
  if (command.action === "create" || command.action === "edit") {
    args.p_kind = command.kind;
    args.p_occurred_on = command.occurred_on;
    args.p_body = command.body.trim();
  }
  if (command.action === "return") args.p_reason = command.reason.trim();
  return rpc<ObservationResult>("schoolnet_s6a_command", args);
}

export function observationError(error: unknown) {
  const code = typeof error === "object" && error !== null && "code" in error ? String(error.code) : "";
  if (code === "42501" || code === "PGRST301" || code === "PGRST303") return "Accès refusé ou habilitation expirée. Actualisez votre espace.";
  if (code === "PT409" || code === "40001") return "Ce dossier a changé. Actualisez-le avant de poursuivre.";
  if (code === "22023") return "Action ou données non valides pour ce dossier. Vérifiez les champs et actualisez.";
  return "Le serveur n’a pas confirmé l’opération. Actualisez avant de recommencer.";
}
