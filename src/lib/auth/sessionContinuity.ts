import type { AuthUser } from "./auth-context.ts";

export type SessionView = { user: AuthUser | null; loading: boolean };
type SessionIdentity = { user: { id: string } };
type Options<S extends SessionIdentity> = {
  verify: (session: S) => Promise<AuthUser>;
  publish: (state: SessionView) => void;
  readDemo: () => AuthUser | null;
  clearDemo: () => void;
  onError?: (error: unknown) => void;
};
function sameUser(a: AuthUser | null, b: AuthUser | null): boolean {
  return a === b || (!!a && !!b && a.id === b.id && a.role === b.role &&
    a.email === b.email && a.fullName === b.fullName && !!a.isDemo === !!b.isDemo);
}

// UI lifetime only; actual access is still decided by the existing RPCs/RLS.
// Auth callbacks remain synchronous. DB queries are deferred outside the
// SDK's auth-event lock. Only the newest verification may publish its result.
export function createSessionContinuity<S extends SessionIdentity>(options: Options<S>) {
  let current: SessionView = { user: null, loading: true };
  let generation = 0;
  let disposed = false;
  let observedEvent = false;
  let timer: ReturnType<typeof setTimeout> | undefined;

  function publish(user: AuthUser | null, loading: boolean) {
    if (disposed) return;
    const next = sameUser(current.user, user) ? current.user : user;
    if (next === current.user && loading === current.loading) return;
    current = { user: next, loading };
    options.publish(current);
  }
  function invalidate() {
    generation++;
    if (timer !== undefined) clearTimeout(timer);
    timer = undefined;
    return generation;
  }
  function accept(session: S | null, explicitSignOut = false) {
    if (disposed) return;
    const request = invalidate();
    if (explicitSignOut) {
      publish(null, false);
      options.clearDemo();
      return;
    }
    if (!session?.user?.id) {
      // Demo mode is allowed only for an explicitly selected demo, not for
      // an invalid real account or a real sign-out.
      const fallback = current.user && !current.user.isDemo ? null : options.readDemo();
      publish(fallback, false);
      return;
    }
    const id = session.user.id;
    options.clearDemo(); // A real session supersedes any locally selected demo.
    const sameVerifiedAccount = !!current.user && !current.user.isDemo && current.user.id === id;
    if (!sameVerifiedAccount) publish(null, true);
    // For a verified, unchanged account keep the mounted route while the
    // very same profile/no-email validation runs. Errors still fail closed.
    timer = setTimeout(() => {
      timer = undefined;
      if (disposed || generation !== request) return;
      void (async () => {
        try {
          const verified = await options.verify(session);
          if (disposed || generation !== request) return;
          if (verified.id !== id || verified.isDemo) throw Error("Invalid verified account");
          publish(verified, false);
        } catch (error) {
          if (disposed || generation !== request) return;
          publish(null, false);
          options.onError?.(error);
        }
      })();
    }, 0);
  }

  return {
    event(event: string, session: S | null) {
      observedEvent = true;
      accept(session, event === "SIGNED_OUT");
    },
    initial(session: S | null) {
      // getSession is a fallback for initial boot; it must never overwrite
      // a newer auth event (including a sign-out from another tab).
      if (!observedEvent) accept(session);
    },
    initialError(error: unknown) {
      if (disposed || observedEvent) return;
      invalidate();
      publish(null, false);
      options.onError?.(error);
    },
    demo(user: AuthUser | null) {
      if (disposed) return;
      observedEvent = true;
      invalidate();
      publish(user, false);
    },
    dispose() {
      invalidate();
      disposed = true;
    },
  };
}
