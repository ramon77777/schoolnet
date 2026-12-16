import {useCallback,useEffect,useRef,useState} from "react";
import {Link} from "react-router-dom";
import {R25Header} from "../components/R25PublicationViews";
import {R25AdminCircuitSummary,R25AdminDecision,R25AdminPick} from "../components/R25AdminPublicationViews";
import {displayName,inputClass,selectLabel} from "../lib/r25AdminPresentation";
import {readR25AdminSchools,readR25AdminScopes,readR25AdminOpening,readR25AdminStudents,readR25AdminStaff,readR25AdminCircuit,readR25AdminRecipients,readR25AdminGrants,executeR25Admin,r25AdminError} from "../lib/r25PublicationUiApi";
import {adminCircuitActions,adminRevisionLabel,formatR25Date,modeName,type R25Viewer,type R25AdminSchool,type R25AdminScope,type R25AdminContext,type R25AdminCircuit,type R25AdminPlan} from "../lib/r25PublicationUiModel";
type Load<T>={data:T|null;error:string|null};
function useRead<T>(loader:(signal:AbortSignal)=>Promise<T>){
 const [result,setResult]=useState<{loader:typeof loader;value:Load<T>}|null>(null);
 useEffect(()=>{const c=new AbortController();void loader(c.signal).then(data=>{if(!c.signal.aborted)setResult({loader,value:{data,error:null}});}).catch(e=>{if(!c.signal.aborted)setResult({loader,value:{data:null,error:r25AdminError(e)}});});return()=>c.abort();},[loader]);
 return result?.loader===loader?result.value:null;
}
function ReadStatus({record}:{record:Load<unknown>|null}){
 return !record?<p role="status" className="text-sm text-slate-600">Vérification des données…</p>:record.error?<p role="alert" className="rounded-xl bg-rose-50 p-3 text-sm text-rose-800">{record.error}</p>:null;
}
type Run=(plan:R25AdminPlan,reason:string,days:number)=>void;
type Shared={viewer:R25Viewer;school:R25AdminSchool;busy:boolean;run:Run};
type Scoped=Shared&{scope:R25AdminScope;circuit:R25AdminCircuit};
function ScopeStudentPicker({viewer,school,busy,run,opening,context}:{viewer:R25Viewer;school:R25AdminSchool;busy:boolean;run:Run;opening:Awaited<ReturnType<typeof readR25AdminOpening>>;context:R25AdminContext}){
 const loader=useCallback((s:AbortSignal)=>readR25AdminStudents(viewer,context,s),[viewer,context]),record=useRead(loader);
 const [studentId,setStudent]=useState(""),[approverId,setApprover]=useState("");
 const student=record?.data?.find(s=>s.studentId===studentId),approver=opening.staff.find(s=>s.userId===approverId&&s.userId!==context.teacherId);
 return <div className="space-y-4"><ReadStatus record={record}/><R25AdminPick label="Élève inscrit dans la classe" value={studentId} disabled={busy} onChange={setStudent} options={(record?.data??[]).map(s=>({id:s.studentId,name:selectLabel(s.studentName,s.studentId)}))}/><R25AdminPick label="Approbateur pédagogique" value={approverId} disabled={busy} onChange={setApprover} options={opening.staff.filter(s=>s.userId!==context.teacherId).map(s=>({id:s.userId,name:selectLabel(s.name,s.userId)}))}/>
 {student&&approver&&<R25AdminDecision key={student.studentId+"|"+approver.userId} title="Ouvrir le périmètre pédagogique" description={displayName(student.studentName)+" · "+context.className+" · "+context.periodName+" · Professeur principal : "+context.teacherName+" · Approbateur : "+approver.name+" · "+modeName(opening.config.mode)+". La politique du bulletin est créée dans la même transaction."} withDays disabled={busy} onConfirm={(reason,days)=>run({kind:"open_scope",school,config:opening.config,context,student,approver},reason,days)}/>}</div>;
}
function ScopeCreator(props:Shared){
 const {viewer,school,busy}=props;
 const loader=useCallback((s:AbortSignal)=>readR25AdminOpening(viewer,school,s),[viewer,school]),record=useRead(loader);
 const [contextId,setContext]=useState("");
 const opening=record?.data,context=opening?.contexts.find(c=>c.curriculumId===contextId);
 return <section className="sn-card min-w-0 space-y-4 p-5"><h2 className="text-lg font-extrabold text-slate-950">Nouveau périmètre pédagogique</h2><p className="text-sm leading-6 text-slate-600">Choisissez un programme approuvé et un mandat de professeur principal existant. Le pilote accepte un seul périmètre par version de configuration, une à deux matières, et sept jours au maximum.</p><ReadStatus record={record}/>
 {opening&&!opening.config.configured&&<p className="rounded-xl bg-amber-50 p-3 text-sm text-amber-950">Configurez d’abord le mode de publication de cet établissement.</p>}
 {opening?.config.configured&&<><p className="text-sm font-semibold">{modeName(opening.config.mode)} · V{opening.config.version}</p><R25AdminPick label="Année, classe, période et professeur principal" value={contextId} disabled={busy} onChange={setContext} options={opening.contexts.map(c=>({id:c.curriculumId,name:c.schoolYearName+" · "+c.className+" · "+c.periodName+" · "+c.teacherName+" ("+c.subjectCount+" matière(s))"}))}/>{context&&<ScopeStudentPicker key={context.curriculumId} {...props} opening={opening} context={context}/>}</>}
 </section>;
}
function BindCreator({viewer,school,busy,run,scope,circuit}:Scoped){
 const loader=useCallback((s:AbortSignal)=>readR25AdminStaff(viewer,school.id,s),[viewer,school.id]),record=useRead(loader);
 const [authorizerId,setAuthorizer]=useState(""),[publisherId,setPublisher]=useState("");
 const staff=record?.data??[],approver=staff.find(x=>x.userId===circuit.approverId),simple=circuit.mode==="simplified",authorizer=simple?approver:staff.find(x=>x.userId===authorizerId&&x.userId!==circuit.approverId&&x.userId!==scope.teacherId),publisher=simple?approver:staff.find(x=>x.userId===publisherId&&x.userId!==circuit.approverId&&x.userId!==scope.teacherId&&x.userId!==authorizer?.userId);
 const available=staff.filter(x=>x.userId!==circuit.approverId&&x.userId!==scope.teacherId);
 return <section className="sn-card min-w-0 space-y-4 p-5"><h2 className="text-lg font-extrabold text-slate-950">Attribution du circuit de publication</h2><ReadStatus record={record}/><p className="text-sm">Approbateur : <strong>{approver?selectLabel(approver.name,approver.userId):"Non disponible dans les affiliations actives"}</strong></p>
 {simple?<p className="rounded-xl bg-indigo-50 p-3 text-sm text-indigo-950">En mode simplifié, l’approbateur assume également l’autorisation et la publication.</p>:<><R25AdminPick label="Responsable des autorisations" value={authorizerId} disabled={busy} onChange={id=>{setAuthorizer(id);setPublisher("");}} options={available.map(x=>({id:x.userId,name:selectLabel(x.name,x.userId)}))}/><R25AdminPick label="Responsable de la publication" value={publisherId} disabled={busy||!authorizer} onChange={setPublisher} options={available.filter(x=>x.userId!==authorizer?.userId).map(x=>({id:x.userId,name:selectLabel(x.name,x.userId)}))}/></>}
 {approver&&authorizer&&publisher&&<R25AdminDecision key={authorizer.userId+"|"+publisher.userId} title="Attribuer et ouvrir le circuit" description={displayName(scope.studentName)+" · "+adminRevisionLabel(circuit)+" · Approbateur : "+approver.name+" · Autorisateur : "+authorizer.name+" · Publication : "+publisher.name+". La fenêtre et les trois responsabilités sont enregistrées ensemble, sans publier le bulletin. La révision doit être approuvée ; pour R2 et suivantes, le PDF et le visa doivent déjà être enregistrés."} withDays disabled={busy} onConfirm={(reason,days)=>run({kind:"bind_open",school,scope,circuit,authorizer,publisher},reason,days)}/>}</section>;
}
function GrantCreator({viewer,school,scope,circuit,busy,run}:Scoped){
 const loader=useCallback((s:AbortSignal)=>readR25AdminRecipients(viewer,circuit,s),[viewer,circuit]),record=useRead(loader);
 const [id,setId]=useState(""),recipient=record?.data?.find(x=>x.recipientId===id);
 return <div className="space-y-3"><ReadStatus record={record}/><R25AdminPick label="Destinataire éligible" value={id} disabled={busy} onChange={setId} options={(record?.data??[]).map(x=>({id:x.recipientId,name:(x.role==="student"?"Élève : ":"Parent : ")+selectLabel(x.recipientName,x.recipientId)}))}/>
 {recipient&&<R25AdminDecision key={recipient.recipientId} title="Autoriser cet accès familial" description={recipient.recipientName+" · "+(recipient.role==="student"?"Élève":"Parent")+" · "+adminRevisionLabel(circuit)+". L’accès ne sera possible que si le spécimen est publié et si les contrôles restent valides. Durée plafonnée par le périmètre."} withDays disabled={busy} onConfirm={(reason,days)=>run({kind:"family_grant",school,scope,circuit,recipient},reason,days)}/>}</div>;
}
function FamilyAdmin(props:Scoped){
 const {viewer,school,scope,circuit,busy,run}=props,actions=adminCircuitActions(circuit,school.status==="active");
 const loader=useCallback((s:AbortSignal)=>readR25AdminGrants(viewer,circuit,s),[viewer,circuit]),record=useRead(loader);
 return <section className="sn-card min-w-0 space-y-4 p-5"><h2 className="text-lg font-extrabold text-slate-950">Autorisations familiales · {adminRevisionLabel(circuit)}</h2><p className="text-sm leading-6 text-slate-600">Les autorisations sont propres à cette révision et ne sont jamais transférées automatiquement. Elles ne constituent pas une preuve de téléchargement. Une révocation bloque les nouveaux accès, sans effacer les copies déjà téléchargées.</p><ReadStatus record={record}/>{record?.data?.length===0&&<p className="text-sm text-slate-600">Aucune autorisation enregistrée.</p>}
 {record?.data?.map(grant=><div key={grant.grantId} className="space-y-2 rounded-xl border border-slate-200 p-3"><p className="break-words font-bold text-slate-900">{displayName(grant.recipientName)} · {grant.role==="parent"?"Parent":"Élève"}</p><p className="text-xs text-slate-600">Validité enregistrée : {formatR25Date(grant.validUntil)} · {grant.revokedAt?"Révoquée le "+formatR25Date(grant.revokedAt):"Non révoquée"}</p>{!grant.revokedAt&&<R25AdminDecision title="Révoquer l’autorisation" description={"Retirer l’accès nominatif de "+displayName(grant.recipientName)+" · "+adminRevisionLabel(circuit)+". Aucun renouvellement ou réattribution automatique."} disabled={busy} danger onConfirm={(reason,days)=>run({kind:"family_revoke",school,scope,circuit,grant},reason,days)}/>}</div>)}
 {record?.data&&actions.grant&&<GrantCreator {...props}/>}</section>;
}
function CircuitPanel(props:Shared&{scope:R25AdminScope}){
 const {viewer,school,scope,busy,run}=props,loader=useCallback((s:AbortSignal)=>readR25AdminCircuit(viewer,scope,s),[viewer,scope]),record=useRead(loader),circuit=record?.data;
 if(!circuit)return <section className="sn-card p-5"><ReadStatus record={record}/></section>;
 const actions=adminCircuitActions(circuit,school.status==="active"),shared={...props,circuit},student=displayName(scope.studentName);
 return <div className="min-w-0 space-y-4"><R25AdminCircuitSummary scope={scope} circuit={circuit}/>
 {actions.bind&&scope.policyId&&<BindCreator {...shared}/>}
 {circuit.bindingId&&<FamilyAdmin {...shared}/>}
 {(actions.abandon||actions.withdraw||actions.close)&&<section className="sn-card space-y-3 p-5"><h2 className="text-lg font-extrabold text-slate-950">Supervision et clôture</h2>
 {actions.abandon&&<R25AdminDecision title="Abandonner le circuit" description={"Abandon définitif du circuit de "+student+" · "+adminRevisionLabel(circuit)+". Cette action ne clôture pas automatiquement le périmètre."} danger disabled={busy} onConfirm={(reason,days)=>run({kind:"abandon",school,scope,circuit},reason,days)}/>}
 {actions.withdraw&&<R25AdminDecision title="Retrait d’urgence" description={"Retirer le spécimen publié de "+student+" · "+adminRevisionLabel(circuit)+" et bloquer les nouveaux téléchargements. Les copies déjà téléchargées ne sont pas effacées."} danger disabled={busy} onConfirm={(reason,days)=>run({kind:"emergency_withdraw",school,scope,circuit},reason,days)}/>}
 {actions.close&&<R25AdminDecision title="Clôturer le périmètre" description={"Clôturer définitivement le périmètre de "+student+". Aucun retrait ou abandon n’est déclenché implicitement."} danger disabled={busy} onConfirm={(reason,days)=>run({kind:"close_scope",school,scope,circuit},reason,days)}/>}</section>}
 </div>;
}
function Workspace(props:Shared){
 const {viewer,school,busy}=props,loader=useCallback((s:AbortSignal)=>readR25AdminScopes(viewer,school.id,s),[viewer,school.id]),record=useRead(loader);
 const [scopeId,setScopeId]=useState(""),[search,setSearch]=useState("");
 const selected=record?.data?.find(s=>s.scopeId===scopeId);
 const norm=(s:string)=>s.toLocaleLowerCase("fr-FR").normalize("NFD").replace(/[\u0300-\u036f]/g,"");
 const scopes=(record?.data??[]).filter(s=>s.scopeId===scopeId||norm([s.studentName,s.className,s.periodName,s.schoolYearName,adminRevisionLabel(s)].join(" ")).includes(norm(search.trim())));
 return <div className="space-y-5"><section className="sn-card space-y-4 p-5"><h2 className="text-lg font-extrabold text-slate-950">Périmètres et circuits enregistrés</h2><ReadStatus record={record}/><label className="block text-sm font-semibold text-slate-700">Rechercher un dossier<input className={inputClass} type="search" disabled={busy} value={search} onChange={e=>setSearch(e.target.value)} placeholder="Élève, classe, année ou période"/></label><R25AdminPick label="Dossier à superviser" value={scopeId} disabled={busy} onChange={setScopeId} options={scopes.map(s=>({id:s.scopeId,name:displayName(s.studentName)+" · "+displayName(s.className)+" · "+displayName(s.periodName)+" · "+adminRevisionLabel(s)+" · Config. V"+s.configurationVersion+" · "+s.scopeId.slice(-8)}))}/></section>
 <div className="grid items-start gap-5 xl:grid-cols-2">{school.status==="active"&&<ScopeCreator {...props}/>}<div className="min-w-0">{selected?<CircuitPanel key={selected.scopeId+"|"+selected.caseVersion+"|"+selected.caseState} {...props} scope={selected}/>:<section className="sn-card p-5 text-sm text-slate-600">Sélectionnez un dossier enregistré pour consulter son circuit et gérer ses autorisations.</section>}</div></div>
 </div>;
}
export default function R25AdminPublication({viewer}:{viewer:R25Viewer}){
 const [schoolId,setSchool]=useState(""),[search,setSearch]=useState(""),[epoch,setEpoch]=useState(0),[schoolEpoch,setSchoolEpoch]=useState(0),[busy,setBusy]=useState(false),[notice,setNotice]=useState<{ok:boolean;text:string}|null>(null);
 const running=useRef(false),life=useRef<AbortController|null>(null);
 useEffect(()=>{const c=new AbortController();life.current=c;return()=>c.abort();},[]);
 const loader=useCallback((s:AbortSignal)=>{void schoolEpoch;return readR25AdminSchools(viewer,s);},[viewer,schoolEpoch]),record=useRead(loader),school=record?.data?.find(s=>s.id===schoolId);
 const schools=(record?.data??[]).filter(s=>s.id===schoolId||(s.code+" "+s.name).toLocaleLowerCase("fr-FR").includes(search.trim().toLocaleLowerCase("fr-FR")));
 async function execute(plan:R25AdminPlan,reason:string,days:number){
  const signal=life.current?.signal;
  if(running.current||!signal||signal.aborted||!school||plan.school.id!==school.id)return;
  running.current=true;setBusy(true);setNotice(null);
  try{await executeR25Admin(viewer,plan,reason,days,crypto.randomUUID(),signal);if(!signal.aborted)setNotice({ok:true,text:"Décision enregistrée. Sélectionnez à nouveau le dossier pour consulter l’état actualisé."});}
  catch(e){if(!signal.aborted)setNotice({ok:false,text:r25AdminError(e)+" Les données sont relues sans nouvelle écriture."});}
  finally{running.current=false;if(!signal.aborted){setBusy(false);setEpoch(v=>v+1);}}
 }
 return <main className="space-y-5 pb-12"><R25Header title="Habilitations des bulletins" description="Supervision nominative des périmètres, des responsables de publication et des autorisations familiales."/><Link className="inline-flex text-sm font-semibold text-indigo-700" to="/app/admin/r25-publication-settings">← Configuration des modes de publication</Link>
 <aside className="rounded-xl border border-amber-200 bg-amber-50 p-4 text-sm leading-6 text-amber-950">Périmètre de test R2.5 : spécimens non officiels, révisions approuvées R1 à R50. Aucune attribution n’est automatique. Une école suspendue est accessible uniquement pour la supervision, le retrait d’urgence et la révocation.</aside>
 {notice&&<p role={notice.ok?"status":"alert"} className={notice.ok?"rounded-xl bg-emerald-50 p-4 text-sm text-emerald-950":"rounded-xl bg-amber-50 p-4 text-sm text-amber-950"}>{notice.text}</p>}
 <section className="sn-card space-y-4 p-5"><div className="flex flex-wrap items-center justify-between gap-2"><h2 className="text-lg font-extrabold text-slate-900">Établissement</h2><button type="button" className="sn-btn-ghost" disabled={busy||!record} onClick={()=>{setSchoolEpoch(v=>v+1);setEpoch(v=>v+1);setNotice(null);}}>Actualiser les données</button></div><ReadStatus record={record}/><label className="block text-sm font-semibold text-slate-700">Rechercher un établissement<input className={inputClass} type="search" value={search} disabled={busy} onChange={e=>setSearch(e.target.value)}/></label><R25AdminPick label="Établissement à administrer" value={schoolId} disabled={busy} onChange={id=>{setSchool(id);setNotice(null);}} options={schools.map(s=>({id:s.id,name:s.code+" · "+s.name+(s.status==="suspended"?" · Suspendu":"")}))}/></section>
 {school&&<Workspace key={viewer.id+"|"+school.id+"|"+epoch} viewer={viewer} school={school} busy={busy} run={(plan,reason,days)=>void execute(plan,reason,days)}/>}</main>;
}
