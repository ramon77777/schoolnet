import {isUuid} from "./pedagogicalBulletinDraftModel.ts";
import {type SubjectVisaRow} from "./hostedSubjectVisaModel.ts";
import {isCouncilDecision,type HostedCouncilRead,type CouncilDecision,type Distinction,type Sanction} from "./hostedCouncilModel.ts";
import {AUTO_REFERENCE} from "./hostedBulletinAutomation.ts";
export const REVIEW_BATCH_LIMIT=25;
export type ReviewKind="visa"|"council-propose"|"council-confirm";
export type ReviewProof={kind:"visa";row:SubjectVisaRow}|{kind:"council";view:HostedCouncilRead;average:number|null};
export type DecisionInput={appreciation:string;distinction:Distinction|"";workSanction:Sanction|"";attendanceSanction:Sanction|""};
export type ReviewRow={studentId:string;studentName:string;proof:ReviewProof|null;form:DecisionInput;selected:boolean;outcome:"review"|"saved"|"changed"|"unconfirmed"};
export function emptyDecision():DecisionInput{return {appreciation:"",distinction:"",workSanction:"",attendanceSanction:""};}
export function proposedDecision(form:DecisionInput,day:string):CouncilDecision|null{
 const value={...form,appreciation:form.appreciation.trim(),councilDate:day,reference:AUTO_REFERENCE};
 return isCouncilDecision(value)?value:null;
}
export function canReview(row:ReviewRow,kind:ReviewKind,day:string){
 if(!isUuid(row.studentId)||row.outcome!=="review"||!row.proof)return false;
 const p=row.proof;
 if(kind==="visa")return p.kind==="visa"&&p.row.canSign&&p.row.state==="ready"&&p.row.visaState!=="valid"&&!!p.row.expectedDigest&&!!p.row.appreciation;
 if(p.kind!=="council"||!p.view.expectedDigest||p.view.sourceState!=="ready")return false;
 if(kind==="council-confirm")return p.view.canConfirm&&p.view.state==="proposed"&&!!p.view.decision;
 return p.view.canPropose&&!!proposedDecision(row.form,day);
}
export function reviewPlan(rows:ReviewRow[],kind:ReviewKind,day:string){
 const selected=rows.filter(r=>r.selected);
 if(!selected.length||selected.length>REVIEW_BATCH_LIMIT||new Set(selected.map(r=>r.studentId)).size!==selected.length||selected.some(r=>!canReview(r,kind,day)))return [];
 return selected;
}
function decisionKey(d:CouncilDecision|null){return d&&[d.councilDate,d.reference,d.appreciation,d.distinction,d.workSanction,d.attendanceSanction];}
export function sameReviewProof(old:ReviewProof|null,fresh:ReviewProof|null,kind:ReviewKind){
 if(!old||!fresh||old.kind!==fresh.kind)return false;
 if(old.kind==="visa"&&fresh.kind==="visa"){
  const a=old.row,b=fresh.row;
  return kind==="visa"&&a.canSign&&b.canSign&&a.expectedDigest!==null&&a.expectedDigest===b.expectedDigest&&a.lastEventId===b.lastEventId&&a.subjectId===b.subjectId&&a.subjectName===b.subjectName&&a.averageOn20===b.averageOn20&&a.coefficient===b.coefficient&&a.appreciation===b.appreciation&&JSON.stringify(a.teachers)===JSON.stringify(b.teachers)&&a.visaState===b.visaState&&a.state===b.state;
 }
 if(old.kind==="council"&&fresh.kind==="council"){
  const a=old.view,b=fresh.view;
  return kind!=="visa"&&(kind==="council-propose"?a.canPropose&&b.canPropose:a.canConfirm&&b.canConfirm)&&a.expectedDigest!==null&&a.expectedDigest===b.expectedDigest&&a.eventId===b.eventId&&a.state===b.state&&a.sourceState===b.sourceState&&old.average===fresh.average&&JSON.stringify(decisionKey(a.decision))===JSON.stringify(decisionKey(b.decision));
 }
 return false;
}
export async function executeReviewedBatch(plan:ReviewRow[],kind:ReviewKind,day:string,io:{
 stopped:()=>boolean;read:(row:ReviewRow)=>Promise<ReviewProof|null>;
 write:(row:ReviewRow,proof:ReviewProof,decision:CouncilDecision|null)=>Promise<void>;
 result:(row:ReviewRow,outcome:"saved"|"changed"|"unconfirmed")=>void;
}){
 // Revalidate the complete plan; an invalid selected item is not silently dropped.
 if(reviewPlan(plan,kind,day).length!==plan.length||!plan.length)throw Error("Invalid review plan");
 let saved=0,changed=0,unconfirmed=0;
 for(const row of plan){
  if(io.stopped())break;
  try{
   const fresh=await io.read(row);
   if(io.stopped())break;
   if(!fresh||!sameReviewProof(row.proof,fresh,kind)){changed++;io.result(row,"changed");continue;}
   // Never sign a newer source than the one shown and selected. Existing RPCs
   // also compare the exact event/digest in their own transaction.
   await io.write(row,fresh,kind==="council-propose"?proposedDecision(row.form,day):null);
   saved++;io.result(row,"saved");
  }catch{unconfirmed++;io.result(row,"unconfirmed");}
 }
 return {saved,changed,unconfirmed,remaining:plan.length-saved-changed-unconfirmed};
}
