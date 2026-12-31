import {financeReleased} from "../lib/financeMode";
import {useCallback,useEffect,useRef,useState} from "react";
import {receiptDownload,receiptError,receiptGet,receiptIssue} from "../api/receiptsApi";
import {scopeDenied} from "../api/tariffsApi";
import {RECEIPTS_RELEASED} from "../lib/receiptsRelease";
import type {ReceiptMeta} from "../lib/receiptPdfModel";
import type {ClaimScope} from "../api/claimsApi";
import type {Payment} from "../api/paymentsApi";
import {money} from "../lib/tariffModel";
const btn="rounded-xl border border-slate-200 bg-white px-3 py-2 text-sm font-semibold disabled:opacity-40";
const blue="rounded-xl bg-blue-600 px-3 py-2 text-sm font-semibold text-white disabled:opacity-40";
export default function ReceiptPanel({scope,claim,payment,onClose,onDenied,onBusyChange}:{scope:ClaimScope;claim:string;payment:Payment;onClose:()=>void;onDenied:()=>void;onBusyChange:(value:boolean)=>void}){
 const [meta,setMeta]=useState<ReceiptMeta|null>(null),[loaded,setLoaded]=useState(false),[busy,setBusy]=useState(true),[error,setError]=useState(""),[confirmed,setConfirmed]=useState(false),[status,setStatus]=useState("");
 const generation=useRef(0),working=useRef(false);
 const s={...scope,claim,payment:payment.id}; const real=scope.mode==="REAL";
 const invalidate=useCallback(()=>{++generation.current;if(working.current){working.current=false;onBusyChange(false);}},[onBusyChange]);
 const load=useCallback(async()=>{if(!financeReleased(scope.mode,RECEIPTS_RELEASED))return;const g=++generation.current;working.current=true;onBusyChange(true);setBusy(true);setError("");setStatus("");setMeta(null);setLoaded(false);setConfirmed(false);
 try{const r=await receiptGet({school:scope.school,year:scope.year,mode:scope.mode,claim,payment:payment.id});if(generation.current===g){setMeta(r);setLoaded(true);}}catch(e){if(generation.current===g){if(scopeDenied(e))onDenied();else setError(receiptError(e));}}finally{if(generation.current===g){working.current=false;onBusyChange(false);setBusy(false);}}},[scope.school,scope.year,scope.mode,claim,payment.id,onDenied,onBusyChange]);
 useEffect(()=>{void load();return invalidate;},[load,invalidate]);
 async function issue(){if(!loaded||!confirmed||meta||working.current)return;const gen=generation.current;working.current=true;onBusyChange(true);setBusy(true);setError("");
 try{const m=await receiptIssue(s);if(gen===generation.current){setMeta(m);setStatus("Reçu émis et figé côté serveur.");setConfirmed(false);}}catch(e){if(gen===generation.current){if(scopeDenied(e))onDenied();else setError(receiptError(e));}}finally{if(gen===generation.current){working.current=false;onBusyChange(false);setBusy(false);}}}
 async function document(print:boolean){if(!meta||working.current)return;const g=generation.current,m=meta;let tab:Window|null=null;
 working.current=true;onBusyChange(true);setBusy(true);setError("");setStatus("");
 if(print){tab=window.open("about:blank","_blank");if(!tab){working.current=false;onBusyChange(false);setBusy(false);setError("Autorisez les fenêtres surgissantes ou téléchargez le PDF pour l’imprimer.");return;}tab.opener=null;}
 try{const pdf=await receiptDownload(s,m);if(g!==generation.current){tab?.close();return;}const url=URL.createObjectURL(pdf);
 if(tab){tab.location.href=url;window.setTimeout(()=>URL.revokeObjectURL(url),60000);setStatus("PDF ouvert : utilisez la commande d’impression du lecteur PDF.");}
 else{const link=window.document.createElement("a");link.href=url;link.download=m.receipt_number+".pdf";window.document.body.appendChild(link);link.click();link.remove();window.setTimeout(()=>URL.revokeObjectURL(url),30000);setStatus("PDF vérifié et téléchargé.");}}
 catch(e){tab?.close();if(g===generation.current){if(scopeDenied(e))onDenied();else setError(receiptError(e));}}finally{if(g===generation.current){working.current=false;onBusyChange(false);setBusy(false);}}}
 if(!financeReleased(scope.mode,RECEIPTS_RELEASED))return null;
 return <section className="rounded-xl border border-blue-200 bg-slate-50 p-4 my-3" aria-label="Reçu d’encaissement">
 <div className="flex flex-wrap justify-between items-center gap-2"><h3 className="font-semibold">Reçu d’encaissement</h3><button type="button" className={btn} disabled={busy} onClick={onClose}>Fermer le reçu</button></div>
 <p className="mt-2 text-sm text-slate-600">{money(payment.amount)} · {payment.received_on} · {real?"Reçu interne à signer":"Démonstration TEST - aucun paiement réel"}</p>
 {busy&&!loaded&&<p className="text-sm mt-2">Vérification du reçu…</p>}{error&&<div role="alert" className="mt-2 text-sm text-rose-800">{error} <button type="button" className="underline" disabled={busy} onClick={()=>void load()}>Actualiser le reçu</button></div>}
 {status&&<p role="status" className="mt-2 text-sm text-emerald-800">{status}</p>}
 {loaded&&!meta&&<><p className="text-sm mt-3">Aucun reçu n’a encore été émis pour cet encaissement. L’émission fige le numéro et les informations de paiement.</p><label className="flex items-start gap-2 text-sm mt-3"><input type="checkbox" checked={confirmed} disabled={busy} onChange={e=>setConfirmed(e.target.checked)}/> {real?"Je confirme l’émission du reçu de cet encaissement réel, à signer par le responsable.":"Je confirme l’émission du reçu TEST, sans paiement réel."}</label><button type="button" className={blue+" mt-3"} disabled={busy||!confirmed} onClick={()=>void issue()}>Émettre le reçu</button></>}
 {meta&&<><div className="mt-3 flex flex-wrap items-center gap-2"><span className="font-bold text-blue-800">{meta.receipt_number}</span><span className="text-xs text-emerald-700 rounded-full bg-emerald-100 px-2 py-1">Émis · Figé</span></div><p className="text-xs text-slate-500 mt-2 break-all">SHA-256 : {meta.sha256}</p><div className="flex flex-wrap gap-2 mt-3"><button type="button" className={blue} disabled={busy} onClick={()=>void document(false)}>Télécharger le PDF</button><button type="button" className={btn} disabled={busy} onClick={()=>void document(true)}>Ouvrir pour imprimer</button></div></>}
 </section>;
}
