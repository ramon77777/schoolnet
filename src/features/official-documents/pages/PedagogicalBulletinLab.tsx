import {useEffect,useRef,useState} from "react";
import {useAuth} from "@/lib/auth/AuthProvider";
import {S4D3L_SCHOOLS} from "../lib/schoolBulletinLocalLabGuard";
import {readCoordinationRoster,readCoordinationPreview} from "../lib/pedagogicalBulletinDraftApi";
import {formatDraftScore,type DraftRoster,type CoordinationPreview} from "../lib/pedagogicalBulletinDraftModel";
import {isPedagogicalLab,readPedagogicalLabCase,actPedagogicalLab,pedagogicalLabError,readVisaControls,authorizeVisa,readEmissionControls,executeEmission} from "../lib/pedagogicalBulletinLabApi";
import type {PedagogicalCaseRead,PedagogicalDecision,VisaControls,EmissionControls} from "../lib/pedagogicalBulletinLabModel";
import {DraftEditor} from "../components/PedagogicalBulletinDraftPanels";

const a=S4D3L_SCHOOLS[0];
const scope={schoolId:a.id,schoolYearId:a.schoolYearId,classId:a.classId,periodId:a.periodId};
const ownSubjects=["00000000-0000-4000-8000-000000000050","00000000-0000-4000-8000-000000000051"];
const labels:Record<string,string>={submitted:"Soumis",correction_requested:"Correction demandée",refused:"Refusé",approved:"Approuvé — non publié",authorized_for_publication:"Visé — autorisé, non publié",publication_authorized:"Visa administratif de laboratoire",published:"Publié — spécimen",withdrawn:"Retiré",publication_executed:"Publication",publication_revoked:"Retrait",case_opened:"Dossier créé",review_submitted:"Soumission",revision_started:"Nouvelle révision",approval_granted:"Approbation",approval_refused:"Refus"};
type Action="submit"|"resubmit"|"visa"|PedagogicalDecision;
type EmissionAction="prepare"|"preview"|"publish"|"withdraw";

