import {useEffect,useState} from "react";
import {Link} from "react-router-dom";
import {useAuth} from "@/lib/auth/AuthProvider";
import {
 isS4D8LocalLabEnabled,readS4D8FamilyDocuments,downloadS4D8LabPdf,
 s4d8LabError,type LabFamilyDocument,type LabReaderRole,type LabActualViewer,
} from "../lib/schoolBulletinFamilyLabApi";
import {S4D3L_SCHOOLS} from "../lib/schoolBulletinLocalLabGuard";

type Result={key:string;docs:LabFamilyDocument[];error:string|null};
const date=(s:string)=>new Date(s).toLocaleString("fr-FR",{
 year:"numeric",month:"long",day:"numeric",hour:"2-digit",minute:"2-digit",
});
const size=(n:number)=>new Intl.NumberFormat("fr-FR",{maximumFractionDigits:1})
 .format(n/1024)+" Ko";

export default function SchoolnetV2FamilyLab({viewerRole}:{viewerRole:LabReaderRole}){
 const {user,loading}=useAuth();
 const allowed=Boolean(!loading&&isS4D8LocalLabEnabled()&&user&&
   !user.isDemo&&user.role===viewerRole);
 const viewer:LabActualViewer|null=allowed&&user?{
  id:user.id,role:user.role,isDemo:Boolean(user.isDemo),
 }:null;
 const [revision,setRevision]=useState(0);
 const [result,setResult]=useState<Result|null>(null);
 const [busyId,setBusyId]=useState<string|null>(null);
 const [feedback,setFeedback]=useState<string|null>(null);
 const key=allowed?user!.id+"|"+viewerRole+"|"+revision:"";
 useEffect(()=>{
  if(!allowed||!viewer)return;
  let cancelled=false;
  void readS4D8FamilyDocuments(viewer).then(docs=>{
   if(!cancelled)setResult({key,docs,error:null});
  }).catch(error=>{
   if(!cancelled)setResult({key,docs:[],error:s4d8LabError(error)});
  });
  return()=>{cancelled=true;};
 },[allowed,user?.id,viewerRole,revision,key]);

 const docs=result?.key===key?result.docs:null;
 const error=result?.key===key?result.error:null;
 const isParent=viewerRole==="parent";

 async function save(doc:LabFamilyDocument){
  if(!viewer||busyId)return;
  setBusyId(doc.caseId);setFeedback(null);
  try{
   const blob=await downloadS4D8LabPdf(viewer,doc);
   if(!isS4D8LocalLabEnabled())throw new Error("Laboratoire désactivé.");
   const objectUrl=URL.createObjectURL(blob);
   try{
    const link=document.createElement("a");
    link.href=objectUrl;
    link.download="SCHOOLNET-LAB-Bulletin-Revision-"+doc.documentRevision+
     "-"+doc.caseId.slice(0,8)+".pdf";
    document.body.appendChild(link);link.click();link.remove();
   }finally{
    window.setTimeout(()=>URL.revokeObjectURL(objectUrl),30_000);
   }
   setFeedback("PDF privé vérifié. Ce document fictif est réservé à la recette.");
  }catch(error){
   setFeedback(s4d8LabError(error));
   setResult(null);setRevision(n=>n+1);
  }finally{setBusyId(null);}
 }
 if(loading)return <div className="sn-card p-6" role="status">Chargement du compte fictif…</div>;
 if(!allowed)return <div className="sn-card p-6">
  <h1 className="text-lg font-extrabold text-slate-900">Laboratoire indisponible</h1>
  <p className="mt-2 text-sm text-slate-600">Accès réservé au rôle
   {isParent?" parent/tuteur":" élève"} sur Supabase Docker local, sans mode démo.</p>
 </div>;

 return <main className="space-y-6 pb-12" aria-label={
  isParent?"Bulletins V2 fictifs des enfants":"Bulletins V2 fictifs de l’élève"
 }>
  <header className="rounded-2xl border border-indigo-200 bg-gradient-to-br from-indigo-950 via-indigo-900 to-blue-700 p-6 text-white shadow-sm md:p-8">
   <div className="flex flex-wrap justify-between gap-4">
    <div>
     <p className="text-xs font-extrabold uppercase tracking-widest text-indigo-200">
      SCHOOLNET · V8 / S4-D.8 · Laboratoire local</p>
     <h1 className="mt-3 text-2xl font-black md:text-3xl">
      {isParent?"Bulletins de mes enfants":"Mes bulletins scolaires V2"}
     </h1>
     <p className="mt-3 max-w-2xl text-sm leading-6 text-indigo-100">
      {isParent
       ?"Accédez uniquement aux bulletins publiés d’enfants actuellement liés à votre compte."
       :"Accédez uniquement aux bulletins publiés qui vous appartiennent."}
     </p>
    </div>
    <span className="h-fit rounded-full bg-amber-100 px-3 py-2 text-xs font-extrabold uppercase text-amber-950">
     Spécimen · non officiel</span>
   </div>
   <div className="mt-5 flex flex-wrap gap-3">
    <button type="button" className="rounded-lg border border-white/50 px-4 py-2 text-sm font-bold hover:bg-white/10 disabled:opacity-60"
     disabled={Boolean(busyId)}
     onClick={()=>{setFeedback(null);setResult(null);setRevision(n=>n+1);}}>
     Actualiser les publications
    </button>
    <Link className="rounded-lg bg-white px-4 py-2 text-sm font-bold text-indigo-950 hover:bg-indigo-50"
     to={isParent?"/app/parent/report-cards":"/app/student/report-cards"}>
     Bulletins existants (V1)
    </Link>
   </div>
  </header>
  <aside className="rounded-2xl border border-amber-200 bg-amber-50 p-5 text-sm leading-6 text-amber-950">
   <strong>Essai local — aucun bulletin administratif réel</strong>
   <p className="mt-1">Les documents concernent uniquement des personnes fictives.
    Le serveur vérifie de nouveau le lien familial, l’inscription scolaire,
    la publication et l’intégrité SHA-256 avant chaque téléchargement.</p>
  </aside>
  <section className="space-y-4" aria-label="Liste des bulletins V2 publiés">
   <div className="flex flex-wrap items-center justify-between gap-3">
    <h2 className="text-lg font-extrabold text-slate-900">
     Documents publiés {docs?"("+docs.length+")":""}
    </h2>
    <p className="text-xs font-medium text-slate-500">
     Liste filtrée sur PostgreSQL · aucune URL publique</p>
   </div>
   {!docs&&!error&&<div className="sn-card p-6 text-sm text-slate-600" role="status">
    Lecture des droits et des bulletins sur Supabase local…
   </div>}
   {error&&<p role="alert" className="rounded-xl border border-rose-200 bg-rose-50 p-5 text-sm text-rose-900">
    {error}</p>}
   {docs?.length===0&&!error&&<div className="sn-card p-8 text-center">
    <div className="mx-auto flex size-12 items-center justify-center rounded-full bg-indigo-50 text-2xl">📄</div>
    <h3 className="mt-3 text-lg font-extrabold text-slate-900">
     Aucun bulletin V2 disponible</h3>
    <p className="mx-auto mt-2 max-w-xl text-sm leading-6 text-slate-600">
     Seuls les bulletins effectivement publiés et toujours autorisés sont visibles.
     Un document non publié, retiré ou concernant un autre élève n’apparaît pas ici.</p>
   </div>}
   {docs?.map(doc=>{
    const fixture=S4D3L_SCHOOLS.find(s=>s.id===doc.schoolId);
    return <article key={doc.caseId}
     className="sn-card overflow-hidden border border-slate-200 shadow-sm">
     <div className="border-l-4 border-l-indigo-600 p-5 md:p-6">
      <div className="flex flex-wrap items-start justify-between gap-4">
       <div className="min-w-0 flex-1">
        <span className="rounded-full bg-indigo-50 px-3 py-1 text-xs font-extrabold text-indigo-700">
         Publié en laboratoire · Révision {doc.documentRevision}</span>
        <h3 className="mt-3 break-words text-xl font-extrabold text-slate-950">
         {doc.studentName}</h3>
        <p className="mt-2 text-sm text-slate-600">
         {fixture?.name??"Établissement fictif"} · {fixture?.className??"Classe fictive"}
        </p>
        <p className="mt-1 text-sm text-slate-600">
         {fixture?.periodName??"Période fictive"} · Publication du {date(doc.publishedAt)}
        </p>
       </div>
       <div className="text-left md:text-right">
        <p className="text-xs font-bold uppercase text-slate-500">Document privé</p>
        <p className="mt-1 font-extrabold text-slate-950">PDF · {size(doc.bytes)}</p>
        <p className="mt-1 font-mono text-xs text-slate-500">
         SHA-256 {doc.pdfSha256.slice(0,12)}…</p>
       </div>
      </div>
      <div className="mt-5 flex flex-wrap items-center justify-between gap-3 border-t border-slate-100 pt-5">
       <p className="max-w-xl text-xs leading-5 text-slate-500">
        Identité, relation parentale et publication revérifiées à chaque demande.</p>
       <button type="button" className="sn-btn-primary min-w-44"
        disabled={Boolean(busyId)} onClick={()=>void save(doc)}>
        {busyId===doc.caseId?"Vérification en cours…":"Télécharger le PDF privé"}
       </button>
      </div>
     </div>
    </article>;
   })}
  </section>
  {feedback&&<p role="status"
   className="rounded-xl border border-indigo-200 bg-indigo-50 p-4 text-sm font-semibold text-indigo-950">
   {feedback}</p>}
 </main>;
}
