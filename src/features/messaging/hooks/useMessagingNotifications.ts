import { useCallback, useEffect, useRef, useState } from "react";
import { supabase } from "@/lib/supabaseClient";
import { useAuth } from "@/lib/auth/AuthProvider";
import {
  DEFAULT_NOTIFICATION_PREFERENCES,
  loadNotificationPreferences,
  NOTIFICATION_PREFERENCES_CHANGED,
} from "@/features/notifications/lib/notificationPreferences";

type ConversationSummaryRow = {
  conversation_id: string;
  conversation_type: string | null;
  contact_name: string | null;
  last_message_id: string | null;
  last_message_body: string | null;
  last_message_sender_id: string | null;
  last_message_at: string | null;
  last_message_is_mine: boolean | null;
  unread_count: number | null;
  archived_at: string | null;
};

export type MessagingIncomingAlert = {
  messageId: string;
  conversationId: string;
  senderName: string;
  body: string;
  official: boolean;
};

const GENERIC_BODY = "Ouvrez SCHOOLNET pour consulter votre message.";
function count(value: unknown) {
  const n = Number(value);
  return Number.isFinite(n) ? Math.max(0, n) : 0;
}
function messagePath(role: string) {
  return role === "school_admin" ? "/app/school/messages" : "/app/" + role + "/messages";
}

