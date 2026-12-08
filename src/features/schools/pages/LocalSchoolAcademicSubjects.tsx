import { useEffect, useMemo, useState, type FormEvent } from "react";
import { Link } from "react-router-dom";
import { useAuth } from "@/lib/auth/AuthProvider";
import { getAdminSchools, getActiveSchoolAdmins } from "@/features/schools/lib/schoolManagementApi";
import { filterSchoolsForLocalAdmin } from "@/features/schools/lib/schoolPedagogyOverview";
import {
  createSchoolAcademicSubject, loadSchoolAcademicCatalog,
  loadSchoolPublicSubjectOptions, selectSchoolPublicSubject, removeCommonSchoolSubject, setSchoolLocalSubjectActive,
  type LocalAcademicSubject, type PublicAcademicSubjectOption, localCatalogActivationPending,
} from "@/features/schools/lib/schoolLocalAcademicSubjectsApi";

type SchoolOption = { id: string; name: string; code: string };
type ViewState = "idle" | "loading" | "ready" | "pending" | "error";
const normalize = (text: string) => text.normalize("NFD")
  .replace(/[\u0300-\u036f]/g, "").trim().toLowerCase();

export default function LocalSchoolAcademicSubjects() {
  const { user, loading: authLoading } = useAuth();
  const allowed = Boolean(!authLoading && user?.id && user.role === "school_admin" && !user.isDemo);
  const [schools, setSchools] = useState<SchoolOption[]>([]);
  const [schoolId, setSchoolId] = useState("");
  const [schoolsState, setSchoolsState] = useState<ViewState>("idle");
  const [subjects, setSubjects] = useState<LocalAcademicSubject[]>([]);
  const [catalogFor, setCatalogFor] = useState("");
  const [state, setState] = useState<ViewState>("idle");
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [revision, setRevision] = useState(0);
  const [publicOptions, setPublicOptions] = useState<PublicAcademicSubjectOption[]>([]);
  const [chosen, setChosen] = useState("");
  const [name, setName] = useState("");
  const [search, setSearch] = useState("");
  const [busy, setBusy] = useState(false);
  const selectedSchool = schools.find((s) => s.id === schoolId) ?? null;

  useEffect(() => {
    if (!allowed || !user?.id) {
      setSchools([]); setSchoolId(""); setSchoolsState("idle");
      return;
    }
    const uid = user.id;
    let cancelled = false;
    setSchoolsState("loading");
    void Promise.all([getAdminSchools(), getActiveSchoolAdmins()])
      .then(([all, members]) => {
        if (cancelled) return;
        const list = filterSchoolsForLocalAdmin(all, members, uid)
          .map(({ id, name, code }) => ({ id, name, code }));
        setSchools(list); setSchoolId((old) =>
          list.some((s) => s.id === old) ? old : list[0]?.id ?? "");
        setSchoolsState("ready");
      })
      .catch(() => {
        if (cancelled) return;
        setSchools([]); setSchoolId(""); setSchoolsState("error");
      });
    return () => { cancelled = true; };
  }, [allowed, user?.id]);

  useEffect(() => {
    if (!allowed || !selectedSchool?.id) {
      setSubjects([]); setPublicOptions([]); setChosen(""); setCatalogFor(""); setState("idle"); return;
    }
    const id = selectedSchool.id;
    let cancelled = false;
    setState("loading"); setError(null); setSubjects([]); setPublicOptions([]); setCatalogFor(""); setChosen("");
    void Promise.all([loadSchoolAcademicCatalog(id), loadSchoolPublicSubjectOptions(id)]).then(([result, options]) => {
      if (cancelled) return;
      setSubjects(result.subjects);
      setPublicOptions(options);
      setCatalogFor(id);
      setState(result.state);
    }).catch((cause: unknown) => {
      if (cancelled) return;
      setSubjects([]); setPublicOptions([]); setCatalogFor(id);
      setState(localCatalogActivationPending(cause) ? "pending" : "error");
      setError("Impossible de consulter les matières autorisées de cet établissement.");
    });
    return () => { cancelled = true; };
  }, [allowed, user?.id, selectedSchool?.id, revision]);

  const visible = useMemo(() => (catalogFor === schoolId ? subjects : []).filter((item) => {
    const term = normalize(search);
    return !term || normalize(item.name).includes(term) ||
      normalize(item.code).includes(term);
  }), [subjects, search, catalogFor, schoolId]);
  const common = (catalogFor === schoolId ? publicOptions : []).filter((item) =>
    item.available && !item.selected && normalize(item.name).includes(normalize(search)));
  const unavailableCount = publicOptions.filter((item) => !item.selected && !item.available).length;
  const catalog = visible.filter((item) => item.selected);
  const pendingSelection = common.find((item) => item.id === chosen);
  const canCreate = allowed && state === "ready" && catalogFor === selectedSchool?.id && !!selectedSchool && !busy;

  async function create(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!canCreate || !user?.id || !selectedSchool) return;
    const cleanName = name.trim();
    if (cleanName.length < 2 || cleanName.length > 100) {
      setError("Nom : 2 à 100 caractères.");
      return;
    }
    if ([...subjects, ...publicOptions].some((item) => normalize(item.name) === normalize(cleanName))) {
      setError("Cette matière existe déjà. Sélectionnez-la depuis SCHOOLNET ou votre catalogue."); return;
    }
    if (!window.confirm(
      "Créer « " + cleanName + " » uniquement pour « " + selectedSchool.name +
      " » ? Aucun programme, coefficient, enseignant ou bulletin ne sera modifié automatiquement."
    )) return;
    setBusy(true); setError(null); setNotice(null);
    try {
      await createSchoolAcademicSubject(selectedSchool.id, cleanName, user.id);
      setName("");
      setNotice("Matière locale créée. Sélectionnez-la séparément dans le programme de chaque classe.");
      setRevision((v) => v + 1);
    } catch (cause) {
      if (localCatalogActivationPending(cause)) {
        setState("pending");
        setError("Service non activé : la migration locale n'est pas installée.");
      } else {
        const e = cause as { code?: string } | null;
        setError(e?.code === "23505"
          ? "Cette matière existe déjà : actualisez le référentiel."
          : "Création refusée par le serveur. Vérifiez vos droits et l'établissement.");
      }
    } finally { setBusy(false); }
  }

  async function addCommon() {
    if (!canCreate || !selectedSchool || !pendingSelection) return;
    if (!window.confirm("Ajouter « " + pendingSelection.name + " » au catalogue de cet établissement ?")) return;
    setBusy(true); setError(null); setNotice(null);
    try {
      await selectSchoolPublicSubject(selectedSchool.id, pendingSelection.id);
      setChosen(""); setNotice("Matière SCHOOLNET ajoutée au catalogue.");
      setRevision((v) => v + 1);
    } catch (cause) {
      const e = cause as {code?: string};
      setError(e?.code === "23505" ? "Cette matière présente un conflit de référentiel. Contactez l’administration SCHOOLNET."
        : "Ajout refusé. Actualisez le catalogue et vérifiez vos droits.");
    } finally { setBusy(false); }
  }

  async function changeSubject(item: LocalAcademicSubject) {
    if (!canCreate || !selectedSchool || !user?.id || !item.selected) return;
    const verb = item.schoolId === null ? "Retirer" : item.isActive ? "Archiver" : "Réactiver";
    if (!window.confirm(verb + " « " + item.name + " » dans cet établissement ?")) return;
    setBusy(true); setError(null); setNotice(null);
    try {
      if (item.schoolId === null) await removeCommonSchoolSubject(selectedSchool.id, item.id);
      else await setSchoolLocalSubjectActive(selectedSchool.id, item.id, user.id, !item.isActive);
      setNotice("Catalogue actualisé.");
      setRevision((v) => v + 1);
    } catch (cause) {
      const e = cause as {code?: string};
      setError(e?.code === "23503"
        ? "Cette matière est déjà utilisée dans un programme, une affectation, un coefficient ou un historique. Le retrait est interdit."
        : "Action refusée. Vérifiez vos droits et actualisez le catalogue.");
    } finally { setBusy(false); }
  }

  return <main className="space-y-6 pb-10">
    <header className="sn-card border border-indigo-100 bg-gradient-to-br from-white to-indigo-100 p-6 md:p-8">
      <p className="text-xs font-extrabold uppercase tracking-widest text-indigo-700">
        SCHOOLNET V2 · S4-C.3-C
      </p>
      <h1 className="mt-2 text-2xl font-extrabold text-slate-950">
        Matières de mon établissement
      </h1>
      <p className="mt-2 max-w-3xl text-sm leading-6 text-slate-700">
        Sélectionnez les matières communes SCHOOLNET et gérez les matières propres à votre
        établissement. Les programmes de classe, coefficients et enseignants sont configurés séparément.
      </p>
    </header>

    {!authLoading && !allowed && <p role="alert" className="sn-card p-5 text-red-800">
      Réservé au responsable d'établissement authentifié.
    </p>}
    {allowed && <>
      <section className="sn-card space-y-3 p-5">
        <label className="block text-sm font-semibold text-slate-800" htmlFor="local-subject-school">
          Établissement administré
        </label>
        <select id="local-subject-school" className="sn-input w-full md:max-w-lg"
          value={selectedSchool?.id ?? ""} disabled={schoolsState !== "ready" || busy}
          onChange={(event) => { setSchoolId(event.target.value); setChosen(""); setNotice(null); setError(null); }}>
          {schools.length === 0 && <option value="">Aucun établissement autorisé</option>}
          {schools.map((item) => <option key={item.id} value={item.id}>
            {item.name} ({item.code})
          </option>)}
        </select>
        {schoolsState === "error" && <p role="alert" className="text-sm text-red-800">
          Impossible de vérifier les établissements autorisés.
        </p>}
      </section>

      {state === "pending" && catalogFor === schoolId && <p role="status" className="sn-card p-5 text-amber-900">
        Service des matières locales non activé : migration SQL en attente de validation.
        Aucune création n'est possible pour le moment.
      </p>}
      {state === "loading" && <p role="status" className="sn-card p-5">
        Chargement des matières autorisées…
      </p>}

      {state === "ready" && catalogFor === schoolId && <div className="grid gap-5 xl:grid-cols-[minmax(0,1.2fr)_minmax(0,1fr)]">
        <section className="sn-card space-y-5 p-5 md:p-6">
          <div className="flex flex-wrap items-center justify-between gap-3">
            <h2 className="text-lg font-bold text-slate-950">Matières disponibles</h2>
            <button className="sn-btn-ghost" type="button"
              onClick={() => setRevision((v) => v + 1)} disabled={busy}>↻ Actualiser</button>
          </div>
          <input className="sn-input w-full" value={search} aria-label="Rechercher une matière"
            placeholder="Rechercher par code ou nom…" onChange={(event) => { setSearch(event.target.value); setChosen(""); }}/>
          <div className="space-y-3">
            <label className="block font-semibold text-slate-800" htmlFor="school-public-subject">
              Ajouter depuis SCHOOLNET ({common.length})
            </label>
            <p className="text-xs leading-5 text-slate-600">
              Les matières proviennent du référentiel général SCHOOLNET. Leur ajout ne modifie aucun programme.
            </p>
            <select id="school-public-subject" className="sn-input w-full"
              value={chosen} disabled={!canCreate || !common.length} onChange={(event) => setChosen(event.target.value)}>
              <option value="">Sélectionner une matière SCHOOLNET</option>
              {common.map((item) => <option key={item.id} value={item.id}>{item.name}</option>)}
            </select>
            {common.length === 0 && <p className="text-sm text-slate-600">Aucune nouvelle matière disponible pour cette recherche.</p>}
            {unavailableCount > 0 && <p className="text-xs text-slate-600">Certaines matières sont indisponibles. Contactez SCHOOLNET si nécessaire.</p>}
            <button type="button" className="sn-btn-primary" disabled={!canCreate || !pendingSelection}
              onClick={() => void addCommon()}>Ajouter à mon catalogue</button>
          </div>
          <div className="space-y-2 border-t border-slate-100 pt-4">
            <h3 className="font-semibold text-slate-800">Mon catalogue ({catalog.length})</h3>
            {catalog.length === 0 && <p className="text-sm text-slate-600">Aucune matière correspondante dans votre catalogue.</p>}
            {catalog.map((item) => <div key={item.id} className="flex flex-wrap items-center justify-between gap-2 border-b border-slate-100 py-3 text-sm">
              <span className="min-w-0 flex-1">{item.name} <span className="text-slate-500">({item.code})</span></span>
              <span className={item.isActive ? "text-emerald-700" : "text-slate-500"}>
                {item.schoolId === null ? "Commune" : item.isActive ? "Locale" : "Locale inactive"}
              </span>
              <button type="button" className="sn-btn-ghost" disabled={!canCreate} onClick={() => void changeSubject(item)}>
                {item.schoolId === null ? "Retirer" : item.isActive ? "Archiver" : "Réactiver"}
              </button>
            </div>)}
            <p className="text-xs text-slate-500">Les matières déjà utilisées sont protégées contre le retrait.</p>
          </div>
          <Link to="/app/school/official-general-averages"
            className="inline-flex text-sm font-semibold text-indigo-700 hover:underline">
            Configurer les programmes et moyennes générales
          </Link>
        </section>
        <section className="sn-card space-y-4 p-5 md:p-6">
          <h2 className="text-lg font-bold text-slate-950">Ajouter une matière locale</h2>
          <p className="text-sm text-slate-700">
            Elle ne sera disponible que dans votre établissement, sans affectation
            automatique à une classe, un enseignant ou une période.
          </p>
          <form className="space-y-4" onSubmit={(event) => void create(event)}>
            <div className="rounded-lg border border-slate-200 bg-slate-50 p-3 text-sm text-slate-600">
              Code matière : généré automatiquement, non modifiable.
            </div>
            <label className="block text-sm font-semibold text-slate-800">Libellé de la matière
              <input className="sn-input mt-1.5 w-full" maxLength={100}
                value={name} disabled={!canCreate} placeholder="Matière propre à l'établissement"
                onChange={(event) => setName(event.target.value)}/>
            </label>
            <button className="sn-btn-primary" type="submit"
              disabled={!canCreate || !name.trim()}>
              {busy ? "Enregistrement…" : "Ajouter à mon établissement"}
            </button>
          </form>
          {error && <p role="alert" className="rounded-lg bg-red-50 p-3 text-sm text-red-800">{error}</p>}
          {notice && <p role="status" className="rounded-lg bg-emerald-50 p-3 text-sm text-emerald-800">{notice}</p>}
        </section>
      </div>}
      {state === "error" && catalogFor === schoolId && <p role="alert" className="sn-card p-5 text-red-800">
        {error ?? "Catalogue indisponible ou accès refusé."}
      </p>}
    </>}
  </main>;
}
