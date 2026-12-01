import {useEffect,useState} from "react";
import {useAuth} from "@/lib/auth/AuthProvider";
import {S4D3L_SCHOOLS} from "../lib/schoolBulletinLocalLabGuard";
import {readCoordinationRoster,readCoordinationPreview} from "../lib/pedagogicalBulletinDraftApi";
import {formatDraftScore,type DraftRoster,type CoordinationPreview} from "../lib/pedagogicalBulletinDraftModel";
import {isPedagogicalLab,readPedagogicalLabCase,actPedagogicalLab,pedagogicalLabError} from "../lib/pedagogicalBulletinLabApi";
import type {PedagogicalCaseRead,PedagogicalDecision} from "../lib/pedagogicalBulletinLabModel";
import {DraftEditor} from "../components/PedagogicalBulletinDraftPanels";

const a=S4D3L_SCHOOLS[0];
const scope={schoolId:a.id,schoolYearId:a.schoolYearId,classId:a.classId,periodId:a.periodId};
const ownSubjects=["00000000-0000-4000-8000-000000000050","00000000-0000-4000-8000-000000000051"];
const labels:Record<string,string>={submitted:"Soumis",correction_requested:"Correction demandée",refused:"Refusé",approved:"Approuvé — non publié",case_opened:"Dossier créé",review_submitted:"Soumission",revision_started:"Nouvelle révision",approval_granted:"Approbation",approval_refused:"Refus"};
type Action="submit"|"resubmit"|PedagogicalDecision;

export default function PedagogicalBulletinLab(){
 const {user,loading}=useAuth();
 if(loading)return <p role="status">Vérification de la session…</p>;
 if(!isPedagogicalLab()||!user?.id||user.isDemo||!["teacher","school_admin"].includes(user.role))return <p role="alert">Laboratoire pédagogique désactivé.</p>;
 return <Workspace key={user.id} teacher={user.role==="teacher"}/>;
}
function Workspace({teacher}:{teacher:boolean}){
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
   <p className="text-xs font-bold tracking-widest text-indigo-700">SCHOOLNET V2 · S4-G.4-B · LABORATOIRE EXCLUSIVEMENT</p>
   <h1 className="mt-2 text-2xl font-extrabold">Constitution et révisions des bulletins</h1>
   <p className="mt-2 text-sm text-slate-600">Établissement fictif A · Classe fictive A · Trimestre fictif. Aucun PDF officiel ni accès famille.</p>
   <button type="button" className="sn-btn-ghost mt-3" onClick={()=>{setRoster(null);setError("");setStudent("");setRevision(n=>n+1);}}>Actualiser les habilitations</button>
  </header>
  <section className="sn-card space-y-4 p-5">
   {error?<p role="alert" className="text-red-700">{error}</p>:!roster?<p role="status">Chargement des élèves fictifs…</p>:<>
    <label className="block text-sm font-semibold">Élève
     <select className="sn-input mt-1 w-full" value={student} onChange={e=>setStudent(e.target.value)}>
      <option value="">Sélectionner un élève</option>{roster.students.map(r=><option key={r.studentId} value={r.studentId}>{r.studentName}</option>)}
     </select>
    </label>
    {roster.students.some(r=>r.studentId===student)&&<Detail key={student+"|"+revision} student={student} teacher={teacher}/>}
   </>}
  </section>
 </main>;
}
function Detail({student,teacher}:{student:string;teacher:boolean}){
 const [live,setLive]=useState<CoordinationPreview|null>(null);
 const [data,setData]=useState<PedagogicalCaseRead|null>(null);
 const [revision,setRevision]=useState(0);
 const [error,setError]=useState("");
 const [message,setMessage]=useState("");
 const [busy,setBusy]=useState(false);
 const [reason,setReason]=useState("");
 useEffect(()=>{
  let active=true;
  void Promise.all([readCoordinationPreview(scope,student),readPedagogicalLabCase(scope,student)]).then(([l,d])=>{
   if(active){setLive(l);setData(d);setError("");}
  }).catch(e=>{if(active){setLive(null);setData(null);setError(pedagogicalLabError(e));}});
  return()=>{active=false;};
 },[student,revision]);
 const reload=()=>{setLive(null);setData(null);setError("");setRevision(n=>n+1);};
 const row=data?.case??null;
 const missing=live?.subjects.filter(s=>!live.comments.some(c=>c.subjectId===s.subjectId))??[];
 const general=Boolean(live?.comments.some(c=>c.subjectId===null));
 const complete=Boolean(live?.state==="ready"&&missing.length===0&&general);
 const canSubmit=Boolean(data?.canSubmit&&teacher&&complete&&(!row||["correction_requested","refused"].includes(row.state)));
 const canDecide=Boolean(!teacher&&data?.canDecide&&row?.state==="submitted");
 async function run(action:Action){
  if(busy||!data||(["submit","resubmit"].includes(action)?!canSubmit:!canDecide))return;
  const why=action==="correction_requested"||action==="approval_refused"?reason.trim():null;
  if(why!==null&&why.length<5){setMessage("Un motif d'au moins 5 caractères est obligatoire.");return;}
  if(!window.confirm("Confirmer cette action sur le dossier fictif enregistré ?"))return;
  setBusy(true);setMessage("");setError("");
  try{
   await actPedagogicalLab(scope,student,row,action,why,crypto.randomUUID());
   const latest=await readPedagogicalLabCase(scope,student);
   setData(latest);setReason("");setMessage("Opération confirmée par le serveur. Aucune publication.");
  }catch(e){setMessage(pedagogicalLabError(e));reload();}
  finally{setBusy(false);}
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
    {canDecide&&<div className="space-y-2">
     <label className="block text-sm font-semibold">Motif de correction ou de refus<textarea className="sn-input mt-1 w-full" value={reason} maxLength={2000} disabled={busy} onChange={e=>setReason(e.target.value)}/></label>
     <div className="flex flex-wrap gap-2"><button className="sn-btn-primary" type="button" disabled={busy} onClick={()=>void run("approval_granted")}>Approuver la version</button>
      <button className="sn-btn-ghost" type="button" disabled={busy||reason.trim().length<5} onClick={()=>void run("correction_requested")}>Demander une correction</button>
      <button className="sn-btn-ghost" type="button" disabled={busy||reason.trim().length<5} onClick={()=>void run("approval_refused")}>Refuser</button></div>
    </div>}
    {!teacher&&!data.canDecide&&<p className="text-sm">Consultation uniquement — aucun mandat de décision.</p>}
    <p className="text-xs text-slate-600">Seules les données déjà enregistrées sont soumises. La publication reste désactivée, même après approbation.</p>
   </section>
  </>}
  {message&&<p role="status" className="text-sm">{message}</p>}
 </div>;
}
