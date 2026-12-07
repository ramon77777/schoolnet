import {useEffect,useRef,useState} from "react";
import {type DraftScope} from "../lib/pedagogicalBulletinDraftModel";
import {type PedagogicalCase} from "../lib/pedagogicalBulletinLabModel";
import {type HostedPdfControls} from "../lib/hostedBulletinPdfModel";
import {readHostedPdfControls,performHostedPdf} from "../lib/hostedBulletinPdfApi";
export default function HostedBulletinPdfPanel({scope,studentId,row}:{scope:DraftScope;studentId:string;row:PedagogicalCase}){
 const [controls,setControls]=useState<HostedPdfControls|null>(null);
 const [busy,setBusy]=useState(false),[error,setError]=useState(""),[message,setMessage]=useState(""),[refresh,setRefresh]=useState(0);
 const [preview,setPreview]=useState<string|null>(null);
 const mounted=useRef(false);
 useEffect(()=>{mounted.current=true;return()=>{mounted.current=false;};},[]);
 useEffect(()=>()=>{if(preview)URL.revokeObjectURL(preview);},[preview]);
 const {schoolId,schoolYearId,classId,periodId}=scope;
 useEffect(()=>{
  let active=true;
  void readHostedPdfControls({schoolId,schoolYearId,classId,periodId},studentId,row)
   .then(c=>{if(active){setControls(c);setError("");}})
   .catch(()=>{if(active){setControls(null);setError("Contrôle PDF indisponible. Actualisez le dossier.");}});
  return()=>{active=false;};
 },[schoolId,schoolYearId,classId,periodId,studentId,row,refresh]);
 const reload=()=>{setPreview(null);setControls(null);setError("");setRefresh(n=>n+1);};
 async function run(action:"prepare"|"preview"|"visa"){
  if(busy||!controls)return;
  if(action==="visa"&&!window.confirm("Enregistrer le visa administratif du spécimen vérifié ? Ce visa n’est ni une signature officielle ni une autorisation de publication."))return;
  setBusy(true);setMessage("");setPreview(null);
  try{
   const blob=await performHostedPdf(scope,studentId,row,controls,action);
   if(!mounted.current)return;
   if(blob){setPreview(URL.createObjectURL(blob));setMessage("PDF vérifié. Ouvrez ou téléchargez le spécimen depuis cet écran.");}
   else{setMessage(action==="prepare"?"Bulletin PDF généré.":"Visa administratif enregistré. Aucune publication.");reload();}
  }catch{if(mounted.current){setMessage("Opération non confirmée : vérifiez la version, la session et les sources. Actualisez avant de réessayer.");reload();}}
  finally{if(mounted.current)setBusy(false);}
 }
 return <section className="rounded-xl border border-slate-200 bg-white p-4 space-y-3">
  <header className="flex flex-wrap items-center justify-between gap-2"><div><h3 className="font-bold">Bulletin PDF et visa administratif</h3><p className="text-xs text-slate-600">S4-G.6-B · Révision {row.documentRevision} · Spécimen non officiel</p></div><button className="sn-btn-ghost" type="button" disabled={busy} onClick={reload}>Actualiser le PDF</button></header>
  {error?<p role="alert" className="text-red-700 text-sm">{error}</p>:!controls?<p role="status" className="text-sm">Vérification du registre privé…</p>:<>
   {!controls.sourceReady&&<p role="alert" className="text-sm text-amber-800">Sources ou habilitations non conformes. Aucune opération PDF possible.</p>}
   {controls.pdf?<div className="rounded-lg border bg-slate-50 p-3 space-y-1"><p className="font-semibold text-sm">PDF enregistré · {controls.pdf.bytes} octets</p><p className="text-xs break-all font-mono">SHA-256 : {controls.pdf.sha256}</p>{!controls.pdf.objectValid&&<p className="text-sm text-red-700">Objet privé non conforme ou absent.</p>}</div>:<p className="text-sm">Aucun PDF préparé pour cette révision.</p>}
   <div className="flex flex-wrap gap-2">
    {controls.canPrepare&&<button className="sn-btn-primary" type="button" disabled={busy} onClick={()=>void run("prepare")}>Générer le bulletin PDF</button>}
    {controls.canPreview&&<button className="sn-btn-ghost" type="button" disabled={busy} onClick={()=>void run("preview")}>Vérifier et consulter le PDF</button>}
    {controls.canVisa&&<button className="sn-btn-primary" type="button" disabled={busy||!preview} onClick={()=>void run("visa")}>Enregistrer le visa administratif</button>}
   </div>
   {controls.canVisa&&!preview&&<p className="text-xs text-slate-600">Vérifiez le PDF avant d’enregistrer le visa administratif.</p>}
   {preview&&controls.canPreview&&!busy&&<div className="space-y-2">
    <div className="flex flex-wrap gap-2"><a className="sn-btn-ghost" href={preview} target="_blank" rel="noopener noreferrer">Ouvrir le spécimen PDF</a><a className="sn-btn-primary" href={preview} download={"SCHOOLNET-bulletin-6eA-T1-revision-"+row.documentRevision+".pdf"}>Télécharger le PDF</a><button className="sn-btn-ghost" type="button" onClick={()=>setPreview(null)}>Fermer l’aperçu</button></div>
    <p className="text-xs text-slate-600">Téléchargez le fichier depuis ce bouton avant de fermer l’aperçu ou d’enregistrer le visa. L’adresse temporaire utilisée dans le lecteur PDF peut expirer.</p>
   </div>}
   {controls.visaAt&&<p className="font-semibold text-sm text-emerald-700">Visa administratif enregistré le {new Date(controls.visaAt).toLocaleString("fr-FR")} — non publié.</p>}
  </>}
  {message&&<p role="status" className="text-sm">{message}</p>}
  <p className="text-xs text-slate-600">Le visa reste lié à cette version approuvée et à l’empreinte exacte du PDF. Un renvoi en correction rend ce visa inactif. Aucun accès famille.</p>
 </section>;
}
