import { useEffect, useState, type FormEvent, type ReactNode } from "react";
import { useLocation, useNavigate } from "react-router-dom";
import { useAuth } from "@/lib/auth/AuthProvider";
import {
  cancelOfficialLive, getOfficialLiveContext, listOfficialLive, scheduleOfficialLive,
  type OfficialLiveContext, type OfficialLiveSession, type OfficialRole,
} from "../lib/officialLiveApi";
import { readableError } from "../lib/liveApi";

const dateFormatter = new Intl.DateTimeFormat("fr-CI", { dateStyle: "medium", timeStyle: "short" });
const statusLabels = { scheduled: "Programmée", live: "En direct", ended: "Terminée", cancelled: "Annulée" };
const field = "w-full rounded-xl border border-gray-200 bg-white px-3 py-2.5 text-sm";

function localDate(minutes: number) {
  const date = new Date(Date.now() + minutes * 60000);
  return new Date(date.getTime() - date.getTimezoneOffset() * 60000).toISOString().slice(0, 16);
}
function displayError(cause: unknown) {
  const message = readableError(cause);
  const messages: Record<string, string> = {
    E2_LIVE_OVERLAP: "Cette plage horaire est déjà occupée par un cours officiel.",
    E2_LIVE_INVALID_INPUT: "Vérifiez le titre, les horaires et l’année scolaire.",
    E2_LIVE_UNAVAILABLE: "Vous n’êtes pas habilité à effectuer cette opération.",
    E1_SLOT_SOURCE_UNAVAILABLE: "L’affectation officielle n’est plus disponible.",
  };
  return messages[message] ?? message;
}
function canJoin(item: OfficialLiveSession, role: OfficialRole) {
  const now = Date.now();
  return role !== "parent" && item.status !== "cancelled" && item.status !== "ended"
    && now >= Date.parse(item.startsAt) - 15 * 60000 && now < Date.parse(item.endsAt)
    && (role === "teacher" || item.status === "live");
}

