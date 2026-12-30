import {isRecord,isUuid,validDraftScope,type DraftScope,type SubjectSummary} from "./pedagogicalBulletinDraftModel.ts";

export type OperationalRole="subject"|"principal"|"admin";
export type ReviewState="draft"|"submitted"|"returned"|"approved";
export type SubjectItem={subject:SubjectSummary;teacherId:string;teacherName:string;assignmentId:string;sourceDigest:string;writeDigest:string;suggestedDraft:{id:string;body:string}|null;visa:{eventId:string;teacherId:string;teacherName:string;sourceDigest:string;body:string;visaAt:string}|null};
export type PedagogicalScope=DraftScope&{studentId:string};
export type DossierReview={summary?:{teacherId:string;teacherName:string;body:string;mandateId:string};reason?:string};
export type SubjectRead={state:ReviewState;dossierId:string|null;reviewEventId:string|null;scope:PedagogicalScope;subject:SubjectItem};
export type DossierRead={state:ReviewState;dossierId:string|null;reviewEventId:string|null;sourceDigest:string;projection:PedagogicalScope&{studentName:string;state:"ready"|"incomplete"|"not_configured";averageOn20:number|null;expectedSubjects:number;readySubjects:number;subjects:SubjectSummary[];previewOnly:true;documentState:"provisional";pedagogicalScoped:true;projection:"schoolnet_v2_pedagogical_draft_v1"};subjects:SubjectItem[];review:DossierReview|null};
export type Read=SubjectRead|DossierRead;
export type PedagogicalAction="visa"|"submit"|"return"|"approve";
export const isDigest=(v:unknown):v is string=>typeof v==="string"&&/^[0-9a-f]{64}$/.test(v);
const nonblank=(v:unknown,max=500):v is string=>typeof v==="string"&&v.trim().length>0&&v.length<=max;
const nilUuid=(v:unknown):v is string|null=>v===null||isUuid(v);
const score=(v:unknown):v is number=>typeof v==="number"&&Number.isFinite(v)&&v>=0&&v<=20;
const num=(v:unknown,max:number):v is number=>typeof v==="number"&&Number.isSafeInteger(v)&&v>=0&&v<=max;
const reviewState=(x:unknown):x is ReviewState=>x==="draft"||x==="submitted"||x==="returned"||x==="approved";
const gradeState=(x:unknown)=>x==="ready"||x==="incomplete"||x==="not_configured";
export function matchesOperationalScope(v:unknown,s:PedagogicalScope):boolean{
 return isRecord(v)&&validDraftScope(s)&&isUuid(s.studentId)&&v.studentId===s.studentId&&v.schoolId===s.schoolId&&v.schoolYearId===s.schoolYearId&&v.classId===s.classId&&v.periodId===s.periodId;
}
function subject(v:unknown):v is SubjectSummary{
 return isRecord(v)&&isUuid(v.subjectId)&&nonblank(v.subjectName)&&gradeState(v.state)&&(v.coefficient===null||(score(v.coefficient)&&v.coefficient>=.25))&&(v.averageOn20===null||score(v.averageOn20))&&num(v.includedAssessments,500)&&num(v.publishedAssessments,v.includedAssessments)&&v.missingAssessments===v.includedAssessments-v.publishedAssessments&&(v.state==="ready"||v.averageOn20===null);
}
function item(v:unknown):v is SubjectItem{
 if(!isRecord(v)||!subject(v.subject)||!isUuid(v.teacherId)||!nonblank(v.teacherName)||!isUuid(v.assignmentId)||!isDigest(v.sourceDigest)||!isDigest(v.writeDigest))return false;
 if(v.suggestedDraft!==null&&(!isRecord(v.suggestedDraft)||!isUuid(v.suggestedDraft.id)||!nonblank(v.suggestedDraft.body,1000)))return false;
 const a=v.visa;
 return a===null||(isRecord(a)&&isUuid(a.eventId)&&a.teacherId===v.teacherId&&a.teacherName===v.teacherName&&a.sourceDigest===v.sourceDigest&&nonblank(a.body,1000)&&typeof a.visaAt==="string"&&Number.isFinite(Date.parse(a.visaAt)));
}
function common(v:Record<string,unknown>){return reviewState(v.state)&&nilUuid(v.dossierId)&&nilUuid(v.reviewEventId)&&(v.state==="draft"?v.reviewEventId===null:isUuid(v.dossierId)&&isUuid(v.reviewEventId));}
export function parseSubject(v:unknown,s:PedagogicalScope,subjectId:string,actorId:string):SubjectRead{
 if(!isRecord(v)||!common(v)||!matchesOperationalScope(v.scope,s)||!item(v.subject)||v.subject.subject.subjectId!==subjectId||v.subject.teacherId!==actorId||"projection" in v||"subjects" in v)throw Error("R25_RESPONSE_SCOPE");
 return v as SubjectRead;
}
export function parseDossier(v:unknown,s:PedagogicalScope):DossierRead{
 if(!isRecord(v)||!common(v)||!isDigest(v.sourceDigest)||!isRecord(v.projection)||!matchesOperationalScope(v.projection,s)||!Array.isArray(v.subjects)||v.subjects.length<1||v.subjects.length>60||!v.subjects.every(item))throw Error("R25_RESPONSE_SCOPE");
 const p=v.projection;
 const items=v.subjects;
 if(p.projection!=="schoolnet_v2_pedagogical_draft_v1"||p.previewOnly!==true||p.pedagogicalScoped!==true||p.documentState!=="provisional"||!nonblank(p.studentName)||!gradeState(p.state)||!num(p.expectedSubjects,60)||p.expectedSubjects!==v.subjects.length||!num(p.readySubjects,p.expectedSubjects)||!Array.isArray(p.subjects)||p.subjects.length!==p.expectedSubjects||!p.subjects.every(subject))throw Error("R25_RESPONSE_SCOPE");
 if(new Set(v.subjects.map(x=>x.subject.subjectId)).size!==v.subjects.length||!p.subjects.every((x,i)=>x.subjectId===items[i].subject.subjectId&&x.averageOn20===items[i].subject.averageOn20&&x.coefficient===items[i].subject.coefficient))throw Error("R25_RESPONSE_SCOPE");
 if(p.state==="ready"?(!score(p.averageOn20)||p.readySubjects!==p.expectedSubjects||!p.subjects.every(x=>x.state==="ready"&&score(x.averageOn20))):p.averageOn20!==null)throw Error("R25_RESPONSE_SCOPE");
 if(v.state==="draft"&&v.review!==null)throw Error("R25_RESPONSE_SCOPE");
 if(v.state==="returned"&&(!isRecord(v.review)||!nonblank(v.review.reason,1000)))throw Error("R25_RESPONSE_SCOPE");
 if(v.state==="submitted"||v.state==="approved"){
  if(!isRecord(v.review)||!isRecord(v.review.summary)||!isUuid(v.review.summary.teacherId)||!isUuid(v.review.summary.mandateId)||!nonblank(v.review.summary.teacherName)||!nonblank(v.review.summary.body,1000))throw Error("R25_RESPONSE_SCOPE");
 }
 return v as DossierRead;
}
export function allowedActions(role:OperationalRole,r:Read):PedagogicalAction[]{
 const editable=r.state==="draft"||r.state==="returned";
 if(role==="subject"&&"subject" in r)return editable&&r.subject.subject.state==="ready"&&r.subject.subject.averageOn20!==null?["visa"]:[];
 if(role==="principal"&&"projection" in r)return editable&&r.projection.state==="ready"&&r.subjects.every(x=>x.visa!==null)?["submit"]:[];
 if(role==="admin"&&"projection" in r&&r.state==="submitted"){
  const review=r.review as DossierReview&{sourceDigest?:string};
  return r.sourceDigest===review?.sourceDigest?["approve","return"]:["return"];
 }
 return [];
}
export function command(role:OperationalRole,r:Read,action:PedagogicalAction,body:string){
 if(!allowedActions(role,r).includes(action))throw Error("R25_ACTION_DENIED");
 const text=body.trim();
 if(action!=="approve"&&(!text||text.length>1000))throw Error("R25_COMMENT_REQUIRED");
 return {p_action:action,p_expected_digest:"subject" in r?r.subject.writeDigest:action==="return"?null:r.sourceDigest,p_expected_event:r.reviewEventId,p_body:action==="approve"?null:text};
}
