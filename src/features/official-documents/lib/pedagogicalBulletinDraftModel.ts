export type DraftScope={schoolId:string;schoolYearId:string;classId:string;periodId:string};
export type StudentRef={studentId:string;studentName:string};
export type DraftText={id:string;body:string;createdAt:string};
export type DraftRead=DraftScope&{studentId:string;subjectId:string|null;draft:DraftText|null};
export type DraftRoster=DraftScope&{students:StudentRef[];canEditGeneral:boolean};
export type SubjectSummary={subjectId:string;subjectName:string;coefficient:number|null;averageOn20:number|null;state:"ready"|"incomplete"|"not_configured";includedAssessments:number;publishedAssessments:number;missingAssessments:number};
export type DraftContribution=DraftText&{subjectId:string|null;authorName:string};
export type CoordinationPreview=DraftScope&StudentRef&{projection:"schoolnet_v2_pedagogical_draft_v1";pedagogicalScoped:true;previewOnly:true;documentState:"provisional";state:"ready"|"incomplete"|"not_configured";averageOn20:number|null;expectedSubjects:number;readySubjects:number;subjects:SubjectSummary[];comments:DraftContribution[];canEditGeneral:boolean};
export type PrincipalClass={id:string;schoolId:string;classId:string;schoolYearId:string;className:string;schoolName:string;schoolYear:string};
export const isUuid=(v:unknown):v is string=>typeof v==="string"&&/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i.test(v);
export const isRecord=(v:unknown):v is Record<string,unknown>=>v!==null&&typeof v==="object"&&!Array.isArray(v);
const text=(v:unknown,max=500):v is string=>typeof v==="string"&&v.trim().length>0&&v.length<=max;
const date=(v:unknown):v is string=>typeof v==="string"&&Number.isFinite(Date.parse(v));
const exact=(v:Record<string,unknown>,keys:string[])=>Object.keys(v).length===keys.length&&keys.every(k=>Object.prototype.hasOwnProperty.call(v,k));
const scopeKeys=["schoolId","schoolYearId","classId","periodId"] as const;
export function validDraftScope(v:DraftScope):boolean{return scopeKeys.every(k=>isUuid(v[k]));}
function matches(v:Record<string,unknown>,scope:DraftScope){return validDraftScope(scope)&&scopeKeys.every(k=>v[k]===scope[k]);}
const score=(v:unknown):v is number=>typeof v==="number"&&Number.isFinite(v)&&v>=0&&v<=20;
const count=(v:unknown,max:number):v is number=>typeof v==="number"&&Number.isSafeInteger(v)&&v>=0&&v<=max;
const state=(v:unknown)=>v==="ready"||v==="incomplete"||v==="not_configured";
function draft(v:unknown):v is DraftText{return isRecord(v)&&exact(v,["id","body","createdAt"])&&isUuid(v.id)&&text(v.body,1000)&&date(v.createdAt);}
export function isDraftRead(v:unknown,scope:DraftScope,student:string,subject:string|null):v is DraftRead{
 return isRecord(v)&&matches(v,scope)&&exact(v,[...scopeKeys,"studentId","subjectId","draft"])&&isUuid(student)&&v.studentId===student&&v.subjectId===subject&&(subject===null||isUuid(subject))&&(v.draft===null||draft(v.draft));
}
export function isDraftRoster(v:unknown,scope:DraftScope):v is DraftRoster{
 if(!isRecord(v)||!matches(v,scope)||!exact(v,[...scopeKeys,"students","canEditGeneral"])||typeof v.canEditGeneral!=="boolean"||!Array.isArray(v.students)||v.students.length>250)return false;
 const seen=new Set<string>();
 for(const r of v.students){if(!isRecord(r)||!exact(r,["studentId","studentName"])||!isUuid(r.studentId)||seen.has(r.studentId)||!text(r.studentName))return false;seen.add(r.studentId);}
 return true;
}
export function isCoordinationPreview(v:unknown,scope:DraftScope,student:string):v is CoordinationPreview{
 if(!isRecord(v)||!matches(v,scope)||!exact(v,[...scopeKeys,"studentId","studentName","projection","pedagogicalScoped","previewOnly","documentState","state","averageOn20","expectedSubjects","readySubjects","subjects","comments","canEditGeneral"])
 ||!isUuid(student)||v.studentId!==student||!text(v.studentName)||v.projection!=="schoolnet_v2_pedagogical_draft_v1"||v.pedagogicalScoped!==true||v.previewOnly!==true||v.documentState!=="provisional"||!state(v.state)
 ||typeof v.canEditGeneral!=="boolean"||!count(v.expectedSubjects,60)||v.expectedSubjects===0||!count(v.readySubjects,v.expectedSubjects)||!Array.isArray(v.subjects)||v.subjects.length!==v.expectedSubjects||!Array.isArray(v.comments)||v.comments.length>500)return false;
 if(v.state==="ready"?(!score(v.averageOn20)||v.readySubjects!==v.expectedSubjects):v.averageOn20!==null)return false;
 const subjects=new Set<string>();
 for(const s of v.subjects){
  if(!isRecord(s)||!exact(s,["subjectId","subjectName","coefficient","averageOn20","state","includedAssessments","publishedAssessments","missingAssessments"])||!isUuid(s.subjectId)||subjects.has(s.subjectId)||!text(s.subjectName)||!(s.coefficient===null||(score(s.coefficient)&&s.coefficient>=0.25))||!state(s.state)||!count(s.includedAssessments,500)||!count(s.publishedAssessments,s.includedAssessments)||s.missingAssessments!==s.includedAssessments-s.publishedAssessments||!(s.averageOn20===null||score(s.averageOn20)))return false;
  if(s.state!=="ready"&&s.averageOn20!==null)return false;
  if(v.state==="ready"&&(s.state!=="ready"||!score(s.averageOn20)))return false;
  subjects.add(s.subjectId);
 }
 const seen=new Set<string>();
 for(const c of v.comments){
  if(!isRecord(c)||!exact(c,["id","subjectId","authorName","body","createdAt"])||!isUuid(c.id)||seen.has(c.id)||!(c.subjectId===null||(isUuid(c.subjectId)&&subjects.has(c.subjectId)))||!text(c.authorName)||!text(c.body,1000)||!date(c.createdAt))return false;
  seen.add(c.id);
 }
 return true;
}
export function isPrincipalClasses(v:unknown):v is PrincipalClass[]{
 if(!Array.isArray(v)||v.length>250)return false;
 const seen=new Set<string>();
 for(const r of v){if(!isRecord(r)||!exact(r,["id","schoolId","classId","schoolYearId","className","schoolName","schoolYear"])||!isUuid(r.id)||seen.has(r.id)||!isUuid(r.schoolId)||!isUuid(r.classId)||!isUuid(r.schoolYearId)||!text(r.className)||!text(r.schoolName)||!text(r.schoolYear))return false;seen.add(r.id);}
 return true;
}
export const formatDraftScore=(v:number|null)=>v===null?"—":v.toLocaleString("fr-FR",{minimumFractionDigits:2,maximumFractionDigits:2});
