// R2.5-F.2-B.1: exact nominated-scope client contracts, including reviewed revisions.
// The database remains the sole authority for permissions and transitions.
export type PedRole="teacher"|"approver";
export type PedCaseState="submitted"|"approved"|"correction_requested"|"refused";
export type PedEntry={scopeId:string;schoolId:string;schoolYearId:string;classId:string;periodId:string;studentId:string;studentName:string;className:string;periodName:string;schoolYearName:string;actorRole:PedRole;validUntil:string;caseId:string|null;caseVersion:number|null;caseState:PedCaseState|null;specimenOnly:true};
export type PedIdentityInput={officialName:string;nationalMatricule:string|null;birthDate:string|null;birthPlace:string|null;schoolGender:"male"|"female"|null;repeatingStatus:"yes"|"no"|null;sourceReference:string;correctionReason:string|null};
export type PedIdentity=Omit<PedIdentityInput,"officialName"|"sourceReference"|"correctionReason">&{officialName:string|null;sourceReference:string|null;fullName:string|null;internalEnrollmentNumber:string|null;recordId:string|null;recordVersion:number;photoState:"recorded"|"not_provided"|"verification_required";photoSha256:string|null;canEdit:boolean};
export type PedSubject={subjectId:string;subjectName:string;teachers:string[];state:"ready"|"unassigned"|"assignment_review"|"results_incomplete"|"appreciation_missing";visaState:"pending"|"valid"|"revoked"|"stale";averageOn20:number|null;coefficient:number|null;appreciation:string|null;expectedDigest:string|null;lastEventId:string|null;canSign:boolean;canRevoke:boolean};
export type PedDecision={councilDate:string;reference:string;appreciation:string;distinction:"none"|"honor_roll"|"honor_encouragement"|"honor_congratulations";workSanction:"none"|"warning"|"reprimand";attendanceSanction:"none"|"warning"|"reprimand"};
export type PedCouncil={sourceState:string;state:"none"|"returned"|"stale"|"proposed"|"confirmed";expectedDigest:string|null;eventId:string|null;decision:PedDecision|null;canPropose:boolean;canConfirm:boolean;canReturn:boolean;history:{eventId:string;sequence:number;action:"proposed"|"confirmed"|"returned";actorName:string;createdAt:string;reason:string|null}[]};
export type PedAttendance={state:"no_sessions"|"partial"|"observed";observedSessions:number;present:number|null;justifiedAbsences:number|null;unjustifiedAbsences:number|null;pendingAbsences:number|null;late:number|null};
export type PedPreview={averageOn20:number;rank:number;studentCount:number;officialName:string;identity:PedIdentity;subjects:{subjectId:string;subjectName:string;coefficient:number;averageOn20:number}[];comments:{id:string;subjectId:string|null;authorName:string;body:string}[];attendance:PedAttendance;council:PedDecision};
export type PedDetail=Omit<PedEntry,"studentName"|"className"|"periodName"|"schoolYearName">&{packageState:string;liveDigest:string|null;submittedDigest:string|null;sourceMatches:boolean|null;policyReady:boolean;identity:PedIdentity;attendance:PedAttendance;subjects:PedSubject[];council:PedCouncil;preview:PedPreview|null;requiresAttendanceAck:boolean;canSubmit:boolean;canApprove:boolean;revision?:PedRevision};
export const PED_PAGE_SIZE=50;
function fail():never{throw Error("PED_INVALID");}
const object=(v:unknown):Record<string,unknown>=>v!==null&&typeof v==="object"&&!Array.isArray(v)?v as Record<string,unknown>:fail();
const exact=(o:Record<string,unknown>,keys:string)=>{if(Object.keys(o).sort().join(",")!==keys.split(",").sort().join(","))fail();};
const id=(v:unknown):string=>typeof v==="string"&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(v)?v:fail();
const nullableId=(v:unknown)=>v===null?null:id(v);
const digest=(v:unknown)=>v===null?null:typeof v==="string"&&/^[0-9a-f]{64}$/.test(v)?v:fail();
const str=(v:unknown,max=500,min=1):string=>typeof v==="string"&&v.trim().length>=min&&v.length<=max?v:fail();
const opt=(v:unknown,max=500)=>v===null?null:str(v,max);
// Match PostgreSQL's Unicode character bound, rather than UTF-16 code units.
export const PED_APPRECIATION_LIMIT=1000;
export function validAppreciationText(v:unknown):v is string{
 return typeof v==="string"&&v.trim().length>0&&Array.from(v).length<=PED_APPRECIATION_LIMIT&&new TextEncoder().encode(v).length<=4000&&Array.from(v).every(c=>{const n=c.codePointAt(0)??0;return n!==0&&(n<0xd800||n>0xdfff);});
}
function appreciationText(v:unknown):string{if(!validAppreciationText(v))fail();return v;}

