import R25OperationalPedagogyPanel from "./R25OperationalPedagogyPanel";
import HostedBulletinPilotPanel from "./HostedBulletinPilotPanel";
import HostedBatchDraftPanel from "./HostedBatchDraftPanel";
import HostedBatchReviewPanel from "./HostedBatchReviewPanel";
import HostedBatchProductionPanel from "./HostedBatchProductionPanel";
import HostedPublicationPreparationPanel from "./HostedPublicationPreparationPanel";
import HostedSubjectVisaPanel from "./HostedSubjectVisaPanel";
import {isHostedPilot} from "../lib/pedagogicalBulletinPilotApi";
import {useEffect,useState} from "react";
import HostedSuggestionRulesPanel from "./HostedSuggestionRulesPanel";
import {useSuggestionRules} from "../lib/hostedSuggestionRulesApi";
import {appreciationFromRules} from "../lib/hostedSuggestionRulesModel";
import {readOwnDraft,saveOwnDraft,readSubjectRoster,readCoordinationRoster,readCoordinationPreview} from "../lib/pedagogicalBulletinDraftApi";
import {formatDraftScore,type DraftScope,type DraftText,type CoordinationPreview,type DraftRoster} from "../lib/pedagogicalBulletinDraftModel";
import type {TeacherOfficialSubjectAverages} from "@/features/teacher/lib/teacherOfficialAveragesModel";

const errorText=(cause:unknown)=>{
 const code=(cause as {code?:string})?.code;
 if(code==="40001")return "Une autre modification a été enregistrée. Actualisez le brouillon.";
 if(code==="PGRST202"||code==="42883")return "Ce module n'est pas encore installé sur la base sélectionnée.";
 return "Données indisponibles : vérifiez le programme approuvé, l'affectation et les habilitations.";
};

