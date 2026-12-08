import {useEffect,useRef,useState} from "react";
import {Link} from "react-router-dom";
import {useAuth} from "@/lib/auth/AuthProvider";
import {canOpenPublicationPilot,readPublicationControls,executePublication,readPublishedDocuments,downloadPublishedDocument,publicationUiError} from "../lib/hostedPublicationApi";
import {ACTION_LABELS,publicationReadiness,type PilotRole,type PilotViewer,type ControlResult,type PilotDocument,type Controls,type PublicationAction} from "../lib/hostedPublicationModel";

type Feedback={kind:"success"|"error";message:string};
type LoadResult<T>={tick:number;value:T|null;error:string|null};
const ACTIONS:PublicationAction[]=["authorize","request","finalize","cancel","withdraw"];
const actionHelp:Record<PublicationAction,string>={
 authorize:"Accorder l’autorisation pour cette révision et son PDF visé. Le bulletin reste privé.",
 request:"Demander la mise à disposition de cette révision autorisée. Un dernier contrôle est nécessaire.",
 finalize:"Confirmer la publication de ce spécimen après vérification des informations et du fichier privé. Seuls les destinataires de test habilités pourront y accéder.",
 cancel:"Annuler l’autorisation enregistrée. Une nouvelle autorisation sera nécessaire.",
 withdraw:"Retirer le bulletin de la liste des familles autorisées, sans supprimer le PDF ni son historique. Les copies déjà téléchargées ne peuvent pas être effacées.",
};
const actionSuccess:Record<PublicationAction,string>={
 authorize:"Autorisation de publication enregistrée.",
 request:"Demande de publication enregistrée.",
 finalize:"Publication du spécimen enregistrée.",
 cancel:"Autorisation annulée.",
 withdraw:"Publication retirée.",
};
const states:Record<Controls["state"],string>={submitted:"En attente d’approbation",correction_requested:"Correction demandée",refused:"Refusé",approved:"Approuvé"};
const size=(n:number)=>new Intl.NumberFormat("fr-FR",{maximumFractionDigits:1}).format(n/1024)+" Ko";
const date=(s:string)=>new Intl.DateTimeFormat("fr-FR",{dateStyle:"medium",timeStyle:"short",timeZone:"Africa/Abidjan"}).format(new Date(s))+" (Abidjan)";

