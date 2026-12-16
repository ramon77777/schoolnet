import {useEffect,useRef,useState} from "react";
import {Link} from "react-router-dom";
import R25PdfPreparationPanel from "./R25PdfPreparationPanel";
import {executeR25OperatorAction,readR25OperatorControls,r25OperatorError} from "../lib/r25PublicationUiApi";
import {actionName,formatR25Date,modeName,needsOperatorReason,operatorActions,operatorCommand,operatorStatus,type R25Action,type R25OperatorControls,type R25OperatorEntry,type R25Viewer} from "../lib/r25PublicationUiModel";
const explanation:Record<R25Action,string>={
 publish:"Une seule commande vérifie le fichier, les habilitations et la source pédagogique, puis enregistre l’autorisation, la demande et la publication dans une même transaction.",
 authorize:"Le responsable publication pourra ensuite demander la publication. Cette décision ne rend pas le bulletin accessible aux familles.",
 request:"L’approbateur devra encore vérifier et finaliser la publication. La demande seule ne diffuse pas le bulletin.",
 finalize:"Le serveur vérifie à nouveau le PDF et la source pédagogique avant de publier le spécimen.",
 cancel:"La demande ou l’autorisation en cours sera annulée. Une nouvelle autorisation sera nécessaire.",
 withdraw:"Le retrait bloque les nouveaux téléchargements des familles autorisées, sans effacer les fichiers déjà téléchargés.",
};
export function R25OperatorControlView({entry,controls,busy,onAction}:{entry:R25OperatorEntry;controls:R25OperatorControls;busy:boolean;onAction:(action:R25Action)=>void}){
 const actions=operatorActions(controls),terminal=["published","withdrawn","abandoned"].includes(controls.status);
 const steps=controls.mode==="simplified"?["Approbation et visa","Vérification finale","Publication enregistrée"]:["Autorisation","Demande","Finalisation"];
 const reached=controls.status==="published"||controls.status==="withdrawn"?3:controls.mode==="advanced"?controls.status==="requested"?2:controls.status==="authorized"?1:0:controls.sha256!==null?1:0;
 return <section className="sn-card space-y-5 p-5 md:p-6" aria-label="Contrôles de publication">
  <div className="flex flex-wrap items-start justify-between gap-3"><div><p className="text-xs font-bold uppercase tracking-wide text-indigo-700">{modeName(controls.mode)} · Configuration V{controls.configurationVersion}</p><h2 className="mt-2 break-words text-xl font-extrabold text-slate-950">{entry.studentName}</h2><p className="mt-1 break-words text-sm text-slate-600">{entry.className} · {entry.periodName} · {entry.schoolYearName}</p></div><span className={controls.status==="published"?"rounded-full bg-emerald-100 px-3 py-2 text-xs font-bold text-emerald-900":"rounded-full bg-slate-100 px-3 py-2 text-xs font-bold text-slate-800"}>{operatorStatus(controls.status)}</span></div>
  <ol className="grid gap-2 sm:grid-cols-3" aria-label="Circuit de publication">{steps.map((step,i)=><li key={step} className={"flex items-start gap-3 rounded-xl border p-3 text-sm "+(i<reached?"border-emerald-200 bg-emerald-50 text-emerald-950":"border-slate-200 bg-slate-50 text-slate-700")}><span className="flex size-6 shrink-0 items-center justify-center rounded-full bg-white font-bold">{i+1}</span><span>{step}</span></li>)}</ol>
  <dl className="grid gap-3 rounded-xl bg-slate-50 p-4 text-sm sm:grid-cols-2"><div><dt className="text-slate-500">Révision / version du dossier</dt><dd className="font-semibold text-slate-900">R{controls.revision} / V{controls.caseVersion}</dd></div><div><dt className="text-slate-500">Preuve du PDF et visa</dt><dd className="font-semibold text-slate-900">{terminal?"Historique conservé":controls.sha256!==null?"Preuve concordante":"Non disponible ou non confirmée"}</dd></div><div><dt className="text-slate-500">Fenêtre de publication (Abidjan)</dt><dd className="font-semibold text-slate-900">{controls.windowUntil?formatR25Date(controls.windowUntil):"Non ouverte"}</dd></div><div><dt className="text-slate-500">Échéance de l’étape (Abidjan)</dt><dd className="font-semibold text-slate-900">{controls.pendingUntil?formatR25Date(controls.pendingUntil):"—"}</dd></div></dl>
  {controls.status==="published"&&<p className="rounded-xl border border-emerald-200 bg-emerald-50 p-3 text-sm text-emerald-950">Publication enregistrée. La consultation familiale reste soumise aux autorisations nominatives et à leur validité.</p>}
  {controls.status==="withdrawn"&&<p className="rounded-xl bg-slate-100 p-3 text-sm text-slate-700">Le spécimen a été retiré. L’historique est conservé ; cette révision ne peut plus être publiée.</p>}
  {actions.length===0?<p className="rounded-xl border border-slate-200 p-4 text-sm text-slate-700">{terminal?"Aucune autre action autorisée pour votre compte.":"Aucune action actuellement autorisée. Vérifiez le visa, la fenêtre, les habilitations et l’étape attendue auprès de votre établissement."}</p>:<div className="space-y-3"><h3 className="font-bold text-slate-900">Actions autorisées</h3>{actions.map(action=><div key={action} className="flex flex-col gap-3 rounded-xl border border-slate-200 p-4 sm:flex-row sm:items-center sm:justify-between"><p className="max-w-xl text-sm leading-6 text-slate-600">{explanation[action]}</p><button type="button" disabled={busy} className={needsOperatorReason(action)?"sn-btn-ghost shrink-0 text-rose-700":"sn-btn-primary shrink-0"} onClick={()=>onAction(action)}>{actionName(action)}</button></div>)}</div>}
 </section>;
}
export default function R25OperatorPanel({viewer,entry,onBusy}:{viewer:R25Viewer;entry:R25OperatorEntry;onBusy:(value:boolean)=>void}){
 const [pdfEpoch,setPdfEpoch]=useState(0);
 const [tick,setTick]=useState(0),[loaded,setLoaded]=useState<{tick:number;controls:R25OperatorControls|null;error:string|null}|null>(null);
 const [action,setAction]=useState<R25Action|null>(null),[reason,setReason]=useState(""),[busy,setBusy]=useState(false),[notice,setNotice]=useState<{ok:boolean;text:string}|null>(null);
 const life=useRef<AbortController|null>(null),running=useRef(false);
 useEffect(()=>{const c=new AbortController();life.current=c;return()=>c.abort();},[]);
 useEffect(()=>{
  const c=new AbortController();void readR25OperatorControls(viewer,entry,c.signal).then(controls=>{if(!c.signal.aborted)setLoaded({tick,controls,error:null});}).catch(e=>{if(!c.signal.aborted)setLoaded({tick,controls:null,error:r25OperatorError(e)});});
  return()=>c.abort();
 },[viewer,entry,tick]);
 const record=loaded?.tick===tick?loaded:null,controls=record?.controls??null;
 function refresh(){if(!running.current){setAction(null);setReason("");setPdfEpoch(v=>v+1);setTick(v=>v+1);}}
 function beginPdf(){if(entry.revision!==1||running.current||action!==null||!controls||["published","withdrawn","abandoned"].includes(controls.status))return false;running.current=true;setBusy(true);onBusy(true);setNotice(null);return true;}
 function finishPdf(reload:boolean,outcome:{ok:boolean;text:string}|null){running.current=false;setBusy(false);onBusy(false);if(outcome)setNotice(outcome);if(reload)setTick(v=>v+1);}
 function choose(next:R25Action){if(!running.current&&controls?.capabilities[next]){setAction(next);setReason("");setNotice(null);}}
 const valid=!!controls&&!!action&&controls.capabilities[action]&&(!needsOperatorReason(action)||(Array.from(reason.trim()).length>=5&&Array.from(reason.trim()).length<=500));
 async function commit(){
  const signal=life.current?.signal;
  if(!controls||!action||!valid||running.current||!signal||signal.aborted)return;
  const key=crypto.randomUUID();
  try{operatorCommand(entry,controls,action,key,reason);}catch(e){setNotice({ok:false,text:r25OperatorError(e)});return;}
  running.current=true;setBusy(true);onBusy(true);setNotice(null);
  try{
   const result=await executeR25OperatorAction(viewer,entry,controls,action,key,reason,signal);
   if(!signal.aborted)setNotice({ok:true,text:result.action==="published"?"Publication enregistrée. L’état du dossier est en cours de relecture.":result.action==="withdrawn"?"Retrait enregistré. L’état du dossier est en cours de relecture.":"Décision enregistrée. L’état du dossier est en cours de relecture."});
  }catch(e){if(!signal.aborted)setNotice({ok:false,text:r25OperatorError(e)});}
  finally{running.current=false;if(!signal.aborted){setBusy(false);onBusy(false);setAction(null);setReason("");setTick(v=>v+1);}}
 }
 return <div className="min-w-0 space-y-4">
  <div className="flex flex-wrap items-center justify-between gap-2"><h2 className="text-lg font-extrabold text-slate-950">Dossier sélectionné</h2><button type="button" className="sn-btn-ghost" disabled={busy||!record} onClick={refresh}>Relire l’état</button></div>
  {notice&&<p role={notice.ok?"status":"alert"} className={notice.ok?"rounded-xl border border-emerald-200 bg-emerald-50 p-4 text-sm text-emerald-950":"rounded-xl border border-amber-300 bg-amber-50 p-4 text-sm text-amber-950"}>{notice.text}</p>}
  {!record&&<p role="status" className="sn-card p-5 text-sm text-slate-600">Vérification des droits et du dossier…</p>}
  {record?.error&&<p role="alert" className="sn-card p-5 text-sm text-rose-800">{record.error}</p>}
  {entry.revision===1&&action===null&&loaded?.controls&&!["published","withdrawn","abandoned"].includes(loaded.controls.status)&&<R25PdfPreparationPanel key={pdfEpoch} viewer={viewer} entry={entry} disabled={busy||!controls} begin={beginPdf} finish={finishPdf}/>}
  {controls&&entry.revision>1&&!["published","withdrawn","abandoned"].includes(controls.status)&&<p className="rounded-xl border border-indigo-200 bg-indigo-50 p-4 text-sm text-indigo-950">Pour R{entry.revision}, la préparation et le visa relèvent de l’approbateur dans l’espace pédagogique. Un circuit révisé exige ces preuves avant son ouverture. <Link to="/app/school/r25-pedagogical" className="font-semibold underline">Espace pédagogique</Link></p>}
  {controls&&<R25OperatorControlView entry={entry} controls={controls} busy={busy||action!==null} onAction={choose}/>}
  {action&&controls&&<section aria-label="Confirmation de la décision" className="space-y-4 rounded-2xl border border-amber-300 bg-amber-50 p-5">
   <h3 className="text-lg font-extrabold text-amber-950">Confirmer : {actionName(action)}</h3><p className="break-words text-sm font-semibold text-amber-950">{entry.studentName} · {entry.className} · {entry.periodName} · {entry.schoolYearName} · R{entry.revision} / V{entry.caseVersion}</p><p className="text-sm leading-6 text-amber-950">{explanation[action]}</p>
   {needsOperatorReason(action)&&<div><label htmlFor="r25-action-reason" className="block text-sm font-semibold text-amber-950">Motif obligatoire (5 à 500 caractères)</label><textarea id="r25-action-reason" rows={3} maxLength={500} value={reason} disabled={busy} onChange={e=>setReason(e.target.value)} className="mt-2 w-full rounded-xl border border-amber-300 bg-white p-3 text-sm" required/></div>}
   <div className="flex flex-wrap gap-3"><button type="button" className="sn-btn-primary" disabled={!valid||busy} onClick={()=>void commit()}>{busy?"Traitement sécurisé en cours…":"Confirmer la décision"}</button><button type="button" className="sn-btn-ghost" disabled={busy} onClick={()=>{setAction(null);setReason("");}}>Revenir au dossier</button></div>
   <p className="text-xs leading-5 text-amber-950">Les contrôles sont relus avant l’envoi. Une réponse perdue ne déclenche jamais une relance automatique.</p>
  </section>}
 </div>;
}
