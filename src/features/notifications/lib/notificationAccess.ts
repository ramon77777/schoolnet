import { supabase } from "@/lib/supabaseClient";

type Notice = { id: string; is_read: boolean; action_url: string | null; event_key: string | null };
/** Every click asks the server again, including already-read notices. */
export async function resolveNotificationTarget(notice: Notice, userId: string, role: string): Promise<string | null> {
  const fields = "id,action_url,event_key";
  const result = notice.is_read
    ? await supabase.from("notifications").select(fields).eq("id", notice.id).eq("user_id", userId).maybeSingle()
    : await supabase.from("notifications").update({ is_read: true }).eq("id", notice.id).eq("user_id", userId).select(fields).maybeSingle();
  if (result.error || !result.data) return null;
  if (role === "parent" && result.data.event_key?.startsWith("schoolnet_live:")) return "/app/parent/live";
  const target = result.data.action_url;
  if (!target || !target.startsWith("/app/") || target.startsWith("/app//") || target.includes("\\") || /(?:^|\/)\.\.?($|\/)/.test(target.split("?")[0])) return null;
  return target;
}
