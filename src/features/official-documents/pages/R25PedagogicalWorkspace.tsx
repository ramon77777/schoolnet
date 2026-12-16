import {useCallback,useEffect,useRef,useState} from "react";
import {Link} from "react-router-dom";
import {readR25PedSchools,readR25PedPage,readR25PedDetail,readR25PedRevision,executeR25PedAction,r25UiError} from "../lib/r25PublicationUiApi";
import {actionTitle,pedCommand,caseLabel,PED_PAGE_SIZE,type PedEntry,type PedDetail,type PedAction} from "../lib/r25PedagogicalModel";
import {pedPdfEntry,type R25Viewer,type R25School} from "../lib/r25PublicationUiModel";
import {R25Header} from "../components/R25PublicationViews";
import {R25PedagogicalView,R25RevisionHistory,Preview} from "../components/R25PedagogicalViews";
import {R25AppreciationEditor} from "../components/R25AppreciationEditor";
import R25PdfPreparationPanel from "../components/R25PdfPreparationPanel";
import {inputClass} from "../lib/r25AdminPresentation";

type Load<T>={data:T|null;error:string|null};
function useRead<T>(loader:(signal:AbortSignal)=>Promise<T>){
 const [result,setResult]=useState<{loader:typeof loader;value:Load<T>}|null>(null);
 useEffect(()=>{
  const c=new AbortController();void loader(c.signal).then(data=>{if(!c.signal.aborted)setResult({loader,value:{data,error:null}});}).catch(e=>{if(!c.signal.aborted)setResult({loader,value:{data:null,error:r25UiError(e)}});});
  return()=>c.abort();
 },[loader]);
 return result?.loader===loader?result.value:null;
}
function LoadState({record,label}:{record:Load<unknown>|null;label:string}){
 return !record?<p role="status" className="text-sm text-slate-600">{label}</p>:record.error?<p role="alert" className="rounded-xl bg-rose-50 p-3 text-sm text-rose-900">{record.error}</p>:null;
}
const norm=(s:string)=>s.toLocaleLowerCase("fr-FR").normalize("NFD").replace(/[\u0300-\u036f]/g,"");
function ActionReview({action:a,entry,detail:d,disabled,onCancel,onConfirm}:{action:PedAction;entry:PedEntry;detail:PedDetail;disabled:boolean;onCancel:()=>void;onConfirm:()=>void}){
 const [confirmed,setConfirmed]=useState(false);
 return <section className="space-y-3 rounded-xl border border-amber-300 bg-amber-50 p-4" aria-label="Confirmation de la décision">
  <h3 className="text-lg font-extrabold text-amber-950">{actionTitle(a)}</h3>
  <p className="break-words text-sm font-semibold text-amber-950">{entry.studentName} · {entry.className} · {entry.periodName} · {entry.schoolYearName}</p>
  {a.kind==="identity"&&<div className="space-y-1 break-words text-sm text-amber-950"><p>Nom officiel : {a.data.officialName}</p><p>Matricule national : {a.data.nationalMatricule??"Non renseigné"}</p><p>Naissance : {a.data.birthDate??"Non renseigné"} · {a.data.birthPlace??"Non renseigné"}</p><p>Référence : {a.data.sourceReference}</p><p>Photo : {a.photoAction==="keep"?"Conserver":a.photoAction==="remove"?"Retirer":"Remplacer"}</p>{a.data.correctionReason&&<p>Motif : {a.data.correctionReason}</p>}</div>}
  {a.kind==="appreciation"&&<div className="space-y-2 break-words text-sm text-amber-950"><p className="font-semibold">{a.subjectId===null?"Appréciation générale":d.subjects.find(s=>s.subjectId===a.subjectId)?.subjectName}</p>{a.previousBody!==null&&<div><p className="text-xs font-semibold">Version précédente</p><p className="whitespace-pre-wrap">{a.previousBody}</p></div>}<div><p className="text-xs font-semibold">Nouvelle version</p><p className="whitespace-pre-wrap">{a.body}</p></div><p>Les versions précédentes sont conservées. Les visas et le conseil seront revérifiés avant soumission.</p></div>}
  {a.kind==="visa"&&<p className="text-sm text-amber-950">Matière : {d.subjects.find(s=>s.subjectId===a.subjectId)?.subjectName??"Non disponible"}.</p>}
  {a.kind==="council"&&a.decision&&<div className="break-words text-sm text-amber-950"><p>Conseil du {a.decision.councilDate} · {a.decision.reference}</p><p className="whitespace-pre-wrap">{a.decision.appreciation}</p></div>}
  {a.kind==="council"&&a.reason&&<p className="whitespace-pre-wrap break-words text-sm text-amber-950">Motif : {a.reason}</p>}
  {a.kind==="submit"&&<p className="text-sm text-amber-950">Le bulletin et les données pédagogiques seront figés. {d.requiresAttendanceAck?"L’assiduité indéterminée a été reconnue.":""}</p>}
  {(a.kind==="approve"||a.kind==="revision_approve")&&<p className="text-sm text-amber-950">La décision porte sur le bulletin soumis et figé. Elle ne constitue pas une publication.</p>}
  {a.kind==="revision_decide"&&<div className="space-y-2 text-sm text-amber-950"><p>Version R{d.revision?.documentRevision} · {a.decision==="approval_refused"?"Refus":"Correction demandée"}</p><p className="whitespace-pre-wrap break-words">{a.reason}</p><p>La version figée sera conservée. La reprise est limitée aux acteurs habilités.</p></div>}
  {a.kind==="approval_reopen"&&<div className="space-y-2 text-sm text-amber-950"><p>Réouverture de R{d.revision?.documentRevision} pour préparer une nouvelle révision.</p><p className="whitespace-pre-wrap break-words">Motif : {a.reason}</p><p>Le document original et son historique restent figés. Aucun retrait, aucune publication ni autorisation familiale ne sont effectués automatiquement.</p></div>}
  {a.kind==="revision_submit"&&<p className="text-sm text-amber-950">La révision R{(d.revision?.documentRevision??0)+1} sera figée. Les versions antérieures resteront consultables.</p>}
  <label className="flex items-start gap-2 text-sm font-semibold text-amber-950"><input type="checkbox" checked={confirmed} disabled={disabled} onChange={e=>setConfirmed(e.target.checked)}/><span>Je confirme avoir vérifié ce dossier et cette décision.</span></label>
  <div className="flex flex-wrap gap-2"><button type="button" className="sn-btn-primary" disabled={disabled||!confirmed} onClick={onConfirm}>{disabled?"Vérification serveur…":"Confirmer la décision"}</button><button type="button" className="sn-btn-ghost" disabled={disabled} onClick={onCancel}>Annuler</button></div>
 </section>;
}
function Panel({viewer,entry,onBusy,onRefreshList}:{viewer:R25Viewer;entry:PedEntry;onBusy:(v:boolean)=>void;onRefreshList:()=>void}){
 const [tick,setTick]=useState(0),[action,setAction]=useState<PedAction|null>(null),[busy,setBusy]=useState(false),[notice,setNotice]=useState<{ok:boolean;text:string}|null>(null);
 const running=useRef(false),life=useRef<AbortController|null>(null);
 useEffect(()=>{const c=new AbortController();life.current=c;return()=>{c.abort();};},[]);
 const loader=useCallback((s:AbortSignal)=>{void tick;return readR25PedDetail(viewer,entry,s);},[viewer,entry,tick]),record=useRead(loader),detail=record?.data;
 const reviewRef=useRef<HTMLDivElement>(null);
 const [selectedRevision,setSelectedRevision]=useState<number|null>(null);
 const pdfEntry=detail&&viewer.role==="school_admin"?pedPdfEntry(entry,detail,selectedRevision):null;
 const historicalLoader=useCallback((s:AbortSignal)=>selectedRevision!==null&&detail?readR25PedRevision(viewer,entry,detail,selectedRevision,s):Promise.resolve(null),[viewer,entry,detail,selectedRevision]),historical=useRead(historicalLoader);
 function beginPdf(){
  if(running.current||action||!pdfEntry||!life.current||life.current.signal.aborted)return false;
  running.current=true;setBusy(true);onBusy(true);setNotice(null);return true;
 }
 function finishPdf(reload:boolean,outcome:{ok:boolean;text:string}|null){
  running.current=false;setBusy(false);onBusy(false);if(outcome)setNotice(outcome);
  // Re-read the exact dossier after a possible write and discard preview state.
  if(reload)setTick(v=>v+1);
 }
 function stage(a:PedAction){
  if(!detail||selectedRevision!==null||action||running.current||life.current?.signal.aborted)return;
  try{pedCommand(detail,a,crypto.randomUUID());setNotice(null);setAction(a);}
  catch{setNotice({ok:false,text:"Les champs, la durée du périmètre ou les contrôles ne sont pas valides. Vérifiez les informations puis actualisez le dossier si nécessaire."});}
 }
 useEffect(()=>{if(action)reviewRef.current?.focus();},[action]);
 async function execute(){
  const signal=life.current?.signal;
  if(!detail||selectedRevision!==null||!action||!signal||signal.aborted||running.current)return;
  running.current=true;setBusy(true);onBusy(true);setNotice(null);
  try{
   await executeR25PedAction(viewer,entry,detail,action,crypto.randomUUID(),signal);
   if(!signal.aborted)setNotice({ok:true,text:"Décision enregistrée. Les contrôles du dossier sont actualisés."});
  }catch(e){
   if(!signal.aborted)setNotice({ok:false,text:r25UiError(e)+" Aucun renvoi automatique n’est effectué."});
  }finally{
   running.current=false;
   if(!signal.aborted){setBusy(false);onBusy(false);setAction(null);setTick(v=>v+1);}
  }
 }
 return <div className="min-w-0 space-y-4">
  <section className="sn-card space-y-2 p-4 md:p-5"><div className="flex flex-wrap items-start justify-between gap-3"><div className="min-w-0"><p className="text-xs font-bold uppercase tracking-wide text-indigo-700">{entry.actorRole==="teacher"?"Professeur principal":"Approbateur pédagogique"}</p><h2 className="mt-1 break-words text-lg font-extrabold text-slate-950">{entry.studentName}</h2><p className="break-words text-sm text-slate-600">{entry.className} · {entry.periodName} · {entry.schoolYearName}</p></div><button type="button" className="sn-btn-ghost" disabled={busy||!!action} onClick={()=>{setNotice(null);setSelectedRevision(null);setTick(v=>v+1);}}>Actualiser le dossier</button></div></section>
  <LoadState record={record} label="Vérification du dossier et des habilitations…"/>
  {notice&&<p role={notice.ok?"status":"alert"} className={"rounded-xl p-3 text-sm "+(notice.ok?"bg-emerald-50 text-emerald-900":"bg-rose-50 text-rose-900")}>{notice.text}</p>}
  {action&&detail&&<div tabIndex={-1} ref={reviewRef} className="focus:outline-none"><ActionReview action={action} entry={entry} detail={detail} disabled={busy} onCancel={()=>setAction(null)} onConfirm={()=>void execute()}/></div>}
  {detail?.revision&&<R25RevisionHistory revision={detail.revision} selected={selectedRevision} disabled={busy||!!action} onSelect={setSelectedRevision}/>}
  {detail&&selectedRevision!==null&&<><LoadState record={historical} label="Chargement de la version historique…"/>{historical?.data&&<Preview value={historical.data.frozenPreview} frozen title={"Version historique · R"+historical.data.selectedRevision}/>}</>}
  {detail&&selectedRevision===null&&<R25PedagogicalView key={entry.scopeId+"|"+tick} detail={detail} disabled={busy||!!action} onStage={stage} renderAppreciation={(subjectId,label)=><R25AppreciationEditor key={subjectId??"general"} viewer={viewer} entry={entry} detail={detail} subjectId={subjectId} label={label} disabled={busy||!!action} onStage={stage}/>}/>}
  {detail&&pdfEntry&&selectedRevision===null&&<R25PdfPreparationPanel key={pdfEntry.caseId+"|"+pdfEntry.caseVersion+"|"+tick} viewer={viewer} entry={pdfEntry} pedagogical={{entry,detail}} disabled={busy||!!action} begin={beginPdf} finish={finishPdf}/>}
  {detail&&(detail.caseState!==entry.caseState||detail.caseVersion!==entry.caseVersion)&&<button type="button" className="sn-btn-ghost" disabled={busy||!!action} onClick={onRefreshList}>Actualiser la liste des dossiers</button>}
 </div>;
}
function Workspace({viewer,school,busy,onBusy}:{viewer:R25Viewer;school:R25School;busy:boolean;onBusy:(v:boolean)=>void}){
 const [cursors,setCursors]=useState<(string|null)[]>([null]),[tick,setTick]=useState(0),[selected,setSelected]=useState(""),[query,setQuery]=useState("");
 const cursor=cursors[cursors.length-1];
 const loader=useCallback((s:AbortSignal)=>{void tick;return readR25PedPage(viewer,school.id,cursor,s);},[viewer,school.id,cursor,tick]);
 const record=useRead(loader),rows=record?.data,entry=rows?.find(r=>r.scopeId===selected);
 const filtered=rows?.filter(r=>norm([r.studentName,r.className,r.periodName,r.schoolYearName].join(" ")).includes(norm(query.trim())))??[];
 function refresh(){if(busy)return;setSelected("");setTick(v=>v+1);}
 function previous(){if(!busy&&cursors.length>1){setSelected("");setCursors(v=>v.slice(0,-1));}}
 function next(){if(!busy&&rows?.length===PED_PAGE_SIZE){setSelected("");setCursors(v=>[...v,rows[rows.length-1].scopeId]);}}
 return <div className="grid items-start gap-4 xl:grid-cols-[minmax(0,0.85fr)_minmax(0,1.15fr)]">
  <section className="sn-card min-w-0 space-y-3 p-4 md:p-5" aria-label="Dossiers pédagogiques attribués">
   <div className="flex flex-wrap items-center justify-between gap-2"><h2 className="text-lg font-extrabold text-slate-900">Dossiers attribués</h2><button type="button" className="sn-btn-ghost" disabled={busy} onClick={refresh}>Actualiser</button></div>
   <label className="block text-sm font-semibold text-slate-700">Rechercher sur cette page<input type="search" value={query} onChange={e=>setQuery(e.target.value)} disabled={busy} className={inputClass} placeholder="Élève, classe, année, période"/></label>
   <LoadState record={record} label="Chargement des dossiers habilités…"/>
   {rows?.length===0&&<p className="rounded-xl bg-slate-50 p-3 text-sm text-slate-600">Aucun dossier attribué sur cette page. Les périmètres non autorisés ou expirés ne sont pas proposés.</p>}
   {!!rows?.length&&filtered.length===0&&<p className="text-sm text-slate-600">Aucun résultat sur cette page.</p>}
   <div className="space-y-2">{filtered.map(r=><button key={r.scopeId} type="button" aria-pressed={r.scopeId===selected} disabled={busy} className={"block w-full min-w-0 rounded-xl border p-3 text-left "+(r.scopeId===selected?"border-indigo-500 bg-indigo-50 ring-1 ring-indigo-400":"border-slate-200 bg-white hover:border-indigo-300")} onClick={()=>setSelected(r.scopeId)}><p className="break-words font-bold text-slate-950">{r.studentName}</p><p className="mt-1 break-words text-sm text-slate-600">{r.className} · {r.periodName}</p><p className="mt-1 text-xs text-slate-500">{r.schoolYearName} · {caseLabel(r.caseState)}</p></button>)}</div>
   <div className="flex flex-wrap items-center justify-between gap-2 border-t border-slate-200 pt-3"><button type="button" className="sn-btn-ghost" disabled={busy||cursors.length===1} onClick={previous}>Précédent</button><span className="text-xs text-slate-500">Page {cursors.length} · {rows?.length??0} dossier(s)</span><button type="button" className="sn-btn-ghost" disabled={busy||rows?.length!==PED_PAGE_SIZE} onClick={next}>Suivant</button></div>
  </section>
  {entry?<Panel key={entry.scopeId+"|"+tick} viewer={viewer} entry={entry} onBusy={onBusy} onRefreshList={refresh}/>:<section className="sn-card p-6 text-center"><h2 className="font-extrabold text-slate-900">Sélectionnez un dossier pédagogique</h2><p className="mt-2 text-sm text-slate-600">Seuls les dossiers qui vous sont nominativement attribués sont disponibles.</p></section>}
 </div>;
}
export default function R25PedagogicalWorkspace({viewer}:{viewer:R25Viewer}){
 const [schoolId,setSchoolId]=useState(""),[tick,setTick]=useState(0),[busy,setBusy]=useState(false);
 const loader=useCallback((s:AbortSignal)=>{void tick;return readR25PedSchools(viewer,s);},[viewer,tick]);
 const record=useRead(loader),schools=record?.data,school=schools?.find(s=>s.id===schoolId);
 const teacher=viewer.role==="teacher";
 return <main className="space-y-5 pb-12">
  <R25Header title={teacher?"Préparation des bulletins":"Approbation pédagogique"} description={teacher?"Contrôlez les résultats, les visas et les décisions du conseil de classe pour vos dossiers attribués.":"Vérifiez l’identité et le conseil de classe, puis approuvez uniquement le bulletin figé qui vous est attribué."}/>
  <div className="flex flex-wrap gap-3 text-sm font-semibold text-indigo-700">{teacher?<Link to="/app/teacher/bulletin-preparation">← Préparation pédagogique existante</Link>:<Link to="/app/school/r25-publication">← Circuit de publication</Link>}</div>
  <section className="sn-card space-y-3 p-4 md:p-5"><div className="flex flex-wrap items-center justify-between gap-2"><h2 className="text-lg font-extrabold">Établissement</h2><button type="button" disabled={busy} className="sn-btn-ghost" onClick={()=>{setSchoolId("");setTick(v=>v+1);}}>Actualiser les établissements</button></div>
   <LoadState record={record} label="Vérification des établissements autorisés…"/>
   {schools?.length===0&&<p className="text-sm text-slate-600">Aucun établissement actif autorisé.</p>}
   {!!schools?.length&&<label className="block text-sm font-semibold text-slate-700">Sélectionner un établissement actif<select className={inputClass} value={schoolId} disabled={busy} onChange={e=>setSchoolId(e.target.value)}><option value="">— Sélectionner —</option>{schools.map(s=><option key={s.id} value={s.id}>{s.code} · {s.name}</option>)}</select></label>}
  </section>
  <aside className="rounded-xl border border-amber-200 bg-amber-50 p-4 text-sm text-amber-950">Circuit de test non officiel. Les calculs et les notes ne sont pas modifiables ici. La préparation du PDF, les autorisations familiales et la publication sont des opérations distinctes.</aside>
  {school&&<Workspace key={viewer.id+"|"+school.id+"|"+tick} viewer={viewer} school={school} busy={busy} onBusy={setBusy}/>}
 </main>;
}
