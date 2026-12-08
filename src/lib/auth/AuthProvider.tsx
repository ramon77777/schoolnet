/* eslint-disable react-refresh/only-export-components */

// src/lib/auth/AuthProvider.tsx
import React, { useContext, useEffect, useMemo, useRef, useState } from "react";
import type { Session } from "@supabase/supabase-js";
import { createSessionContinuity, type SessionView } from "./sessionContinuity";
import { supabase } from "@/lib/supabaseClient";
import { isSchoolnetNoEmailStudent } from "@/features/auth/lib/schoolnetStudentInviteGuards";
import {
  AuthContext,
  type AuthContextValue,
  type AuthUser,
  type UserRole,
} from "./auth-context";

export type { UserRole } from "./auth-context";


const DEMO_KEY = "sn_demo_role";

function readDemoRole(): UserRole | null {
  try {
    const v = localStorage.getItem(DEMO_KEY);
    if (v === "student" || v === "parent" || v === "teacher" || v === "admin") return v;
  } catch { /* Storage may be disabled by the browser. */ }
  return null;
}
function writeDemoRole(role: UserRole | null) {
  try {
    if (!role) localStorage.removeItem(DEMO_KEY);
    else localStorage.setItem(DEMO_KEY, role);
  } catch { /* Demo storage is optional, never an auth authority. */ }
}

async function withTimeout<T>(p: PromiseLike<T>, ms: number, label = "timeout"): Promise<T> {
  let timer: ReturnType<typeof setTimeout> | undefined;
  try {
    return await Promise.race([
      Promise.resolve(p),
      new Promise<T>((_, reject) => { timer = setTimeout(() => reject(new Error(`${label} after ${ms}ms`)), ms); }),
    ]);
  } finally {
    if (timer !== undefined) clearTimeout(timer);
  }
}

async function fetchProfileSafe(userId: string): Promise<{ role: UserRole; full_name: string | null }> {
  try {
    const req = supabase
      .from("profiles")
      .select("role, full_name")
      .eq("id", userId)
      .maybeSingle();

    const { data, error } = await withTimeout(req, 6000, "profiles.select");
    if (error) throw error;

    if (!data?.role || !["student", "parent", "teacher", "admin", "school_admin"].includes(data.role)) {
      throw new Error("Profil utilisateur non habilité ou rôle manquant.");
    }
    return {
      role: data.role as UserRole,
      full_name: data.full_name ?? null,
    };
  } catch (e) {
      console.error("[AuthProvider] profile fetch failed:", e);
      throw e;
    }
}

async function verifySession(session: Session): Promise<AuthUser> {
  // Keep the existing fail-closed invitation gate on every verification.
  if (isSchoolnetNoEmailStudent(session.user)) {
    const { data: enabled, error: checkError } = await withTimeout(
      supabase.rpc("schoolnet_no_email_my_session_enabled"),
      6000,
      "schoolnet_no_email_my_session_enabled",
    );
    if (checkError || enabled !== true) throw new Error("SCHOOLNET_STUDENT_ACCOUNT_NOT_ENABLED");
  }
  const profile = await fetchProfileSafe(session.user.id);
  return {
    id: session.user.id,
    email: session.user.email,
    role: profile.role,
    fullName: profile.full_name,
    isDemo: false,
  };
}

export function AuthProvider({ children }: { children: React.ReactNode }) {
  const [{ user, loading }, setState] = useState<SessionView>({ user: null, loading: true });
  const controllerRef = useRef<ReturnType<typeof createSessionContinuity<Session>> | null>(null);

  useEffect(() => {
    const controller = createSessionContinuity<Session>({
      verify: verifySession,
      publish: setState,
      readDemo: () => {
        const demo = readDemoRole();
        return demo ? { id: "demo", role: demo, isDemo: true } : null;
      },
      clearDemo: () => writeDemoRole(null),
      onError: e => console.error("[AuthProvider] vérification de session impossible :", e),
    });
    controllerRef.current = controller;

    // Supabase may emit SIGNED_IN on returning to a tab, not only a login.
    // Keep this callback synchronous and let the controller defer DB work.
    const { data: sub } = supabase.auth.onAuthStateChange((event, session) => {
      controller.event(event, session);
    });
    void supabase.auth.getSession().then(({ data, error }) => {
      if (error) controller.initialError(error);
      else controller.initial(data.session);
    }).catch(error => controller.initialError(error));

    return () => {
      controller.dispose();
      controllerRef.current = null;
      sub.subscription.unsubscribe();
    };
  }, []);

  const setDemoRole = React.useCallback((role: UserRole) => {
    writeDemoRole(role);
    controllerRef.current?.demo({ id: "demo", role, isDemo: true });
  }, []);
  const clearDemo = React.useCallback(() => {
    writeDemoRole(null);
    controllerRef.current?.demo(null);
  }, []);

  const value = useMemo<AuthContextValue>(
    () => ({ user, loading, setDemoRole, clearDemo }),
    [user, loading, setDemoRole, clearDemo],
  );
  return <AuthContext.Provider value={value}>{children}</AuthContext.Provider>;
}

export function useAuth() {
  const ctx = useContext(AuthContext);
  if (!ctx) throw new Error("useAuth must be used inside <AuthProvider>");
  return ctx;
}
