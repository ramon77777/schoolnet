import {isUuid,type StudentRef,type CoordinationPreview} from "./pedagogicalBulletinDraftModel.ts";
import {type PedagogicalCaseRead} from "./pedagogicalBulletinLabModel.ts";
import {type ProfessionalReadiness} from "./hostedProfessionalModel.ts";
import {type HostedPdfControls} from "./hostedBulletinPdfModel.ts";
import {type HostedIdentityAttendance} from "./hostedIdentityAttendanceModel.ts";
import {type HostedBulletinRanking} from "./hostedBulletinRankingModel.ts";
import {type HostedCouncilRead} from "./hostedCouncilModel.ts";
import {type HostedSubjectVisas} from "./hostedSubjectVisaModel.ts";
export const PRODUCTION_PAGE_SIZE=10;
export type ProductionAction="submit"|"approve"|"prepare"|"visa";
export type LiveReview={pedagogy:CoordinationPreview;identityAttendance:HostedIdentityAttendance;ranking:HostedBulletinRanking;council:HostedCouncilRead;visas:HostedSubjectVisas};
export type ProductionProof={caseRead:PedagogicalCaseRead;professional:ProfessionalReadiness;pdf:HostedPdfControls|null;live:LiveReview|null};
export type ProductionRow=StudentRef&{proof:ProductionProof|null;selected:boolean;reviewed:boolean;ackUnknown:boolean;previewSha:string|null;outcome:"review"|"saved"|"changed"|"unconfirmed"};
// Stable comparison is deliberately stricter than comparing the average or status.
export function stableProofKey(value:unknown):string{
 if(Array.isArray(value))return "["+value.map(stableProofKey).join(",")+"]";
 if(value&&typeof value==="object"){const r=value as Record<string,unknown>;return "{"+Object.keys(r).sort().map(k=>JSON.stringify(k)+":"+stableProofKey(r[k])).join(",")+"}";}
 return JSON.stringify(value)??"null";
}
export function sameProductionProof(a:ProductionProof|null,b:ProductionProof|null){return !!a&&!!b&&stableProofKey(a)===stableProofKey(b);}
export function productionEligible(row:ProductionRow,action:ProductionAction){
 const p=row.proof,c=p?.caseRead.case,pr=p?.professional;
 if(!p||!c||!pr||!isUuid(row.studentId)||p.caseRead.studentId!==row.studentId||pr.studentId!==row.studentId||row.outcome!=="review"||pr.caseId!==c.caseId||pr.version!==c.version||pr.documentRevision!==c.documentRevision||pr.caseState!==c.state||pr.state!=="ready"||!pr.digest)return false;
 if(action==="submit"){
  const l=p.live;
  return p.caseRead.canSubmit&&pr.canSubmit&&(c.state==="correction_requested"||c.state==="refused")&&!!l&&l.pedagogy.state==="ready"&&l.pedagogy.expectedSubjects>0&&l.pedagogy.readySubjects===l.pedagogy.expectedSubjects&&l.pedagogy.comments.some(v=>v.subjectId===null)&&l.pedagogy.subjects.every(s=>l.pedagogy.comments.some(v=>v.subjectId===s.subjectId))&&l.ranking.state==="ready"&&l.council.state==="confirmed"&&l.visas.subjects.length===l.pedagogy.subjects.length&&l.visas.subjects.every(s=>s.visaState==="valid")&&!!l.identityAttendance.identity.recordId&&l.identityAttendance.attendance.state===pr.attendanceState&&row.reviewed&&(pr.attendanceState!=="no_sessions"||row.ackUnknown);
 }
 if(!p.caseRead.canDecide||c.documentRevision<2||!pr.frozenProfessional||!pr.frozenDetails||pr.digest!==pr.frozenDigest)return false;
 if(action==="approve")return c.state==="submitted"&&row.reviewed&&(pr.attendanceState!=="no_sessions"||row.ackUnknown);
 const pdf=p.pdf;
 if(c.state!=="approved"||!pdf||pdf.caseId!==c.caseId||pdf.version!==c.version||pdf.documentRevision!==c.documentRevision||!pdf.sourceReady)return false;
 if(action==="prepare")return pdf.canPrepare&&pdf.pdf===null;
 return action==="visa"&&pdf.canVisa&&pdf.canPreview&&!!pdf.pdf&&pdf.pdf.objectValid&&row.reviewed&&row.previewSha===pdf.pdf.sha256;
}
export function productionPlan(rows:ProductionRow[],action:ProductionAction){
 const selected=rows.filter(r=>r.selected);
 return selected.length>0&&selected.length<=PRODUCTION_PAGE_SIZE&&new Set(selected.map(r=>r.studentId)).size===selected.length&&selected.every(r=>productionEligible(r,action))?selected:[];
}
export async function executeProductionBatch(rows:ProductionRow[],action:ProductionAction,io:{
 stopped:()=>boolean;read:(row:ProductionRow)=>Promise<ProductionProof|null>;
 write:(row:ProductionRow,proof:ProductionProof)=>Promise<void>;
 result:(row:ProductionRow,outcome:"saved"|"changed"|"unconfirmed")=>void;
}){
 if(!rows.length||productionPlan(rows,action).length!==rows.length)throw Error("Invalid selection");
 let saved=0,changed=0,unconfirmed=0;
 for(const row of rows){
  if(io.stopped())break;
  try{
   const proof=await io.read(row);
   if(io.stopped())break;
   if(!proof||!sameProductionProof(row.proof,proof)||!productionEligible({...row,proof},action)){changed++;io.result(row,"changed");continue;}
   await io.write(row,proof);saved++;io.result(row,"saved");
  }catch{unconfirmed++;io.result(row,"unconfirmed");}
 }
 return {saved,changed,unconfirmed,remaining:rows.length-saved-changed-unconfirmed};
}
