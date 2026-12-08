import {useEffect,useState} from "react";
import type {GeneralScope} from "@/features/schools/lib/schoolOfficialGeneralAveragesModel";
import type {LabCase,LabViewer} from "../lib/schoolBulletinLocalLabApi";
import {
 isS4D8LocalLabEnabled,readS4D8AdminControls,prepareS4D8LabPdf,
 transitionS4D8Publication,s4d8LabError,type LabAdminControls,
} from "../lib/schoolBulletinFamilyLabApi";

type Loaded={key:string;data:LabAdminControls|null;error:string|null};
export default function SchoolBulletinLabPublicationControls({
 scope,studentId,viewer,row,onChanged,
}:{
 scope:GeneralScope;studentId:string;viewer:LabViewer;
 row:LabCase;onChanged:()=>void;
}){
 const [serial,setSerial]=useState(0);
 const [loaded,setLoaded]=useState<Loaded|null>(null);
 const [busy,setBusy]=useState<string|null>(null);
 const [reason,setReason]=useState("");
 const [confirmPublish,setConfirmPublish]=useState(false);
 const [confirmWithdraw,setConfirmWithdraw]=useState(false);
 const [feedback,setFeedback]=useState<string|null>(null);
 const valid=isS4D8LocalLabEnabled()&&viewer.role==="school_admin"&&
  viewer.isDemo===false;
 const key=valid?[viewer.id,scope.schoolId,studentId,row.caseId,row.version,serial].join("|"):"";
 useEffect(()=>{
  if(!valid)return;
  let cancelled=false;
  void readS4D8AdminControls(viewer,row.caseId).then(data=>{
   if(!cancelled)setLoaded({key,data,error:null});
  }).catch(error=>{
   if(!cancelled)setLoaded({key,data:null,error:s4d8LabError(error)});
  });
  return()=>{cancelled=true;};
 },[valid,viewer.id,row.caseId,row.version,scope.schoolId,studentId,serial,key]);

 const status=loaded?.key===key?loaded.data:null;
 const error=loaded?.key===key?loaded.error:null;
 const same=Boolean(status&&status.caseId===row.caseId&&
  status.schoolId===scope.schoolId&&status.version===row.version&&
  status.state===row.state);
 const canPrepare=Boolean(same&&status?.canPrepare&&!status?.pdfPrepared);
 const canPublish=Boolean(same&&status?.canPublish&&confirmPublish);
 const canWithdraw=Boolean(same&&status?.canWithdraw&&confirmWithdraw&&
  reason.trim().length>=5&&reason.trim().length<=2000);

 async function run(action:"prepare"|"publish"|"withdraw"){
  if(busy||!valid)return;
  if(action==="prepare"&&!canPrepare||
     action==="publish"&&!canPublish||
     action==="withdraw"&&!canWithdraw)return;
  setBusy(action);setFeedback(null);
  try{
   if(action==="prepare"){
    await prepareS4D8LabPdf(viewer,row.caseId);
   }else{
    await transitionS4D8Publication(viewer,row.caseId,row.version,
     action==="publish"?"publication_executed":"publication_revoked",
     action==="withdraw"?reason:null);
   }
   // Only a successful server re-read may produce a success message.
   const verified=await readS4D8AdminControls(viewer,row.caseId);
   if(action==="prepare"&&!verified.pdfPrepared||
      action==="publish"&&verified.state!=="published"||
      action==="withdraw"&&verified.state!=="withdrawn"){
    throw new Error("État serveur inattendu.");
   }
   setReason("");setConfirmPublish(false);setConfirmWithdraw(false);
   setFeedback("Opération vérifiée dans PostgreSQL local et historique conservé.");
   setSerial(n=>n+1);
   onChanged();
  }catch(error){
   setFeedback(s4d8LabError(error));
   setLoaded(null);setSerial(n=>n+1);
   onChanged();
  }finally{setBusy(null);}
 }

 if(!valid)return null;
 return <section aria-label="Commandes expérimentales de publication du bulletin"
  className="space-y-4 rounded-2xl border border-indigo-200 bg-indigo-50/60 p-5 md:p-6">
  <div className="flex flex-wrap items-center justify-between gap-3">
   <div>
    <p className="text-xs font-extrabold uppercase tracking-widest text-indigo-700">
     SCHOOLNET V8 · S4-D.8 · Laboratoire privé</p>
    <h3 className="mt-2 text-lg font-black text-indigo-950">
     Publication et retrait contrôlés</h3>
   </div>
   <span className="rounded-full border border-amber-300 bg-amber-50 px-3 py-2 text-xs font-extrabold text-amber-950">
    Spécimen · pas de production</span>
  </div>
  <p className="text-sm leading-6 text-indigo-950">
   Seul un responsable disposant d’un mandat explicite peut préparer le PDF privé,
   le publier après autorisation ou retirer le document avec un motif. La décision
   est inscrite en base ; aucune donnée réelle n’est utilisée.</p>

  {!status&&!error&&<p role="status" className="text-sm text-slate-600">
   Vérification des habilitations et du PDF auprès de PostgreSQL local…
  </p>}
  {error&&<p role="alert" className="rounded-xl border border-rose-200 bg-rose-50 p-3 text-sm text-rose-900">
   {error}</p>}
  {status&&same&&<div className="grid gap-3 sm:grid-cols-3">
   <div className="rounded-xl bg-white p-3">
    <p className="text-xs font-bold text-slate-500">Statut du dossier</p>
    <p className="mt-2 text-sm font-extrabold text-slate-900">
     {status.state==="published"?"Publié en laboratoire":
       status.state==="withdrawn"?"Retiré":
       status.state==="authorized_for_publication"?"Autorisé (pas publié)":
       status.state==="approved"?"Approuvé":"En préparation"}
    </p>
   </div>
   <div className="rounded-xl bg-white p-3">
    <p className="text-xs font-bold text-slate-500">Révision V2</p>
    <p className="mt-2 text-sm font-extrabold text-slate-900">
     {status.documentRevision}</p>
   </div>
   <div className="rounded-xl bg-white p-3">
    <p className="text-xs font-bold text-slate-500">Fichier privé</p>
    <p className="mt-2 text-sm font-extrabold text-slate-900">
     {status.pdfPrepared?"Enregistré · SHA-256":"Non préparé"}
    </p>
   </div>
  </div>}
  {same&&status?.state==="authorized_for_publication"&&<div className="space-y-3 rounded-xl bg-white p-4">
   {!status.pdfPrepared&&<p className="text-sm text-amber-900">
    Le bulletin ne peut pas être publié sans PDF privé préparé par le serveur
    de laboratoire. La passerelle locale doit être démarrée pour cette action.</p>}
   {status.canPrepare&&!status.pdfPrepared&&<button type="button"
    className="sn-btn-ghost" disabled={Boolean(busy)}
    onClick={()=>void run("prepare")}>
    {busy==="prepare"?"Préparation serveur…":"Préparer le PDF privé (laboratoire)"}
   </button>}
   {status.pdfPrepared&&<p className="text-sm text-slate-700">
    PDF préparé et répertorié. Le serveur revérifiera la validité du dossier
    et le mandat au moment de publier.</p>}
   {status.canPublish&&<label className="flex cursor-pointer items-start gap-3 text-sm font-semibold text-slate-900">
    <input type="checkbox" className="mt-1" checked={confirmPublish}
     onChange={e=>setConfirmPublish(e.target.checked)} disabled={Boolean(busy)}/>
    Je confirme la publication de ce bulletin fictif autorisé.</label>}
   {status.canPublish&&<button type="button" className="sn-btn-primary"
    disabled={Boolean(busy)||!canPublish} onClick={()=>void run("publish")}>
    {busy==="publish"?"Publication en cours…":"Publier dans le laboratoire"}
   </button>}
   {!status.canPrepare&&!status.canPublish&&<p className="text-sm text-slate-600">
    Aucun mandat de publication en cours pour ce compte.</p>}
  </div>}
  {same&&status?.canWithdraw&&<div className="space-y-3 rounded-xl border border-rose-200 bg-white p-4">
   <p className="text-sm font-extrabold text-rose-950">
    Retrait d’un bulletin actuellement publié</p>
   <label className="block space-y-2 text-sm text-slate-900">
    <span className="font-semibold">Motif administratif obligatoire</span>
    <textarea className="sn-input w-full resize-y" rows={3} maxLength={2000}
     value={reason} disabled={Boolean(busy)}
     onChange={e=>setReason(e.target.value)}
     placeholder="Décrivez précisément le motif du retrait dans le laboratoire…"/>
   </label>
   <label className="flex cursor-pointer items-start gap-3 text-sm font-semibold text-rose-900">
    <input type="checkbox" className="mt-1"
     checked={confirmWithdraw} onChange={e=>setConfirmWithdraw(e.target.checked)}
     disabled={Boolean(busy)}/>
    Je confirme le retrait. Les nouveaux téléchargements seront immédiatement bloqués.
   </label>
   <button type="button" className="rounded-lg bg-rose-700 px-4 py-2 text-sm font-extrabold text-white disabled:opacity-50"
    disabled={Boolean(busy)||!canWithdraw} onClick={()=>void run("withdraw")}>
    {busy==="withdraw"?"Retrait en cours…":"Retirer le bulletin"}
   </button>
  </div>}
  {same&&status?.state==="withdrawn"&&<p className="rounded-xl bg-white p-4 text-sm font-semibold text-slate-700">
   Document retiré. Son historique et son PDF restent archivés en privé,
   mais l’élève et sa famille ne peuvent plus effectuer de nouveau téléchargement.
  </p>}
  {feedback&&<p role="status" className="rounded-xl border border-indigo-200 bg-white p-3 text-sm font-semibold text-indigo-950">
   {feedback}</p>}
 </section>;
}
