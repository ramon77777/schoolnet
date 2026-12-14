import {useEffect,useRef,useState} from "react";
import {executeR25PdfPreparation,previewR25PreparedPdf,readR25PdfPreparation,r25PdfPreparationError,type R25PedPdfContext} from "../lib/r25PublicationUiApi";
import {mayConfirmPdfVisa,pdfPreparationActions,samePdfStatus,type R25PdfPanelEntry,type R25PdfStatus,type R25Viewer} from "../lib/r25PublicationUiModel";
type Notice={ok:boolean;text:string};
type Pending="status"|"prepare"|"preview"|"visa";
type Preview={url:string;status:R25PdfStatus};
// View only: no client-derived grant, no buttons until a successful exact
// status read. The opened/reviewed booleans are an operator attestation,
// not proof that a human actually read the document.
export function R25PdfPreparationView({entry,status,preview,opened,reviewed,disabled,pending,onStatus,onPrepare,onPreview,onOpened,onReviewed,onVisa}:{entry:R25PdfPanelEntry;status:R25PdfStatus|null;preview:Preview|null;opened:boolean;reviewed:boolean;disabled:boolean;pending:Pending|null;onStatus:()=>void;onPrepare:()=>void;onPreview:()=>void;onOpened:()=>void;onReviewed:(value:boolean)=>void;onVisa:()=>void}){
 const actions=status&&status.caseId===entry.caseId&&status.caseVersion===entry.caseVersion?pdfPreparationActions(status):null;
 const locked=disabled||pending!==null;
 const display=!!status&&!!preview&&samePdfStatus(status,preview.status)&&!locked;
 return <section className="sn-card min-w-0 space-y-4 p-5 md:p-6" aria-label="Préparation du bulletin et visa">
  <div className="flex flex-wrap items-start justify-between gap-3"><div><p className="text-xs font-bold uppercase tracking-wide text-indigo-700">Avant publication · Spécimen non officiel</p><h2 className="mt-1 text-lg font-extrabold text-slate-950">Préparation du bulletin et visa</h2><p className="mt-1 break-words text-sm text-slate-600">{entry.studentName} · {entry.className} · {entry.periodName} · R{entry.revision}</p></div><button type="button" className="sn-btn-ghost" disabled={locked} onClick={onStatus}>{status?"Relire la préparation":"Vérifier l’accès à la préparation"}</button></div>
  {!status&&<p className="rounded-xl bg-slate-50 p-3 text-sm leading-6 text-slate-700">Accès réservé à l’approbateur du dossier. Les actions ne s’affichent qu’après vérification par le serveur.</p>}
  {pending&&<p role="status" className="text-sm font-semibold text-indigo-700">{pending==="prepare"?"Génération et vérification du PDF…":pending==="visa"?"Enregistrement du visa…":pending==="preview"?"Vérification du fichier original…":"Vérification de l’accès…"}</p>}
  {status&&actions&&<>
   <dl className="grid gap-3 rounded-xl bg-slate-50 p-4 text-sm sm:grid-cols-2"><div><dt className="text-slate-500">Préparation</dt><dd className="font-semibold text-slate-900">{status.artifactId?"PDF enregistré":status.sha256?"Réservation existante · reprise possible":"À générer"}</dd></div><div><dt className="text-slate-500">Visa administratif</dt><dd className="font-semibold text-slate-900">{status.visaId?"Visa enregistré":"Non enregistré"}</dd></div>{status.bytes!==null&&<div><dt className="text-slate-500">Taille du fichier réservé</dt><dd className="font-semibold text-slate-900">{status.bytes.toLocaleString("fr-FR")} octets</dd></div>}</dl>
   {actions.prepare&&<div className="space-y-2"><p className="text-sm leading-6 text-slate-600">La génération réserve un seul fichier immuable pour cette révision. Elle n’enregistre ni visa ni publication.</p><button type="button" className="sn-btn-primary w-full sm:w-auto" disabled={locked} onClick={onPrepare}>{status.sha256?"Reprendre la génération du PDF":"Générer le bulletin PDF"}</button></div>}
   {actions.preview&&<div className="space-y-3"><button type="button" className="sn-btn-primary w-full sm:w-auto" disabled={locked} onClick={onPreview}>Consulter le bulletin PDF</button>
    {display&&preview&&<div className="space-y-3 rounded-xl border border-indigo-200 bg-indigo-50 p-4">
     <p className="text-sm font-semibold text-indigo-950">Fichier original vérifié · aperçu temporaire</p><a className="inline-flex text-sm font-bold text-indigo-700 underline" href={preview.url} target="_blank" rel="noopener noreferrer" onClick={onOpened}>Ouvrir le PDF dans un nouvel onglet</a>
     {actions.visa&&<><label className="flex items-start gap-2 text-sm leading-6 text-slate-800"><input className="mt-1 size-4 shrink-0" type="checkbox" checked={reviewed} disabled={!opened||locked} onChange={e=>onReviewed(e.target.checked)}/><span>J’ai consulté le bulletin correspondant à ce dossier et je confirme l’enregistrement de son visa administratif.</span></label><p className="text-xs leading-5 text-slate-600">Cette confirmation est distincte d’une signature et ne publie pas le document.</p></>}
    </div>}
   </div>}
   {actions.visa&&<button type="button" className="sn-btn-primary w-full sm:w-auto" disabled={locked||!mayConfirmPdfVisa(status,preview?.status??null,opened,reviewed)} onClick={onVisa}>Enregistrer le visa administratif</button>}
   {status.visaId&&<p className="rounded-xl border border-emerald-200 bg-emerald-50 p-3 text-sm text-emerald-950">Visa enregistré. {entry.revision>1?"La publication de cette révision reste verrouillée.":"Les décisions de publication restent soumises aux contrôles du circuit et aux habilitations."}</p>}
   <p className="text-xs leading-5 text-slate-500">L’état affiché ne garantit pas à lui seul la disponibilité du fichier. Les octets et les droits sont vérifiés à chaque consultation et à chaque visa.</p>
  </>}
 </section>;
}
export default function R25PdfPreparationPanel({viewer,entry,disabled,begin,finish,pedagogical}:{viewer:R25Viewer;entry:R25PdfPanelEntry;disabled:boolean;begin:()=>boolean;finish:(reload:boolean,notice:Notice|null)=>void;pedagogical?:R25PedPdfContext}){
 const [status,setStatus]=useState<R25PdfStatus|null>(null),[preview,setPreview]=useState<Preview|null>(null),[opened,setOpened]=useState(false),[reviewed,setReviewed]=useState(false),[pending,setPending]=useState<Pending|null>(null),[notice,setNotice]=useState<Notice|null>(null);
 const life=useRef<AbortController|null>(null),ownedUrl=useRef<string|null>(null),running=useRef(false);
 useEffect(()=>{
  const controller=new AbortController();life.current=controller;
  return()=>{controller.abort();if(ownedUrl.current){URL.revokeObjectURL(ownedUrl.current);ownedUrl.current=null;}};
 },[]);
 function clearPreview(){if(ownedUrl.current){URL.revokeObjectURL(ownedUrl.current);ownedUrl.current=null;}setPreview(null);setOpened(false);setReviewed(false);}
 async function run(action:Pending){
  const signal=life.current?.signal,current=status;
  if(disabled||running.current||!signal||signal.aborted)return;
  if(action!=="status"&&(!current||!pdfPreparationActions(current)[action]))return;
  if(action==="visa"&&!mayConfirmPdfVisa(current,preview?.status??null,opened,reviewed))return;
  if(!begin())return;
  running.current=true;setPending(action);setNotice(null);clearPreview();
  const mutation=action==="prepare"||action==="visa";
  let outcome:Notice|null=null;
  try{
   if(action==="status"){setStatus(null);const result=await readR25PdfPreparation(viewer,entry,signal,pedagogical);if(!signal.aborted)setStatus(result);}
   else if(action==="preview"&&current){
    const blob=await previewR25PreparedPdf(viewer,entry,current,signal,pedagogical);
    if(signal.aborted)return;
    const url=URL.createObjectURL(blob);ownedUrl.current=url;setPreview({url,status:current});
   }else if(mutation&&current){
    const result=await executeR25PdfPreparation(viewer,entry,current,action,signal,pedagogical);
    if(signal.aborted)return;
    setStatus(result);
    outcome={ok:true,text:action==="prepare"?"PDF enregistré et vérifié. Le visa reste une décision distincte.":entry.revision>1?"Visa administratif enregistré. La publication reste verrouillée.":"Visa administratif enregistré. Les contrôles de publication sont relus."};
   }
  }catch(e){
   if(!signal.aborted){setStatus(null);outcome={ok:false,text:r25PdfPreparationError(e)};if(!mutation)setNotice(outcome);}
  }finally{
   running.current=false;
   if(!signal.aborted){setPending(null);finish(mutation,mutation?outcome:null);}
  }
 }
 return <div className="min-w-0 space-y-3">
  {notice&&<p role="alert" className="rounded-xl border border-amber-300 bg-amber-50 p-3 text-sm text-amber-950">{notice.text}</p>}
  <R25PdfPreparationView entry={entry} status={status} preview={preview} opened={opened} reviewed={reviewed} disabled={disabled} pending={pending} onStatus={()=>void run("status")} onPrepare={()=>void run("prepare")} onPreview={()=>void run("preview")} onOpened={()=>setOpened(true)} onReviewed={setReviewed} onVisa={()=>void run("visa")}/>
 </div>;
}
