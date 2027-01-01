import { useCallback, useEffect, useState, type FormEvent } from "react";
import { Link } from "react-router-dom";
import AdminFreePedagogy from "./AdminFreePedagogy";
import { supabase } from "@/lib/supabaseClient";
import {getAdminEnrollments,type AdminEnrollment} from "@/features/enrollments/lib/adminEnrollmentsApi";

type Group = { id: string; name: string; level_id: number; level_name: string; school_year_id: string; school_year: string; max_students: number; occupied: number };
type Catalog = {
  years: { id: string; name: string; is_current: boolean }[];
  levels: { id: number; name: string }[];
  groups: Group[];
  existing: { id: string; name: string; school_year: string; level_name: string; learning_context: string; occupied: number }[];
};
const message = (cause: unknown) => cause && typeof cause === "object" && "message" in cause ? String(cause.message) : "Impossible de terminer cette opération.";

export default function AdminFreeGroups() {
  const [catalog,setCatalog] = useState<Catalog | null>(null);
  const [year,setYear] = useState("");
  const [level,setLevel] = useState("");
  const [newLevel,setNewLevel] = useState("");
  const [capacity,setCapacity] = useState("15");
  const [editing,setEditing] = useState<string | null>(null);
  const [editCapacity,setEditCapacity] = useState("");
  const [busy,setBusy] = useState(false);
  const [loading,setLoading] = useState(true);
  const [error,setError] = useState("");
  const [success,setSuccess] = useState("");
  const [roster,setRoster] = useState<{group:Group;rows:AdminEnrollment[]} | null>(null);
  const [rosterLoading,setRosterLoading] = useState(false);
  async function showRoster(group:Group) {
    setRoster(null);setRosterLoading(true);setError("");
    try { setRoster({group,rows:await getAdminEnrollments({classId:group.id})}); }
    catch(cause) {setError(message(cause));} finally {setRosterLoading(false);}
  }
  const load = useCallback(async () => {
    setLoading(true); setError("");
    try {
      const {data,error:err} = await supabase.rpc("admin_sg_groups");
      if(err) throw err;
      const next=data as Catalog;
      if(!next?.groups || !next?.years || !next?.levels) throw new Error("Répertoire incomplet.");
      setCatalog(next);
      setYear(previous=>previous || next.years.find(y=>y.is_current)?.id || "");
      setNewLevel(previous=>previous || String(next.levels[0]?.id ?? ""));
    } catch(cause) { setError(message(cause)); }
    finally { setLoading(false); }
  },[]);
  useEffect(()=>{ void load(); },[load]);
  const current=catalog?.years.find(y=>y.is_current);
  const groups=(catalog?.groups ?? []).filter(g=>(!year || g.school_year_id===year) && (!level || String(g.level_id)===level));
  async function create(event: FormEvent) {
    event.preventDefault();
    if(busy || loading || !newLevel || !current || !Number.isInteger(Number(capacity)) || Number(capacity)<1 || Number(capacity)>100) return;
    if(!window.confirm("Créer une nouvelle classe libre du niveau sélectionné pour "+current.name+" ?")) return;
    setBusy(true); setError(""); setSuccess("");
    try {
      const {data,error:err}=await supabase.rpc("admin_sg_create_group",{p_level_id:Number(newLevel),p_capacity:Number(capacity)});
      if(err) throw err;
      setSuccess("Classe "+String(data.name)+" créée. Aucune inscription n’a été modifiée.");
      setYear(current.id); setLevel(newLevel); await load();
    } catch(cause){ setError(message(cause)); } finally { setBusy(false); }
  }
  async function changeCapacity(group: Group) {
    if(busy || !Number.isInteger(Number(editCapacity)) || Number(editCapacity)<group.occupied || Number(editCapacity)<1 || Number(editCapacity)>100) return;
    setBusy(true); setError(""); setSuccess("");
    try {
      const {error:err}=await supabase.rpc("admin_sg_set_capacity",{p_class_id:group.id,p_capacity:Number(editCapacity)});
      if(err) throw err;
      setEditing(null); setSuccess("Capacité mise à jour."); await load();
    } catch(cause){ setError(message(cause)); } finally {setBusy(false);}
  }
  return <div className="space-y-5">
    <section className="sn-card p-5 flex flex-wrap items-start justify-between gap-4">
      <div><p className="text-xs font-bold uppercase tracking-wider text-indigo-700">SCHOOLNET Général</p>
      <h1 className="mt-1 text-2xl font-extrabold text-slate-900">Classes des apprenants libres</h1>
      <p className="mt-2 text-sm text-slate-600">Organisez les apprenants par niveau et par année, indépendamment des établissements. Les inscriptions passent par les demandes vérifiées.</p></div>
      <div className="flex flex-wrap gap-2"><Link className="sn-btn-primary" to="/app/admin/enrollment-requests">Demandes d’inscription</Link><button type="button" className="sn-btn-ghost" onClick={()=>void load()} disabled={busy||loading}>Actualiser</button></div>
    </section>
    {error && <p role="alert" className="sn-card border border-red-200 bg-red-50 p-4 text-sm text-red-800">{error}</p>}
    {success && <p role="status" className="sn-card border border-emerald-200 bg-emerald-50 p-4 text-sm text-emerald-800">{success}</p>}
    {loading && <p role="status" className="text-sm text-slate-600">Chargement des classes…</p>}
    {catalog && <>
      <div className="grid gap-3 sm:grid-cols-3">
        <div className="sn-card p-4"><p className="text-sm text-slate-600">Classes libres</p><p className="mt-2 text-2xl font-bold">{groups.length}</p></div>
        <div className="sn-card p-4"><p className="text-sm text-slate-600">Places occupées</p><p className="mt-2 text-2xl font-bold">{groups.reduce((n,g)=>n+g.occupied,0)}</p></div>
        <div className="sn-card p-4"><p className="text-sm text-slate-600">Places disponibles</p><p className="mt-2 text-2xl font-bold text-emerald-700">{groups.reduce((n,g)=>n+g.max_students-g.occupied,0)}</p></div>
      </div>
      <form onSubmit={event=>void create(event)} className="sn-card p-5 space-y-3">
        <div><h2 className="font-bold">Nouvelle classe libre</h2><p className="text-sm text-slate-600">Année courante : {current?.name ?? "non définie"}. Nom attribué automatiquement par niveau (A, B, C…).</p></div>
        <div className="grid items-end gap-3 sm:grid-cols-3">
          <label className="text-sm font-medium">Niveau<select className="sn-input mt-1 w-full" value={newLevel} onChange={e=>setNewLevel(e.target.value)} disabled={busy}>{catalog.levels.map(l=><option key={l.id} value={l.id}>{l.name}</option>)}</select></label>
          <label className="text-sm font-medium">Capacité maximale<input className="sn-input mt-1 w-full" type="number" min={1} max={100} required value={capacity} onChange={e=>setCapacity(e.target.value)} disabled={busy}/></label>
          <button className="sn-btn-primary" disabled={busy||loading||!current||!newLevel} type="submit">Créer la classe</button>
        </div>
      </form>
      <section className="sn-card p-5 space-y-4">
        <div className="flex flex-wrap items-end gap-3"><h2 className="mr-auto font-bold">Répertoire des classes libres</h2>
          <label className="text-sm">Année<select className="sn-input mt-1 block" value={year} onChange={e=>setYear(e.target.value)}><option value="">Toutes</option>{catalog.years.map(y=><option key={y.id} value={y.id}>{y.name}{y.is_current?" · courante":""}</option>)}</select></label>
          <label className="text-sm">Niveau<select className="sn-input mt-1 block" value={level} onChange={e=>setLevel(e.target.value)}><option value="">Tous</option>{catalog.levels.map(l=><option key={l.id} value={l.id}>{l.name}</option>)}</select></label>
        </div>
        {!groups.length ? <p className="rounded-xl bg-slate-50 p-5 text-sm text-slate-600">Aucune classe libre sur ce périmètre. Créez une classe ou finalisez une demande : une nouvelle classe sera proposée si nécessaire.</p> :
        <div className="overflow-x-auto"><table className="w-full text-left text-sm"><thead className="border-b bg-slate-50 text-slate-600"><tr><th className="p-3">Classe</th><th className="p-3">Année</th><th className="p-3">Occupation</th><th className="p-3">Disponibles</th><th className="p-3">Capacité</th></tr></thead><tbody>
        {groups.map(g=><tr key={g.id} className="border-b border-slate-100"><td className="p-3 font-semibold"><button type="button" disabled={rosterLoading} onClick={()=>void showRoster(g)} className="text-blue-700 underline">{g.name}</button></td><td className="p-3">{g.school_year}</td><td className="p-3"><p>{g.occupied} / {g.max_students}</p><progress className="mt-1 w-24 accent-blue-600" max={g.max_students} value={g.occupied}/></td><td className="p-3">{g.max_students-g.occupied}</td><td className="p-3">{editing===g.id?<div className="flex gap-2"><input aria-label="Nouvelle capacité" className="sn-input w-20" type="number" min={Math.max(1,g.occupied)} max={100} value={editCapacity} onChange={e=>setEditCapacity(e.target.value)}/><button type="button" className="sn-btn-primary" disabled={busy} onClick={()=>void changeCapacity(g)}>Enregistrer</button><button type="button" className="sn-btn-ghost" onClick={()=>setEditing(null)}>Annuler</button></div>:<button type="button" className="sn-btn-ghost" disabled={busy||g.school_year_id!==current?.id} onClick={()=>{setEditing(g.id);setEditCapacity(String(g.max_students));}}>Modifier</button>}</td></tr>)}
        </tbody></table></div>}
      </section>
      <AdminFreePedagogy groups={groups} currentYearId={current?.id} />
      {rosterLoading && <p role="status" className="text-sm text-slate-600">Chargement des inscriptions de la classe…</p>}
      {roster && <section className="sn-card p-5 space-y-3"><div className="flex flex-wrap items-center justify-between gap-2"><h2 className="font-bold">Inscrits · {roster.group.name} · {roster.group.school_year}</h2><button type="button" className="sn-btn-ghost" onClick={()=>setRoster(null)}>Fermer</button></div>
        {roster.rows.length ? <div className="overflow-x-auto"><table className="w-full text-sm text-left"><thead><tr><th className="p-2">Apprenant</th><th className="p-2">N° d’inscription</th><th className="p-2">Statut</th></tr></thead><tbody>{roster.rows.map(r=><tr key={r.enrollment_id} className="border-t"><td className="p-2">{r.student_name}</td><td className="p-2">{r.enrollment_number}</td><td className="p-2">{({active:"Actif",draft:"Brouillon",completed:"Terminé",withdrawn:"Retiré",cancelled:"Annulé"})[r.status]}</td></tr>)}</tbody></table></div> : <p className="text-sm text-slate-600">Aucun inscrit.</p>}
        <Link to="/app/admin/enrollments" className="text-sm font-semibold text-blue-700 underline">Consulter le registre des inscriptions</Link>
      </section>}
      <details className="sn-card p-5"><summary className="cursor-pointer font-bold">Classes historiques et établissements ({catalog.existing.length})</summary>
        <p className="mt-2 text-sm text-slate-600">Consultation uniquement. Ces classes ne participent pas aux admissions libres.</p>
        <div className="mt-3 overflow-x-auto"><table className="w-full text-left text-sm"><thead><tr><th className="p-2">Classe</th><th className="p-2">Année</th><th className="p-2">Périmètre</th><th className="p-2">Inscriptions actives</th></tr></thead><tbody>{catalog.existing.map(c=><tr className="border-t" key={c.id}><td className="p-2">{c.name}</td><td className="p-2">{c.school_year}</td><td className="p-2">{c.learning_context==="school"?"Établissement":"Historique non reclassé"}</td><td className="p-2">{c.occupied}</td></tr>)}</tbody></table></div>
      </details>
    </>}
  </div>;
}
