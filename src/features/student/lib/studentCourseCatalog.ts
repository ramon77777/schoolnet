import { supabase } from "@/lib/supabaseClient";

export type StudentCatalogCourse = {
  id: string; title: string; description: string | null;
  status: "active" | "archived"; created_at: string; updated_at: string;
};
export type StudentCatalogEnrollment = { course_id: string; courses: StudentCatalogCourse };

/** Self-only server catalog: explicit memberships and verified free class courses. */
export async function readStudentCourseCatalog() {
  const { data, error } = await supabase.rpc("schoolnet_student_course_catalog");
  if (error) return { data: null, error };
  if (!Array.isArray(data) || data.some(row => !row || typeof row.course_id !== "string" || !row.courses || row.courses.id !== row.course_id)) {
    throw new Error("Catalogue des cours non conforme.");
  }
  return { data: data as StudentCatalogEnrollment[], error: null };
}
