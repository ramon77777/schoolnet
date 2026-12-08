import {isRecord,isUuid,validDraftScope,type DraftScope} from "./pedagogicalBulletinDraftModel.ts";
export const distinctions=["none","honor_roll","honor_encouragement","honor_congratulations"] as const;
export const sanctions=["none","warning","reprimand"] as const;
export type Distinction=typeof distinctions[number];
export type Sanction=typeof sanctions[number];
export type CouncilAction="proposed"|"confirmed"|"returned";
export type CouncilState="none"|CouncilAction|"stale";
export type CouncilSourceState="ready"|"dossier_incomplete"|"ranking_pending"|"subject_visas_pending";
export type CouncilDecision={councilDate:string;reference:string;appreciation:string;distinction:Distinction;workSanction:Sanction;attendanceSanction:Sanction};
type CouncilEvent={eventId:string;sequence:number;action:CouncilAction;actorName:string;createdAt:string;reason:string|null};
export type HostedCouncilRead=DraftScope&{studentId:string;previewOnly:true;sourceState:CouncilSourceState;state:CouncilState;expectedDigest:string|null;eventId:string|null;decision:CouncilDecision|null;canPropose:boolean;canConfirm:boolean;canReturn:boolean;history:CouncilEvent[]};
const exact=(v:Record<string,unknown>,keys:string[])=>Object.keys(v).length===keys.length&&keys.every(k=>Object.prototype.hasOwnProperty.call(v,k));
const scopeKeys=["schoolId","schoolYearId","classId","periodId"] as const;
const text=(v:unknown,min:number,max:number):v is string=>typeof v==="string"&&v.trim().length>=min&&v.length<=max;
const isDistinction=(v:unknown):v is Distinction=>typeof v==="string"&&(distinctions as readonly string[]).includes(v);
const isSanction=(v:unknown):v is Sanction=>typeof v==="string"&&(sanctions as readonly string[]).includes(v);
const isAction=(v:unknown):v is CouncilAction=>v==="proposed"||v==="confirmed"||v==="returned";
const dateOnly=(v:unknown):v is string=>{
 if(typeof v!=="string"||!/^[0-9]{4}-[0-9]{2}-[0-9]{2}$/.test(v))return false;
 const d=new Date(v+"T00:00:00Z");
 return Number.isFinite(d.getTime())&&d.toISOString().slice(0,10)===v;
};
const digest=(v:unknown):v is string=>typeof v==="string"&&/^[0-9a-f]{64}$/.test(v);
export function isCouncilDecision(v:unknown):v is CouncilDecision{
 return isRecord(v)&&exact(v,["councilDate","reference","appreciation","distinction","workSanction","attendanceSanction"])
 &&dateOnly(v.councilDate)&&text(v.reference,3,120)&&text(v.appreciation,1,1000)
 &&isDistinction(v.distinction)&&isSanction(v.workSanction)&&isSanction(v.attendanceSanction);
}
export function isHostedCouncilRead(v:unknown,scope:DraftScope,studentId:string):v is HostedCouncilRead{
 if(!isRecord(v)||!validDraftScope(scope)||!isUuid(studentId)||!scopeKeys.every(k=>v[k]===scope[k])||v.studentId!==studentId||v.previewOnly!==true
 ||!exact(v,[...scopeKeys,"studentId","previewOnly","sourceState","state","expectedDigest","eventId","decision","canPropose","canConfirm","canReturn","history"])
 ||!["ready","dossier_incomplete","ranking_pending","subject_visas_pending"].includes(String(v.sourceState))
 ||!["none","proposed","confirmed","returned","stale"].includes(String(v.state))
 ||(v.sourceState==="ready"?!digest(v.expectedDigest):v.expectedDigest!==null)
 ||typeof v.canPropose!=="boolean"||typeof v.canConfirm!=="boolean"||typeof v.canReturn!=="boolean"
 ||!Array.isArray(v.history)||v.history.length>100)return false;
 if(v.state==="none"){
  if(v.eventId!==null||v.decision!==null||v.history.length!==0)return false;
 }else if(!isUuid(v.eventId)||!isCouncilDecision(v.decision)||v.history.length===0)return false;
 const seen=new Set<string>();
 let prev:CouncilAction|null=null;
 for(let i=0;i<v.history.length;i++){
  const e=v.history[i];
  if(!isRecord(e)||!exact(e,["eventId","sequence","action","actorName","createdAt","reason"])||!isUuid(e.eventId)||seen.has(e.eventId)
  ||e.sequence!==i+1||!isAction(e.action)||!text(e.actorName,1,500)||typeof e.createdAt!=="string"||!Number.isFinite(Date.parse(e.createdAt))
  ||(e.action==="returned"?!text(e.reason,5,2000):e.reason!==null))return false;
  if(e.action==="proposed"?prev!==null&&prev!=="returned":e.action==="confirmed"?prev!=="proposed":prev!=="proposed"&&prev!=="confirmed")return false;
  prev=e.action;seen.add(e.eventId);
 }
 if(v.history.length){
  const last=v.history[v.history.length-1];
  if(last.eventId!==v.eventId||(v.state==="stale"?prev!=="proposed"&&prev!=="confirmed":prev!==v.state))return false;
 }
 if((v.state==="confirmed"||v.state==="proposed")&&v.sourceState!=="ready")return false;
 if(v.canPropose&&(v.sourceState!=="ready"||v.state!=="none"&&v.state!=="returned"||v.canConfirm||v.canReturn))return false;
 if(v.canConfirm&&(v.state!=="proposed"||v.sourceState!=="ready"||!v.canReturn))return false;
 if(v.canReturn&&!["proposed","confirmed","stale"].includes(String(v.state)))return false;
 if(v.history.length===100&&(v.canPropose||v.canConfirm||v.canReturn))return false;
 return true;
}
export const distinctionLabels:Record<Distinction,string>={none:"Aucune distinction",honor_roll:"Tableau d’honneur",honor_encouragement:"Tableau d’honneur + Encouragements",honor_congratulations:"Tableau d’honneur + Félicitations"};
export const workSanctionLabels:Record<Sanction,string>={none:"Aucune sanction de travail",warning:"Avertissement pour travail insuffisant",reprimand:"Blâme pour travail insuffisant"};
export const attendanceSanctionLabels:Record<Sanction,string>={none:"Aucune sanction d’assiduité",warning:"Avertissement pour absences",reprimand:"Blâme pour absences"};
export const councilLabels:Record<CouncilState,string>={none:"Non renseigné",proposed:"Relevé transmis pour contrôle",confirmed:"Relevé confirmé — non officiel",returned:"Correction demandée",stale:"Sources modifiées — contrôle à renouveler"};
export const sourceLabels:Record<CouncilSourceState,string>={ready:"Données et visas prêts",dossier_incomplete:"Résultats ou appréciations incomplets",ranking_pending:"Classement de la classe non disponible",subject_visas_pending:"Visas de matière à compléter ou renouveler"};
