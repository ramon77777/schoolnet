import {isRecord,isUuid,validDraftScope,type DraftScope} from "./pedagogicalBulletinDraftModel.ts";
export type IdentityForm={officialName:string;nationalMatricule:string|null;birthDate:string|null;birthPlace:string|null;schoolGender:"female"|"male"|null;repeatingStatus:"yes"|"no"|null;sourceReference:string;correctionReason:string|null};
export type PhotoAction="keep"|"replace"|"remove";
type Identity={fullName:string|null;schoolName:string;className:string;schoolYearName:string;periodName:string;declaredGender:string|null;photoState:"not_provided"|"verification_required"|"recorded";photoSha256:string|null;internalEnrollmentNumber:string|null;nationalMatricule:string|null;birthDate:string|null;birthPlace:string|null;repeatingStatus:"yes"|"no"|null;officialName:string|null;schoolGender:"female"|"male"|null;recordId:string|null;recordVersion:number;recordedAt:string|null;sourceReference:string|null;canEdit:boolean};
type Attendance={state:"no_sessions"|"partial"|"observed";closedSessions:number;unfinishedSessions:number;cancelledSessions:number;observedSessions:number;unusableClosedSessions:number;unlinkedSessions:number;overlap:boolean;present:number|null;justifiedAbsences:number|null;unjustifiedAbsences:number|null;pendingAbsences:number|null;late:number|null;pendingLateJustifications:number|null;justifiedMinutes:number|null;unjustifiedMinutes:number|null;pendingMinutes:number|null;lateMinutes:number|null};
export type HostedIdentityAttendance=DraftScope&{studentId:string;previewOnly:true;rule:"OBSERVED_SESSIONS_V1";asOf:string;identity:Identity;attendance:Attendance};
const exact=(v:Record<string,unknown>,keys:readonly string[])=>Object.keys(v).length===keys.length&&keys.every(k=>Object.prototype.hasOwnProperty.call(v,k));
const num=(v:unknown):v is number=>typeof v==="number"&&Number.isSafeInteger(v)&&v>=0;
const nonempty=(v:unknown):v is string=>typeof v==="string"&&v.trim().length>0;
const nullableText=(v:unknown)=>v===null||nonempty(v);
const scopeKeys=["schoolId","schoolYearId","classId","periodId"] as const;
const counts=["closedSessions","unfinishedSessions","cancelledSessions","observedSessions","unusableClosedSessions","unlinkedSessions"] as const;
const marks=["present","justifiedAbsences","unjustifiedAbsences","pendingAbsences","late","pendingLateJustifications"] as const;
const minutes=["justifiedMinutes","unjustifiedMinutes","pendingMinutes","lateMinutes"] as const;
export function isHostedIdentityAttendance(v:unknown,scope:DraftScope,studentId:string):v is HostedIdentityAttendance{
 if(!isRecord(v)||!validDraftScope(scope)||!isUuid(studentId)||!scopeKeys.every(k=>v[k]===scope[k])||v.studentId!==studentId||v.previewOnly!==true||v.rule!=="OBSERVED_SESSIONS_V1"
 ||!exact(v,[...scopeKeys,"studentId","previewOnly","rule","asOf","identity","attendance"])||typeof v.asOf!=="string"||!/^\d{4}-\d{2}-\d{2}$/.test(v.asOf)||!isRecord(v.identity)||!isRecord(v.attendance))return false;
 const i=v.identity,a=v.attendance;
 if(!exact(i,["fullName","schoolName","className","schoolYearName","periodName","declaredGender","photoState","photoSha256","internalEnrollmentNumber","nationalMatricule","birthDate","birthPlace","repeatingStatus","officialName","schoolGender","recordId","recordVersion","recordedAt","sourceReference","canEdit"])
 ||!["schoolName","className","schoolYearName","periodName"].every(k=>nonempty(i[k]))
 ||!["fullName","declaredGender","internalEnrollmentNumber","nationalMatricule","birthPlace","officialName","sourceReference"].every(k=>nullableText(i[k]))
 ||!["not_provided","verification_required","recorded"].includes(String(i.photoState))
 ||(i.photoState==="recorded"?typeof i.photoSha256!=="string"||!/^[a-f0-9]{64}$/.test(i.photoSha256):i.photoSha256!==null)
 ||!num(i.recordVersion)||i.recordVersion>100||typeof i.canEdit!=="boolean"||i.recordVersion===100&&i.canEdit
 ||(i.birthDate!==null&&!validDate(i.birthDate))||![null,"female","male"].includes(i.schoolGender as string|null)||![null,"yes","no"].includes(i.repeatingStatus as string|null))return false;
 if(i.recordVersion===0){
  if(["recordId","recordedAt","officialName","sourceReference","nationalMatricule","birthDate","birthPlace","schoolGender","repeatingStatus","photoSha256"].some(k=>i[k]!==null)||i.photoState==="recorded")return false;
 }else if(!isUuid(i.recordId)||typeof i.recordedAt!=="string"||!Number.isFinite(Date.parse(i.recordedAt))||!nonempty(i.officialName)
 ||(i.canEdit?!nonempty(i.sourceReference):i.sourceReference!==null&&i.recordVersion!==100))return false;
 if(!exact(a,["state",...counts,"overlap",...marks,...minutes])||!["no_sessions","partial","observed"].includes(String(a.state))||!counts.every(k=>num(a[k]))||typeof a.overlap!=="boolean")return false;
 const closed=Number(a.closedSessions),observed=Number(a.observedSessions),unfinished=Number(a.unfinishedSessions),unlinked=Number(a.unlinkedSessions);
 if(observed>closed||Number(a.unusableClosedSessions)!==closed-observed||unlinked>closed+unfinished)return false;
 if(observed===0){if(!marks.every(k=>a[k]===null)||!minutes.every(k=>a[k]===null)||a.overlap)return false;}
 else{
  if(!marks.every(k=>num(a[k]))||Number(a.present)+Number(a.justifiedAbsences)+Number(a.unjustifiedAbsences)+Number(a.pendingAbsences)+Number(a.late)!==observed||Number(a.pendingLateJustifications)>Number(a.late))return false;
  if(a.overlap? !minutes.every(k=>a[k]===null):!minutes.every(k=>num(a[k])))return false;
 }
 if(closed+unfinished===0)return a.state==="no_sessions";
 const partial=observed!==closed||unfinished>0||unlinked>0||Number(a.pendingAbsences)+Number(a.pendingLateJustifications)>0||a.overlap;
 return a.state===(partial?"partial":"observed");
}

