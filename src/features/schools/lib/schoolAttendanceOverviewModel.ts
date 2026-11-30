// S4-D.1 — Compteurs de présences par classe, sans données nominatives.
// Les statuts comptés sont ceux des seules séances clôturées.
export type SchoolAttendanceClassSummary = {
  classId: string; className: string; schoolYearId: string | null;
  closedSessions: number; unfinishedSessions: number; cancelledSessions: number;
  presentMarks: number; absentMarks: number; lateMarks: number;
  lastClosedOn: string | null;
};
export type SchoolAttendanceOverview = {
  schoolId: string; classes: SchoolAttendanceClassSummary[];
};
const classFields = ["classId","className","schoolYearId","closedSessions",
  "unfinishedSessions","cancelledSessions","presentMarks","absentMarks",
  "lateMarks","lastClosedOn"];
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const record=(v:unknown):v is Record<string,unknown> =>
  v!==null&&typeof v==="object"&&!Array.isArray(v);
const natural=(v:unknown):v is number =>
  typeof v==="number"&&Number.isSafeInteger(v)&&v>=0;

export function isSchoolAttendanceOverview(
 value:unknown, schoolId:string,
):value is SchoolAttendanceOverview {
 if(!record(value)||!uuid.test(schoolId)||Object.keys(value).length!==2||
   value.schoolId!==schoolId||!Array.isArray(value.classes)||
   value.classes.length>1000)return false;
 const seen=new Set<string>();
 for(const row of value.classes){
   if(!record(row)||Object.keys(row).length!==classFields.length||
    !classFields.every(k=>Object.prototype.hasOwnProperty.call(row,k))||
    typeof row.classId!=="string"||!uuid.test(row.classId)||seen.has(row.classId)||
    typeof row.className!=="string"||row.className.trim().length===0||
    row.className.length>150||
    (row.schoolYearId!==null&&(typeof row.schoolYearId!=="string"||!uuid.test(row.schoolYearId)))||
    (row.lastClosedOn!==null&&(typeof row.lastClosedOn!=="string"||
      !/^\d{4}-\d{2}-\d{2}$/.test(row.lastClosedOn)))||
    !natural(row.closedSessions)||!natural(row.unfinishedSessions)||
    !natural(row.cancelledSessions)||!natural(row.presentMarks)||
    !natural(row.absentMarks)||!natural(row.lateMarks))return false;
   if(row.closedSessions===0&&(row.presentMarks!==0||
     row.absentMarks!==0||row.lateMarks!==0||row.lastClosedOn!==null))return false;
   seen.add(row.classId);
 }
 return true;
}

export function schoolAttendanceTotals(value:SchoolAttendanceOverview){
 return value.classes.reduce((sum,c)=>({
  closedSessions:sum.closedSessions+c.closedSessions,
  unfinishedSessions:sum.unfinishedSessions+c.unfinishedSessions,
  cancelledSessions:sum.cancelledSessions+c.cancelledSessions,
  presentMarks:sum.presentMarks+c.presentMarks,
  absentMarks:sum.absentMarks+c.absentMarks,
  lateMarks:sum.lateMarks+c.lateMarks,
 }),{closedSessions:0,unfinishedSessions:0,cancelledSessions:0,
  presentMarks:0,absentMarks:0,lateMarks:0});
}
