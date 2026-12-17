// This transport is only reachable from a development-only local candidate.
// It is not a production feature flag and never sends an actor or role.
export type RecoveryRequest = {
  operation: string; source: string; student: string;
  sourceYear: string; sourceClass: string; targetYear: string;
  decision: "re_enroll" | "repeat" | "leave";
  targetClass: string | null; effectiveOn: string | null;
};
export type RecoveryReceipt = {
  operation: string; source: string; target_enrollment: string | null;
  target_year: string; decision: RecoveryRequest["decision"]; closed: 1; new_registrations: 0 | 1;
};
export type RecoverySubmit = (request: RecoveryRequest) => Promise<RecoveryReceipt>;
export function allowLocalRecovery(dev: boolean, origin: string, url: string | undefined, flag: string | undefined) {
  return dev === true && origin === "http://127.0.0.1:5173" &&
    url === "http://127.0.0.1:54321" && flag === "isolated-ci";
}
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export function receiptMatches(value: unknown, request: RecoveryRequest): value is RecoveryReceipt {
  if (!value || typeof value !== "object") return false;
  const r = value as Partial<RecoveryReceipt>;
  return r.operation === request.operation && r.source === request.source &&
    r.target_year === request.targetYear && r.decision === request.decision && r.closed === 1 &&
    (request.decision === "leave" ? r.target_enrollment === null && r.new_registrations === 0 :
      typeof r.target_enrollment === "string" && uuid.test(r.target_enrollment) && r.new_registrations === 1);
}
export function createRecoverySubmit(
  tokenProvider: () => Promise<string | undefined>,
  allowed: () => boolean,
  send: typeof fetch = fetch,
): RecoverySubmit {
  return async request => {
    if (!allowed()) throw new Error("Recette locale désactivée.");
    const token = await tokenProvider();
    if (!token || !allowed()) throw new Error("Session absente. Reconnectez-vous.");
    let response: Response;
    try {
      response = await send("/api/lot5d/recovery", {
        method: "POST", credentials: "omit", redirect: "error", cache: "no-store",
        headers: { "Content-Type": "application/json", authorization: "Bearer " + token },
        body: JSON.stringify(request), signal: AbortSignal.timeout(20000),
      });
    } catch {
      throw new Error("Résultat non confirmé. Réessayer la même demande ou actualiser le registre.");
    }
    if (!response.ok) {
      const messages: Record<number, string> = {
        401: "Session expirée ou révoquée. Reconnectez-vous.",
        403: "Administration centrale requise.",
        409: "Dossier déjà traité ou conflit. Actualisez le registre.",
        422: "Dossier ou décision incompatible. Actualisez le registre.",
      };
      throw new Error(messages[response.status] ?? "Résultat non confirmé. Réessayer la même demande.");
    }
    const receipt: unknown = await response.json().catch(() => null);
    if (!receiptMatches(receipt, request)) throw new Error("Reçu non confirmé. Actualisez le registre.");
    return receipt;
  };
}
