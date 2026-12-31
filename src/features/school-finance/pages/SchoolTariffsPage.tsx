import {financeReleased,type FinanceMode,testFeeCode,testFeeLabel} from "../lib/financeMode";
import {tariffPreparationLevels,tariffPreparationSelection,tariffPreparationRights} from "../lib/financePreparationModel";
import RealFinanceNavigation from "../components/RealFinanceNavigation";
import {useCallback,useEffect,useRef,useState} from "react";
import {Navigate} from "react-router-dom";
import {useAuth} from "@/lib/auth/AuthProvider";
import {TARIFFS_RELEASED} from "../lib/tariffsRelease";
import {tariffContext,tariffPreparationContext,isTariffPreparationContext,tariffList,tariffGet,tariffCommand,tariffLocalPublish,tariffError,scopeDenied,type Context,type TariffPreparationContext,type Scope,type TariffList,type Detail,type Action} from "../api/tariffsApi";
import {emptyFee,feeDraft,money,validateFees,type DraftFee} from "../lib/tariffModel";
const selectStyle="w-full min-w-0 rounded-xl border border-slate-200 bg-white px-3 py-2 text-sm";
const field="w-full min-w-0 rounded-lg border border-slate-200 px-3 py-2 text-sm";
const btn="rounded-xl border border-slate-200 bg-white px-3 py-2 text-sm font-semibold disabled:opacity-40";
const primary="rounded-xl bg-blue-600 px-4 py-2 text-sm font-semibold text-white disabled:opacity-40";
const card="rounded-2xl border border-slate-200 bg-white p-4 md:p-5";
const labels={draft:"Brouillon",active:"Actif",superseded:"Remplacé",discarded:"Abandonné"};
const actions:Record<string,string>={create:"Création",edit:"Modification",publish:"Activation",supersede:"Remplacement",discard:"Abandon"};
type Editor={id:string;revision:number;rows:DraftFee[];reason:string};
const emptyScope:Scope={school:"",year:"",level:""};
export default function SchoolTariffsPage({mode="TEST"}:{mode?:FinanceMode}){
 const real=mode==="REAL";
 const {user}=useAuth();const permitted=financeReleased(mode,TARIFFS_RELEASED)&&user&&!user.isDemo&&user.role==="school_admin";
 const [ctx,setCtx]=useState<Context|TariffPreparationContext|null>(null),[scope,setScope]=useState<Scope>({...emptyScope,mode}),[list,setList]=useState<TariffList|null>(null),[offset,setOffset]=useState(0),[detail,setDetail]=useState<Detail|null>(null),[editor,setEditor]=useState<Editor|null>(null),[confirm,setConfirm]=useState<"publish"|"discard"|null>(null),[reason,setReason]=useState(""),[busy,setBusy]=useState(false),[loading,setLoading]=useState(true),[error,setError]=useState(""),[message,setMessage]=useState("");
 const [officialConfirmed,setOfficialConfirmed]=useState(false),[signerTitle,setSignerTitle]=useState("Responsable d’établissement");
 const epoch=useRef(0),pending=useRef<{sig:string;op:string}|null>(null),busyRef=useRef(false);
 const clear=useCallback(()=>{++epoch.current;setList(null);setDetail(null);setEditor(null);setConfirm(null);setReason("");setOfficialConfirmed(false);setMessage("");setLoading(false);pending.current=null;},[]);
 const bootstrap=useCallback(async()=>{if(!permitted)return;clear();setCtx(null);setLoading(true);setError("");const rev=epoch.current;
  try{const c=real?await tariffPreparationContext():await tariffContext(mode);if(epoch.current!==rev)return;setCtx(c);setScope(old=>isTariffPreparationContext(c)?tariffPreparationSelection(c,old):({mode,school:c.schools.some(x=>x.id===old.school)?old.school:c.schools[0]?.id??"",year:c.years.some(x=>x.id===old.year)?old.year:c.years.find(x=>x.is_current)?.id??"",level:c.levels.some(x=>String(x.id)===old.level)?old.level:String(c.levels[0]?.id??"")}));setOffset(0);}
  catch(e){if(epoch.current===rev)setError(tariffError(e));}finally{if(epoch.current===rev)setLoading(false);}},[permitted,clear,mode,real]);
 const invalidate=useCallback(()=>{++epoch.current;},[]);
 useEffect(()=>{void bootstrap();return invalidate;},[bootstrap,invalidate]);
 useEffect(()=>{const listener=()=>{if(document.visibilityState==="hidden"){clear();setCtx(null);}else void bootstrap();};document.addEventListener("visibilitychange",listener);return()=>document.removeEventListener("visibilitychange",listener);},[bootstrap,clear]);
 const load=useCallback(async(s:Scope,o:number)=>{if(!permitted||!s.school||!s.year||!s.level)return;const rev=++epoch.current;setList(null);setLoading(true);setError("");
  try{const x=await tariffList(s,o);if(epoch.current===rev)setList(x);}catch(e){if(epoch.current===rev){setError(tariffError(e));if(scopeDenied(e)){clear();setCtx(null);}}}finally{if(epoch.current===rev)setLoading(false);}},[permitted,clear]);
 useEffect(()=>{if(ctx)void load(scope,offset);},[ctx,scope,offset,load]);
 const year=ctx?.years.find(y=>y.id===scope.year);
 const preparation=ctx&&isTariffPreparationContext(ctx)?ctx:null;
 const rights=preparation?tariffPreparationRights(preparation,scope):{canEdit:!real&&!!year?.is_current,canPublish:!real&&!!year?.is_current,scopeOpen:!real,suspended:false};
 const {canEdit,canPublish,scopeOpen,suspended}=rights;
 const levels=preparation?tariffPreparationLevels(preparation,scope):ctx?.levels??[];
 function filter(key:keyof Omit<Scope,"mode">,value:string){clear();setOffset(0);setScope(s=>preparation?tariffPreparationSelection(preparation,{...s,[key]:value}):({...s,[key]:value}));}
 async function open(id:string){setEditor(null);setConfirm(null);setReason("");setDetail(null);setError("");const rev=++epoch.current;setLoading(true);
  try{const x=await tariffGet(id,mode);if(epoch.current===rev)setDetail(x);}catch(e){if(epoch.current===rev){setError(tariffError(e));if(scopeDenied(e)){clear();setCtx(null);}}}finally{if(epoch.current===rev)setLoading(false);}}
 const start=(clone=false)=>{setConfirm(null);setEditor({id:crypto.randomUUID(),revision:0,rows:clone&&detail?detail.tariff.items.map(feeDraft):[emptyFee()],reason:""});setError("");setMessage("");};
 const update=(i:number,patch:Partial<DraftFee>)=>setEditor(e=>e?{...e,rows:e.rows.map((r,k)=>k===i?{...r,...patch}:r)}:e);
 const validated=editor&&year?validateFees(editor.rows,year):null;
 const validation=real&&validated&&!validated.error&&validated.items.some(i=>testFeeCode.test(i.code)||testFeeLabel.test(i.label))?{...validated,error:"Les frais de démonstration sont interdits dans le registre réel."}:validated;
 async function command(action:Action){
  if(busyRef.current||!canEdit||(action==="publish"&&!canPublish)||(real&&action==="publish"&&(!officialConfirmed||signerTitle.trim().length<3||signerTitle.trim().length>100)))return;
  const isEdit=action==="create"||action==="edit",id=isEdit?editor?.id:detail?.tariff.id,revision=isEdit?editor?.revision:detail?.tariff.revision;
  const why=(isEdit?editor?.reason:reason)?.trim()??"",items=isEdit?validation?.items??null:null;
  if(!id||revision===undefined||why.length<3||why.length>(real&&action==="publish"?200:500)||(isEdit&&(!validation||validation.error)))return;
  const sig=JSON.stringify([scope,id,action,revision,items,why,real&&action==="publish"?signerTitle.trim():null]);if(pending.current?.sig!==sig)pending.current={sig,op:crypto.randomUUID()};
  busyRef.current=true;setBusy(true);setError("");setMessage("");const rev=epoch.current;
  try{const x=real&&action==="publish"?await tariffLocalPublish(scope,id,pending.current.op,revision,why,signerTitle.trim(),officialConfirmed):await tariffCommand(scope,id,pending.current.op,action,revision,items,why);if(epoch.current!==rev)return;
   pending.current=null;setEditor(null);setConfirm(null);setReason("");setOfficialConfirmed(false);setMessage(action==="publish"?(real?"Version réelle activée. Aucune créance générée.":"Version TEST activée. Aucune créance générée."):"Opération enregistrée.");
   const [l,dt,fresh]=await Promise.all([tariffList(scope,0),tariffGet(x.id,mode),real&&action==="publish"?tariffPreparationContext():Promise.resolve(null)]);if(epoch.current===rev){setOffset(0);setList(l);setDetail(dt);if(fresh)setCtx(fresh);}
  }catch(e){if(epoch.current===rev){setError(tariffError(e));if(scopeDenied(e)){clear();setCtx(null);}}}finally{busyRef.current=false;setBusy(false);}}
 if(!permitted)return <Navigate to="/app" replace/>;
 const hasDraft=list?.rows.some(x=>x.state==="draft");
 return <div className="space-y-4 min-w-0 pb-6">
  <section className="rounded-2xl border border-blue-100 bg-gradient-to-r from-blue-50 to-indigo-50 p-5 md:p-6">
   <p className="text-xs font-bold uppercase tracking-wide text-indigo-700">Scolarité et finances</p><h1 className="text-2xl md:text-3xl font-bold text-slate-900 mt-1">Barèmes et frais de scolarité</h1>
   <p className="text-sm text-slate-600 mt-2">Paramétrez les frais, remises motivées et échéances par établissement, année et niveau. Aucun encaissement ni créance n'est créé ici.</p>
   <span className="inline-block mt-3 rounded-full bg-amber-100 px-3 py-1 text-xs font-semibold text-amber-900">{real?"Registre financier réel":"Démonstration TEST — aucun tarif réel"}</span>{real&&<RealFinanceNavigation/>}
  </section>
  <section className={card}><div className="flex flex-wrap items-center justify-between gap-2"><h2 className="font-semibold">Périmètre du barème</h2><button className={btn} onClick={()=>void bootstrap()} disabled={busy}>Actualiser</button></div>
   <div className="grid gap-3 md:grid-cols-3 mt-3">
    <label className="text-sm">Établissement<select aria-label="Établissement" className={selectStyle} value={scope.school} onChange={e=>filter("school",e.target.value)} disabled={!ctx||busy}>{ctx?.schools.map(s=><option key={s.id} value={s.id}>{s.name}</option>)}</select></label>
    <label className="text-sm">Année scolaire<select aria-label="Année scolaire" className={selectStyle} value={scope.year} onChange={e=>filter("year",e.target.value)} disabled={!ctx||busy}>{ctx?.years.map(y=><option key={y.id} value={y.id}>{y.name}{y.is_current?" · Active":""}</option>)}</select></label>
    <label className="text-sm">Niveau<select aria-label="Niveau" className={selectStyle} value={scope.level} onChange={e=>filter("level",e.target.value)} disabled={!ctx||busy||!levels.length}>{!levels.length&&<option value="">Aucun niveau de classe pour cette année</option>}{levels.map(l=><option key={l.id} value={l.id}>{l.name}</option>)}</select></label>
   </div>{ctx&&!ctx.schools.length&&<p className="text-sm text-slate-500 mt-3">Aucun établissement habilité.</p>}
   {real&&ctx&&<div role="status" className="rounded-xl border border-amber-100 bg-amber-50 mt-3 p-3 text-sm text-amber-900"><p className="font-semibold">{suspended?"Registre suspendu":scopeOpen?"Périmètre financier ouvert":"Préparation des barèmes — validation locale requise"}</p><p className="mt-1">{suspended?"La préparation des brouillons reste possible, mais aucune activation n’est autorisée pendant la suspension technique.":scopeOpen?(canPublish?"Le responsable peut activer un barème validé.":"Les modifications nécessitent une année scolaire active."):"Le responsable peut préparer puis valider lui-même ses tarifs officiels. La première activation ouvre le registre de son établissement pour cette année, sans créer de créance ni d’encaissement."}</p></div>}
  </section>
  {error&&<p role="alert" className="rounded-xl bg-red-50 text-red-800 p-3 text-sm">{error}</p>}{message&&<p role="status" className="rounded-xl bg-emerald-50 text-emerald-800 p-3 text-sm">{message}</p>}
  {loading&&<p className="text-sm text-slate-500">Chargement sécurisé…</p>}
  {list&&<section className={card}>
   <div className="flex flex-wrap justify-between items-center gap-3"><div><h2 className="font-semibold">Versions du barème</h2><p className="text-sm text-slate-500">{list.total} version(s) · Les versions activées restent figées.</p></div><button className={primary} onClick={()=>start()} disabled={!canEdit||hasDraft||busy||!!editor}>Nouveau brouillon</button></div>
   <div className="mt-4 grid gap-3">{list.rows.map(t=><article key={t.id} className="border border-slate-200 rounded-xl p-3 flex flex-wrap items-center justify-between gap-3"><div><p className="font-semibold">Version {t.version_number} <span className="text-xs text-slate-500 ml-2">{labels[t.state]}</span></p><p className="text-sm text-slate-600">Net : <strong>{money(t.net_total)}</strong> · Remise : {money(t.discount_total)}</p></div><button className={btn} onClick={()=>void open(t.id)} disabled={busy}>Consulter V{t.version_number}</button></article>)}</div>
   {!list.rows.length&&<p className="text-sm text-slate-500 mt-3">Aucun barème pour ce périmètre.</p>}
   {list.total>30&&<div className="flex gap-2 mt-3"><button className={btn} disabled={offset===0||busy} onClick={()=>{clear();setOffset(o=>o-30);}}>Précédent</button><button className={btn} disabled={offset+30>=list.total||busy} onClick={()=>{clear();setOffset(o=>o+30);}}>Suivant</button></div>}
  </section>}
  {detail&&!editor&&<section className={card} aria-label="Détail du barème">
   <div className="flex flex-wrap justify-between gap-2"><h2 className="text-lg font-semibold">Version {detail.tariff.version_number} — {labels[detail.tariff.state]}</h2><button className={btn} onClick={()=>{setDetail(null);setConfirm(null);}} disabled={busy}>Fermer</button></div>
   <div className="grid grid-cols-1 sm:grid-cols-3 gap-3 mt-3">{[["Brut",detail.tariff.gross_total],["Remises",detail.tariff.discount_total],["Net",detail.tariff.net_total]].map(([l,v])=><div key={String(l)} className="rounded-xl bg-slate-50 p-3"><p className="text-xs text-slate-500">{l}</p><p className="font-bold">{money(Number(v))}</p></div>)}</div>
   <div className="mt-4 space-y-3">{detail.tariff.items.map(i=><div key={i.code} className="border border-slate-200 rounded-xl p-3"><p className="font-semibold">{i.label} · {i.code}</p><p className="text-sm">Brut {money(i.gross)} · remise {money(i.discount)} · net {money(i.gross-i.discount)}</p>{i.discount_reason&&<p className="text-sm text-slate-600">Motif : {i.discount_reason}</p>}<ul className="text-sm text-slate-600 mt-2">{i.installments.map(d=><li key={d.due_on}>{d.due_on} — {money(d.amount)}</li>)}</ul></div>)}</div>
   <div className="flex flex-wrap gap-2 mt-4">{canEdit&&detail.tariff.state==="draft"&&<><button className={btn} disabled={busy} onClick={()=>setEditor({id:detail.tariff.id,revision:detail.tariff.revision,rows:detail.tariff.items.map(feeDraft),reason:""})}>Modifier le brouillon</button><button className={primary} disabled={busy||!canPublish} onClick={()=>{if(canPublish){setConfirm("publish");setReason("");setOfficialConfirmed(false);}}}>{real?"Valider et activer":"Activer la version"}</button><button className={btn} disabled={busy} onClick={()=>{setConfirm("discard");setReason("");}}>Abandonner le brouillon</button></>}{canEdit&&detail.tariff.state==="active"&&!hasDraft&&<button className={primary} disabled={busy} onClick={()=>start(true)}>Créer une version à partir de celle-ci</button>}</div>
   {confirm&&<div className="rounded-xl bg-amber-50 border border-amber-200 p-3 mt-3"><p className="font-semibold">{confirm==="publish"?(real?"Validation officielle du barème : l’ancienne version reste archivée. Si nécessaire, le registre financier de cet établissement et de cette année sera ouvert. Aucune créance ne sera créée.":"Confirmer l’activation : l’ancienne version active restera archivée."):"Confirmer l’abandon : la trace restera conservée."}</p><label className="block text-sm mt-2">Motif / référence de validation<input className={field} value={reason} disabled={busy} onChange={e=>setReason(e.target.value)} maxLength={real&&confirm==="publish"?200:500}/></label>{real&&confirm==="publish"&&<><label className="block text-sm mt-2">Fonction du signataire<input className={field} value={signerTitle} maxLength={100} onChange={e=>setSignerTitle(e.target.value)} disabled={busy}/></label><label className="flex gap-2 items-start text-sm mt-3"><input type="checkbox" checked={officialConfirmed} disabled={busy} onChange={e=>setOfficialConfirmed(e.target.checked)}/>Je confirme que ces frais, remises et échéances sont les tarifs officiels validés par mon établissement.</label></>}<div className="flex flex-wrap gap-2 mt-2"><button className={primary} disabled={busy||reason.trim().length<3||(confirm==="publish"&&(!canPublish||(real&&(!officialConfirmed||signerTitle.trim().length<3))))} onClick={()=>void command(confirm)}>Confirmer {confirm==="publish"?"l’activation":"l’abandon"}</button><button className={btn} disabled={busy} onClick={()=>setConfirm(null)}>Retour</button></div></div>}
   <h3 className="font-semibold text-sm mt-5">Journal des actions (20 dernières)</h3><ul className="text-sm text-slate-600 mt-2 space-y-2">{detail.events.map(e=><li key={e.revision} className="border-l-2 border-slate-200 pl-3">{actions[e.action]??e.action} · {e.reason} · {new Date(e.occurred_at).toLocaleDateString("fr-FR")}</li>)}</ul>
  </section>}
  {editor&&year&&<form aria-label="Édition du barème" className={card} onSubmit={e=>{e.preventDefault();void command(editor.revision?"edit":"create");}}>
   <h2 className="text-lg font-semibold">{editor.revision?"Modifier le brouillon":"Nouveau brouillon"}</h2>
   <p className="text-sm text-slate-500 my-2">Entrez les montants en FCFA. Pour chaque frais, les échéances doivent couvrir exactement le montant net.</p>
   {editor.rows.map((r,i)=><fieldset key={i} className="min-w-0 rounded-xl border border-slate-200 p-3 mt-4" disabled={busy}><legend className="font-semibold px-1">Frais {i+1}</legend><div className="grid sm:grid-cols-2 gap-3">
    <label className="text-sm">{real?"Code du frais":"Code du frais (TEST_)"}<input className={field} placeholder={real?"SCOLARITE":"TEST_SCOLARITE"} value={r.code} onChange={e=>update(i,{code:e.target.value})} maxLength={40}/></label><label className="text-sm">{real?"Libellé du frais":"Libellé du frais (TEST)"}<input className={field} placeholder={real?"Scolarité":"TEST Scolarité"} value={r.label} onChange={e=>update(i,{label:e.target.value})} maxLength={120}/></label>
    <label className="text-sm">Montant brut (FCFA)<input className={field} inputMode="numeric" value={r.gross} onChange={e=>update(i,{gross:e.target.value})}/></label><label className="text-sm">Remise (FCFA)<input className={field} inputMode="numeric" value={r.discount} onChange={e=>update(i,{discount:e.target.value,discount_reason:e.target.value==="0"?"":r.discount_reason})}/></label>
    {Number(r.discount)>0&&<label className="text-sm sm:col-span-2">Motif de remise<input className={field} value={r.discount_reason} onChange={e=>update(i,{discount_reason:e.target.value})} maxLength={500}/></label>}
   </div><h3 className="font-semibold text-sm mt-4">Échéancier</h3>
   {r.installments.map((d,j)=><div key={j} className="grid gap-2 sm:grid-cols-[1fr_1fr_auto] items-end mt-2"><label className="text-sm">Date échéance {j+1}<input className={field} type="date" min={year.starts_on} max={year.ends_on} value={d.due_on} onChange={e=>update(i,{installments:r.installments.map((a,k)=>k===j?{...a,due_on:e.target.value}:a)})}/></label><label className="text-sm">Montant échéance {j+1} (FCFA)<input className={field} inputMode="numeric" value={d.amount} onChange={e=>update(i,{installments:r.installments.map((a,k)=>k===j?{...a,amount:e.target.value}:a)})}/></label><button type="button" className={btn} onClick={()=>update(i,{installments:r.installments.filter((_,k)=>k!==j)})}>Retirer échéance {j+1}</button></div>)}
   <div className="flex flex-wrap gap-2 mt-2"><button type="button" className={btn} disabled={r.installments.length>=12} onClick={()=>update(i,{installments:[...r.installments,{due_on:"",amount:""}]})}>Ajouter une échéance</button><button type="button" className={btn} disabled={editor.rows.length===1} onClick={()=>setEditor(e=>e?{...e,rows:e.rows.filter((_,k)=>k!==i)}:e)}>Retirer ce frais</button></div>
   </fieldset>)}
   <button type="button" className={btn+" mt-3"} disabled={busy||editor.rows.length>=20} onClick={()=>setEditor(e=>e?{...e,rows:[...e.rows,emptyFee()]}:e)}>Ajouter un frais</button>
   <label className="block text-sm mt-4">Motif de création / modification<input className={field} value={editor.reason} disabled={busy} maxLength={500} onChange={e=>setEditor(x=>x?{...x,reason:e.target.value}:x)}/></label>
   {validation?.error?<p className="text-sm text-amber-800 mt-2">{validation.error}</p>:validation&&<p className="text-sm font-semibold mt-2">Total net du barème : {money(validation.net)}</p>}
   <div className="flex flex-wrap gap-2 mt-4"><button type="submit" className={primary} disabled={busy||!!validation?.error||editor.reason.trim().length<3}>Enregistrer le brouillon</button><button type="button" className={btn} disabled={busy} onClick={()=>setEditor(null)}>Annuler l’édition</button></div>
  </form>}
 </div>;
}
