// Only the server-generated Auth token hash is used. Never log the URL.
// A fragment is not sent to the web server and does not match the SDK's
// automatic access_token/code URL detection. The target ID is a UX cross-check;
// GoTrue determines the identity from its single-use token, never from this ID.
export type SchoolInviteKind = "invite" | "recovery";
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const tokenHash = /^[0-9a-f]{64}$/i;
const trusted = new Set([
  "https://schoolnet-snowy.vercel.app",
  "https://schoolnet-git-feature-schoolnet-mul-4bbbf5-ramon77777s-projects.vercel.app",
]);
export function schoolInviteDestination(redirect: URL): boolean {
  return trusted.has(redirect.origin) && redirect.pathname === "/auth/reset-password" &&
    redirect.search === "?mode=school-invite" && !redirect.username && !redirect.password && !redirect.hash;
}
export function buildSchoolInviteLink(redirect: URL, kind: SchoolInviteKind, target: string, hash: unknown): string {
  if (!schoolInviteDestination(redirect) || !uuid.test(target) ||
      (kind !== "invite" && kind !== "recovery") ||
      typeof hash !== "string" || !tokenHash.test(hash)) {
    throw new Error("SCHOOL_INVITE_LINK_UNSAFE");
  }
  const url = new URL(redirect);
  url.hash = new URLSearchParams({sn_invite_token: hash, sn_invite_kind: kind, sn_invite_target: target.toLowerCase()}).toString();
  return url.toString();
}
