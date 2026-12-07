import {useEffect,useRef,useState} from "react";
import {refreshCommittedRows} from "../lib/refreshCommittedRows";
import {useSuggestionRules} from "../lib/hostedSuggestionRulesApi";
import {appreciationFromRules,distinctionFromRules} from "../lib/hostedSuggestionRulesModel";
import {isHostedPilot} from "../lib/pedagogicalBulletinPilotApi";
import {type DraftScope,type StudentRef,formatDraftScore} from "../lib/pedagogicalBulletinDraftModel";
import {readHostedSubjectVisas,actHostedSubjectVisa} from "../lib/hostedSubjectVisaApi";
import {subjectVisaLabels,subjectSourceLabels} from "../lib/hostedSubjectVisaModel";
import {readHostedCouncil,actHostedCouncil} from "../lib/hostedCouncilApi";
import {readCoordinationPreview} from "../lib/pedagogicalBulletinDraftApi";
import {councilLabels,sourceLabels,distinctionLabels,workSanctionLabels,attendanceSanctionLabels} from "../lib/hostedCouncilModel";
import {REVIEW_BATCH_LIMIT,emptyDecision,canReview,reviewPlan,executeReviewedBatch,type ReviewKind,type ReviewProof,type ReviewRow,type DecisionInput} from "../lib/hostedBatchReviewModel";
const titles:Record<ReviewKind,string>={visa:"Visas pédagogiques par matière","council-propose":"Relevés du conseil par classe","council-confirm":"Confirmation des relevés du conseil"};
const outcomes={review:"À contrôler",saved:"Enregistré",changed:"Sources modifiées",unconfirmed:"À revérifier"} as const;
export default function HostedBatchReviewPanel({scope,students,kind,subjectId=null,onBusy}:{scope:DraftScope;students:StudentRef[];kind:ReviewKind;subjectId?:string|null;onBusy:(busy:boolean)=>void}){
 const [rows,setRows]=useState<ReviewRow[]>([]),[page,setPage]=useState(0),[day,setDay]=useState(""),[busy,setBusy]=useState(false),[message,setMessage]=useState("");
 const active=useRef(true),running=useRef(false),stop=useRef(false);
 useEffect(()=>{active.current=true;return()=>{active.current=false;stop.current=true;};},[]);
 const allowed=students.filter(s=>isHostedPilot(scope,s.studentId));
 const rules=useSuggestionRules(scope,kind==="council-propose"?allowed[0]?.studentId??null:null);
 const pages=Math.ceil(allowed.length/REVIEW_BATCH_LIMIT);
 const planned=reviewPlan(rows,kind,day);
 const selectedCount=rows.filter(r=>r.selected).length;
 const today=new Date().toISOString().slice(0,10);
 const patch=(id:string,value:Partial<ReviewRow>)=>{if(active.current)setRows(old=>old.map(r=>r.studentId===id?{...r,...value}:r));};
 const setForm=(id:string,key:keyof DecisionInput,value:string)=>{if(active.current)setRows(old=>old.map(r=>r.studentId===id?{...r,form:{...r.form,[key]:value},selected:false}:r));};
 async function read(studentId:string):Promise<ReviewProof>{
  if(!isHostedPilot(scope,studentId))throw Error("Périmètre non autorisé");
  if(kind==="visa"){
   if(!subjectId)throw Error("Matière absente");
   const v=await readHostedSubjectVisas(scope,studentId,subjectId);
   return {kind:"visa",row:v.subjects[0]};
  }
  const v=await readHostedCouncil(scope,studentId);
  const preview=await readCoordinationPreview(scope,studentId);
  return {kind:"council",view:v,average:preview.state==="ready"&&preview.expectedSubjects>0&&preview.readySubjects===preview.expectedSubjects?preview.averageOn20:null};
 }
 async function load(next:number){
  if(running.current)return;
  if(rows.some(r=>r.selected||kind==="council-propose"&&r.form.appreciation)&&!window.confirm("Abandonner la préparation non enregistrée du tableau ?"))return;
  running.current=true;stop.current=false;setBusy(true);onBusy(true);setRows([]);setMessage("");setPage(next);
  const result:ReviewRow[]=[];
  try{
   for(const s of allowed.slice(next*REVIEW_BATCH_LIMIT,(next+1)*REVIEW_BATCH_LIMIT)){
    if(!active.current||stop.current)break;
    let proof:ReviewProof|null=null;try{proof=await read(s.studentId);}catch{/* Unavailable row remains blocked. */}
    result.push({...s,proof,form:emptyDecision(),selected:false,outcome:"review"});
   }
   if(active.current){setRows(result);setMessage(stop.current?"Lecture interrompue. Rechargez le tableau.":"Contrôlez chaque dossier avant de le sélectionner.");}
  }finally{running.current=false;if(active.current){setBusy(false);onBusy(false);}}
 }
 async function run(){
  if(running.current||!planned.length||kind==="council-propose"&&day>today)return;
  const verb=kind==="visa"?"Enregistrer mon visa pour chaque moyenne, coefficient et appréciation affichés":kind==="council-propose"?"Transmettre les décisions explicitement saisies du conseil":"Confirmer sans modification les décisions affichées";
  if(!window.confirm(verb+" pour les "+planned.length+" élèves sélectionnés ? Chaque action conserve sa propre preuve. Aucun bulletin ne sera publié."))return;
  running.current=true;stop.current=false;setBusy(true);onBusy(true);setMessage("");
  try{
   const savedRows:ReviewRow[]=[];
   const summary=await executeReviewedBatch(planned,kind,day,{
    stopped:()=>!active.current||stop.current,
    read:row=>read(row.studentId),
    write:async(row,proof,decision)=>{
     if(!isHostedPilot(scope,row.studentId))throw Error("Périmètre non autorisé");
     if(kind==="visa"&&proof.kind==="visa"&&subjectId){await actHostedSubjectVisa(scope,row.studentId,subjectId,proof.row,"signed");return;}
     if(proof.kind==="council"&&kind==="council-propose"&&decision){await actHostedCouncil(scope,row.studentId,proof.view,"proposed",decision,null);return;}
     if(proof.kind==="council"&&kind==="council-confirm"){await actHostedCouncil(scope,row.studentId,proof.view,"confirmed",null,null);return;}
     throw Error("Action non conforme");
    },
    result:(row,outcome)=>{
     if(outcome==="saved"){savedRows.push(row);patch(row.studentId,{outcome,selected:false,proof:null,form:emptyDecision()});}
     else patch(row.studentId,{outcome,selected:false});
    },
   });
   const unavailable=await refreshCommittedRows(savedRows,{stopped:()=>!active.current||stop.current,read:r=>read(r.studentId),update:(r,proof)=>patch(r.studentId,{proof})});
   if(active.current)setMessage(summary.saved+" enregistré(s), "+summary.changed+" modifié(s), "+summary.unconfirmed+" à revérifier, "+summary.remaining+" non traité(s). Aucun rejeu automatique."+(unavailable?" "+unavailable+" enregistrement(s) confirmé(s) : actualisez les preuves pour afficher le nouvel état.":""));
  }catch{if(active.current)setMessage("Traitement non confirmé. Actualisez les preuves.");}
  finally{running.current=false;if(active.current){setBusy(false);onBusy(false);}}
 }
 function fillSuggestions(){
  if(busy||kind!=="council-propose"||!rules.policy||!window.confirm("Insérer les suggestions dans les seuls champs vides ? Elles devront être vérifiées par le conseil. Les sanctions ne sont jamais proposées."))return;
  setRows(old=>old.map(r=>{if(r.outcome!=="review"||r.proof?.kind!=="council"||!r.proof.view.canPropose||r.proof.view.sourceState!=="ready")return r;
   return {...r,selected:false,form:{...r.form,appreciation:r.form.appreciation||appreciationFromRules(r.proof.average,rules.policy)||"",distinction:r.form.distinction||distinctionFromRules(r.proof.average,rules.policy)||""}};
  }));
 }
 const select=(checked:boolean)=>setRows(old=>old.map(r=>({...r,selected:checked&&canReview(r,kind,day)})));
 return <section className="rounded-xl border border-indigo-200 bg-white p-4 space-y-3">
  <header><h4 className="font-bold">{titles[kind]}</h4><p className="text-xs text-slate-600">Dossiers habilités : {allowed.length}/{students.length}. Le pilote ne permet pas encore de viser ou valider toute une classe réelle.</p></header>
  {kind==="council-propose"&&<label className="block text-sm font-semibold">Date commune du conseil<input type="date" max={today} className="sn-input ml-2" value={day} disabled={busy} onChange={e=>{setDay(e.target.value);select(false);}}/><span className="block text-xs font-normal text-slate-600">Référence interne attribuée côté serveur. Les distinctions et sanctions sont choisies pour chaque élève, sans valeur par défaut.</span></label>}
  <div className="flex gap-2 flex-wrap items-center">
   <button type="button" className="sn-btn-ghost" disabled={busy||pages===0} onClick={()=>void load(page)}>{rows.length?"Actualiser les preuves":"Charger les dossiers"}</button>
   {pages>1&&<><button type="button" className="sn-btn-ghost" disabled={busy||page===0} onClick={()=>void load(page-1)}>Précédent</button><span>Page {page+1}/{pages}</span><button type="button" className="sn-btn-ghost" disabled={busy||page+1>=pages} onClick={()=>void load(page+1)}>Suivant</button></>}
   {busy&&<button type="button" className="sn-btn-ghost" onClick={()=>{stop.current=true;}}>Arrêter après l’action en cours</button>}
  </div>
  {rows.length>0&&<>
   {kind==="council-propose"&&<div className="rounded border bg-slate-50 p-2 text-sm space-y-2"><p>{rules.unavailable?"Modèles partagés indisponibles.":rules.version?"Suggestions selon les modèles v"+rules.version:"Suggestions rédactionnelles proposées, distinctions désactivées."}</p><button type="button" className="sn-btn-ghost" disabled={busy||!rules.policy} onClick={fillSuggestions}>Insérer les suggestions dans les champs vides</button></div>}
   <div className="flex gap-2 flex-wrap"><button type="button" className="sn-btn-ghost" disabled={busy||!rows.some(r=>canReview(r,kind,day))} onClick={()=>select(true)}>Sélectionner les dossiers prêts</button><button type="button" className="sn-btn-ghost" disabled={busy} onClick={()=>select(false)}>Désélectionner</button></div>
   <div className="overflow-x-auto"><table className="w-full min-w-[640px] text-sm text-left"><thead className="bg-slate-50"><tr><th className="p-2">Élève</th><th className="p-2">Éléments à vérifier</th><th className="p-2">État</th></tr></thead><tbody>
   {rows.map(r=><tr key={r.studentId} className="border-t align-top"><th className="p-2"><label className="flex gap-2 items-start"><input type="checkbox" checked={r.selected} disabled={busy||!canReview(r,kind,day)} onChange={e=>patch(r.studentId,{selected:e.target.checked})}/>{r.studentName}</label></th><td className="p-2 space-y-2">
    {!r.proof?<p>{r.outcome==="saved"?"Enregistrement confirmé. Actualisation des preuves nécessaire.":"Preuves indisponibles. Aucune action."}</p>:r.proof.kind==="visa"?<><p>{r.proof.row.subjectName} · {r.proof.row.teachers.join(" / ")}</p><p>Moyenne : {formatDraftScore(r.proof.row.averageOn20)} / 20 · Coef. {r.proof.row.coefficient??"—"}</p><p className="whitespace-pre-wrap break-words">{r.proof.row.appreciation??"Appréciation manquante"}</p><p className="text-xs">{subjectSourceLabels[r.proof.row.state]} · {subjectVisaLabels[r.proof.row.visaState]}</p></>:<>
     <p>Moyenne générale : {formatDraftScore(r.proof.average)} / 20 · {sourceLabels[r.proof.view.sourceState]}</p><p className="text-xs">{councilLabels[r.proof.view.state]}</p>
     {r.proof.view.decision&&<div className="rounded border p-2 space-y-1"><p>{r.proof.view.decision.councilDate} · <span className="break-all">{r.proof.view.decision.reference}</span></p><p className="whitespace-pre-wrap break-words">{r.proof.view.decision.appreciation}</p><p>{distinctionLabels[r.proof.view.decision.distinction]} · {workSanctionLabels[r.proof.view.decision.workSanction]} · {attendanceSanctionLabels[r.proof.view.decision.attendanceSanction]}</p></div>}
     {kind==="council-propose"&&r.proof.view.canPropose&&r.outcome==="review"&&<div className="space-y-2">
      <textarea aria-label={"Appréciation du conseil : "+r.studentName} rows={3} maxLength={1000} className="sn-input w-full" value={r.form.appreciation} disabled={busy} onChange={e=>setForm(r.studentId,"appreciation",e.target.value)}/>
      {([{key:"distinction",label:"Distinction",labels:distinctionLabels},{key:"workSanction",label:"Sanction de travail",labels:workSanctionLabels},{key:"attendanceSanction",label:"Sanction d’assiduité",labels:attendanceSanctionLabels}] as const).map(x=><label key={x.key} className="block text-xs">{x.label}<select className="sn-input w-full" value={r.form[x.key]} disabled={busy} onChange={e=>setForm(r.studentId,x.key,e.target.value)}><option value="">Choisir explicitement</option>{Object.entries(x.labels).map(([key,label])=><option key={key} value={key}>{label}</option>)}</select></label>)}
     </div>}
    </>}
   </td><td className="p-2">{outcomes[r.outcome]}{r.outcome==="review"&&!canReview(r,kind,day)&&<p className="text-xs text-slate-600">{!r.proof?"Preuves indisponibles":r.proof.kind==="visa"&&r.proof.row.visaState==="valid"?"Visa déjà enregistré":r.proof.kind==="council"&&kind==="council-propose"&&r.proof.view.canPropose?"Date et choix explicites requis":"Dossier non éligible à cette action"}</p>}</td></tr>)}
   </tbody></table></div>
   <button type="button" className="sn-btn-primary" disabled={busy||!planned.length||kind==="council-propose"&&day>today} onClick={()=>void run()}>{kind==="visa"?"Viser":kind==="council-propose"?"Transmettre":"Confirmer"} {planned.length} dossier(s)</button>
   <p className="text-xs text-slate-600">{selectedCount} sélectionné(s) · traitement séquentiel, preuve contrôlée avant chaque action. Aucun acte implicite.</p>
  </>}
  {message&&<p role="status" className="text-sm">{message}</p>}
 </section>;
}
