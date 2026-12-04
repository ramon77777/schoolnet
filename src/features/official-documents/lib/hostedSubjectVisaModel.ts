import {isRecord,isUuid,validDraftScope,type DraftScope} from "./pedagogicalBulletinDraftModel.ts";
export type SubjectVisaState="pending"|"valid"|"stale"|"revoked";
export type SubjectSourceState="ready"|"unassigned"|"assignment_review"|"results_incomplete"|"appreciation_missing";
export type SubjectVisaRow={subjectId:string;subjectName:string;teachers:string[];state:SubjectSourceState;visaState:SubjectVisaState;visaAt:string|null;averageOn20:number|null;coefficient:number|null;appreciation:string|null;expectedDigest:string|null;lastEventId:string|null;canSign:boolean;canRevoke:boolean};
export type HostedSubjectVisas=DraftScope&{studentId:string;subjectId:string|null;previewOnly:true;subjects:SubjectVisaRow[]};
const exact=(v:Record<string,unknown>,keys:string[])=>Object.keys(v).length===keys.length&&keys.every(k=>Object.prototype.hasOwnProperty.call(v,k));
const scopeKeys=["schoolId","schoolYearId","classId","periodId"] as const;
const number=(v:unknown,min:number,max:number):v is number=>typeof v==="number"&&Number.isFinite(v)&&v>=min&&v<=max;
const digest=(v:unknown)=>typeof v==="string"&&/^[0-9a-f]{64}$/.test(v);
const text=(v:unknown,max:number):v is string=>typeof v==="string"&&v.trim().length>0&&v.length<=max;
const date=(v:unknown)=>typeof v==="string"&&Number.isFinite(Date.parse(v));
export function isHostedSubjectVisas(v:unknown,scope:DraftScope,studentId:string,subjectId:string|null):v is HostedSubjectVisas{
 if(!isRecord(v)||!validDraftScope(scope)||!isUuid(studentId)||!(subjectId===null||isUuid(subjectId))
 ||!scopeKeys.every(k=>v[k]===scope[k])||v.studentId!==studentId||v.subjectId!==subjectId||v.previewOnly!==true
 ||!exact(v,[...scopeKeys,"studentId","subjectId","previewOnly","subjects"])||!Array.isArray(v.subjects)||v.subjects.length<1||v.subjects.length>2||subjectId!==null&&v.subjects.length!==1)return false;
 const seen=new Set<string>();
 for(const r of v.subjects){
  if(!isRecord(r)||!exact(r,["subjectId","subjectName","teachers","state","visaState","visaAt","averageOn20","coefficient","appreciation","expectedDigest","lastEventId","canSign","canRevoke"])
  ||!isUuid(r.subjectId)||seen.has(r.subjectId)||subjectId!==null&&r.subjectId!==subjectId||!text(r.subjectName,500)
  ||!Array.isArray(r.teachers)||r.teachers.length>20||!r.teachers.every(t=>text(t,500))
  ||!["ready","unassigned","assignment_review","results_incomplete","appreciation_missing"].includes(String(r.state))
  ||!["pending","valid","stale","revoked"].includes(String(r.visaState))
  ||!(r.averageOn20===null||number(r.averageOn20,0,20))||!(r.coefficient===null||number(r.coefficient,0.25,20))
  ||!(r.appreciation===null||text(r.appreciation,1000))||!(r.expectedDigest===null||digest(r.expectedDigest))
  ||!(r.lastEventId===null||isUuid(r.lastEventId))||typeof r.canSign!=="boolean"||typeof r.canRevoke!=="boolean")return false;
  if(r.state==="ready"&&(r.teachers.length!==1||r.averageOn20===null||r.coefficient===null))return false;
  if(r.visaState==="valid"?r.state!=="ready"||!date(r.visaAt):r.visaAt!==null)return false;
  if(subjectId===null&&(r.appreciation!==null||r.expectedDigest!==null||r.lastEventId!==null||r.canSign||r.canRevoke))return false;
  if(r.canSign&&(r.state!=="ready"||r.visaState==="valid"||!digest(r.expectedDigest)||!text(r.appreciation,1000)))return false;
  if(r.canRevoke&&(r.visaState!=="valid"||!digest(r.expectedDigest)||!isUuid(r.lastEventId)||!text(r.appreciation,1000)))return false;
  if(r.canSign&&r.canRevoke)return false;
  seen.add(r.subjectId);
 }
 return true;
}
export const subjectVisaLabels:Record<SubjectVisaState,string>={pending:"À viser",valid:"Visa enregistré",stale:"Visa à renouveler",revoked:"Visa retiré"};
export const subjectSourceLabels:Record<SubjectSourceState,string>={ready:"Données prêtes",unassigned:"Enseignant non affecté",assignment_review:"Affectation à vérifier",results_incomplete:"Résultats incomplets",appreciation_missing:"Appréciation à enregistrer"};
