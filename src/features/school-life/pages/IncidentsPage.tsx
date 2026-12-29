import { useCallback, useEffect, useRef, useState, type FormEvent } from "react";
import { Navigate } from "react-router-dom";
import { useAuth } from "@/lib/auth/AuthProvider";
import { IncidentCasePanel } from "../components/IncidentCasePanel";
import { INSTRUCTION_RELEASED } from "../lib/instructionRelease";
import { IncidentEvidencePanel } from "../components/IncidentEvidencePanel";
import { INCIDENTS_RELEASED } from "../lib/incidentsRelease";
import {
  applyIncidentCommand, getIncidentHistory, getIncidentRoster, listIncidents, incidentError,
  type Incident, type IncidentCommand, type IncidentEvent, type IncidentSeverity, type IncidentState, type RosterEntry,
} from "../api/incidentsApi";

const status: Record<IncidentState, { label: string; classes: string }> = {
  draft: { label: "Brouillon", classes: "bg-slate-100 text-slate-700" },
  submitted: { label: "À traiter", classes: "bg-blue-50 text-blue-800" },
  returned: { label: "À corriger", classes: "bg-amber-50 text-amber-800" },
  taken_in_charge: { label: "Pris en charge", classes: "bg-emerald-50 text-emerald-800" },
};
const actions = { create: "Brouillon créé", edit: "Correction enregistrée", submit: "Transmis à la direction", return: "Retourné pour correction", take_charge: "Pris en charge par la direction" };
const field = "w-full min-w-0 rounded-xl border border-slate-200 bg-white px-3 py-2 text-sm text-slate-900 focus:outline-none focus:ring-2 focus:ring-blue-500 disabled:opacity-60";
const primary = "rounded-xl bg-blue-600 px-4 py-2 text-sm font-semibold text-white hover:bg-blue-700 disabled:opacity-50";
const secondary = "rounded-xl border border-slate-200 bg-white px-4 py-2 text-sm font-semibold text-slate-700 hover:bg-slate-50 disabled:opacity-50";
const danger = "rounded-xl border border-amber-300 bg-amber-50 px-4 py-2 text-sm font-semibold text-amber-900 disabled:opacity-50";
const label = "block min-w-0 space-y-1 text-sm font-medium text-slate-700";
const today = () => new Date().toISOString().slice(0, 10);
const dateLabel = (value: string) => new Intl.DateTimeFormat("fr-FR", { dateStyle: "medium", timeZone: "UTC" }).format(new Date(value));
const timeLabel = (value: string) => new Intl.DateTimeFormat("fr-FR", { dateStyle: "medium", timeStyle: "short", timeZone: "Africa/Abidjan" }).format(new Date(value));

const LIST_LIMIT = 50;
const ROSTER_LIMIT = 100;
type Editor = { id: string; existing: Incident | null; assignment: string; date: string; body: string };

export default function IncidentsPage() {
  const { user } = useAuth();
  if (!INCIDENTS_RELEASED || !user || user.isDemo || !["teacher", "school_admin"].includes(user.role)) {
    return <Navigate to="/app/forbidden" replace />;
  }
  return <IncidentWorkspace key={user.id + ":" + user.role} teacher={user.role === "teacher"} />;
}

