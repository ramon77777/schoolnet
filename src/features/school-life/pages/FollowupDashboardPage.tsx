import {useCallback,useEffect,useRef,useState} from "react";
import {Link,Navigate} from "react-router-dom";
import {useAuth} from "@/lib/auth/AuthProvider";
import {FOLLOWUP_RELEASED} from "../lib/followupRelease";
import {loadDashboard,type DashboardData,type Filters,type Stage} from "../api/followupApi";
import {aggregateCsv,type Metrics} from "../lib/followupExport";
import {FollowupTasksPanel} from "../components/FollowupTasksPanel";
import {incidentError} from "../api/incidentsApi";
const empty:Filters={school:"",classId:"",stage:"all"};
const fields="min-w-0 w-full rounded-xl border border-slate-200 bg-white px-3 py-2 text-sm";
const button="rounded-xl border border-slate-200 bg-white px-3 py-2 text-sm font-semibold text-slate-700 disabled:opacity-50";
const stages:Record<Stage,string>={all:"Tous les dossiers",submitted:"À prendre en charge",instruction:"Instruction",decision:"Proposition en examen",appeal:"Contestation en cours",final_decision:"Décision enregistrée"};
const states:Record<string,string>={collecting:"Recueil",ready_for_review:"Prêt pour examen",proposed:"Proposée",returned:"Complément demandé",withdrawn:"Retirée",accepted:"Retenue",rejected:"Non retenue",received:"Reçue",assigned:"Attribuée",reviewed:"Avis enregistré"};
const fmt=(v:string)=>new Intl.DateTimeFormat("fr-FR",{dateStyle:"medium",timeZone:"UTC"}).format(new Date(v));
const cards:{key:keyof Metrics;label:string;style:string}[]=[
 {key:"submitted",label:"À prendre en charge",style:"text-blue-700"},{key:"accepted",label:"Décisions retenues",style:"text-indigo-700"},
 {key:"appeals_pending",label:"Contestations en cours",style:"text-amber-700"},{key:"tasks_open",label:"Rappels ouverts",style:"text-slate-900"},
 {key:"tasks_today",label:"Rappels aujourd’hui",style:"text-amber-700"},{key:"tasks_overdue",label:"Rappels en retard",style:"text-red-700"},
];
function Workspace(){
 const [data,setData]=useState<DashboardData|null>(null),[filters,setFilters]=useState<Filters>(empty),[offset,setOffset]=useState(0),[selected,setSelected]=useState<string|null>(null);
 const [loading,setLoading]=useState(true),[error,setError]=useState(""),[exporting,setExporting]=useState(false);
 const epoch=useRef(0),active=useRef({filters:empty,offset:0,selected:null as string|null});
 const invalidate=useCallback(()=>{epoch.current++;},[]);
 const load=useCallback(async(f:Filters,page=0,keep:string|null=null)=>{
  const r=++epoch.current;setData(null);setLoading(true);setError("");setSelected(null);setFilters(f);setOffset(page);active.current={filters:f,offset:page,selected:keep};
  try{const d=await loadDashboard(f,page);if(r!==epoch.current||document.visibilityState!=="visible")return;setData(d);const id=keep&&d.rows.some(x=>x.incident_id===keep&&x.incident_state==="taken_in_charge")?keep:null;setSelected(id);active.current={filters:f,offset:page,selected:id};}
  catch(e){if(r===epoch.current)setError(incidentError(e));}
  finally{if(r===epoch.current)setLoading(false);}
 },[]);
 useEffect(()=>{void load(empty);return invalidate;},[load,invalidate]);
 useEffect(()=>{
  const wake=()=>{if(document.visibilityState==="hidden"){invalidate();setData(null);setSelected(null);active.current.selected=null;setLoading(true);}else void load(active.current.filters,active.current.offset,active.current.selected);};
  document.addEventListener("visibilitychange",wake);return()=>document.removeEventListener("visibilitychange",wake);
 },[load,invalidate]);
 const refresh=()=>void load(filters,offset,selected);
 const toggle=(id:string)=>{const next=selected===id?null:id;setSelected(next);active.current.selected=next;};
 async function exportSummary(){
  if(exporting||!data)return;setExporting(true);setError("");const request=epoch.current;
  try{
   const fresh=await loadDashboard(filters,0,1);
   if(request!==epoch.current||document.visibilityState!=="visible")return;
   const csv=aggregateCsv(fresh.as_of,fresh.metrics),url=URL.createObjectURL(new Blob([csv],{type:"text/csv;charset=utf-8"}));
   const a=document.createElement("a");a.href=url;a.download="schoolnet-suivi-synthese-"+fresh.as_of+".csv";a.click();setTimeout(()=>URL.revokeObjectURL(url),1000);
  }catch(e){if(request===epoch.current){setError(incidentError(e));setData(null);setSelected(null);}}
  finally{setExporting(false);}
 }
 return <div className="space-y-5 pb-6">
  <header className="sn-card bg-gradient-to-r from-blue-50 to-indigo-100 p-5 sm:p-7">
   <h1 className="text-2xl font-bold text-slate-900">Suivi de la vie scolaire</h1>
   <p className="mt-2 text-sm text-slate-600">Dossiers à traiter, dossiers dont vous êtes responsable, contestations et rappels administratifs de l’année active.</p>
   <Link to="/app/school/incidents" className="mt-3 inline-flex rounded-xl border border-slate-200 bg-white px-3 py-2 text-sm font-semibold text-slate-700">Ouvrir les incidents scolaires</Link> <Link to="/app/school/disciplinary-policy" className="mt-3 inline-flex rounded-xl border border-slate-200 bg-white px-3 py-2 text-sm font-semibold text-slate-700">Gérer le règlement intérieur</Link>
  </header>
  <section className="sn-card p-4 space-y-3" aria-label="Périmètre de suivi">
   <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
    <label className="text-sm font-semibold">Établissement<select className={fields} value={filters.school} disabled={loading} onChange={e=>void load({...filters,school:e.target.value,classId:""},0)}><option value="">Tous les établissements</option>{data?.schools.map(s=><option key={s.school_id} value={s.school_id}>{s.school_name}</option>)}</select></label>
    <label className="text-sm font-semibold">Classe<select className={fields} value={filters.classId} disabled={loading} onChange={e=>void load({...filters,classId:e.target.value},0)}><option value="">Toutes les classes</option>{data?.classes.map(c=><option key={c.class_id} value={c.class_id}>{c.class_name}</option>)}</select></label>
    <label className="text-sm font-semibold">Étape<select className={fields} value={filters.stage} disabled={loading} onChange={e=>void load({...filters,stage:e.target.value as Stage},0)}>{Object.entries(stages).map(([key,label])=><option key={key} value={key}>{label}</option>)}</select></label>
   </div>
   <div className="flex flex-wrap gap-2"><button className={button} disabled={loading} onClick={refresh}>Actualiser</button><button className={button} disabled={loading} onClick={()=>void load(empty)}>Tous les dossiers</button><button className={button} disabled={loading||exporting||!data} onClick={()=>void exportSummary()}>Exporter la synthèse CSV</button></div>
   <p className="text-xs text-slate-600">L’export contient uniquement des totaux, sans nom, motif, décision individuelle ni pièce.</p>
  </section>
  {error&&<p role="alert" className="rounded-xl bg-red-50 p-3 text-sm text-red-800">{error}</p>}
  {loading?<p role="status" className="sn-card p-4">Vérification du périmètre…</p>:!data?<p className="sn-card p-4">Suivi indisponible.</p>:<>
   <div className="grid grid-cols-2 lg:grid-cols-3 gap-3">{cards.map(c=><div className="sn-card p-3 sm:p-4 min-w-0" key={c.key}><p className="text-xs text-slate-600">{c.label}</p><p className={"mt-1 text-2xl font-bold "+c.style}>{data.metrics[c.key]}</p></div>)}</div>
   <section className="sn-card p-4 space-y-2" aria-label="Contrôle des journaux">
    <h2 className="font-semibold">Contrôle des journaux</h2>
    {data.metrics.journal_anomalies===0?<p className="text-sm text-emerald-700">Journaux concordants</p>:<p role="alert" className="text-sm text-red-700">{data.metrics.journal_anomalies} dossier(s) présentent un écart à vérifier.</p>}
    <p className="text-sm text-slate-600">{data.metrics.notifications_published} information(s) non retirée(s) · {data.metrics.notifications_read} consultation(s) historisée(s) · {data.metrics.notifications_withdrawn} retrait(s).</p>
   </section>
   <section className="sn-card p-4 space-y-3" aria-label="Dossiers suivis">
    <div className="flex flex-wrap justify-between"><h2 className="font-semibold">Dossiers dans le périmètre</h2><span className="text-sm text-slate-600">{data.metrics.dossiers} dossier(s) · au {fmt(data.as_of)}</span></div>
    {!data.rows.length?<p className="text-sm">Aucun dossier accessible.</p>:<ul className="space-y-3">{data.rows.map(row=><li key={row.incident_id} className="rounded-xl border border-slate-200 p-3 space-y-2 min-w-0">
     <div className="flex flex-wrap items-start justify-between gap-2"><div className="min-w-0"><p className="font-semibold break-words">{row.student_name}</p><p className="text-sm text-slate-600 break-words">{row.school_name} · {row.class_name} · {fmt(row.occurred_on)}</p></div><span className="rounded-full bg-indigo-50 px-2 py-1 text-xs font-semibold text-indigo-800">{stages[row.stage]}</span></div>
     <div className="flex flex-wrap gap-x-4 gap-y-1 text-xs text-slate-600">{row.instruction_state&&<span>Instruction : {states[row.instruction_state]}</span>}{row.decision_state&&<span>Décision : {states[row.decision_state]}</span>}{row.appeal_state&&<span>Contestation : {states[row.appeal_state]}</span>}{row.incident_state==="taken_in_charge"&&<span>{row.tasks_open} rappel(s) ouvert(s){row.next_due_on?" · prochaine échéance "+fmt(row.next_due_on):""}</span>}{!row.journal_ok&&<span className="text-red-700">Écart de journal</span>}</div>
     {row.incident_state==="taken_in_charge"&&<button className={button} onClick={()=>toggle(row.incident_id)} aria-expanded={selected===row.incident_id}>{selected===row.incident_id?"Fermer le suivi":"Gérer les rappels"}</button>}
     {selected===row.incident_id&&row.incident_state==="taken_in_charge"&&<FollowupTasksPanel key={row.incident_id} incidentId={row.incident_id} onChanged={refresh} onScopeLost={()=>void load(filters,offset)}/>}
    </li>)}</ul>}
    <div className="flex justify-between"><button className={button} disabled={offset===0} onClick={()=>void load(filters,Math.max(0,offset-30))}>Précédent</button><button className={button} disabled={offset+30>=data.metrics.dossiers} onClick={()=>void load(filters,offset+30)}>Suivant</button></div>
   </section>
  </>}
 </div>;
}
export default function FollowupDashboardPage(){
 const {user,loading}=useAuth();if(loading)return <p>Chargement…</p>;
 if(!FOLLOWUP_RELEASED||!user||user.isDemo||user.role!=="school_admin")return <Navigate to="/app/forbidden" replace/>;
 return <Workspace key={user.id}/>;
}
