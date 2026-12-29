import {useCallback,useEffect,useRef,useState,type FormEvent} from "react";
import {loadTasks,taskCommand,type TaskData,type Task,type TaskAction,type Kind} from "../api/followupApi";
import {accessDenied,incidentError} from "../api/incidentsApi";
const input="block w-full min-w-0 rounded-xl border border-slate-200 bg-white p-2 text-sm";
const primary="rounded-xl bg-blue-600 px-4 py-2 text-sm font-semibold text-white disabled:opacity-50";
const plain="rounded-xl border border-slate-200 bg-white px-3 py-2 text-sm font-semibold text-slate-700 disabled:opacity-50";
const kindLabel:Record<Kind,string>={instruction:"Suivi de l’instruction",measure:"Suivi administratif de la mesure",appeal:"Suivi de la contestation",family:"Suivi de l’information familiale"};
const stateLabel={open:"Ouvert",done:"Terminé",cancelled:"Annulé"};
const actionLabel:Record<TaskAction,string>={create:"Rappel créé",reschedule:"Échéance reportée",complete:"Suivi terminé",cancel:"Rappel annulé"};
const fmt=(date:string)=>new Intl.DateTimeFormat("fr-FR",{dateStyle:"medium",timeZone:"UTC"}).format(new Date(date));
type Draft={id:string;op:string;action:TaskAction;version:number;kind:Kind|"";due:string;reason:string};
export function FollowupTasksPanel({incidentId,onChanged,onScopeLost}:{incidentId:string;onChanged:()=>void;onScopeLost:()=>void}){
 const [data,setData]=useState<TaskData|null>(null),[loading,setLoading]=useState(true),[error,setError]=useState(""),[busy,setBusy]=useState(false);
 const [draft,setDraft]=useState<Draft|null>(null),[offset,setOffset]=useState(0),[history,setHistory]=useState<string|null>(null);
 const epoch=useRef(0),pending=useRef(false);
 const invalidate=useCallback(()=>{epoch.current++;},[]);
 const load=useCallback(async(page=0)=>{
  const r=++epoch.current;setData(null);setLoading(true);setError("");setDraft(null);setHistory(null);
  try{const d=await loadTasks(incidentId,page);if(r===epoch.current&&document.visibilityState==="visible"){setData(d);setOffset(page);}}
  catch(e){if(r===epoch.current)setError(incidentError(e));}
  finally{if(r===epoch.current)setLoading(false);}
 },[incidentId]);
 useEffect(()=>{void load();return invalidate;},[load,invalidate]);
 const allowed=data?.allowed_kinds.filter(k=>!data.open_kinds.includes(k))??[];
 function begin(action:TaskAction,t?:Task){
  setError("");setDraft({id:t?.id??crypto.randomUUID(),op:crypto.randomUUID(),action,version:t?.row_version??0,kind:"",due:"",reason:""});
 }
 function update(value:Partial<Draft>){setDraft(d=>d?{...d,...value,op:crypto.randomUUID()}:null);}
 const valid=Boolean(draft&&data&&!busy&&(draft.action==="create"?allowed.includes(draft.kind as Kind)&&draft.due>=data.as_of&&draft.due<=data.year_ends_on:
  draft.reason.trim().length>=3&&(draft.action!=="reschedule"||(draft.due>=data.as_of&&draft.due<=data.year_ends_on))));
 async function submit(e:FormEvent){
  e.preventDefault();if(!draft||!valid||pending.current)return;
  pending.current=true;setBusy(true);setError("");const r=++epoch.current;const d=draft;
  try{
   await taskCommand(incidentId,d.id,d.op,d.action,d.version,d.action==="create"?{kind:d.kind as Kind,due_on:d.due}:d.action==="reschedule"?{due_on:d.due,reason:d.reason.trim()}:{reason:d.reason.trim()});
   if(r!==epoch.current)return;setDraft(null);onChanged();
  }catch(e){if(r===epoch.current){if(accessDenied(e)){setData(null);setDraft(null);onScopeLost();}else setError(incidentError(e));}}
  finally{pending.current=false;setBusy(false);}
 }
 return <section aria-label="Suivi administratif du dossier" className="min-w-0 space-y-3 rounded-xl border border-blue-100 bg-slate-50 p-3">
  <div className="flex flex-wrap justify-between gap-2"><h3 className="font-semibold">Rappels administratifs</h3><button type="button" className={plain} disabled={loading||busy} onClick={()=>void load(offset)}>Actualiser le suivi</button></div>
  <p className="text-xs text-slate-600">Les échéances sont saisies manuellement. Terminer un rappel ne modifie ni la décision ni le statut officiel du dossier.</p>
  {error&&<p role="alert" className="rounded-xl bg-red-50 p-3 text-sm text-red-800">{error}</p>}
  {loading?<p role="status" className="text-sm">Vérification du suivi…</p>:!data?<p className="text-sm">Suivi indisponible.</p>:<>
   {!!allowed.length&&!draft&&<button type="button" className={primary} onClick={()=>begin("create")}>Ajouter un rappel</button>}
   {!allowed.length&&<p className="text-xs text-slate-600">Aucun nouveau type de suivi disponible pour ce dossier.</p>}
   {draft&&<form aria-label="Formulaire de rappel" className="space-y-3 rounded-xl bg-white border border-slate-200 p-3" onSubmit={submit}>
    <h4 className="font-semibold">{draft.action==="create"?"Ajouter un rappel":actionLabel[draft.action]}</h4>
    {draft.action==="create"&&<label className="block text-sm">Type de suivi<select className={input} value={draft.kind} onChange={e=>update({kind:e.target.value as Kind|""})} required disabled={busy}><option value="">Sélectionner</option>{allowed.map(k=><option key={k} value={k}>{kindLabel[k]}</option>)}</select></label>}
    {(draft.action==="create"||draft.action==="reschedule")&&<label className="block text-sm">Échéance administrative<input className={input} type="date" min={data.as_of} max={data.year_ends_on} value={draft.due} onChange={e=>update({due:e.target.value})} required disabled={busy}/></label>}
    {draft.action!=="create"&&<label className="block text-sm">Motif administratif<textarea rows={3} minLength={3} maxLength={500} className={input} value={draft.reason} onChange={e=>update({reason:e.target.value})} required disabled={busy}/></label>}
    <div className="flex flex-wrap gap-2"><button className={primary} disabled={!valid}>Confirmer le rappel</button><button type="button" className={plain} disabled={busy} onClick={()=>setDraft(null)}>Annuler</button></div>
   </form>}
   {data.tasks.length===0?<p className="text-sm">Aucun rappel enregistré.</p>:<ul className="space-y-2">{data.tasks.map(t=><li key={t.id} className="min-w-0 rounded-xl border border-slate-200 bg-white p-3 space-y-2 text-sm">
    <div className="flex flex-wrap justify-between gap-2"><strong>{kindLabel[t.kind]}</strong><span className={t.state==="open"&&t.due_on<data.as_of?"text-red-700 font-semibold":"text-slate-600"}>{t.state==="open"?t.due_on<data.as_of?"En retard":t.due_on===data.as_of?"Aujourd’hui":"À venir":stateLabel[t.state]}</span></div>
    <p>Échéance : {fmt(t.due_on)}</p>
    <div className="flex flex-wrap gap-2">{t.state==="open"&&<><button className={plain} disabled={busy||!!draft} onClick={()=>begin("reschedule",t)}>Reporter</button><button className={plain} disabled={busy||!!draft} onClick={()=>begin("complete",t)}>Terminer le rappel</button><button className={plain} disabled={busy||!!draft} onClick={()=>begin("cancel",t)}>Annuler le rappel</button></>}<button className={plain} onClick={()=>setHistory(history===t.id?null:t.id)}>{history===t.id?"Fermer le journal":"Journal du rappel"}</button></div>
    {history===t.id&&<ol className="space-y-2 text-xs">{t.events.map(e=><li className="rounded bg-slate-50 p-2 break-words" key={e.version}><strong>{actionLabel[e.action]}</strong> · {fmt(e.occurred_at)} · échéance {fmt(e.due_on)}{e.reason&&<p className="whitespace-pre-wrap">{e.reason}</p>}</li>)}{t.row_version>10&&<li>10 derniers événements sur {t.row_version}.</li>}</ol>}
   </li>)}</ul>}
   {data.total>20&&<div className="flex justify-between"><button className={plain} disabled={offset===0||busy} onClick={()=>void load(Math.max(0,offset-20))}>Précédent</button><button className={plain} disabled={offset+20>=data.total||busy} onClick={()=>void load(offset+20)}>Suivant</button></div>}
  </>}
 </section>;
}
