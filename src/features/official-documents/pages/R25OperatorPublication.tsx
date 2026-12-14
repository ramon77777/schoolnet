import {useEffect,useState} from "react";
import {Link} from "react-router-dom";
import {readR25Schools,readR25OperatorPage,r25OperatorError} from "../lib/r25PublicationUiApi";
import {filterOperatorEntries,modeName,R25_OPERATOR_PAGE_SIZE,type R25OperatorEntry,type R25School,type R25Viewer} from "../lib/r25PublicationUiModel";
import {R25Header} from "../components/R25PublicationViews";
import R25OperatorPanel from "../components/R25OperatorPanel";
function Workspace({viewer,school,busy,onBusy}:{viewer:R25Viewer;school:R25School;busy:boolean;onBusy:(value:boolean)=>void}){
 const [cursors,setCursors]=useState<(string|null)[]>([null]),[tick,setTick]=useState(0),[selected,setSelected]=useState<string|null>(null),[query,setQuery]=useState("");
 const [loaded,setLoaded]=useState<{cursor:string|null;tick:number;rows:R25OperatorEntry[]|null;error:string|null}|null>(null);
 const cursor=cursors[cursors.length-1];
 useEffect(()=>{
  const c=new AbortController();void readR25OperatorPage(viewer,school.id,cursor,c.signal).then(rows=>{if(!c.signal.aborted)setLoaded({cursor,tick,rows,error:null});}).catch(e=>{if(!c.signal.aborted)setLoaded({cursor,tick,rows:null,error:r25OperatorError(e)});});
  return()=>c.abort();
 },[viewer,school.id,cursor,tick]);
 const record=loaded?.tick===tick&&loaded.cursor===cursor?loaded:null,rows=record?.rows??null,entry=rows?.find(row=>row.bindingId===selected),filtered=rows?filterOperatorEntries(rows,query):[];
 function refresh(){if(!busy){setSelected(null);setTick(v=>v+1);}}
 function previous(){if(!busy&&cursors.length>1){setSelected(null);setCursors(v=>v.slice(0,-1));}}
 function next(){if(!busy&&rows?.length===R25_OPERATOR_PAGE_SIZE){setSelected(null);setCursors(v=>[...v,rows[rows.length-1].bindingId]);}}
 return <div className="grid items-start gap-5 xl:grid-cols-[minmax(0,0.85fr)_minmax(0,1.15fr)]">
  <section className="sn-card min-w-0 space-y-4 p-5" aria-label="Dossiers attribués">
   <div className="flex flex-wrap items-center justify-between gap-2"><div><h2 className="text-lg font-extrabold text-slate-950">Dossiers attribués</h2><p className="text-xs text-slate-500">Page {cursors.length} · {school.code}</p></div><button type="button" className="sn-btn-ghost" onClick={refresh} disabled={busy||!record}>Actualiser</button></div>
   <label htmlFor="r25-operator-search" className="block text-sm font-semibold text-slate-700">Rechercher sur cette page</label><input id="r25-operator-search" type="search" value={query} onChange={e=>setQuery(e.target.value)} disabled={busy} placeholder="Élève, classe, année, période ou R2" className="w-full rounded-xl border border-slate-300 p-3 text-sm"/>
   {!record&&<p role="status" className="text-sm text-slate-600">Chargement des dossiers habilités…</p>}
   {record?.error&&<p role="alert" className="text-sm text-rose-800">{record.error}</p>}
   {rows?.length===0&&<p className="rounded-xl bg-slate-50 p-4 text-sm text-slate-700">Aucun dossier attribué sur cette page. Seuls les dossiers liés à votre habilitation apparaissent ici.</p>}
   {!!rows?.length&&filtered.length===0&&<p className="text-sm text-slate-600">Aucun résultat pour cette recherche sur la page.</p>}
   <div className="space-y-2">{filtered.map(row=><button type="button" key={row.bindingId} aria-pressed={row.bindingId===selected} disabled={busy} onClick={()=>setSelected(row.bindingId)} className={"block w-full min-w-0 rounded-xl border p-4 text-left "+(row.bindingId===selected?"border-indigo-500 bg-indigo-50 ring-1 ring-indigo-400":"border-slate-200 bg-white hover:border-indigo-300")}><p className="break-words font-bold text-slate-950">{row.studentName}</p><p className="mt-1 break-words text-sm text-slate-600">{row.className} · {row.periodName}</p><p className="mt-2 text-xs text-slate-500">{row.schoolYearName} · {modeName(row.mode)} · R{row.revision}</p></button>)}</div>
   <div className="flex flex-wrap items-center justify-between gap-2 border-t border-slate-200 pt-3"><button className="sn-btn-ghost" type="button" onClick={previous} disabled={busy||cursors.length===1}>Précédent</button><span className="text-xs text-slate-500">{rows?.length??0} dossier(s) · Page {cursors.length}</span><button className="sn-btn-ghost" type="button" onClick={next} disabled={busy||rows?.length!==R25_OPERATOR_PAGE_SIZE}>Suivant</button></div>
  </section>
  {entry?<R25OperatorPanel key={entry.bindingId+"|"+entry.caseVersion+"|"+entry.revision+"|"+tick} viewer={viewer} entry={entry} onBusy={onBusy}/>:<section className="sn-card p-8 text-center"><h2 className="text-lg font-extrabold text-slate-900">Sélectionnez un dossier</h2><p className="mt-2 text-sm leading-6 text-slate-600">Les contrôles et les actions de publication ne sont chargés qu’après la sélection explicite d’un bulletin.</p></section>}
 </div>;
}
export default function R25OperatorPublication({viewer}:{viewer:R25Viewer}){
 const [schools,setSchools]=useState<{rows:R25School[];error:string|null}|null>(null),[schoolId,setSchoolId]=useState(""),[tick,setTick]=useState(0),[busy,setBusy]=useState(false);
 useEffect(()=>{
  const c=new AbortController();
  void readR25Schools(viewer,"school_admin",c.signal).then(rows=>{if(c.signal.aborted)return;setSchools({rows,error:null});setSchoolId(id=>rows.some(s=>s.id===id)?id:rows[0]?.id??"");}).catch(e=>{if(!c.signal.aborted){setSchools({rows:[],error:r25OperatorError(e)});setSchoolId("");}});
  return()=>c.abort();
 },[viewer,tick]);
 const school=schools?.rows.find(s=>s.id===schoolId);
 return <main className="space-y-5 pb-12">
  <R25Header title="Publication des bulletins" description="Consultez les dossiers qui vous sont attribués et exécutez uniquement les décisions autorisées par le circuit de votre établissement."/>
  <div className="flex flex-wrap gap-4 text-sm font-semibold text-indigo-700"><Link to="/app/school/r25-publication-settings">← Mode de publication</Link><Link to="/app/school/grading-settings">Périodes et coefficients</Link></div>
  <section className="sn-card space-y-3 p-5"><div className="flex flex-wrap items-center justify-between gap-2"><h2 className="text-lg font-extrabold text-slate-900">Établissement</h2><button type="button" disabled={busy||!schools} className="sn-btn-ghost" onClick={()=>{setSchools(null);setTick(v=>v+1);}}>Actualiser les établissements</button></div>
   {!schools&&<p role="status" className="text-sm text-slate-600">Vérification des établissements autorisés…</p>}
   {schools?.error&&<p role="alert" className="text-sm text-rose-800">{schools.error}</p>}
   {schools&&!schools.error&&schools.rows.length===0&&<p className="text-sm text-slate-600">Aucun établissement actif autorisé.</p>}
   {!!schools?.rows.length&&<div><label className="block text-sm font-semibold text-slate-700" htmlFor="r25-operator-school">Choisir un établissement actif</label><select id="r25-operator-school" className="mt-2 w-full rounded-xl border border-slate-300 bg-white p-3 text-sm" disabled={busy} value={schoolId} onChange={e=>setSchoolId(e.target.value)}>{schools.rows.map(s=><option key={s.id} value={s.id}>{s.code} · {s.name}</option>)}</select></div>}
  </section>
  <aside className="rounded-xl border border-amber-200 bg-amber-50 p-4 text-sm leading-6 text-amber-950">Spécimens non officiels uniquement. La publication ne crée ni n’étend automatiquement les autorisations familiales. Aucun changement de mode ou d’habilitation n’est possible depuis cet écran.</aside>
  {school&&<Workspace key={viewer.id+"|"+school.id+"|"+tick} viewer={viewer} school={school} busy={busy} onBusy={setBusy}/>}
 </main>;
}
