import { supabase } from "@/lib/supabaseClient";
import {
  isOfficialSubjectCatalog, type OfficialCatalogClass, type OfficialCatalogSubject,
  type OfficialSubjectCatalog,
} from "./schoolOfficialSubjectCatalogModel";
import { loadSchoolAcademicCatalog } from "./schoolLocalAcademicSubjectsApi";

const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/** Official classes and selected school subjects; independent of teacher assignments. */
export async function readOfficialSubjectCatalog(schoolId: string): Promise<OfficialSubjectCatalog> {
  if (!uuid.test(schoolId)) throw new Error("Établissement scolaire invalide.");
  const [classesResponse, academicCatalog] = await Promise.all([
    supabase.from("classes")
      .select("id,name,school_id,school_year_id,learning_context")
      .eq("school_id", schoolId).eq("learning_context", "school")
      .order("name").limit(301),
    loadSchoolAcademicCatalog(schoolId),
  ]);
  if (classesResponse.error) throw classesResponse.error;
  if (academicCatalog.state !== "ready") throw new Error("Catalogue scolaire non activé.");
  const rawClasses = classesResponse.data ?? [];
  if (rawClasses.some((row) => row.school_id !== schoolId ||
      row.learning_context !== "school" || !row.school_year_id)) {
    throw new Error("Le catalogue des classes ne correspond pas à l'établissement.");
  }
  const classes: OfficialCatalogClass[] = rawClasses.map((row) => ({
    id: row.id, name: row.name, schoolYearId: row.school_year_id,
  }));
  const subjects: OfficialCatalogSubject[] = academicCatalog.subjects
    .filter((row) => row.selected && row.isActive)
    .map((row) => ({id: row.id, code: row.code, name: row.name}));
  const result: OfficialSubjectCatalog = { schoolId, classes, subjects };
  if (!isOfficialSubjectCatalog(result, schoolId))
    throw new Error("Catalogue académique incomplet ou non conforme.");
  return result;
}
