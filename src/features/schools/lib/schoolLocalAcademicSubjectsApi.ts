import { supabase } from "@/lib/supabaseClient";

const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export type LocalAcademicSubject = {
  id: string; schoolId: string | null; code: string; name: string; isActive: boolean; selected: boolean;
};
export type SchoolAcademicCatalogState =
  | { state: "pending"; subjects: [] }
  | { state: "ready"; subjects: LocalAcademicSubject[] };

/** A missing school_id means the audited SQL proposal has not been activated.
 * We deliberately do not infer a local school catalog from the public website.
 */
export function localCatalogActivationPending(error: unknown): boolean {
  const e = error as { code?: string; message?: string } | null;
  const message = (e?.message ?? "").toLowerCase();
  return e?.code === "42703" || e?.code === "PGRST204" || e?.code === "42P01" || e?.code === "PGRST205" ||
    (message.includes("school_id") && (message.includes("column") ||
      message.includes("schema cache")));
}

export async function loadSchoolAcademicCatalog(schoolId: string): Promise<SchoolAcademicCatalogState> {
  if (!uuid.test(schoolId)) throw new Error("Établissement invalide.");
  const [catalog, links] = await Promise.all([
    supabase.from("academic_subjects").select("id,school_id,code,name,is_active")
      .or("school_id.is.null,school_id.eq." + schoolId).order("name").limit(151),
    supabase.from("schoolnet_school_academic_catalog").select("school_id,subject_id")
      .eq("school_id", schoolId).limit(151),
  ]);
  const data = catalog.data, error = catalog.error ?? links.error;
  if (error) {
    if (localCatalogActivationPending(error)) return { state: "pending", subjects: [] };
    throw error;
  }
  if (!Array.isArray(data) || data.length > 150) throw new Error("Référentiel non conforme.");
  if (!Array.isArray(links.data) || links.data.length > 150 ||
      links.data.some((row) => row.school_id !== schoolId ||
        typeof row.subject_id !== "string" || !uuid.test(row.subject_id))) {
    throw new Error("Sélection scolaire non conforme.");
  }
  const selectedIds = new Set(links.data.map((row) => row.subject_id));
  const subjects: LocalAcademicSubject[] = data.map((row) => {
    if (!row || typeof row.id !== "string" || !uuid.test(row.id) ||
      (row.school_id !== null && (typeof row.school_id !== "string" || !uuid.test(row.school_id))) ||
      typeof row.code !== "string" || typeof row.name !== "string" ||
      typeof row.is_active !== "boolean") throw new Error("Réponse de matières non conforme.");
    // The RLS should already deny foreign schools. Reject unexpectedly returned rows as well.
    if (row.school_id !== null && row.school_id !== schoolId) {
      throw new Error("Accès à une matière étrangère refusé.");
    }
    return {
      id: row.id, schoolId: row.school_id, code: row.code,
      name: row.name, isActive: row.is_active,
      selected: row.school_id === schoolId || selectedIds.has(row.id),
    };
  });
  if ([...selectedIds].some((id) => !subjects.some((s) => s.id === id && s.schoolId === null)))
    throw new Error("Sélection scolaire non conforme.");
  return { state: "ready", subjects };
}

export async function createSchoolAcademicSubject(
  schoolId: string, name: string, userId: string,
): Promise<void> {
  if (!uuid.test(schoolId) || !uuid.test(userId) ||
    name.trim().length < 2 || name.trim().length > 100) {
    throw new Error("Matière ou contexte scolaire invalide.");
  }
  const { error } = await supabase.from("academic_subjects").insert({
    school_id: schoolId, name: name.trim(),
    created_by: userId, updated_by: userId, is_active: true,
  });
  if (error) throw error;
}

export async function selectCommonSchoolSubjects(schoolId: string, subjectIds: readonly string[]): Promise<void> {
  if (!uuid.test(schoolId) || !subjectIds.length || subjectIds.length > 150 ||
      subjectIds.some((id) => !uuid.test(id)) || new Set(subjectIds).size !== subjectIds.length)
    throw new Error("Sélection invalide.");
  const { error } = await supabase.from("schoolnet_school_academic_catalog")
    .insert(subjectIds.map((subject_id) => ({school_id: schoolId, subject_id})), {defaultToNull: false});
  if (error) throw error;
}
export async function removeCommonSchoolSubject(schoolId: string, subjectId: string): Promise<void> {
  if (!uuid.test(schoolId) || !uuid.test(subjectId)) throw new Error("Matière invalide.");
  const { error } = await supabase.from("schoolnet_school_academic_catalog").delete()
    .eq("school_id", schoolId).eq("subject_id", subjectId).select("subject_id").single();
  if (error) throw error;
}
export async function setSchoolLocalSubjectActive(schoolId: string, subjectId: string, userId: string, active: boolean): Promise<void> {
  if (![schoolId, subjectId, userId].every((id) => uuid.test(id))) throw new Error("Matière invalide.");
  const { error } = await supabase.from("academic_subjects").update({is_active: active, updated_by: userId})
    .eq("school_id", schoolId).eq("id", subjectId).select("id").single();
  if (error) throw error;
}
