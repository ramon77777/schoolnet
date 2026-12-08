import {useEffect,useRef,useState} from "react";
import {useSuggestionRules} from "../lib/hostedSuggestionRulesApi";
import {isHostedPilot} from "../lib/pedagogicalBulletinPilotApi";
import {readOwnDraft,readSubjectRoster,saveOwnDraft} from "../lib/pedagogicalBulletinDraftApi";
import {formatDraftScore,type DraftScope} from "../lib/pedagogicalBulletinDraftModel";
import {type TeacherOfficialSubjectAverages} from "@/features/teacher/lib/teacherOfficialAveragesModel";
import {BATCH_DRAFT_LIMIT,makeBatchDraftRow,planBatchDrafts,sameBatchSource,type BatchDraftRow} from "../lib/hostedBatchDraftModel";
const labels:Record<BatchDraftRow["status"],string>={eligible:"À compléter",existing:"Déjà renseignée",incomplete:"Résultats incomplets",unavailable:"Lecture non confirmée",saved:"Enregistrée",changed:"Source modifiée",unconfirmed:"À revérifier"};
export default function HostedBatchDraftPanel({scope,subjectId,roster,onSaved,onBusy}:{scope:DraftScope;subjectId:string;roster:TeacherOfficialSubjectAverages;onSaved:()=>void;onBusy:(busy:boolean)=>void}){
 const [rows,setRows]=useState<BatchDraftRow[]>([]);
 const [busy,setBusy]=useState(false),[message,setMessage]=useState(""),[page,setPage]=useState(0);
 const active=useRef(true),running=useRef(false),stop=useRef(false);
 useEffect(()=>{active.current=true;return()=>{active.current=false;stop.current=true;};},[]);
 const rules=useSuggestionRules(scope,roster.students.find(s=>isHostedPilot(scope,s.studentId))?.studentId??null);
 const eligible=rows.filter(r=>r.status==="eligible");
 const planned=planBatchDrafts(rows);
 const update=(id:string,patch:Partial<BatchDraftRow>)=>{if(active.current)setRows(old=>old.map(r=>r.studentId===id?{...r,...patch}:r));};
 async function load(nextPage:number){
  if(running.current||rules.loading)return;
  if(rows.some(r=>r.selected)&&!window.confirm("Abandonner la sélection non enregistrée ?"))return;
  running.current=true;stop.current=false;setBusy(true);onBusy(true);setMessage("");setRows([]);setPage(nextPage);
  const chunk=roster.students.slice(nextPage*BATCH_DRAFT_LIMIT,(nextPage+1)*BATCH_DRAFT_LIMIT);
  const result:BatchDraftRow[]=[];
  try{
   for(const student of chunk){
    if(!active.current||stop.current)break;
    if(student.state!=="ready"){result.push(makeBatchDraftRow(student,null));continue;}
    try{const draft=await readOwnDraft(scope,student.studentId,subjectId);result.push(makeBatchDraftRow(student,draft.draft,false,rules.policy));}
    catch{result.push(makeBatchDraftRow(student,null,true));}
   }
   if(active.current){setRows(result);setMessage(stop.current?"Lecture interrompue. Actualisez avant de continuer.":"Vérifiez les suggestions, sélectionnez les lignes à enregistrer.");}
  }finally{running.current=false;if(active.current){setBusy(false);onBusy(false);}}
 }
 async function save(){
  if(running.current||!planned.length||!window.confirm("Enregistrer les "+planned.length+" appréciation(s) sélectionnée(s) comme brouillons privés ? Aucune note, aucun visa ni bulletin ne sera validé."))return;
  running.current=true;stop.current=false;setBusy(true);onBusy(true);setMessage("");
  let saved=0,unconfirmed=0,changed=0;
  try{
   const fresh=await readSubjectRoster(scope,subjectId);
   if(!active.current||stop.current)return;
   for(const row of planned){
    if(!active.current||stop.current)break;
    if(!sameBatchSource(row,fresh.students.find(s=>s.studentId===row.studentId))){changed++;update(row.studentId,{status:"changed",selected:false});continue;}
    try{
     const current=await readOwnDraft(scope,row.studentId,subjectId);
     if(!active.current||stop.current)break;
     if(current.draft){changed++;update(row.studentId,{status:"existing",body:current.draft.body,selected:false});continue;}
     // Null expected ID is the existing server-side optimistic check.
     // Never replace another draft and never retry an unconfirmed write automatically.
     await saveOwnDraft(scope,row.studentId,subjectId,null,row.body);
     saved++;update(row.studentId,{status:"saved",selected:false});
    }catch{unconfirmed++;update(row.studentId,{status:"unconfirmed",selected:false});}
   }
   if(active.current){
    setMessage(saved+" enregistré(s), "+changed+" modifié(s) ou déjà renseigné(s), "+unconfirmed+" à revérifier. "+(stop.current?"Traitement interrompu. ":"")+"Aucun visa enregistré.");
    if(saved>0||unconfirmed>0)onSaved();
   }
  }catch{if(active.current)setMessage("Résultats non confirmés. Actualisez avant toute nouvelle tentative.");}
  finally{running.current=false;if(active.current){setBusy(false);onBusy(false);}}
 }
 const pages=Math.ceil(roster.students.length/BATCH_DRAFT_LIMIT);
 return <section className="rounded-xl border border-indigo-200 bg-white p-4 space-y-3">
  <header><h4 className="font-semibold">Préparer les appréciations par matière</h4><p className="text-xs text-slate-600">{rules.unavailable?"Modèles indisponibles : saisie manuelle. ":rules.version?"Modèles partagés v"+rules.version+". ":"Modèles rédactionnels proposés. "}Un tableau pour les brouillons manquants. Chaque texte est vérifié et sélectionné par l’enseignant. Les appréciations existantes ne sont jamais remplacées.</p></header>
  <div className="flex flex-wrap gap-2 items-center">
   <button type="button" className="sn-btn-ghost" disabled={busy||!pages||rules.loading} onClick={()=>void load(page)}>{rows.length?"Actualiser le tableau":"Charger le tableau"}</button>
   {pages>1&&<><button type="button" className="sn-btn-ghost" disabled={busy||page===0} onClick={()=>void load(page-1)}>Précédent</button><span className="text-xs">Page {page+1}/{pages}</span><button type="button" className="sn-btn-ghost" disabled={busy||page+1>=pages} onClick={()=>void load(page+1)}>Suivant</button></>}
   {busy&&<button type="button" className="sn-btn-ghost" onClick={()=>{stop.current=true;}}>Arrêter après l’opération en cours</button>}
  </div>
  {rows.length>0&&<>
   <p className="text-sm">{rows.length} dossiers · {eligible.length} à compléter · {planned.length} sélectionnés</p>
   {rows.some(r=>r.selected)&&!planned.length&&<p role="status" className="text-sm text-amber-800">La sélection contient un brouillon invalide. Corrigez-le ou désélectionnez-le avant d’enregistrer.</p>}
   <div className="flex flex-wrap gap-2">
    <button type="button" className="sn-btn-ghost" disabled={busy||!eligible.length} onClick={()=>setRows(old=>old.map(r=>({...r,selected:r.status==="eligible"})))}>Sélectionner les brouillons proposés</button>
    <button type="button" className="sn-btn-ghost" disabled={busy} onClick={()=>setRows(old=>old.map(r=>({...r,selected:false})))}>Désélectionner</button>
   </div>
   <div className="overflow-x-auto"><table className="w-full min-w-[560px] text-sm text-left"><thead className="bg-slate-50"><tr><th className="p-2">Élève</th><th className="p-2">Moyenne</th><th className="p-2">Appréciation à vérifier</th><th className="p-2">État</th></tr></thead><tbody>
   {rows.map(row=><tr key={row.studentId} className="border-t align-top"><th className="p-2"><label className="flex gap-2 items-start"><input type="checkbox" checked={row.selected} disabled={busy||row.status!=="eligible"} onChange={e=>update(row.studentId,{selected:e.target.checked})}/>{row.studentName}</label></th><td className="p-2">{formatDraftScore(row.averageOn20)}</td><td className="p-2">{row.status==="eligible"?<textarea aria-label={"Appréciation pour "+row.studentName} rows={3} maxLength={1000} className="sn-input w-full" disabled={busy} value={row.body} onChange={e=>update(row.studentId,{body:e.target.value,selected:false})}/>:<p className="whitespace-pre-wrap break-words">{row.body||"—"}</p>}</td><td className="p-2">{labels[row.status]}</td></tr>)}
   </tbody></table></div>
   <button type="button" className="sn-btn-primary" disabled={busy||!planned.length} onClick={()=>void save()}>Enregistrer {planned.length} brouillon(s) sélectionné(s)</button>
   <p className="text-xs text-slate-600">Traitement séquentiel limité à 25 élèves par page. Un brouillon non confirmé doit être relu avant de réessayer.</p>
  </>}
  {message&&<p role="status" className="text-sm">{message}</p>}
 </section>;
}