function Notice({feedback}:{feedback:Feedback|null}){
 if(!feedback)return null;
 return <p role={feedback.kind==="error"?"alert":"status"} className={feedback.kind==="error"?"rounded-xl border border-rose-200 bg-rose-50 p-4 text-sm text-rose-900":"rounded-xl border border-emerald-200 bg-emerald-50 p-4 text-sm text-emerald-900"}>{feedback.message}</p>;
}
function PageHeader({title,description,back,backLabel}:{title:string;description:string;back:string;backLabel:string}){
 return <header className="rounded-2xl border border-indigo-200 bg-gradient-to-br from-indigo-950 via-indigo-900 to-blue-700 p-5 text-white shadow-sm md:p-8">
  <div className="flex flex-wrap items-start justify-between gap-4">
   <div className="min-w-0 flex-1">
    <p className="text-xs font-bold uppercase tracking-widest text-indigo-200">SCHOOLNET · Bulletins scolaires</p>
    <h1 className="mt-2 text-2xl font-extrabold md:text-3xl">{title}</h1>
    <p className="mt-3 max-w-2xl text-sm leading-6 text-indigo-100">{description}</p>
   </div>
   <span className="rounded-full bg-amber-100 px-3 py-1.5 text-xs font-semibold text-amber-950">Spécimen de test · non officiel</span>
  </div>
  <Link to={back} className="mt-5 inline-flex rounded-lg border border-white/50 px-4 py-2 text-sm font-semibold hover:bg-white/10">{backLabel}</Link>
 </header>;
}
function Step({number,title,complete,detail}:{number:number;title:string;complete:boolean;detail:string}){
 return <div className="flex min-w-0 items-start gap-3 rounded-xl border border-slate-200 bg-white p-4">
  <span aria-hidden="true" className={complete?"flex size-8 shrink-0 items-center justify-center rounded-full bg-emerald-100 font-bold text-emerald-800":"flex size-8 shrink-0 items-center justify-center rounded-full bg-slate-100 font-bold text-slate-700"}>{complete?"✓":number}</span>
  <div className="min-w-0"><p className="font-semibold text-slate-900">{title}</p><p className="mt-1 text-sm leading-5 text-slate-600">{detail}</p></div>
 </div>;
}
function PublicationOverview({c,now}:{c:Controls;now:number}){
 const ready=publicationReadiness(c,now);
 const publishedText=ready.published?(c.publication?.currentRevision?"Publication enregistrée":"Publication antérieure · révision modifiée"):ready.withdrawn?"Publication retirée":"Non publié";
 return <>
  <div className="sn-card p-5 md:p-6">
   <div className="flex flex-wrap items-start justify-between gap-4">
    <div><p className="text-xs font-bold uppercase tracking-widest text-indigo-700">Dossier pilote</p><h2 className="mt-2 text-xl font-extrabold text-slate-950">{c.schoolName}</h2><p className="mt-1 text-sm text-slate-600">{c.className} · {c.schoolYear} · {c.periodName}</p></div>
    <span className={ready.published&&c.publication?.currentRevision?"rounded-full bg-emerald-100 px-3 py-2 text-sm font-semibold text-emerald-900":"rounded-full bg-amber-100 px-3 py-2 text-sm font-semibold text-amber-950"}>{publishedText}</span>
   </div>
   <div className="mt-5 grid gap-3 sm:grid-cols-3">
    <div className="rounded-xl bg-slate-50 p-3"><p className="text-xs font-medium text-slate-500">Dossier pédagogique</p><p className="mt-1 font-bold text-slate-900">{states[c.state]}</p></div>
    <div className="rounded-xl bg-slate-50 p-3"><p className="text-xs font-medium text-slate-500">Révision actuelle</p><p className="mt-1 font-bold text-slate-900">{c.revision}</p></div>
    <div className="rounded-xl bg-slate-50 p-3"><p className="text-xs font-medium text-slate-500">PDF visé</p><p className="mt-1 font-bold text-slate-900">{c.document?size(c.document.bytes):"À vérifier"}</p></div>
   </div>
  </div>
  <section className="sn-card space-y-4 p-5 md:p-6" aria-label="Étapes de publication">
   <h2 className="text-lg font-extrabold text-slate-900">Suivi de la publication</h2>
   <div className="grid gap-3 sm:grid-cols-2">
    <Step number={1} title="Bulletin approuvé et PDF visé" complete={ready.approved} detail={ready.approved?"PDF et visa enregistrés pour la révision actuelle.":"Terminez l’approbation, la génération du PDF et le visa administratif."}/>
    <Step number={2} title="Autorisation de publication" complete={ready.authorized} detail={ready.authorized?"Accord enregistré pour cette révision ; les droits seront revérifiés.":c.authorization?.status==="authorization_cancelled"?"Autorisation annulée.":"Autorisation actuelle nécessaire."}/>
    <Step number={3} title="Demande de publication" complete={ready.requested||!!ready.published&&!!c.publication?.currentRevision} detail={ready.published&&c.publication?.currentRevision?"Demande traitée lors de la publication.":ready.requested&&c.request?"Demande enregistrée, valable jusqu’au "+date(c.request.expiresAt)+".":c.request?"Demande expirée ou à renouveler.":"En attente de la demande du responsable habilité."}/>
    <Step number={4} title="Publication enregistrée" complete={!!ready.published&&!!c.publication?.currentRevision} detail={ready.published?"Accès des destinataires de test soumis à leurs droits à chaque téléchargement.":ready.withdrawn?"Le retrait est enregistré.":"Le bulletin reste non publié."}/>
   </div>
   {ready.newRevisionRequired&&<p role="status" className="rounded-lg bg-amber-50 p-3 text-sm text-amber-950">Ce bulletin a été retiré. Une nouvelle révision et de nouveaux accords sont nécessaires avant toute nouvelle publication.</p>}
   {ready.published&&!c.publication?.currentRevision&&<p role="status" className="rounded-lg bg-amber-50 p-3 text-sm text-amber-950">Le dossier a changé depuis sa publication. Le responsable habilité doit retirer la publication antérieure avant de poursuivre.</p>}
  </section>
 </>;
}

