import {appreciationFromRules,defaultSuggestionRules,type SuggestionRules} from "./hostedSuggestionRulesModel.ts";
import {isUuid,type DraftText} from "./pedagogicalBulletinDraftModel.ts";
export type BatchDraftStudent={studentId:string;studentName:string;averageOn20:number|null;state:"ready"|"incomplete"|"not_configured"};
export type BatchDraftRow=BatchDraftStudent&{status:"eligible"|"existing"|"incomplete"|"unavailable"|"saved"|"changed"|"unconfirmed";body:string;selected:boolean};
export const BATCH_DRAFT_LIMIT=25;
export function makeBatchDraftRow(student:BatchDraftStudent,draft:DraftText|null,failed=false,rules:SuggestionRules|null=defaultSuggestionRules()):BatchDraftRow{
 const suggestion=student.state==="ready"?appreciationFromRules(student.averageOn20,rules):null;
 const status=failed?"unavailable":draft?"existing":student.state==="ready"&&typeof student.averageOn20==="number"&&Number.isFinite(student.averageOn20)&&student.averageOn20>=0&&student.averageOn20<=20?"eligible":"incomplete";
 return {...student,status,body:draft?.body??suggestion??"",selected:false};
}
export function canSaveBatchDraft(row:BatchDraftRow){
 return isUuid(row.studentId)&&row.status==="eligible"&&row.selected&&row.body.trim().length>0&&row.body.trim().length<=1000;
}
export function planBatchDrafts(rows:BatchDraftRow[]){
 const planned=rows.filter(r=>r.selected);
 if(planned.length===0||planned.length>BATCH_DRAFT_LIMIT||new Set(planned.map(r=>r.studentId)).size!==planned.length||planned.some(r=>!canSaveBatchDraft(r)))return [];
 return planned.map(r=>({...r,body:r.body.trim()}));
}
export function sameBatchSource(row:BatchDraftStudent,fresh:BatchDraftStudent|undefined){
 return !!fresh&&fresh.studentId===row.studentId&&fresh.studentName===row.studentName&&row.state==="ready"&&fresh.state==="ready"&&fresh.averageOn20!==null&&fresh.averageOn20===row.averageOn20;
}
