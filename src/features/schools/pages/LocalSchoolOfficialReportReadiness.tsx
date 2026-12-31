import { useEffect, useState } from "react";
import { canOpenPublicationPilot } from "@/features/official-documents/lib/hostedPublicationApi";
import { operationalR25Enabled } from "@/features/official-documents/lib/r25OperationalApi";
import { Link } from "react-router-dom";
import { useAuth } from "@/lib/auth/AuthProvider";
import {
  getAdminSchools, getActiveSchoolAdmins, type SchoolRecord,
} from "@/features/schools/lib/schoolManagementApi";
import { filterSchoolsForLocalAdmin } from "@/features/schools/lib/schoolPedagogyOverview";
import {
  getLocalSchoolClasses, type LocalSchoolClass,
} from "@/features/schools/lib/schoolClassesApi";
import { getSchoolGradeConfiguration } from "@/features/schools/lib/schoolGradeConfigurationApi";
import type { SchoolGradeConfig } from "@/features/schools/lib/schoolGradeConfigurationModel";
import {
  readOfficialReportReadiness, isOfficialReportReadinessPending,
} from "@/features/schools/lib/schoolOfficialReportReadinessApi";
import {
  reportReadinessLabel, type OfficialReportReadiness,
  type OfficialReportScope,
} from "@/features/schools/lib/schoolOfficialReportReadinessModel";

type LoadState = "idle" | "loading" | "ready" | "pending" | "error";

function SummaryItem({ title, value, description }: {
  title: string;
  value: number | string;
  description: string;
}) {
  return <article className="rounded-xl border border-slate-200 bg-white p-4 shadow-sm">
    <p className="text-xs font-bold uppercase tracking-wide text-slate-500">{title}</p>
    <p className="mt-2 text-3xl font-extrabold tabular-nums text-slate-950">{value}</p>
    <p className="mt-1 text-xs leading-5 text-slate-500">{description}</p>
  </article>;
}

export default function LocalSchoolOfficialReportReadiness() {
  const auth = useAuth();
  const key = !auth.loading && auth.user?.id && auth.user.role === "school_admin" && !auth.user.isDemo
    ? auth.user.id : "unauthorized";
  return <ReportReadiness key={key} user={auth.user} loading={auth.loading} />;
}

