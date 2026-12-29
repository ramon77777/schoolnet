import { useCallback, useEffect, useRef, useState, type FormEvent } from "react";
import { Navigate } from "react-router-dom";
import { useAuth } from "@/lib/auth/AuthProvider";
import { SCHOOL_LIFE_RELEASED } from "../lib/schoolLifeRelease";
import {
  applyObservationCommand, getObservationHistory, getObservationRoster, listObservations, observationError,
  type Observation, type ObservationCommand, type ObservationEvent, type ObservationKind, type ObservationState, type RosterEntry,
} from "../api/observationsApi";

const status: Record<ObservationState, { label: string; classes: string }> = {
  draft: { label: "Brouillon", classes: "bg-slate-100 text-slate-700" },
  submitted: { label: "À valider", classes: "bg-blue-50 text-blue-800" },
  returned: { label: "À corriger", classes: "bg-amber-50 text-amber-800" },
  validated: { label: "Validé", classes: "bg-emerald-50 text-emerald-800" },
};
const actions = { create: "Brouillon créé", edit: "Correction enregistrée", submit: "Transmis à la direction", return: "Retourné pour correction", validate: "Validé par la direction" };
const field = "w-full min-w-0 rounded-xl border border-slate-200 bg-white px-3 py-2 text-sm text-slate-900 focus:outline-none focus:ring-2 focus:ring-blue-500 disabled:opacity-60";
const primary = "rounded-xl bg-blue-600 px-4 py-2 text-sm font-semibold text-white hover:bg-blue-700 disabled:opacity-50";
const secondary = "rounded-xl border border-slate-200 bg-white px-4 py-2 text-sm font-semibold text-slate-700 hover:bg-slate-50 disabled:opacity-50";
const danger = "rounded-xl border border-amber-300 bg-amber-50 px-4 py-2 text-sm font-semibold text-amber-900 disabled:opacity-50";
const label = "block min-w-0 space-y-1 text-sm font-medium text-slate-700";
const today = () => new Date().toISOString().slice(0, 10);
const dateLabel = (value: string) => new Intl.DateTimeFormat("fr-FR", { dateStyle: "medium", timeZone: "UTC" }).format(new Date(value));
const timeLabel = (value: string) => new Intl.DateTimeFormat("fr-FR", { dateStyle: "medium", timeStyle: "short", timeZone: "Africa/Abidjan" }).format(new Date(value));
const kindLabel = (kind: ObservationKind) => kind === "encouragement" ? "Encouragement" : "Observation";
const LIST_LIMIT = 50;
const ROSTER_LIMIT = 100;
type Editor = { id: string; existing: Observation | null; assignment: string; kind: ObservationKind; date: string; body: string };

export default function ObservationsPage() {
  const { user } = useAuth();
  if (!SCHOOL_LIFE_RELEASED || !user || user.isDemo || !["teacher", "school_admin"].includes(user.role)) {
    return <Navigate to="/app/forbidden" replace />;
  }
  return <ObservationWorkspace key={user.id + ":" + user.role} teacher={user.role === "teacher"} />;
}

