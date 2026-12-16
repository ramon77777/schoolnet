// Deterministic, synthetic lifecycle. Keep immutable snapshots separate from
// live appreciations and controls. No application transport or credentials.
import {id,date,hash,entry,rawDetail,councilDecision} from "../r25/pedagogical-ui-fixture.mjs";
import {revisionFixture} from "../r25/revision-ui-fixture.mjs";
import {parsePedPage,parsePedDetail,parsePedRevision,attachPedRevision,parsePedAppreciationPage,canPreparePed,samePedDetail,pedCommand,parsePedMutation} from "../../src/features/official-documents/lib/r25PedagogicalModel.ts";
export const school={id:id(1),code:"QA-A",name:"Collège fictif SCHOOLNET",status:"active"};
export const otherSchool={id:id(99),code:"QA-B",name:"École fictive secondaire",status:"active"};
export const scenarios=["draft","correction","refusal","reopened","published","limit","stale","expired"];
const copy=x=>structuredClone(x),subject=id(9),deny=()=>{throw Error("CONTROLS_CHANGED");};
const teacher="Professeur fictif",approver="Approbateur fictif";
const nonapproved=()=>({state:"not_approved",bindingId:null,abandonedEventId:null,withdrawnEventId:null,canReopen:false,history:[]});
let state;
const nextId=()=>id(state.next++);
const newDigest=()=>String(state.next++).padStart(64,"0");
const current=k=>state.appreciations[k??"general"][0]??null;
function append(k,body){
 const history=state.appreciations[k??"general"];
 const e={eventId:nextId(),previousId:history[0]?.eventId??null,body,createdAt:date};
 history.unshift(e);return e;
}
function addCouncil(action,decision=state.council.decision,reason=null){
 const e={eventId:nextId(),sequence:state.council.history.length+1,action,actorName:action==="proposed"?teacher:approver,createdAt:date,reason};
 state.council.history.push(e);Object.assign(state.council,{state:action,eventId:e.eventId,decision});return e;
}
const ready=()=>state.visa.state==="valid"&&state.council.state==="confirmed";
const editable=()=>!state.case||state.case.revision<50&&(["correction_requested","refused"].includes(state.case.status)||state.case.status==="approved"&&state.case.reopening.state==="authorized");
function change({invalidateVisa=false,invalidateCouncil=true}={}){
 state.digest=newDigest();
 if(invalidateVisa){state.subjectDigest=newDigest();if(state.visa.state==="valid")state.visa.state="stale";}
 if(invalidateCouncil&&["confirmed","proposed"].includes(state.council.state))state.council.state="stale";
}
function seedHistory(comment,n,count){
 return Array.from({length:count},(_,i)=>({eventId:i===0?comment.id:id(n-i),previousId:i===count-1?null:id(n-i-1),body:i===0?comment.body:"Historique fictif "+(count-i),createdAt:i===0?comment.createdAt:date}));
}
function initialCase(scenario){
 const status=scenario==="correction"?"correction_requested":scenario==="refusal"?"refused":"approved";
 const revision=scenario==="limit"?50:scenario==="reopened"?2:1;
 const reopeningState=status!=="approved"?"not_approved":scenario==="reopened"?"authorized":scenario==="limit"?"limit":"withdraw_required";
 const f=revisionFixture("teacher",status,revision,{reopeningState});
 const snapshots=Array.from({length:revision},(_,i)=>revisionFixture("teacher",status,revision,{selected:i+1,reopeningState}).raw.frozenPreview);
 return {status,revision,revisions:copy(f.raw.revisions),snapshots:copy(snapshots),events:copy(f.raw.events),reopening:copy(f.raw.reopening)};
}
export function resetTeacherFixture(scenario){
 if(!scenarios.includes(scenario))throw Error("FIXTURE_UNKNOWN");
 const c=["draft","stale","expired"].includes(scenario)?null:initialCase(scenario);
 const seed=c?c.snapshots.at(-1):rawDetail("teacher",{ready:true}).preview;
 state={scenario,case:c,digest:c?c.revisions.at(-1).digest:hash,subjectDigest:hash,next:1000,expired:scenario==="expired",writes:[],externalEvents:[],
  appreciations:{[subject]:seedHistory(seed.comments[0],350,21),general:seedHistory(seed.comments[1],400,1)},
  visa:{state:c?"valid":"pending",eventId:c?id(12):null,at:c?date:null},
  council:c?{state:"confirmed",eventId:id(13),decision:copy(councilDecision),history:[{eventId:id(13),sequence:1,action:"confirmed",actorName:approver,createdAt:date,reason:null}]}:{state:"none",eventId:null,decision:null,history:[]}};
}
export function teacherAudit(){
 return copy({writes:state.writes,externalEvents:state.externalEvents,case:state.case,visa:state.visa,council:state.council,appreciations:state.appreciations,digest:state.digest});
}
function livePreview(){
 const p=copy(rawDetail("teacher",{ready:true}).preview);
 for(const comment of p.comments){const e=current(comment.subjectId);comment.id=e.eventId;comment.body=e.body;comment.createdAt=e.createdAt;}
 p.professional.council.decision=copy(state.council.decision);
 return p;
}
function rawBundle(selected=null){
 const c=state.case,revision=c?.revision??null;
 const e=entry("teacher",c?.status??null);
 if(c)Object.assign(e,{caseVersion:3*revision-(c.status==="submitted"?1:0)});
 const d=copy(rawDetail("teacher",{ready:true}));
 Object.assign(d,{caseId:e.caseId,caseVersion:e.caseVersion,caseState:e.caseState});
 const mayEdit=editable(),complete=ready(),liveState=complete?"ready":state.visa.state!=="valid"?"subject_visas_pending":"council_pending";
 const live=complete?livePreview():null,submittedDigest=c?.revisions.at(-1).digest??null,liveDigest=complete?state.digest:null;
 const s=d.subjects[0];
 Object.assign(s,{appreciation:current(subject).body,expectedDigest:state.subjectDigest,lastEventId:state.visa.eventId,visaState:state.visa.state,visaAt:state.visa.at,canSign:mayEdit&&state.visa.state!=="valid",canRevoke:mayEdit&&state.visa.state==="valid"});
 Object.assign(d.council,{sourceState:state.visa.state==="valid"?"ready":"subject_visas_pending",state:state.council.state,eventId:state.council.eventId,decision:copy(state.council.decision),history:copy(state.council.history),expectedDigest:state.visa.state==="valid"?state.digest:null,canPropose:mayEdit&&state.visa.state==="valid"&&["none","returned"].includes(state.council.state),canConfirm:false,canReturn:false});
 Object.assign(d,{packageState:liveState,liveDigest,submittedDigest,sourceMatches:c?liveDigest===submittedDigest:null,preview:c?copy(c.snapshots.at(-1)):live,requiresAttendanceAck:complete,canSubmit:!c&&complete,canApprove:false});
 if(!c)return {entry:e,detail:d,revision:null};
 const chosen=selected??revision;
 const r={schoolId:e.schoolId,scopeId:e.scopeId,caseId:e.caseId,actorRole:"teacher",caseState:e.caseState,caseVersion:e.caseVersion,documentRevision:revision,selectedRevision:chosen,submittedDigest,selectedDigest:c.revisions[chosen-1].digest,frozenPreview:copy(c.snapshots[chosen-1]),liveState,liveDigest,livePreview:mayEdit&&complete?live:null,sourceMatches:liveDigest===submittedDigest,canPrepare:mayEdit,canDecide:false,canApprove:false,canResubmit:mayEdit&&complete&&liveDigest!==submittedDigest,requiresAttendanceAck:complete,identity:mayEdit?d.identity:null,subjects:mayEdit?d.subjects:[],council:mayEdit?d.council:null,events:copy(c.events),revisions:copy(c.revisions),reopening:copy(c.reopening),specimenOnly:true};
 return {entry:e,detail:d,revision:r};
}
export function teacherPage(schoolId,after){
 if(![school.id,otherSchool.id].includes(schoolId))deny();
 const rows=schoolId===school.id&&!state.expired&&after===null?[rawBundle().entry]:[];
 return parsePedPage(rows,schoolId,"teacher",after);
}
function requireEntry(e){
 const now=rawBundle().entry;
 if(state.expired||e.schoolId!==now.schoolId||e.scopeId!==now.scopeId||e.actorRole!=="teacher"||(e.caseId!==null&&e.caseId!==now.caseId))deny();
}
export function teacherDetail(e){
 requireEntry(e);const f=rawBundle();
 if(!f.revision)return parsePedDetail(f.detail,e);
 const r=parsePedRevision(f.revision,e,null);
 return attachPedRevision(parsePedDetail(f.detail,e,r),r);
}
export function teacherRevision(e,current,selected){
 const d=teacherDetail(e);
 if(!samePedDetail(d,current)||!d.revision||!Number.isInteger(selected)||selected<1||selected>=d.revision.documentRevision)deny();
 return parsePedRevision(rawBundle(selected).revision,e,selected);
}
export function teacherAppreciation(e,d,k,before){
 const fresh=teacherDetail(e);
 if(!samePedDetail(d,fresh)||!canPreparePed(fresh)||(k!==null&&k!==subject))deny();
 const history=state.appreciations[k??"general"],index=before===null?-1:history.findIndex(h=>h.eventId===before);
 if(before!==null&&index===-1)deny();
 const rows=history.slice(index+1,index+21),nextBefore=index+1+rows.length<history.length?rows.at(-1).eventId:null;
 return parsePedAppreciationPage(copy({schoolId:e.schoolId,scopeId:e.scopeId,subjectId:k,current:history[0]??null,history:rows,nextBefore,canWrite:true,specimenOnly:true}),e.schoolId,e.scopeId,k,before);
}
function event(events,action,from,to){
 events.push({eventId:nextId(),action,fromState:from,toState:to,fromVersion:events.length,toVersion:events.length+1,reason:null,actorName:teacher,createdAt:date});
}
export function teacherAction(e,old,a,key){
 const d=teacherDetail(e);if(!samePedDetail(old,d))deny();
 const command=pedCommand(d,a,key),base={scopeId:e.scopeId,specimenOnly:true};
 let result;
 if(a.kind==="appreciation"){
  const prev=current(a.subjectId);if((prev?.eventId??null)!==a.expected||(prev?.body??null)!==a.previousBody)deny();
  const event=append(a.subjectId,a.body.trim());change({invalidateVisa:a.subjectId!==null});
  result={...base,eventId:event.eventId,subjectId:a.subjectId};
 }else if(a.kind==="visa"){
  state.visa={state:a.action==="signed"?"valid":"revoked",eventId:nextId(),at:date};
  change();result={...base,eventId:state.visa.eventId,action:a.action,subjectId:subject};
 }else if(a.kind==="council"&&a.action==="proposed"){
  const event=addCouncil("proposed",copy(a.decision));change({invalidateCouncil:false});
  result={...base,eventId:event.eventId,action:a.action};
 }else if(a.kind==="submit"||a.kind==="revision_submit"){
  if(!ready())deny();
  const next=a.kind==="submit"?1:state.case.revision+1;
  const c=state.case??{revision:0,status:null,revisions:[],snapshots:[],events:[],reopening:nonapproved()};
  if(a.kind==="submit")event(c.events,"case_opened","none","draft");
  else event(c.events,"revision_started",c.status,"draft");
  event(c.events,"review_submitted","draft","submitted");
  c.snapshots.push(copy(livePreview()));c.revisions.push({revision:next,digest:state.digest,capturedAt:date});
  c.reopening={...nonapproved(),history:copy(c.reopening.history)};c.revision=next;c.status="submitted";state.case=c;
  result={...base,caseId:id(7),state:"submitted",version:3*next-1,replayed:false,...(a.kind==="revision_submit"?{documentRevision:next}:{})};
 }else deny();
 parsePedMutation(result,d,a);state.writes.push(copy(command));return result;
}
// External events are explicitly simulated by the harness, never by the
// teacher action API. This models a different actor or a concurrent update.
export function simulateTeacherExternal(kind){
 if(kind==="confirm"&&editable()&&state.council.state==="proposed"&&state.visa.state==="valid"){
  addCouncil("confirmed");change({invalidateCouncil:false});
 }else if(kind==="return"&&editable()&&["confirmed","stale","proposed"].includes(state.council.state)){
  addCouncil("returned",state.council.decision,"QA retour motivé par l’approbateur");change({invalidateCouncil:false});
 }else if(kind==="concurrent"&&state.scenario==="stale"){
  append(subject,"Modification concurrente fictive");change({invalidateVisa:true});
 }else deny();
 state.externalEvents.push(kind);
}
resetTeacherFixture("draft");