export default function PedagogicalBulletinLab(){
 const {user,loading}=useAuth();
 if(loading)return <p role="status">Vérification de la session…</p>;
 if(!isPedagogicalLab()||!user?.id||user.isDemo||!["teacher","school_admin"].includes(user.role))return <p role="alert">Laboratoire pédagogique désactivé.</p>;
 return <Workspace key={user.id} teacher={user.role==="teacher"} viewerId={user.id}/>;
}
function Workspace({teacher,viewerId}:{teacher:boolean;viewerId:string}){
 const [roster,setRoster]=useState<DraftRoster|null>(null);
 const [error,setError]=useState("");
 const [student,setStudent]=useState("");
 const [revision,setRevision]=useState(0);
 useEffect(()=>{
  let active=true;
  void readCoordinationRoster(scope).then(r=>{if(active)setRoster(r);}).catch(()=>{if(active)setError("Classe fictive non autorisée ou mandat absent.");});
  return()=>{active=false;};
 },[revision]);
 return <main className="space-y-5 pb-10">
  <header className="sn-card bg-gradient-to-r from-white via-blue-50 to-indigo-100 p-6">
   <p className="text-xs font-bold tracking-widest text-indigo-700">SCHOOLNET V2 · S4-G.5-C · LABORATOIRE EXCLUSIVEMENT</p>
   <h1 className="mt-2 text-2xl font-extrabold">Constitution, visa et publication des bulletins</h1>
   <p className="mt-2 text-sm text-slate-600">Établissement fictif A · Classe fictive A · Trimestre fictif. Uniquement des spécimens non officiels et des comptes fictifs.</p>
   <button type="button" className="sn-btn-ghost mt-3" onClick={()=>{setRoster(null);setError("");setStudent("");setRevision(n=>n+1);}}>Actualiser les habilitations</button>
  </header>
  <section className="sn-card space-y-4 p-5">
   {error?<p role="alert" className="text-red-700">{error}</p>:!roster?<p role="status">Chargement des élèves fictifs…</p>:<>
    <label className="block text-sm font-semibold">Élève
     <select className="sn-input mt-1 w-full" value={student} onChange={e=>setStudent(e.target.value)}>
      <option value="">Sélectionner un élève</option>{roster.students.map(r=><option key={r.studentId} value={r.studentId}>{r.studentName}</option>)}
     </select>
    </label>
    {roster.students.some(r=>r.studentId===student)&&<Detail key={student+"|"+revision} student={student} teacher={teacher} viewerId={viewerId}/>}
   </>}
  </section>
 </main>;
}
function Detail({student,teacher,viewerId}:{student:string;teacher:boolean;viewerId:string}){
 const [live,setLive]=useState<CoordinationPreview|null>(null);
 const [data,setData]=useState<PedagogicalCaseRead|null>(null);
 const [visa,setVisa]=useState<VisaControls|null>(null);
 const [emission,setEmission]=useState<EmissionControls|null>(null);
 const [preview,setPreview]=useState<{url:string;version:number}|null>(null);
 const mounted=useRef(false);
 useEffect(()=>{mounted.current=true;return()=>{mounted.current=false;};},[]);
 useEffect(()=>()=>{if(preview)URL.revokeObjectURL(preview.url);},[preview]);
 const [revision,setRevision]=useState(0);
 const [error,setError]=useState("");
 const [message,setMessage]=useState("");
 const [busy,setBusy]=useState(false);
 const [reason,setReason]=useState("");
 useEffect(()=>{
  let active=true;
  void Promise.all([readCoordinationPreview(scope,student),readPedagogicalLabCase(scope,student)]).then(async ([l,d])=>{
   const controls=!teacher&&d.case?await Promise.all([readVisaControls(scope,student,d.case),readEmissionControls(scope,student,d.case)]):null;
   if(active){setLive(l);setData(d);setVisa(controls?.[0]??null);setEmission(controls?.[1]??null);setError("");}
  }).catch(e=>{if(active){setLive(null);setData(null);setVisa(null);setEmission(null);setError(pedagogicalLabError(e));}});
  return()=>{active=false;};
 },[student,revision,teacher]);
 const reload=()=>{setLive(null);setData(null);setVisa(null);setEmission(null);setPreview(null);setError("");setRevision(n=>n+1);};
 const row=data?.case??null;
 const missing=live?.subjects.filter(s=>!live.comments.some(c=>c.subjectId===s.subjectId))??[];
 const general=Boolean(live?.comments.some(c=>c.subjectId===null));
 const complete=Boolean(live?.state==="ready"&&missing.length===0&&general);
 const canSubmit=Boolean(data?.canSubmit&&teacher&&complete&&(!row||["correction_requested","refused"].includes(row.state)));
 const canDecide=Boolean(!teacher&&data?.canDecide&&row?.state==="submitted");
 const canCorrect=Boolean(!teacher&&data?.canDecide&&row&&["submitted","approved","authorized_for_publication"].includes(row.state));
 const canVisa=Boolean(!teacher&&row&&visa?.canAuthorize&&visa.caseId===row.caseId&&visa.version===row.version);
 async function run(action:Action){
  if(busy||!data||(action==="visa"?!canVisa:action==="correction_requested"?!canCorrect:["submit","resubmit"].includes(action)?!canSubmit:!canDecide))return;
  const why=action==="correction_requested"||action==="approval_refused"?reason.trim():null;
  if(why!==null&&why.length<5){setMessage("Un motif d'au moins 5 caractères est obligatoire.");return;}
  if(!window.confirm(action==="visa"?"Autoriser cette révision et cette empreinte PDF dans le laboratoire ? Ce visa ne constitue ni une signature ni une publication.":"Confirmer cette action sur le dossier fictif enregistré ?"))return;
  setBusy(true);setMessage("");setError("");
  try{
   if(action==="visa"){
    if(!row||!visa)throw new Error("Visa indisponible.");
    await authorizeVisa(scope,student,row,visa,crypto.randomUUID());
   }else await actPedagogicalLab(scope,student,row,action,why,crypto.randomUUID());
   setReason("");setMessage("Opération confirmée par le serveur. Aucune publication.");reload();
  }catch(e){setMessage(pedagogicalLabError(e));reload();}
  finally{setBusy(false);}
 }
 async function emit(action:EmissionAction){
  if(busy||teacher||!row||!emission)return;
  const why=reason.trim();
  if(action==="withdraw"&&why.length<5){setMessage("Motif de retrait obligatoire.");return;}
  if(action==="publish"&&!window.confirm("Publier ce spécimen aux comptes fictifs autorisés ?"))return;
  if(action==="withdraw"&&!window.confirm("Retirer ce bulletin et bloquer les nouveaux téléchargements ?"))return;
  setBusy(true);setMessage("");setPreview(null);
  try{
   const blob=await executeEmission(scope,student,row,emission,viewerId,action,why,crypto.randomUUID());
   if(!mounted.current)return;
   if(blob){setPreview({url:URL.createObjectURL(blob),version:row.version});setMessage("PDF vérifié. Ouvrez le spécimen ci-dessous.");}
   else{setReason("");setMessage(action==="prepare"?"PDF privé préparé.":action==="publish"?"Spécimen publié aux familles autorisées.":"Bulletin retiré.");reload();}
  }catch(e){if(mounted.current){setMessage(pedagogicalLabError(e));reload();}}
  finally{if(mounted.current)setBusy(false);}
 }
 return <div className="space-y-4">
  <div className="flex flex-wrap justify-between gap-2"><h2 className="font-bold">Dossier pédagogique</h2><button type="button" disabled={busy} className="sn-btn-ghost" onClick={reload}>Actualiser le dossier</button></div>
  {error&&<p role="alert" className="text-red-700">{error}</p>}
  {!live||!data?<p role="status">{error?"Dossier indisponible.":"Chargement…"}</p>:<>
   <div className="rounded-xl border p-4 space-y-2"><h3 className="font-semibold">Données pédagogiques actuelles — modifiables par leurs auteurs</h3>
    <p>{live.studentName} · Moyenne générale : <strong>{formatDraftScore(live.averageOn20)} / 20</strong></p>
    <p className="text-sm">{complete?"Résultats et appréciations complets pour la politique fictive.":"Dossier incomplet : "+[...missing.map(s=>s.subjectName),...(!general?["Appréciation générale"]:[]),...(live.state!=="ready"?["Résultats"]:[])].join(", ")}</p>
    {live.subjects.map(s=><div key={s.subjectId} className="border-t pt-2"><strong>{s.subjectName} · {formatDraftScore(s.averageOn20)}/20</strong>
     {live.comments.filter(c=>c.subjectId===s.subjectId).map(c=><p key={c.id} className="text-sm whitespace-pre-wrap break-words">{c.authorName} — {c.body}</p>)}
    </div>)}
    <p className="text-sm">{live.comments.filter(c=>c.subjectId===null).map(c=>c.body).join(" · ")||"Synthèse non renseignée"}</p>
   </div>
   {teacher&&live.canEditGeneral&&<details className="rounded-xl border p-4"><summary className="cursor-pointer font-semibold">Modifier mes appréciations enregistrées</summary><div className="mt-3 space-y-3">
    {live.subjects.filter(s=>ownSubjects.includes(s.subjectId)).map(s=><div key={s.subjectId}><h4 className="font-semibold mb-2">{s.subjectName}</h4><DraftEditor scope={scope} studentId={student} subjectId={s.subjectId} onSaved={reload}/></div>)}
    <DraftEditor scope={scope} studentId={student} subjectId={null} onSaved={reload}/>
   </div></details>}
   <section className="rounded-xl border border-indigo-100 bg-indigo-50/30 p-4 space-y-3">
    <h3 className="font-bold">Version soumise — figée</h3>
    {row?<><p><strong>Révision {row.documentRevision} · {labels[row.state]}</strong> · Moyenne {formatDraftScore(row.snapshot.averageOn20)}/20</p>
     <div className="overflow-x-auto"><table className="w-full text-sm text-left"><thead><tr><th className="p-2">Matière</th><th className="p-2">Coef.</th><th className="p-2">Moyenne</th><th className="p-2">Appréciations figées</th></tr></thead><tbody>
     {row.snapshot.subjects.map(s=><tr key={s.subjectId} className="border-t"><th className="p-2">{s.subjectName}</th><td className="p-2">{s.coefficient??"—"}</td><td className="p-2">{formatDraftScore(s.averageOn20)}</td><td className="p-2">{row.snapshot.comments.filter(c=>c.subjectId===s.subjectId).map(c=><p key={c.id} className="whitespace-pre-wrap break-words">{c.authorName} — {c.body}</p>)}</td></tr>)}
     </tbody></table></div>
     <div><strong>Appréciation générale figée</strong>{row.snapshot.comments.filter(c=>c.subjectId===null).map(c=><p key={c.id} className="whitespace-pre-wrap break-words">{c.authorName} — {c.body}</p>)}</div>
     <details><summary className="cursor-pointer font-semibold">Historique des décisions ({row.history.length})</summary>{row.history.map(e=><div key={e.version} className="mt-2 border-t pt-2 text-sm"><strong>{e.version}. {labels[e.action]??e.action}</strong> · {e.authorName}<p>{new Date(e.createdAt).toLocaleString("fr-FR")}</p>{e.reason&&<p className="whitespace-pre-wrap break-words">{e.reason}</p>}</div>)}</details>
    </>:<p>Aucun bulletin soumis.</p>}
    {canSubmit&&<button type="button" className="sn-btn-primary" disabled={busy} onClick={()=>void run(row?"resubmit":"submit")}>{row?"Soumettre la nouvelle révision":"Constituer et soumettre le bulletin"}</button>}
    {(canDecide||canCorrect)&&<div className="space-y-2">
     <label className="block text-sm font-semibold">Motif de correction ou de refus<textarea className="sn-input mt-1 w-full" value={reason} maxLength={2000} disabled={busy} onChange={e=>setReason(e.target.value)}/></label>
     <div className="flex flex-wrap gap-2">{canDecide&&<button className="sn-btn-primary" type="button" disabled={busy} onClick={()=>void run("approval_granted")}>Approuver la version</button>}
      {canCorrect&&<button className="sn-btn-ghost" type="button" disabled={busy||reason.trim().length<5} onClick={()=>void run("correction_requested")}>{row?.state==="submitted"?"Demander une correction":"Renvoyer en correction (annule le visa actif)"}</button>}
      {canDecide&&<button className="sn-btn-ghost" type="button" disabled={busy||reason.trim().length<5} onClick={()=>void run("approval_refused")}>Refuser</button>}</div>
    </div>}
    {!teacher&&visa&&row&&["approved","authorized_for_publication"].includes(row.state)&&<section className="rounded-xl border bg-white p-4 space-y-2">
     <h3 className="font-bold">Visa administratif — laboratoire</h3>
     {visa.pdf?<><p className="text-sm">PDF privé préparé · Révision {visa.documentRevision} · {visa.pdf.bytes} octets</p>
      <p className="text-xs break-all font-mono">SHA-256 : {visa.pdf.sha256}</p>
      {row.state==="approved"&&!visa.sourceReady&&<p role="alert" className="text-amber-800">Sources ou habilitations non conformes. Une correction peut être nécessaire.</p>}
     </>:<p className="text-sm">PDF privé non disponible pour cette révision.</p>}
     {canVisa&&<button className="sn-btn-primary" type="button" disabled={busy} onClick={()=>void run("visa")}>Viser et autoriser la publication (test)</button>}
     {row.state==="authorized_for_publication"&&<p className="text-sm text-emerald-700">Visa enregistré. Publication distincte requise.</p>}
     <p className="text-xs text-slate-600">Visa de test lié à l'empreinte du PDF. Aucun cachet ni signature électronique officielle.</p>
    </section>}
    {!teacher&&row&&emission&&<section className="rounded-xl border border-slate-200 bg-white p-4 space-y-3">
     <h3 className="font-bold">PDF et diffusion contrôlée</h3>
     <p className="text-sm text-slate-600">{emission.pdf?"PDF privé enregistré · Révision "+emission.documentRevision:"PDF privé non préparé."}</p>
     {emission.canPrepare&&<button type="button" className="sn-btn-primary" disabled={busy} onClick={()=>void emit("prepare")}>Préparer le PDF privé</button>}
     {emission.canPreview&&<button type="button" className="sn-btn-ghost" disabled={busy} onClick={()=>void emit("preview")}>Vérifier et consulter le PDF</button>}
     {preview&&preview.version===row.version&&<div className="flex flex-wrap gap-3 rounded-lg bg-slate-50 p-3"><a className="sn-btn-primary" href={preview.url} target="_blank" rel="noopener noreferrer">Ouvrir le spécimen PDF</a><button className="sn-btn-ghost" type="button" onClick={()=>setPreview(null)}>Fermer l’aperçu</button></div>}
     {emission.canPublish&&<button type="button" className="sn-btn-primary" disabled={busy} onClick={()=>void emit("publish")}>Publier aux familles (test)</button>}
     {emission.canWithdraw&&<div className="space-y-2"><label className="block text-sm font-semibold">Motif du retrait<textarea className="sn-input mt-1 w-full" value={reason} maxLength={2000} disabled={busy} onChange={e=>setReason(e.target.value)}/></label><button type="button" className="sn-btn-ghost text-red-700" disabled={busy||reason.trim().length<5} onClick={()=>void emit("withdraw")}>Retirer le bulletin</button></div>}
     {emission.publishedAt&&<p className="text-sm">Publié le {new Date(emission.publishedAt).toLocaleString("fr-FR")}</p>}
     {emission.withdrawnAt&&<p className="text-sm font-semibold text-amber-800">Retiré le {new Date(emission.withdrawnAt).toLocaleString("fr-FR")} — nouveaux téléchargements bloqués.</p>}
     {!emission.canPrepare&&!emission.canPreview&&!emission.canPublish&&!emission.canWithdraw&&<p className="text-sm">Aucune commande PDF ou diffusion disponible pour ce compte et cet état.</p>}
     <p className="text-xs text-slate-600">Publication de laboratoire uniquement. Les copies déjà téléchargées ne peuvent pas être révoquées.</p>
    </section>}
    <p className="text-xs text-slate-600">Seules les données déjà enregistrées sont soumises. L’approbation et le visa ne publient pas automatiquement.</p>
   </section>
  </>}
  {message&&<p role="status" className="text-sm">{message}</p>}
 </div>;
}
