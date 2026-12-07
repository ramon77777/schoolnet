import {useEffect,useRef,useState} from "react";
import {refreshCommittedRows} from "../lib/refreshCommittedRows";
import {isHostedPilot} from "../lib/pedagogicalBulletinPilotApi";
import {type DraftScope,type StudentRef,type CoordinationPreview,formatDraftScore} from "../lib/pedagogicalBulletinDraftModel";
import {professionalLabels} from "../lib/hostedProfessionalModel";
import {distinctionLabels,workSanctionLabels,attendanceSanctionLabels} from "../lib/hostedCouncilModel";
import {subjectVisaLabels} from "../lib/hostedSubjectVisaModel";
import {bulletinReference} from "../lib/hostedBulletinAutomation";
import {PRODUCTION_PAGE_SIZE,productionEligible,productionPlan,sameProductionProof,executeProductionBatch,type ProductionAction,type ProductionRow,type LiveReview} from "../lib/hostedBatchProductionModel";
import {readProductionProof,actProduction,previewProductionPdf} from "../lib/hostedBatchProductionApi";
import HostedProfessionalPanel from "./HostedProfessionalPanel";
const titles:Record<ProductionAction,string>={submit:"Préparer et transmettre les bulletins",approve:"Approuver les bulletins",prepare:"Générer les bulletins PDF",visa:"Enregistrer le visa administratif"};
const stateLabels:Record<string,string>={submitted:"Soumis",approved:"Approuvé — non publié",correction_requested:"Correction demandée",refused:"Refusé"};
const outcomes={review:"À contrôler",saved:"Enregistré",changed:"Sources modifiées",unconfirmed:"À revérifier"} as const;
const show=(v:string|number|null)=>v??"—";
function Pedagogy({data}:{data:Omit<CoordinationPreview,"canEditGeneral">}){
 return <div className="space-y-2"><p>Moyenne générale : <strong>{formatDraftScore(data.averageOn20)} / 20</strong></p><table className="w-full text-sm text-left"><thead><tr><th>Matière</th><th>Coef.</th><th>Moyenne</th><th>Appréciations</th></tr></thead><tbody>{data.subjects.map(s=><tr key={s.subjectId} className="border-t"><th>{s.subjectName}</th><td>{show(s.coefficient)}</td><td>{formatDraftScore(s.averageOn20)}</td><td className="whitespace-pre-wrap break-words">{data.comments.filter(c=>c.subjectId===s.subjectId).map(c=><p key={c.id}>{c.authorName} — {c.body}</p>)}</td></tr>)}</tbody></table><p className="font-semibold">Appréciation générale</p>{data.comments.filter(c=>c.subjectId===null).map(c=><p key={c.id} className="whitespace-pre-wrap break-words">{c.body}</p>)}</div>;
}
function LiveDetails({data}:{data:LiveReview}){
 const {identity:i,attendance:a}=data.identityAttendance,d=data.council.decision,r=data.ranking;
 return <div className="space-y-2"><Pedagogy data={data.pedagogy}/><p>Identité : {show(i.officialName)} · naissance {show(i.birthDate)}, {show(i.birthPlace)} · sexe {show(i.schoolGender)} · redoublant {show(i.repeatingStatus)}</p><p>Inscription : {show(i.internalEnrollmentNumber)} · matricule national : {show(i.nationalMatricule)} · photo : {i.photoState==="recorded"?"enregistrée":"à vérifier / non fournie"}</p><p>Rang : {show(r.rank)} / {r.studentCount} · moyenne de classe {formatDraftScore(r.classAverage)}</p>{r.subjects.map(s=><p key={s.subjectId}>{data.pedagogy.subjects.find(v=>v.subjectId===s.subjectId)?.subjectName} : rang {s.rank}{s.tied?" ex æquo":""}</p>)}{data.visas.subjects.map(s=><p key={s.subjectId}>{s.subjectName} · {s.teachers.join(" / ")} · {subjectVisaLabels[s.visaState]}</p>)}<p>Assiduité : {a.state==="no_sessions"?"Indéterminée":a.state==="observed"?"Séances observées — couverture non certifiée":"Partielle"} · absence justifiée {show(a.justifiedMinutes)} min · non justifiée {show(a.unjustifiedMinutes)} min · retards {show(a.late)} / {show(a.lateMinutes)} min</p>{d&&<div className="rounded border p-2"><p>Conseil du {d.councilDate} · <span className="break-all">{d.reference}</span></p><p className="whitespace-pre-wrap break-words">{d.appreciation}</p><p>{distinctionLabels[d.distinction]} · {workSanctionLabels[d.workSanction]} · {attendanceSanctionLabels[d.attendanceSanction]}</p></div>}</div>;
}
type Props={scope:DraftScope;students:StudentRef[];teacher:boolean;onBusy:(busy:boolean)=>void};
export default function HostedBatchProductionPanel(props:Props){
 const [action,setAction]=useState<ProductionAction>(props.teacher?"submit":"approve"),[busy,setBusy]=useState(false);
 const change=(a:ProductionAction)=>{if(!busy&&a!==action&&window.confirm("Changer d’étape ? Les sélections et aperçus temporaires seront abandonnés."))setAction(a);};
 return <section className="space-y-3"><h3 className="font-bold">Production des bulletins par classe</h3><div className="flex flex-wrap gap-2">{(props.teacher?["submit"]:["approve","prepare","visa"] as ProductionAction[]).map(a=><button key={a} type="button" className={action===a?"sn-btn-primary":"sn-btn-ghost"} disabled={busy} onClick={()=>change(a as ProductionAction)}>{titles[a as ProductionAction]}</button>)}</div><ProductionStep key={action} {...props} action={action} onBusy={v=>{setBusy(v);props.onBusy(v);}}/></section>;
}
function ProductionStep({scope,students,action,onBusy}:Props&{action:ProductionAction}){
 const [rows,setRows]=useState<ProductionRow[]>([]),[page,setPage]=useState(0),[busy,setBusy]=useState(false),[message,setMessage]=useState("");
 const [links,setLinks]=useState<Record<string,string>>({});
 const urls=useRef(new Map<string,string>()),active=useRef(true),running=useRef(false),stop=useRef(false);
 useEffect(()=>{active.current=true;const cache=urls.current;return()=>{active.current=false;stop.current=true;for(const url of cache.values())URL.revokeObjectURL(url);cache.clear();};},[]);
 const allowed=students.filter(s=>isHostedPilot(scope,s.studentId)),pages=Math.ceil(allowed.length/PRODUCTION_PAGE_SIZE);
 const plan=productionPlan(rows,action),selected=rows.filter(r=>r.selected).length;
 function patch(id:string,p:Partial<ProductionRow>){if(active.current)setRows(old=>old.map(r=>r.studentId===id?{...r,...p}:r));}
 function clearLinks(){for(const url of urls.current.values())URL.revokeObjectURL(url);urls.current.clear();setLinks({});}
 function begin(){running.current=true;stop.current=false;setBusy(true);onBusy(true);setMessage("");}
 function finish(){running.current=false;if(active.current){setBusy(false);onBusy(false);}}
 async function load(next:number){
  if(running.current||rows.some(r=>r.selected||r.reviewed)&&!window.confirm("Recharger les dossiers et abandonner les contrôles non enregistrés ?"))return;
  begin();clearLinks();setPage(next);setRows([]);
  const result:ProductionRow[]=[];
  try{
   for(const s of allowed.slice(next*PRODUCTION_PAGE_SIZE,(next+1)*PRODUCTION_PAGE_SIZE)){
    if(!active.current||stop.current)break;
    let proof:ProductionRow["proof"]=null;
    try{proof=await readProductionProof(scope,s.studentId,action);}catch{/* unavailable: blocked */}
    result.push({...s,proof,selected:false,reviewed:false,ackUnknown:false,previewSha:null,outcome:"review"});
   }
   if(active.current){setRows(result);setMessage(stop.current?"Chargement interrompu. Rechargez pour continuer.":"Vérifiez les dossiers avant de les sélectionner.");}
  }finally{finish();}
 }
 async function preview(r:ProductionRow){
  if(running.current||!r.proof?.pdf?.canPreview||r.outcome!=="review")return;
  begin();patch(r.studentId,{previewSha:null,reviewed:false,selected:false});
  const old=urls.current.get(r.studentId);if(old)URL.revokeObjectURL(old);urls.current.delete(r.studentId);
  setLinks(prev=>{const copy={...prev};delete copy[r.studentId];return copy;});
  try{
   const fresh=await readProductionProof(scope,r.studentId,action);
   if(!active.current||stop.current)return;
   if(!fresh||!sameProductionProof(r.proof,fresh)){patch(r.studentId,{outcome:"changed"});setMessage("Le PDF ou sa révision a changé. Actualisez.");return;}
   const blob=await previewProductionPdf(scope,r,fresh);
   if(!active.current||stop.current)return;
   if(!blob||!fresh.pdf?.pdf)throw Error("PDF indisponible");
   const url=URL.createObjectURL(blob);urls.current.set(r.studentId,url);setLinks(prev=>({...prev,[r.studentId]:url}));
   patch(r.studentId,{previewSha:fresh.pdf.pdf.sha256});setMessage("PDF vérifié par SHA-256. Ouvrez le document et contrôlez son contenu.");
  }catch{patch(r.studentId,{outcome:"unconfirmed"});if(active.current)setMessage("Lecture non confirmée. Actualisez avant de réessayer.");}
  finally{finish();}
 }
 async function run(){
  if(running.current||!plan.length||!window.confirm(titles[action]+" pour les "+plan.length+" dossier(s) sélectionné(s) ? Les révisions et les preuves seront recontrôlées individuellement. Aucune publication."))return;
  begin();
  try{
   const savedRows:ProductionRow[]=[];
   const summary=await executeProductionBatch(plan,action,{
    stopped:()=>!active.current||stop.current,read:r=>readProductionProof(scope,r.studentId,action),
    write:(r,p)=>actProduction(scope,r,p,action),
    result:(r,outcome)=>{
     if(outcome==="saved"){
      savedRows.push(r);
      patch(r.studentId,{outcome,selected:false,reviewed:false,ackUnknown:false,proof:null,previewSha:null});
      const url=urls.current.get(r.studentId);if(url)URL.revokeObjectURL(url);urls.current.delete(r.studentId);
      if(active.current)setLinks(old=>{const next={...old};delete next[r.studentId];return next;});
     }else patch(r.studentId,{outcome,selected:false,reviewed:false,ackUnknown:false});
    }
   });
   const unavailable=await refreshCommittedRows(savedRows,{stopped:()=>!active.current||stop.current,read:r=>readProductionProof(scope,r.studentId,action),update:(r,proof)=>patch(r.studentId,{proof})});
   if(active.current)setMessage(summary.saved+" enregistré(s), "+summary.changed+" modifié(s), "+summary.unconfirmed+" à revérifier, "+summary.remaining+" non traité(s). Aucun rejeu automatique."+(unavailable?" "+unavailable+" enregistrement(s) confirmé(s) : actualisez les dossiers pour afficher le nouvel état.":""));
  }catch{if(active.current)setMessage("Traitement non confirmé. Actualisez avant de réessayer.");}
  finally{finish();}
 }
 return <section className="rounded-xl border border-indigo-200 bg-white p-4 space-y-3">
  <header><h4 className="font-bold">{titles[action]}</h4><p className="text-xs text-slate-600">Pilote : {allowed.length}/{students.length} élèves habilités. Les actes sont distincts et restent privés. Aucune révision historique n’est rouverte automatiquement.</p></header>
  <div className="flex flex-wrap gap-2 items-center"><button type="button" className="sn-btn-ghost" disabled={busy||!pages} onClick={()=>void load(page)}>{rows.length?"Actualiser les dossiers":"Charger les dossiers"}</button>{pages>1&&<><button type="button" className="sn-btn-ghost" disabled={busy||page===0} onClick={()=>void load(page-1)}>Précédent</button><span>Page {page+1}/{pages}</span><button type="button" className="sn-btn-ghost" disabled={busy||page+1>=pages} onClick={()=>void load(page+1)}>Suivant</button></>}{busy&&<button type="button" className="sn-btn-ghost" onClick={()=>{stop.current=true;}}>Arrêter après l’action en cours</button>}</div>
  {rows.length>0&&<>
   <p className="text-sm">{rows.length} dossiers · {selected} sélectionnés · {rows.filter(r=>productionEligible(r,action)).length} prêts</p>
   <div className="flex gap-2 flex-wrap"><button type="button" className="sn-btn-ghost" disabled={busy||!rows.some(r=>productionEligible(r,action))} onClick={()=>setRows(old=>old.map(r=>({...r,selected:productionEligible(r,action)})))}>Sélectionner les dossiers prêts</button><button type="button" className="sn-btn-ghost" disabled={busy} onClick={()=>setRows(old=>old.map(r=>({...r,selected:false})))}>Désélectionner</button></div>
   {rows.map(r=>{const p=r.proof,c=p?.caseRead.case;const pdf=p?.pdf;
    return <article key={r.studentId} className="rounded border p-3 space-y-2"><div className="flex flex-wrap justify-between gap-2"><label className="font-semibold flex gap-2 items-start"><input type="checkbox" checked={r.selected} disabled={busy||!productionEligible(r,action)} onChange={e=>patch(r.studentId,{selected:e.target.checked})}/>{r.studentName}</label><span className="text-sm">{outcomes[r.outcome]}{r.outcome==="review"&&!productionEligible(r,action)&&<span className="block text-xs text-slate-600">{!p||!c?"Preuve indisponible":action==="visa"&&pdf?.visaAt?"Visa administratif déjà enregistré":action==="visa"&&!r.previewSha?"Vérification du PDF requise":(action==="submit"||action==="approve"||action==="visa")&&!r.reviewed?"Confirmez avoir vérifié le bulletin":"Cette étape n’est pas encore disponible pour ce dossier"}</span>}</span></div>
     {!p||!c?<p className="text-sm text-amber-800">{r.outcome==="saved"?"Enregistrement confirmé. Actualisation du dossier nécessaire.":"Dossier ou preuve indisponible. La première constitution reste dans le dossier individuel."}</p>:<>
      <p className="text-sm">Révision {c.documentRevision} · {stateLabels[c.state]??c.state} · {professionalLabels[p.professional.state]}</p><p className="text-xs break-all">{bulletinReference(c.caseId,c.documentRevision)}</p>
      {action==="submit"&&p.live&&<details className="border rounded p-2 text-sm"><summary className="cursor-pointer font-semibold">Vérifier les informations du bulletin</summary><LiveDetails data={p.live}/></details>}
      {action==="approve"&&p.professional.frozenDetails&&<details className="border rounded p-2 text-sm"><summary className="cursor-pointer font-semibold">Relire le bulletin à approuver</summary><Pedagogy data={c.snapshot}/><HostedProfessionalPanel current={p.professional} row={c} error="" teacher={false} ack={false} onAck={()=>{}} busy={busy}/></details>}
      {(action==="submit"&&p.live||action==="approve"&&p.professional.frozenDetails)&&r.outcome==="review"&&<label className="flex gap-2 text-sm"><input type="checkbox" checked={r.reviewed} disabled={busy} onChange={e=>patch(r.studentId,{reviewed:e.target.checked,selected:false})}/>J’ai contrôlé les données de ce dossier.</label>}
      {(action==="submit"||action==="approve")&&p.professional.attendanceState==="no_sessions"&&r.outcome==="review"&&<label className="flex gap-2 text-sm text-amber-800"><input type="checkbox" checked={r.ackUnknown} disabled={busy} onChange={e=>patch(r.studentId,{ackUnknown:e.target.checked,selected:false})}/>Je confirme ce spécimen à assiduité indéterminée, sans inventer de zéro.</label>}
      {(action==="prepare"||action==="visa")&&<><p className="text-sm">{pdf?.pdf?"PDF enregistré · "+pdf.pdf.bytes+" octets":pdf?.canPrepare?"Prêt à générer":"PDF indisponible ou sources non conformes"}{pdf?.visaAt?" · Visa administratif enregistré":""}</p>{pdf?.pdf&&<p className="text-xs font-mono break-all">SHA-256 : {pdf.pdf.sha256}</p>}
       {pdf?.canPreview&&r.outcome==="review"&&<button type="button" className="sn-btn-ghost" disabled={busy} onClick={()=>void preview(r)}>Vérifier le PDF</button>}
       {links[r.studentId]&&r.outcome==="review"&&<div className="flex flex-wrap gap-2"><a className="sn-btn-ghost" href={links[r.studentId]} target="_blank" rel="noopener noreferrer">Ouvrir le PDF</a><a className="sn-btn-ghost" href={links[r.studentId]} download={(bulletinReference(c.caseId,c.documentRevision)??"SCHOOLNET-bulletin")+".pdf"}>Télécharger</a></div>}
       {action==="visa"&&r.previewSha&&pdf?.canVisa&&r.outcome==="review"&&<label className="flex gap-2 text-sm"><input type="checkbox" checked={r.reviewed} disabled={busy} onChange={e=>patch(r.studentId,{reviewed:e.target.checked,selected:false})}/>J’ai ouvert et contrôlé le PDF exact de cette révision.</label>}</>}
     </>}
    </article>;
   })}
   <button type="button" className="sn-btn-primary" disabled={busy||!plan.length} onClick={()=>void run()}>{titles[action]} ({plan.length})</button>{action==="visa"&&rows.some(r=>!!r.proof?.pdf?.visaAt)&&<p role="status" className="text-sm font-medium text-emerald-700">Le visa administratif des bulletins déjà visés est enregistré. Il n’est pas nécessaire de le renouveler.</p>}<p className="text-xs text-slate-600">10 dossiers par page. Les écritures sont indépendantes ; un résultat non confirmé doit être relu. Les résultats confirmés sont relus après chaque traitement.</p>
  </>}
  {message&&<p role="status" className="text-sm">{message}</p>}
 </section>;
}
