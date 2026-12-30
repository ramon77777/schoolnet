import R25OperationalPublicationPanel from "./R25OperationalPublicationPanel";
import R25OperationalDocumentPanel from "./R25OperationalDocumentPanel";
import {useEffect,useRef,useState,type ReactNode} from "react";
import {useAuth} from "@/lib/auth/AuthProvider";
import {formatDraftScore,type DraftScope} from "../lib/pedagogicalBulletinDraftModel";
import {allowedActions,type OperationalRole,type Read,type PedagogicalAction} from "../lib/r25OperationalModel";
import {executeOperational,operationalError,operationalR25Enabled,readOperational} from "../lib/r25OperationalApi";

const labels={draft:"Préparation",returned:"Correction demandée",submitted:"Soumis au responsable",approved:"Validé pédagogiquement"};
const actions={visa:"Viser la matière",submit:"Soumettre le dossier",return:"Demander une correction",approve:"Approuver le dossier"};
export default function R25OperationalPedagogyPanel({scope,studentId,role,subjectId=null,legacy=null}:{scope:DraftScope;studentId:string;role:OperationalRole;subjectId?:string|null;legacy?:ReactNode}){
 const {user}=useAuth();
 if(!operationalR25Enabled()||!user?.id||user.isDemo||(role==="admin"?user.role!=="school_admin":user.role!=="teacher"))return <>{legacy}</>;
 return <Panel key={[user.id,role,scope.schoolId,scope.schoolYearId,scope.classId,scope.periodId,studentId,subjectId].join("|")} scope={scope} studentId={studentId} role={role} actorId={user.id} subjectId={subjectId} legacy={legacy}/>;
}
function Panel({scope,studentId,role,actorId,subjectId,legacy}:{scope:DraftScope;studentId:string;role:OperationalRole;actorId:string;subjectId:string|null;legacy:ReactNode}){
 const [data,setData]=useState<Read|null>(null),[error,setError]=useState(""),[notice,setNotice]=useState(""),[refresh,setRefresh]=useState(0),[body,setBody]=useState(""),[action,setAction]=useState<PedagogicalAction|null>(null),[busy,setBusy]=useState(false),[confirmed,setConfirmed]=useState(false),[historical,setHistorical]=useState(false);
 const lifetime=useRef<AbortController|null>(null),running=useRef(false);
 const {schoolId,schoolYearId,classId,periodId}=scope;
 useEffect(()=>{
  const c=new AbortController();lifetime.current=c;
  void readOperational({schoolId,schoolYearId,classId,periodId,studentId},role,actorId,subjectId,c.signal).then(r=>{
   if(c.signal.aborted)return;
   setData(r);setBody("subject" in r?r.subject.visa?.body??r.subject.suggestedDraft?.body??"":role==="principal"?r.review?.summary?.body??"":"");
  }).catch(e=>{if(!c.signal.aborted){setError(operationalError(e));const x=e as {message?:string;code?:string};setHistorical(!!x.message?.includes("DOSSIER_ALREADY_EXISTS")||!!x.message?.includes("YEAR_NOT_OPEN")||x.code==="PGRST202");}});
  return()=>c.abort();
 },[schoolId,schoolYearId,classId,periodId,studentId,role,actorId,subjectId,refresh]);
 const supported=data?allowedActions(role,data):[];
 function reload(){setData(null);setError("");setHistorical(false);setAction(null);setConfirmed(false);setRefresh(x=>x+1);}
 function stage(next:PedagogicalAction){if(running.current||!data||!supported.includes(next))return;setNotice("");setAction(next);setConfirmed(false);}
 async function save(){
  if(!data||!action||!confirmed||running.current||!lifetime.current||lifetime.current.signal.aborted)return;
  if(action!=="approve"&&(!body.trim()||body.trim().length>1000))return;
  const signal=lifetime.current.signal;running.current=true;setBusy(true);setNotice("");
  try{
   await executeOperational({schoolId,schoolYearId,classId,periodId,studentId},role,subjectId,data,action,body,signal);
   if(!signal.aborted)setNotice("Décision enregistrée.");
  }catch(e){if(!signal.aborted)setNotice(operationalError(e)+" Aucun envoi automatique.");}
  finally{running.current=false;if(!signal.aborted){setBusy(false);reload();}}
 }
 const details=data&&"projection" in data?data:null;
 const item=data&&"subject" in data?data.subject:null;
 const textRequired=action!==null&&action!=="approve";
 return <section className="rounded-xl border border-indigo-200 bg-white p-4 space-y-4" aria-label="Circuit pédagogique R2.5">
  <div className="flex flex-wrap items-center justify-between gap-2"><h3 className="font-bold text-slate-950">Circuit pédagogique du bulletin</h3><button type="button" className="sn-btn-ghost" disabled={busy||!!action} onClick={reload}>Actualiser</button></div>
  {notice&&<p role="status" className="rounded-lg bg-indigo-50 p-3 text-sm">{notice}</p>}
  {error?<p role="status" className="rounded-lg bg-slate-50 p-3 text-sm">{error}</p>:!data?<p role="status">Vérification du dossier…</p>:<>
   <p className="text-sm font-semibold text-indigo-800">{labels[data.state]}</p>
   {item&&<><div className="rounded-lg bg-slate-50 p-3 text-sm"><strong>{item.subject.subjectName}</strong> · {formatDraftScore(item.subject.averageOn20)} / 20 · Coef. {item.subject.coefficient??"—"}<p>{item.visa?"Visa enregistré":item.subject.state==="ready"?"Visa requis":"Résultat incomplet"}</p></div>
    {item.visa&&<p className="whitespace-pre-wrap break-words text-sm">{item.visa.body}</p>}</>}
   {details&&<>
    <div className="rounded-lg bg-slate-50 p-3"><p className="font-semibold">{details.projection.studentName} · {formatDraftScore(details.projection.averageOn20)} / 20</p><p className="text-sm">{details.subjects.filter(s=>!!s.visa).length}/{details.subjects.length} visas actuels</p></div>
    <div className="overflow-x-auto"><table className="w-full text-sm text-left min-w-[580px]"><thead className="bg-slate-50"><tr>{["Matière","Coef.","Moyenne","Enseignant et appréciation","Visa"].map(t=><th className="p-2" key={t}>{t}</th>)}</tr></thead><tbody>{details.subjects.map(s=><tr className="border-t" key={s.subject.subjectId}><th scope="row" className="p-2 font-semibold">{s.subject.subjectName}</th><td className="p-2">{s.subject.coefficient??"—"}</td><td className="p-2">{formatDraftScore(s.subject.averageOn20)}</td><td className="p-2 whitespace-pre-wrap break-words"><strong>{s.teacherName}</strong>{s.visa&&<p>{s.visa.body}</p>}</td><td className="p-2">{s.visa?"Visé":"À viser"}</td></tr>)}</tbody></table></div>
    {details.review?.summary&&<div className="rounded-lg bg-slate-50 p-3 text-sm"><strong>Synthèse du professeur principal</strong><p className="whitespace-pre-wrap break-words">{details.review.summary.body}</p></div>}
    {details.review?.reason&&<div className="rounded-lg bg-amber-50 p-3 text-sm"><strong>Motif du retour</strong><p className="whitespace-pre-wrap break-words">{details.review.reason}</p></div>}
    {role==="admin"&&details.state==="submitted"&&!supported.includes("approve")&&<p className="rounded-lg bg-amber-50 p-3 text-sm">Les sources ont changé depuis la soumission. Demandez une correction.</p>}
    {details.state==="approved"&&role==="admin"&&details.dossierId&&<R25OperationalPublicationPanel key={details.dossierId} dossierId={details.dossierId} actorId={actorId} onReopened={reload}/>}
    {details.state==="approved"&&role!=="subject"&&<R25OperationalDocumentPanel scope={{schoolId,schoolYearId,classId,periodId,studentId}} role={role} actorId={actorId}/>}
   </>}
   {!action&&supported.length>0&&<div className="flex flex-wrap gap-2">{supported.map(x=><button key={x} type="button" className={x==="return"?"sn-btn-ghost":"sn-btn-primary"} onClick={()=>stage(x)}>{actions[x]}</button>)}</div>}
   {action&&<div className="rounded-xl border border-amber-200 bg-amber-50 p-4 space-y-3"><h4 className="font-bold">{actions[action]}</h4>{textRequired&&<label className="block text-sm font-semibold">{action==="visa"?"Appréciation confirmée":action==="submit"?"Synthèse": "Motif de correction"}<textarea className="sn-input w-full mt-1" rows={4} maxLength={1000} value={body} onChange={e=>setBody(e.target.value)} disabled={busy}/></label>}
    <label className="flex items-start gap-2 text-sm"><input type="checkbox" checked={confirmed} disabled={busy} onChange={e=>setConfirmed(e.target.checked)}/><span>Je confirme avoir vérifié ce dossier. Cette décision ne publie pas le bulletin.</span></label>
    <div className="flex flex-wrap gap-2"><button type="button" className="sn-btn-primary" onClick={()=>void save()} disabled={busy||!confirmed||(textRequired&&!body.trim())}>{busy?"Enregistrement…":"Confirmer"}</button><button type="button" className="sn-btn-ghost" disabled={busy} onClick={()=>{setAction(null);setConfirmed(false);}}>Annuler</button></div>
   </div>}
  </>}
  {historical&&legacy}
 </section>;
}
