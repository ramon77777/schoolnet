import { useCallback, useEffect, useRef, useState, type FormEvent } from "react";
import { supabase } from "@/lib/supabaseClient";
import type { PublicPricingPlan } from "@/features/public/lib/publicCms";
import AdminPublicPricingEditor from "../components/public-site/AdminPublicPricingEditor";

type Person = { id:string; name:string };
type Context = {plans:PublicPricingPlan[];students:Person[];parents:(Person & {children:string[]})[]};
type Subscription = {
 id:string; owner_id:string; owner_name:string; beneficiaries:string[]; beneficiary_names:string[];
 plan_id:string; plan_snapshot:PublicPricingPlan; starts_on:string; ends_on:string;
 state:"planned"|"active"|"paused"|"cancelled"; effective_state:string; revision:number;
};
const states:Record<string,string>={planned:"À activer",active:"Actif",paused:"Suspendu",cancelled:"Annulé",expired:"Expiré",upcoming:"À venir"};
const message=(e:unknown)=>e&&typeof e==="object"&&"message" in e?String(e.message):"Opération indisponible.";
const today=()=>new Date().toISOString().slice(0,10);
const dateLabel=(v:string)=>new Intl.DateTimeFormat("fr-FR",{timeZone:"UTC"}).format(new Date(v+"T00:00:00Z"));

export default function AdminSchoolnetSubscriptions() {
 const [tab,setTab]=useState<"offers"|"subscriptions">("offers");
 return <main className="space-y-5 pb-10"><header className="sn-card p-5 md:p-7"><p className="text-xs font-bold uppercase tracking-wider text-blue-700">SCHOOLNET Général</p><h1 className="mt-2 text-2xl font-extrabold text-slate-950">Offres et abonnements</h1><p className="mt-2 text-sm text-slate-600">Préparez les offres et suivez les périodes convenues avec les apprenants libres et leurs familles.</p></header>
  <div className="sn-card flex flex-wrap gap-2 p-2" role="tablist" aria-label="Offres et abonnements">{([['offers','Offres et tarifs'],['subscriptions','Suivi des abonnements']] as const).map(([key,label])=><button key={key} type="button" role="tab" aria-selected={tab===key} aria-controls={key+"-panel"} id={key+"-tab"} className={tab===key?"sn-btn-primary":"sn-btn-ghost"} onClick={()=>setTab(key)}>{label}</button>)}</div>
  <section role="tabpanel" id={tab+"-panel"} aria-labelledby={tab+"-tab"}>{tab==="offers"?<AdminPublicPricingEditor/>:<SubscriptionRegistry/>}</section>
 </main>;
}

