import {useEffect,useRef,useState} from "react";
import {readR25PedAppreciation,r25UiError} from "../lib/r25PublicationUiApi";
import {appreciationAction,sameAppreciationHead,validAppreciationText,PED_APPRECIATION_LIMIT,type PedAppreciationPage,type PedAction,type PedDetail,type PedEntry} from "../lib/r25PedagogicalModel";
import {formatR25Date,type R25Viewer} from "../lib/r25PublicationUiModel";
import {inputClass} from "../lib/r25AdminPresentation";

export function R25AppreciationForm({page,body,onBody,disabled,onStage}:{page:PedAppreciationPage;body:string;onBody:(v:string)=>void;disabled:boolean;onStage:(a:PedAction)=>void}){
 const count=Array.from(body).length,valid=validAppreciationText(body),changed=body.trim()!==(page.current?.body??"");
 return <div className="space-y-3">
  {page.current?<div className="rounded-lg bg-slate-50 p-3"><p className="text-xs font-semibold text-slate-500">Version enregistrée · {formatR25Date(page.current.createdAt)} (Abidjan)</p><p className="mt-1 whitespace-pre-wrap break-words text-sm text-slate-800">{page.current.body}</p></div>:<p className="text-sm text-slate-500">Aucune appréciation enregistrée.</p>}
  {page.canWrite?<form className="space-y-2" onSubmit={e=>{e.preventDefault();if(!disabled&&valid&&changed)onStage(appreciationAction(page,body));}}>
   <label className="block text-sm font-semibold text-slate-700">Nouvelle appréciation<textarea className={inputClass} rows={5} value={body} onChange={e=>onBody(e.target.value)} disabled={disabled} required aria-describedby={"r25-length-"+(page.subjectId??"general")} maxLength={2000}/></label>
   <p id={"r25-length-"+(page.subjectId??"general")} className={"text-xs "+(count>PED_APPRECIATION_LIMIT?"text-rose-700":"text-slate-500")}>{count} / {PED_APPRECIATION_LIMIT} caractères · 4 000 octets maximum</p>
   <button type="submit" disabled={disabled||!valid||!changed} className="sn-btn-primary">{page.current?"Préparer la nouvelle version":"Préparer l’enregistrement"}</button>
  </form>:<p className="rounded-lg bg-amber-50 p-3 text-sm text-amber-900">Appréciation en lecture seule. Les modifications ne sont pas autorisées.</p>}
 </div>;
}
export function R25AppreciationEditor({viewer,entry,detail,subjectId,label,disabled,onStage}:{viewer:R25Viewer;entry:PedEntry;detail:PedDetail;subjectId:string|null;label:string;disabled:boolean;onStage:(a:PedAction)=>void}){
 const [page,setPage]=useState<PedAppreciationPage|null>(null),[cursorStack,setCursorStack]=useState<(string|null)[]>([null]),[body,setBody]=useState(""),[busy,setBusy]=useState(false),[error,setError]=useState("");
 const active=useRef<AbortController|null>(null);
 useEffect(()=>()=>active.current?.abort(),[]);
 async function load(before:string|null,stack:(string|null)[],refresh=false){
  if(disabled||active.current)return;
  const c=new AbortController();active.current=c;setBusy(true);setError("");
  if(refresh){setPage(null);setBody("");setCursorStack([null]);}
  try{
   const next=await readR25PedAppreciation(viewer,entry,detail,subjectId,before,c.signal);
   if(c.signal.aborted)return;
   if(!refresh&&page&&!sameAppreciationHead(page,next)){setPage(null);setBody("");setCursorStack([null]);setError("Une nouvelle version est disponible ou les droits ont changé. Actualisez avant de reprendre.");return;}
   if(!refresh&&page&&before!==null&&before===page.nextBefore&&page.history[page.history.length-1]?.previousId!==next.history[0]?.eventId){setPage(null);setBody("");setCursorStack([null]);setError("L’historique a changé. Relisez les données.");return;}
   setPage(next);setCursorStack(stack);
   if(refresh||!page)setBody(next.current?.body??"");
  }catch(e){if(!c.signal.aborted){setPage(null);setBody("");setCursorStack([null]);setError(r25UiError(e));}}
  finally{if(!c.signal.aborted){active.current=null;setBusy(false);}}
 }
 const dirty=page!==null&&body!==(page.current?.body??"");
 return <section className="min-w-0 space-y-3 rounded-xl border border-slate-200 p-3" aria-label={label}>
  <div className="flex flex-wrap items-start justify-between gap-2"><h4 className="text-sm font-bold text-slate-900">{label}</h4><button type="button" className="sn-btn-ghost" disabled={disabled||busy||dirty} onClick={()=>void load(null,[null],true)}>{page?"Actualiser":"Lire et saisir"}</button></div>
  {!page&&!busy&&!error&&<p className="text-xs text-slate-500">Lisez la dernière version et l’historique avant de proposer une modification.</p>}
  {busy&&<p role="status" className="text-sm text-slate-600">Vérification de l’appréciation…</p>}
  {error&&<p role="alert" className="rounded-lg bg-rose-50 p-3 text-sm text-rose-900">{error}</p>}
  {page&&<><R25AppreciationForm page={page} body={body} onBody={setBody} disabled={disabled||busy} onStage={onStage}/>
   {dirty&&<button type="button" disabled={disabled||busy} className="sn-btn-ghost" onClick={()=>setBody(page.current?.body??"")}>Annuler la saisie</button>}
   <details className="border-t border-slate-200 pt-3"><summary className="cursor-pointer text-sm font-semibold text-slate-800">Historique des appréciations</summary><p className="mt-2 text-xs text-slate-500">Page {cursorStack.length} · Versions de la plus récente à la plus ancienne</p>
    {page.history.length===0?<p className="mt-2 text-sm text-slate-500">Aucun événement sur cette page.</p>:<ol className="mt-2 space-y-2">{page.history.map(h=><li key={h.eventId} className="rounded-lg bg-slate-50 p-3 text-sm"><p className="text-xs font-semibold text-slate-500">{formatR25Date(h.createdAt)} (Abidjan){h.eventId===page.current?.eventId?" · Version actuelle":""}</p><p className="mt-1 whitespace-pre-wrap break-words">{h.body}</p></li>)}</ol>}
    <div className="mt-3 flex flex-wrap justify-between gap-2"><button type="button" className="sn-btn-ghost" disabled={disabled||busy||cursorStack.length===1} onClick={()=>{const prev=cursorStack.slice(0,-1);void load(prev[prev.length-1],prev);}}>Précédent</button><button type="button" className="sn-btn-ghost" disabled={disabled||busy||page.nextBefore===null} onClick={()=>{if(page.nextBefore!==null)void load(page.nextBefore,[...cursorStack,page.nextBefore]);}}>Versions antérieures</button></div>
   </details>
  </>}
 </section>;
}