// Only a successful, current server summary is authoritative. Raw Realtime events
// are wake-up signals, not content; a removed/archived thread cannot raise an alert.
export function useMessagingNotifications() {
  const { user } = useAuth();
  const userId = user && !user.isDemo ? user.id : null;
  const role = user && !user.isDemo ? user.role : null;
  const [ownerId, setOwnerId] = useState<string | null>(null);
  const [unreadCount, setUnreadCount] = useState(0);
  const [incomingAlert, setIncomingAlert] = useState<MessagingIncomingAlert | null>(null);
  const [realtimeConnected, setRealtimeConnected] = useState(false);
  const refreshRef = useRef<(() => void) | null>(null);
  const preferenceRef = useRef({ messageBanner: false, messageBrowser: false });
  const dismissIncomingAlert = useCallback(() => setIncomingAlert(null), []);
  const refreshUnreadCount = useCallback(async () => { refreshRef.current?.(); }, []);

  const requestBrowserNotificationPermission = useCallback(async () => {
    if (typeof window === "undefined" || !("Notification" in window)) return "unsupported" as const;
    if (Notification.permission !== "default") return Notification.permission;
    return Notification.requestPermission();
  }, []);

  useEffect(() => {
    let active = true;
    preferenceRef.current = { messageBanner: false, messageBrowser: false };
    if (!userId) return;
    async function refreshPreferences() {
      try {
        const values = await loadNotificationPreferences(userId!);
        if (!active) return;
        preferenceRef.current = { messageBanner: values.messageBanner, messageBrowser: values.messageBrowser };
        if (!values.messageBanner) setIncomingAlert(null);
      } catch {
        if (active) preferenceRef.current = {
          messageBanner: DEFAULT_NOTIFICATION_PREFERENCES.messageBanner,
          messageBrowser: DEFAULT_NOTIFICATION_PREFERENCES.messageBrowser,
        };
      }
    }
    const visible = () => { if (document.visibilityState === "visible") void refreshPreferences(); };
    void refreshPreferences();
    window.addEventListener(NOTIFICATION_PREFERENCES_CHANGED, refreshPreferences);
    document.addEventListener("visibilitychange", visible);
    return () => {
      active = false;
      window.removeEventListener(NOTIFICATION_PREFERENCES_CHANGED, refreshPreferences);
      document.removeEventListener("visibilitychange", visible);
    };
  }, [userId]);

  useEffect(() => {
    if (!userId || !role) return;
    let active = true;
    let busy = false;
    let queued = false;
    let baseline = false;
    const seen = new Set<string>();
    const remember = (id: string) => {
      seen.add(id);
      if (seen.size > 1000) {
        const oldest = seen.values().next().value;
        if (oldest) seen.delete(oldest);
      }
    };
    // Generic system notifications even for historical messages: no sender, child
    // or message text on a device's lock screen. The click rechecks access in-app.
    const notifySystem = (alert: MessagingIncomingAlert) => {
      if (!preferenceRef.current.messageBrowser || document.visibilityState === "visible" ||
          !("Notification" in window) || Notification.permission !== "granted") return;
      const path = messagePath(role) + "?context=" + (alert.official ? "school" : "legacy") +
        "&conversation=" + encodeURIComponent(alert.conversationId);
      const notification = new Notification("Nouveau message SCHOOLNET", {
        body: GENERIC_BODY, tag: "schoolnet-message-" + alert.messageId,
      });
      notification.onclick = () => { window.focus(); window.location.assign(path); notification.close(); };
    };
    async function refresh() {
      if (!active) return;
      if (busy) { queued = true; return; }
      busy = true;
      try {
        const { data, error } = await supabase.rpc("chat_conversation_list");
        if (!active) return;
        if (error) {
          setUnreadCount(0);
          setIncomingAlert(null);
          return;
        }
        setOwnerId(userId);
        const rows = ((data ?? []) as unknown as ConversationSummaryRow[]).filter(row => !row.archived_at);
        setUnreadCount(rows.reduce((total,row) => total + count(row.unread_count), 0));
        const candidates = rows.filter(row => count(row.unread_count)>0 && row.last_message_id &&
          row.last_message_sender_id !== userId && row.last_message_is_mine !== true);
        setIncomingAlert(previous => previous && candidates.some(row =>
          row.conversation_id===previous.conversationId && row.last_message_id===previous.messageId) ? previous : null);
        const newest = candidates.filter(row => !seen.has(row.last_message_id!))
          .sort((a,b) => (b.last_message_at ?? "").localeCompare(a.last_message_at ?? ""))[0];
        for (const row of rows) if (row.last_message_id) remember(row.last_message_id);
        if (!baseline) { baseline = true; return; }
        if (!newest?.last_message_id) return;
        const official = newest.conversation_type === "school";
        const alert: MessagingIncomingAlert = {
          messageId: newest.last_message_id,
          conversationId: newest.conversation_id,
          official,
          senderName: official ? "Messagerie scolaire" : (newest.contact_name?.trim() || "Un utilisateur"),
          body: official ? GENERIC_BODY : (newest.last_message_body?.trim() || GENERIC_BODY),
        };
        // Share only an opaque message ID between tabs, not any content.
        const key = "schoolnet-chat-alerts:" + userId;
        try {
          const ids: unknown = JSON.parse(localStorage.getItem(key) ?? "[]");
          const recent = Array.isArray(ids) ? ids.filter((id): id is string => typeof id === "string").slice(-127) : [];
          if (recent.includes(alert.messageId)) return;
          localStorage.setItem(key,JSON.stringify([...recent,alert.messageId]));
        } catch { /* private browsing: in-memory dedup remains */ }
        if (preferenceRef.current.messageBanner) setIncomingAlert(alert);
        try { notifySystem(alert); } catch { /* the in-app unread state remains available */ }
      } catch {
        if (active) { setUnreadCount(0); setIncomingAlert(null); }
      } finally {
        busy = false;
        if (queued && active) { queued = false; void refresh(); }
      }
    }
    const wake = () => { void refresh(); };
    refreshRef.current = wake;
    // A single interval also covers Realtime failures and withdrawal of rights.
    const timer = window.setInterval(wake, 15000);
    window.addEventListener("focus", wake);
    document.addEventListener("visibilitychange", wake);
    const channel = supabase.channel("schoolnet-messaging-" + userId)
      .on("postgres_changes",{event:"INSERT",schema:"public",table:"chat_messages"},wake)
      .on("postgres_changes",{event:"UPDATE",schema:"public",table:"chat_conversation_members",filter:"user_id=eq."+userId},wake)
      .on("postgres_changes",{event:"*",schema:"public",table:"notifications",filter:"user_id=eq."+userId},payload => {
        if (payload.eventType !== "DELETE" && String(payload.new.event_key).startsWith("schoolnet_v2_chat:")) wake();
      })
      .subscribe(status => {
        if (!active) return;
        setRealtimeConnected(status==="SUBSCRIBED");
        if (status==="SUBSCRIBED") wake();
      });
    queueMicrotask(wake);
    return () => {
      active = false;
      refreshRef.current = null;
      window.clearInterval(timer);
      window.removeEventListener("focus",wake);
      document.removeEventListener("visibilitychange",wake);
      void supabase.removeChannel(channel);
      setUnreadCount(0);
      setIncomingAlert(null);
      setRealtimeConnected(false);
    };
  }, [userId, role]);

  return {
    unreadCount: userId && ownerId === userId ? unreadCount : 0,
    incomingAlert: userId && ownerId === userId ? incomingAlert : null,
    realtimeConnected: userId && ownerId === userId ? realtimeConnected : false,
    refreshUnreadCount,
    dismissIncomingAlert,
    requestBrowserNotificationPermission,
  };
}
