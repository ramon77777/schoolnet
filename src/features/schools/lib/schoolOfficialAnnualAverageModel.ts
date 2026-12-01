export type AnnualScope={schoolId:string;schoolYearId:string;classId:string};
export type AnnualPeriod={code:"T1"|"T2"|"T3";weight:1|2;periodId:string|null;locked:boolean|null;state:"missing"|"not_configured"|"preview"};
export type AnnualStudent={studentId:string;studentName:string;t1:number|null;t2:number|null;t3:number|null;averageOn20:number|null;state:"ready"|"incomplete"|"transfer_review"};
export type AnnualPreview=AnnualScope&{previewOnly:true;formula:"CI_SECONDARY_TRIMESTER_1_2_2";state:"preview"|"unsupported_level"|"unsupported_schedule";periods:AnnualPeriod[];students:AnnualStudent[]};
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export const isAnnualId=(v:unknown):v is string=>typeof v==="string"&&uuid.test(v);
const object=(v:unknown):v is Record<string,unknown>=>v!==null&&typeof v==="object"&&!Array.isArray(v);
const exact=(v:Record<string,unknown>,keys:string[])=>Object.keys(v).length===keys.length&&keys.every(k=>Object.prototype.hasOwnProperty.call(v,k));
const score=(v:unknown):v is number=>typeof v==="number"&&Number.isFinite(v)&&v>=0&&v<=20;
const nullableScore=(v:unknown):v is number|null=>v===null||score(v);

export function isAnnualPreview(v:unknown,scope:AnnualScope):v is AnnualPreview{
 if(!object(v)||!exact(v,["schoolId","schoolYearId","classId","previewOnly","formula","state","periods","students"])
 ||!Object.values(scope).every(isAnnualId)||v.schoolId!==scope.schoolId||v.schoolYearId!==scope.schoolYearId||v.classId!==scope.classId
 ||v.previewOnly!==true||v.formula!=="CI_SECONDARY_TRIMESTER_1_2_2"||!Array.isArray(v.periods)||!Array.isArray(v.students))return false;
 if(v.state==="unsupported_level"||v.state==="unsupported_schedule")return v.periods.length===0&&v.students.length===0;
 if(v.state!=="preview"||v.periods.length!==3||v.students.length>250)return false;
 const termPeriods=v.periods;
 const periods=new Set<string>();
 for(let i=0;i<3;i++){
  const p=v.periods[i];
  if(!object(p)||!exact(p,["code","weight","periodId","locked","state"])||p.code!=="T"+(i+1)||p.weight!==(i===0?1:2))return false;
  if(p.state==="missing"){if(p.periodId!==null||p.locked!==null)return false;}
  else{
   if((p.state!=="preview"&&p.state!=="not_configured")||!isAnnualId(p.periodId)||typeof p.locked!=="boolean"||periods.has(p.periodId))return false;
   periods.add(p.periodId);
  }
 }
 const seen=new Set<string>();
 for(const s of v.students){
  if(!object(s)||!exact(s,["studentId","studentName","t1","t2","t3","averageOn20","state"])||!isAnnualId(s.studentId)||seen.has(s.studentId)
   ||typeof s.studentName!=="string"||!s.studentName.trim()||s.studentName.length>300||!nullableScore(s.t1)||!nullableScore(s.t2)||!nullableScore(s.t3)||!nullableScore(s.averageOn20))return false;
  seen.add(s.studentId);
  const values=[s.t1,s.t2,s.t3];
  if(values.some((n,i)=>n!==null&&termPeriods[i].state!=="preview"))return false;
  if(s.state==="ready"){if(!values.every(score)||!score(s.averageOn20))return false;}
  else if(s.state==="incomplete"){if(s.averageOn20!==null||values.every(score))return false;}
  else if(s.state==="transfer_review"){if(s.averageOn20!==null)return false;}
  else return false;
 }
 return true;
}

export function formatAnnualScore(value:number|null):string{
 return value===null?"—":value.toLocaleString("fr-FR",{minimumFractionDigits:2,maximumFractionDigits:2});
}