const bool=(v:unknown):boolean=>typeof v==="boolean"?v:fail();
const integer=(v:unknown,min=0,max=2147483647):number=>typeof v==="number"&&Number.isSafeInteger(v)&&v>=min&&v<=max?v:fail();
const number=(v:unknown,min:number,max:number):number=>typeof v==="number"&&Number.isFinite(v)&&v>=min&&v<=max?v:fail();
const optNum=(v:unknown,min:number,max:number)=>v===null?null:number(v,min,max);
const one=<T extends string>(v:unknown,options:readonly T[]):T=>typeof v==="string"&&options.includes(v as T)?v as T:fail();
const date=(v:unknown)=>typeof v==="string"&&/^\d{4}-\d{2}-\d{2}$/.test(v)&&Number.isFinite(Date.parse(v))&&new Date(v).toISOString().slice(0,10)===v?v:fail();
const stamp=(v:unknown)=>typeof v==="string"&&v.length<=45&&/^\d{4}-\d{2}-\d{2}T/.test(v)&&Number.isFinite(Date.parse(v))?v:fail();
const list=(v:unknown,min:number,max:number):unknown[]=>Array.isArray(v)&&v.length>=min&&v.length<=max?v:fail();
const tupleKeys=["schoolId","schoolYearId","classId","periodId","studentId"] as const;
const coreKeys="scopeId,schoolId,schoolYearId,classId,periodId,studentId,actorRole,validUntil,caseId,caseVersion,caseState,specimenOnly";
const validCase=(state:unknown,version:unknown):boolean=>typeof version==="number"&&Number.isInteger(version)&&version>=2&&version<=150&&(state==="submitted"?version%3===2:typeof state==="string"&&["approved","correction_requested","refused"].includes(state)&&version%3===0);
const editableCase=(state:PedCaseState|null,version:number|null)=> (state==="correction_requested"||state==="refused")&&version!==null&&version<150;
export const canPreparePed=(d:PedDetail)=>d.caseId===null||(d.revision?.canPrepare===true&&(editableCase(d.caseState,d.caseVersion)||(d.caseState==="approved"&&d.revision.reopening?.state==="authorized"&&d.revision.caseVersion===d.caseVersion)));
export const caseLabel=(state:PedCaseState|null)=>state==="submitted"?"Soumis":state==="approved"?"Approuvé":state==="correction_requested"?"Correction demandée":state==="refused"?"Refusé":"En préparation";
const core=(o:Record<string,unknown>,schoolId:string,role:PedRole)=>{
 const scopeId=id(o.scopeId),schoolYearId=id(o.schoolYearId),classId=id(o.classId),periodId=id(o.periodId),studentId=id(o.studentId),caseId=nullableId(o.caseId);
 if(id(o.schoolId)!==schoolId||o.actorRole!==role||o.specimenOnly!==true)fail();
 if(caseId===null?(o.caseState!==null||o.caseVersion!==null):!validCase(o.caseState,o.caseVersion))fail();
 return {scopeId,schoolId,schoolYearId,classId,periodId,studentId,actorRole:role,validUntil:stamp(o.validUntil),caseId,caseVersion:o.caseVersion as PedEntry["caseVersion"],caseState:o.caseState as PedEntry["caseState"],specimenOnly:true as const};
};
function sameTuple(o:Record<string,unknown>,entry:PedEntry){if(tupleKeys.some(k=>o[k]!==entry[k]))fail();}
export function parsePedPage(raw:unknown,schoolId:string,role:PedRole,after:string|null):PedEntry[]{
 id(schoolId);if(after!==null)id(after);
 const rows=list(raw,0,PED_PAGE_SIZE).map(value=>{const o=object(value);exact(o,coreKeys+",studentName,className,periodName,schoolYearName");return {...core(o,schoolId,role),studentName:str(o.studentName),className:str(o.className),periodName:str(o.periodName),schoolYearName:str(o.schoolYearName)};});
 let previous=after;for(const row of rows){if(previous!==null&&row.scopeId<=previous)fail();previous=row.scopeId;}return rows;
}
function parseIdentity(v:unknown,role:PedRole):PedIdentity{
 const o=object(v);
 const recordId=nullableId(o.recordId),recordVersion=integer(o.recordVersion,0,100),photoState=one(o.photoState,["recorded","not_provided","verification_required"] as const),photoSha256=digest(o.photoSha256),canEdit=bool(o.canEdit);
 if((recordId===null)!==(recordVersion===0)||(photoState==="recorded")!==(photoSha256!==null)||(role==="teacher"&&(canEdit||o.sourceReference!==null)))fail();
 return {officialName:opt(o.officialName,150),fullName:opt(o.fullName),internalEnrollmentNumber:opt(o.internalEnrollmentNumber),nationalMatricule:opt(o.nationalMatricule,64),birthDate:o.birthDate===null?null:date(o.birthDate),birthPlace:opt(o.birthPlace,150),schoolGender:o.schoolGender===null?null:one(o.schoolGender,["male","female"] as const),repeatingStatus:o.repeatingStatus===null?null:one(o.repeatingStatus,["yes","no"] as const),sourceReference:opt(o.sourceReference,120),recordId,recordVersion,photoState,photoSha256,canEdit};
}
function parseAttendance(v:unknown):PedAttendance{
 const o=object(v),state=one(o.state,["no_sessions","partial","observed"] as const),observedSessions=integer(o.observedSessions);
 const n=(k:string)=>o[k]===null?null:integer(o[k],0,observedSessions);
 const result={state,observedSessions,present:n("present"),justifiedAbsences:n("justifiedAbsences"),unjustifiedAbsences:n("unjustifiedAbsences"),pendingAbsences:n("pendingAbsences"),late:n("late")};
 if(state==="no_sessions"&&(observedSessions!==0||Object.values(result).slice(2).some(x=>x!==null)))fail();
 return result;
}
function parseSubject(v:unknown,role:PedRole):PedSubject{
 const o=object(v);exact(o,"subjectId,subjectName,teachers,state,visaState,visaAt,averageOn20,coefficient,appreciation,expectedDigest,lastEventId,canSign,canRevoke");
 const result:PedSubject={subjectId:id(o.subjectId),subjectName:str(o.subjectName),teachers:list(o.teachers,0,20).map(v=>str(v)),state:one(o.state,["ready","unassigned","assignment_review","results_incomplete","appreciation_missing"] as const),visaState:one(o.visaState,["pending","valid","revoked","stale"] as const),averageOn20:optNum(o.averageOn20,0,20),coefficient:optNum(o.coefficient,0,20),appreciation:o.appreciation===null?null:appreciationText(o.appreciation),expectedDigest:digest(o.expectedDigest),lastEventId:nullableId(o.lastEventId),canSign:bool(o.canSign),canRevoke:bool(o.canRevoke)};
 if(o.visaAt!==null)stamp(o.visaAt);
 if(role==="approver"&&(result.appreciation!==null||result.expectedDigest!==null||result.lastEventId!==null||result.canSign||result.canRevoke))fail();
 if((result.canSign||result.canRevoke)&&(result.expectedDigest===null||result.state!=="ready"||result.canSign===result.canRevoke))fail();
 if(result.canSign&&result.visaState==="valid"||result.canRevoke&&(result.visaState!=="valid"||result.lastEventId===null))fail();
 return result;
}
function decision(v:unknown):PedDecision{
 const o=object(v);exact(o,"councilDate,reference,appreciation,distinction,workSanction,attendanceSanction");
 return {councilDate:date(o.councilDate),reference:str(o.reference,120,3),appreciation:str(o.appreciation,1000),distinction:one(o.distinction,["none","honor_roll","honor_encouragement","honor_congratulations"] as const),workSanction:one(o.workSanction,["none","warning","reprimand"] as const),attendanceSanction:one(o.attendanceSanction,["none","warning","reprimand"] as const)};
}
function parseCouncil(v:unknown,entry:PedEntry):PedCouncil{
 const o=object(v);sameTuple(o,entry);if(o.previewOnly!==true)fail();
 const result:PedCouncil={sourceState:str(o.sourceState,80),state:one(o.state,["none","returned","stale","proposed","confirmed"] as const),expectedDigest:digest(o.expectedDigest),eventId:nullableId(o.eventId),decision:o.decision===null?null:decision(o.decision),canPropose:bool(o.canPropose),canConfirm:bool(o.canConfirm),canReturn:bool(o.canReturn),history:list(o.history,0,100).map(v=>{const h=object(v);exact(h,"eventId,sequence,action,actorName,createdAt,reason");return {eventId:id(h.eventId),sequence:integer(h.sequence,1,100),action:one(h.action,["proposed","confirmed","returned"] as const),actorName:str(h.actorName),createdAt:stamp(h.createdAt),reason:opt(h.reason,2000)};})};
 if((result.eventId===null)!==(result.decision===null)||(result.state==="none")!==(result.eventId===null)||(result.history[result.history.length-1]?.eventId??null)!==result.eventId||result.history.some((h,i)=>h.sequence!==i+1))fail();
 if(entry.actorRole==="teacher"&&(result.canConfirm||result.canReturn)||entry.actorRole==="approver"&&result.canPropose)fail();
 if(result.canPropose&&(result.expectedDigest===null||!["none","returned"].includes(result.state))||result.canConfirm&&(result.expectedDigest===null||result.state!=="proposed")||result.canReturn&&!["proposed","confirmed","stale"].includes(result.state))fail();
 return result;
}
function parsePreview(v:unknown,entry:PedEntry):PedPreview{
 const o=object(v);sameTuple(o,entry);if(o.projection!=="schoolnet_v2_pedagogical_draft_v1"||o.state!=="ready"||o.previewOnly!==true)fail();
 const p=object(o.professional),i=object(p.identity),rank=object(p.ranking),c=object(p.council);
 if(p.format!=="SCHOOLNET_PROFESSIONAL_A4_V1"||p.pilotOnly!==true||rank.state!=="ready")fail();sameTuple(rank,entry);
 const subjects=list(o.subjects,1,2).map(v=>{const s=object(v);return {subjectId:id(s.subjectId),subjectName:str(s.subjectName),coefficient:number(s.coefficient,0.25,20),averageOn20:number(s.averageOn20,0,20)};});
 const ids=new Set(subjects.map(s=>s.subjectId));if(ids.size!==subjects.length||o.expectedSubjects!==subjects.length||o.readySubjects!==subjects.length)fail();
 const comments=list(o.comments,subjects.length+1,50).map(v=>{const c=object(v);exact(c,"id,subjectId,authorName,body,createdAt");const subjectId=nullableId(c.subjectId);if(subjectId!==null&&!ids.has(subjectId))fail();stamp(c.createdAt);return {id:id(c.id),subjectId,authorName:str(c.authorName),body:appreciationText(c.body)};});
 if(comments.filter(c=>c.subjectId===null).length!==1||subjects.some(s=>!comments.some(c=>c.subjectId===s.subjectId)))fail();
 const studentCount=integer(rank.studentCount,1,250);
 return {averageOn20:number(o.averageOn20,0,20),rank:integer(rank.rank,1,studentCount),studentCount,officialName:str(i.officialName,150),identity:parseIdentity({...i,sourceReference:null,canEdit:false},entry.actorRole),subjects,comments,attendance:parseAttendance(p.attendance),council:decision(c.decision)};
}
export function parsePedDetail(raw:unknown,entry:PedEntry,revision?:PedRevision):PedDetail{
 const o=object(raw);exact(o,coreKeys+",packageState,liveDigest,submittedDigest,sourceMatches,policyReady,identity,subjects,council,preview,requiresAttendanceAck,canSubmit,canApprove");
 sameTuple(o,entry);if(o.scopeId!==entry.scopeId||(entry.caseId!==null&&o.caseId!==entry.caseId))fail();
 const c=core(o,entry.schoolId,entry.actorRole),identityEnvelope=object(o.identity);sameTuple(identityEnvelope,entry);if(identityEnvelope.previewOnly!==true||identityEnvelope.rule!=="OBSERVED_SESSIONS_V1")fail();
 const identity=parseIdentity(identityEnvelope.identity,entry.actorRole),attendance=parseAttendance(identityEnvelope.attendance),subjects=list(o.subjects,1,2).map(v=>parseSubject(v,entry.actorRole)),council=parseCouncil(o.council,entry);
 if(new Set(subjects.map(s=>s.subjectId)).size!==subjects.length)fail();
 const packageState=one(o.packageState,["dossier_incomplete","ranking_pending","subject_visas_pending","identity_pending","council_pending","attendance_review","ready"] as const);
 const liveDigest=digest(o.liveDigest),submittedDigest=digest(o.submittedDigest),sourceMatches=o.sourceMatches===null?null:bool(o.sourceMatches),policyReady=bool(o.policyReady),canSubmit=bool(o.canSubmit),canApprove=bool(o.canApprove),requiresAttendanceAck=bool(o.requiresAttendanceAck),preview=o.preview===null?null:parsePreview(o.preview,entry);
 if((packageState==="ready")!==(liveDigest!==null)||(c.caseId===null?(submittedDigest!==null||sourceMatches!==null||(preview!==null)!==(packageState==="ready")):(submittedDigest===null||sourceMatches===null||preview===null)))fail();
 if(sourceMatches===true&&liveDigest!==submittedDigest)fail();
 if(c.caseId!==null&&!editableCase(c.caseState,c.caseVersion)&&!(c.caseState==="approved"&&revision?.reopening?.state==="authorized"&&revision.canPrepare&&revision.caseId===c.caseId&&revision.caseVersion===c.caseVersion&&revision.schoolId===c.schoolId&&revision.scopeId===c.scopeId&&revision.actorRole===c.actorRole&&revision.submittedDigest===submittedDigest)&&(identity.canEdit||subjects.some(s=>s.canSign||s.canRevoke)||council.canPropose||council.canConfirm||council.canReturn||canSubmit))fail();
 if(canSubmit!==(entry.actorRole==="teacher"&&c.caseId===null&&policyReady&&packageState==="ready")||canApprove!==(entry.actorRole==="approver"&&c.caseState==="submitted"&&c.caseVersion===2&&policyReady&&sourceMatches===true))fail();
 if(requiresAttendanceAck!==(packageState==="ready"&&attendance.state==="no_sessions"))fail();
 return {...c,packageState,liveDigest,submittedDigest,sourceMatches,policyReady,identity,attendance,subjects,council,preview,requiresAttendanceAck,canSubmit,canApprove};
}
export type PedAppreciationEvent={eventId:string;previousId:string|null;body:string;createdAt:string};
export type PedAppreciationPage={schoolId:string;scopeId:string;subjectId:string|null;current:PedAppreciationEvent|null;history:PedAppreciationEvent[];nextBefore:string|null;canWrite:boolean;specimenOnly:true};
export type PedAppreciationAction={kind:"appreciation";subjectId:string|null;expected:string|null;previousBody:string|null;body:string};
export type PedAction=PedAppreciationAction|{kind:"approval_reopen";reason:string}|{kind:"revision_decide";decision:"correction_requested"|"approval_refused";reason:string}|{kind:"revision_submit";ack:boolean}|{kind:"revision_approve"}|{kind:"identity";data:PedIdentityInput;photoAction:"keep"|"remove"|"replace";photoBase64:string|null}|{kind:"visa";subjectId:string;action:"signed"|"revoked"}|{kind:"council";action:"proposed"|"confirmed"|"returned";decision:PedDecision|null;reason:string|null}|{kind:"submit";ack:boolean}|{kind:"approve"};
function appreciationEvent(v:unknown):PedAppreciationEvent{
 const o=object(v);exact(o,"eventId,previousId,body,createdAt");
 const event={eventId:id(o.eventId),previousId:nullableId(o.previousId),body:appreciationText(o.body),createdAt:stamp(o.createdAt)};
 if(event.previousId===event.eventId)fail();return event;
}
export function parsePedAppreciationPage(raw:unknown,schoolId:string,scopeId:string,subjectId:string|null,before:string|null):PedAppreciationPage{
 id(schoolId);id(scopeId);nullableId(subjectId);nullableId(before);
 const o=object(raw);exact(o,"schoolId,scopeId,subjectId,current,history,nextBefore,canWrite,specimenOnly");
 if(o.schoolId!==schoolId||o.scopeId!==scopeId||o.subjectId!==subjectId||o.specimenOnly!==true)fail();
 const current=o.current===null?null:appreciationEvent(o.current),history=list(o.history,0,20).map(appreciationEvent),nextBefore=nullableId(o.nextBefore),canWrite=bool(o.canWrite);
 const last=history[history.length-1];
 if(new Set(history.map(h=>h.eventId)).size!==history.length||history.some(h=>h.eventId===before))fail();
 if(current===null&&(history.length!==0||before!==null||nextBefore!==null))fail();
 if(before===null&&JSON.stringify(current)!==JSON.stringify(history[0]??null))fail();
 if(before!==null&&history.some(h=>h.eventId===current?.eventId))fail();
 if(history.some((h,i)=>i>0&&(history[i-1].previousId!==h.eventId||Date.parse(history[i-1].createdAt)<Date.parse(h.createdAt))))fail();
 if(nextBefore!==null&&(history.length!==20||last?.eventId!==nextBefore||last.previousId===null))fail();
 if(nextBefore===null&&last&&last.previousId!==null)fail();
 return {schoolId,scopeId,subjectId,current,history,nextBefore,canWrite,specimenOnly:true};
}
export function sameAppreciationHead(a:PedAppreciationPage,b:PedAppreciationPage){
 return a.schoolId===b.schoolId&&a.scopeId===b.scopeId&&a.subjectId===b.subjectId&&a.canWrite===b.canWrite&&JSON.stringify(a.current)===JSON.stringify(b.current);
}
export function appreciationAction(p:PedAppreciationPage,body:string):PedAppreciationAction{
 const text=appreciationText(body).trim();
 if(!p.canWrite||p.current?.body===text)fail();
 return {kind:"appreciation",subjectId:p.subjectId,expected:p.current?.eventId??null,previousBody:p.current?.body??null,body:text};
}
function identityData(v:PedIdentityInput,hasRecord:boolean):PedIdentityInput{
 const o=object(v);exact(o,"officialName,nationalMatricule,birthDate,birthPlace,schoolGender,repeatingStatus,sourceReference,correctionReason");
 const field=(v:unknown,max:number,min=1)=>{const s=str(v,max,min).trim();if(Array.from(s,c=>c.charCodeAt(0)).some(n=>n<=31||n===127))fail();return s;};
 const optional=(v:unknown,max:number)=>v===null?null:field(v,max);
 if(hasRecord?v.correctionReason===null:v.correctionReason!==null)fail();
 return {officialName:field(v.officialName,150),nationalMatricule:optional(v.nationalMatricule,64),birthDate:v.birthDate===null?null:date(v.birthDate),birthPlace:optional(v.birthPlace,150),schoolGender:v.schoolGender===null?null:one(v.schoolGender,["male","female"] as const),repeatingStatus:v.repeatingStatus===null?null:one(v.repeatingStatus,["yes","no"] as const),sourceReference:field(v.sourceReference,120,3),correctionReason:v.correctionReason===null?null:field(v.correctionReason,500,5)};
}
export function pedCommand(d:PedDetail,a:PedAction,key:string):{endpoint:string;body:Record<string,unknown>}{
 const base={p_school:id(d.schoolId),p_scope:id(d.scopeId)};
 if(Date.parse(d.validUntil)<=Date.now())fail();
 if(a.kind==="appreciation"){
  if(d.actorRole!=="teacher"||!canPreparePed(d)||(a.subjectId!==null&&!d.subjects.some(s=>s.subjectId===a.subjectId)))fail();
  const expected=nullableId(a.expected),body=appreciationText(a.body).trim();
  if((expected===null)!==(a.previousBody===null)||a.previousBody===body)fail();
  if(a.previousBody!==null)appreciationText(a.previousBody);
  return {endpoint:"appreciation_write",body:{...base,p_subject:nullableId(a.subjectId),p_expected:expected,p_body:body}};
 }
 if(a.kind==="identity"){
  if(d.actorRole!=="approver"||!canPreparePed(d)||!d.identity.canEdit)fail();
  if(!["keep","remove","replace"].includes(a.photoAction)|| (a.photoAction==="replace"?(typeof a.photoBase64!=="string"||a.photoBase64.length>174764||!/^[A-Za-z0-9+/]+={0,2}$/.test(a.photoBase64)):a.photoBase64!==null))fail();
  return {endpoint:"identity_write",body:{...base,p_expected:d.identity.recordId,p_data:identityData(a.data,d.identity.recordId!==null),p_photo_action:a.photoAction,p_photo_base64:a.photoBase64}};
 }
 if(a.kind==="visa"){
  const s=d.subjects.find(s=>s.subjectId===a.subjectId);
  if(!s||d.actorRole!=="teacher"||!canPreparePed(d)||!s.expectedDigest||(a.action==="signed"?!s.canSign:a.action==="revoked"?!s.canRevoke:true))return fail();
  return {endpoint:"subject_write",body:{...base,p_subject:s.subjectId,p_action:a.action,p_digest:s.expectedDigest,p_previous:s.lastEventId}};
 }
 if(a.kind==="council"){
  const c=d.council;if(!canPreparePed(d))fail();
  if(a.action==="proposed"){if(d.actorRole!=="teacher"||!c.canPropose||!c.expectedDigest||a.reason!==null||a.decision===null)fail();}
  else if(a.action==="confirmed"){if(d.actorRole!=="approver"||!c.canConfirm||!c.expectedDigest||a.decision!==null||a.reason!==null)fail();}
  else if(a.action==="returned"){if(d.actorRole!=="approver"||!c.canReturn||a.decision!==null||a.reason===null)fail();}else fail();
  return {endpoint:"council_write",body:{...base,p_action:a.action,p_expected_event:c.eventId,p_expected_digest:a.action==="returned"?null:c.expectedDigest,p_decision:a.decision===null?null:decision(a.decision),p_reason:a.action==="returned"?str(a.reason,2000,5).trim():null}};
 }
 id(key);
 const r=d.revision;
 if(a.kind==="approval_reopen"){
  const x=r?.reopening;
  if(!r||!x?.canReopen||d.actorRole!=="approver"||d.caseState!=="approved"||r.selectedRevision!==r.documentRevision||r.caseId!==d.caseId||r.caseVersion!==d.caseVersion||!["unbound","abandoned","withdrawn"].includes(x.state))return fail();
  return {endpoint:"approval_reopen",body:{...base,p_case:r.caseId,p_version:r.caseVersion,p_digest:r.submittedDigest,p_binding:x.bindingId,p_abandoned:x.abandonedEventId,p_withdrawn:x.withdrawnEventId,p_key:key,p_reason:revisionReason(a.reason)}};
 }
 if(a.kind==="revision_decide"||a.kind==="revision_submit"||a.kind==="revision_approve"){
  if(!r||r.selectedRevision!==r.documentRevision||r.caseId!==d.caseId||r.caseVersion!==d.caseVersion)fail();
  const common={...base,p_case:r.caseId,p_version:r.caseVersion,p_key:key};
  if(a.kind==="revision_decide"&&r.canDecide&&d.actorRole==="approver")return {endpoint:"revision_decide",body:{...common,p_digest:r.submittedDigest,p_action:one(a.decision,["correction_requested","approval_refused"] as const),p_reason:revisionReason(a.reason)}};
  if(a.kind==="revision_submit"&&r.canResubmit&&d.actorRole==="teacher"&&r.liveDigest&&r.requiresAttendanceAck===a.ack&&d.policyReady)return {endpoint:"revision_submit",body:{...common,p_previous_digest:r.submittedDigest,p_live_digest:r.liveDigest,p_ack_unknown:bool(a.ack)}};
  if(a.kind==="revision_approve"&&r.canApprove&&d.actorRole==="approver"&&d.policyReady)return {endpoint:"revision_approve",body:{...common,p_revision:r.documentRevision,p_expected_digest:r.submittedDigest}};
  return fail();
 }
 if(a.kind==="submit"&&d.actorRole==="teacher"&&d.canSubmit&&d.caseId===null&&d.liveDigest&&(!d.requiresAttendanceAck||a.ack===true))return {endpoint:"submit",body:{...base,p_key:key,p_expected_digest:d.liveDigest,p_ack_unknown:bool(a.ack)}};
 if(a.kind==="approve"&&d.actorRole==="approver"&&d.canApprove&&d.caseId&&d.caseVersion===2&&d.submittedDigest&&d.sourceMatches===true)return {endpoint:"approve",body:{...base,p_case:d.caseId,p_version:2,p_key:key,p_expected_digest:d.submittedDigest}};
 return fail();
}
export function samePedDetail(a:PedDetail,b:PedDetail){return JSON.stringify(a)===JSON.stringify(b);}
export function parsePedMutation(v:unknown,d:PedDetail,a:PedAction){
 const o=object(v);if(o.scopeId!==d.scopeId||o.specimenOnly!==true)fail();
 if(a.kind==="appreciation"){exact(o,"eventId,scopeId,subjectId,specimenOnly");if(o.subjectId!==a.subjectId||id(o.eventId)===a.expected)fail();}
 else if(a.kind==="identity"){exact(o,"eventId,version,scopeId,specimenOnly");id(o.eventId);if(o.version!==d.identity.recordVersion+1)fail();}
 else if(a.kind==="visa"){exact(o,"eventId,action,scopeId,subjectId,specimenOnly");id(o.eventId);if(o.action!==a.action||o.subjectId!==a.subjectId)fail();}
 else if(a.kind==="council"){exact(o,"eventId,action,scopeId,specimenOnly");id(o.eventId);if(o.action!==a.action)fail();}
 else if(a.kind==="approval_reopen"){
  const r=d.revision,x=r?.reopening;if(!r||!x?.canReopen)fail();
  exact(o,"scopeId,caseId,documentRevision,caseVersion,authorizationId,publicationState,replayed,specimenOnly");id(o.authorizationId);bool(o.replayed);
  if(o.caseId!==r.caseId||o.documentRevision!==r.documentRevision||o.caseVersion!==r.caseVersion||o.publicationState!==x.state)fail();
 }
 else if(a.kind==="revision_decide"||a.kind==="revision_submit"||a.kind==="revision_approve"){
  const r=d.revision;if(!r)fail();exact(o,"caseId,state,version,documentRevision,replayed,scopeId,specimenOnly");bool(o.replayed);
  const submit=a.kind==="revision_submit",state=submit?"submitted":a.kind==="revision_approve"?"approved":a.decision==="approval_refused"?"refused":"correction_requested";
  if(o.caseId!==r.caseId||o.state!==state||o.version!==r.caseVersion+(submit?2:1)||o.documentRevision!==r.documentRevision+(submit?1:0))fail();
 }
 else{exact(o,"caseId,state,version,replayed,scopeId,specimenOnly");id(o.caseId);bool(o.replayed);if(a.kind==="submit"?(o.state!=="submitted"||o.version!==2):(o.caseId!==d.caseId||o.state!=="approved"||o.version!==3))fail();}
}
export const packageLabel=(state:string):string=>({"dossier_incomplete":"Résultats ou appréciations à compléter","ranking_pending":"Classement à vérifier","subject_visas_pending":"Visas de matières en attente","identity_pending":"Identité scolaire à vérifier","council_pending":"Conseil de classe à confirmer","attendance_review":"Assiduité à vérifier","ready":"Dossier complet"} as Record<string,string>)[state]??"État non reconnu";
export const subjectLabel=(state:string):string=>({"ready":"Résultats et appréciation prêts","unassigned":"Aucun enseignant affecté","assignment_review":"Affectation à vérifier","results_incomplete":"Résultats incomplets","appreciation_missing":"Appréciation manquante","pending":"Visa en attente","valid":"Visa valide","revoked":"Visa révoqué","stale":"À revoir : source modifiée"} as Record<string,string>)[state]??"État non reconnu";

