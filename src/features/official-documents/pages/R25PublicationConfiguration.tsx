import {useEffect,useRef,useState,type FormEvent} from "react";
import {Link} from "react-router-dom";
import {readR25Schools,readR25Config,saveR25Config,r25UiError} from "../lib/r25PublicationUiApi";
import {configurationCommand,modeName,type R25Viewer,type R25School,type R25Config,type R25Mode,type R25HistoryRow} from "../lib/r25PublicationUiModel";
import {R25Header,R25ModeCards,R25History} from "../components/R25PublicationViews";
type Role="admin"|"school_admin";
type Loaded={config:R25Config;history:R25HistoryRow[]};
function ConfigWorkspace({viewer,role,school,onBusy}:{viewer:R25Viewer;role:Role;school:R25School;onBusy:(busy:boolean)=>void}){
 const [tick,setTick]=useState(0),[loaded,setLoaded]=useState<{tick:number;data:Loaded|null;error:string|null}|null>(null);
 const [mode,setMode]=useState<R25Mode|null>(null),[reason,setReason]=useState(""),[confirm,setConfirm]=useState(false),[busy,setBusy]=useState(false),[notice,setNotice]=useState<{ok:boolean;text:string}|null>(null);
 const life=useRef<AbortController|null>(null),running=useRef(false);
 useEffect(()=>{const c=new AbortController();life.current=c;return()=>c.abort();},[]);
 useEffect(()=>{
  const c=new AbortController();
  void readR25Config(viewer,role,school.id,c.signal).then(data=>{if(!c.signal.aborted){setLoaded({tick,data,error:null});setMode(data.config.mode);setReason("");setConfirm(false);}}).catch(e=>{if(!c.signal.aborted)setLoaded({tick,data:null,error:r25UiError(e)});});
  return()=>c.abort();
 },[viewer,role,school.id,tick]);
 const record=loaded?.tick===tick?loaded:null,current=record?.data?.config??null,editable=role==="admin"&&current?.canConfigure===true;
 let valid=false;
 if(current&&editable&&mode!==null){try{configurationCommand(current,mode,reason);valid=true;}catch{/* invalid draft */}}
 function refresh(){if(!running.current){setConfirm(false);setNotice(null);setTick(n=>n+1);}}
 function submit(e:FormEvent){e.preventDefault();if(valid&&!running.current)setConfirm(true);}
 async function commit(){
  const signal=life.current?.signal;
  if(!editable||!current||!mode||!valid||!confirm||running.current||!signal||signal.aborted)return;
  running.current=true;setBusy(true);onBusy(true);setNotice(null);
  try{
   const saved=await saveR25Config(viewer,current,mode,reason,signal);
   if(!signal.aborted)setNotice({ok:true,text:"Configuration enregistrée : "+modeName(saved.mode)+" · Version "+saved.version+"."});
  }catch(e){if(!signal.aborted)setNotice({ok:false,text:r25UiError(e)+" En cas de réponse incertaine, la configuration est relue sans relancer l’écriture."});}
  finally{running.current=false;if(!signal.aborted){setBusy(false);onBusy(false);setConfirm(false);setTick(n=>n+1);}}
 }
 return <div className="space-y-5">
  <div className="flex flex-wrap items-center justify-between gap-3"><div><p className="text-xs font-semibold uppercase tracking-wide text-slate-500">{school.code}</p><h2 className="mt-1 text-xl font-extrabold text-slate-900">{school.name}</h2></div><button type="button" className="sn-btn-ghost" disabled={busy||!record} onClick={refresh}>Actualiser</button></div>
  {notice&&<p role={notice.ok?"status":"alert"} className={notice.ok?"rounded-xl border border-emerald-200 bg-emerald-50 p-4 text-sm text-emerald-950":"rounded-xl border border-rose-200 bg-rose-50 p-4 text-sm text-rose-950"}>{notice.text}</p>}
  {!record&&<p role="status" className="sn-card p-6 text-sm text-slate-600">Chargement de la configuration…</p>}
  {record?.error&&<p role="alert" className="sn-card p-6 text-sm text-rose-800">{record.error}</p>}
  {current&&<>
   <form className="space-y-5" onSubmit={submit}>
    <R25ModeCards config={current} selected={mode} editable={editable} disabled={busy||confirm} onSelect={setMode}/>
    {editable&&<section className="sn-card space-y-4 p-5 md:p-6" aria-label="Enregistrer la décision">
     <h2 className="text-lg font-extrabold text-slate-900">Enregistrer la décision</h2>
     <p className="text-sm leading-6 text-slate-600">Toute modification crée une nouvelle version. Un circuit ouvert ou un bulletin publié non retiré bloque le changement. Le serveur vérifie cet état lors de l’enregistrement.</p>
     <label className="block text-sm font-semibold text-slate-800" htmlFor="r25-reason">Motif de la décision</label><textarea id="r25-reason" rows={3} maxLength={500} value={reason} disabled={busy||confirm} onChange={e=>setReason(e.target.value)} className="w-full rounded-xl border border-slate-300 p-3 text-sm" placeholder="Ex. Organisation de la direction pédagogique…" required minLength={5}/>
     <p className="text-xs text-slate-500">{reason.length}/500 caractères · Minimum 5</p>
     {!confirm?<button type="submit" className="sn-btn-primary" disabled={!valid||busy}>Enregistrer le mode de publication</button>:<div className="space-y-3 rounded-xl border border-amber-300 bg-amber-50 p-4"><p className="font-semibold text-amber-950">Confirmer {modeName(current.mode)} → {modeName(mode)} ?</p><p className="break-words text-sm text-amber-950">Établissement : {school.name} · Nouvelle version {current.version+1}</p><p className="break-words text-sm text-amber-950">Motif : {reason.trim()}</p><div className="flex flex-wrap gap-2"><button type="button" className="sn-btn-primary" disabled={busy||!valid} onClick={()=>void commit()}>{busy?"Enregistrement…":"Confirmer la décision"}</button><button type="button" className="sn-btn-ghost" disabled={busy} onClick={()=>setConfirm(false)}>Annuler</button></div></div>}
    </section>}
   </form>
   {editable&&record?.data&&<R25History rows={record.data.history} version={current.version}/>}
  </>}
 </div>;
}
export default function R25PublicationConfiguration({viewer,role}:{viewer:R25Viewer;role:Role}){
 const [schools,setSchools]=useState<{rows:R25School[];error:string|null}|null>(null),[schoolId,setSchoolId]=useState(""),[search,setSearch]=useState(""),[revision,setRevision]=useState(0),[busy,setBusy]=useState(false);
 useEffect(()=>{
  const c=new AbortController();
  void readR25Schools(viewer,role,c.signal).then(rows=>{if(c.signal.aborted)return;setSchools({rows,error:null});setSchoolId(id=>rows.some(s=>s.id===id)?id:rows[0]?.id??"");}).catch(e=>{if(!c.signal.aborted){setSchools({rows:[],error:r25UiError(e)});setSchoolId("");}});
  return()=>c.abort();
 },[viewer,role,revision]);
 const school=schools?.rows.find(s=>s.id===schoolId),filtered=(schools?.rows??[]).filter(s=>(s.code+" "+s.name).toLocaleLowerCase("fr-FR").includes(search.trim().toLocaleLowerCase("fr-FR"))||s.id===schoolId);
 return <main className="space-y-5 pb-12">
  <R25Header title={role==="admin"?"Configuration de la publication des bulletins":"Mode de publication de mon établissement"} description={role==="admin"?"Choisissez la répartition des responsabilités pour chaque établissement et conservez l’historique de chaque décision.":"Consultez le mode configuré pour votre établissement et les responsabilités associées."}/>
  <Link to={role==="admin"?"/app/admin/schools":"/app/school/grading-settings"} className="inline-flex text-sm font-semibold text-indigo-700">← Retour à l’espace {role==="admin"?"administration":"établissement"}</Link>
  <section className="sn-card space-y-4 p-5 md:p-6"><div className="flex flex-wrap items-center justify-between gap-2"><h2 className="text-lg font-extrabold text-slate-900">Établissement</h2><button className="sn-btn-ghost" type="button" disabled={busy||!schools} onClick={()=>{setSchools(null);setRevision(n=>n+1);}}>Actualiser les établissements</button></div>
   {!schools&&<p role="status" className="text-sm text-slate-600">Chargement des établissements autorisés…</p>}
   {schools?.error&&<p role="alert" className="text-sm text-rose-800">{schools.error}</p>}
   {schools&&!schools.error&&schools.rows.length===0&&<p className="text-sm text-slate-600">Aucun établissement actif autorisé.</p>}
   {!!schools?.rows.length&&<div className="grid gap-3 md:grid-cols-2"><div><label htmlFor="r25-school-search" className="block text-sm font-semibold text-slate-700">Rechercher</label><input id="r25-school-search" type="search" value={search} disabled={busy} onChange={e=>setSearch(e.target.value)} placeholder="Nom ou code" className="mt-2 w-full rounded-xl border border-slate-300 p-3 text-sm"/></div><div><label htmlFor="r25-school" className="block text-sm font-semibold text-slate-700">Établissement actif</label><select id="r25-school" value={schoolId} disabled={busy} onChange={e=>setSchoolId(e.target.value)} className="mt-2 w-full rounded-xl border border-slate-300 bg-white p-3 text-sm">{filtered.map(s=><option key={s.id} value={s.id}>{s.code} · {s.name}</option>)}</select></div></div>}
  </section>
  {school&&<ConfigWorkspace key={viewer.id+"|"+role+"|"+school.id} viewer={viewer} role={role} school={school} onBusy={setBusy}/>}
 </main>;
}
