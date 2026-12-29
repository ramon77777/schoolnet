import { supabase } from "@/lib/supabaseClient";
import { INSTRUCTION_RELEASED } from "../lib/instructionRelease";
import { accessDenied } from "./incidentsApi";

export type ElementKind = "account" | "fact_check" | "document_review" | "other";
export type InstructionEvent = {
  version: number; action: "open" | "add_element" | "correct_element" | "mark_ready" | "resume";
  at: string; state_after: string; element_kind: ElementKind | null; source_label: string | null;
  collected_on: string | null; body: string | null; evidence_id: string | null; evidence_state: "ready" | "withdrawn" | null;
  supersedes_version: number | null; superseded: boolean; reason: string | null;
};
export type InstructionData = { instruction: { incident_id: string; state: "collecting" | "ready_for_review"; row_version: number } | null; events: InstructionEvent[]; total: number };
export type Delegate = { authority_id: string; name: string };
export type Measure = { code: string; label: string; authority_label: string; allow_self_decision: boolean; delegates: Delegate[] };
export type Decision = {
  incident_id: string; state: "proposed" | "returned" | "withdrawn" | "accepted" | "rejected"; row_version: number;
  policy_id: string; measure_code: string; measure_label: string; authority_label: string; proposer_id: string; authority_id: string;
  proposal_reason: string; last_reason: string | null; decided_at: string | null; instruction_version: number; delegation_active: boolean; context_current: boolean;
};
export type DecisionEvent = { version: number; action: string; at: string; actor_id: string; snapshot: { measure_label?: string; proposal_reason?: string; last_reason?: string; state?: string } };
export type DecisionData = { responsible: boolean; policy_id: string | null; catalogue: Measure[]; decision: Decision | null; events: DecisionEvent[] };
export type Appeal = {
  incident_id: string; state: "received" | "assigned" | "returned" | "reviewed"; row_version: number; decision_version: number;
  received_on: string; reviewer_id: string | null; review_outcome: "recommend_maintain" | "recommend_reconsider" | null;
  reviewed_at: string | null; mandate_active: boolean | null; context_current: boolean | null;
};
export type AppealEvent = {
  version: number; action: string; at: string; reason: string; received_on: string | null; source_label: string | null;
  source_ref: string | null; has_document_reference: boolean; evidence_id: string | null; evidence_state: "ready" | "withdrawn" | null;
  review_outcome: Appeal["review_outcome"];
};
export type AppealData = {
  responsible: boolean; appeal: Appeal | null; eligible_reviewers: Delegate[]; events: AppealEvent[]; total: number;
  decision: { version: number; state: string; measure_label: string; decision_reason: string; proposal_reason: string; decided_at: string };
};
export type WorkflowResult = { incident_id: string; state: string; row_version: number; event_version: number; replayed: boolean };
function record(value: unknown): value is Record<string, unknown> { return typeof value === "object" && value !== null && !Array.isArray(value); }
async function rpc(name: string, args: Record<string, unknown>) {
  if (!INSTRUCTION_RELEASED) throw new Error("Module indisponible dans cet environnement.");
  const { data, error } = await supabase.rpc(name,args);
  if (error) throw error;
  if (!record(data)) throw new Error("Réponse du serveur indisponible.");
  return data;
}
export async function readInstruction(id: string, offset=0) {
  const d=await rpc("schoolnet_s6c_get",{p_incident_id:id,p_limit:50,p_offset:offset});
  if (!(d.instruction===null || record(d.instruction) && d.instruction.incident_id===id && typeof d.instruction.row_version==="number" && ["collecting","ready_for_review"].includes(String(d.instruction.state))) || !Array.isArray(d.events) || !Number.isInteger(d.total)) throw new Error("Instruction non confirmée.");
  return d as unknown as InstructionData;
}
export async function readDecision(id: string) {
  const d=await rpc("schoolnet_s6c_decision_get",{p_incident_id:id});
  if (typeof d.responsible!=="boolean" || !Array.isArray(d.catalogue) || !Array.isArray(d.events) || !(d.decision===null || record(d.decision) && d.decision.incident_id===id && typeof d.decision.row_version==="number")) throw new Error("Décision non confirmée.");
  if (!d.responsible && (!d.decision || d.catalogue.length || d.events.length)) throw new Error("Périmètre non confirmé.");
  return d as unknown as DecisionData;
}
export async function readAppeal(id: string, offset=0) {
  const d=await rpc("schoolnet_s6c_appeal_get",{p_incident_id:id,p_limit:50,p_offset:offset});
  if (typeof d.responsible!=="boolean" || !Array.isArray(d.eligible_reviewers) || !Array.isArray(d.events) || !Number.isInteger(d.total) || !record(d.decision) || !(d.appeal===null || record(d.appeal) && d.appeal.incident_id===id && typeof d.appeal.row_version==="number")) throw new Error("Contestation non confirmée.");
  if (!d.responsible && (!d.appeal || d.eligible_reviewers.length)) throw new Error("Périmètre non confirmé.");
  return d as unknown as AppealData;
}
export type CaseCommandSection = "instruction" | "decision" | "appeal";
const endpoints = {instruction:"schoolnet_s6c_command",decision:"schoolnet_s6c_decision_command",appeal:"schoolnet_s6c_appeal_command"} as const;
export async function applyWorkflowCommand(section:CaseCommandSection, id:string, action:string, operationId:string,version:number,fields:Record<string, unknown>={}) {
  const d=await rpc(endpoints[section],{...fields,p_incident_id:id,p_action:action,p_operation_id:operationId,p_expected_version:version});
  if (d.incident_id!==id || !Number.isInteger(d.row_version) || !Number.isInteger(d.event_version) || typeof d.replayed!=="boolean") throw new Error("Opération non confirmée.");
  return d as unknown as WorkflowResult;
}
export async function scopedRead<T>(fn:()=>Promise<T>):Promise<T|null> {
  try { return await fn(); } catch (e) { if(accessDenied(e)) return null; throw e; }
}
