import {financeReleased,realScopeClosed,type FinanceMode,realFinancePaths} from "../lib/financeMode";
import RealFinancePreparation from "../components/RealFinancePreparation";
import RealFinanceNavigation from "../components/RealFinanceNavigation";
import {useCallback,useEffect,useRef,useState} from "react";
import {Navigate,Link} from "react-router-dom";
import {useAuth} from "@/lib/auth/AuthProvider";
import {FINANCIAL_CONTROL_RELEASED} from "../lib/financialControlRelease";
import {financialDashboard,financialError} from "../api/financialControlApi";
import {tariffContext,scopeDenied,type Context} from "../api/tariffsApi";
import type {ClaimScope} from "../api/claimsApi";
import {accountState,coverage,labels,PAGE_SIZE,statuses,type Dashboard,type Filter,type Status} from "../lib/financialControlModel";
import {money} from "../lib/tariffModel";
import {methods} from "../lib/paymentsModel";
const card="rounded-2xl border border-slate-200 bg-white p-4 md:p-5";
const field="w-full min-w-0 rounded-xl border border-slate-200 bg-white px-3 py-2 text-sm";
const btn="rounded-xl border border-slate-200 bg-white px-3 py-2 text-sm font-semibold disabled:opacity-40";
const defaults:Filter={status:"all",search:"",offset:0};
const dateFr=(s:string)=>s.split("-").reverse().join("/");
const pct=(v:number|null)=>v===null?"—":new Intl.NumberFormat("fr-FR",{maximumFractionDigits:1}).format(v)+" %";
function Metric({name,value,detail,tone=""}:{name:string;value:string;detail?:string;tone?:string}){return <section className={card} aria-label={name}><p className="text-sm font-medium text-slate-600">{name}</p><p className={"mt-2 text-xl font-extrabold break-words "+tone}>{value}</p>{detail&&<p className="text-xs mt-2 text-slate-500">{detail}</p>}</section>;}
export default function SchoolFinancialControlPage({mode="TEST"}:{mode?:FinanceMode}){
 const real=mode==="REAL";
 const {user}=useAuth(),permitted=financeReleased(mode,FINANCIAL_CONTROL_RELEASED)&&user&&!user.isDemo&&user.role==="school_admin";
 const [ctx,setCtx]=useState<Context|null>(null),[scope,setScope]=useState<ClaimScope>({school:"",year:"",mode}),[filter,setFilter]=useState<Filter>(defaults),[draft,setDraft]=useState("");
 const [data,setData]=useState<Dashboard|null>(null),[loading,setLoading]=useState(true),[error,setError]=useState("");
 const epoch=useRef(0);
 const clear=useCallback(()=>{++epoch.current;setData(null);setError("");setLoading(false);},[]);
 const reload=useCallback(async()=>{if(!permitted)return;clear();setCtx(null);setLoading(true);const generation=epoch.current;try{const c=await tariffContext(mode);if(generation!==epoch.current)return;setCtx(c);setScope(old=>({mode,school:c.schools.some(s=>s.id===old.school)?old.school:c.schools[0]?.id??"",year:c.years.some(y=>y.id===old.year)?old.year:c.years.find(y=>y.is_current)?.id??c.years[0]?.id??""}));setFilter(old=>({...old,offset:0}));}catch(e){if(generation===epoch.current)setError(financialError(e));}finally{if(generation===epoch.current)setLoading(false);}},[permitted,clear,mode]);
 const invalidate=useCallback(()=>{++epoch.current;},[]);
 useEffect(()=>{void reload();return invalidate;},[reload,user?.id,invalidate]);
 useEffect(()=>{if(!permitted||!ctx||!scope.school||!scope.year)return;const generation=++epoch.current;setData(null);setError("");setLoading(true);financialDashboard(scope,filter).then(result=>{if(generation===epoch.current)setData(result);}).catch(e=>{if(generation===epoch.current){if(scopeDenied(e)){clear();setCtx(null);}setError(financialError(e));}}).finally(()=>{if(generation===epoch.current)setLoading(false);});},[permitted,ctx,scope,filter,clear]);
 useEffect(()=>{const visibility=()=>{if(document.hidden){clear();setCtx(null);}else void reload();};document.addEventListener("visibilitychange",visibility);return()=>document.removeEventListener("visibilitychange",visibility);},[clear,reload]);
 function changeScope(s:ClaimScope){clear();setScope(s);setFilter(defaults);setDraft("");}
 function changeFilter(f:Filter){clear();setFilter(f);}
 if(!permitted)return <Navigate to="/app/school/dashboard" replace/>;
 const t=data?.totals;
 return <div className="space-y-4 min-w-0">
 <header className="rounded-2xl bg-gradient-to-br from-sky-50 to-indigo-100 p-5 md:p-7"><p className="text-xs font-semibold text-indigo-700">SCHOOLNET V9 · 7.E · GESTION FINANCIÈRE</p><h1 className="text-2xl font-extrabold mt-2">Suivi financier</h1><p className="text-sm text-slate-600 mt-2">{!real&&"Démonstration TEST · "}Situation des créances déjà émises, en lecture seule. Aucun mouvement de fonds, aucune relance ni écriture comptable.</p><div className="flex flex-wrap gap-3 mt-3 text-sm font-semibold text-blue-700"><Link to={real?realFinancePaths.claims:"/app/school/fee-claims"}>Créances scolaires</Link><Link to={real?realFinancePaths.payments:"/app/school/fee-payments"}>Encaissements et reçus</Link></div><p className="mt-3 inline-block rounded-full bg-amber-100 px-3 py-1 text-xs font-semibold text-amber-900">{real?"Registre financier réel":"Démonstration TEST — aucun encaissement réel"}</p>{real&&<RealFinanceNavigation/>}</header>
 {error&&<p role="alert" className="rounded-xl bg-rose-50 p-3 text-sm text-rose-800">{error}</p>}
 <section className={card}><div className="flex justify-between flex-wrap gap-2"><h2 className="font-bold">Périmètre scolaire</h2><button className={btn} onClick={()=>void reload()}>Actualiser</button></div>
 {loading&&!ctx?<p className="text-sm mt-2">Chargement…</p>:real&&ctx&&!ctx.schools.length?<RealFinancePreparation key={user.id}/>:ctx&&!ctx.schools.length?<p className="text-sm mt-2">{real?realScopeClosed:"Aucun établissement habilité."}</p>:ctx&&<div className="grid sm:grid-cols-2 gap-3 mt-3"><label className="text-sm">Établissement<select aria-label="Établissement" className={field} value={scope.school} onChange={e=>changeScope({...scope,school:e.target.value})}>{ctx.schools.map(s=><option key={s.id} value={s.id}>{s.name} — {s.code}</option>)}</select></label><label className="text-sm">Année scolaire<select aria-label="Année scolaire" className={field} value={scope.year} onChange={e=>changeScope({...scope,year:e.target.value})}>{ctx.years.map(y=><option key={y.id} value={y.id}>{y.name}{y.is_current?" (active)":""}</option>)}</select></label></div>}</section>
 {loading&&ctx&&<p role="status" className="text-sm text-slate-600">Actualisation des données financières…</p>}
 {data&&t&&<>
 <p className="text-xs text-slate-600">Situation au {dateFr(data.server_date)} · montants de la totalité de l’établissement et de l’année sélectionnés, indépendants du filtre de liste.</p>
 {!data.registry_available&&<p className="rounded-xl bg-amber-50 p-3 text-sm text-amber-900">Registre officiel indisponible. Le suivi couvre uniquement les créances déjà enregistrées, pas l’ensemble des élèves inscrits.</p>}
 <div className="grid sm:grid-cols-2 xl:grid-cols-4 gap-3">
 <Metric name="Créances nettes" value={money(t.net)} detail={t.claim_count+" comptes enregistrés"}/>
 <Metric name="Encaissements" value={money(t.paid)} detail={pct(coverage(t.paid,t.net))+" des créances nettes"} tone="text-emerald-700"/>
 <Metric name="Reste dû" value={money(t.balance)} detail={t.outstanding_count+" comptes avec reste dû"}/>
 <Metric name="Montants en retard" value={money(t.overdue)} detail={t.overdue_count+" comptes en retard"} tone="text-amber-800"/>
 </div>
 <div className="grid lg:grid-cols-2 gap-3"><section className={card}><h2 className="font-bold">Situation des créances</h2><dl className="mt-3 divide-y divide-slate-100 text-sm">{[["Montant brut",money(t.gross)],["Remises",money(t.discounts)],["Échéances antérieures impayées",money(t.overdue)],["À payer aujourd’hui",money(t.due_today)],["Échéances futures",money(t.future)],["Comptes soldés",String(t.settled_count)],["Comptes non soldés sans retard",String(t.outstanding_not_overdue_count)]].map(([k,v])=><div key={k} className="flex justify-between flex-wrap gap-2 py-2"><dt className="text-slate-600">{k}</dt><dd className="font-semibold">{v}</dd></div>)}</dl></section>
 <section className={card}><h2 className="font-bold">Encaissements et reçus</h2><div className="text-sm mt-3 space-y-3">{data.modes.map(m=><div key={m.method}><div className="flex flex-wrap justify-between gap-2"><span>{methods[m.method]} · {m.payment_count}</span><strong>{money(m.amount)}</strong></div><div className="mt-1 h-2 rounded-full bg-slate-100 overflow-hidden"><div className="h-full rounded-full bg-blue-600" style={{width:(coverage(m.amount,t.paid)??0)+"%"}}/></div></div>)}</div><div className="border-t border-slate-100 mt-4 pt-3 text-sm"><p>Reçus émis : <strong>{t.receipt_count} / {t.payment_count}</strong> ({pct(coverage(t.receipt_count,t.payment_count))})</p><p className="text-slate-600 mt-1">{t.payment_count-t.receipt_count} encaissement(s) sans reçu</p>{t.reversal_count!==undefined&&<div className="mt-3 rounded-xl bg-amber-50 p-3 text-amber-900"><p>Contre-écritures : <strong>{t.reversal_count}</strong> · {money(t.reversed_amount??0)}</p><p className="text-xs">{t.reversed_receipt_count??0} reçu(s) historique(s) non utilisable(s). Les encaissements actifs excluent les contre-écritures.</p></div>}</div></section></div>
 </>}
 {ctx&&scope.school&&scope.year&&<section className={card}><h2 className="font-bold">Comptes scolaires</h2><form className="grid sm:grid-cols-[1fr_1fr_auto] gap-3 mt-3 items-end" onSubmit={e=>{e.preventDefault();changeFilter({...filter,search:draft.trim(),offset:0});}}><label className="text-sm">État du compte<select aria-label="État du compte" className={field} value={filter.status} onChange={e=>changeFilter({...filter,status:e.target.value as Status,offset:0})}>{statuses.map(s=><option value={s} key={s}>{labels[s]}</option>)}</select></label><label className="text-sm">Rechercher<input className={field} aria-label="Rechercher" placeholder="Élève, inscription, classe" value={draft} maxLength={80} onChange={e=>setDraft(e.target.value)}/></label><button type="submit" className={btn}>Rechercher</button></form>
 {data&&<><p className="text-xs text-slate-500 mt-3">{data.filtered_count} compte(s) correspondant au filtre</p>{!data.rows.length?<p className="text-sm mt-3">Aucun compte pour ce filtre.</p>:<ul className="divide-y divide-slate-100 mt-3">{data.rows.map(r=><li key={r.id} className="py-3 grid gap-2 lg:grid-cols-[minmax(0,1.6fr)_repeat(3,minmax(0,1fr))_minmax(0,1.1fr)] items-center text-sm"><div className="min-w-0 break-words"><p className="font-semibold">{r.student_name}</p><p className="text-xs text-slate-500">{r.enrollment_number} · {r.class_name}</p></div>{[["Net",r.net_total],["Encaissé",r.paid],["Reste dû",r.balance]].map(([k,v])=><div key={k}><p className="text-xs text-slate-500">{k}</p><p className="font-semibold break-words">{money(Number(v))}</p></div>)}<div><p className={r.overdue?"text-amber-800 font-semibold":r.balance===0?"text-emerald-700 font-semibold":"font-semibold text-slate-700"}>{accountState(r)}</p>{r.overdue>0&&<p>{money(r.overdue)} en retard</p>}{r.first_unpaid_due_on&&<p className="text-xs text-slate-500">Échéance : {dateFr(r.first_unpaid_due_on)}</p>}<p className="text-xs text-slate-500">Reçus : {r.receipt_count}/{r.payment_count}</p>{!!r.reversal_count&&<p className="text-xs text-amber-800">{r.reversal_count} contre-écriture(s) · {money(r.reversed_amount??0)}</p>}</div></li>)}</ul>}
 <div className="flex flex-wrap justify-between gap-2 mt-3"><button className={btn} disabled={filter.offset===0} onClick={()=>changeFilter({...filter,offset:filter.offset-PAGE_SIZE})}>Précédent</button><button className={btn} disabled={!data.has_more} onClick={()=>changeFilter({...filter,offset:filter.offset+PAGE_SIZE})}>Suivant</button></div></>}
 </section>}
 </div>;
}
