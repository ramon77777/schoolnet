import {isRecord,isUuid,validDraftScope,type DraftScope} from "./pedagogicalBulletinDraftModel.ts";
import {type PedagogicalCase} from "./pedagogicalBulletinLabModel.ts";
import {isHostedBulletinRanking,type HostedBulletinRanking} from "./hostedBulletinRankingModel.ts";
import {isHostedIdentityAttendance,type HostedIdentityAttendance} from "./hostedIdentityAttendanceModel.ts";
import {isCouncilDecision,type CouncilDecision} from "./hostedCouncilModel.ts";
export const PROFESSIONAL_FORMAT="SCHOOLNET_PROFESSIONAL_A4_V1" as const;
const states=["ready","dossier_incomplete","ranking_pending","subject_visas_pending","identity_pending","council_pending","attendance_review"] as const;
export type ProfessionalState=typeof states[number];
export type FrozenProfessional={format:typeof PROFESSIONAL_FORMAT;pilotOnly:true;identity:Omit<HostedIdentityAttendance["identity"],"canEdit"|"sourceReference"|"declaredGender">;ranking:Extract<HostedBulletinRanking,{state:"ready"}>;subjectVisas:{subjectId:string;teacherName:string;visaAt:string}[];council:{eventId:string;sourceDigest:string;decision:CouncilDecision};attendance:HostedIdentityAttendance["attendance"];attendancePolicy:"OBSERVED_ONLY_NOT_CERTIFIED";periodStartsOn:string;periodEndsOn:string;principalName:string};
export type ProfessionalReadiness=DraftScope&{studentId:string;caseId:string;version:number;documentRevision:number;caseState:string;state:ProfessionalState;digest:string|null;frozenProfessional:boolean;frozenDigest:string|null;attendanceState:"observed"|"no_sessions"|null;frozenDetails:FrozenProfessional|null;canSubmit:boolean};
const exact=(v:Record<string,unknown>,keys:readonly string[])=>Object.keys(v).length===keys.length&&keys.every(k=>Object.prototype.hasOwnProperty.call(v,k));
const digest=(v:unknown):v is string=>typeof v==="string"&&/^[0-9a-f]{64}$/.test(v);
const nonempty=(v:unknown):v is string=>typeof v==="string"&&v.trim().length>0;
function day(v:unknown):v is string{
 if(typeof v!=="string"||!/^\d{4}-\d{2}-\d{2}$/.test(v))return false;
 const d=new Date(v+"T00:00:00Z");return Number.isFinite(d.getTime())&&d.toISOString().slice(0,10)===v;
}
export function isProfessionalReadiness(v:unknown,scope:DraftScope,studentId:string,row:PedagogicalCase):v is ProfessionalReadiness{
 if(!isRecord(v)||!validDraftScope(scope)||!isUuid(studentId)||!isUuid(row.caseId)||!["schoolId","schoolYearId","classId","periodId"].every(k=>v[k]===scope[k as keyof DraftScope])||v.studentId!==studentId||v.caseId!==row.caseId||v.version!==row.version||v.documentRevision!==row.documentRevision||v.caseState!==row.state
 ||!exact(v,["schoolId","schoolYearId","classId","periodId","studentId","caseId","version","documentRevision","caseState","state","digest","frozenProfessional","frozenDigest","attendanceState","frozenDetails","canSubmit"])
 ||!states.includes(v.state as ProfessionalState)||typeof v.frozenProfessional!=="boolean"||typeof v.canSubmit!=="boolean"
 ||(v.state==="ready"?(!digest(v.digest)||!["observed","no_sessions"].includes(String(v.attendanceState))):v.digest!==null||v.attendanceState!==null)
 ||v.canSubmit&&(v.state!=="ready"||!["correction_requested","refused"].includes(row.state)||row.documentRevision>=50||v.digest===v.frozenDigest))return false;
 if(!v.frozenProfessional)return row.documentRevision===1&&v.frozenDigest===null&&v.frozenDetails===null;
 if(row.documentRevision<2||!digest(v.frozenDigest)||!isRecord(v.frozenDetails))return false;
 const k=v.frozenDetails;
 if(!exact(k,["format","pilotOnly","identity","ranking","subjectVisas","council","attendance","attendancePolicy","periodStartsOn","periodEndsOn","principalName"])||k.format!==PROFESSIONAL_FORMAT||k.pilotOnly!==true||k.attendancePolicy!=="OBSERVED_ONLY_NOT_CERTIFIED"||!day(k.periodStartsOn)||!day(k.periodEndsOn)||k.periodStartsOn>k.periodEndsOn||!nonempty(k.principalName)||!isRecord(k.identity)||!isRecord(k.attendance)||!Array.isArray(k.subjectVisas)||!isRecord(k.council))return false;
 const identity=k.identity;
 const expected=row.snapshot.subjects.map(s=>s.subjectId);
 if(!isHostedBulletinRanking(k.ranking,scope,studentId,expected)||k.ranking.state!=="ready")return false;
 if(!isHostedIdentityAttendance({...scope,studentId,previewOnly:true,rule:"OBSERVED_SESSIONS_V1",asOf:k.periodEndsOn,identity:{...k.identity,canEdit:false,sourceReference:null,declaredGender:null},attendance:k.attendance},scope,studentId)||!isUuid(k.identity.recordId)||!nonempty(k.identity.officialName)||!(k.attendance.state==="observed"||k.attendance.state==="no_sessions")||["canEdit","sourceReference","declaredGender"].some(key=>key in identity))return false;
 if(!exact(k.council,["eventId","sourceDigest","decision"])||!isUuid(k.council.eventId)||!digest(k.council.sourceDigest)||!isCouncilDecision(k.council.decision)||k.subjectVisas.length!==expected.length)return false;
 const seen=new Set(expected);
 return k.subjectVisas.every(x=>isRecord(x)&&exact(x,["subjectId","teacherName","visaAt"])&&isUuid(x.subjectId)&&seen.delete(x.subjectId)&&nonempty(x.teacherName)&&typeof x.visaAt==="string"&&Number.isFinite(Date.parse(x.visaAt)))&&seen.size===0;
}
export const professionalLabels:Record<ProfessionalState,string>={ready:"Sources du bulletin professionnel prêtes",dossier_incomplete:"Résultats ou appréciations incomplets",ranking_pending:"Classement à vérifier",subject_visas_pending:"Visas des matières à compléter",identity_pending:"Fiche administrative à renseigner",council_pending:"Conseil de classe à confirmer ou renouveler",attendance_review:"Assiduité partielle : résoudre les appels et justificatifs"};
