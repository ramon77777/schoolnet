import {suggestedAppreciation} from "./hostedBulletinAutomation.ts";
import {isUuid,type DraftText} from "./pedagogicalBulletinDraftModel.ts";
export type BatchDraftStudent={studentId:string;studentName:string;averageOn20:number|null;state:"ready"|"incomplete"|"not_configured"};
export type BatchDraftRow=BatchDraftStudent&{status:"eligible"|"existing"|"incomplete"|"unavailable"|"saved"|"changed"|"unconfirmed";body:string;selected:boolean};
export const BATCH_DRAFT_LIMIT=25;
export function makeBatchDraftRow(student:BatchDraftStudent,draft:DraftText|null,failed=false):BatchDraftRow{
 const suggestion=student.state==="ready"?suggestedAppreciation(student.averageOn20):null;
 const status=failed?"unavailable":draft?"existing":suggestion?"eligible":"incomplete";
 return {...student,status,body:draft?.body??suggestion??"",selected:false};
}
export function canSaveBatchDraft(row:BatchDraftRow){
 return isUuid(row.studentId)&&row.status==="eligible"&&row.selected&&row.body.trim().length>0&&row.body.trim().length<=1000;
}
export function planBatchDrafts(rows:BatchDraftRow[]){
 const planned=rows.filter(canSaveBatchDraft);
 if(planned.length===0||planned.length>BATCH_DRAFT_LIMIT||new Set(planned.map(r=>r.studentId)).size!==planned.length)return [];
 return planned.map(r=>({...r,body:r.body.trim()}));
}
export function sameBatchSource(row:BatchDraftStudent,fresh:BatchDraftStudent|undefined){
 return !!fresh&&fresh.studentId===row.studentId&&fresh.studentName===row.studentName&&row.state==="ready"&&fresh.state==="ready"&&fresh.averageOn20!==null&&fresh.averageOn20===row.averageOn20;
}
