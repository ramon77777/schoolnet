import { useEffect, useMemo, useState, type FormEvent } from "react";
import { Link } from "react-router-dom";
import { useAuth } from "@/lib/auth/AuthProvider";
import { getAdminSchools, getActiveSchoolAdmins } from "@/features/schools/lib/schoolManagementApi";
import { filterSchoolsForLocalAdmin } from "@/features/schools/lib/schoolPedagogyOverview";
import {
  createSchoolAcademicSubject, loadSchoolAcademicCatalog,
  type LocalAcademicSubject, localCatalogActivationPending,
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
  const [code, setCode] = useState("");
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
      setSubjects([]); setCatalogFor(""); setState("idle"); return;
    }
    const id = selectedSchool.id;
    let cancelled = false;
    setState("loading"); setError(null); setSubjects([]); setCatalogFor("");
    void loadSchoolAcademicCatalog(id).then((result) => {
      if (cancelled) return;
      setSubjects(result.subjects);
      setCatalogFor(id);
      setState(result.state);
    }).catch(() => {
      if (cancelled) return;
      setSubjects([]); setCatalogFor(id); setState("error");
      setError("Impossible de consulter les matières autorisées de cet établissement.");
    });
    return () => { cancelled = true; };
  }, [allowed, selectedSchool?.id, revision]);

  const visible = useMemo(() => (catalogFor === schoolId ? subjects : []).filter((item) => {
    const term = normalize(search);
    return !term || normalize(item.name).includes(term) ||
      normalize(item.code).includes(term);
  }), [subjects, search, catalogFor, schoolId]);
  const common = visible.filter((item) => item.schoolId === null && item.isActive);
  const local = visible.filter((item) => item.schoolId === schoolId);
  const canCreate = allowed && state === "ready" && catalogFor === selectedSchool?.id && !!selectedSchool && !busy;

  async function create(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!canCreate || !user?.id || !selectedSchool) return;
    const cleanCode = code.trim().toUpperCase();
    const cleanName = name.trim();
    if (!/^[A-Z0-9_-]{2,32}$/.test(cleanCode) ||
        cleanName.length < 2 || cleanName.length > 100) {
      setError("Code : 2 à 32 caractères. Nom : 2 à 100 caractères.");
      return;
    }
    if (subjects.some((item) => normalize(item.code) === normalize(cleanCode) ||
       normalize(item.name) === normalize(cleanName))) {
      setError("Cette matière est déjà disponible dans cet établissement."); return;
    }
    if (!window.confirm(
      "Créer « " + cleanName + " » uniquement pour « " + selectedSchool.name +
      " » ? Aucun programme, coefficient, enseignant ou bulletin ne sera modifié automatiquement."
    )) return;
    setBusy(true); setError(null); setNotice(null);
    try {
      await createSchoolAcademicSubject(selectedSchool.id, cleanCode, cleanName, user.id);
      setCode(""); setName("");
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

  return <main className="space-y-6 pb-10">
    <header className="sn-card border border-indigo-100 bg-gradient-to-br from-white to-indigo-100 p-6 md:p-8">
      <p className="text-xs font-extrabold uppercase tracking-widest text-indigo-700">
        SCHOOLNET V2 · S4-C.3-C
      </p>
      <h1 className="mt-2 text-2xl font-extrabold text-slate-950">
        Matières de mon établissement
      </h1>
      <p className="mt-2 max-w-3xl text-sm leading-6 text-slate-700">
        Consultez les matières communes SCHOOLNET et gérez les matières propres à votre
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
          onChange={(event) => { setSchoolId(event.target.value); setNotice(null); setError(null); }}>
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
            placeholder="Rechercher par code ou nom…" onChange={(event) => setSearch(event.target.value)}/>
          <div className="space-y-2">
            <h3 className="font-semibold text-slate-800">Référentiel commun SCHOOLNET ({common.length})</h3>
            {common.length === 0 && <p className="text-sm text-slate-600">Aucune matière commune correspondante.</p>}
            {common.map((item) => <div key={item.id}
              className="flex justify-between gap-2 border-b border-slate-100 py-2 text-sm">
              <span>{item.name} <span className="text-slate-500">({item.code})</span></span>
              <span className="text-indigo-700">Commun</span>
            </div>)}
          </div>
          <div className="space-y-2">
            <h3 className="font-semibold text-slate-800">Matières de mon établissement ({local.length})</h3>
            {local.length === 0 && <p className="text-sm text-slate-600">
              Aucune matière locale correspondante.
            </p>}
            {local.map((item) => <div key={item.id}
              className="flex justify-between gap-2 border-b border-slate-100 py-2 text-sm">
              <span>{item.name} <span className="text-slate-500">({item.code})</span></span>
              <span className="text-emerald-700">{item.isActive ? "Locale" : "Inactive"}</span>
            </div>)}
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
            <label className="block text-sm font-semibold text-slate-800">Code matière
              <input className="sn-input mt-1.5 w-full" maxLength={32}
                value={code} disabled={!canCreate} placeholder="EXEMPLE"
                onChange={(event) => setCode(event.target.value)}/>
            </label>
            <label className="block text-sm font-semibold text-slate-800">Libellé de la matière
              <input className="sn-input mt-1.5 w-full" maxLength={100}
                value={name} disabled={!canCreate} placeholder="Matière propre à l'établissement"
                onChange={(event) => setName(event.target.value)}/>
            </label>
            <button className="sn-btn-primary" type="submit"
              disabled={!canCreate || !code.trim() || !name.trim()}>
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
