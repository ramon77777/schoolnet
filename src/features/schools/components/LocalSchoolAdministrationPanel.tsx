import { useEffect, useRef, useState } from "react";
import { Link } from "react-router-dom";
import {
  auditActionLabel, getLocalAdministration, localAuditCsv, LOCAL_AUDIT_LIMIT,
  type LocalAdministration,
} from "../lib/localSchoolAdministrationApi";

type ReadState = { key: string; data: LocalAdministration | null; loading: boolean; error: boolean };
const empty = (key: string): ReadState => ({ key, data: null, loading: true, error: false });
const dateFormat = new Intl.DateTimeFormat("fr-FR", {
  dateStyle: "medium", timeStyle: "short", timeZone: "Africa/Abidjan",
});

export default function LocalSchoolAdministrationPanel({ schoolId, viewerId }: { schoolId: string; viewerId: string }) {
  const key = viewerId + ":" + schoolId;
  const [state, setState] = useState<ReadState>(() => empty(key));
  const active = useRef(false);
  const request = useRef(0);
  const [exporting, setExporting] = useState(false);

  useEffect(() => {
    active.current = true;
    const current = ++request.current;
    void getLocalAdministration(schoolId)
      .then(data => { if (active.current && current === request.current) setState({ key, data, loading: false, error: false }); })
      .catch(() => { if (active.current && current === request.current) setState({ key, data: null, loading: false, error: true }); });
    return () => { active.current = false; request.current++; };
  }, [key, schoolId]);

  // Never paint data for an earlier identity or school, even before effect cleanup.
  const current = state.key === key ? state : empty(key);
  const data = current.data;

  function exportAudit() {
    if (!data || exporting) return;
    const currentRequest = ++request.current;
    setExporting(true);
    // Revalidate authorization before returning even a small local CSV.
    void getLocalAdministration(schoolId).then(fresh => {
      if (!active.current || currentRequest !== request.current) return;
      setState({ key, data: fresh, loading: false, error: false });
      const blob = new Blob([localAuditCsv(fresh.recentAudit)], { type: "text/csv;charset=utf-8" });
      const url = URL.createObjectURL(blob);
      const anchor = document.createElement("a");
      anchor.href = url;
      anchor.download = "schoolnet-journal-administratif.csv";
      anchor.click();
      window.setTimeout(() => URL.revokeObjectURL(url), 1000);
    }).catch(() => {
      if (active.current && currentRequest === request.current) setState({ key, data: null, loading: false, error: true });
    }).finally(() => {
      if (active.current && currentRequest === request.current) setExporting(false);
    });
  }

  return (
    <section aria-labelledby="local-admin-title" className="sn-card space-y-5 p-5 md:p-6">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h2 id="local-admin-title" className="text-lg font-bold text-slate-950">Administration locale</h2>
          <p className="mt-1 text-sm text-slate-600">Paramètres et journal de votre établissement, en consultation.</p>
        </div>
      </div>
      {current.loading && <p role="status" className="text-sm text-slate-600">Vérification des droits et chargement des paramètres…</p>}
      {current.error && <p role="alert" className="rounded-xl bg-red-50 p-4 text-sm text-red-800">Accès non confirmé ou service indisponible. Aucune donnée administrative n’est affichée. Actualisez ou contactez l’administration SCHOOLNET.</p>}
      {data && <>
        <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-3">
          <article className="rounded-xl border border-slate-200 p-4">
            <p className="text-xs font-semibold text-slate-500">Coordonnées</p>
            <p className="mt-2 break-all font-semibold text-slate-900">{data.school.contact_email || "E-mail non renseigné"}</p>
            <p className="mt-2 text-xs text-slate-600">{data.school.code} · Établissement actif</p>
          </article>
          <article className="rounded-xl border border-slate-200 p-4">
            <p className="text-xs font-semibold text-slate-500">Responsables</p>
            <p className="mt-2 text-2xl font-bold text-slate-900">{data.activeAdminMemberships}</p>
            <p className="mt-1 text-xs text-slate-600">Rattachements de responsables actifs</p>
          </article>
          <article className="rounded-xl border border-slate-200 p-4">
            <p className="text-xs font-semibold text-slate-500">Année scolaire en cours</p>
            <p className="mt-2 font-semibold text-slate-900">{data.catalog.school_years.filter(year => year.is_current).map(year => year.name).join(" · ") || "Non définie"}</p>
            <Link to="/app/school/grading-settings" className="mt-2 inline-block text-xs font-semibold text-blue-700">Périodes et coefficients</Link>
          </article>
        </div>
        <div className="grid gap-4 md:grid-cols-2">
          <article className="rounded-xl border border-slate-200 p-4">
            <h3 className="font-bold text-slate-900">Années disponibles</h3>
            {data.catalog.school_years.length ? <ul className="mt-2 max-h-56 space-y-1 overflow-auto text-sm text-slate-700">
              {data.catalog.school_years.map(year => <li key={year.id} className="flex items-center justify-between gap-2 rounded-lg bg-slate-50 px-3 py-2">
                <span>{year.name}</span>{year.is_current && <span className="text-xs font-semibold text-emerald-700">En cours</span>}
              </li>)}
            </ul> : <p className="mt-2 text-sm text-slate-500">Aucune année disponible.</p>}
          </article>
          <article className="rounded-xl border border-slate-200 p-4">
            <h3 className="font-bold text-slate-900">Niveaux du catalogue scolaire</h3>
            {data.catalog.levels.length ? <div className="mt-2 flex max-h-56 flex-wrap gap-2 overflow-auto">
              {data.catalog.levels.map(level => <span key={level.id} className="rounded-lg bg-slate-50 px-3 py-2 text-sm text-slate-700">{level.name}</span>)}
            </div> : <p className="mt-2 text-sm text-slate-500">Aucun niveau disponible.</p>}
            <Link to="/app/school/classes" className="mt-3 inline-block text-xs font-semibold text-blue-700">Consulter les classes</Link>
          </article>
        </div>
        <div className="rounded-xl border border-slate-200 p-4">
          <div className="flex flex-wrap items-center justify-between gap-2">
            <div>
              <h3 className="font-bold text-slate-900">Journal administratif</h3>
              <p className="mt-1 text-xs text-slate-500">Jusqu’aux {LOCAL_AUDIT_LIMIT} événements les plus récents, sans identité ni données personnelles.</p>
            </div>
            <button type="button" disabled={!data.recentAudit.length || exporting} onClick={exportAudit} className="sn-btn-ghost text-xs">{exporting ? "Vérification…" : "Exporter le journal (CSV)"}</button>
          </div>
          {data.recentAudit.length ? <ul className="mt-3 max-h-80 divide-y divide-slate-100 overflow-auto">
            {data.recentAudit.map((event, index) => <li key={event.created_at + ":" + index} className="flex flex-wrap items-center justify-between gap-2 py-2.5 text-sm">
              <span className="text-slate-800">{auditActionLabel(event.action)}</span>
              <time dateTime={event.created_at} className="text-xs text-slate-500">{dateFormat.format(new Date(event.created_at))}</time>
            </li>)}
          </ul> : <p className="mt-3 text-sm text-slate-500">Aucun événement administratif enregistré.</p>}
        </div>
        <p className="text-xs text-slate-500">Les coordonnées et les habilitations sont gérées par l’administration centrale. Les inscriptions ne sont pas modifiables ici.</p>
      </>}
    </section>
  );
}