export function actionTitle(a:PedAction):string{
 if(a.kind==="approval_reopen")return "Autoriser une correction";
 if(a.kind==="revision_decide")return a.decision==="approval_refused"?"Refuser le bulletin":"Demander une correction";
 if(a.kind==="revision_submit")return "Soumettre la nouvelle révision";
 if(a.kind==="revision_approve")return "Approuver la révision";
 if(a.kind==="appreciation")return a.expected===null?"Enregistrer l’appréciation":"Enregistrer une nouvelle version de l’appréciation";
 if(a.kind==="identity")return "Enregistrer l’identité scolaire";
 if(a.kind==="visa")return a.action==="signed"?"Viser la matière":"Révoquer le visa";
 if(a.kind==="council")return a.action==="proposed"?"Proposer le conseil de classe":a.action==="confirmed"?"Confirmer le conseil de classe":"Retourner la décision du conseil";
 return a.kind==="submit"?"Soumettre le bulletin":"Approuver le bulletin";
}

export type PedRevisionEvent={eventId:string;action:"case_opened"|"review_submitted"|"correction_requested"|"approval_refused"|"revision_started"|"approval_granted";fromState:string;toState:string;fromVersion:number;toVersion:number;reason:string|null;actorName:string;createdAt:string};
export type ReopeningState="not_approved"|"limit"|"authorized"|"unbound"|"abandoned"|"withdrawn"|"abandon_required"|"withdraw_required"|"blocked";
export type PedReopeningEvent={authorizationId:string;revision:number;caseVersion:number;digest:string;reason:string;actorName:string;createdAt:string;publicationState:"unbound"|"abandoned"|"withdrawn"};
export type PedReopening={state:ReopeningState;bindingId:string|null;abandonedEventId:string|null;withdrawnEventId:string|null;canReopen:boolean;history:PedReopeningEvent[]};
export type PedRevision={reopening?:PedReopening;schoolId:string;scopeId:string;caseId:string;actorRole:PedRole;caseState:PedCaseState;caseVersion:number;documentRevision:number;selectedRevision:number;submittedDigest:string;selectedDigest:string;frozenPreview:PedPreview;liveState:string;liveDigest:string|null;livePreview:PedPreview|null;sourceMatches:boolean;canPrepare:boolean;canDecide:boolean;canApprove:boolean;canResubmit:boolean;requiresAttendanceAck:boolean;identity:PedIdentity|null;attendance:PedAttendance|null;subjects:PedSubject[];council:PedCouncil|null;events:PedRevisionEvent[];revisions:{revision:number;digest:string;capturedAt:string}[];specimenOnly:true};
export function validRevisionReason(v:unknown):v is string{
 return typeof v==="string"&&Array.from(v.trim()).length>=5&&Array.from(v.trim()).length<=2000&&Array.from(v).every(c=>{const n=c.codePointAt(0)??0;return n!==0&&(n<0xd800||n>0xdfff);});
}
function revisionReason(v:unknown):string{if(!validRevisionReason(v))fail();return v.trim();}
const requiredDigest=(v:unknown):string=>digest(v)??fail();
export function parsePedRevision(raw:unknown,entry:PedEntry,selected:number|null):PedRevision{
 const o=object(raw),hasReopening=Object.prototype.hasOwnProperty.call(o,"reopening");exact(o,"schoolId,scopeId,caseId,actorRole,caseState,caseVersion,documentRevision,selectedRevision,submittedDigest,selectedDigest,frozenPreview,liveState,liveDigest,livePreview,sourceMatches,canPrepare,canDecide,canApprove,canResubmit,requiresAttendanceAck,identity,subjects,council,events,revisions,specimenOnly"+(hasReopening?",reopening":""));
 if(o.schoolId!==entry.schoolId||o.scopeId!==entry.scopeId||o.actorRole!==entry.actorRole||o.specimenOnly!==true||(entry.caseId!==null&&o.caseId!==entry.caseId))fail();
 const caseId=id(o.caseId),caseState=one(o.caseState,["submitted","approved","correction_requested","refused"] as const),caseVersion=integer(o.caseVersion,2,150),documentRevision=integer(o.documentRevision,1,50),selectedRevision=integer(o.selectedRevision,1,documentRevision);
 if(!validCase(caseState,caseVersion)||caseVersion!==3*documentRevision-(caseState==="submitted"?1:0)||selectedRevision!==(selected??documentRevision))fail();
 const submittedDigest=requiredDigest(o.submittedDigest),selectedDigest=requiredDigest(o.selectedDigest),frozenPreview=parsePreview(o.frozenPreview,entry);
 const liveState=one(o.liveState,["dossier_incomplete","ranking_pending","subject_visas_pending","identity_pending","council_pending","attendance_review","ready"] as const),liveDigest=digest(o.liveDigest),sourceMatches=bool(o.sourceMatches),canPrepare=bool(o.canPrepare),canDecide=bool(o.canDecide),canApprove=bool(o.canApprove),canResubmit=bool(o.canResubmit),requiresAttendanceAck=bool(o.requiresAttendanceAck),livePreview=o.livePreview===null?null:parsePreview(o.livePreview,entry);
 if((liveState==="ready")!==(liveDigest!==null)||sourceMatches!==(liveState==="ready"&&liveDigest===submittedDigest)||canDecide!==(entry.actorRole==="approver"&&caseState==="submitted")||canApprove!==(canDecide&&documentRevision>1&&selectedRevision===documentRevision&&sourceMatches)||canResubmit!==(entry.actorRole==="teacher"&&canPrepare&&liveState==="ready"&&liveDigest!==submittedDigest)||(livePreview!==null)!==(canPrepare&&liveState==="ready"))fail();
 const revisions=list(o.revisions,documentRevision,documentRevision).map((v,i)=>{const x=object(v);exact(x,"revision,digest,capturedAt");if(x.revision!==i+1)fail();return {revision:i+1,digest:requiredDigest(x.digest),capturedAt:stamp(x.capturedAt)};});
 if(revisions[documentRevision-1].digest!==submittedDigest||revisions[selectedRevision-1].digest!==selectedDigest||revisions.some((x,i)=>i>0&&(x.digest===revisions[i-1].digest||Date.parse(x.capturedAt)<Date.parse(revisions[i-1].capturedAt))))fail();
 let reopening:PedReopening|undefined;
 if(hasReopening){
  const x=object(o.reopening);exact(x,"state,bindingId,abandonedEventId,withdrawnEventId,canReopen,history");
  const state=one(x.state,["not_approved","limit","authorized","unbound","abandoned","withdrawn","abandon_required","withdraw_required","blocked"] as const),bindingId=nullableId(x.bindingId),abandonedEventId=nullableId(x.abandonedEventId),withdrawnEventId=nullableId(x.withdrawnEventId),canReopen=bool(x.canReopen);
  const history=list(x.history,0,Math.min(documentRevision,49)).map(v=>{
   const h=object(v);exact(h,"authorizationId,revision,caseVersion,digest,reason,actorName,createdAt,publicationState");
   const revision=integer(h.revision,1,Math.min(documentRevision,49)),version=integer(h.caseVersion,3,147),d=requiredDigest(h.digest);
   if(version!==revision*3||revisions[revision-1].digest!==d)fail();
   return {authorizationId:id(h.authorizationId),revision,caseVersion:version,digest:d,reason:revisionReason(h.reason),actorName:str(h.actorName),createdAt:stamp(h.createdAt),publicationState:one(h.publicationState,["unbound","abandoned","withdrawn"] as const)};
  });
  if(new Set(history.map(h=>h.authorizationId)).size!==history.length||history.some((h,i)=>i>0&&(h.revision<=history[i-1].revision||Date.parse(h.createdAt)<Date.parse(history[i-1].createdAt))))fail();
  const current=history.find(h=>h.revision===documentRevision);
  if((state==="authorized")!==(current!==undefined)||((caseState==="approved")!==(state!=="not_approved"))||(caseState==="approved"&&((documentRevision===50)!==(state==="limit"))))fail();
  const terminal=state==="authorized"?current?.publicationState:state;
  if(terminal==="unbound"||["not_approved","limit","blocked"].includes(state)){if(bindingId!==null||abandonedEventId!==null||withdrawnEventId!==null)fail();}
  else if(terminal==="abandoned"){if(!bindingId||!abandonedEventId||withdrawnEventId!==null)fail();}
  else if(terminal==="withdrawn"){if(!bindingId||!withdrawnEventId||abandonedEventId!==null)fail();}
  else if(!bindingId||abandonedEventId!==null||withdrawnEventId!==null)fail();
  if(canReopen!==(entry.actorRole==="approver"&&selectedRevision===documentRevision&&["unbound","abandoned","withdrawn"].includes(state)))fail();
  reopening={state,bindingId,abandonedEventId,withdrawnEventId,canReopen,history};
 }
 if(canPrepare!==(editableCase(caseState,caseVersion)||(caseState==="approved"&&reopening?.state==="authorized")))fail();
 let previous="none",revisionCount=0;
 const events=list(o.events,caseVersion,caseVersion).map((v,i)=>{
  const e=object(v);exact(e,"eventId,action,fromState,toState,fromVersion,toVersion,reason,actorName,createdAt");
  const action=one(e.action,["case_opened","review_submitted","correction_requested","approval_refused","revision_started","approval_granted"] as const);
  const transition={case_opened:["none","draft"],review_submitted:["draft","submitted"],correction_requested:["submitted","correction_requested"],approval_refused:["submitted","refused"],revision_started:[previous,"draft"],approval_granted:["submitted","approved"]}[action];
  if(e.fromVersion!==i||e.toVersion!==i+1||e.fromState!==previous||e.fromState!==transition[0]||e.toState!==transition[1]||(action==="revision_started"&&!["correction_requested","refused"].includes(previous)&&!(previous==="approved"&&reopening?.history.some(h=>h.caseVersion===i)))||(action==="case_opened"&&i!==0))fail();
  const reason=action==="correction_requested"||action==="approval_refused"?revisionReason(e.reason):e.reason===null?null:fail();
  previous=transition[1];if(action==="review_submitted")revisionCount++;
  return {eventId:id(e.eventId),action,fromState:transition[0],toState:transition[1],fromVersion:i,toVersion:i+1,reason,actorName:str(e.actorName),createdAt:stamp(e.createdAt)};
 });
 if(previous!==caseState||revisionCount!==documentRevision||new Set(events.map(e=>e.eventId)).size!==events.length||events.some((e,i)=>i>0&&Date.parse(e.createdAt)<Date.parse(events[i-1].createdAt)))fail();
 if(reopening?.history.some(h=>{const approval=events[h.caseVersion-1],start=events[h.caseVersion];return !approval||approval.action!=="approval_granted"||approval.actorName!==h.actorName||Date.parse(h.createdAt)<Date.parse(approval.createdAt)||(h.revision<documentRevision&&(!start||start.action!=="revision_started"||start.fromState!=="approved"||Date.parse(start.createdAt)<Date.parse(h.createdAt)));}))fail();
 let identity:PedIdentity|null=null,attendance:PedAttendance|null=null,council:PedCouncil|null=null,subjects:PedSubject[]=[];
 if(canPrepare){const envelope=object(o.identity);sameTuple(envelope,entry);if(envelope.previewOnly!==true||envelope.rule!=="OBSERVED_SESSIONS_V1")fail();identity=parseIdentity(envelope.identity,entry.actorRole);attendance=parseAttendance(envelope.attendance);council=parseCouncil(o.council,entry);subjects=list(o.subjects,1,2).map(v=>parseSubject(v,entry.actorRole));if(new Set(subjects.map(s=>s.subjectId)).size!==subjects.length||requiresAttendanceAck!==(liveState==="ready"&&attendance.state==="no_sessions"))fail();}
 else if(o.identity!==null||o.council!==null||list(o.subjects,0,0).length!==0)fail();
 return {...(reopening?{reopening}:{}),schoolId:entry.schoolId,scopeId:entry.scopeId,caseId,actorRole:entry.actorRole,caseState,caseVersion,documentRevision,selectedRevision,submittedDigest,selectedDigest,frozenPreview,liveState,liveDigest,livePreview,sourceMatches,canPrepare,canDecide,canApprove,canResubmit,requiresAttendanceAck,identity,attendance,subjects,council,events,revisions,specimenOnly:true};
}
export function attachPedRevision(d:PedDetail,r:PedRevision):PedDetail{
 if(d.schoolId!==r.schoolId||d.scopeId!==r.scopeId||d.caseId!==r.caseId||d.actorRole!==r.actorRole||d.caseState!==r.caseState||d.caseVersion!==r.caseVersion||d.submittedDigest!==r.submittedDigest||d.liveDigest!==r.liveDigest||d.packageState!==r.liveState||d.sourceMatches!==r.sourceMatches||d.requiresAttendanceAck!==r.requiresAttendanceAck||r.selectedRevision!==r.documentRevision||JSON.stringify(d.preview)!==JSON.stringify(r.frozenPreview))fail();
 if(r.canPrepare&&(JSON.stringify(d.identity)!==JSON.stringify(r.identity)||JSON.stringify(d.attendance)!==JSON.stringify(r.attendance)||JSON.stringify(d.subjects)!==JSON.stringify(r.subjects)||JSON.stringify(d.council)!==JSON.stringify(r.council)))fail();
 if((r.canResubmit||r.canApprove)&&!d.policyReady)fail();
 return {...d,revision:r};
}
