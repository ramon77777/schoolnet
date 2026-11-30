import { supabase } from "@/lib/supabaseClient";

const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export type LocalAcademicSubject = {
  id: string; schoolId: string | null; code: string; name: string; isActive: boolean;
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
  return e?.code === "42703" || e?.code === "PGRST204" ||
    (message.includes("school_id") && (message.includes("column") ||
      message.includes("schema cache")));
}

export async function loadSchoolAcademicCatalog(schoolId: string): Promise<SchoolAcademicCatalogState> {
  if (!uuid.test(schoolId)) throw new Error("Établissement invalide.");
  const { data, error } = await supabase.from("academic_subjects")
    .select("id,school_id,code,name,is_active")
    .or("school_id.is.null,school_id.eq." + schoolId)
    .order("name").limit(151);
  if (error) {
    if (localCatalogActivationPending(error)) return { state: "pending", subjects: [] };
    throw error;
  }
  if (!Array.isArray(data) || data.length > 150) throw new Error("Référentiel non conforme.");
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
    };
  });
  return { state: "ready", subjects };
}

export async function createSchoolAcademicSubject(
  schoolId: string, code: string, name: string, userId: string,
): Promise<void> {
  if (!uuid.test(schoolId) || !uuid.test(userId) ||
    !/^[A-Z0-9_-]{2,32}$/.test(code) ||
    name.trim().length < 2 || name.trim().length > 100) {
    throw new Error("Matière ou contexte scolaire invalide.");
  }
  const { error } = await supabase.from("academic_subjects").insert({
    school_id: schoolId, code, name: name.trim(),
    created_by: userId, updated_by: userId, is_active: true,
  });
  if (error) throw error;
}
