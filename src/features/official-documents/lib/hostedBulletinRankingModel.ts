import {isRecord,isUuid,validDraftScope,type DraftScope} from "./pedagogicalBulletinDraftModel.ts";
type SubjectRank={subjectId:string;rank:number;tied:boolean};
type RankingScope=DraftScope&{studentId:string;previewOnly:true;rule:"COMPETITION_ROUNDED_2_V1";studentCount:number};
type ReadyRank=RankingScope&{state:"ready";readyCount:number;rank:number;tied:boolean;classAverage:number;classMin:number;classMax:number;subjects:SubjectRank[]};
type BlockedRank=RankingScope&{state:"incomplete"|"cohort_review"|"not_configured";readyCount:number|null;rank:null;tied:null;classAverage:null;classMin:null;classMax:null;subjects:[]};
export type HostedBulletinRanking=ReadyRank|BlockedRank;
const exact=(v:Record<string,unknown>,keys:string[])=>Object.keys(v).length===keys.length&&keys.every(k=>Object.prototype.hasOwnProperty.call(v,k));
const integer=(v:unknown,min:number,max:number):v is number=>typeof v==="number"&&Number.isSafeInteger(v)&&v>=min&&v<=max;
const score=(v:unknown):v is number=>typeof v==="number"&&Number.isFinite(v)&&v>=0&&v<=20;
const scopeKeys=["schoolId","schoolYearId","classId","periodId"] as const;
export function isHostedBulletinRanking(v:unknown,scope:DraftScope,studentId:string,expectedSubjectIds:readonly string[]):v is HostedBulletinRanking{
 if(!isRecord(v)||!validDraftScope(scope)||!isUuid(studentId)||!scopeKeys.every(k=>v[k]===scope[k])||v.studentId!==studentId
 ||!exact(v,[...scopeKeys,"studentId","previewOnly","rule","state","studentCount","readyCount","rank","tied","classAverage","classMin","classMax","subjects"])
 ||v.previewOnly!==true||v.rule!=="COMPETITION_ROUNDED_2_V1"||!integer(v.studentCount,0,250)||!Array.isArray(v.subjects))return false;
 const n=v.studentCount;
 if(v.state!=="ready"){
  if(!["incomplete","cohort_review","not_configured"].includes(String(v.state))||v.rank!==null||v.tied!==null||v.classAverage!==null||v.classMin!==null||v.classMax!==null||v.subjects.length!==0)return false;
  return v.state==="incomplete"?n>0&&integer(v.readyCount,0,n-1):v.readyCount===null;
 }
 if(n<1||v.readyCount!==n||!integer(v.rank,1,n)||typeof v.tied!=="boolean"||v.tied&&n===1
 ||!score(v.classAverage)||!score(v.classMin)||!score(v.classMax)||v.classMin>v.classAverage||v.classAverage>v.classMax
 ||expectedSubjectIds.length<1||expectedSubjectIds.length>60||v.subjects.length!==expectedSubjectIds.length)return false;
 const expected=new Set(expectedSubjectIds);
 if(expected.size!==expectedSubjectIds.length||!expectedSubjectIds.every(isUuid))return false;
 for(const s of v.subjects){
  if(!isRecord(s)||!exact(s,["subjectId","rank","tied"])||!isUuid(s.subjectId)||!expected.delete(s.subjectId)
  ||!integer(s.rank,1,n)||typeof s.tied!=="boolean"||s.tied&&n===1)return false;
 }
 return expected.size===0;
}
export function formatBulletinRank(rank:number,tied:boolean){
 return (rank===1?"1er":rank+"e")+(tied?" ex æquo":"");
}
