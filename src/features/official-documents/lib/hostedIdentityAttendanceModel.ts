import {isRecord,isUuid,validDraftScope,type DraftScope} from "./pedagogicalBulletinDraftModel.ts";
type Identity={fullName:string|null;schoolName:string;className:string;schoolYearName:string;periodName:string;declaredGender:string|null;photoState:"not_provided"|"verification_required";internalEnrollmentNumber:string|null;nationalMatricule:null;birthDate:null;birthPlace:null;repeatingStatus:null};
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
 if(!exact(i,["fullName","schoolName","className","schoolYearName","periodName","declaredGender","photoState","internalEnrollmentNumber","nationalMatricule","birthDate","birthPlace","repeatingStatus"])
 ||!["schoolName","className","schoolYearName","periodName"].every(k=>nonempty(i[k]))
 ||!["fullName","declaredGender","internalEnrollmentNumber"].every(k=>nullableText(i[k]))
 ||!["not_provided","verification_required"].includes(String(i.photoState))
 ||!["nationalMatricule","birthDate","birthPlace","repeatingStatus"].every(k=>i[k]===null))return false;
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
