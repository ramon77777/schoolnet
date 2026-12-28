import { readFileSync } from "node:fs";
import assert from "node:assert/strict";
import test from "node:test";
const read = p => readFileSync(p,"utf8");
const page = read("src/features/class-posts/pages/ClassFeedPage.tsx");
const api = read("src/features/class-posts/api/classPostsApi.ts");
const bell = read("src/features/notifications/components/NotificationBell.tsx");
const notices = read("src/features/notifications/pages/NotificationsPage.tsx");
const access = read("src/features/notifications/lib/notificationAccess.ts");
const sql = read("supabase/proposals/s4e4_communication_CANDIDATE_ONLY.sql");
test("reuse existing class feed API and add restricted school role route", () => {
  assert.match(read("src/routes/router.tsx"),/path: "school\/class-feed", element: <ClassFeedPage \/>/);
  assert.match(read("src/layouts/DashboardLayout.tsx"),/to="\/app\/school\/class-feed"/);
  assert.match(api,/class_post_feed/); assert.match(api,/schoolnet_class_post_detail/);
  assert.match(page,/requestedPost = searchParams.get\("post"\)/);
  assert.match(page,/getClassPostDetail\(requestedPost\)/);
  assert.match(sql,/schoolnet_class_post_detail\(p_post_id uuid\)/);
});
test("school posts checked on every reload; stale data revoked", () => {
  assert.match(page,/setSelectedPost\(current => current \? \(feedResult.find/);
  assert.match(page,/setPosts\(\[\]\);\s*setArchivedPosts\(\[\]\)/);
  assert.match(page,/document.visibilityState === "visible"/);
  assert.match(sql,/class_posts_select_authorized[^\n]*s4e4_legacy_class/);
  assert.match(sql,/s4e4_post_allowed/);
});
test("notification click rechecks current row even for read notices", () => {
  assert.match(access,/notice.is_read\s*\?/);
  assert.match(access,/\.eq\("user_id", userId\)\.maybeSingle\(\)/);
  assert.match(access,/if \(result.error \|\| !result.data\) return null/);
  assert.match(bell,/await resolveNotificationTarget\(/);
  assert.match(notices,/await resolveNotificationTarget\(/);
  assert.match(notices,/schoolnet_v2_class_post/);
  assert.match(notices,/schoolnet_v2_chat/);
  assert.match(sql,/notifications_select_own_or_admin ON public.notifications USING\(schoolnet_private.s4e4_notice_visible/);
});
test("official notification sources protected and generic, legacy signatures retained", () => {
  assert.match(sql,/schoolnet_v2_class_post:published/);
  assert.match(sql,/schoolnet_v2_timetable:change:/);
  assert.match(sql,/schoolnet_v2_attendance:closed:/);
  assert.match(sql,/ON CONFLICT\(user_id,event_key,related_id\).*DO NOTHING/);
  assert.match(sql,/public\.class_post_can_publish\(p_class_id uuid\)/);
  assert.doesNotMatch(sql,/INSERT INTO public\.student_enrollments|UPDATE public\.student_enrollments|ALTER TABLE public\.student_enrollments|INSERT INTO schoolnet_private\.school_bulletin_r25/i);
});
