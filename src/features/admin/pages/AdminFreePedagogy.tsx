import { useCallback, useEffect, useState, type FormEvent } from "react";
import { Link } from "react-router-dom";
import { supabase } from "@/lib/supabaseClient";

type Group = { id: string; name: string; school_year: string; school_year_id: string };
type Catalog = {
  teachers: { id: string; name: string }[];
  subjects: { id: string; name: string }[];
  courses: { id: string; class_id: string; title: string; teacher_name: string; subject_name: string; status: "active" | "archived" }[];
};
const errorMessage = (e: unknown) => e && typeof e === "object" && "message" in e ? String(e.message) : "Opération indisponible.";

export default function AdminFreePedagogy({ groups, currentYearId }: { groups: Group[]; currentYearId?: string }) {
  const [catalog, setCatalog] = useState<Catalog | null>(null);
  const [classId, setClassId] = useState("");
  const [teacher, setTeacher] = useState("");
  const [subject, setSubject] = useState("");
  const [title, setTitle] = useState("");
  const [busy, setBusy] = useState(false);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState("");
  const [success, setSuccess] = useState("");
  const load = useCallback(async () => {
    setLoading(true);
    try {
      const { data, error: cause } = await supabase.rpc("admin_sg_pedagogy_catalog");
      if (cause) throw cause;
      const next = data as Catalog;
      if (!next || !Array.isArray(next.teachers) || !Array.isArray(next.subjects) || !Array.isArray(next.courses)) throw new Error("Catalogue pédagogique incomplet.");
      setCatalog(next);
    } catch (e) { setCatalog(null); setError(errorMessage(e)); }
    finally { setLoading(false); }
  }, []);
  useEffect(() => { void load(); }, [load]);
  const selected = groups.find(g => g.id === classId);
  const courses = (catalog?.courses ?? []).filter(c => c.class_id === classId);
  async function assign(event: FormEvent) {
    event.preventDefault();
    if (busy || loading || !selected || selected.school_year_id !== currentYearId) return;
    setBusy(true); setError(""); setSuccess("");
    try {
      const { error: cause } = await supabase.rpc("admin_sg_assign_course", { p_class: classId, p_teacher: teacher, p_subject: subject, p_title: title.trim() });
      if (cause) throw cause;
      setSuccess("Enseignant et matière affectés. Le cours est disponible dans les espaces enseignant et apprenant.");
      setTitle(""); await load();
    } catch (e) { setError(errorMessage(e)); } finally { setBusy(false); }
  }
  async function toggle(course: Catalog["courses"][number]) {
    if (busy || !window.confirm(`${course.status === "active" ? "Désactiver" : "Réactiver"} le cours « ${course.title} » et son affectation ?`)) return;
    setBusy(true); setError(""); setSuccess("");
    try {
      const { error: cause } = await supabase.rpc("admin_sg_set_course_active", { p_course: course.id, p_active: course.status !== "active" });
      if (cause) throw cause;
      setSuccess(course.status === "active" ? "Cours désactivé et accès retirés. Son contenu est conservé." : "Cours et affectation réactivés.");
      await load();
    } catch (e) { setError(errorMessage(e)); } finally { setBusy(false); }
  }
  return <section className="sn-card space-y-4 p-5" aria-label="Pédagogie des classes libres">
    <div className="flex flex-wrap items-start justify-between gap-3"><div><h2 className="text-lg font-bold text-slate-900">Enseignants, matières et cours</h2>
      <p className="mt-1 text-sm text-slate-600">Affectez un enseignant et une matière à une classe. L’enseignant utilise ensuite ses outils habituels pour les ressources, exercices, évaluations et cours en direct.</p></div>
      <button className="sn-btn-ghost" type="button" disabled={busy || loading} onClick={() => { setError(""); void load(); }}>Actualiser</button></div>
    {error && <p role="alert" className="rounded-xl bg-red-50 p-3 text-sm text-red-800">{error}</p>}
    {success && <p role="status" className="rounded-xl bg-emerald-50 p-3 text-sm text-emerald-800">{success}</p>}
    {loading && <p role="status" className="text-sm text-slate-600">Chargement des affectations…</p>}
    {!groups.length ? <p className="rounded-xl bg-slate-50 p-4 text-sm text-slate-600">Créez une classe libre ci-dessus pour préparer ses enseignements. Aucun apprenant n’est nécessaire pour cette préparation.</p> : <>
      <label className="block text-sm font-medium">Classe libre<select className="sn-input mt-1 w-full sm:max-w-md" value={classId} disabled={busy} onChange={e => { setClassId(e.target.value); setError(""); setSuccess(""); }}>
        <option value="">Choisir une classe</option>{groups.map(g => <option key={g.id} value={g.id}>{g.name} · {g.school_year}</option>)}</select></label>
      {selected && catalog && <>
        {selected.school_year_id === currentYearId && <form onSubmit={e => void assign(e)} className="grid items-end gap-3 rounded-xl bg-slate-50 p-4 sm:grid-cols-2">
          <label className="text-sm font-medium">Enseignant<select required className="sn-input mt-1 w-full" value={teacher} disabled={busy} onChange={e => setTeacher(e.target.value)}><option value="">Choisir</option>{catalog.teachers.map(t => <option key={t.id} value={t.id}>{t.name}</option>)}</select></label>
          <label className="text-sm font-medium">Matière<select required className="sn-input mt-1 w-full" value={subject} disabled={busy} onChange={e => { setSubject(e.target.value); if (!title) setTitle(catalog.subjects.find(s => s.id === e.target.value)?.name ?? ""); }}><option value="">Choisir</option>{catalog.subjects.map(s => <option key={s.id} value={s.id}>{s.name}</option>)}</select></label>
          <label className="text-sm font-medium">Intitulé du cours<input required minLength={2} maxLength={160} className="sn-input mt-1 w-full" value={title} disabled={busy} onChange={e => setTitle(e.target.value)} /></label>
          <button type="submit" className="sn-btn-primary" disabled={busy || loading || !teacher || !subject || title.trim().length < 2}>Affecter et créer le cours</button>
          <p className="text-xs text-slate-600 sm:col-span-2">Les matières sont celles du catalogue central, géré dans <Link className="font-semibold text-blue-700 underline" to="/app/admin/averages">Moyennes et matières</Link>.</p>
        </form>}
        {!courses.length ? <p className="text-sm text-slate-600">Aucun enseignement affecté à cette classe.</p> : <div className="overflow-x-auto"><table className="w-full text-left text-sm"><thead className="bg-slate-50 text-slate-600"><tr><th className="p-3">Cours / matière</th><th className="p-3">Enseignant</th><th className="p-3">État</th><th className="p-3">Action</th></tr></thead><tbody>{courses.map(c => <tr className="border-t border-slate-100" key={c.id}><td className="p-3"><p className="font-semibold">{c.title}</p><p className="text-xs text-slate-500">{c.subject_name}</p></td><td className="p-3">{c.teacher_name}</td><td className="p-3">{c.status === "active" ? "Actif" : "Désactivé"}</td><td className="p-3"><button className="sn-btn-ghost" type="button" disabled={busy || (c.status !== "active" && selected.school_year_id !== currentYearId)} onClick={() => void toggle(c)}>{c.status === "active" ? "Désactiver" : "Réactiver"}</button></td></tr>)}</tbody></table></div>}
      </>}
    </>}
    <Link className="inline-block text-sm font-semibold text-blue-700 underline" to="/app/admin/timetable">Organiser l’emploi du temps</Link>
  </section>;
}
