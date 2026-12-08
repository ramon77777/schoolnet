import {useEffect,useRef,useState} from "react";
import {Link} from "react-router-dom";
import {useAuth} from "@/lib/auth/AuthProvider";
import {canOpenPublicationPilot} from "../lib/hostedPublicationApi";
import {type DraftScope,type StudentRef} from "../lib/pedagogicalBulletinDraftModel";
import {isHostedPilot} from "../lib/pedagogicalBulletinPilotApi";
import {readProductionProof} from "../lib/hostedBatchProductionApi";
import {publicationPreparation,type PublicationPreparation} from "../lib/hostedPublicationPreparationModel";

export default function HostedPublicationPreparationPanel({scope,student,onBusy}:{scope:DraftScope;student:StudentRef;onBusy:(busy:boolean)=>void}){
 const [result,setResult]=useState<PublicationPreparation|null>(null),[busy,setBusy]=useState(false),[error,setError]=useState("");
 const active=useRef(true),running=useRef(false);
 useEffect(()=>{active.current=true;return()=>{active.current=false;};},[]);
 const {user}=useAuth();
 const allowed=isHostedPilot(scope,student.studentId);
 const publicationPilot=canOpenPublicationPilot(user,"school_admin");
 async function check(){
  if(!allowed||running.current)return;
  running.current=true;setBusy(true);onBusy(true);setResult(null);setError("");
  try{
   const proof=await readProductionProof(scope,student.studentId,"visa");
   if(active.current)setResult(publicationPreparation(scope,student.studentId,proof));
  }catch{if(active.current)setError("Impossible de vérifier ce bulletin. Vérifiez votre connexion et vos droits, puis réessayez.");}
  finally{running.current=false;if(active.current){setBusy(false);onBusy(false);}}
 }
 if(!allowed)return null;
 return <section className="space-y-4 rounded-xl border border-slate-200 bg-white p-4 md:p-5">
  <header className="flex flex-wrap justify-between gap-3">
   <div><h3 className="text-lg font-bold">Préparer la mise à disposition des bulletins</h3><p className="text-sm text-slate-600">Vérifiez les étapes terminées avant de mettre les bulletins à disposition des parents et élèves.</p></div>
   <span className="self-start rounded-full border border-amber-200 bg-amber-50 px-3 py-1 text-xs font-semibold text-amber-900">{publicationPilot?"Vérifications préalables":"Accès des familles fermé"}</span>
  </header>
  <p className="text-sm">Élève : <strong>{student.studentName}</strong>{result?.revision!==null&&result?.revision!==undefined?" · Révision "+result.revision:""}</p>
  <p className="text-xs text-slate-600">Vérification du seul dossier fictif habilité. Cette page ne publie aucun bulletin et ne modifie aucune donnée.</p>
  <button type="button" className="sn-btn-primary" disabled={busy} onClick={()=>void check()}>{busy?"Vérification en cours…":result?"Actualiser les vérifications":"Vérifier le bulletin avant publication"}</button>
  {error&&<p role="alert" className="text-sm text-red-700">{error}</p>}
  {result&&<div className="space-y-3">
   <p role="status" className="font-semibold">{result.checks.filter(c=>c.status==="verified").length} / 4 vérifications du bulletin réussies</p>
   <div className="grid gap-3 sm:grid-cols-2">{result.checks.map(c=><article key={c.id} className="rounded-lg border p-3">
    <p className="font-semibold">{c.label}</p>
    <p className={c.status==="verified"?"text-sm font-medium text-emerald-700":"text-sm font-medium text-amber-800"}>{c.status==="verified"?"Confirmé":c.status==="missing"?"À compléter":"À vérifier"}</p>
    <p className="mt-1 text-sm text-slate-600">{c.detail}</p>
   </article>)}</div>
   {result.documentChecked&&<p className="text-sm font-semibold text-emerald-800">Le bulletin a passé les quatre vérifications préalables. {publicationPilot?"Consultez l’état de publication dans la rubrique dédiée.":"Il reste un document de test, non publié."}</p>}
   {publicationPilot?<div className="rounded-lg border border-indigo-200 bg-indigo-50 p-3"><p className="text-sm text-slate-700">Cet écran vérifie le dossier, sans effectuer de publication. Les décisions et leur état actuel sont disponibles dans la rubrique dédiée.</p><Link className="sn-btn-primary mt-3 inline-flex" to="/app/school/bulletin-publication">Ouvrir la publication des bulletins</Link></div>:<div className="rounded-lg border border-amber-200 bg-amber-50 p-3">
    <h4 className="font-bold">La publication n’est pas encore disponible</h4>
    <ul className="mt-2 list-disc pl-5 text-sm space-y-1">{result.blockers.map(b=><li key={b}>{b}</li>)}</ul>
    <p className="mt-2 text-sm">Aucun parent ni élève ne peut consulter le bulletin par cette nouvelle fonctionnalité.</p>
   </div>}
  </div>}
 </section>;
}