function validDate(v:unknown):v is string{
 if(typeof v!=="string"||!/^\d{4}-\d{2}-\d{2}$/.test(v)||v<"1900-01-01")return false;
 const date=new Date(v+"T00:00:00Z");
 return Number.isFinite(date.getTime())&&date.toISOString().slice(0,10)===v;
}
function bounded(v:unknown,min:number,max:number):v is string{return typeof v==="string"&&v.trim()===v&&v.length>=min&&v.length<=max&&Array.from(v).every(c=>{const n=c.charCodeAt(0);return n>=32&&n!==127;})}
export function isIdentityForm(v:unknown,editing:boolean):v is IdentityForm{
 if(!isRecord(v)||!exact(v,["officialName","nationalMatricule","birthDate","birthPlace","schoolGender","repeatingStatus","sourceReference","correctionReason"]))return false;
 return bounded(v.officialName,1,150)&&bounded(v.sourceReference,3,120)
 &&(v.nationalMatricule===null||bounded(v.nationalMatricule,1,64))&&(v.birthPlace===null||bounded(v.birthPlace,1,150))
 &&(v.birthDate===null||validDate(v.birthDate))&&[null,"female","male"].includes(v.schoolGender as string|null)&&[null,"yes","no"].includes(v.repeatingStatus as string|null)
 &&(editing?bounded(v.correctionReason,5,500):v.correctionReason===null);
}
