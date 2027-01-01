// EXT-B candidate contracts, not connected to a live endpoint.
// The UI role is for presentation only; the SQL candidate enforces auth.uid().
export type AnnualActor = "admin" | "school_admin" | "parent";
export type AnnualDecision = "re_enroll" | "repeat" | "leave";
export type AnnualAction = "propose" | "approve" | "confirm" | "decline" | "withdraw" | "verify";
export type AnnualState = "pending" | "stale" | "proposed" | "family_confirmed" | "family_declined" | "approved";
export type AnnualRow = {
  source_enrollment_id: string; student_id: string; student_name: string | null;
  source_class_id: string; source_class: string; school_id: string | null;
  learning_context: "school" | "free_group" | "legacy_unclassified";
  target_year_id: string; version: number; state: AnnualState; decision: AnnualDecision | null;
  target_class_id: string | null; target_class_name: string | null; source_valid: boolean;
  target_options: { id: string; name: string; decision: "repeat" | "re_enroll" }[];
  own_family_response: boolean;
};
export type AnnualCommand = {
  p_enrollment: string; p_target: string; p_action: AnnualAction; p_version: number;
  p_decision: AnnualDecision | null; p_class: string | null; p_note: string | null;
};
export type AnnualReadiness = {
  structurally_valid: true; decisions_verified: true; source_count: number;
  re_enroll: number; repeat: number; leave: number; can_write: false;
  can_write_enrollments: false; activation_required: true;
};
export interface AnnualCandidateApi {
  list(target: string, after: string | null, limit: number): Promise<AnnualRow[]>;
  action(command: AnnualCommand): Promise<{ version: number; can_write_enrollments: false }>;
  ready(source: string, target: string): Promise<AnnualReadiness>;
}
export function allowedAnnualActions(role: AnnualActor, row: AnnualRow): AnnualAction[] {
  if (!row.source_valid) return [];
  if (role === "school_admin" && row.learning_context === "school") return row.state === "proposed" ? ["propose","approve"] : ["propose"];
  if (role === "admin" && row.learning_context === "legacy_unclassified") return row.state === "proposed" ? ["propose","approve"] : ["propose"];
  if (role === "admin" && row.learning_context === "free_group") return row.state === "family_confirmed" ? ["propose","verify"] : ["propose"];
  if (role === "parent" && row.learning_context === "free_group") {
    if (row.state === "proposed") return ["confirm","decline"];
    if (row.own_family_response && (row.state === "family_confirmed" || row.state === "approved")) return ["withdraw"];
  }
  return [];
}
export function annualCommand(role: AnnualActor, row: AnnualRow, action: AnnualAction,
  decision?: AnnualDecision, targetClass?: string, verificationNote?: string): AnnualCommand {
  if (!allowedAnnualActions(role,row).includes(action) || !Number.isSafeInteger(row.version) || row.version<0)
    throw new Error("Action indisponible : actualisez le dossier.");
  if (action === "propose") {
    if (!decision || !["re_enroll","repeat","leave"].includes(decision) || (decision==="leave" ? !!targetClass :
      !row.target_options.some(t=>t.id===targetClass&&t.decision===decision))) throw new Error("Choisissez une décision et la classe compatible.");
  }
  const note=verificationNote?.trim();
  if(action==="verify" && (!note||note.length<10||note.length>1000)) throw new Error("Documentez la vérification familiale (10 à 1 000 caractères).");
  return {p_enrollment:row.source_enrollment_id,p_target:row.target_year_id,p_action:action,p_version:row.version,
    p_decision:action==="propose"?decision!:null,p_class:action==="propose"&&decision!=="leave"?targetClass!:null,p_note:action==="verify"?note!:null};
}

export type AnnualCandidateInvoke = (name: "annual_rollover_list_v9" | "annual_rollover_action_v9" | "annual_rollover_ready_v9", args: Record<string,unknown>) => Promise<unknown>;
export function createAnnualCandidateApi(invoke: AnnualCandidateInvoke): AnnualCandidateApi {
  return {
    async list(target,after,limit) {
      const result=await invoke("annual_rollover_list_v9",{p_target:target,p_after:after,p_limit:limit});
      if (!Array.isArray(result)||result.some(r=>!r||r.target_year_id!==target||!Array.isArray(r.target_options)||!Number.isSafeInteger(r.version))) throw new Error("Réponse de lecture invalide.");
      return result as AnnualRow[];
    },
    async action(command) {
      const result=await invoke("annual_rollover_action_v9",command) as {version?:unknown;can_write_enrollments?:unknown}|null;
      if (!result||result.can_write_enrollments!==false||result.version!==command.p_version+1) throw new Error("Réponse de décision invalide.");
      return {version:result.version as number,can_write_enrollments:false};
    },
    async ready(source,target) {
      const result=await invoke("annual_rollover_ready_v9",{p_source:source,p_target:target}) as AnnualReadiness|null;
      if(!result||result.structurally_valid!==true||result.decisions_verified!==true||result.can_write!==false||result.can_write_enrollments!==false||result.activation_required!==true) throw new Error("Réponse de préparation invalide.");
      return result;
    }
  };
}