function OfficialLivePanel({ role }: { role: OfficialRole }) {
  const navigate = useNavigate();
  const [context, setContext] = useState<OfficialLiveContext | null>(null);
  const [contextError, setContextError] = useState("");
  const [contextVersion, setContextVersion] = useState(0);
  const [child, setChild] = useState("");
  const [link, setLink] = useState("");
  const [title, setTitle] = useState("");
  const [starts, setStarts] = useState(() => localDate(30));
  const [ends, setEnds] = useState(() => localDate(90));
  const [items, setItems] = useState<OfficialLiveSession[]>([]);
  const [cursors, setCursors] = useState<(string | null)[]>([null]);
  const cursor = cursors[cursors.length - 1];
  const [next, setNext] = useState<string | null>(null);
  const [refresh, setRefresh] = useState(0);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const [success, setSuccess] = useState("");

  useEffect(() => {
    let alive = true;
    void getOfficialLiveContext().then((data) => {
      if (!alive) return;
      if (data.role !== role) throw new Error("Contexte utilisateur invalide.");
      setContext(data);
      setChild(data.children[0]?.id ?? "");
      setLink(data.courses[0]?.linkId ?? "");
      setContextError("");
    }).catch((cause) => {
      if (alive) { setContextError(displayError(cause)); setContext(null); }
    });
    return () => { alive = false; };
  }, [role, contextVersion]);

  useEffect(() => {
    if (!context || (role === "parent" && !child)) return;
    let alive = true;
    void listOfficialLive(role === "parent" ? child : null, cursor).then((result) => {
      if (!alive) return;
      if (result.role !== role) throw new Error("Contexte utilisateur invalide.");
      setItems(result.items);
      setNext(result.nextCursor);
      setError("");
    }).catch((cause) => {
      if (alive) { setError(displayError(cause)); setItems([]); setNext(null); }
    }).finally(() => { if (alive) setLoading(false); });
    return () => { alive = false; };
  }, [context, role, child, cursor, refresh]);

  function reload() {
    setLoading(true); setItems([]); setNext(null); setError("");
    setCursors([null]); setRefresh((value) => value + 1);
  }
  function reloadContext() {
    setContext(null); setContextError(""); setChild(""); setLink("");
    reload(); setContextVersion((value) => value + 1);
  }

  async function schedule(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const course = context?.courses.find((item) => item.linkId === link);
    if (role !== "teacher" || busy || !course) return;
    setBusy(true); setError(""); setSuccess("");
    try {
      const start = new Date(starts), end = new Date(ends);
      if (!Number.isFinite(start.getTime()) || !Number.isFinite(end.getTime()) || start <= new Date() || end <= start) {
        throw new Error("Vérifiez la date de début et la date de fin.");
      }
      await scheduleOfficialLive(course, title.trim() || course.courseTitle, start.toISOString(), end.toISOString());
      setTitle(""); setSuccess("Cours officiel programmé."); reload();
    } catch (cause) { setError(displayError(cause)); }
    finally { setBusy(false); }
  }
  async function cancel(item: OfficialLiveSession) {
    if (role !== "teacher" || busy || !window.confirm("Annuler cette séance officielle ?")) return;
    setBusy(true); setError(""); setSuccess("");
    try {
      await cancelOfficialLive(item.id); setSuccess("Séance annulée. La fermeture de la salle est traitée côté serveur."); reload();
    } catch (cause) { setError(displayError(cause)); }
    finally { setBusy(false); }
  }
  function changePage(newCursors: (string | null)[]) {
    setLoading(true); setError(""); setItems([]); setNext(null); setCursors(newCursors);
  }
  const noChild = role === "parent" && context && !context.children.length;

  return (
    <div className="space-y-5 pb-8">
      <section className="rounded-3xl bg-gradient-to-r from-blue-700 to-indigo-700 p-6 text-white shadow-sm sm:p-8">
        <h1 className="text-2xl font-extrabold sm:text-3xl">Cours en direct officiels</h1>
        <p className="mt-2 text-sm text-blue-50">
          {role === "teacher" ? "Programmez les séances de vos affectations scolaires." : role === "parent" ? "Suivez les cours de vos enfants, sans accès à la salle vidéo." : "Rejoignez les séances ouvertes par vos enseignants."}
        </p>
      </section>
      {contextError && <div role="alert" className="sn-card border-red-200 bg-red-50 p-4 text-sm text-red-800">
        {contextError} <button className="sn-btn-ghost" onClick={reloadContext}>Réessayer</button>
      </div>}
      {!context && !contextError && <div role="status" className="sn-card p-5 text-sm">Chargement du périmètre scolaire…</div>}
      {error && <div role="alert" className="sn-card border-red-200 bg-red-50 p-4 text-sm text-red-800">{error}</div>}
      {success && <div role="status" className="sn-card border-green-200 bg-green-50 p-4 text-sm text-green-800">{success}</div>}
      {role === "teacher" && context && (
        <section className="sn-card space-y-4 p-5">
          <h2 className="font-semibold text-gray-900">Programmer un cours officiel</h2>
          {!context.courses.length ? <p className="text-sm text-gray-500">Aucune affectation officielle active pour l’année scolaire en cours.</p> :
            <form onSubmit={(event) => void schedule(event)} className="space-y-4">
              <label className="block space-y-1"><span className="text-sm font-semibold">Établissement, classe et cours</span>
                <select className={field} value={link} disabled={busy} onChange={(event) => setLink(event.target.value)}>
                  {context.courses.map((course) => <option value={course.linkId} key={course.linkId}>{course.schoolName} — {course.className} — {course.courseTitle}</option>)}
                </select>
              </label>
              <label className="block space-y-1"><span className="text-sm font-semibold">Titre (facultatif)</span>
                <input className={field} value={title} maxLength={160} onChange={(event) => setTitle(event.target.value)} placeholder="Titre du cours" disabled={busy}/>
              </label>
              <div className="grid gap-4 sm:grid-cols-2">
                <label className="block space-y-1"><span className="text-sm font-semibold">Début</span><input className={field} type="datetime-local" value={starts} required disabled={busy} onChange={(event) => setStarts(event.target.value)}/></label>
                <label className="block space-y-1"><span className="text-sm font-semibold">Fin</span><input className={field} type="datetime-local" value={ends} required disabled={busy} onChange={(event) => setEnds(event.target.value)}/></label>
              </div>
              <button className="sn-btn-primary" type="submit" disabled={busy || !link}>{busy ? "En cours…" : "Programmer"}</button>
            </form>}
        </section>
      )}
      {role === "parent" && context && context.children.length > 0 && (
        <section className="sn-card p-5">
          <label className="block space-y-1"><span className="text-sm font-semibold">Enfant concerné</span>
            <select className={field} value={child} onChange={(event) => { setChild(event.target.value); reload(); }}>
              {context.children.map((person) => <option value={person.id} key={person.id}>{person.name} — {person.schoolName} — {person.className}</option>)}
            </select>
          </label>
        </section>
      )}
      {noChild && <section className="sn-card p-5 text-sm">Aucun enfant habilité dans l’année scolaire en cours.</section>}
      {context && !noChild && <section className="sn-card space-y-4 p-5">
        <div className="flex items-center justify-between gap-3">
          <h2 className="font-semibold text-gray-900">{role === "parent" ? "Séances de l’enfant" : "Mes séances officielles"}</h2>
          <button className="sn-btn-ghost" onClick={reload} disabled={loading || busy}>Actualiser</button>
        </div>
        {loading ? <p role="status" className="text-sm text-gray-500">Chargement des séances…</p> :
          items.length === 0 ? <p className="text-sm text-gray-500">Aucune séance officielle sur ce périmètre.</p> :
          <div className="grid gap-3 md:grid-cols-2">{items.map((item) => (
            <article key={item.id} className="rounded-2xl border border-gray-200 p-4 space-y-2">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <h3 className="font-semibold text-gray-900">{item.title}</h3>
                <span className={`rounded-full px-2 py-1 text-xs font-semibold ${item.status === "live" ? "bg-emerald-100 text-emerald-800" : "bg-slate-100 text-slate-700"}`}>{statusLabels[item.status]}</span>
              </div>
              <p className="text-sm text-gray-600">{item.schoolName} — {item.className}</p>
              <p className="text-sm text-gray-600">{item.courseTitle} • {item.teacherName}</p>
              <p className="text-sm text-gray-700">{dateFormatter.format(new Date(item.startsAt))} — {dateFormatter.format(new Date(item.endsAt))}</p>
              <div className="flex flex-wrap gap-2">
                {canJoin(item, role) && <button className="sn-btn-primary" disabled={busy} onClick={() => navigate(`/app/${role}/live/${item.id}?context=school`)}>{role === "teacher" ? item.status === "live" ? "Rejoindre" : "Ouvrir le cours" : "Rejoindre le cours"}</button>}
                {role === "teacher" && (item.status === "scheduled" || item.status === "live") && <button className="sn-btn-ghost" disabled={busy} onClick={() => void cancel(item)}>Annuler</button>}
                {role === "student" && item.status === "scheduled" && <p className="text-xs text-gray-500">En attente de l’ouverture par l’enseignant.</p>}
              </div>
            </article>
          ))}</div>}
        <div className="flex justify-end gap-2">
          <button className="sn-btn-ghost" disabled={loading || cursors.length === 1} onClick={() => changePage(cursors.slice(0, -1))}>Précédent</button>
          <button className="sn-btn-ghost" disabled={loading || !next} onClick={() => { if (next) changePage([...cursors, next]); }}>Suivant</button>
        </div>
      </section>}
    </div>
  );
}

/** Keep the historical page and its auto-resume behavior as the default. */
export function LiveScopePage({ legacy }: { legacy: ReactNode }) {
  const { user } = useAuth();
  const location = useLocation();
  const navigate = useNavigate();
  const role = user?.role;
  if (!user || user.isDemo || (role !== "teacher" && role !== "student" && role !== "parent")) return <>{legacy}</>;
  const official = new URLSearchParams(location.search).get("context") === "school";
  function choose(value: boolean) {
    const params = new URLSearchParams(location.search);
    if (value) params.set("context", "school"); else params.delete("context");
    navigate({ pathname: location.pathname, search: params.toString() }, { replace: true });
  }
  return <div className="space-y-4">
    <nav aria-label="Type de cours en direct" className="flex flex-wrap gap-2">
      <button type="button" aria-pressed={!official} className={!official ? "sn-btn-primary" : "sn-btn-ghost"} onClick={() => choose(false)}>Cours historiques</button>
      <button type="button" aria-pressed={official} className={official ? "sn-btn-primary" : "sn-btn-ghost"} onClick={() => choose(true)}>Cours officiels</button>
    </nav>
    {official ? <OfficialLivePanel key={user.id + role} role={role}/> : legacy}
  </div>;
}
