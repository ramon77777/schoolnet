// School invite UI must never fall back to a persistent or pre-existing session.
export type SchoolInvite = { token: string; kind: "invite" | "recovery"; target: string };
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const TOKEN = /^[0-9a-f]{64}$/i;
export function isSchoolInviteLocation(search: string, hash: string): boolean {
  const query = new URLSearchParams(search);
  const fragment = new URLSearchParams(hash.replace(/^#/,""));
  return query.getAll("mode").includes("school-invite") ||
    [...fragment.keys()].some(k => k.startsWith("sn_invite_")) ||
    [...query.keys()].some(k => k.startsWith("sn_invite_"));
}
export function parseSchoolInvite(search: string, hash: string): SchoolInvite | null {
  const query = new URLSearchParams(search);
  if ([...query.keys()].length !== 1 || query.get("mode") !== "school-invite") return null;
  const fragment = new URLSearchParams(hash.replace(/^#/,""));
  if ([...fragment.keys()].sort().join(",") !== "sn_invite_kind,sn_invite_target,sn_invite_token") return null;
  const token=fragment.get("sn_invite_token"), kind=fragment.get("sn_invite_kind"), target=fragment.get("sn_invite_target");
  if (!token || !TOKEN.test(token) || (kind !== "invite" && kind !== "recovery") || !target || !UUID.test(target)) return null;
  return {token,kind,target:target.toLowerCase()};
}
export function passwordChangeMessage(error: unknown): string {
  const code=typeof error==="object"&&error!==null&&"code" in error?String(error.code):"";
  if (code==="same_password") return "Ce mot de passe est déjà utilisé par ce compte. Choisissez un mot de passe différent ou connectez-vous si le compte est déjà activé.";
  if (code==="weak_password") return "Le mot de passe ne respecte pas les exigences de sécurité. Choisissez un mot de passe plus robuste.";
  if (["otp_expired","session_expired","session_not_found","refresh_token_not_found","bad_jwt","INVITATION_MISMATCH"].includes(code)) return "Le lien ou la session d'invitation n'est plus valide. Demandez un nouveau lien personnel.";
  if (code==="over_request_rate_limit"||code==="over_email_send_rate_limit") return "Trop de tentatives. Réessayez plus tard.";
  return "Impossible d'enregistrer ce mot de passe. Vérifiez votre connexion ou demandez un nouveau lien si le problème persiste.";
}