function ObservationWorkspace({ teacher }: { teacher: boolean }) {
  const [items, setItems] = useState<Observation[]>([]);
  const [roster, setRoster] = useState<RosterEntry[]>([]);
  const [offset, setOffset] = useState(0);
  const [rosterOffset, setRosterOffset] = useState(0);
  const [loading, setLoading] = useState(true);
  const [rosterLoading, setRosterLoading] = useState(false);
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");
  const [busy, setBusy] = useState(false);
  const busyRef = useRef(false);
  const epoch = useRef(0);
  const rosterEpoch = useRef(0);
  const historyEpoch = useRef(0);
  const [editor, setEditor] = useState<Editor | null>(null);
  const [review, setReview] = useState<{ item: Observation; reason: string } | null>(null);
  const [history, setHistory] = useState<{ id: string; events: ObservationEvent[] | null } | null>(null);
  const [confirm, setConfirm] = useState<{ item: Observation; action: "submit" | "validate" } | null>(null);

  const clearPrivate = useCallback(() => {
    historyEpoch.current++;
    rosterEpoch.current++;
    setItems([]);
    setHistory(null);
    setEditor(null);
    setReview(null);
    setConfirm(null);
    setRoster([]);
    setRosterLoading(false);
  }, []);

  const load = useCallback(async (page: number) => {
    const request = ++epoch.current;
    clearPrivate();
    setLoading(true);
    setError("");
    try {
      const data = await listObservations(page, LIST_LIMIT);
      if (epoch.current === request) {
        setItems(data);
        setOffset(page);
      }
    } catch (e) {
      if (epoch.current === request) setError(observationError(e));
    } finally {
      if (epoch.current === request) setLoading(false);
    }
  }, [clearPrivate]);
  const invalidateRequests = useCallback(() => {
    epoch.current++; rosterEpoch.current++; historyEpoch.current++;
  }, []);
  useEffect(() => {
    void load(0);
    return invalidateRequests;
  }, [load, invalidateRequests]);
  // Recheck permissions when returning to the page, unless the user has an unsaved form.
  useEffect(() => {
    function refreshOnFocus() {
      if (document.visibilityState === "visible" && !busyRef.current && !editor && !review && !confirm) void load(offset);
    }
    document.addEventListener("visibilitychange", refreshOnFocus);
    return () => document.removeEventListener("visibilitychange", refreshOnFocus);
  }, [editor, review, confirm, offset, load]);

  async function loadRoster(page: number) {
    const request = ++rosterEpoch.current;
    setRoster([]);
    setRosterLoading(true);
    setError("");
    try {
      const data = await getObservationRoster(page, ROSTER_LIMIT);
      if (rosterEpoch.current === request) {
        setRoster(data);
        setRosterOffset(page);
      }
    } catch (e) {
      if (rosterEpoch.current === request) { setEditor(null); setError(observationError(e)); }
    } finally {
      if (rosterEpoch.current === request) setRosterLoading(false);
    }
  }
  function openNew() {
    setNotice(""); setError(""); setReview(null); setConfirm(null);
    setEditor({ id: crypto.randomUUID(), existing: null, assignment: "", kind: "observation", date: today(), body: "" });
    void loadRoster(0);
  }
  function openEdit(item: Observation) {
    setNotice(""); setError(""); setReview(null); setConfirm(null);
    setEditor({ id: item.id, existing: item, assignment: item.student_assignment_id, kind: item.kind, date: item.occurred_on, body: item.body });
  }

  async function mutate(command: ObservationCommand) {
    if (busyRef.current) return;
    busyRef.current = true;
    setBusy(true); setError(""); setNotice("");
    try {
      await applyObservationCommand(command);
      await load(0);
      setNotice(actions[command.action]);
    } catch (e) {
      const message = observationError(e);
      // A refused or stale operation cannot keep a previously visible record open.
      await load(0);
      setError(message);
    } finally {
      busyRef.current = false;
      setBusy(false);
    }
  }
  function save(event: FormEvent) {
    event.preventDefault();
    if (!editor || editor.body.trim().length < 3 || !editor.date || (!editor.existing && !editor.assignment)) return;
    const content = { kind: editor.kind, occurred_on: editor.date, body: editor.body };
    void mutate(editor.existing
      ? { action: "edit", id: editor.id, version: editor.existing.row_version, ...content }
      : { action: "create", id: editor.id, assignment_id: editor.assignment, ...content });
  }
  async function openHistory(item: Observation) {
    if (history?.id === item.id) { historyEpoch.current++; setHistory(null); return; }
    const request = ++historyEpoch.current;
    setHistory({ id: item.id, events: null });
    setError("");
    try {
      const events = await getObservationHistory(item.id);
      if (historyEpoch.current === request) setHistory({ id: item.id, events });
    } catch (e) {
      if (historyEpoch.current === request) {
        await load(offset);
        setError(observationError(e));
      }
    }
  }
  const selected = editor && !editor.existing ? roster.find(r => r.assignment_id === editor.assignment) : undefined;
  const formOpen = Boolean(editor || review || confirm);
  const disabled = loading || busy || formOpen;

  return <div className="space-y-4">
    <header className="sn-card p-5 sm:p-6 bg-gradient-to-br from-sky-50 to-indigo-50">
      <p className="text-xs font-semibold uppercase tracking-wide text-indigo-700">Vie scolaire</p>
      <div className="mt-2 flex flex-wrap items-start justify-between gap-3">
        <div>
          <h1 className="text-xl font-bold text-slate-900 sm:text-2xl">Observations et encouragements</h1>
          <p className="mt-1 text-sm text-slate-600">{teacher
            ? "Consignez des faits et valorisez les progrès de vos élèves. Transmettez vos brouillons à la direction."
            : "Examinez les observations transmises par les enseignants de votre établissement."}</p>
          <p className="mt-1 text-xs text-slate-600">Données internes, non communiquées aux familles.</p>
        </div>
        <div className="flex flex-wrap gap-2">
          <button type="button" className={secondary} disabled={disabled} onClick={() => { setNotice(""); void load(offset); }}>Actualiser</button>
          {teacher && <button type="button" className={primary} disabled={disabled} onClick={openNew}>Nouvelle observation</button>}
        </div>
      </div>
    </header>
    {error && <div role="alert" className="sn-card border-red-200 bg-red-50 p-4 text-sm text-red-800">{error}</div>}
    {notice && <div role="status" className="sn-card border-emerald-200 bg-emerald-50 p-4 text-sm text-emerald-800">{notice}</div>}
    {editor && <form className="sn-card space-y-4 p-4 sm:p-6" onSubmit={save}>
      <h2 className="text-lg font-semibold text-slate-900">{editor.existing ? "Modifier le brouillon" : "Nouvelle observation"}</h2>
      {editor.existing ? <p className="text-sm font-medium text-slate-700">{editor.existing.student_name} · {editor.existing.class_name}</p> : <>
        <label className={label}>Élève
          <select aria-label="Élève" className={field} required value={editor.assignment} disabled={busy || rosterLoading} onChange={e => setEditor({ ...editor, assignment: e.target.value })}>
            <option value="">{rosterLoading ? "Chargement des élèves…" : "Sélectionner un élève"}</option>
            {roster.map(r => <option key={r.assignment_id} value={r.assignment_id}>{r.student_name} — {r.class_name} · {r.school_name} · {r.year_name}</option>)}
          </select>
        </label>
        {!rosterLoading && roster.length === 0 && <p className="text-sm text-slate-600">Aucun élève habilité sur cette page.</p>}
        {(rosterOffset > 0 || roster.length === ROSTER_LIMIT) && <div className="flex flex-wrap gap-2">
          <button type="button" className={secondary} disabled={busy || rosterLoading || rosterOffset === 0} onClick={() => { setEditor({ ...editor, assignment: "" }); void loadRoster(Math.max(0, rosterOffset - ROSTER_LIMIT)); }}>Élèves précédents</button>
          <button type="button" className={secondary} disabled={busy || rosterLoading || roster.length < ROSTER_LIMIT || rosterOffset >= 10000} onClick={() => { setEditor({ ...editor, assignment: "" }); void loadRoster(rosterOffset + ROSTER_LIMIT); }}>Élèves suivants</button>
        </div>}
      </>}
      <div className="grid gap-3 sm:grid-cols-2">
        <label className={label}>Type
          <select aria-label="Type" className={field} value={editor.kind} disabled={busy} onChange={e => setEditor({ ...editor, kind: e.target.value as ObservationKind })}>
            <option value="observation">Observation</option><option value="encouragement">Encouragement</option>
          </select>
        </label>
        <label className={label}>Date du fait
          <input aria-label="Date du fait" className={field} type="date" required min={selected?.starts_on} max={selected && selected.ends_on < today() ? selected.ends_on : today()} value={editor.date} disabled={busy} onChange={e => setEditor({ ...editor, date: e.target.value })} />
        </label>
      </div>
      {editor.existing?.review_reason && <p className="rounded-lg bg-amber-50 p-3 text-sm text-amber-900"><strong>Motif du retour : </strong>{editor.existing.review_reason}</p>}
      <label className={label}>Fait observé
        <textarea aria-label="Fait observé" className={field} rows={4} required minLength={3} maxLength={2000} value={editor.body} disabled={busy} onChange={e => setEditor({ ...editor, body: e.target.value })} placeholder="Décrivez un fait précis et observable." />
        <span className="block text-right text-xs text-slate-500">{editor.body.length}/2000</span>
      </label>
      <div className="flex flex-wrap gap-2">
        <button className={primary} disabled={busy || rosterLoading || editor.body.trim().length < 3 || (!editor.existing && !selected)}>Enregistrer le brouillon</button>
        <button type="button" className={secondary} disabled={busy} onClick={() => { rosterEpoch.current++; setRosterLoading(false); setEditor(null); setRoster([]); }}>Annuler</button>
      </div>
    </form>}
    {review && <form className="sn-card space-y-3 p-4 sm:p-6" onSubmit={e => { e.preventDefault(); if (review.reason.trim().length >= 3) void mutate({ action: "return", id: review.item.id, version: review.item.row_version, reason: review.reason }); }}>
      <h2 className="text-lg font-semibold">Retour pour correction</h2>
      <p className="text-sm text-slate-600">{review.item.student_name} · {review.item.class_name}</p>
      <label className={label}>Motif du retour
        <textarea aria-label="Motif du retour" className={field} rows={3} required minLength={3} maxLength={500} disabled={busy} value={review.reason} onChange={e => setReview({ ...review, reason: e.target.value })} />
      </label>
      <div className="flex flex-wrap gap-2">
        <button className={danger} disabled={busy || review.reason.trim().length < 3}>Confirmer le retour</button>
        <button className={secondary} type="button" disabled={busy} onClick={() => setReview(null)}>Annuler</button>
      </div>
    </form>}
    {confirm && <section className="sn-card space-y-3 p-4">
      <h2 className="text-lg font-semibold">{confirm.action === "validate" ? "Validation définitive" : "Transmission à la direction"}</h2>
      <p className="text-sm text-slate-700">{confirm.item.student_name} — {confirm.action === "validate"
        ? "Après validation, le dossier ne pourra plus être modifié dans ce module."
        : "Le brouillon sera consultable par la direction et ne sera plus modifiable sans retour pour correction."}</p>
      <div className="flex flex-wrap gap-2">
        <button className={primary} disabled={busy} onClick={() => void mutate({ action: confirm.action, id: confirm.item.id, version: confirm.item.row_version })}>{confirm.action === "validate" ? "Confirmer la validation" : "Confirmer la transmission"}</button>
        <button className={secondary} disabled={busy} onClick={() => setConfirm(null)}>Annuler</button>
      </div>
    </section>}
    <section className="sn-card p-4 sm:p-5 space-y-3">
      <div className="flex flex-wrap justify-between gap-2">
        <h2 className="text-lg font-semibold text-slate-900">{teacher ? "Mes observations" : "Dossiers transmis"}</h2>
        {!loading && <p className="text-sm text-slate-500">{items.length} dossier(s) sur cette page</p>}
      </div>
      {loading ? <p role="status" className="text-sm text-slate-600">Chargement des dossiers…</p>
        : items.length === 0 ? <p className="rounded-xl bg-slate-50 p-4 text-sm text-slate-600">Aucun dossier accessible sur cette page.</p>
        : <ul className="space-y-3">
          {items.map(item => <li key={item.id} className="min-w-0 rounded-xl border border-slate-200 p-4 space-y-3">
            <div className="flex flex-wrap justify-between gap-2">
              <div className="min-w-0 break-words">
                <h3 className="font-semibold text-slate-900">{item.student_name}</h3>
                <p className="text-xs text-slate-500">{item.class_name} · {item.school_name} · {item.year_name}</p>
              </div>
              <span className={`h-fit rounded-full px-3 py-1 text-xs font-semibold ${status[item.state].classes}`}>{status[item.state].label}</span>
            </div>
            <p className="text-sm font-semibold text-slate-700">{kindLabel(item.kind)} · {dateLabel(item.occurred_on)}</p>
            <p className="whitespace-pre-wrap break-words text-sm text-slate-800">{item.body}</p>
            {!teacher && <p className="text-xs text-slate-500">Enseignant : {item.author_name}</p>}
            {item.review_reason && <p className="rounded-lg bg-amber-50 p-3 text-sm text-amber-900"><strong>Motif du retour : </strong>{item.review_reason}</p>}
            {!item.year_current && <p className="text-xs text-slate-500">Année antérieure : consultation uniquement.</p>}
            <div className="flex flex-wrap gap-2">
              {teacher && item.year_current && (item.state === "draft" || item.state === "returned") && <button className={secondary} disabled={disabled} onClick={() => openEdit(item)}>Modifier</button>}
              {teacher && item.year_current && item.state === "draft" && <button className={primary} disabled={disabled} onClick={() => setConfirm({ item, action: "submit" })}>Transmettre</button>}
              {!teacher && item.year_current && item.state === "submitted" && <>
                <button className={primary} disabled={disabled} onClick={() => setConfirm({ item, action: "validate" })}>Valider</button>
                <button className={danger} disabled={disabled} onClick={() => setReview({ item, reason: "" })}>Retourner pour correction</button>
              </>}
              <button className={secondary} disabled={disabled} aria-expanded={history?.id === item.id} onClick={() => void openHistory(item)}>{history?.id === item.id ? "Fermer l’historique" : "Historique"}</button>
            </div>
            {history?.id === item.id && <div className="rounded-xl bg-slate-50 p-3">
              <h4 className="mb-2 text-sm font-semibold">Historique du dossier</h4>
              {history.events === null ? <p role="status" className="text-sm">Chargement…</p> : <ol className="space-y-2">
                {history.events.map(event => <li key={event.version} className="break-words text-sm text-slate-700"><strong>{actions[event.action]}</strong> · {timeLabel(event.at)}{event.reason && <p className="mt-1 text-amber-900">Motif : {event.reason}</p>}</li>)}
              </ol>}
            </div>}
          </li>)}
        </ul>}
      <div className="flex flex-wrap justify-between gap-2">
        <button className={secondary} disabled={disabled || offset === 0} onClick={() => void load(Math.max(0, offset - LIST_LIMIT))}>Précédent</button>
        <button className={secondary} disabled={disabled || items.length < LIST_LIMIT || offset >= 10000} onClick={() => void load(offset + LIST_LIMIT)}>Suivant</button>
      </div>
    </section>
  </div>;
}