function ReportReadiness({ user, loading: authLoading }: Pick<ReturnType<typeof useAuth>, "user" | "loading">) {
  const allowed = Boolean(
    !authLoading && user?.id && !user.isDemo && user.role === "school_admin",
  );
  const [schools, setSchools] = useState<SchoolRecord[]>([]);
  const [schoolsFor, setSchoolsFor] = useState("");
  const [schoolId, setSchoolId] = useState("");
  const [schoolsError, setSchoolsError] = useState(false);
  const [classes, setClasses] = useState<LocalSchoolClass[]>([]);
  const [configuration, setConfiguration] = useState<SchoolGradeConfig | null>(null);
  const [catalogFor, setCatalogFor] = useState("");
  const [catalogState, setCatalogState] = useState<LoadState>("idle");
  const [yearId, setYearId] = useState("");
  const [classId, setClassId] = useState("");
  const [periodId, setPeriodId] = useState("");
  const [revision, setRevision] = useState(0);
  const [readiness, setReadiness] = useState<OfficialReportReadiness | null>(null);
  const [readinessFor, setReadinessFor] = useState("");
  const [readinessState, setReadinessState] = useState<LoadState>("idle");

  const visibleSchools = allowed && schoolsFor === user?.id ? schools : [];
  const selectedSchool = visibleSchools.find(row => row.id === schoolId) ?? null;
  const catalogKey = selectedSchool && user?.id
    ? [user.id, selectedSchool.id, revision].join("|") : "";

  useEffect(() => {
    if (!allowed || !user?.id) return;
    const uid = user.id;
    let cancelled = false;
    void Promise.all([getAdminSchools(), getActiveSchoolAdmins()])
      .then(([list, memberships]) => {
        if (cancelled) return;
        const authorized = filterSchoolsForLocalAdmin(list, memberships, uid);
        setSchools(authorized);
        setSchoolsFor(uid);
        setSchoolId(old => authorized.some(item => item.id === old)
          ? old : (authorized[0]?.id ?? ""));
        setSchoolsError(false);
      })
      .catch(() => {
        if (cancelled) return;
        setSchools([]); setSchoolsFor(uid); setSchoolId("");
        setSchoolsError(true);
      });
    return () => { cancelled = true; };
  }, [allowed, user?.id]);

  useEffect(() => {
    if (!selectedSchool || !catalogKey) return;
    const id = selectedSchool.id;
    const key = catalogKey;
    let cancelled = false;
    void Promise.all([
      getLocalSchoolClasses(id),
      getSchoolGradeConfiguration(id),
    ]).then(([classRows, gradeConfig]) => {
      if (cancelled) return;
      if (gradeConfig.schoolId !== id ||
        classRows.some(row => row.school_id !== id || !row.school_year_id)) {
        throw new Error("Catalogue scolaire hors établissement.");
      }
      setClasses(classRows);
      setConfiguration(gradeConfig);
      setCatalogFor(key);
      setCatalogState("ready");
    }).catch(() => {
      if (cancelled) return;
      setClasses([]); setConfiguration(null); setCatalogFor(key);
      setCatalogState("error");
    });
    return () => { cancelled = true; };
  }, [selectedSchool, catalogKey]);

  const catalogReady = Boolean(
    selectedSchool && catalogFor === catalogKey &&
    catalogState === "ready" && configuration?.schoolId === schoolId,
  );
  const current = catalogReady ? configuration : null;
  const currentYearId = current?.years.some(row => row.id === yearId)
    ? yearId : (current?.years[0]?.id ?? "");
  const availableClasses = catalogReady
    ? classes.filter(row => row.school_year_id === currentYearId) : [];
  const currentClassId = availableClasses.some(row => row.id === classId)
    ? classId : (availableClasses[0]?.id ?? "");
  const availablePeriods = current?.periods.filter(
    row => row.schoolYearId === currentYearId,
  ) ?? [];
  const currentPeriodId = availablePeriods.some(row => row.id === periodId)
    ? periodId : (availablePeriods[0]?.id ?? "");
  const previewKey = catalogReady && currentYearId && currentClassId && currentPeriodId
    ? [catalogKey, currentYearId, currentClassId, currentPeriodId].join("|") : "";

  useEffect(() => {
    if (!previewKey || !selectedSchool) return;
    const key = previewKey;
    const scope: OfficialReportScope = {
      schoolId: selectedSchool.id,
      schoolYearId: currentYearId,
      classId: currentClassId,
      periodId: currentPeriodId,
    };
    let cancelled = false;
    void readOfficialReportReadiness(scope).then(result => {
      if (cancelled) return;
      setReadiness(result); setReadinessFor(key); setReadinessState("ready");
    }).catch(error => {
      if (cancelled) return;
      setReadiness(null); setReadinessFor(key);
      setReadinessState(isOfficialReportReadinessPending(error) ? "pending" : "error");
    });
    return () => { cancelled = true; };
  }, [previewKey, selectedSchool, currentYearId, currentClassId, currentPeriodId]);

  const shown = readinessState === "ready" && readinessFor === previewKey &&
    readiness?.schoolId === selectedSchool?.id ? readiness : null;
  const waitingForService = readinessFor === previewKey && readinessState === "pending";
  const serviceError = readinessFor === previewKey && readinessState === "error";
  const awaitingResult = previewKey && readinessFor !== previewKey;

  return <main className="space-y-5 pb-10">
    <header className="sn-card bg-gradient-to-r from-white via-blue-50 to-indigo-100 p-6 md:p-8">
      <p className="text-xs font-extrabold uppercase tracking-widest text-indigo-700">
        SCHOOLNET V2 · S4-D.2 · BULLETINS OFFICIELS
      </p>
      <h1 className="mt-2 text-2xl font-extrabold tracking-tight text-slate-950 md:text-3xl">
        {operationalR25Enabled() ? "Bulletins scolaires" : "Préparation des bulletins officiels"}
      </h1>
      <p className="mt-2 max-w-3xl text-sm leading-6 text-slate-700">
        Contrôlez la complétude du programme, des coefficients et des évaluations
        avant toute décision de génération. Aucun bulletin n'est créé ou publié ici.
      </p>
      <div className="mt-4 flex flex-wrap gap-2">
        <Link to="/app/school/official-general-averages" className="sn-btn-ghost">Configurer le programme et les moyennes</Link>
        <Link to="/app/school/grading-settings" className="sn-btn-ghost">Périodes et coefficients</Link>
        {!operationalR25Enabled() && <Link to="/app/school/report-specimen" className="sn-btn-ghost">Voir la maquette fictive · S4-D.3</Link>}
        <Link to="/app/school/dashboard" className="sn-btn-ghost">← Mon établissement</Link>
      </div>
    </header>

    {!authLoading && !allowed &&
      <p role="alert" className="sn-card p-5 text-red-700">
        Accès réservé aux responsables d'établissement autorisés.
      </p>}

    {allowed && <section className="sn-card space-y-3 p-5">
      <label htmlFor="report-school" className="block text-sm font-semibold text-slate-800">
        Établissement administré
      </label>
      <select id="report-school" className="sn-input w-full md:max-w-xl"
        value={selectedSchool?.id ?? ""} disabled={schoolsFor !== user?.id || !visibleSchools.length}
        onChange={event => {
          setSchoolId(event.target.value);
          setYearId(""); setClassId(""); setPeriodId(""); setRevision(value => value + 1);
        }}>
        {!visibleSchools.length && <option value="">Aucun établissement autorisé</option>}
        {visibleSchools.map(s => <option key={s.id} value={s.id}>{s.name} — {s.code}</option>)}
      </select>
      {schoolsFor !== user?.id && <p role="status">Vérification des habilitations…</p>}
      {schoolsError && <p role="alert" className="text-sm text-red-700">
        Impossible de vérifier les établissements autorisés.
      </p>}
      {!schoolsError && schoolsFor === user?.id && !visibleSchools.length &&
        <p role="status">Aucun établissement actif autorisé.</p>}
    </section>}

    {selectedSchool && <>
      <section className="sn-card space-y-4 p-5">
        <div className="flex flex-wrap items-center justify-between gap-3">
          <h2 className="text-lg font-bold text-slate-950">Périmètre du bulletin</h2>
          <button type="button" className="sn-btn-ghost"
            onClick={() => setRevision(value => value + 1)}>↻ Actualiser</button>
        </div>
        {catalogFor !== catalogKey && <p role="status">Chargement du référentiel scolaire…</p>}
        {catalogFor === catalogKey && catalogState === "error" &&
          <p role="alert" className="text-red-700">
            Catalogue indisponible ou accès révoqué. Aucun bulletin n'est préparé.
          </p>}
        {catalogReady && current && <>
          <div className="grid gap-3 md:grid-cols-3">
            <label className="space-y-2 text-sm font-semibold text-slate-700">
              <span className="block">Année scolaire</span>
              <select className="sn-input w-full" aria-label="Année scolaire" value={currentYearId}
                onChange={event => { setYearId(event.target.value); setClassId(""); setPeriodId(""); setRevision(value => value + 1); }}>
                {current.years.map(y => <option key={y.id} value={y.id}>{y.name}</option>)}
              </select>
            </label>
            <label className="space-y-2 text-sm font-semibold text-slate-700">
              <span className="block">Classe officielle</span>
              <select className="sn-input w-full" aria-label="Classe officielle"
                value={currentClassId} disabled={!availableClasses.length}
                onChange={event => { setClassId(event.target.value); setRevision(value => value + 1); }}>
                {!availableClasses.length && <option value="">Aucune classe</option>}
                {availableClasses.map(c => <option key={c.id} value={c.id}>{c.name}</option>)}
              </select>
            </label>
            <label className="space-y-2 text-sm font-semibold text-slate-700">
              <span className="block">Période</span>
              <select className="sn-input w-full" aria-label="Période officielle"
                value={currentPeriodId} disabled={!availablePeriods.length}
                onChange={event => { setPeriodId(event.target.value); setRevision(value => value + 1); }}>
                {!availablePeriods.length && <option value="">Aucune période</option>}
                {availablePeriods.map(p => <option key={p.id} value={p.id}>
                  {p.name} ({p.code})</option>)}
              </select>
            </label>
          </div>
          {(!currentYearId || !currentClassId || !currentPeriodId) &&
            <p role="status" className="rounded-xl border border-amber-200 bg-amber-50 p-4 text-sm text-amber-900">
              Année, classe ou période manquante. La préparation du bulletin est indisponible.
            </p>}
        </>}
      </section>

      {Boolean(previewKey) && <>
        {awaitingResult && <p role="status" className="sn-card p-5">
          Vérification des moyennes officielles et de leur complétude…
        </p>}
        {waitingForService && <p role="status" className="sn-card border border-amber-200 p-5 text-amber-900">
          Le service SQL de synthèse des bulletins V2 attend son activation.
          Aucune note ni moyenne ne sera reconstituée dans le navigateur.
        </p>}
        {serviceError && <p role="alert" className="sn-card p-5 text-red-700">
          Préparation indisponible ou accès refusé. Aucune donnée d'un autre établissement ne sera affichée.
        </p>}
        {shown && <>
          <section className="sn-card space-y-2 p-5">
            <h2 className="text-lg font-bold text-slate-950">État de préparation</h2>
            <p className="font-semibold text-indigo-800">{reportReadinessLabel(shown)}</p>
            <p className="text-sm text-slate-600">
              Prévisualisation uniquement, sans émission, classement ou publication.
            </p>
          </section>
          {shown.state === "not_configured" && <section className="sn-card border border-amber-200 bg-amber-50 p-4">
            <p className="text-sm font-semibold text-amber-900">Le programme officiel doit être défini et approuvé avant le calcul.</p>
            <p className="mt-1 text-xs text-amber-900">Les tirets indiquent un calcul non disponible, et non l'absence d'élèves ou des notes nulles.</p>
            <Link to="/app/school/official-general-averages" className="sn-btn-ghost mt-3 inline-flex">Configurer le programme</Link>
          </section>}
          <section className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4"
            aria-label="Indicateurs agrégés de préparation">
            <SummaryItem title="Élèves évalués par le moteur" value={shown.state === "not_configured" ? "—" : shown.studentCount}
              description="Effectif évalué, et non l'effectif total inscrit dans la classe."/>
            <SummaryItem title="Calculs complets" value={shown.state === "not_configured" ? "—" : shown.readyCount}
              description="Élèves dont toutes les matières attendues sont calculables."/>
            <SummaryItem title="Résultats incomplets" value={shown.state === "not_configured" ? "—" : shown.incompleteCount}
              description="Évaluations, dispenses ou transferts en attente."/>
            <SummaryItem title="Non configurés" value={shown.state === "not_configured" ? "—" : shown.notConfiguredCount}
              description="Matières, coefficients ou autres paramètres manquants."/>
          </section>
          <p className="sn-card p-5 text-sm text-slate-700">
            Matières attendues pour la période : <strong>{shown.state === "not_configured" ? "Non configuré" : shown.expectedSubjects}</strong>.
            Aucun nom d'élève, aucune note et aucun classement ne sont renvoyés à cet écran.
          </p>
        </>}
      </>}
      {previewKey && selectedSchool && <section className="sn-card p-5 flex flex-wrap items-center justify-between gap-3">
        <div><h2 className="font-bold">Consultation des dossiers pédagogiques V2</h2><p className="text-sm text-slate-600">Consultez les moyennes et appréciations des enseignants sans les modifier.</p></div>
        <Link className="sn-btn-primary" to={"/app/school/bulletin-consultation?"+new URLSearchParams({schoolId:selectedSchool.id,schoolYearId:currentYearId,classId:currentClassId,periodId:currentPeriodId}).toString()}>Consulter les dossiers</Link>
      </section>}
      <section className="sn-card border border-slate-200 p-5">
        <h2 className="font-bold text-slate-950">Émission et publication</h2>
        <p className="mt-2 text-sm leading-6 text-slate-700">
          {operationalR25Enabled()
            ? "Pour les périmètres habilités, ouvrez « Consulter les dossiers » pour préparer, faire valider, générer et publier le bulletin. Chaque étape est contrôlée côté serveur."
            : "Les bulletins V2 ne sont pas encore générables ou publiables. La génération et la publication demanderont des règles et validations distinctes."}
          Les anciens bulletins V1 et les accès Parent / Élève restent inchangés.
        </p>
        {operationalR25Enabled() && canOpenPublicationPilot(user,"school_admin") && <Link className="mt-2 inline-block text-xs text-slate-600 underline" to="/app/school/bulletin-publication">Archives des spécimens de bulletin</Link>}
      </section>
    </>}
  </main>;
}
