import { supabase } from "@/lib/supabaseClient";
import { countedRows, type Register } from "./schoolYearRecovery";

// Même lecture administrateur que le registre. Pas de chargement des profils,
// dates de naissance, observations, pièces ou coordonnées.
export async function readRolloverRegister(): Promise<Register> {
  const [years, classes, levels, enrollments] = await Promise.all([
    supabase.from("school_years")
      .select("id,name,starts_on,ends_on,is_current", { count: "exact" }),
    supabase.from("classes")
      .select("id,name,level_id,school_year_id,school_year,school_id,learning_context,max_students", { count: "exact" })
      .order("name"),
    supabase.from("levels").select("id,name,order_index", { count: "exact" }),
    supabase.rpc("get_admin_student_enrollments", {
      p_school_year_id: null, p_class_id: null, p_status: null, p_search: null,
    }, { count: "exact" })
      .select("enrollment_id,student_id,school_year_id,class_id,status,student_name,enrollment_number,class_name"),
  ]);
  // Le client générique autorise aussi une réponse scalaire pour les RPC.
  // Le registre doit impérativement être une collection, même pour un seul élève.
  const rows = Array.isArray(enrollments.data) ? enrollments.data : null;
  return {
    years: countedRows(years), classes: countedRows(classes),
    levels: countedRows(levels), enrollments: countedRows({ ...enrollments, data: rows }),
  };
}