export function DraftEditor({scope,studentId,subjectId,onSaved,suggestionScore=null}:{scope:DraftScope;studentId:string;subjectId:string|null;onSaved?:()=>void;suggestionScore?:number|null}){
 const [current,setCurrent]=useState<DraftText|null>(null);
 const [body,setBody]=useState("");
 const [status,setStatus]=useState<"loading"|"ready"|"error">("loading");
 const [revision,setRevision]=useState(0);
 const [saving,setSaving]=useState(false);
 const [message,setMessage]=useState("");
 const [error,setError]=useState(false);
 const rules=useSuggestionRules(scope,studentId);
 const suggestion=appreciationFromRules(suggestionScore,rules.policy);
 const {schoolId,schoolYearId,classId,periodId}=scope;
 useEffect(()=>{
  let active=true;
  void readOwnDraft({schoolId,schoolYearId,classId,periodId},studentId,subjectId).then(r=>{
   if(!active)return;
   setCurrent(r.draft);setBody(r.draft?.body??"");setStatus("ready");
  }).catch(e=>{if(active){setStatus("error");setMessage(errorText(e));setError(true);}});
  return()=>{active=false;};
 },[schoolId,schoolYearId,classId,periodId,studentId,subjectId,revision]);
 async function save(){
  if(status!=="ready"||saving||!body.trim()||body.trim()===(current?.body??"")||body.trim().length>1000)return;
  setSaving(true);setMessage("");setError(false);
  try{
   await saveOwnDraft(scope,studentId,subjectId,current?.id??null,body);
   setStatus("loading");setRevision(n=>n+1);setMessage("Brouillon enregistré. Aucune publication.");onSaved?.();
  }catch(e){setError(true);setMessage(errorText(e));}
  finally{setSaving(false);}
 }
 return <section className="rounded-xl border border-blue-100 bg-blue-50/40 p-4 space-y-3">
  <h3 className="font-semibold">{subjectId?"Mon appréciation de matière":"Mon appréciation générale"}</h3>
  <p className="text-xs text-slate-600">Brouillon V2 privé. Chaque enregistrement conserve la version précédente. Il ne modifie aucune note et ne vaut pas validation.</p>
  {status==="loading"&&<p role="status">Chargement du brouillon…</p>}
  {status==="ready"&&<>
   <label className="block text-sm font-semibold">Appréciation
    <textarea className="sn-input mt-1 min-h-24 w-full" maxLength={1000} rows={4} value={body} disabled={saving} onChange={e=>setBody(e.target.value)} placeholder="Renseigner une appréciation pédagogique…"/>
   </label>
   {rules.unavailable&&<p className="text-xs text-amber-800">Modèles partagés indisponibles : la saisie manuelle reste possible.</p>}
   {suggestion&&!body.trim()&&!current&&<div className="rounded border bg-white p-3 text-sm"><p className="text-slate-600">Suggestion modifiable selon la moyenne : {suggestion}</p><button type="button" className="sn-btn-ghost" disabled={saving} onClick={()=>setBody(suggestion)}>Utiliser la suggestion</button></div>}
   <div className="flex flex-wrap items-center gap-3">
    <button type="button" className="sn-btn-primary" disabled={saving||!body.trim()||body.trim()===(current?.body??"")} onClick={()=>void save()}>{saving?"Enregistrement…":"Enregistrer le brouillon"}</button>
    <span className="text-xs text-slate-500">{body.length}/1000 caractères · {current?"Version enregistrée":"Non renseignée"}</span>
   </div>
  </>}
  {message&&<p role={error?"alert":"status"} className={error?"text-sm text-red-700":"text-sm text-emerald-700"}>{message}</p>}
  <button type="button" className="sn-btn-ghost" disabled={saving} onClick={()=>{if(status==="ready"&&body.trim()!==(current?.body??"")&&!window.confirm("Abandonner les modifications non enregistrées ?"))return;setStatus("loading");setMessage("");setRevision(n=>n+1);}}>Actualiser le brouillon</button>
  {subjectId&&isHostedPilot(scope,studentId)&&status==="ready"&&<HostedSubjectVisaPanel key={subjectId+"|"+studentId+"|"+(current?.id??"none")+"|"+revision} scope={scope} studentId={studentId} subjectId={subjectId} savedBody={current?.body??null} disabled={saving||body.trim()!==(current?.body??"")}/>}

 </section>;
}

