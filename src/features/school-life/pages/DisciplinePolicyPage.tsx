import {useCallback,useEffect,useRef,useState} from "react";
import {Link,Navigate} from "react-router-dom";
import {useAuth} from "@/lib/auth/AuthProvider";
import {FOLLOWUP_RELEASED} from "../lib/followupRelease";
import {policyContext,policyCommand,policyError,type PolicyContext,type PolicyAction,type PolicyMeasure,type PolicyDelegation,type PolicyCommand,type PolicyYear} from "../api/policyApi";
const card="rounded-2xl border border-slate-200 bg-white p-4 sm:p-5 space-y-3";
const field="w-full min-w-0 rounded-xl border border-slate-200 bg-white px-3 py-2 text-sm mt-1 disabled:bg-slate-50";
const button="rounded-xl border border-slate-200 bg-white px-3 py-2 text-sm font-semibold disabled:opacity-40";
const primary="rounded-xl bg-blue-600 px-4 py-2 text-sm font-semibold text-white disabled:opacity-40";
type DraftMeasure=PolicyMeasure&{authorities:string[];delegation_ref:string;valid_from:string;valid_to:string};
const blank=(y:PolicyYear):DraftMeasure=>({code:"",label:"",authority_label:"",allow_self_decision:false,authorities:[],delegation_ref:"",valid_from:y.starts_on,valid_to:y.ends_on});
const labels:Record<PolicyAction,string>={create:"Enregistrer le brouillon",approve:"Valider le règlement",revoke:"Retirer le règlement",revoke_delegation:"Retirer la délégation",grant_review:"Accorder le mandat de réexamen",revoke_review:"Retirer le mandat de réexamen",allow_family:"Autoriser l’information aux familles",revoke_family:"Retirer l’autorisation familiale"};
const stateLabels={draft:"Brouillon",active:"Actif",revoked:"Retiré"};
type Control={policy:string;action:Exclude<PolicyAction,"create">;measure?:string;authority?:string};
function Workspace(){
 const [ctx,setCtx]=useState<PolicyContext|null>(null),[school,setSchool]=useState(""),[year,setYear]=useState("");
 const [loading,setLoading]=useState(true),[busy,setBusy]=useState(false),[error,setError]=useState(""),[success,setSuccess]=useState("");
 const [draft,setDraft]=useState<DraftMeasure[]|null>(null),[regulation,setRegulation]=useState(""),[confirmed,setConfirmed]=useState(false),[control,setControl]=useState<Control|null>(null),[reference,setReference]=useState("");
 const generation=useRef(0),working=useRef(false),draftId=useRef(""),pending=useRef<{sig:string;op:string}|null>(null);
 const reset=()=>{setDraft(null);setControl(null);setReference("");setRegulation("");setConfirmed(false);pending.current=null;};
 const load=useCallback(async(s:string,y:string)=>{
  const rev=++generation.current;setLoading(true);setError("");setCtx(null);
  try{
   let data=await policyContext(s||null,y||null);
   if(rev!==generation.current)return;
   if(!s||!y){s=data.schools[0]?.id??"";y=data.years.find(v=>v.is_current)?.id??data.years[0]?.id??"";if(s&&y)data=await policyContext(s,y);}
   if(rev!==generation.current)return;setSchool(s);setYear(y);setCtx(data);
  }catch(e){if(rev===generation.current)setError(policyError(e));}
  finally{if(rev===generation.current)setLoading(false);}
 },[]);
 const invalidate=useCallback(()=>{generation.current++;},[]);
 useEffect(()=>{void load("","");return invalidate;},[load,invalidate]);
 const selectedYear=ctx?.years.find(y=>y.id===year);
 const ready=!!ctx&&ctx.school_id===school&&ctx.year_id===year&&!!selectedYear?.is_current;
 const activePolicy=ctx?.policies.some(p=>p.state==="active");
 function change(s:string,y:string){if(working.current)return;reset();setSuccess("");void load(s,y);}
 function beginDraft(){if(!selectedYear||!ready)return;reset();draftId.current=crypto.randomUUID();setDraft([blank(selectedYear)]);setSuccess("");}
 function update(i:number,patch:Partial<DraftMeasure>){setDraft(rows=>rows?.map((r,n)=>i===n?{...r,...patch}:r)??null);}
 const validDraft=draft&&selectedYear&&regulation.trim().length>=3&&regulation.trim().length<=500&&draft.length>0&&draft.length<=100&&new Set(draft.map(r=>r.code.trim().toUpperCase())).size===draft.length&&draft.every(r=>/^[A-Z][A-Z0-9_-]{1,39}$/.test(r.code.trim().toUpperCase())&&r.label.trim().length>=3&&r.authority_label.trim().length>=3&&r.authorities.length>0&&r.delegation_ref.trim().length>=3&&r.valid_from>=selectedYear.starts_on&&r.valid_to<=selectedYear.ends_on&&r.valid_from<=r.valid_to);
 async function execute(cmd:Omit<PolicyCommand,"operation">){
  if(working.current||!ready||!cmd.confirmed)return;
  const sig=JSON.stringify(cmd);if(pending.current?.sig!==sig)pending.current={sig,op:crypto.randomUUID()};
  working.current=true;setBusy(true);setError("");setSuccess("");
  try{await policyCommand({...cmd,operation:pending.current.op});reset();setSuccess(labels[cmd.action]+" : opération enregistrée.");await load(school,year);}
  catch(e){setError(policyError(e));}finally{working.current=false;setBusy(false);}
 }
 function saveDraft(){if(!draft||!validDraft||!confirmed)return;
  const measures:PolicyMeasure[]=draft.map(r=>({code:r.code.trim().toUpperCase(),label:r.label.trim(),authority_label:r.authority_label.trim(),allow_self_decision:r.allow_self_decision}));
  const delegations:PolicyDelegation[]=draft.flatMap(r=>r.authorities.map(a=>({measure_code:r.code.trim().toUpperCase(),authority_id:a,delegation_ref:r.delegation_ref.trim(),valid_from:r.valid_from,valid_to:r.valid_to})));
  void execute({school,year,policy:draftId.current,action:"create",reference:regulation.trim(),confirmed,measures,delegations});
 }
 function beginControl(c:Control){reset();setControl(c);setSuccess("");}
 const actionsEnabled=ready&&!busy&&!draft&&!control;
 return <div className="space-y-4 pb-6 min-w-0">
  <header className="rounded-2xl border border-indigo-100 bg-gradient-to-r from-blue-50 to-indigo-50 p-5">
   <p className="text-xs font-semibold uppercase text-indigo-700">Vie scolaire</p><h1 className="mt-1 text-2xl font-bold">Règlement intérieur et discipline</h1>
   <p className="mt-2 text-sm text-slate-600">Le responsable prépare et valide le règlement de son établissement, sur la base de ses documents officiels. Aucune sanction ni information aux familles n’est générée automatiquement.</p>
   <Link to="/app/school/life-followup" className={button+" inline-block mt-3"}>Suivi de la vie scolaire</Link>
  </header>
  <section className={card}>
   <div className="flex justify-between items-center gap-2 flex-wrap"><h2 className="font-semibold">Périmètre du règlement</h2><button className={button} disabled={busy||loading} onClick={()=>change(school,year)}>Actualiser</button></div>
   <div className="grid sm:grid-cols-2 gap-3">
    <label className="text-sm">Établissement<select className={field} value={school} disabled={busy||loading||!ctx?.schools.length} onChange={e=>change(e.target.value,year)}>{!ctx?.schools.length&&<option value="">{loading?"Chargement…":"Aucun établissement habilité"}</option>}{ctx?.schools.map(s=><option key={s.id} value={s.id}>{s.name} — {s.code}</option>)}</select></label>
    <label className="text-sm">Année scolaire<select className={field} value={year} disabled={busy||loading||!ctx?.years.length} onChange={e=>change(school,e.target.value)}>{!ctx?.years.length&&<option value="">{loading?"Chargement…":"Aucune année"}</option>}{ctx?.years.map(y=><option key={y.id} value={y.id}>{y.name}{y.is_current?" · Active":""}</option>)}</select></label>
   </div>
   {ctx&&<p role="status" className={"rounded-xl p-3 text-sm "+(activePolicy?"bg-emerald-50 text-emerald-900":"bg-amber-50 text-amber-900")}>{activePolicy?"Règlement actif. Les décisions individuelles et les éventuels recours restent des opérations distinctes.":"Aucun règlement validé pour ce périmètre. Les décisions et la communication disciplinaire aux familles restent verrouillées."}</p>}
  </section>
  {error&&<p role="alert" className="rounded-xl bg-red-50 p-3 text-sm text-red-800">{error}</p>}{success&&<p role="status" className="rounded-xl bg-emerald-50 p-3 text-sm text-emerald-800">{success}</p>}
  {ctx&&<section className={card}>
   <div className="flex flex-wrap justify-between gap-2 items-center"><h2 className="font-semibold">Versions du règlement intérieur</h2><button className={primary} disabled={!actionsEnabled} onClick={beginDraft}>Nouveau brouillon</button></div>
   {!ctx.policies.length&&<p className="text-sm text-slate-500">Aucun règlement enregistré pour ce périmètre.</p>}
   {ctx.policies.map(p=><article key={p.id} className="rounded-xl border border-slate-200 p-4 space-y-3">
    <div className="flex flex-wrap justify-between gap-2"><div><h3 className="font-semibold break-words">{p.regulation_ref}</h3><p className="text-xs text-slate-500">{p.measures.length} mesure(s) · {new Date(p.created_at).toLocaleDateString("fr-FR")} · {p.approval_ref??"Non validé"}</p></div><span className="rounded-full bg-slate-100 px-3 py-1 text-xs font-semibold">{stateLabels[p.state]}</span></div>
    <div className="flex flex-wrap gap-2">
     {p.state==="draft"&&<button className={primary} disabled={!actionsEnabled||!!activePolicy} onClick={()=>beginControl({policy:p.id,action:"approve"})}>Valider le règlement</button>}
     {p.state==="active"&&<button className={button} disabled={!actionsEnabled} onClick={()=>beginControl({policy:p.id,action:"revoke"})}>Retirer le règlement</button>}
     {p.state==="draft"&&activePolicy&&<p className="text-xs text-slate-500">Retirez explicitement la version active avant d’en valider une autre.</p>}
    </div>
    <details><summary className="cursor-pointer text-sm font-semibold">Mesures et autorités nominatives</summary>
     <div className="mt-2 space-y-3">{p.measures.map(m=><div key={m.code} className="rounded-xl bg-slate-50 p-3"><p className="font-semibold text-sm">{m.code} — {m.label}</p><p className="text-xs text-slate-600">{m.authority_label} · {m.allow_self_decision?"Proposition et décision par la même autorité autorisées selon règlement":"Autorité de décision distincte requise"}</p>
      {p.delegations.filter(d=>d.measure_code===m.code).map(d=>{const review=p.reviews.find(r=>r.measure_code===m.code&&r.authority_id===d.authority_id);return <div key={d.authority_id} className="mt-2 rounded-lg bg-white border border-slate-200 p-2 space-y-1"><p className="text-sm font-semibold">{d.authority_name} · {d.revoked_at?"Délégation retirée":d.current?"Délégation en cours":"Délégation non active"}</p><p className="text-xs text-slate-500">{d.delegation_ref} · {d.valid_from} au {d.valid_to}</p>{review&&<p className="text-xs">Mandat de réexamen : {review.revoked_at?"retiré":review.review_ref}</p>}
       {p.state==="active"&&<div className="flex flex-wrap gap-1">{!d.revoked_at&&<button className={button} disabled={!actionsEnabled} onClick={()=>beginControl({policy:p.id,action:"revoke_delegation",measure:m.code,authority:d.authority_id})}>Retirer délégation</button>}{d.current&&!review&&<button className={button} disabled={!actionsEnabled} onClick={()=>beginControl({policy:p.id,action:"grant_review",measure:m.code,authority:d.authority_id})}>Mandat de réexamen</button>}{review&&!review.revoked_at&&<button className={button} disabled={!actionsEnabled} onClick={()=>beginControl({policy:p.id,action:"revoke_review",measure:m.code,authority:d.authority_id})}>Retirer mandat</button>}</div>}
      </div>;})}</div>)}</div>
    </details>
    <details><summary className="cursor-pointer text-sm font-semibold">Communication aux familles</summary><p className="text-sm text-slate-600 mt-2">{p.family?(p.family.revoked_at?"Autorisation retirée":p.state!=="active"?"Inactive — règlement retiré":"Autorisation enregistrée : "+p.family.approval_ref):"Non autorisée."} Aucune notification automatique ; seuls les extraits individuels explicitement publiés sont accessibles aux familles habilitées.</p>
     {p.state==="active"&&!p.family&&<button className={button+" mt-2"} disabled={!actionsEnabled} onClick={()=>beginControl({policy:p.id,action:"allow_family"})}>Autoriser l’information aux familles</button>}
     {p.state==="active"&&p.family&&!p.family.revoked_at&&<button className={button+" mt-2"} disabled={!actionsEnabled} onClick={()=>beginControl({policy:p.id,action:"revoke_family"})}>Retirer l’autorisation familiale</button>}
    </details>
    {!!p.events.length&&<details><summary className="cursor-pointer text-sm font-semibold">Journal des validations</summary><ul className="mt-2 text-sm space-y-1 text-slate-600">{p.events.map((e,i)=><li key={i}>{labels[e.action]} · {e.reference} · {ctx.authorities.find(a=>a.id===e.actor_id)?.name??"Responsable historique"} · {new Date(e.occurred_at).toLocaleString("fr-FR")}</li>)}</ul></details>}
   </article>)}
  </section>}
  {draft&&selectedYear&&<form aria-label="Préparer le règlement intérieur" className={card} onSubmit={e=>{e.preventDefault();saveDraft();}}>
   <h2 className="font-semibold text-lg">Nouveau règlement — brouillon</h2>
   <label className="text-sm block">Référence du règlement intérieur officiel<input className={field} value={regulation} onChange={e=>setRegulation(e.target.value)} required maxLength={500} disabled={busy}/></label>
   <p className="text-xs text-slate-600">Saisissez uniquement les mesures et les délégations effectivement prévues par votre règlement. Aucun catalogue prédéfini n’est imposé par SCHOOLNET. Lorsque le règlement exige une autorité distincte, celle-ci doit disposer d’un compte de responsable habilité.</p>
   {draft.map((r,i)=><fieldset className="rounded-xl border border-slate-200 p-3 space-y-3" key={i} disabled={busy}><legend className="font-semibold px-1">Mesure {i+1}</legend>
    <div className="grid sm:grid-cols-2 gap-3"><label className="text-sm">Code<input className={field} value={r.code} onChange={e=>update(i,{code:e.target.value.toUpperCase()})} maxLength={40} required/></label><label className="text-sm">Libellé prévu par le règlement<input className={field} value={r.label} onChange={e=>update(i,{label:e.target.value})} maxLength={160} required/></label><label className="text-sm sm:col-span-2">Fonction de l’autorité compétente<input className={field} value={r.authority_label} onChange={e=>update(i,{authority_label:e.target.value})} maxLength={160} required/></label></div>
    <label className="flex gap-2 items-start text-sm"><input type="checkbox" checked={r.allow_self_decision} onChange={e=>update(i,{allow_self_decision:e.target.checked})}/>Le règlement autorise la même autorité à proposer et décider de cette mesure.</label>
    <div className="text-sm"><p className="font-semibold">Autorités habilitées</p>{!ctx?.authorities.length&&<p className="text-red-700">Aucun responsable local habilité.</p>}{ctx?.authorities.map(a=><label key={a.id} className="flex gap-2 mt-2 items-center"><input type="checkbox" checked={r.authorities.includes(a.id)} onChange={e=>update(i,{authorities:e.target.checked?[...r.authorities,a.id]:r.authorities.filter(id=>id!==a.id)})}/>{a.name}</label>)}</div>
    <label className="text-sm block">Référence nominative de délégation<input className={field} value={r.delegation_ref} onChange={e=>update(i,{delegation_ref:e.target.value})} maxLength={500} required/></label>
    <div className="grid sm:grid-cols-2 gap-3"><label className="text-sm">Début de validité<input type="date" className={field} min={selectedYear.starts_on} max={selectedYear.ends_on} value={r.valid_from} onChange={e=>update(i,{valid_from:e.target.value})} required/></label><label className="text-sm">Fin de validité<input type="date" className={field} min={selectedYear.starts_on} max={selectedYear.ends_on} value={r.valid_to} onChange={e=>update(i,{valid_to:e.target.value})} required/></label></div>
    <button type="button" className={button} disabled={draft.length===1} onClick={()=>setDraft(rows=>rows?.filter((_,n)=>n!==i)??null)}>Retirer cette mesure</button>
   </fieldset>)}
   <button type="button" className={button} disabled={busy||draft.length>=100} onClick={()=>setDraft(rows=>[...(rows??[]),blank(selectedYear)])}>Ajouter une mesure</button>
   <label className="flex gap-2 items-start text-sm"><input type="checkbox" checked={confirmed} onChange={e=>setConfirmed(e.target.checked)} disabled={busy}/>Je confirme que les mesures et délégations saisies correspondent au règlement officiel de mon établissement.</label>
   <div className="flex flex-wrap gap-2"><button type="submit" className={primary} disabled={busy||!validDraft||!confirmed}>Enregistrer le brouillon</button><button type="button" className={button} disabled={busy} onClick={reset}>Annuler</button></div>
  </form>}
  {control&&<section className={card}>
   <h2 className="font-semibold text-lg">{labels[control.action]}</h2>
   <p className="text-sm text-slate-600">{control.action==="revoke"?"Le règlement retiré reste archivé. Ses délégations et les informations familiales liées ne seront plus accessibles selon les contrôles existants.":control.action==="grant_review"?"Le réexamen individuel exige une autorité différente du décideur et du responsable initial, conformément aux contrôles existants.":control.action==="allow_family"?"Autorise uniquement la publication manuelle d’extraits disciplinaires aux familles habilitées. Aucun envoi automatique.":"Cette action est nominative, tracée et n’applique aucune sanction automatique."}</p>
   <label className="text-sm block">Référence officielle / motif<input className={field} value={reference} onChange={e=>setReference(e.target.value)} maxLength={500} disabled={busy}/></label>
   <label className="flex gap-2 items-start text-sm"><input type="checkbox" checked={confirmed} onChange={e=>setConfirmed(e.target.checked)} disabled={busy}/>Je confirme cette décision administrative au nom de mon établissement.</label>
   <div className="flex gap-2 flex-wrap"><button className={primary} disabled={busy||!confirmed||reference.trim().length<3} onClick={()=>void execute({school,year,...control,confirmed,reference:reference.trim()})}>Confirmer</button><button className={button} disabled={busy} onClick={reset}>Annuler</button></div>
  </section>}
 </div>;
}
export default function DisciplinePolicyPage(){
 const {user,loading}=useAuth();if(loading)return <p>Chargement…</p>;
 if(!FOLLOWUP_RELEASED||!user||user.isDemo||user.role!=="school_admin")return <Navigate to="/app/forbidden" replace/>;
 return <Workspace key={user.id}/>;
}
