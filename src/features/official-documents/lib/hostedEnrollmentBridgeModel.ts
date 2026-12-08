import {isRecord,isUuid,validDraftScope,type DraftScope} from "./pedagogicalBulletinDraftModel.ts";
export const admissionTypes=["new","continuing","transfer","reentry"] as const;
export type AdmissionType=typeof admissionTypes[number];
export const admissionLabels:Record<AdmissionType,string>={new:"Nouvelle inscription",continuing:"Réinscription",transfer:"Transfert",reentry:"Réintégration"};
export type EnrollmentRead=DraftScope&{studentId:string;state:"registered"|"conflict"|"blocked"|"missing";blocker:"year_alignment_required"|"rollover_not_installed"|"existing_enrollment_conflict"|"identity_required"|null;enrollmentNumber:string|null;yearStart:string;yearEnd:string;today:string;enrolledOn:string|null;admissionType:AdmissionType|null;canCreate:boolean};
const date=(v:unknown):v is string=>typeof v==="string"&&/^\d{4}-\d{2}-\d{2}$/.test(v)&&Number.isFinite(Date.parse(v+"T00:00:00Z"))&&new Date(v+"T00:00:00Z").toISOString().slice(0,10)===v;
export const isAdmission=(v:unknown):v is AdmissionType=>typeof v==="string"&&(admissionTypes as readonly string[]).includes(v);
export function isEnrollmentRead(v:unknown,s:DraftScope,studentId:string):v is EnrollmentRead{
 if(!isRecord(v)||!validDraftScope(s)||!isUuid(studentId)||v.studentId!==studentId||v.schoolId!==s.schoolId||v.schoolYearId!==s.schoolYearId||v.classId!==s.classId||v.periodId!==s.periodId||!["registered","conflict","blocked","missing"].includes(String(v.state))||!date(v.yearStart)||!date(v.yearEnd)||v.yearStart>v.yearEnd||!date(v.today)||typeof v.canCreate!=="boolean")return false;
 if(v.blocker!==null&&!["year_alignment_required","rollover_not_installed","existing_enrollment_conflict","identity_required"].includes(String(v.blocker)))return false;
 if(v.state==="registered")return typeof v.enrollmentNumber==="string"&&v.enrollmentNumber.trim().length>0&&v.enrollmentNumber.length<=120&&date(v.enrolledOn)&&isAdmission(v.admissionType)&&!v.canCreate&&[null,"year_alignment_required","rollover_not_installed"].includes(v.blocker as string|null);
 if(v.enrollmentNumber!==null||v.enrolledOn!==null||v.admissionType!==null)return false;
 if(v.state==="missing")return v.blocker===null&&v.canCreate&&v.today>=v.yearStart&&v.today<=v.yearEnd;
 return !v.canCreate&&v.blocker!==null&&(v.state==="conflict"?v.blocker==="existing_enrollment_conflict":v.blocker!=="existing_enrollment_conflict");
}
export function validEnrollmentInput(v:EnrollmentRead,day:string,type:string){
 return v.canCreate&&v.state==="missing"&&v.blocker===null&&date(day)&&day>=v.yearStart&&day<=v.yearEnd&&day<=v.today&&isAdmission(type);
}
