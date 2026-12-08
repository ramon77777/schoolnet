import {useEffect,useState} from "react";
import HostedProfessionalPanel from "./HostedProfessionalPanel";
import {bulletinReference} from "../lib/hostedBulletinAutomation";
import {readHostedProfessional,submitHostedProfessional} from "../lib/hostedProfessionalApi";
import {type ProfessionalReadiness} from "../lib/hostedProfessionalModel";
import HostedBulletinPdfPanel from "./HostedBulletinPdfPanel";
import HostedBulletinRankingPanel from "./HostedBulletinRankingPanel";
import HostedSubjectVisaPanel from "./HostedSubjectVisaPanel";
import HostedCouncilPanel from "./HostedCouncilPanel";
import HostedIdentityAttendancePanel from "./HostedIdentityAttendancePanel";
import {type DraftScope,type CoordinationPreview,formatDraftScore} from "../lib/pedagogicalBulletinDraftModel";
import {type PedagogicalCaseRead,type PedagogicalDecision} from "../lib/pedagogicalBulletinLabModel";
import {readPilotCase,actPilot,activatePilot,pilotError} from "../lib/pedagogicalBulletinPilotApi";
const labels:Record<string,string>={submitted:"Soumis",correction_requested:"Correction demandée",refused:"Refusé",approved:"Approuvé — non publié",case_opened:"Dossier créé",review_submitted:"Soumission",revision_started:"Nouvelle révision",approval_granted:"Approbation",approval_refused:"Refus"};
type Action="activate"|"submit"|"resubmit"|PedagogicalDecision;
export default function HostedBulletinPilotPanel({scope,studentId,teacher,live}:{scope:DraftScope;studentId:string;teacher:boolean;live:CoordinationPreview}){
 const [data,setData]=useState<PedagogicalCaseRead|null>(null);
 const [error,setError]=useState("");
 const [message,setMessage]=useState("");
 const [reason,setReason]=useState("");
 const [busy,setBusy]=useState(false);
 const [revision,setRevision]=useState(0);
 const {schoolId,schoolYearId,classId,periodId}=scope;
 useEffect(()=>{
  let active=true;
  void readPilotCase({schoolId,schoolYearId,classId,periodId},studentId).then(r=>{if(active){setData(r);setError("");}}).catch(e=>{if(active){setData(null);setError(pilotError(e));}});
  return()=>{active=false;};
 },[schoolId,schoolYearId,classId,periodId,studentId,revision,live]);
 const row=data?.case??null;
 const [professional,setProfessional]=useState<ProfessionalReadiness|null>(null);
 const [professionalError,setProfessionalError]=useState("");
 const [ackUnknown,setAckUnknown]=useState(false);
 const [proofRefresh,setProofRefresh]=useState(0);
 useEffect(()=>{
  let active=true;
  if(row)void readHostedProfessional({schoolId,schoolYearId,classId,periodId},studentId,row).then(p=>{if(active){setProfessional(p);setProfessionalError("");}}).catch(()=>{if(active){setProfessional(null);setProfessionalError("Contrôle professionnel indisponible. Actualisez le dossier.");}});
  return()=>{active=false;};
 },[schoolId,schoolYearId,classId,periodId,studentId,row,proofRefresh]);
 const proof=professional&&row&&professional.caseId===row.caseId&&professional.version===row.version&&professional.documentRevision===row.documentRevision&&professional.schoolId===schoolId&&professional.periodId===periodId&&professional.classId===classId&&professional.studentId===studentId?professional:null;
 const refreshProof=()=>{setProfessional(null);setProfessionalError("");setAckUnknown(false);setProofRefresh(n=>n+1);};
 const missing=live.subjects.filter(s=>!live.comments.some(c=>c.subjectId===s.subjectId));
 const general=live.comments.some(c=>c.subjectId===null);
 const complete=live.state==="ready"&&missing.length===0&&general;
 const canActivate=Boolean(!teacher&&data&&!data.canDecide&&!row);
 const canSubmit=Boolean(teacher&&data?.canSubmit&&complete&&(!row||proof?.canSubmit&&(proof.attendanceState!=="no_sessions"||ackUnknown)));
 const canReview=Boolean(!teacher&&data?.canDecide&&row?.state==="submitted");
 const canDecide=Boolean(canReview&&row&&(row.documentRevision===1||proof?.frozenProfessional&&proof.state==="ready"&&proof.digest===proof.frozenDigest));
 const canCorrect=Boolean(!teacher&&data?.canDecide&&row&&["submitted","approved"].includes(row.state));
 const reload=()=>{setData(null);setError("");refreshProof();setRevision(n=>n+1);};
 async function run(action:Action){
  if(busy||!data)return;
  if(action==="activate"?!canActivate:action==="submit"||action==="resubmit"?!canSubmit:action==="correction_requested"?!canCorrect:action==="approval_refused"?!canReview:!canDecide)return;
  const why=action==="correction_requested"||action==="approval_refused"?reason.trim():null;
  if(why!==null&&why.length<5){setMessage("Un motif d’au moins 5 caractères est obligatoire.");return;}
  const question=action==="activate"?"Activer le pilote non officiel pour la 6e A / T1, désigner Yapi Bernard comme professeur principal et ouvrir les deux mandats de test pour 30 jours ?":action==="resubmit"?"Constituer la nouvelle révision professionnelle à partir des preuves contrôlées ?":action==="approval_granted"&&proof?.frozenDetails?.attendance.state==="no_sessions"?"Approuver ce spécimen à assiduité indéterminée, sans valeur administrative ni publication ?":"Confirmer cette action sur les données déjà enregistrées du bulletin pilote ?";
  if(!window.confirm(question))return;
  setBusy(true);setMessage("");
  try{
   if(action==="activate")await activatePilot(scope,studentId);
   else if(action==="resubmit"){if(!row||!proof)throw Error("Preuves indisponibles.");await submitHostedProfessional(scope,studentId,row,proof,proof.attendanceState==="no_sessions"&&ackUnknown,crypto.randomUUID());}
   else await actPilot(scope,studentId,row,action,why,crypto.randomUUID());
   setReason("");setMessage(action==="activate"?"Pilote activé. Le professeur principal peut maintenant préparer sa synthèse.":"Action enregistrée. Aucune publication.");reload();
  }catch(e){setMessage(pilotError(e));reload();}
  finally{setBusy(false);}
 }
 return <section className="rounded-xl border border-indigo-200 bg-indigo-50/30 p-4 space-y-4">
  <header className="flex flex-wrap items-start justify-between gap-2"><div><p className="text-xs font-bold text-indigo-700">S4-G.6-B2 · PILOTE SUPABASE PRINCIPAL</p><h3 className="font-bold text-lg">Constitution et révisions du bulletin</h3><p className="text-xs text-slate-600">6e A · T1 · dossier de test non officiel. Aucune diffusion.</p></div><button className="sn-btn-ghost" disabled={busy} type="button" onClick={reload}>Actualiser le dossier</button></header>
  {error?<p role="alert" className="text-red-700 text-sm">{error}</p>:!data?<p role="status">Vérification des habilitations…</p>:<>
   {canActivate&&<div className="rounded-lg bg-white border p-3 space-y-2"><p className="text-sm">Activation réservée au responsable de l’établissement pilote. Désignation de Yapi Bernard et mandats de soumission/décision pour 30 jours. Aucun droit de publication.</p><button type="button" className="sn-btn-primary" disabled={busy} onClick={()=>void run("activate")}>Activer le pilote des bulletins</button></div>}
   <div className="rounded-lg bg-white border p-3 text-sm"><strong>{complete?"Dossier pédagogique complet":"Dossier pédagogique à compléter"}</strong>
    {!complete&&<p>{[...(live.state!=="ready"?["Résultats incomplets"]:[]),...missing.map(s=>"Appréciation : "+s.subjectName),...(!general?["Appréciation générale"]:[])].join(" · ")}</p>}
   </div>
   <HostedBulletinRankingPanel key={[schoolId,schoolYearId,classId,periodId,studentId,revision].join("|")} scope={scope} studentId={studentId} subjects={live.subjects}/>
   <HostedSubjectVisaPanel key={schoolId+"|"+classId+"|"+periodId+"|"+studentId+"|"+revision} scope={scope} studentId={studentId} subjectId={null}/>
   <HostedIdentityAttendancePanel key={[schoolId,schoolYearId,classId,periodId,studentId,revision].join("|")} scope={scope} studentId={studentId}/>
   <HostedCouncilPanel key={schoolId+"|"+classId+"|"+periodId+"|"+studentId+"|"+revision} scope={scope} studentId={studentId} teacher={teacher} average={live.state==="ready"&&live.expectedSubjects>0&&live.readySubjects===live.expectedSubjects?live.averageOn20:null}/>
   {row&&<HostedProfessionalPanel current={proof} row={row} error={professionalError} teacher={teacher} ack={ackUnknown} onAck={setAckUnknown} onRefresh={refreshProof} busy={busy}/>}
   {row?<div className="rounded-lg bg-white border p-4 space-y-3">
    <p className="font-semibold">Révision {row.documentRevision} · {labels[row.state]}</p><p className="text-xs text-slate-600 break-all">Référence interne : {bulletinReference(row.caseId,row.documentRevision)}</p>
    <p className="text-sm">Moyenne générale figée : <strong>{formatDraftScore(row.snapshot.averageOn20)} / 20</strong></p>
    <p className="text-xs text-slate-600">La version soumise est distincte des données pédagogiques actuelles.</p>
    <div className="overflow-x-auto"><table className="w-full min-w-[540px] text-sm text-left"><thead><tr><th className="p-2">Matière</th><th className="p-2">Coef.</th><th className="p-2">Moyenne</th><th className="p-2">M*Coeff</th><th className="p-2">Appréciations figées</th></tr></thead><tbody>
    {row.snapshot.subjects.map(s=><tr key={s.subjectId} className="border-t"><th className="p-2">{s.subjectName}</th><td className="p-2">{s.coefficient??"—"}</td><td className="p-2">{formatDraftScore(s.averageOn20)}</td><td className="p-2">{formatDraftScore(s.averageOn20===null||s.coefficient===null?null:s.averageOn20*s.coefficient)}</td><td className="p-2">{row.snapshot.comments.filter(c=>c.subjectId===s.subjectId).map(c=><p key={c.id} className="whitespace-pre-wrap break-words">{c.authorName} — {c.body}</p>)}</td></tr>)}
    </tbody></table></div>
    <div><strong>Appréciation générale figée</strong>{row.snapshot.comments.filter(c=>c.subjectId===null).map(c=><p key={c.id} className="text-sm whitespace-pre-wrap break-words">{c.authorName} — {c.body}</p>)}</div>
    <details><summary className="cursor-pointer font-semibold">Historique ({row.history.length})</summary>{row.history.map(e=><div className="border-t mt-2 pt-2 text-sm" key={e.version}><strong>{labels[e.action]??e.action}</strong> · {e.authorName}<p>{new Date(e.createdAt).toLocaleString("fr-FR")}</p>{e.reason&&<p className="whitespace-pre-wrap break-words">{e.reason}</p>}</div>)}</details>
   </div>:<p className="text-sm">Aucun bulletin soumis.</p>}
   {!teacher&&row?.state==="approved"&&<HostedBulletinPdfPanel key={row.caseId+"|"+row.version} scope={scope} studentId={studentId} row={row}/>}
   {canSubmit&&<button type="button" className="sn-btn-primary" disabled={busy} onClick={()=>void run(row?"resubmit":"submit")}>{row?"Constituer et soumettre la révision professionnelle":"Constituer et soumettre le bulletin"}</button>}
   {(canReview||canCorrect)&&<div className="space-y-2">
    <label className="block text-sm font-semibold">Motif de correction ou de refus<textarea className="sn-input mt-1 w-full" maxLength={2000} disabled={busy} value={reason} onChange={e=>setReason(e.target.value)}/></label>
    <div className="flex flex-wrap gap-2">{canDecide&&<button className="sn-btn-primary" type="button" disabled={busy} onClick={()=>void run("approval_granted")}>Approuver la version</button>}
    {canCorrect&&<button className="sn-btn-ghost" type="button" disabled={busy||reason.trim().length<5} onClick={()=>void run("correction_requested")}>Demander une correction</button>}
    {canReview&&<button className="sn-btn-ghost" type="button" disabled={busy||reason.trim().length<5} onClick={()=>void run("approval_refused")}>Refuser</button>}</div>
   </div>}
  </>}
  {message&&<p role="status" className="text-sm">{message}</p>}
  <p className="text-xs text-slate-600">L’administration ne modifie ni les notes ni les appréciations. La soumission porte uniquement sur les données enregistrées. L’émission reste désactivée.</p>
 </section>;
}