export function SubjectDraftPanel({scope,subjectId}:{scope:DraftScope;subjectId:string}){
 return <ScopedSubjectDraftPanel key={[scope.schoolId,scope.schoolYearId,scope.classId,scope.periodId,subjectId].join("|")} scope={scope} subjectId={subjectId}/>;
}
function ScopedSubjectDraftPanel({scope,subjectId}:{scope:DraftScope;subjectId:string}){
 const [data,setData]=useState<TeacherOfficialSubjectAverages|null>(null);
 const [error,setError]=useState("");
 const [choice,setChoice]=useState("");
 const [revision,setRevision]=useState(0);
 const [draftRevision,setDraftRevision]=useState(0);
 const [mode,setMode]=useState<"individual"|"class"|"visa">("individual");
 const [batchBusy,setBatchBusy]=useState(false);
 const {schoolId,schoolYearId,classId,periodId}=scope;
 useEffect(()=>{
  let active=true;
  void readSubjectRoster({schoolId,schoolYearId,classId,periodId},subjectId).then(r=>{if(active)setData(r);}).catch(e=>{if(active)setError(errorText(e));});
  return()=>{active=false;};
 },[schoolId,schoolYearId,classId,periodId,subjectId,revision]);
 const current=data&&data.schoolId===schoolId&&data.schoolYearId===schoolYearId&&data.classId===classId&&data.periodId===periodId&&data.subjectId===subjectId?data:null;
 const selected=current?.students.find(r=>r.studentId===choice)??(current?.students.length===1?current.students[0]:undefined);
 const batchAvailable=!!current?.students.some(s=>isHostedPilot(scope,s.studentId));
 const classMode=batchAvailable&&mode==="class";
 const visaMode=batchAvailable&&mode==="visa";
 function switchMode(next:"individual"|"class"|"visa"){
  if(batchBusy||next===mode)return;
  if(window.confirm("Changer de vue ? Les saisies non enregistrées de la vue actuelle seront abandonnées."))setMode(next);
 }
 return <div className="space-y-4">
  <div className="flex flex-wrap justify-between gap-2"><h3 className="font-semibold">Élèves de ma matière</h3><button type="button" className="sn-btn-ghost" disabled={batchBusy} onClick={()=>{setData(null);setError("");setRevision(n=>n+1);}}>Actualiser les résultats</button></div>
  {error?<p role="alert" className="text-red-700">{error}</p>:!current?<p role="status">Chargement…</p>:<>
   {batchAvailable&&<div className="flex flex-wrap gap-2"><button type="button" aria-pressed={!classMode&&!visaMode} disabled={batchBusy} className={!classMode&&!visaMode?"sn-btn-primary":"sn-btn-ghost"} onClick={()=>switchMode("individual")}>Dossier individuel</button><button type="button" aria-pressed={classMode} disabled={batchBusy} className={classMode?"sn-btn-primary":"sn-btn-ghost"} onClick={()=>switchMode("class")}>Appréciations par classe</button><button type="button" aria-pressed={visaMode} disabled={batchBusy} className={visaMode?"sn-btn-primary":"sn-btn-ghost"} onClick={()=>switchMode("visa")}>Visas par matière</button></div>}
   {classMode?<HostedBatchDraftPanel key={[schoolId,schoolYearId,classId,periodId,subjectId,revision].join("|")} scope={scope} subjectId={subjectId} roster={current} onSaved={()=>setDraftRevision(n=>n+1)} onBusy={setBatchBusy}/>:visaMode?<HostedBatchReviewPanel key={"visa|"+revision} scope={scope} students={current.students} subjectId={subjectId} kind="visa" onBusy={setBatchBusy}/>:<>
   <label className="block space-y-1 text-sm font-semibold">Élève
    <select className="sn-input w-full" value={selected?.studentId??""} onChange={e=>setChoice(e.target.value)}>
     <option value="">Sélectionner un élève ({current.students.length})</option>{current.students.map(s=><option key={s.studentId} value={s.studentId}>{s.studentName}</option>)}
    </select>
   </label>
   {selected&&<>
    <p className="rounded-lg bg-slate-50 p-3 text-sm">Moyenne de mes évaluations : <strong>{formatDraftScore(selected.averageOn20)} / 20</strong> · {selected.publishedAssessments}/{selected.includedAssessments} évaluations renseignées.</p>
    <R25OperationalPedagogyPanel scope={scope} studentId={selected.studentId} role="subject" subjectId={subjectId} legacy={<DraftEditor key={selected.studentId+"|"+revision+"|"+draftRevision} scope={scope} studentId={selected.studentId} subjectId={subjectId} suggestionScore={selected.includedAssessments>0&&selected.publishedAssessments===selected.includedAssessments?selected.averageOn20:null}/>}/>
   </>}
   </>}
  </>}
 </div>;
}

