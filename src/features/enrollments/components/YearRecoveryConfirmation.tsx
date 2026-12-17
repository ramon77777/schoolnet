import { useRef, useState } from "react";
import type { Choice, Recovery, Registration } from "../lib/schoolYearRecovery";
import type { RecoveryRequest, RecoveryReceipt, RecoverySubmit } from "../lib/schoolYearRecoveryTransport";

type Props = { review: Recovery; row: Registration; choice: Choice; submit: RecoverySubmit; lockChoices: () => void };

export default function YearRecoveryConfirmation({ review, row, choice, submit, lockChoices }: Props) {
  const [date, setDate] = useState("");
  const [confirmed, setConfirmed] = useState(false);
  const [attempt, setAttempt] = useState<RecoveryRequest | null>(null);
  const [receipt, setReceipt] = useState<RecoveryReceipt | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const inFlight = useRef(false);
  const needsDate = choice.decision !== "leave";
  const today = new Date().toISOString().slice(0, 10);
  const maxDate = today < review.current.ends_on ? today : review.current.ends_on;
  const acceptable = !needsDate || (date >= review.current.starts_on && date <= maxDate);
  async function send() {
    if (inFlight.current || receipt || (!attempt && (!confirmed || !acceptable || choice.decision === "pending"))) return;
    if (choice.decision === "pending") return;
    const request: RecoveryRequest = attempt ?? {
      operation: crypto.randomUUID(), source: row.enrollment_id, student: row.student_id,
      sourceYear: review.previous.id, sourceClass: row.class_id, targetYear: review.current.id,
      decision: choice.decision, targetClass: needsDate ? choice.classId : null,
      effectiveOn: needsDate ? date : null,
    };
    // Freeze the first payload; a network retry uses the same operation ID.
    inFlight.current = true; lockChoices(); setAttempt(request); setBusy(true); setError("");
    try { setReceipt(await submit(request)); }
    catch (e) { setError(e instanceof Error ? e.message : "Résultat non confirmé."); }
    finally { inFlight.current = false; setBusy(false); }
  }
  return <section className="space-y-3 rounded-xl border border-blue-200 bg-white p-4" aria-label="Confirmation isolée">
    <h3 className="font-semibold text-slate-900">Recette locale · confirmation de la reprise</h3>
    <p className="text-sm text-slate-700">Cette opération concerne uniquement la base jetable. L’année active ne change pas.</p>
    {needsDate && <label className="block text-sm font-semibold">Date effective de réinscription
      <input className="sn-input mt-1 block" type="date" min={review.current.starts_on}
        max={maxDate} value={date} disabled={!!attempt} onChange={e => setDate(e.target.value)} />
    </label>}
    <label className="flex items-start gap-2 text-sm">
      <input type="checkbox" checked={confirmed} disabled={!!attempt} onChange={e => setConfirmed(e.target.checked)} />
      Je confirme la décision et la clôture du dossier précédent.
    </label>
    <button type="button" className="sn-btn-primary" disabled={busy || !!receipt || (!attempt && (!confirmed || !acceptable))}
      onClick={() => void send()}>
      {busy ? "Vérification serveur…" : receipt ? "Reprise confirmée" : attempt ? "Réessayer la même demande" : "Confirmer en recette isolée"}
    </button>
    {receipt && <p role="status" className="text-sm font-semibold text-emerald-700">
      Reprise confirmée par le serveur. {receipt.closed} dossier clôturé, {receipt.new_registrations} nouvelle inscription. Actualisez le registre.
    </p>}
    {error && <p role="alert" className="text-sm text-red-700">{error}</p>}
  </section>;
}
