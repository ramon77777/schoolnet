import {useEffect,useRef,useState} from "react";
import {type PedagogicalScope} from "../lib/r25OperationalModel";
import {councilValid,type DocumentRead} from "../lib/r25OperationalDocumentModel";
import {documentError,downloadOperationalPdf,readOperationalDocument,writeOperationalDocument} from "../lib/r25OperationalDocumentApi";

const initial={councilDate:"",reference:"",appreciation:"",distinction:"",workSanction:"",attendanceSanction:""};
const distinctions={none:"Aucune",honor_roll:"Tableau d’honneur",honor_encouragement:"Tableau d’honneur et encouragements",honor_congratulations:"Tableau d’honneur et félicitations"};
const sanctions={none:"Aucune",warning:"Avertissement",reprimand:"Blâme"};
export default function R25OperationalDocumentPanel({scope,role,actorId}:{scope:PedagogicalScope;role:"principal"|"admin";actorId:string}){
 const [data,setData]=useState<DocumentRead|null>(null),[status,setStatus]=useState(""),[error,setError]=useState(""),[tick,setTick]=useState(0),[busy,setBusy]=useState(false);
 const [council,setCouncil]=useState(initial),[confirmed,setConfirmed]=useState(false),[ack,setAck]=useState(false),[review,setReview]=useState(false);
 const running=useRef(false),current=useRef<AbortController|null>(null);
 const {schoolId,schoolYearId,classId,periodId,studentId}=scope;
 useEffect(()=>{
  const c=new AbortController();current.current=c;
  void readOperationalDocument({schoolId,schoolYearId,classId,periodId,studentId},c.signal).then(r=>{
   if(c.signal.aborted)return;setData(r);if(r.council)setCouncil(r.council);
  }).catch(e=>{if(!c.signal.aborted)setError(documentError(e));});
  return()=>c.abort();
 },[schoolId,schoolYearId,classId,periodId,studentId,tick]);
 function reload(){setData(null);setError("");setReview(false);setConfirmed(false);setAck(false);setTick(x=>x+1);}
 async function execute(kind:"propose_council"|"freeze"|"download"){
  const signal=current.current?.signal;if(!data||!signal||signal.aborted||running.current)return;
  running.current=true;setBusy(true);setStatus("");
  try{
   if(kind==="download"){
    if(role!=="admin")throw Error("R25_ACTOR");
    const blob=await downloadOperationalPdf(data,actorId,signal);
    if(signal.aborted)return;
    const url=URL.createObjectURL(blob),a=document.createElement("a");
    a.href=url;a.download="SCHOOLNET-bulletin-a-signer.pdf";a.click();window.setTimeout(()=>URL.revokeObjectURL(url),10000);
    setStatus("Bulletin validé téléchargé, à signer et cacheter.");
   }else{
    await writeOperationalDocument(data,role,kind,kind==="propose_council"?council:{identityConfirmed:confirmed,noSessionsAcknowledged:ack},signal);
    if(!signal.aborted)setStatus("Décision enregistrée.");
   }
  }catch(e){if(!signal.aborted)setStatus(documentError(e));}
  finally{running.current=false;if(!signal.aborted){setBusy(false);if(kind!=="download")reload();}}
 }
 return <section className="rounded-xl border border-indigo-200 bg-white p-4 space-y-4" aria-label="Bulletin imprimable">
  <div className="flex justify-between items-center gap-2"><h3 className="font-bold">Conseil de classe et bulletin imprimable</h3><button type="button" className="sn-btn-ghost" disabled={busy} onClick={reload}>Actualiser</button></div>
  {status&&<p className="text-sm bg-indigo-50 rounded-lg p-3" role="status">{status}</p>}
  {error?<p role="alert" className="text-sm text-amber-900">{error}</p>:!data?<p role="status">Vérification des sources documentaires…</p>:<>
   <div className="grid md:grid-cols-3 gap-3 text-sm">
    <div className="rounded-lg bg-slate-50 p-3"><h4 className="font-bold">Identité officielle</h4><p>{data.identity.officialName}</p><p>Inscription : {data.identity.internalEnrollmentNumber}</p><p>Matricule national : {data.identity.nationalMatricule??"Non renseigné"}</p><p>Naissance : {data.identity.birthDate??"Non renseignée"} · {data.identity.birthPlace??"Non renseigné"}</p><p>Sexe : {data.identity.schoolGender??"Non renseigné"}</p></div>
    <div className="rounded-lg bg-slate-50 p-3"><h4 className="font-bold">Classement</h4><p>{data.ranking.state==="ready"?`${data.ranking.rank} / ${data.ranking.studentCount}`:"Classement non disponible : vérifiez tout l’effectif et ses résultats."}</p>{data.ranking.state==="ready"&&<p>Moyenne de classe : {data.ranking.classAverage?.toLocaleString("fr-FR",{minimumFractionDigits:2})} / 20</p>}</div>
    <div className="rounded-lg bg-slate-50 p-3"><h4 className="font-bold">Assiduité observée</h4><p>{data.attendance.observedSessions} séance(s) observée(s)</p><p>{data.attendance.state==="no_sessions"?"Aucune séance observée : données indéterminées.":data.attendance.state==="partial"?"Données partielles, bulletin bloqué.":`Absences justifiées : ${data.attendance.justifiedAbsences} ; non justifiées : ${data.attendance.unjustifiedAbsences} ; retards : ${data.attendance.late}`}</p></div>
   </div>
   {data.council&&<div className="rounded-lg border p-3 text-sm"><h4 className="font-bold">Conseil enregistré</h4><p>{data.council.councilDate} · {data.council.reference}</p><p className="whitespace-pre-wrap break-words">{data.council.appreciation}</p><p>Distinction : {distinctions[data.council.distinction]}</p><p>Travail : {sanctions[data.council.workSanction]} · Assiduité : {sanctions[data.council.attendanceSanction]}</p></div>}
   {role==="principal"&&data.canPropose&&<form className="space-y-3" onSubmit={e=>{e.preventDefault();if(councilValid(council))setReview(true);}}>
    <h4 className="font-semibold">Consigner le conseil réellement tenu</h4><p className="text-xs text-slate-600">Reprenez la décision du conseil et sa référence. Aucune sanction n’est automatiquement appliquée.</p>
    <div className="grid gap-2 md:grid-cols-2"><label className="text-sm font-semibold">Date<input className="sn-input w-full" required type="date" value={council.councilDate} disabled={busy||review} onChange={e=>setCouncil({...council,councilDate:e.target.value})}/></label><label className="text-sm font-semibold">Référence du procès-verbal<input className="sn-input w-full" required minLength={3} maxLength={180} value={council.reference} disabled={busy||review} onChange={e=>setCouncil({...council,reference:e.target.value})}/></label></div>
    <label className="block text-sm font-semibold">Appréciation du conseil<textarea className="sn-input w-full" required rows={3} maxLength={2000} value={council.appreciation} disabled={busy||review} onChange={e=>setCouncil({...council,appreciation:e.target.value})}/></label>
    <div className="grid gap-2 md:grid-cols-3">{([{key:"distinction",label:"Distinction",choices:distinctions},{key:"workSanction",label:"Décision travail",choices:sanctions},{key:"attendanceSanction",label:"Décision assiduité",choices:sanctions}] as const).map(f=><label className="text-sm font-semibold" key={f.key}>{f.label}<select className="sn-input w-full" required value={council[f.key]} disabled={busy||review} onChange={e=>setCouncil({...council,[f.key]:e.target.value})}><option value="">Sélectionner</option>{Object.entries(f.choices).map(([k,v])=><option key={k} value={k}>{v}</option>)}</select></label>)}</div>
    {!review?<button type="submit" className="sn-btn-primary" disabled={busy||!councilValid(council)}>Vérifier la décision du conseil</button>:<div className="rounded-lg bg-amber-50 p-3 flex flex-wrap gap-2"><button type="button" className="sn-btn-primary" disabled={busy} onClick={()=>void execute("propose_council")}>Confirmer l’enregistrement du conseil</button><button type="button" className="sn-btn-ghost" disabled={busy} onClick={()=>setReview(false)}>Annuler</button></div>}
   </form>}
   {role==="admin"&&data.canFreeze&&<div className="rounded-lg bg-amber-50 p-3 space-y-3">
    <label className="flex items-start gap-2 text-sm"><input type="checkbox" checked={confirmed} disabled={busy} onChange={e=>setConfirmed(e.target.checked)}/><span>Je confirme l’identité de l’élève, son inscription et la décision du conseil indiquées ci-dessus.</span></label>
    {data.attendance.state==="no_sessions"&&<label className="flex items-start gap-2 text-sm"><input type="checkbox" checked={ack} disabled={busy} onChange={e=>setAck(e.target.checked)}/><span>Je reconnais que l’assiduité est indéterminée : aucune séance n’a été observée.</span></label>}
    <button type="button" className="sn-btn-primary" disabled={busy||!confirmed||(data.attendance.state==="no_sessions"&&!ack)} onClick={()=>void execute("freeze")}>Valider le document imprimable</button>
   </div>}
   {data.state==="frozen_source_changed"&&<p role="alert" className="text-amber-900 text-sm">Les sources ont changé. Le téléchargement du document est bloqué.</p>}
   {data.state==="frozen"&&<><p className="text-sm text-slate-600">Bulletin validé, à signer et cacheter. Cette opération ne le publie pas aux familles.</p>{role==="admin"&&<button type="button" className="sn-btn-primary" disabled={busy} onClick={()=>void execute("download")}>{busy?"Vérification et préparation…":"Télécharger le bulletin PDF"}</button>}</>}
  </>}
 </section>;
}
