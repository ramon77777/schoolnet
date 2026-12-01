import {isUuid,isRecord,isCoordinationPreview,validDraftScope,type CoordinationPreview,type DraftScope} from "./pedagogicalBulletinDraftModel.ts";
export type PedagogicalState="submitted"|"correction_requested"|"refused"|"approved"|"authorized_for_publication"|"published"|"withdrawn";
export type PedagogicalDecision="approval_granted"|"approval_refused"|"correction_requested";
export type PedagogicalEvent={action:string;version:number;reason:string|null;createdAt:string;authorName:string};
export type PedagogicalCase={caseId:string;state:PedagogicalState;version:number;documentRevision:number;snapshot:Omit<CoordinationPreview,"canEditGeneral">;history:PedagogicalEvent[]};
export type PedagogicalCaseRead=DraftScope&{studentId:string;canSubmit:boolean;canDecide:boolean;case:PedagogicalCase|null};
export type PedagogicalTransition={caseId:string;state:PedagogicalState;version:number;replayed:boolean};
const states=["submitted","correction_requested","refused","approved","authorized_for_publication","published","withdrawn"];
const actions=["case_opened","review_submitted","correction_requested","approval_refused","approval_granted","revision_started","publication_authorized","publication_executed","publication_revoked"];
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

export type VisaControls={caseId:string;version:number;documentRevision:number;state:PedagogicalState;canAuthorize:boolean;sourceReady:boolean;pdf:{sha256:string;bytes:number;preparedAt:string}|null};
export function isVisaControls(v:unknown,row:PedagogicalCase):v is VisaControls{
 if(!isRecord(v)||!exact(v,["caseId","version","documentRevision","state","canAuthorize","sourceReady","pdf"])
 ||v.caseId!==row.caseId||v.version!==row.version||v.documentRevision!==row.documentRevision||v.state!==row.state
 ||typeof v.canAuthorize!=="boolean"||typeof v.sourceReady!=="boolean")return false;
 if(v.canAuthorize&&(!v.sourceReady||v.state!=="approved"||v.pdf===null))return false;
 if(v.sourceReady&&(v.state!=="approved"||v.pdf===null))return false;
 return v.pdf===null||isRecord(v.pdf)&&exact(v.pdf,["sha256","bytes","preparedAt"])
 &&typeof v.pdf.sha256==="string"&&/^[0-9a-f]{64}$/.test(v.pdf.sha256)&&integer(v.pdf.bytes,500,1048576)
 &&typeof v.pdf.preparedAt==="string"&&Number.isFinite(Date.parse(v.pdf.preparedAt));
}

export type EmissionControls={caseId:string;version:number;documentRevision:number;state:PedagogicalState;pdf:VisaControls["pdf"];canPrepare:boolean;canPreview:boolean;canPublish:boolean;canWithdraw:boolean;publishedAt:string|null;withdrawnAt:string|null};
export function isEmissionControls(v:unknown,row:PedagogicalCase):v is EmissionControls{
 if(!isRecord(v)||!exact(v,["caseId","version","documentRevision","state","pdf","canPrepare","canPreview","canPublish","canWithdraw","publishedAt","withdrawnAt"])
 ||v.caseId!==row.caseId||v.version!==row.version||v.documentRevision!==row.documentRevision||v.state!==row.state
 ||![v.canPrepare,v.canPreview,v.canPublish,v.canWithdraw].every(b=>typeof b==="boolean"))return false;
 if(v.canPrepare&&(v.state!=="approved"||v.pdf!==null)||v.canPublish&&(v.state!=="authorized_for_publication"||v.pdf===null)
 ||v.canPreview&&(!["approved","authorized_for_publication","published"].includes(String(v.state))||v.pdf===null)
 ||v.canWithdraw&&v.state!=="published")return false;
 const date=(s:unknown)=>s===null||typeof s==="string"&&Number.isFinite(Date.parse(s));
 if(!date(v.publishedAt)||!date(v.withdrawnAt)||(["published","withdrawn"].includes(String(v.state))!==(v.publishedAt!==null))
 ||((v.state==="withdrawn")!==(v.withdrawnAt!==null)))return false;
 return isVisaControls({caseId:v.caseId,version:v.version,documentRevision:v.documentRevision,state:v.state,pdf:v.pdf,canAuthorize:false,sourceReady:false},row);
}
