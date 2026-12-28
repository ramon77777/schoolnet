import { readFileSync } from "node:fs";
import assert from "node:assert/strict";
import test from "node:test";
const read = path => readFileSync(path,"utf8");
const page = read("src/features/messages/pages/MessagingPage.tsx");
const hook = read("src/features/messaging/hooks/useMessagingNotifications.ts");
const router = read("src/routes/router.tsx");
const layout = read("src/layouts/DashboardLayout.tsx");
const sql = read("supabase/proposals/s4e3_chat_CANDIDATE_ONLY.sql");
test("reuse existing UI and distinct school/historical context", () => {
  assert.match(page,/Messagerie historique/);
  assert.match(page,/Messagerie scolaire officielle/);
  assert.match(page,/row\.conversation_type === "school"\) === official/);
  assert.match(page,/chat_get_or_create_direct_conversation/);
  assert.match(page,/schoolnet_school_chat_open/);
  assert.match(router,/path: "school\/messages", element: <MessagingPage \/>/);
  assert.match(layout,/to="\/app\/school\/messages"/);
});
test("scoped paging and selected deep link never silently chooses another thread", () => {
  assert.match(page,/p_after: after, p_search: officialSearch/);
  assert.match(page,/contact\.scope_key \?\? contact\.id/);
  assert.match(page,/scopedRows\.some\(row => row\.conversation_id === requestedConversation\)/);
  assert.match(page,/\? requestedConversation : null/);
  assert.match(page,/Cette conversation n’est plus accessible/);
});
test("school send idempotency, own read RPC and archival", () => {
  assert.match(page,/crypto\.randomUUID\(\)/);
  assert.match(page,/previous\.body === body/);
  assert.match(page,/schoolnet_school_chat_send/);
  assert.match(page,/schoolnet_school_chat_mark_read/);
  assert.match(page,/isMine && !isDeleted && !official/);
  assert.match(sql,/ON CONFLICT\(id\) DO NOTHING RETURNING id INTO v_new/);
  assert.match(sql,/idx_notifications_event_unique/);
});
test("official notifications are generic and revalidated, not realtime message content", () => {
  assert.match(hook,/supabase\.rpc\("chat_conversation_list"\)/);
  assert.match(hook,/senderName: official \? "Messagerie scolaire"/);
  assert.match(hook,/body: official \? GENERIC_BODY/);
  assert.match(hook,/new Notification\("Nouveau message SCHOOLNET", \{\s*body: GENERIC_BODY/);
  assert.doesNotMatch(hook,/payload\.new\.body/);
  assert.match(hook,/localStorage\.setItem\(key,JSON\.stringify/);
  assert.match(layout,/context=\$\{incomingAlert\.official/);
  assert.match(sql,/notifications_select_own_or_admin[\s\S]*schoolnet_v2_chat:%/);
});
test("school raw message path denied; server evaluates link and current year", () => {
  assert.match(sql,/chat_messages_select_member[^\n]*s4e3_legacy_member/);
  assert.match(sql,/JOIN public\.parent_links/);
  assert.match(sql,/s4e1_student_current/);
  assert.match(sql,/s4e3_session_ok/);
  assert.match(page,/if \(!official \|\| !selectedConversationId/);
  assert.match(page,/loadMessages\(id, true\)/);
});

test("unchanged official refresh avoids duplicate receipts and list calls without bypassing access checks", () => {
  const block = page.slice(page.indexOf("const loadMessages = useCallback"), page.indexOf("const loadContacts = useCallback"));
  assert.match(block,/chat_message_list/);
  assert.match(block,/acknowledged\?\.userId === user\.id/);
  assert.match(block,/acknowledged\.conversationId === conversationId/);
  assert.match(block,/acknowledged\.messageId === newest\.id/);
  assert.match(block,/if \(markError \|\| marked !== true\) \{\s*readAcknowledgement\.current = null;\s*setMessages\(\[\]\)/);
  assert.match(block,/readAcknowledgement\.current = \{ userId: user\.id, conversationId, messageId: newest\.id \}/);
  assert.match(block,/else if \(!silent\)/);
  assert.match(page,/const timer = window\.setInterval\(refresh, 15000\)/);
});
