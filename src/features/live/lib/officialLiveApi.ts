import { supabase } from "@/lib/supabaseClient";

export type OfficialRole = "teacher" | "student" | "parent";
export type OfficialCourse = { linkId: string; schoolId: string; yearId: string; schoolName: string; className: string; courseTitle: string };
export type OfficialChild = { id: string; name: string; schoolName: string; className: string; yearName: string };
export type OfficialLiveContext = { role: OfficialRole; children: OfficialChild[]; courses: OfficialCourse[] };
export type OfficialLiveSession = {
  id: string; title: string; schoolName: string; className: string; courseTitle: string; teacherName: string;
  startsAt: string; endsAt: string; status: "scheduled" | "live" | "ended" | "cancelled";
};
export type OfficialPage = { role: OfficialRole; items: OfficialLiveSession[]; nextCursor: string | null };

export async function getOfficialLiveContext(): Promise<OfficialLiveContext> {
  const { data, error } = await supabase.rpc("schoolnet_school_live_context");
  if (error) throw error;
  if (!data || !["teacher", "student", "parent"].includes(data.role) || !Array.isArray(data.children) || !Array.isArray(data.courses)) {
    throw new Error("Contexte scolaire vidéo invalide.");
  }
  return data as OfficialLiveContext;
}
export async function listOfficialLive(childId: string | null, cursor: string | null): Promise<OfficialPage> {
  const { data, error } = await supabase.rpc("schoolnet_school_my_live", { p_student: childId, p_after: cursor, p_limit: 20 });
  if (error) throw error;
  if (!data || !Array.isArray(data.items) || !["teacher", "student", "parent"].includes(data.role)) {
    throw new Error("Liste des cours officiels invalide.");
  }
  return data as OfficialPage;
}
export async function scheduleOfficialLive(course: OfficialCourse, title: string, start: string, end: string): Promise<void> {
  const { error } = await supabase.rpc("schoolnet_school_live_schedule", {
    p_school: course.schoolId, p_year: course.yearId, p_link: course.linkId, p_title: title.trim(),
    p_start: start, p_end: end,
  });
  if (error) throw error;
}
export async function cancelOfficialLive(id: string): Promise<void> {
  const { error } = await supabase.rpc("schoolnet_school_live_cancel", { p_id: id });
  if (error) throw error;
}
// Revalidation only; never create a room or issue a credential.
export async function verifyOfficialLiveAccess(id: string): Promise<void> {
  const { data, error } = await supabase.rpc("schoolnet_school_live_authorize", { p_id: id, p_start: false });
  if (error) throw error;
  if (!data || data.id !== id || data.status !== "live") throw new Error("Accès au cours officiel non autorisé.");
}
