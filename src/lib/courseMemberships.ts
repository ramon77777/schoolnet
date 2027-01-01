import { supabase } from "@/lib/supabaseClient";
export type CourseMembership = { course_id:string; student_id:string };
type Scope = {students:readonly string[]; courses?:never} | {courses:readonly string[]; students?:never};
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/** Bounded, explicitly scoped read, under current server-side family/teaching rights. */
export async function readCourseMemberships(scope:Scope) {
 const source=scope.students??scope.courses;
 const ids=[...new Set(source)];
 if(ids.some(id=>!uuid.test(id)) || ids.length>(scope.students?50:100)) throw new Error("Périmètre des cours invalide.");
 if(!ids.length)return {data:[] as CourseMembership[],error:null};
 const {data,error}=await supabase.rpc("schoolnet_course_memberships",{p_students:scope.students?ids:null,p_courses:scope.courses?ids:null});
 if(error)return {data:null,error};
 if(!Array.isArray(data)||data.some(row=>!row||!uuid.test(row.course_id)||!uuid.test(row.student_id)||!ids.includes(scope.students?row.student_id:row.course_id)))throw new Error("Liste des cours non conforme.");
 return {data:data as CourseMembership[],error:null};
}
