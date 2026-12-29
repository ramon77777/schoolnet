import {useCallback,useEffect,useRef,useState,type FormEvent} from "react";
import {staffInformation,publishInformation,withdrawInformation,type StaffInformation} from "../api/familyInformationApi";
import {incidentError,accessDenied} from "../api/incidentsApi";
const field="w-full min-w-0 rounded-xl border border-slate-200 bg-white px-3 py-2 text-sm";
const primary="rounded-xl bg-blue-600 px-4 py-2 text-sm font-semibold text-white disabled:opacity-50";
const secondary="rounded-xl border border-slate-200 bg-white px-3 py-2 text-sm font-semibold text-slate-700 disabled:opacity-50";
const fmt=(v:string)=>new Intl.DateTimeFormat("fr-FR",{dateStyle:"short",timeStyle:"short",timeZone:"Africa/Abidjan"}).format(new Date(v));
export function FamilyInformationPanel({incidentId,onScopeLost}:{incidentId:string;onScopeLost:()=>void}){
 const [data,setData]=useState<StaffInformation|null>(null),[loading,setLoading]=useState(true),[error,setError]=useState(""),[message,setMessage]=useState("");
 const [parent,setParent]=useState(""),[summary,setSummary]=useState(""),[confirmed,setConfirmed]=useState(false);
 const [withdraw,setWithdraw]=useState<string|null>(null),[reason,setReason]=useState(""),[busy,setBusy]=useState(false);
 const epoch=useRef(0),pending=useRef(false),operation=useRef(crypto.randomUUID());
 const invalidate=useCallback(()=>{epoch.current++;},[]);
 const load=useCallback(async()=>{
  const version=++epoch.current;setData(null);setLoading(true);setError("");
  try{const d=await staffInformation(incidentId);if(epoch.current===version&&document.visibilityState!=="hidden"){setData(d);return true;}}
  catch(e){if(epoch.current===version)setError(incidentError(e));}
  finally{if(epoch.current===version)setLoading(false);}
  return false;
 },[incidentId]);
 useEffect(()=>{void load();return invalidate;},[load,invalidate]);
 useEffect(()=>{
  const wake=()=>{if(document.visibilityState==="hidden"){invalidate();setData(null);setSummary("");setParent("");setConfirmed(false);setWithdraw(null);setReason("");setMessage("");setLoading(true);}else void load();};
  document.addEventListener("visibilitychange",wake);return()=>document.removeEventListener("visibilitychange",wake);
 },[load,invalidate]);
 const activeParents=new Set(data?.notices.filter(n=>n.state==="published").map(n=>n.parent_id)??[]);
 const eligible=data?.parents.filter(p=>!activeParents.has(p.parent_id))??[];
 function reset(){setParent("");setSummary("");setConfirmed(false);setWithdraw(null);setReason("");operation.current=crypto.randomUUID();}
 async function publish(e:FormEvent){
  e.preventDefault();if(pending.current||!data?.enabled||data.decision_version===null||!confirmed||summary.trim().length<3||!eligible.some(x=>x.parent_link_id===parent))return;
  pending.current=true;setBusy(true);setError("");setMessage("");const r=++epoch.current;
  try{await publishInformation(incidentId,operation.current,data.decision_version,parent,summary.trim());if(r!==epoch.current)return;reset();if(await load())setMessage("Information publiée au destinataire sélectionné.");}
  catch(e){if(r===epoch.current){const msg=incidentError(e);if(accessDenied(e)){reset();onScopeLost();}else setError(msg);}}
  finally{pending.current=false;setBusy(false);}
 }
 async function remove(e:FormEvent){
  e.preventDefault();if(pending.current||!withdraw||reason.trim().length<3)return;
  pending.current=true;setBusy(true);setError("");setMessage("");const r=++epoch.current;
  try{await withdrawInformation(incidentId,withdraw,reason.trim());if(r!==epoch.current)return;reset();if(await load())setMessage("Information retirée. L’historique est conservé.");}
  catch(e){if(r===epoch.current){if(accessDenied(e)){reset();onScopeLost();}else setError(incidentError(e));}}
  finally{pending.current=false;setBusy(false);}
 }
 return <section className="min-w-0 space-y-3" aria-label="Information de la famille">
  <div className="flex flex-wrap items-center justify-between gap-2"><h5 className="font-semibold text-slate-900">Information de la famille</h5><button className={secondary} disabled={loading||busy} onClick={()=>{reset();setMessage("");void load();}}>Actualiser les informations</button></div>
  <p className="text-sm text-slate-600">Envoi nominatif, réservé aux parents habilités. La notification ne contient aucun détail disciplinaire.</p>
  {error&&<p role="alert" className="rounded-xl bg-red-50 p-3 text-sm text-red-800">{error}</p>}
  {message&&<p role="status" className="rounded-xl bg-emerald-50 p-3 text-sm text-emerald-800">{message}</p>}
  {loading?<p className="text-sm">Vérification des droits…</p>:!data?<p className="text-sm">Informations indisponibles.</p>:<>
   {!data.enabled?<p className="rounded-xl bg-amber-50 p-3 text-sm text-amber-900">Communication non autorisée : validation réglementaire distincte ou décision finale requise.</p>:eligible.length===0?<p className="rounded-xl bg-white p-3 text-sm">Aucun nouveau destinataire habilité.</p>:<form className="space-y-3 rounded-xl border border-slate-200 bg-white p-3" onSubmit={publish}>
    <label className="block space-y-1 text-sm font-semibold">Destinataire habilité<select className={field} required value={parent} disabled={busy} onChange={e=>{setParent(e.target.value);setConfirmed(false);operation.current=crypto.randomUUID();}}><option value="">Choisir un parent</option>{eligible.map(p=><option key={p.parent_link_id} value={p.parent_link_id}>{p.name}</option>)}</select></label>
    <label className="block space-y-1 text-sm font-semibold">Information destinée à ce parent<textarea className={field} rows={4} minLength={3} maxLength={1500} value={summary} disabled={busy} required onChange={e=>{setSummary(e.target.value);setConfirmed(false);operation.current=crypto.randomUUID();}} placeholder="Rédigez uniquement le texte autorisé à communiquer à cette famille."/></label>
    <p className="text-xs text-slate-500">Ne copiez pas de notes privées, pièces justificatives ni données d'autres élèves.</p>
    <label className="flex gap-2 text-sm"><input type="checkbox" checked={confirmed} onChange={e=>setConfirmed(e.target.checked)} disabled={busy}/>J’ai vérifié le destinataire et le texte à communiquer.</label>
    <button className={primary} type="submit" disabled={busy||!confirmed||!parent||summary.trim().length<3}>Publier l’information</button>
   </form>}
   <h6 className="text-sm font-semibold">Historique des informations</h6>
   {data.notices.length===0?<p className="text-sm text-slate-500">Aucune information publiée.</p>:<ul className="space-y-2">{data.notices.map(n=><li key={n.id} className="rounded-xl border border-slate-200 bg-white p-3 text-sm space-y-2 break-words">
    <div className="flex flex-wrap justify-between gap-2"><strong>{n.name}</strong><span className="text-xs text-slate-600">{n.state==="withdrawn"?"Retirée":n.access_active?"Accessible":"Accès suspendu"}</span></div>
    <p className="whitespace-pre-wrap">{n.summary}</p><p className="text-xs text-slate-600">Publiée le {fmt(n.published_at)} · {n.read_at?"Consultée le "+fmt(n.read_at):"Non consultée"}</p>
    {n.withdrawn_at&&<p className="text-xs">Retirée le {fmt(n.withdrawn_at)} — {n.withdrawal_reason}</p>}
    {n.state==="published"&&(withdraw===n.id?<form className="space-y-2" onSubmit={remove}><label className="block text-sm">Motif du retrait<textarea className={field} required minLength={3} maxLength={500} value={reason} onChange={e=>setReason(e.target.value)}/></label><div className="flex gap-2"><button className={primary} disabled={busy||reason.trim().length<3}>Confirmer le retrait</button><button type="button" className={secondary} disabled={busy} onClick={()=>{setWithdraw(null);setReason("");}}>Annuler</button></div></form>:<button className={secondary} disabled={busy} onClick={()=>{setWithdraw(n.id);setReason("");}}>Retirer l’information</button>)}
   </li>)}</ul>}
  </>}
 </section>;
}
