import { useEffect, useMemo, useState, type FormEvent } from "react";
import { useAuth } from "@/lib/auth/AuthProvider";
import { supabase } from "@/lib/supabaseClient";

type AcademicSubjectRow = {
  id: string; code: string; name: string; is_active: boolean; sort_order: number;
};

/**
 * V8/S4-C.3-C — platform-wide official SCHOOL academic dictionary.
 * RLS on public.academic_subjects grants INSERT only to the platform admin
 * (is_admin()). The school administrator chooses the class curriculum elsewhere.
 * This page never imports public_subjects or creates teaching assignments.
 */
export default function AdminAcademicSubjects() {
  const { user, loading: authLoading } = useAuth();
  const allowed = Boolean(!authLoading && user?.id && user.role === "admin" && !user.isDemo);
  const [subjects, setSubjects] = useState<AcademicSubjectRow[]>([]);
  const [loaded, setLoaded] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [code, setCode] = useState("");
  const [name, setName] = useState("");
  const [busy, setBusy] = useState(false);
  const [revision, setRevision] = useState(0);

  useEffect(() => {
    if (!allowed) { setSubjects([]); setLoaded(false); return; }
    let cancelled = false;
    setLoaded(false); setError(null);
    void supabase.from("academic_subjects")
      .select("id,code,name,is_active,sort_order")
      .order("name").limit(150)
      .then(({ data, error: loadError }) => {
        if (cancelled) return;
        if (loadError) { setError("Référentiel scolaire indisponible."); return; }
        if (!Array.isArray(data) || data.some((row) =>
          typeof row.id !== "string" || typeof row.code !== "string" ||
          typeof row.name !== "string" || typeof row.is_active !== "boolean")) {
          setError("Référentiel scolaire non conforme."); return;
        }
        setSubjects(data as AcademicSubjectRow[]); setLoaded(true);
      });
    return () => { cancelled = true; };
  }, [allowed, revision]);

  const activeCount = useMemo(() => subjects.filter((s) => s.is_active).length, [subjects]);

  async function createSubject(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!allowed || !loaded || busy || !user?.id) return;
    const cleanCode = code.trim().toUpperCase(), cleanName = name.trim();
    if (!/^[A-Z0-9_-]{2,32}$/.test(cleanCode) ||
        cleanName.length < 2 || cleanName.length > 100) {
      setError("Code : 2 à 32 caractères (A-Z, chiffres, _ ou -). Nom : 2 à 100 caractères.");
      return;
    }
    const normalize = (value: string) => value.normalize("NFD")
      .replace(/[\u0300-\u036f]/g, "").toLowerCase().trim();
    if (subjects.some((subject) => subject.code.toUpperCase() === cleanCode ||
        normalize(subject.name) === normalize(cleanName))) {
      setError("Cette matière existe déjà dans le référentiel académique."); return;
    }
    if (!window.confirm(
      "Ajouter « " + cleanName + " » (" + cleanCode +
      ") au référentiel académique commun à TOUS les établissements SCHOOLNET ? " +
      "Aucune classe, aucun enseignant ni aucun programme officiel ne sera modifié automatiquement."
    )) return;
    setBusy(true); setError(null); setNotice(null);
    try {
      const { error: insertError } = await supabase.from("academic_subjects").insert({
        code: cleanCode, name: cleanName, sort_order: subjects.length + 1,
        created_by: user.id, updated_by: user.id,
      });
      if (insertError) throw insertError;
      setCode(""); setName("");
      setNotice("Matière ajoutée au référentiel académique. Les établissements devront la sélectionner explicitement dans leur programme.");
      setRevision((n) => n + 1);
    } catch (cause) {
      const err = cause as { code?: string };
      setError(err.code === "23505" ?
        "Ce code existe déjà. Actualisez le référentiel avant de réessayer." :
        "Ajout refusé par Supabase. Vérifiez vos droits de Super Administrateur et les données.");
    } finally { setBusy(false); }
  }

  return <main className="space-y-6 pb-10">
    <header className="sn-card border border-indigo-100 bg-gradient-to-br from-white to-indigo-100 p-6 md:p-8">
      <p className="text-xs font-extrabold uppercase tracking-widest text-indigo-700">SCHOOLNET V2 · S4-C.3-C</p>
      <h1 className="mt-2 text-2xl font-extrabold text-slate-950">Référentiel des matières académiques</h1>
      <p className="mt-2 max-w-3xl text-sm leading-6 text-slate-700">
        Matières officiellement disponibles dans SCHOOLNET pour les établissements.
        Ce référentiel scolaire est distinct des 15 matières du site public, des
        programmes de classe et des affectations d'enseignants.
      </p>
    </header>

    {!authLoading && !allowed && <p role="alert" className="sn-card p-5 text-red-800">
      Gestion du référentiel réservée au Super Administrateur SCHOOLNET authentifié.
    </p>}

    {allowed && <div className="grid gap-5 xl:grid-cols-[minmax(0,1fr)_minmax(0,1fr)]">
      <section className="sn-card space-y-4 p-5 md:p-6">
        <div className="flex items-center justify-between gap-3">
          <h2 className="text-lg font-bold text-slate-950">Matières académiques existantes</h2>
          <button type="button" className="sn-btn-ghost" disabled={busy}
            onClick={() => setRevision((n) => n + 1)}>↻ Actualiser</button>
        </div>
        {!loaded && !error && <p role="status" className="text-sm text-slate-600">Chargement du référentiel…</p>}
        {loaded && <p className="text-xs text-slate-600">{activeCount} matière(s) active(s).</p>}
        {loaded && <div className="divide-y divide-slate-100">
          {subjects.map((subject) => <div key={subject.id} className="flex items-center justify-between gap-3 py-3">
            <span className="text-sm font-medium text-slate-900">{subject.name}
              <span className="ml-2 text-xs text-slate-500">({subject.code})</span>
            </span>
            <span className={"rounded-full px-2 py-1 text-xs " +
              (subject.is_active ? "bg-emerald-50 text-emerald-800" : "bg-slate-100 text-slate-600")}>
              {subject.is_active ? "Active" : "Inactive"}
            </span>
          </div>)}
          {subjects.length === 0 && <p className="py-4 text-sm text-slate-600">Aucune matière académique enregistrée.</p>}
        </div>}
      </section>
      <section className="sn-card space-y-4 p-5 md:p-6">
        <h2 className="text-lg font-bold text-slate-950">Ajouter une matière académique</h2>
        <p className="text-sm text-slate-700">
          Vérifiez le programme scolaire officiel avant tout ajout. La matière sera
          disponible dans le catalogue commun, mais <strong>ne sera jamais attribuée
          automatiquement</strong> à une classe, un enseignant ou un trimestre.
        </p>
        <form onSubmit={(event) => void createSubject(event)} className="space-y-4">
          <label className="block text-sm font-semibold text-slate-800">Code unique
            <input className="sn-input mt-1.5 w-full" value={code}
              maxLength={32} placeholder="EXEMPLE_CODE" disabled={!loaded || busy}
              onChange={(event) => setCode(event.target.value)}/>
          </label>
          <label className="block text-sm font-semibold text-slate-800">Nom officiel de la matière
            <input className="sn-input mt-1.5 w-full" value={name}
              maxLength={100} placeholder="Libellé du programme scolaire" disabled={!loaded || busy}
              onChange={(event) => setName(event.target.value)}/>
          </label>
          <button className="sn-btn-primary" type="submit"
            disabled={!loaded || busy || !code.trim() || !name.trim()}>
            {busy ? "Enregistrement…" : "Ajouter au référentiel scolaire"}
          </button>
        </form>
        {error && <p role="alert" className="rounded-lg bg-red-50 p-3 text-sm text-red-800">{error}</p>}
        {notice && <p role="status" className="rounded-lg bg-emerald-50 p-3 text-sm text-emerald-800">{notice}</p>}
        <p className="text-xs text-slate-600">
          Cette action n'utilise pas le catalogue « Niveaux & Matières » du site public.
          Aucune note, moyenne ni publication n'est modifiée.
        </p>
      </section>
    </div>}
  </main>;
}
