// SCHOOLNET — Administration locale, en lecture seule (S4-F).
import { useEffect, useState } from "react";
import { operationalR25Enabled } from "@/features/official-documents/lib/r25OperationalApi";
import { Link } from "react-router-dom";
import { useAuth } from "@/lib/auth/AuthProvider";
import { getLocalAdminSchools, type LocalAdminSchool } from "../lib/localSchoolAdministrationApi";
import LocalSchoolAdministrationPanel from "../components/LocalSchoolAdministrationPanel";

type SchoolState = { viewerId: string; rows: LocalAdminSchool[]; loading: boolean; error: string | null };

export default function LocalSchoolDashboard() {
  const { user, loading: authLoading } = useAuth();
  const viewerId = !authLoading && user?.role === "school_admin" && !user.isDemo ? user.id : "";
  const [state, setState] = useState<SchoolState>({ viewerId: "", rows: [], loading: true, error: null });
  const [selectedSchoolId, setSelectedSchoolId] = useState("");
  const [revision, setRevision] = useState(0);

  useEffect(() => {
    if (!viewerId) return;
    let cancelled = false;
    let pending = false;
    function load() {
      if (cancelled || pending) return;
      pending = true;
      setState({ viewerId, rows: [], loading: true, error: null });
      void getLocalAdminSchools(viewerId)
        .then(rows => { if (!cancelled) setState({ viewerId, rows, loading: false, error: null }); })
        .catch(() => { if (!cancelled) setState({ viewerId, rows: [], loading: false, error: "Impossible de charger vos établissements autorisés." }); })
        .finally(() => { pending = false; });
    }
    function onVisible() { if (document.visibilityState === "visible") load(); }
    load();
    const timer = window.setInterval(onVisible, 60000);
    window.addEventListener("focus", onVisible);
    document.addEventListener("visibilitychange", onVisible);
    return () => {
      cancelled = true;
      window.clearInterval(timer);
      window.removeEventListener("focus", onVisible);
      document.removeEventListener("visibilitychange", onVisible);
    };
  }, [viewerId, revision]);

  const isLoading = authLoading || (Boolean(viewerId) && (state.viewerId !== viewerId || state.loading));
  const error = state.viewerId === viewerId ? state.error : null;
  const visibleSchools = viewerId && state.viewerId === viewerId && !state.loading ? state.rows : [];
  const selectedSchool = visibleSchools.find(school => school.id === selectedSchoolId) ?? visibleSchools[0];

  return (
    <main className="space-y-6 pb-10">
      <header className="sn-card bg-gradient-to-r from-white via-blue-50 to-indigo-50 p-6 md:p-8">
        <p className="text-xs font-bold uppercase tracking-[0.15em] text-indigo-700">
          SCHOOLNET · Administration d'établissement
        </p>
        <h1 className="mt-2 text-2xl font-extrabold tracking-tight text-slate-950 md:text-3xl">
          Bienvenue dans votre espace
        </h1>
        <p className="mt-2 max-w-3xl text-sm leading-6 text-slate-600">
          Cet espace est indépendant de l'administration centrale SCHOOLNET.
          Vous ne pouvez consulter que les établissements auxquels votre compte est rattaché.
        </p>
      </header>

      <section className="sn-card space-y-3 p-5 md:p-6">
        <div className="flex flex-wrap items-center justify-between gap-3"><h2 className="text-lg font-bold text-slate-950">Mon établissement</h2><button type="button" disabled={isLoading} onClick={() => setRevision(value => value + 1)} className="sn-btn-ghost">Actualiser</button></div>
        {isLoading ? <p className="text-sm text-slate-600">Vérification des droits…</p> : null}
        {error && <p role="alert" className="rounded-xl bg-red-50 p-3 text-sm text-red-800">{error}</p>}
        {!isLoading && !error && visibleSchools.length === 0 && (
          <p className="rounded-xl bg-amber-50 p-4 text-sm text-amber-900">
            Aucun établissement actif n'est associé à ce compte.
            Contactez le Super Administrateur SCHOOLNET.
          </p>
        )}
        {visibleSchools.length > 1 && <label className="block text-sm font-semibold text-slate-700">
          Établissement administré
          <select value={selectedSchool?.id ?? ""} onChange={event => setSelectedSchoolId(event.target.value)} className="mt-1 block w-full rounded-xl border border-slate-200 bg-white px-3 py-2 text-sm">
            {visibleSchools.map(school => <option key={school.id} value={school.id}>{school.name} — {school.code}</option>)}
          </select>
        </label>}
        {selectedSchool && <article className="rounded-xl border border-slate-200 p-4">
          <p className="text-base font-bold text-slate-900">{selectedSchool.name}</p>
          <p className="mt-1 font-mono text-xs text-slate-500">{selectedSchool.code}</p>
          <p className="mt-2 text-xs font-semibold text-emerald-700">Accès local vérifié</p>
        </article>}

      </section>

      {selectedSchool && viewerId && <LocalSchoolAdministrationPanel key={viewerId + ":" + selectedSchool.id} schoolId={selectedSchool.id} viewerId={viewerId} />}

      <section className="sn-card space-y-3 p-5 md:p-6">
        <h2 className="text-lg font-bold text-slate-950">Modules scolaires</h2>
        <p className="text-sm leading-6 text-slate-600">
          Accédez aux modules scolaires autorisés pour votre établissement : classes, affectations,
          suivi pédagogique, évaluations, bulletins, emplois du temps et communication.
          Aucun accès global n'est attribué à ce compte.
        </p>
        <div className="flex flex-wrap gap-3">
          <Link to="/app/school/classes" className="sn-btn-ghost inline-flex">
            Consulter mes classes
          </Link>
          <Link to="/app/school/teachers" className="sn-btn-ghost inline-flex">
            Consulter mes enseignants
          </Link>
          <Link to="/app/school/students" className="sn-btn-ghost inline-flex">
            Consulter mes élèves
          </Link>
          <Link to="/app/school/assignments" className="sn-btn-ghost inline-flex">
            Consulter les affectations
          </Link>
          <Link to="/app/school/attendance" className="sn-btn-ghost inline-flex">
            Présences officielles
          </Link>
          <Link to="/app/school/report-readiness" className="sn-btn-ghost inline-flex">
            {operationalR25Enabled() ? "Bulletins" : "Préparation des bulletins · S4-D.2"}
          </Link>
          {!operationalR25Enabled() && <Link to="/app/school/report-specimen" className="sn-btn-ghost inline-flex">
            Maquette de bulletin · S4-D.3
          </Link>}
          <Link to="/app/school/pedagogy" className="sn-btn-primary inline-flex">
            Pilotage pédagogique · S4-A
          </Link>
          <Link to="/app/school/courses" className="sn-btn-ghost inline-flex">
            Cours officiels · S4-B.1
          </Link>
          <Link to="/app/school/official-general-averages" className="sn-btn-ghost inline-flex">
            Moyennes générales · S4-C.4
          </Link>
          <Link to="/app/profile" className="sn-btn-ghost inline-flex">
            Consulter mon profil
          </Link>
          <Link to="/app/school/timetable" className="sn-btn-ghost inline-flex">Emplois du temps</Link>
          <Link to="/app/school/messages" className="sn-btn-ghost inline-flex">Messagerie scolaire</Link>
          <Link to="/app/school/class-feed" className="sn-btn-ghost inline-flex">Fil de classe</Link>
        </div>
      </section>
    </main>
  );
}
