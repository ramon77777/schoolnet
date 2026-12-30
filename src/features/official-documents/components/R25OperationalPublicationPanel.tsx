import {useEffect,useRef,useState} from "react";
import {supabase} from "@/lib/supabaseClient";
import {isRecord,isUuid} from "../lib/pedagogicalBulletinDraftModel";
type Recipient={recipientId:string;role:"parent"|"student";linkId:string|null;name:string};
type Control={dossierId:string;snapshotId:string|null;approvalId:string;publicationId:string|null;published:boolean;alreadyPublished:boolean;canReopen:boolean;recipients:Recipient[];publishedRecipients:(Recipient&{current:boolean})[]};
function parse(v:unknown,id:string):Control{
 if(!isRecord(v)||v.dossierId!==id||!isUuid(v.approvalId)||!(v.snapshotId===null||isUuid(v.snapshotId))||!(v.publicationId===null||isUuid(v.publicationId))||typeof v.published!=="boolean"||v.published!==(v.publicationId!==null)||typeof v.alreadyPublished!=="boolean"||typeof v.canReopen!=="boolean"||!Array.isArray(v.recipients)||!v.recipients.every(x=>isRecord(x)&&isUuid(x.recipientId)&&typeof x.name==="string"&&((x.role==="student"&&x.linkId===null)||(x.role==="parent"&&isUuid(x.linkId)))))throw Error("R25_CONTROL");
 if(!Array.isArray(v.publishedRecipients)||!v.publishedRecipients.every(x=>isRecord(x)&&isUuid(x.recipientId)&&typeof x.name==="string"&&typeof x.current==="boolean"&&(x.role==="student"||x.role==="parent")))throw Error("R25_CONTROL");
 return v as Control;
}
export default function R25OperationalPublicationPanel({dossierId,actorId,onReopened}:{dossierId:string;actorId:string;onReopened:()=>void}){
 const [data,setData]=useState<Control|null>(null),[selected,setSelected]=useState<string[]>([]),[reason,setReason]=useState(""),[confirmation,setConfirmation]=useState(false),[busy,setBusy]=useState(false),[message,setMessage]=useState(""),[tick,setTick]=useState(0);
 const lifetime=useRef<AbortController|null>(null),running=useRef(false);
 useEffect(()=>{
  const c=new AbortController();lifetime.current=c;
  void (async()=>{try{const {data,error}=await supabase.rpc("schoolnet_r25_operational_publication",{p_action:"read",p_dossier:dossierId}).abortSignal(c.signal);
   if(error)throw error;if(!c.signal.aborted)setData(parse(data,dossierId));
  }catch{if(!c.signal.aborted)setMessage("Publication indisponible pour ce dossier.");}})();
  return()=>c.abort();
 },[dossierId,tick]);
 function refresh(){setData(null);setSelected([]);setConfirmation(false);setReason("");setTick(t=>t+1);}
 async function action(kind:"request"|"withdraw"|"reopen"){
  if(!data||!confirmation||busy||running.current)return;
  const signal=lifetime.current?.signal;if(!signal||signal.aborted)return;
  running.current=true;setBusy(true);setMessage("");
  try{
   const {data:user,error:ue}=await supabase.auth.getUser();if(ue||user.user?.id!==actorId||signal.aborted)throw Error("R25_ACTOR");
   const {data:r,error}=await supabase.rpc("schoolnet_r25_operational_publication",{p_action:kind,p_dossier:dossierId,p_snapshot:data.snapshotId,p_recipients:kind==="request"?selected:null,p_request:kind==="withdraw"?data.publicationId:kind==="reopen"?data.approvalId:null,p_reason:kind==="request"?null:reason.trim()}).abortSignal(signal);
   if(error||!isRecord(r)||signal.aborted)throw Error("R25_RELEASE");
   if(kind==="request"){
    if(!isUuid(r.requestId))throw Error("R25_RELEASE");
    const result=await supabase.functions.invoke("schoolnet-r25-publication/operational",{body:{dossierId,requestId:r.requestId},signal});
    if(result.error||!isRecord(result.data)||!isUuid(result.data.publicationId))throw Error("R25_RELEASE");
    if(!signal.aborted)setMessage("Bulletin publié uniquement aux destinataires sélectionnés.");
   }else if(kind==="withdraw"){
    if(r.withdrawn!==data.publicationId)throw Error("R25_RELEASE");
    if(!signal.aborted)setMessage("Bulletin retiré : les nouveaux accès sont bloqués.");
   }else{
    if(!isUuid(r.reopened))throw Error("R25_RELEASE");if(!signal.aborted)onReopened();return;
   }
  }catch{if(!signal.aborted)setMessage("Opération non confirmée. Actualisez l’état avant de réessayer.");}
  finally{running.current=false;if(!signal.aborted){setBusy(false);refresh();}}
 }
 const canPublish=!!data?.snapshotId&&!data.published&&!data.alreadyPublished&&data.recipients.length>0;
 return <section className="rounded-xl border border-indigo-200 bg-white p-4 space-y-3">
  <div className="flex flex-wrap justify-between items-center gap-2"><h3 className="font-bold">Publication aux familles</h3><button type="button" className="sn-btn-ghost" disabled={busy} onClick={refresh}>Actualiser</button></div>
  {message&&<p role="status" className="text-sm rounded-lg bg-slate-50 p-3">{message}</p>}
  {data&&<>
   <p className="text-sm font-semibold">{data.published?"Publié":data.alreadyPublished?"Retiré : une nouvelle révision est requise":data.snapshotId?"Validé · non publié":"Document non validé"}</p>
   {data.published&&<ul className="text-sm space-y-1">{data.publishedRecipients.map(x=><li key={x.linkId??x.recipientId}>{x.name} · {x.role==="parent"?"Parent / tuteur":"Élève"} · {x.current?"Habilité":"Accès révoqué"}</li>)}</ul>}
   {canPublish&&<fieldset className="space-y-2"><legend className="text-sm font-semibold">Destinataires nominatifs</legend>
    {data.recipients.map(x=><label key={x.linkId??x.recipientId} className="flex gap-2 items-center text-sm"><input type="checkbox" disabled={busy} checked={selected.includes(x.recipientId)} onChange={e=>{setConfirmation(false);setSelected(v=>e.target.checked?[...v,x.recipientId]:v.filter(id=>id!==x.recipientId));}}/>{x.name} · {x.role==="parent"?"Parent / tuteur":"Élève"}</label>)}
    <p className="text-xs text-slate-600">Le PDF validé reste à signer et cacheter. Aucun accès public.</p></fieldset>}
   {(data.published||data.canReopen)&&<label className="block text-sm font-semibold">{data.published?"Motif du retrait":"Motif de la correction"}<textarea className="sn-input w-full" maxLength={500} rows={2} disabled={busy} value={reason} onChange={e=>{setReason(e.target.value);setConfirmation(false);}}/></label>}
   {(canPublish||data.published||data.canReopen)&&<label className="flex gap-2 text-sm items-start"><input type="checkbox" checked={confirmation} onChange={e=>setConfirmation(e.target.checked)} disabled={busy}/><span>Je confirme la décision choisie. Une correction exige de nouveaux visas et une nouvelle validation.</span></label>}
   <div className="flex flex-wrap gap-2">
    {canPublish&&<button type="button" className="sn-btn-primary" disabled={busy||!confirmation||!selected.length||selected.length>20} onClick={()=>void action("request")}>Publier aux destinataires sélectionnés</button>}
    {data.published&&<button type="button" className="sn-btn-ghost" disabled={busy||!confirmation||reason.trim().length<5} onClick={()=>void action("withdraw")}>Retirer le bulletin</button>}
    {data.canReopen&&<button type="button" className="sn-btn-ghost" disabled={busy||!confirmation||reason.trim().length<5} onClick={()=>void action("reopen")}>Rouvrir pour correction</button>}
   </div>
   {data.published&&<p className="text-xs text-slate-600">Un retrait bloque les futurs téléchargements ; il ne supprime pas les copies déjà enregistrées.</p>}
  </>}
 </section>;
}
