import { supabase } from "@/lib/supabaseClient";
import { getLocalSchoolClassCatalog, type SchoolClassCatalog } from "./schoolClassesApi";

export type LocalAdminSchool = {
  id: string;
  code: string;
  name: string;
  contact_email: string | null;
  status: "active";
};

export type LocalAuditEvent = { action: string; created_at: string };
export type LocalAdministration = {
  school: LocalAdminSchool;
  catalog: SchoolClassCatalog;
  activeAdminMemberships: number;
  recentAudit: LocalAuditEvent[];
};

const SCHOOL_FIELDS = "id,code,name,contact_email,status";
export const LOCAL_AUDIT_LIMIT = 20;

function isActiveSchool(value: unknown): value is LocalAdminSchool {
  if (!value || typeof value !== "object") return false;
  const row = value as Record<string, unknown>;
  return typeof row.id === "string" && typeof row.code === "string" &&
    typeof row.name === "string" && row.status === "active" &&
    (row.contact_email === null || typeof row.contact_email === "string");
}

export async function getLocalAdminSchools(userId: string): Promise<LocalAdminSchool[]> {
  // RLS is the authority. The extra filter prevents displaying schools where
  // this profile has an active non-administrative relationship.
  const membership = await supabase.from("schoolnet_school_memberships")
    .select("school_id").eq("user_id", userId).eq("member_role", "school_admin")
    .eq("status", "active").is("revoked_at", null);
  if (membership.error) throw membership.error;
  const ids = [...new Set((membership.data ?? []).map(row => row.school_id as string))];
  if (!ids.length) return [];
  const schools = await supabase.from("schoolnet_schools")
    .select(SCHOOL_FIELDS).in("id", ids).eq("status", "active").order("name");
  if (schools.error) throw schools.error;
  if (!Array.isArray(schools.data) || !schools.data.every(row => isActiveSchool(row) && ids.includes(row.id))) {
    throw new Error("Périmètre établissement invalide");
  }
  return schools.data as LocalAdminSchool[];
}

export async function getLocalAdministration(schoolId: string): Promise<LocalAdministration> {
  // Use the existing S2-B RPC as the first server-side role/school gate.
  // It refuses a revoked/suspended affiliation and checks the real actor.
  const catalog = await getLocalSchoolClassCatalog(schoolId);
  const [school, admins, audit] = await Promise.all([
    supabase.from("schoolnet_schools").select(SCHOOL_FIELDS)
      .eq("id", schoolId).eq("status", "active").maybeSingle(),
    supabase.from("schoolnet_school_memberships").select("id", { count: "exact", head: true })
      .eq("school_id", schoolId).eq("member_role", "school_admin").eq("status", "active").is("revoked_at", null),
    supabase.from("schoolnet_school_audit").select("action,created_at")
      .eq("school_id", schoolId).order("created_at", { ascending: false })
      .order("id", { ascending: false }).limit(LOCAL_AUDIT_LIMIT),
  ]);
  if (school.error || admins.error || audit.error) throw new Error("Lecture administrative refusée ou indisponible");
  if (!isActiveSchool(school.data) || school.data.id !== schoolId ||
    typeof admins.count !== "number" || !Number.isInteger(admins.count) || admins.count < 1 ||
    !Array.isArray(audit.data) || audit.data.length > LOCAL_AUDIT_LIMIT ||
    !audit.data.every(row => typeof row.action === "string" && typeof row.created_at === "string" && Number.isFinite(Date.parse(row.created_at)))) {
    throw new Error("Périmètre administratif non confirmé");
  }
  return { school: school.data, catalog, activeAdminMemberships: admins.count, recentAudit: audit.data };
}

const ACTION_LABELS: Readonly<Record<string, string>> = {
  school_created: "Établissement créé",
  school_admin_assigned: "Responsable rattaché",
  school_admin_reactivated: "Responsable réactivé",
  school_admin_invitation_prepared: "Invitation responsable préparée",
  school_admin_invitation_sent_declared: "Envoi de l’invitation déclaré",
  school_class_created: "Classe créée",
  school_student_class_assigned: "Affectation élève enregistrée",
  school_student_class_revoked: "Affectation élève désactivée",
  school_student_linked: "Élève rattaché",
  school_student_reactivated: "Élève réactivé",
  school_student_revoked: "Rattachement élève désactivé",
  school_teacher_linked: "Enseignant rattaché",
  school_teacher_reactivated: "Enseignant réactivé",
  school_teacher_revoked: "Rattachement enseignant désactivé",
  school_teacher_subject_assigned: "Affectation pédagogique enregistrée",
  school_teacher_subject_revoked: "Affectation pédagogique désactivée",
};

export function auditActionLabel(action: string): string {
  return Object.prototype.hasOwnProperty.call(ACTION_LABELS, action) ? ACTION_LABELS[action] : "Autre opération administrative";
}

/** Export intentionally excludes IDs, actors, names and contact details. */
export function localAuditCsv(events: readonly LocalAuditEvent[]): string {
  return "\uFEFFDate (UTC);Opération\r\n" + events.slice(0, LOCAL_AUDIT_LIMIT).map(event =>
    new Date(event.created_at).toISOString() + ";" + auditActionLabel(event.action)
  ).join("\r\n");
}
