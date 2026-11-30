import { supabase } from "@/lib/supabaseClient";
import {
  isOfficialSubjectCatalog, type OfficialCatalogClass, type OfficialCatalogSubject,
  type OfficialSubjectCatalog,
} from "./schoolOfficialSubjectCatalogModel";

const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/**
 * Read the existing tenant-scoped official classes (RLS), INDEPENDENTLY from
 * teacher assignments. Academic subjects come from the existing GLOBAL
 * academic_subjects table (RLS authenticated read), NEVER public_subjects.
 * Only the school administrator's verified school selection can call this UI.
 */
export async function readOfficialSubjectCatalog(schoolId: string): Promise<OfficialSubjectCatalog> {
  if (!uuid.test(schoolId)) throw new Error("Établissement scolaire invalide.");
  const [classesResponse, subjectsResponse] = await Promise.all([
    supabase.from("classes")
      .select("id,name,school_id,school_year_id,learning_context")
      .eq("school_id", schoolId).eq("learning_context", "school")
      .order("name").limit(301),
    supabase.from("academic_subjects")
      .select("id,code,name,is_active")
      .eq("is_active", true).order("name").limit(151),
  ]);
  if (classesResponse.error) throw classesResponse.error;
  if (subjectsResponse.error) throw subjectsResponse.error;

  // Verify that nothing outside the selected school's RLS-scoped query leaks.
  const rawClasses = classesResponse.data ?? [];
  if (rawClasses.some((row) => row.school_id !== schoolId ||
      row.learning_context !== "school" || !row.school_year_id)) {
    throw new Error("Le catalogue des classes ne correspond pas à l'établissement.");
  }
  const classes: OfficialCatalogClass[] = rawClasses.map((row) => ({
    id: row.id, name: row.name, schoolYearId: row.school_year_id,
  }));
  const rawSubjects = subjectsResponse.data ?? [];
  if (rawSubjects.some((row) => row.is_active !== true)) {
    throw new Error("Le référentiel contient une matière inactive.");
  }
  const subjects: OfficialCatalogSubject[] = rawSubjects.map((row) => ({
    id: row.id, code: row.code, name: row.name,
  }));
  const result: OfficialSubjectCatalog = { schoolId, classes, subjects };
  if (!isOfficialSubjectCatalog(result, schoolId)) {
    throw new Error("Catalogue académique incomplet ou non conforme.");
  }
  return result;
}