function IncidentWorkspace({ teacher }: { teacher: boolean }) {
  const [items, setItems] = useState<Incident[]>([]);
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
  const [review, setReview] = useState<{ item: Incident; reason: string } | null>(null);
  const [history, setHistory] = useState<{ id: string; events: IncidentEvent[] | null } | null>(null);
  const [detail, setDetail] = useState<string | null>(null);
  const [confirm, setConfirm] = useState<{ item: Incident; action: "submit" | "take_charge"; severity: IncidentSeverity | "" } | null>(null);

  const clearPrivate = useCallback(() => {
    historyEpoch.current++;
    rosterEpoch.current++;
    setItems([]);
    setDetail(null);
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
      const data = await listIncidents(page, LIST_LIMIT);
      if (epoch.current === request) {
        setItems(data);
        setOffset(page);
      }
    } catch (e) {
      if (epoch.current === request) setError(incidentError(e));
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
      const data = await getIncidentRoster(page, ROSTER_LIMIT);
      if (rosterEpoch.current === request) {
        setRoster(data);
        setRosterOffset(page);
      }
    } catch (e) {
      if (rosterEpoch.current === request) { setEditor(null); setError(incidentError(e)); }
    } finally {
      if (rosterEpoch.current === request) setRosterLoading(false);
    }
  }
  function openNew() {
    setNotice(""); setError(""); setReview(null); setConfirm(null); setDetail(null);
    setEditor({ id: crypto.randomUUID(), existing: null, assignment: "", date: today(), body: "" });
    void loadRoster(0);
  }
  function openEdit(item: Incident) {
    setNotice(""); setError(""); setReview(null); setConfirm(null); setDetail(null);
    setEditor({ id: item.id, existing: item, assignment: item.student_assignment_id, date: item.occurred_on, body: item.body });
  }

  async function mutate(command: IncidentCommand) {
    if (busyRef.current) return;
    busyRef.current = true;
    setBusy(true); setError(""); setNotice("");
    try {
      await applyIncidentCommand(command);
      await load(0);
      setNotice(actions[command.action]);
    } catch (e) {
      const message = incidentError(e);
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
    const content = { occurred_on: editor.date, body: editor.body };
    void mutate(editor.existing
      ? { action: "edit", id: editor.id, version: editor.existing.row_version, ...content }
      : { action: "create", id: editor.id, assignment_id: editor.assignment, ...content });
  }
  async function openHistory(item: Incident) {
    if (history?.id === item.id) { historyEpoch.current++; setHistory(null); return; }
    const request = ++historyEpoch.current;
    setHistory({ id: item.id, events: null });
    setError("");
    try {
      const events = await getIncidentHistory(item.id);
      if (historyEpoch.current === request) setHistory({ id: item.id, events });
    } catch (e) {
      if (historyEpoch.current === request) {
        await load(offset);
        setError(incidentError(e));
      }
    }
  }
  const selected = editor && !editor.existing ? roster.find(r => r.assignment_id === editor.assignment) : undefined;
  const formOpen = Boolean(editor || review || confirm);
  const severityLabels: Record<IncidentSeverity, string> = { low: "Faible", moderate: "Modérée", high: "Élevée" };
  const disabled = loading || busy || formOpen;

  return <div className="space-y-4">
    <header className="sn-card p-5 sm:p-6 bg-gradient-to-br from-sky-50 to-indigo-50">
      <p className="text-xs font-semibold uppercase tracking-wide text-indigo-700">Vie scolaire</p>
      <div className="mt-2 flex flex-wrap items-start justify-between gap-3">
        <div>
          <h1 className="text-xl font-bold text-slate-900 sm:text-2xl">Incidents scolaires</h1>
          <p className="mt-1 text-sm text-slate-600">{teacher
            ? "Déclarez un fait précis concernant un élève et transmettez-le à la direction."
            : "Examinez les incidents transmis par les enseignants, classez leur gravité et prenez en charge les dossiers."}</p>
          <p className="mt-1 text-xs text-slate-600">Données internes. Aucune sanction automatique ni communication aux familles.</p>
        </div>
        <div className="flex flex-wrap gap-2">
          <button type="button" className={secondary} disabled={disabled} onClick={() => { setNotice(""); void load(offset); }}>Actualiser</button>
          {teacher && <button type="button" className={primary} disabled={disabled} onClick={openNew}>Nouvel incident</button>}
        </div>
      </div>
    </header>
    {error && <div role="alert" className="sn-card border-red-200 bg-red-50 p-4 text-sm text-red-800">{error}</div>}
    {notice && <div role="status" className="sn-card border-emerald-200 bg-emerald-50 p-4 text-sm text-emerald-800">{notice}</div>}
    {editor && <form className="sn-card space-y-4 p-4 sm:p-6" onSubmit={save}>
      <h2 className="text-lg font-semibold text-slate-900">{editor.existing ? "Modifier le brouillon" : "Nouvel incident"}</h2>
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
        <label className={label}>Date du fait
          <input aria-label="Date du fait" className={field} type="date" required min={selected?.starts_on} max={selected && selected.ends_on < today() ? selected.ends_on : today()} value={editor.date} disabled={busy} onChange={e => setEditor({ ...editor, date: e.target.value })} />
        </label>
      </div>
      {editor.existing?.review_reason && <p className="rounded-lg bg-amber-50 p-3 text-sm text-amber-900"><strong>Motif du retour : </strong>{editor.existing.review_reason}</p>}
      <label className={label}>Description du fait
        <textarea aria-label="Description du fait" className={field} rows={4} required minLength={3} maxLength={2000} value={editor.body} disabled={busy} onChange={e => setEditor({ ...editor, body: e.target.value })} placeholder="Décrivez un fait précis et observable." />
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
      <h2 className="text-lg font-semibold">{confirm.action === "take_charge" ? "Prise en charge de l’incident" : "Transmission à la direction"}</h2>
      <p className="text-sm text-slate-700">{confirm.item.student_name} — {confirm.action === "take_charge"
        ? "La prise en charge vous attribue ce dossier. Choisissez sa gravité ; aucune sanction n’est à prononcer ici."
        : "Le brouillon sera consultable par la direction et ne sera plus modifiable sans retour pour correction."}</p>
      {confirm.action === "take_charge" && <label className={label}>Gravité
        <select aria-label="Gravité" className={field} required value={confirm.severity} disabled={busy} onChange={e => setConfirm({ ...confirm, severity: e.target.value as IncidentSeverity | "" })}>
          <option value="">Choisir la gravité</option><option value="low">Faible</option><option value="moderate">Modérée</option><option value="high">Élevée</option>
        </select>
      </label>}
      <div className="flex flex-wrap gap-2">
        <button className={primary} disabled={busy || (confirm.action === "take_charge" && !confirm.severity)} onClick={() => {
          if (confirm.action === "take_charge" && confirm.severity) void mutate({ action: "take_charge", id: confirm.item.id, version: confirm.item.row_version, severity: confirm.severity });
          else if (confirm.action === "submit") void mutate({ action: "submit", id: confirm.item.id, version: confirm.item.row_version });
        }}>{confirm.action === "take_charge" ? "Confirmer la prise en charge" : "Confirmer la transmission"}</button>
        <button className={secondary} disabled={busy} onClick={() => setConfirm(null)}>Annuler</button>
      </div>
    </section>}
    <section className="sn-card p-4 sm:p-5 space-y-3">
      <div className="flex flex-wrap justify-between gap-2">
        <h2 className="text-lg font-semibold text-slate-900">{teacher ? "Mes incidents" : "Incidents transmis"}</h2>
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
            <p className="text-sm font-semibold text-slate-700">Fait du {dateLabel(item.occurred_on)}</p>
            <p className="whitespace-pre-wrap break-words text-sm text-slate-800">{item.body}</p>
            {!teacher && <p className="text-xs text-slate-500">Enseignant : {item.author_name}</p>}
            {!teacher && item.state === "taken_in_charge" && item.severity && <div className="flex flex-wrap gap-x-4 gap-y-1 text-sm text-slate-700">
              <span>Gravité : <strong>{severityLabels[item.severity]}</strong></span>
              <span>Responsable : {item.responsible_name || "—"}</span>
            </div>}
            {item.review_reason && <p className="rounded-lg bg-amber-50 p-3 text-sm text-amber-900"><strong>Motif du retour : </strong>{item.review_reason}</p>}
            {!item.year_current && <p className="text-xs text-slate-500">Année antérieure : consultation uniquement.</p>}
            <div className="flex flex-wrap gap-2">
              {teacher && item.year_current && (item.state === "draft" || item.state === "returned") && <button className={secondary} disabled={disabled} onClick={() => openEdit(item)}>Modifier</button>}
              {teacher && item.year_current && item.state === "draft" && <button className={primary} disabled={disabled} onClick={() => setConfirm({ item, action: "submit", severity: "" })}>Transmettre</button>}
              {!teacher && item.year_current && item.state === "submitted" && <>
                <button className={primary} disabled={disabled} onClick={() => { setDetail(null); setConfirm({ item, action: "take_charge", severity: "" }); }}>Prendre en charge</button>
                <button className={danger} disabled={disabled} onClick={() => { setDetail(null); setReview({ item, reason: "" }); }}>Retourner pour correction</button>
              </>}
              {!teacher && item.year_current && item.state === "taken_in_charge" && <button className={secondary} disabled={disabled} aria-expanded={detail === item.id} onClick={() => setDetail(detail === item.id ? null : item.id)}>{detail === item.id ? "Fermer les détails" : "Détails du dossier"}</button>}
              <button className={secondary} disabled={disabled} aria-expanded={history?.id === item.id} onClick={() => void openHistory(item)}>{history?.id === item.id ? "Fermer l’historique" : "Historique"}</button>
            </div>
            {!INSTRUCTION_RELEASED && !teacher && item.year_current && item.state === "taken_in_charge" && detail === item.id && <IncidentEvidencePanel key={item.id} incidentId={item.id} onScopeLost={() => void load(offset)} />}
            {INSTRUCTION_RELEASED && !teacher && item.year_current && item.state === "taken_in_charge" && detail === item.id && <IncidentCasePanel key={item.id} incident={item} onScopeLost={() => void load(offset)} />}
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