function PublicationManager({viewer}:{viewer:PilotViewer}){
 const [tick,setTick]=useState(0),[load,setLoad]=useState<LoadResult<ControlResult>|null>(null);
 const [selected,setSelected]=useState<PublicationAction|null>(null),[reason,setReason]=useState(""),[confirmed,setConfirmed]=useState(false);
 const [busy,setBusy]=useState(false),[feedback,setFeedback]=useState<Feedback|null>(null),[now,setNow]=useState(()=>Date.now());
 const lifetime=useRef<AbortController|null>(null),running=useRef(false);
 useEffect(()=>{const c=new AbortController();lifetime.current=c;return()=>{c.abort();};},[]);
 useEffect(()=>{
  const c=new AbortController();
  void readPublicationControls(viewer,c.signal).then(value=>{if(!c.signal.aborted)setLoad({tick,value,error:null});}).catch(e=>{if(!c.signal.aborted)setLoad({tick,value:null,error:publicationUiError(e)});});
  return()=>c.abort();
 },[viewer,tick]);
 useEffect(()=>{const timer=window.setInterval(()=>setNow(Date.now()),15000);return()=>clearInterval(timer);},[]);
 const loaded=load?.tick===tick?load:null;
 const controls=loaded?.value?.available?loaded.value:null;
 const ready=controls?publicationReadiness(controls,now):null;
 const available=ready?ACTIONS.filter(a=>ready.actions[a]):[];
 const needsReason=selected==="cancel"||selected==="withdraw";
 const canConfirm=!!controls&&!!selected&&available.includes(selected)&&confirmed&&(!needsReason||reason.trim().length>=5&&reason.trim().length<=2000)&&!busy;
 function resetChoice(){setSelected(null);setReason("");setConfirmed(false);}
 function refresh(){if(running.current)return;resetChoice();setFeedback(null);setNow(Date.now());setTick(n=>n+1);}
 function choose(action:PublicationAction){if(running.current)return;setSelected(action);setReason("");setConfirmed(false);setFeedback(null);}
 async function submit(){
  const signal=lifetime.current?.signal;
  if(!controls||!selected||!canConfirm||running.current||!signal||signal.aborted)return;
  const action=selected,why=reason;
  running.current=true;setBusy(true);setFeedback(null);
  try{
   await executePublication(viewer,controls,action,why,signal);
   if(!signal.aborted)setFeedback({kind:"success",message:actionSuccess[action]});
  }catch(e){
   if(!signal.aborted)setFeedback({kind:"error",message:publicationUiError(e)});
  }finally{
   running.current=false;
   if(!signal.aborted){setBusy(false);resetChoice();setNow(Date.now());setTick(n=>n+1);}
  }
 }
 return <main className="space-y-5 pb-12">
  <PageHeader title="Publication des bulletins" description="Suivez les étapes et réalisez uniquement les opérations pour lesquelles vous êtes habilité." back="/app/school/report-readiness" backLabel="← Préparation des bulletins"/>
  <aside className="rounded-xl border border-amber-200 bg-amber-50 p-4 text-sm leading-6 text-amber-950">Ce pilote concerne un seul bulletin fictif. Aucun document administratif réel n’est diffusé. Les fonctions disponibles dépendent de vos habilitations sur le serveur.</aside>
  <div className="flex flex-wrap items-center justify-between gap-3"><h2 className="text-lg font-extrabold text-slate-900">État du dossier</h2><button type="button" className="sn-btn-ghost" disabled={busy||!loaded} onClick={refresh}>Actualiser l’état du bulletin</button></div>
  <Notice feedback={feedback}/>
  {!loaded&&<p role="status" className="sn-card p-5 text-sm text-slate-600">Chargement de l’état et de vos habilitations…</p>}
  {loaded?.error&&<p role="alert" className="sn-card p-5 text-sm text-rose-800">{loaded.error}</p>}
  {loaded?.value?.available===false&&<p role="status" className="sn-card p-5 text-sm text-slate-700">Aucune opération de publication ne vous est actuellement attribuée.</p>}
  {controls&&ready&&<>
   <PublicationOverview c={controls} now={now}/>
   <section className="sn-card space-y-4 p-5 md:p-6" aria-label="Actions autorisées">
    <h2 className="text-lg font-extrabold text-slate-900">Actions disponibles</h2>
    {available.length===0?<p className="text-sm text-slate-600">Aucune action disponible à cette étape. Attendez que le responsable habilité termine l’étape précédente, ou actualisez les informations.</p>:<div className="flex flex-wrap gap-2">{available.map(a=><button type="button" key={a} className={selected===a?"sn-btn-primary":"sn-btn-ghost"} aria-pressed={selected===a} disabled={busy} onClick={()=>choose(a)}>{ACTION_LABELS[a]}</button>)}</div>}
    {selected&&available.includes(selected)&&<div className="space-y-4 rounded-xl border border-indigo-200 bg-indigo-50/50 p-4">
     <div><h3 className="font-bold text-slate-950">{ACTION_LABELS[selected]}</h3><p className="mt-1 text-sm leading-6 text-slate-700">{actionHelp[selected]}</p><p className="mt-2 text-xs font-semibold text-slate-600">Révision concernée : {selected==="cancel"?controls.authorization?.revision:selected==="withdraw"?controls.publication?.revision:controls.revision}</p></div>
     {needsReason&&<label className="block text-sm font-semibold text-slate-800">Motif obligatoire<textarea className="mt-2 w-full rounded-lg border border-slate-300 bg-white p-3 text-sm" rows={3} maxLength={2000} value={reason} disabled={busy} onChange={e=>{setReason(e.target.value);setConfirmed(false);}} placeholder="Indiquez la raison de cette décision (5 caractères minimum)."/></label>}
     <label className="flex items-start gap-3 text-sm text-slate-800"><input type="checkbox" className="mt-1 size-4" checked={confirmed} disabled={busy} onChange={e=>setConfirmed(e.target.checked)}/><span>Je confirme cette décision pour le bulletin de test indiqué.</span></label>
     <div className="flex flex-wrap gap-2"><button type="button" className={selected==="withdraw"||selected==="cancel"?"rounded-lg bg-rose-700 px-4 py-2 text-sm font-semibold text-white disabled:opacity-50":"sn-btn-primary"} disabled={!canConfirm} onClick={()=>void submit()}>{busy?"Enregistrement en cours…":"Confirmer : "+ACTION_LABELS[selected].toLocaleLowerCase("fr-FR")}</button><button type="button" className="sn-btn-ghost" disabled={busy} onClick={resetChoice}>Retour</button></div>
    </div>}
   </section>
  </>}
 </main>;
}
function FamilyBulletins({viewer,role}:{viewer:PilotViewer;role:"parent"|"student"}){
 const [tick,setTick]=useState(0),[load,setLoad]=useState<LoadResult<PilotDocument[]>|null>(null),[busy,setBusy]=useState(false),[feedback,setFeedback]=useState<Feedback|null>(null);
 const lifetime=useRef<AbortController|null>(null),running=useRef(false),urls=useRef(new Map<string,number>());
 useEffect(()=>{
  const controller=new AbortController(),owned=urls.current;lifetime.current=controller;
  return()=>{controller.abort();for(const [url,timer] of owned){clearTimeout(timer);URL.revokeObjectURL(url);}owned.clear();};
 },[]);
 useEffect(()=>{
  const c=new AbortController();
  void readPublishedDocuments(viewer,role,c.signal).then(value=>{if(!c.signal.aborted)setLoad({tick,value,error:null});}).catch(e=>{if(!c.signal.aborted)setLoad({tick,value:null,error:publicationUiError(e)});});
  return()=>c.abort();
 },[viewer,role,tick]);
 const loaded=load?.tick===tick?load:null,docs=loaded?.value??null;
 function refresh(){if(running.current)return;setFeedback(null);setTick(n=>n+1);}
 async function download(doc:PilotDocument){
  const signal=lifetime.current?.signal;if(running.current||!signal||signal.aborted)return;
  running.current=true;setBusy(true);setFeedback(null);
  try{
   const blob=await downloadPublishedDocument(viewer,role,doc,signal);
   if(signal.aborted)return;
   const url=URL.createObjectURL(blob),link=document.createElement("a");
   const timer=window.setTimeout(()=>{URL.revokeObjectURL(url);urls.current.delete(url);},30000);urls.current.set(url,timer);
   link.href=url;link.download="SCHOOLNET-Bulletin-specimen-R"+doc.revision+".pdf";
   document.body.appendChild(link);try{link.click();}finally{link.remove();}
   setFeedback({kind:"success",message:"Téléchargement du bulletin de test lancé. Le document a été vérifié."});
  }catch(e){if(!signal.aborted){setFeedback({kind:"error",message:publicationUiError(e)});setTick(n=>n+1);}}
  finally{running.current=false;if(!signal.aborted)setBusy(false);}
 }
 return <main className="space-y-5 pb-12">
  <PageHeader title={role==="parent"?"Bulletins publiés de mes enfants":"Mes bulletins publiés"} description="Retrouvez les documents mis à votre disposition et téléchargez-les en toute confidentialité." back={role==="parent"?"/app/parent/report-cards":"/app/student/report-cards"} backLabel="← Mes bulletins existants"/>
  <aside className="rounded-xl border border-amber-200 bg-amber-50 p-4 text-sm leading-6 text-amber-950">Espace de test : seuls les spécimens explicitement autorisés pour votre compte sont visibles. Les bulletins habituels restent dans votre espace existant.</aside>
  <div className="flex flex-wrap items-center justify-between gap-3"><h2 className="text-lg font-extrabold text-slate-900">Bulletins disponibles {docs?"("+docs.length+")":""}</h2><button type="button" className="sn-btn-ghost" disabled={busy||!loaded} onClick={refresh}>Actualiser mes bulletins</button></div>
  <Notice feedback={feedback}/>
  {!loaded&&<p role="status" className="sn-card p-6 text-sm text-slate-600">Recherche des bulletins disponibles…</p>}
  {loaded?.error&&<p role="alert" className="sn-card p-6 text-sm text-rose-800">{loaded.error}</p>}
  {docs?.length===0&&<div className="sn-card p-8 text-center"><span aria-hidden="true" className="text-3xl">📄</span><h3 className="mt-3 text-lg font-extrabold text-slate-900">Aucun bulletin de test disponible</h3><p className="mt-2 text-sm text-slate-600">Les documents publiés et toujours autorisés apparaîtront ici.</p></div>}
  {docs?.map(doc=><article key={doc.publicationId} className="sn-card overflow-hidden border-l-4 border-l-indigo-600 p-5 md:p-6">
   <div className="flex flex-wrap items-start justify-between gap-4">
    <div className="min-w-0 flex-1"><span className="rounded-full bg-emerald-100 px-3 py-1 text-xs font-semibold text-emerald-900">Disponible · spécimen</span><h3 className="mt-3 break-words text-xl font-extrabold text-slate-950">Bulletin du premier trimestre</h3><p className="mt-2 text-sm text-slate-600">{doc.schoolName} · {doc.className}</p><p className="mt-1 text-sm text-slate-600">Année scolaire {doc.schoolYear} · Révision {doc.revision}</p></div>
    <div className="text-sm font-semibold text-slate-700">PDF · {size(doc.bytes)}</div>
   </div>
   <div className="mt-5 flex flex-wrap items-center justify-between gap-3 border-t border-slate-100 pt-5"><p className="text-xs text-slate-600">Vos droits et le contenu du fichier sont revérifiés avant téléchargement.</p><button type="button" className="sn-btn-primary" disabled={busy} onClick={()=>void download(doc)}>{busy?"Vérification en cours…":"Télécharger le bulletin"}</button></div>
  </article>)}
 </main>;
}
export default function HostedPublicationPilotPage({viewerRole}:{viewerRole:PilotRole}){
 const {user,loading}=useAuth();
 if(loading||!user||!canOpenPublicationPilot(user,viewerRole))return <p role="status" className="sn-card p-5">Accès au pilote indisponible.</p>;
 // A real identity or role change destroys the previous view, including its
 // selections, binary object URLs and asynchronous requests.
 const key=user.id+"|"+viewerRole;
 return viewerRole==="school_admin"?<PublicationManager key={key} viewer={user}/>:<FamilyBulletins key={key} viewer={user} role={viewerRole}/>;
}