function SubscriptionRegistry() {
 const [context,setContext]=useState<Context|null>(null);
 const [rows,setRows]=useState<Subscription[]>([]);
 const [total,setTotal]=useState(0);
 const [page,setPage]=useState(0);
 const [loading,setLoading]=useState(true);
 const [busy,setBusy]=useState(false);
 const [error,setError]=useState("");
 const [success,setSuccess]=useState("");
 const [form,setForm]=useState({plan:"",owner:"",people:[] as string[],start:today(),reason:""});
 const operation=useRef(crypto.randomUUID());
 const [action,setAction]=useState<{row:Subscription;target:string;reason:string}|null>(null);
 const load=useCallback(async()=>{
  setLoading(true);setError("");
  try {
   const [c,list]=await Promise.all([supabase.rpc("admin_sg_subscription_context"),supabase.rpc("admin_sg_subscriptions",{p_offset:page*20,p_limit:20})]);
   if(c.error)throw c.error;if(list.error)throw list.error;
   if(!c.data || !Array.isArray(c.data.plans)||!Array.isArray(c.data.students)||!Array.isArray(c.data.parents)||!list.data||!Array.isArray(list.data.rows)||!Number.isInteger(list.data.total))throw new Error("Registre des abonnements incomplet.");
   setContext(c.data as Context);setRows(list.data.rows as Subscription[]);setTotal(list.data.total);
  }catch(e){setError(message(e));setContext(null);setRows([]);}finally{setLoading(false);}
 },[page]);
 useEffect(()=>{void load();},[load]);
 const plan=context?.plans.find(p=>p.id===form.plan);
 const family=plan?.audience==="family";
 const owners=family?context?.parents:context?.students;
 const parent=context?.parents.find(p=>p.id===form.owner);
 const children=(context?.students??[]).filter(p=>parent?.children.includes(p.id));
 function change(patch:Partial<typeof form>){operation.current=crypto.randomUUID();setForm(f=>({...f,...patch}));setError("");setSuccess("");}
 async function create(event:FormEvent){
  event.preventDefault();if(busy||!plan)return;
  setBusy(true);setError("");setSuccess("");
  try{
   const{error:e}=await supabase.rpc("admin_sg_subscription_create",{p_operation:operation.current,p_plan:plan.id,p_plan_updated:plan.updated_at,p_owner:form.owner,p_people:family?form.people:[form.owner],p_start:form.start,p_reason:form.reason});
   if(e)throw e;operation.current=crypto.randomUUID();setForm(f=>({...f,reason:""}));setSuccess("Abonnement préparé. Vérifiez les conditions convenues avant son activation administrative.");
   if(page!==0)setPage(0);else await load();
  }catch(e){setError(message(e));}finally{setBusy(false);}
 }
 async function applyAction(event:FormEvent){
  event.preventDefault();if(!action||busy)return;setBusy(true);setError("");setSuccess("");
  try{
   const{error:e}=await supabase.rpc("admin_sg_subscription_state",{p_id:action.row.id,p_revision:action.row.revision,p_state:action.target,p_reason:action.reason});
   if(e)throw e;setAction(null);setSuccess("État de l’abonnement mis à jour. Les accès pédagogiques restent gérés par les inscriptions et les affectations.");await load();
  }catch(e){setError(message(e));}finally{setBusy(false);}
 }
 function renew(row:Subscription){
  const start=new Date(row.ends_on+"T00:00:00Z");start.setUTCDate(start.getUTCDate()+1);
  change({plan:context?.plans.some(p=>p.id===row.plan_id)?row.plan_id:"",owner:row.owner_id,people:row.beneficiaries,start:start.toISOString().slice(0,10),reason:"Renouvellement de l’abonnement précédent"});
  setSuccess("Renouvellement prérempli ci-dessous : vérifiez l’offre et son tarif actuel, puis enregistrez une nouvelle période.");
 }
 return <div className="space-y-5">
  <div className="sn-card p-4 text-sm leading-6 text-slate-600">Ce registre suit les abonnements SCHOOLNET. L’activation est administrative : elle ne vaut pas confirmation de paiement. Les paiements sont traités séparément et aucune expiration ne coupe automatiquement les accès aux cours.</div>
  {error&&<p role="alert" className="sn-card bg-red-50 p-4 text-sm text-red-800">{error}</p>}{success&&<p role="status" className="sn-card bg-emerald-50 p-4 text-sm text-emerald-800">{success}</p>}
  <section className="sn-card space-y-4 p-5"><div className="flex flex-wrap justify-between gap-3"><h2 className="text-lg font-bold">Abonnements enregistrés ({total})</h2><button type="button" disabled={busy||loading} className="sn-btn-ghost" onClick={()=>void load()}>Actualiser</button></div>
   {loading?<p role="status" className="text-sm">Chargement…</p>:!rows.length?<p className="rounded-xl bg-slate-50 p-5 text-sm text-slate-600">Aucun abonnement enregistré. Publiez une offre adaptée et utilisez les apprenants libres admis pour préparer la première période.</p>:<div className="grid gap-3 lg:grid-cols-2">{rows.map(row=><article key={row.id} className="rounded-2xl border border-slate-200 p-4">
    <div className="flex justify-between gap-3"><h3 className="font-bold">{row.owner_name}</h3><span className="rounded-full bg-blue-50 px-3 py-1 text-xs font-semibold text-blue-700">{states[row.effective_state]??row.effective_state}</span></div>
    <p className="mt-2 text-sm font-semibold">{row.plan_snapshot.name} · {new Intl.NumberFormat("fr-FR").format(Number(row.plan_snapshot.price_amount))} {row.plan_snapshot.currency==="XOF"?"FCFA":row.plan_snapshot.currency}</p>
    <p className="text-sm text-slate-600">Du {dateLabel(row.starts_on)} au {dateLabel(row.ends_on)} · {row.plan_snapshot.billing_months} mois</p>
    <p className="mt-2 text-sm text-slate-600">Bénéficiaires : {row.beneficiary_names.join(", ")}</p><p className="mt-1 text-xs text-slate-500">Tarif conservé à l’enregistrement.</p>
    <div className="mt-3 flex flex-wrap gap-2">
     {row.state!=="cancelled"&&row.effective_state!=="expired"&&<>
      {row.state!=="active"&&<button disabled={busy} className="sn-btn-ghost" type="button" onClick={()=>setAction({row,target:"active",reason:""})}>Activer</button>}
      {row.state==="active"&&<button disabled={busy} className="sn-btn-ghost" type="button" onClick={()=>setAction({row,target:"paused",reason:""})}>Suspendre</button>}
      <button disabled={busy} className="sn-btn-ghost" type="button" onClick={()=>setAction({row,target:"cancelled",reason:""})}>Annuler</button></>}
     <button disabled={busy} className="sn-btn-ghost" type="button" onClick={()=>renew(row)}>Préparer le renouvellement</button>
    </div></article>)}</div>}
   <div className="flex items-center justify-between gap-3 text-sm"><button type="button" disabled={busy||loading||page===0} className="sn-btn-ghost" onClick={()=>setPage(p=>p-1)}>Précédent</button><span>Page {page+1} / {Math.max(1,Math.ceil(total/20))}</span><button type="button" disabled={busy||loading||(page+1)*20>=total} className="sn-btn-ghost" onClick={()=>setPage(p=>p+1)}>Suivant</button></div>
  </section>
  {action&&<form onSubmit={e=>void applyAction(e)} className="sn-card space-y-3 border border-blue-200 p-5"><h2 className="font-bold">{states[action.target]} · {action.row.owner_name}</h2><label className="block text-sm">Motif<textarea required minLength={3} maxLength={500} value={action.reason} onChange={e=>setAction({...action,reason:e.target.value})} className="sn-input mt-1 w-full"/></label><div className="flex gap-2"><button type="submit" disabled={busy} className="sn-btn-primary">Confirmer</button><button type="button" disabled={busy} onClick={()=>setAction(null)} className="sn-btn-ghost">Fermer</button></div></form>}
  <form onSubmit={e=>void create(e)} className="sn-card space-y-4 p-5"><h2 className="text-lg font-bold">Préparer un abonnement</h2>
   <div className="grid gap-4 sm:grid-cols-2"><label className="text-sm font-semibold">Offre publiée<select required disabled={busy||loading} className="sn-input mt-1 w-full" value={form.plan} onChange={e=>change({plan:e.target.value,owner:"",people:[]})}><option value="">Choisir une offre</option>{context?.plans.map(p=><option key={p.id} value={p.id}>{p.name} · {p.price_amount} {p.currency} / {p.billing_months} mois</option>)}</select></label>
    <label className="text-sm font-semibold">{family?"Parent titulaire":"Apprenant titulaire"}<select required disabled={busy||!plan} className="sn-input mt-1 w-full" value={form.owner} onChange={e=>change({owner:e.target.value,people:[]})}><option value="">Choisir</option>{owners?.map(p=><option key={p.id} value={p.id}>{p.name}</option>)}</select></label>
    <label className="text-sm font-semibold">Début de période<input required disabled={busy} className="sn-input mt-1 w-full" type="date" value={form.start} onChange={e=>change({start:e.target.value})}/></label>
    <p className="self-end rounded-xl bg-slate-50 p-3 text-sm text-slate-600">La date de fin est calculée à l’enregistrement selon la durée de l’offre. Le tarif et les bénéficiaires sont conservés pour cette période.</p>
   </div>
   {family&&form.owner&&<fieldset className="rounded-xl border border-slate-200 p-4"><legend className="px-1 text-sm font-semibold">Enfants rattachés · maximum {plan?.max_learners}</legend><div className="flex flex-wrap gap-4">{children.map(c=><label key={c.id} className="flex items-center gap-2 text-sm"><input type="checkbox" disabled={busy||(!form.people.includes(c.id)&&form.people.length>=(plan?.max_learners??1))} checked={form.people.includes(c.id)} onChange={e=>change({people:e.target.checked?[...form.people,c.id]:form.people.filter(id=>id!==c.id)})}/>{c.name}</label>)}</div></fieldset>}
   <label className="block text-sm font-semibold">Motif ou référence administrative<textarea required minLength={3} maxLength={500} disabled={busy} className="sn-input mt-1 w-full" value={form.reason} onChange={e=>change({reason:e.target.value})}/></label>
   <p className="text-xs text-slate-500">Seuls les apprenants libres ayant une inscription active et leurs parents rattachés sont proposés. Les inscriptions restent inchangées.</p>
   <button type="submit" className="sn-btn-primary" disabled={busy||loading||!plan||!form.owner||(family&&!form.people.length)}>Enregistrer la période à activer</button>
  </form>
 </div>;
}
