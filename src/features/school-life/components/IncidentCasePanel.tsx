import { FAMILY_INFORMATION_RELEASED } from "../lib/familyInformationRelease";
import { FamilyInformationPanel } from "./FamilyInformationPanel";
import { useCallback, useEffect, useRef, useState, type FormEvent } from "react";
import { useAuth } from "@/lib/auth/AuthProvider";
import { IncidentEvidencePanel } from "./IncidentEvidencePanel";
import { listIncidentEvidence, incidentError, type Incident, type IncidentEvidence } from "../api/incidentsApi";
import { applyWorkflowCommand, readInstruction, readDecision, readAppeal, scopedRead,
  type CaseCommandSection, type InstructionData, type DecisionData, type AppealData, type ElementKind, type InstructionEvent } from "../api/instructionApi";

const field="w-full min-w-0 rounded-xl border border-slate-200 bg-white px-3 py-2 text-sm text-slate-900 focus:ring-2 focus:ring-blue-500 disabled:opacity-50";
const label="block min-w-0 space-y-1 text-sm font-medium text-slate-700";
const primary="rounded-xl bg-blue-600 px-4 py-2 text-sm font-semibold text-white hover:bg-blue-700 disabled:opacity-50";
const secondary="rounded-xl border border-slate-200 bg-white px-3 py-2 text-sm font-semibold text-slate-700 hover:bg-slate-50 disabled:opacity-50";
const warn="rounded-xl border border-amber-200 bg-amber-50 px-3 py-2 text-sm font-semibold text-amber-900 disabled:opacity-50";
const noticeBox="rounded-xl bg-slate-50 border border-slate-200 p-3 text-sm text-slate-700";
const today=()=>new Date().toISOString().slice(0,10);
const displayDate=(date:string|null)=>date?new Intl.DateTimeFormat("fr-FR",{dateStyle:"medium",timeZone:"UTC"}).format(new Date(date)):"—";
const displayTime=(date:string)=>new Intl.DateTimeFormat("fr-FR",{dateStyle:"medium",timeStyle:"short",timeZone:"Africa/Abidjan"}).format(new Date(date));
const elementLabels:Record<ElementKind,string>={account:"Déclaration rapportée",fact_check:"Vérification factuelle",document_review:"Examen documentaire",other:"Autre élément"};
const stateLabels:Record<string,string>={collecting:"Recueil en cours",ready_for_review:"Prêt pour examen",proposed:"Proposition transmise",returned:"Complément demandé",withdrawn:"Proposition retirée",accepted:"Mesure retenue",rejected:"Mesure non retenue",received:"Contestation reçue",assigned:"Réexamen attribué",reviewed:"Avis interne enregistré"};
const actionLabels:Record<string,string>={open:"Instruction ouverte",add_element:"Élément recueilli",correct_element:"Élément corrigé",mark_ready:"Prêt pour examen",resume:"Recueil repris",propose:"Proposition enregistrée",return:"Retour pour complément",withdraw:"Proposition retirée",accept:"Mesure retenue",reject:"Mesure non retenue",register:"Contestation enregistrée",append:"Complément reçu",assign:"Réexamen attribué",recall:"Dossier repris",conclude:"Avis interne enregistré"};
const finalState=(s:string|undefined)=>s==="accepted"||s==="rejected";
const resultLabel=(s:string|null)=>s==="recommend_maintain"?"Recommander le maintien":s==="recommend_reconsider"?"Recommander un réexamen":"—";
type Tab=CaseCommandSection|"files"|"family";
type Loaded={instruction:InstructionData|null;decision:DecisionData|null;appeal:AppealData|null;files:IncidentEvidence[]};
type Draft={section:CaseCommandSection;action:string;version:number;op:string;title:string;reason:string;body:string;date:string;source:string;reference:string;kind:ElementKind;evidence:string;supersedes:number|null;measure:string;authority:string;outcome:string};
type Pages={instruction:number;appeal:number};
function makeDraft(section:CaseCommandSection,action:string,version:number,title:string,changes:Partial<Draft>={}):Draft{
  return {section,action,version,op:crypto.randomUUID(),title,reason:"",body:"",date:today(),source:"",reference:"",kind:"account",evidence:"",supersedes:null,measure:"",authority:"",outcome:"",...changes};
}
function tabsFor(data:Loaded):Tab[]{
  const tabs:Tab[]=[];
  if(data.instruction) tabs.push("instruction");
  if(data.decision) tabs.push("decision");
  if(data.appeal) tabs.push("appeal");
  if(data.instruction || data.decision?.responsible || data.appeal?.responsible) tabs.push("files");
  if(FAMILY_INFORMATION_RELEASED && data.decision?.responsible && finalState(data.decision.decision?.state)) tabs.push("family");
  return tabs;
}
const tabNames:Record<Tab,string>={instruction:"Instruction",decision:"Décision",appeal:"Contestation",files:"Pièces justificatives",family:"Information famille"};
export function IncidentCasePanel({incident,onScopeLost}:{incident:Incident;onScopeLost:()=>void}){
  const {user}=useAuth();
  const id=incident.id;
  const [data,setData]=useState<Loaded|null>(null);
  const [tab,setTab]=useState<Tab>("instruction");
  const tabRef=useRef<Tab>("instruction");
  const pages=useRef<Pages>({instruction:0,appeal:0});
  const [pageView,setPageView]=useState<Pages>(pages.current);
  const [loading,setLoading]=useState(true);
  const [error,setError]=useState("");
  const [notice,setNotice]=useState("");
  const [busy,setBusy]=useState(false);
  const busyRef=useRef(false);
  const epoch=useRef(0);
  const [draft,setDraft]=useState<Draft|null>(null);
  const chooseTab=(value:Tab)=>{tabRef.current=value;setTab(value);setDraft(null);};
  const load=useCallback(async(next:Pages={instruction:0,appeal:0},preferred?:Tab)=>{
    const request=++epoch.current;
    setData(null);setDraft(null);setError("");setLoading(true);
    try{
      const [instruction,decision]=await Promise.all([scopedRead(()=>readInstruction(id,next.instruction)),scopedRead(()=>readDecision(id))]);
      const canReadAppeal=!decision || (decision.responsible && finalState(decision.decision?.state));
      const [appeal,files]=await Promise.all([
        canReadAppeal?scopedRead(()=>readAppeal(id,next.appeal)):Promise.resolve(null),
        instruction || decision?.responsible?listIncidentEvidence(id):Promise.resolve([]),
      ]);
      if(epoch.current!==request || document.visibilityState==="hidden")return false;
      const result={instruction,decision,appeal,files};
      const available=tabsFor(result);
      const want=preferred??tabRef.current;
      const chosen=available.includes(want)?want:available[0]??"instruction";
      tabRef.current=chosen;setTab(chosen);setData(result);
      pages.current=next;setPageView(next);
      return true;
    }catch(e){if(epoch.current===request)setError(incidentError(e));return false;}
    finally{if(epoch.current===request)setLoading(false);}
  },[id]);
  useEffect(()=>{void load();return()=>{epoch.current++;};},[load]);
  useEffect(()=>{
    function visibility(){
      if(document.visibilityState==="hidden"){
        epoch.current++;busyRef.current=false;setBusy(false);setData(null);setDraft(null);setNotice("");setError("");setLoading(true);
      }else void load(pages.current);
    }
    document.addEventListener("visibilitychange",visibility);
    return()=>document.removeEventListener("visibilitychange",visibility);
  },[load]);
  const start=(value:Draft)=>{setNotice("");setError("");setDraft(value);};
  const run=async(section:CaseCommandSection,action:string,version:number,fields:Record<string,unknown>={},op:string=crypto.randomUUID())=>{
    if(busyRef.current||!data)return;
    busyRef.current=true;setBusy(true);setError("");setNotice("");setDraft(null);
    const request=++epoch.current;
    try{
      await applyWorkflowCommand(section,id,action,op,version,fields);
      if(epoch.current!==request)return;
      const refreshed=await load({instruction:0,appeal:0},section);
      if(refreshed)setNotice(actionLabels[action]??"Opération enregistrée");
    }catch(e){
      if(epoch.current!==request)return;
      const message=incidentError(e);
      await load({instruction:0,appeal:0},section);
      if(document.visibilityState==="visible")setError(message);
    }finally{
      busyRef.current=false;setBusy(false);
    }
  };
  const update=(value:Partial<Draft>)=>setDraft(old=>old?{...old,...value}:old);
  const header=data?.instruction?.instruction;
  const decision=data?.decision?.decision;
  const appeal=data?.appeal?.appeal;
  const isFinal=finalState(decision?.state);
  const available=data?tabsFor(data):[];
  const activeFiles=(data?.files??[]).filter(file=>file.state==="ready"&&file.path);
  const measure=data?.decision?.catalogue.find(m=>m.code===draft?.measure);
  const contentDraft=draft?.section==="instruction"&&["add_element","correct_element"].includes(draft.action);
  const receiptDraft=draft?.section==="appeal"&&["register","append"].includes(draft.action);
  const hasReason=draft!==null&&(!contentDraft||draft.action==="correct_element");
  function validDraft(){
    if(!draft||busy||loading)return false;
    if(hasReason&&(draft.reason.trim().length<3||draft.reason.trim().length>(draft.section==="instruction"?500:3000)))return false;
    if(contentDraft&&(!draft.date||draft.body.trim().length<3||draft.source.trim().length<3))return false;
    if(receiptDraft&&(!draft.date||draft.source.trim().length<3||draft.reference.trim().length<3))return false;
    if(draft.action==="propose"&&(!data?.decision?.policy_id||!header||!measure?.delegates.some(x=>x.authority_id===draft.authority)))return false;
    if(draft.action==="assign"&&!data?.appeal?.eligible_reviewers.some(x=>x.authority_id===draft.authority))return false;
    if(draft.action==="conclude"&&!["recommend_maintain","recommend_reconsider"].includes(draft.outcome))return false;
    return true;
  }
  function submit(e:FormEvent){
    e.preventDefault();if(!draft||!validDraft())return;
    const args:Record<string,unknown>={};
    if(contentDraft){
      Object.assign(args,{p_element_kind:draft.kind,p_source_label:draft.source.trim(),p_collected_on:draft.date,p_body:draft.body.trim()});
      if(draft.evidence)args.p_evidence_id=draft.evidence;
      if(draft.action==="correct_element"){args.p_supersedes_version=draft.supersedes;args.p_reason=draft.reason.trim();}
    }else if(hasReason)args.p_reason=draft.reason.trim();
    if(draft.action==="propose"){
      Object.assign(args,{p_policy_id:data?.decision?.policy_id,p_measure_code:draft.measure,p_authority_id:draft.authority,p_instruction_version:header?.row_version});
    }
    if(receiptDraft){
      Object.assign(args,{p_received_on:draft.date,p_source_label:draft.source.trim(),p_source_ref:draft.reference.trim()});
      if(draft.evidence)args.p_evidence_id=draft.evidence;
      if(draft.action==="register")args.p_decision_version=data?.appeal?.decision.version;
    }
    if(draft.action==="assign")args.p_reviewer_id=draft.authority;
    if(draft.action==="conclude")args.p_outcome=draft.outcome;
    void run(draft.section,draft.action,draft.version,args,draft.op);
  }
  function correct(event:InstructionEvent){
    if(!header)return;
    start(makeDraft("instruction","correct_element",header.row_version,"Corriger l’élément",{
      kind:event.element_kind??"other",source:event.source_label??"",date:event.collected_on??today(),body:event.body??"",
      evidence:activeFiles.some(file=>file.id===event.evidence_id)?event.evidence_id??"":"",supersedes:event.version,
    }));
  }
  const lock=busy||Boolean(draft);
  const action=(name:string,fn:()=>void,style=secondary)=> <button type="button" className={style} disabled={lock} onClick={fn}>{name}</button>;
  const pager=(section:"instruction"|"appeal",total:number)=>total>50&&<div className="flex flex-wrap justify-between gap-2 text-xs text-slate-600">
    <span>{pageView[section]+1}–{Math.min(pageView[section]+50,total)} / {total}</span>
    <div className="flex gap-2"><button type="button" className={secondary} disabled={lock||pageView[section]===0} onClick={()=>void load({...pages.current,[section]:Math.max(0,pageView[section]-50)},section)}>Plus récents</button>
    <button type="button" className={secondary} disabled={lock||pageView[section]+50>=total} onClick={()=>void load({...pages.current,[section]:pageView[section]+50},section)}>Plus anciens</button></div>
  </div>;
  return <section className="min-w-0 space-y-4 rounded-2xl border border-slate-200 bg-slate-50 p-3 sm:p-4" aria-label="Suivi du dossier d’incident">
    <div className="flex flex-wrap items-start justify-between gap-2">
      <div><h4 className="font-semibold text-slate-900">Suivi du dossier</h4><p className="text-xs text-slate-600">Traitement interne réservé aux personnes habilitées. Aucune sanction automatique.</p></div>
      <button type="button" className={secondary} disabled={busy||loading} onClick={()=>{setNotice("");void load(pages.current);}}>Actualiser le dossier</button>
    </div>
    {error&&<p role="alert" className="rounded-lg border border-red-200 bg-red-50 p-3 text-sm text-red-800">{error}</p>}
    {notice&&<p role="status" className="rounded-lg bg-emerald-50 p-3 text-sm font-medium text-emerald-800">{notice}</p>}
    {loading?<p role="status" className="text-sm text-slate-600">Vérification du périmètre…</p>:!data?<p className={noticeBox}>Le dossier reste masqué tant que les droits et les données ne sont pas confirmés.</p>:!available.length?<p className={noticeBox}>Aucune instruction, décision ou contestation accessible pour ce dossier.</p>:<>
      <div role="group" aria-label="Rubriques du dossier" className="flex flex-wrap gap-2 rounded-xl bg-white p-2">
        {available.map(t=><button key={t} type="button" aria-pressed={tab===t} className={tab===t?primary:secondary} disabled={busy||Boolean(draft)} onClick={()=>{
          if(t!==tab){setNotice("");setError("");if(tab==="files")void load(pages.current,t);else chooseTab(t);}
        }}>{tabNames[t]}</button>)}
      </div>
      {tab==="family"&&available.includes("family")&&<FamilyInformationPanel key={id} incidentId={id} onScopeLost={onScopeLost}/>}
      {tab==="files"&&available.includes("files")&&<IncidentEvidencePanel key={id} incidentId={id} onScopeLost={onScopeLost}/>}
      {tab==="instruction"&&data.instruction&&<div className="space-y-3">
        <div className="flex flex-wrap justify-between items-center gap-2"><h5 className="font-semibold text-slate-900">Instruction du dossier</h5><span className="rounded-full bg-indigo-50 px-3 py-1 text-xs font-semibold text-indigo-800">{header?stateLabels[header.state]:"Non ouverte"}</span></div>
        {!header?<>{action("Ouvrir l’instruction",()=>void run("instruction","open",0),primary)}</>:<>
          {isFinal?<p className={noticeBox}>Instruction figée : la décision initiale est enregistrée.</p>:<div className="flex flex-wrap gap-2">
            {header.state==="collecting"&&<>
              {action("Ajouter un élément",()=>start(makeDraft("instruction","add_element",header.row_version,"Nouvel élément")),primary)}
              <button type="button" className={secondary} disabled={lock||header.row_version<2} onClick={()=>void run("instruction","mark_ready",header.row_version)}>Marquer prêt pour examen</button>
            </>}
            {header.state==="ready_for_review"&&action("Reprendre le recueil",()=>start(makeDraft("instruction","resume",header.row_version,"Reprendre le recueil")))}
          </div>}
          <h6 className="text-sm font-semibold">Journal de l’instruction</h6>
          <ol className="space-y-2">{data.instruction.events.map(event=><li key={event.version} className="min-w-0 rounded-xl bg-white border border-slate-200 p-3 text-sm text-slate-700">
            <div className="flex flex-wrap items-center justify-between gap-2"><strong>{actionLabels[event.action]}</strong><span className="text-xs text-slate-500">{displayTime(event.at)}</span></div>
            {event.element_kind&&<p className="mt-1 text-xs text-slate-600">{elementLabels[event.element_kind]} · {event.source_label} · {displayDate(event.collected_on)}{event.superseded?" · Corrigé (historique conservé)":""}</p>}
            {event.body&&<p className="mt-1 break-words whitespace-pre-wrap">{event.body}</p>}
            {event.supersedes_version&&<p className="text-xs">Corrige l’élément version {event.supersedes_version}.</p>}
            {event.reason&&<p className="mt-1 break-words text-xs text-amber-800">Motif : {event.reason}</p>}
            {event.evidence_id&&<p className="text-xs text-slate-600">Pièce référencée · {event.evidence_state==="withdrawn"?"Retirée":"Enregistrée"}</p>}
            {!isFinal&&header.state==="collecting"&&event.element_kind&&!event.superseded&&action("Corriger cet élément",()=>correct(event))}
          </li>)}</ol>{pager("instruction",data.instruction.total)}
        </>}
      </div>}
      {tab==="decision"&&data.decision&&<div className="space-y-3">
        <div className="flex flex-wrap items-center justify-between gap-2"><h5 className="font-semibold text-slate-900">Proposition et décision motivée</h5><span className="rounded-full bg-indigo-50 px-3 py-1 text-xs font-semibold text-indigo-800">{decision?stateLabels[decision.state]:"Aucune proposition"}</span></div>
        {data.decision.responsible&&!data.decision.policy_id&&<p className={noticeBox}>Aucun catalogue validé pour cet établissement et cette année. Les propositions restent bloquées ; le paramétrage réglementaire relève de l’opérateur habilité.</p>}
        {data.decision.responsible&&(!decision||["returned","withdrawn"].includes(decision.state))&&<>
          {header?.state!=="ready_for_review"?<p className={noticeBox}>Terminez le recueil des éléments avant de proposer une mesure.</p>:data.decision.policy_id?
            data.decision.catalogue.some(m=>m.delegates.length)?action("Proposer une mesure",()=>start(makeDraft("decision","propose",decision?.row_version??0,"Proposer une mesure")),primary):
            <p className={noticeBox}>Aucune autorité habilitée pour les mesures du catalogue.</p>:null}
        </>}
        {decision&&<div className="space-y-2 rounded-xl border border-slate-200 bg-white p-3 text-sm">
          <p><strong>Mesure :</strong> {decision.measure_label}</p><p><strong>Autorité :</strong> {decision.authority_label}</p>
          <p className="break-words whitespace-pre-wrap"><strong>Proposition :</strong> {decision.proposal_reason}</p>
          {decision.last_reason&&<p className="break-words whitespace-pre-wrap"><strong>Motif :</strong> {decision.last_reason}</p>}
          {decision.decided_at&&<p className="text-xs text-slate-600">Enregistrée le {displayDate(decision.decided_at)} · Aucune exécution automatique.</p>}
          {decision.state==="proposed"&&(!decision.delegation_active||!decision.context_current)&&<p className="rounded-lg bg-amber-50 p-2 text-amber-900">Délégation ou contexte modifié : décision bloquée, reprenez le dossier.</p>}
          {decision.state==="proposed"&&<div className="flex flex-wrap gap-2">
            {data.decision.responsible&&action("Retirer la proposition",()=>start(makeDraft("decision","withdraw",decision.row_version,"Retirer la proposition")),warn)}
            {decision.authority_id===user?.id&&decision.delegation_active&&<>
              {action("Demander un complément",()=>start(makeDraft("decision","return",decision.row_version,"Retour pour complément")))}
              {decision.context_current&&<>
                {action("Retenir la mesure",()=>start(makeDraft("decision","accept",decision.row_version,"Retenir la mesure")),primary)}
                {action("Ne pas retenir la mesure",()=>start(makeDraft("decision","reject",decision.row_version,"Ne pas retenir la mesure")),warn)}
              </>}
            </>}
          </div>}
        </div>}
        {!!data.decision.events.length&&<><h6 className="text-sm font-semibold">Historique des décisions</h6><ol className="space-y-2">{data.decision.events.map(event=><li className="rounded-lg bg-white border border-slate-200 p-3 text-sm break-words" key={event.version}>
          <strong>{actionLabels[event.action]}</strong> · <span className="text-xs text-slate-500">{displayTime(event.at)}</span>
          {event.snapshot.measure_label&&<p className="text-xs">{event.snapshot.measure_label}</p>}
          <p className="whitespace-pre-wrap">{event.snapshot.last_reason??event.snapshot.proposal_reason}</p>
        </li>)}</ol></>}
      </div>}
      {tab==="appeal"&&data.appeal&&<div className="space-y-3">
        <div className="flex flex-wrap items-center justify-between gap-2"><h5 className="font-semibold text-slate-900">Contestation et réexamen</h5><span className="rounded-full bg-indigo-50 px-3 py-1 text-xs font-semibold text-indigo-800">{appeal?stateLabels[appeal.state]:"Non enregistrée"}</span></div>
        <div className="rounded-xl border border-slate-200 bg-white p-3 text-sm break-words">
          <p><strong>Décision initiale :</strong> {stateLabels[data.appeal.decision.state]} — {data.appeal.decision.measure_label}</p>
          <p className="whitespace-pre-wrap">{data.appeal.decision.decision_reason}</p>
          <p className="text-xs text-slate-600">{displayDate(data.appeal.decision.decided_at)} · Conservée sans modification.</p>
        </div>
        {!appeal&&data.appeal.responsible&&action("Enregistrer une contestation",()=>start(makeDraft("appeal","register",0,"Enregistrer la contestation")),primary)}
        {appeal&&<>
          <p className="text-sm text-slate-600">Réception : {displayDate(appeal.received_on)}</p>
          {appeal.state==="reviewed"&&<p className="rounded-xl border border-emerald-200 bg-emerald-50 p-3 text-sm text-emerald-900"><strong>Avis interne : {resultLabel(appeal.review_outcome)}.</strong> La décision initiale n’a pas été remplacée.</p>}
          {appeal.state==="assigned"&&(!appeal.mandate_active||!appeal.context_current)&&<p className="rounded-lg bg-amber-50 p-2 text-sm text-amber-900">Mandat ou pièces modifiés : avis bloqué, reprenez le réexamen.</p>}
          {data.appeal.responsible&&["received","returned"].includes(appeal.state)&&<div className="flex flex-wrap gap-2">
            {action("Ajouter un complément",()=>start(makeDraft("appeal","append",appeal.row_version,"Complément de contestation")))}
            {data.appeal.eligible_reviewers.length?action("Désigner un réviseur",()=>start(makeDraft("appeal","assign",appeal.row_version,"Désigner un réviseur")),primary):<p className={noticeBox}>Aucun mandat de réexamen actif pour cette décision.</p>}
          </div>}
          {appeal.state==="assigned"&&<div className="flex flex-wrap gap-2">
            {data.appeal.responsible&&action("Reprendre la contestation",()=>start(makeDraft("appeal","recall",appeal.row_version,"Reprendre la contestation")),warn)}
            {appeal.reviewer_id===user?.id&&appeal.mandate_active&&<>
              {action("Retourner pour complément",()=>start(makeDraft("appeal","return",appeal.row_version,"Retourner pour complément")))}
              {appeal.context_current&&action("Enregistrer l’avis interne",()=>start(makeDraft("appeal","conclude",appeal.row_version,"Avis motivé de réexamen")),primary)}
            </>}
          </div>}
          <h6 className="text-sm font-semibold">Journal de la contestation</h6>
          <ol className="space-y-2">{data.appeal.events.map(event=><li key={event.version} className="min-w-0 rounded-xl border border-slate-200 bg-white p-3 text-sm break-words">
            <strong>{actionLabels[event.action]}</strong> · <span className="text-xs text-slate-500">{displayTime(event.at)}</span>
            {event.source_label&&<p className="text-xs text-slate-600">{event.source_label} · {event.source_ref} · {displayDate(event.received_on)}</p>}
            <p className="mt-1 whitespace-pre-wrap">{event.reason}</p>
            {event.has_document_reference&&<p className="text-xs text-slate-600">Pièce référencée · {event.evidence_state==="withdrawn"?"Retirée":"Enregistrée"}</p>}
            {event.review_outcome&&<p className="text-xs font-semibold">{resultLabel(event.review_outcome)}</p>}
          </li>)}</ol>{pager("appeal",data.appeal.total)}
        </>}
      </div>}
      {draft&&<form onSubmit={submit} className="space-y-3 rounded-xl border-2 border-blue-200 bg-white p-3 sm:p-4" aria-label="Action sur le dossier">
        <h5 className="font-semibold text-slate-900">{draft.title}</h5>
        {contentDraft&&<label className={label}>Nature de l’élément<select className={field} value={draft.kind} onChange={e=>update({kind:e.target.value as ElementKind})}>{Object.entries(elementLabels).map(([key,value])=><option key={key} value={key}>{value}</option>)}</select></label>}
        {(contentDraft||receiptDraft)&&<>
          <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
            <label className={label}>{contentDraft?"Date du recueil":"Date de réception"}<input type="date" className={field} value={draft.date} max={today()} min={contentDraft?incident.occurred_on:appeal?.received_on??data.appeal?.decision.decided_at?.slice(0,10)} required onChange={e=>update({date:e.target.value})}/></label>
            <label className={label}>Source de l’élément<input className={field} value={draft.source} required minLength={3} maxLength={200} onChange={e=>update({source:e.target.value})} placeholder="Origine précise de la déclaration"/></label>
          </div>
          {receiptDraft&&<label className={label}>Référence de réception<input className={field} required minLength={3} maxLength={500} value={draft.reference} onChange={e=>update({reference:e.target.value})} placeholder="Référence interne, sans lien privé"/></label>}
          {contentDraft&&<label className={label}>Élément recueilli<textarea className={field} required minLength={3} maxLength={3000} rows={3} value={draft.body} onChange={e=>update({body:e.target.value})}/></label>}
          <label className={label}>Pièce existante (facultatif)<select className={field} value={draft.evidence} onChange={e=>update({evidence:e.target.value})}><option value="">Aucune</option>{activeFiles.map(file=><option key={file.id} value={file.id}>{file.label}</option>)}</select></label>
        </>}
        {draft.action==="propose"&&<>
          <label className={label}>Mesure du catalogue<select className={field} required value={draft.measure} onChange={e=>update({measure:e.target.value,authority:""})}><option value="">Choisir une mesure</option>{data.decision?.catalogue.map(m=><option key={m.code} value={m.code} disabled={!m.delegates.length}>{m.label}{m.delegates.length?"":" — sans autorité"}</option>)}</select></label>
          <label className={label}>Autorité compétente<select className={field} required value={draft.authority} disabled={!measure} onChange={e=>update({authority:e.target.value})}><option value="">Choisir l’autorité</option>{measure?.delegates.map(a=><option key={a.authority_id} value={a.authority_id}>{a.name}</option>)}</select></label>
        </>}
        {draft.action==="assign"&&<label className={label}>Réviseur habilité<select className={field} required value={draft.authority} onChange={e=>update({authority:e.target.value})}><option value="">Choisir le réviseur</option>{data.appeal?.eligible_reviewers.map(a=><option key={a.authority_id} value={a.authority_id}>{a.name}</option>)}</select></label>}
        {draft.action==="conclude"&&<label className={label}>Avis interne<select className={field} required value={draft.outcome} onChange={e=>update({outcome:e.target.value})}><option value="">Choisir l’avis</option><option value="recommend_maintain">Recommander le maintien</option><option value="recommend_reconsider">Recommander un réexamen</option></select></label>}
        {hasReason&&<label className={label}>Motif<textarea className={field} rows={3} required minLength={3} maxLength={draft.section==="instruction"?500:3000} value={draft.reason} onChange={e=>update({reason:e.target.value})}/></label>}
        <div className="flex flex-wrap gap-2"><button type="submit" className={primary} disabled={!validDraft()}>Confirmer l’enregistrement</button><button type="button" className={secondary} disabled={busy} onClick={()=>setDraft(null)}>Annuler</button></div>
      </form>}
    </>}
  </section>;
}
