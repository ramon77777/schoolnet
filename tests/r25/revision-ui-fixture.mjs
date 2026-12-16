import {id,date,hash,entry,rawDetail} from "./pedagogical-ui-fixture.mjs";
const revisedHash="b".repeat(64);
export function revisionFixture(role="teacher",state="submitted",revision=2,{changed=false,selected=revision,reopeningState=null}={}){
 const e={...entry(role,"submitted"),caseState:state,caseVersion:3*revision-(state==="submitted"?1:0)};
 const d={...rawDetail(role,{state:"submitted"}),caseState:e.caseState,caseVersion:e.caseVersion,canApprove:role==="approver"&&state==="submitted"&&revision===1};
 const editable=(["correction_requested","refused"].includes(state)||state==="approved"&&reopeningState==="authorized")&&revision<50;
 const versions=Array.from({length:revision},(_,i)=>({revision:i+1,digest:i===0?hash:i===1?revisedHash:i.toString(16).padStart(64,"0"),capturedAt:date}));
 const events=[];let prev="none";
 function add(action,toState,reason=null){events.push({eventId:id(100+events.length),action,fromState:prev,toState,fromVersion:events.length,toVersion:events.length+1,reason,actorName:"Acteur fictif",createdAt:date});prev=toState;}
 add("case_opened","draft");add("review_submitted","submitted");
 for(let i=1;i<revision;i++){add("correction_requested","correction_requested","QA corriger la synthèse");add("revision_started","draft");add("review_submitted","submitted");}
 if(state==="approved")add("approval_granted","approved");if(state==="refused")add("approval_refused","refused","QA motif du refus");if(state==="correction_requested")add("correction_requested","correction_requested","QA corriger la synthèse");
 const frozen=structuredClone(d.preview);frozen.comments[1].body="Synthèse R"+revision;
 const historic=structuredClone(frozen);historic.comments[1].body="Synthèse R"+selected;
 const live=structuredClone(frozen);if(changed)live.comments[1].body="Synthèse corrigée";
 d.preview=frozen;d.submittedDigest=versions.at(-1).digest;d.liveDigest=changed?"c".repeat(64):d.submittedDigest;d.sourceMatches=!changed;
 if(changed)d.canApprove=false;
 if(editable){d.identity.identity.canEdit=role==="approver";d.subjects[0].canRevoke=role==="teacher";d.council.canReturn=role==="approver";}
 const raw={schoolId:e.schoolId,scopeId:e.scopeId,caseId:e.caseId,actorRole:role,caseState:state,caseVersion:e.caseVersion,documentRevision:revision,selectedRevision:selected,submittedDigest:d.submittedDigest,selectedDigest:versions[selected-1].digest,frozenPreview:historic,liveState:d.packageState,liveDigest:d.liveDigest,livePreview:editable?live:null,sourceMatches:d.sourceMatches,canPrepare:editable,canDecide:role==="approver"&&state==="submitted",canApprove:role==="approver"&&state==="submitted"&&revision>1&&selected===revision&&!changed,canResubmit:role==="teacher"&&editable&&changed,requiresAttendanceAck:true,identity:editable?d.identity:null,subjects:editable?d.subjects:[],council:editable?d.council:null,events,revisions:versions,specimenOnly:true};
 if(reopeningState!==null){const terminal=reopeningState==="authorized"?"withdrawn":reopeningState;raw.reopening={state:reopeningState,bindingId:["withdrawn","abandoned","withdraw_required","abandon_required"].includes(terminal)?id(200):null,abandonedEventId:terminal==="abandoned"?id(201):null,withdrawnEventId:terminal==="withdrawn"?id(202):null,canReopen:role==="approver"&&selected===revision&&["unbound","abandoned","withdrawn"].includes(reopeningState),history:reopeningState==="authorized"?[{authorizationId:id(203),revision,caseVersion:revision*3,digest:d.submittedDigest,reason:"QA correction autorisée",actorName:"Acteur fictif",createdAt:date,publicationState:"withdrawn"}]:[]};}
 return {entry:e,detail:d,raw};
}