export function CoordinationDraftPanel({scope,teacher}:{scope:DraftScope;teacher:boolean}){
 return <ScopedCoordinationDraftPanel key={[scope.schoolId,scope.schoolYearId,scope.classId,scope.periodId,teacher].join("|")} scope={scope} teacher={teacher}/>;
}
function ScopedCoordinationDraftPanel({scope,teacher}:{scope:DraftScope;teacher:boolean}){
 const [data,setData]=useState<DraftRoster|null>(null);
 const [error,setError]=useState("");
 const [choice,setChoice]=useState("");
 const [revision,setRevision]=useState(0);
 const [mode,setMode]=useState<"individual"|"council"|"production"|"rules"|"publication">("individual"),[batchBusy,setBatchBusy]=useState(false);
 const classMode=mode==="council";
 function switchMode(next:typeof mode){if(!batchBusy&&mode!==next&&window.confirm("Changer de vue ? Les saisies non enregistrées seront abandonnées."))setMode(next); }
 const {schoolId,schoolYearId,classId,periodId}=scope;
 useEffect(()=>{
  let active=true;
  void readCoordinationRoster({schoolId,schoolYearId,classId,periodId}).then(r=>{if(active){if(teacher&&!r.canEditGeneral){setError("Mandat de professeur principal indisponible.");return;}setData(r);}}).catch(e=>{if(active)setError(errorText(e));});
  return()=>{active=false;};
 },[schoolId,schoolYearId,classId,periodId,revision,teacher]);
 const pilot=data?.students.find(s=>isHostedPilot(scope,s.studentId));
 const batchAvailable=!!pilot;
 const selected=data?.students.find(r=>r.studentId===choice)??(data?.students.length===1?data.students[0]:undefined);
 return <div className="space-y-4">
  <div className="flex flex-wrap justify-between gap-2"><h3 className="font-semibold">Dossier pédagogique individuel</h3><button type="button" className="sn-btn-ghost" disabled={batchBusy} onClick={()=>{setData(null);setError("");setRevision(n=>n+1);}}>Actualiser</button></div>
  {error?<p role="alert" className="text-red-700">{error}</p>:!data?<p role="status">Chargement des élèves…</p>:<>
   {batchAvailable&&<div className="flex flex-wrap gap-2"><button type="button" className={mode==="individual"?"sn-btn-primary":"sn-btn-ghost"} disabled={batchBusy} onClick={()=>switchMode("individual")}>Dossier individuel</button><button type="button" className={classMode?"sn-btn-primary":"sn-btn-ghost"} disabled={batchBusy} onClick={()=>switchMode("council")}>Conseil par classe</button><button type="button" className={mode==="production"?"sn-btn-primary":"sn-btn-ghost"} disabled={batchBusy} onClick={()=>switchMode("production")}>Bulletins par classe</button>{!teacher&&<button type="button" className={mode==="rules"?"sn-btn-primary":"sn-btn-ghost"} disabled={batchBusy} onClick={()=>switchMode("rules")}>Modèles et critères</button>}{!teacher&&<button type="button" className={mode==="publication"?"sn-btn-primary":"sn-btn-ghost"} disabled={batchBusy} onClick={()=>switchMode("publication")}>Préparer la publication</button>}</div>}
   {mode==="publication"&&!teacher&&pilot?<HostedPublicationPreparationPanel key={pilot.studentId+"|"+revision} scope={scope} student={pilot} onBusy={setBatchBusy}/>:mode==="rules"&&!teacher&&pilot?<HostedSuggestionRulesPanel key={"rules|"+revision} scope={scope} studentId={pilot.studentId} onBusy={setBatchBusy}/>:mode==="production"&&batchAvailable?<HostedBatchProductionPanel key={"production|"+revision} scope={scope} students={data.students} teacher={teacher} onBusy={setBatchBusy}/>:classMode&&batchAvailable?<HostedBatchReviewPanel key={"council|"+revision} scope={scope} students={data.students} kind={teacher?"council-propose":"council-confirm"} onBusy={setBatchBusy}/>:<>
   <label className="block space-y-1 text-sm font-semibold">Élève
    <select className="sn-input w-full" value={selected?.studentId??""} onChange={e=>setChoice(e.target.value)}>
     <option value="">Sélectionner un élève ({data.students.length})</option>{data.students.map(s=><option key={s.studentId} value={s.studentId}>{s.studentName}</option>)}
    </select>
   </label>
   {selected&&<CoordinationDetail key={selected.studentId+"|"+revision} scope={scope} studentId={selected.studentId} teacher={teacher}/>}
   </>}
  </>}
 </div>;
}

