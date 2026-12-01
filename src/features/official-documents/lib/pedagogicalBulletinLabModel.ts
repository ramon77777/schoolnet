import {isUuid,isRecord,isCoordinationPreview,validDraftScope,type CoordinationPreview,type DraftScope} from "./pedagogicalBulletinDraftModel.ts";
export type PedagogicalState="submitted"|"correction_requested"|"refused"|"approved";
export type PedagogicalDecision="approval_granted"|"approval_refused"|"correction_requested";
export type PedagogicalEvent={action:string;version:number;reason:string|null;createdAt:string;authorName:string};
export type PedagogicalCase={caseId:string;state:PedagogicalState;version:number;documentRevision:number;snapshot:Omit<CoordinationPreview,"canEditGeneral">;history:PedagogicalEvent[]};
export type PedagogicalCaseRead=DraftScope&{studentId:string;canSubmit:boolean;canDecide:boolean;case:PedagogicalCase|null};
export type PedagogicalTransition={caseId:string;state:PedagogicalState;version:number;replayed:boolean};
const states=["submitted","correction_requested","refused","approved"];
const actions=["case_opened","review_submitted","correction_requested","approval_refused","approval_granted","revision_started"];
const integer=(v:unknown,lo:number,hi:number):v is number=>typeof v==="number"&&Number.isSafeInteger(v)&&v>=lo&&v<=hi;
function exact(v:Record<string,unknown>,keys:string[]){return Object.keys(v).length===keys.length&&keys.every(k=>Object.prototype.hasOwnProperty.call(v,k));}
export function isPedagogicalCaseRead(v:unknown,scope:DraftScope,student:string):v is PedagogicalCaseRead{
 if(!isRecord(v)||!validDraftScope(scope)||!isUuid(student)||!exact(v,["schoolId","schoolYearId","classId","periodId","studentId","canSubmit","canDecide","case"])
 ||v.schoolId!==scope.schoolId||v.schoolYearId!==scope.schoolYearId||v.classId!==scope.classId||v.periodId!==scope.periodId||v.studentId!==student
 ||typeof v.canSubmit!=="boolean"||typeof v.canDecide!=="boolean"||v.canSubmit&&v.canDecide)return false;
 if(v.case===null)return true;
 const c=v.case;
 if(!isRecord(c)||!exact(c,["caseId","state","version","documentRevision","snapshot","history"])||!isUuid(c.caseId)||!states.includes(String(c.state))
 ||!integer(c.version,2,200)||!integer(c.documentRevision,1,50)||!isRecord(c.snapshot)||"canEditGeneral" in c.snapshot
 ||!isCoordinationPreview({...c.snapshot,canEditGeneral:false},scope,student)||c.snapshot.state!=="ready"
 ||!Array.isArray(c.history)||c.history.length!==c.version)return false;
 return c.history.every((e,i)=>isRecord(e)&&exact(e,["action","version","reason","createdAt","authorName"])
 &&actions.includes(String(e.action))&&e.version===i+1&&(e.reason===null||typeof e.reason==="string"&&e.reason.length<=2000)
 &&typeof e.createdAt==="string"&&Number.isFinite(Date.parse(e.createdAt))
 &&typeof e.authorName==="string"&&e.authorName.trim().length>0&&e.authorName.length<=500);
}
export function isPedagogicalTransition(v:unknown):v is PedagogicalTransition{
 return isRecord(v)&&exact(v,["caseId","state","version","replayed"])&&isUuid(v.caseId)&&states.includes(String(v.state))&&integer(v.version,2,200)&&typeof v.replayed==="boolean";
}
