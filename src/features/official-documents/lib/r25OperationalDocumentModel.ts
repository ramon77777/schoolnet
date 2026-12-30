import {isUuid,isRecord} from "./pedagogicalBulletinDraftModel.ts";
import {isDigest,matchesOperationalScope,type PedagogicalScope} from "./r25OperationalModel.ts";
export type CouncilDecision={councilDate:string;reference:string;appreciation:string;distinction:"none"|"honor_roll"|"honor_encouragement"|"honor_congratulations";workSanction:"none"|"warning"|"reprimand";attendanceSanction:"none"|"warning"|"reprimand"};
export type DocumentRead={
 scope:PedagogicalScope;dossierId:string;approvalId:string;state:"council_required"|"council_recorded"|"frozen"|"frozen_source_changed";contextDigest:string;
 identity:{officialName:string;schoolName:string;schoolYearName:string;className:string;periodName:string;internalEnrollmentNumber:string;nationalMatricule:string|null;birthDate:string|null;birthPlace:string|null;schoolGender:string|null;repeatingStatus:string|null;photoState:string;identityRegistrySource:string};
 ranking:{state:string;rank?:number|null;studentCount?:number|null;readyCount?:number|null;classAverage?:number|null};attendance:{state:"observed"|"no_sessions"|"partial";observedSessions:number;justifiedAbsences:number|null;unjustifiedAbsences:number|null;late:number|null};
 councilId:string|null;council:CouncilDecision|null;snapshotId:string|null;canPropose:boolean;canFreeze:boolean;documentKind:"OPERATIONAL_UNSIGNED";
};
const text=(x:unknown,max=500):x is string=>typeof x==="string"&&x.trim().length>0&&x.length<=max;
const nullableText=(x:unknown)=>x===null||text(x);
const one=(x:unknown,values:readonly string[])=>typeof x==="string"&&values.includes(x);
const int=(x:unknown)=>typeof x==="number"&&Number.isSafeInteger(x)&&x>=0;
const nullableInt=(x:unknown)=>x===null||int(x);
export function councilValid(d:unknown):d is CouncilDecision{
 if(!isRecord(d))return false;
 const day=d.councilDate;
 return typeof day==="string"&&/^\d{4}-\d{2}-\d{2}$/.test(day)&&Number.isFinite(Date.parse(day+"T00:00:00Z"))&&new Date(day+"T00:00:00Z").toISOString().slice(0,10)===day
 &&text(d.reference,180)&&d.reference.trim().length>=3&&text(d.appreciation,2000)
 &&one(d.distinction,["none","honor_roll","honor_encouragement","honor_congratulations"])&&one(d.workSanction,["none","warning","reprimand"])&&one(d.attendanceSanction,["none","warning","reprimand"]);
}
export function parseDocument(x:unknown,s:PedagogicalScope):DocumentRead{
 if(!isRecord(x)||!matchesOperationalScope(x.scope,s)||!isUuid(x.dossierId)||!isUuid(x.approvalId)||!isDigest(x.contextDigest)||!one(x.state,["council_required","council_recorded","frozen","frozen_source_changed"])||
 x.documentKind!=="OPERATIONAL_UNSIGNED"||typeof x.canPropose!=="boolean"||typeof x.canFreeze!=="boolean"||
 !(x.councilId===null||isUuid(x.councilId))||!(x.snapshotId===null||isUuid(x.snapshotId))||!(x.council===null||councilValid(x.council))||
 (x.councilId===null)!==(x.council===null)||((x.state==="frozen"||x.state==="frozen_source_changed")!==(x.snapshotId!==null))||
 !isRecord(x.identity)||!isRecord(x.ranking)||!isRecord(x.attendance))throw Error("R25_DOCUMENT_SCOPE");
 const i=x.identity,r=x.ranking,a=x.attendance;
 if(![i.officialName,i.schoolName,i.schoolYearName,i.className,i.periodName,i.internalEnrollmentNumber].every(v=>text(v))||
 ![i.nationalMatricule,i.birthDate,i.birthPlace,i.schoolGender,i.repeatingStatus].every(nullableText)||
 !one(i.photoState,["recorded","verification_required","not_provided"])||
 !one(i.identityRegistrySource,["administrative_record","official_enrollment_profile_to_confirm"])||
 !one(r.state,["ready","incomplete","cohort_review"])||
 (r.state==="ready"&&(!int(r.rank)||!int(r.studentCount)||r.rank===0||Number(r.rank)>Number(r.studentCount)||r.readyCount!==r.studentCount||typeof r.classAverage!=="number"||r.classAverage<0||r.classAverage>20))||
 !one(a.state,["observed","no_sessions","partial"])||!int(a.observedSessions)||![a.justifiedAbsences,a.unjustifiedAbsences,a.late].every(nullableInt)||
 (a.state==="no_sessions"&&(a.observedSessions!==0||a.justifiedAbsences!==null||a.unjustifiedAbsences!==null||a.late!==null)))throw Error("R25_DOCUMENT_SCOPE");
 return x as DocumentRead;
}
export function documentCommand(r:DocumentRead,role:"principal"|"admin",action:"propose_council"|"freeze",data:unknown){
 if(action==="propose_council"){if(role!=="principal"||!r.canPropose||!councilValid(data)||r.snapshotId!==null)throw Error("R25_DOCUMENT_ACTION");}
 else if(role!=="admin"||!r.canFreeze||r.state!=="council_recorded"||!isRecord(data)||data.identityConfirmed!==true||typeof data.noSessionsAcknowledged!=="boolean"||(r.attendance.state==="no_sessions"&&!data.noSessionsAcknowledged))throw Error("R25_DOCUMENT_ACTION");
 return {p_action:action,p_expected_digest:r.contextDigest,p_expected_council:r.councilId,p_data:data};
}