function CoordinationDetail({scope,studentId,teacher}:{scope:DraftScope;studentId:string;teacher:boolean}){
 return <R25OperationalPedagogyPanel scope={scope} studentId={studentId} role={teacher?"principal":"admin"} legacy={<LegacyCoordinationDetail scope={scope} studentId={studentId} teacher={teacher}/>}/>;
}
function LegacyCoordinationDetail({scope,studentId,teacher}:{scope:DraftScope;studentId:string;teacher:boolean}){
 const [data,setData]=useState<CoordinationPreview|null>(null);
 const [error,setError]=useState("");
 const [revision,setRevision]=useState(0);
 const {schoolId,schoolYearId,classId,periodId}=scope;
 useEffect(()=>{
  let active=true;
  void readCoordinationPreview({schoolId,schoolYearId,classId,periodId},studentId).then(r=>{if(active)setData(r);}).catch(e=>{if(active){setData(null);setError(errorText(e));}});
  return()=>{active=false;};
 },[schoolId,schoolYearId,classId,periodId,studentId,revision]);
 if(error)return <p role="alert" className="text-red-700">{error}</p>;
 if(!data)return <p role="status">Chargement de l'aperçu du bulletin…</p>;
 return <div className="space-y-4">
  <div className="rounded-xl border border-slate-200 p-4 flex flex-wrap justify-between gap-3">
   <div><p className="text-xs font-bold text-indigo-700 uppercase">Brouillon pédagogique — non officiel</p><h3 className="font-bold">{data.studentName}</h3><p className="text-sm text-slate-600">{data.readySubjects}/{data.expectedSubjects} matières calculables</p></div>
   <div><p className="text-xs text-slate-500">Moyenne générale / 20</p><p className="text-2xl font-bold">{formatDraftScore(data.averageOn20)}</p></div>
  </div>
  <div className="overflow-x-auto rounded-xl border border-slate-200">
   <table className="w-full min-w-[600px] text-left text-sm"><thead className="bg-slate-50"><tr><th className="p-3">Matière</th><th className="p-3">Coef.</th><th className="p-3">Moyenne / 20</th><th className="p-3">Appréciations des enseignants</th></tr></thead>
   <tbody>{data.subjects.map(s=><tr key={s.subjectId} className="border-t border-slate-100"><th scope="row" className="p-3 font-medium">{s.subjectName}</th><td className="p-3">{s.coefficient??"—"}</td><td className="p-3">{formatDraftScore(s.averageOn20)}</td><td className="p-3">
    {data.comments.some(c=>c.subjectId===s.subjectId)?data.comments.filter(c=>c.subjectId===s.subjectId).map(c=><div key={c.id} className="mb-2"><p className="text-xs font-semibold text-slate-500">{c.authorName}</p><p className="whitespace-pre-wrap break-words">{c.body}</p></div>):<span className="text-slate-500">Non renseignée</span>}
   </td></tr>)}</tbody></table>
  </div>
  <div className="rounded-xl border border-slate-200 p-4"><h3 className="font-semibold">Appréciation générale actuelle</h3>
   {data.comments.some(c=>c.subjectId===null)?data.comments.filter(c=>c.subjectId===null).map(c=><div key={c.id} className="mt-2"><p className="text-xs font-semibold text-slate-500">{c.authorName}</p><p className="whitespace-pre-wrap break-words">{c.body}</p></div>):<p className="text-sm text-slate-500">Non renseignée</p>}
  </div>
  {teacher&&data.canEditGeneral&&<DraftEditor scope={scope} studentId={studentId} subjectId={null} suggestionScore={data.expectedSubjects>0&&data.readySubjects===data.expectedSubjects?data.averageOn20:null} onSaved={()=>setRevision(n=>n+1)}/>}
  {!teacher&&<p className="text-xs font-semibold text-slate-600">Aucune modification pédagogique par l’administration.</p>}
  {isHostedPilot(scope,studentId)&&<HostedBulletinPilotPanel key={[schoolId,schoolYearId,classId,periodId,studentId].join("|")} scope={scope} studentId={studentId} teacher={teacher} live={data}/>}
 </div>;
}
