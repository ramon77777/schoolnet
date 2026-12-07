import {type Distinction} from "./hostedCouncilModel.ts";
import {isRecord,validDraftScope,type DraftScope} from "./pedagogicalBulletinDraftModel.ts";
export type SuggestionRules={bands:{min:number;text:string}[];distinctions:{enabled:boolean;honorRoll:number;encouragement:number;congratulations:number}};
export type SuggestionRuleRead=DraftScope&{version:number;policy:SuggestionRules|null;updatedAt:string|null;canEdit:boolean};
export function defaultSuggestionRules():SuggestionRules{return {bands:[
 {min:0,text:"Résultat insuffisant. Un accompagnement et des efforts réguliers sont nécessaires."},
 {min:8,text:"Résultat fragile. Renforcez les acquis."},
 {min:10,text:"Résultat satisfaisant. Consolidez vos acquis."},
 {min:12,text:"Bon résultat. Des progrès restent possibles."},
 {min:14,text:"Très bon résultat. Continuez sur cette lancée."},
 {min:16,text:"Excellent résultat. Poursuivez vos efforts."}
 ],distinctions:{enabled:false,honorRoll:12,encouragement:14,congratulations:16}};}
const exact=(v:Record<string,unknown>,keys:string[])=>Object.keys(v).length===keys.length&&keys.every(k=>Object.prototype.hasOwnProperty.call(v,k));
const score=(v:unknown):v is number=>typeof v==="number"&&Number.isFinite(v)&&v>=0&&v<=20;
const threshold=(v:unknown):v is number=>score(v)&&Math.abs(v*100-Math.round(v*100))<1e-8;
export function isSuggestionRules(v:unknown):v is SuggestionRules{
 if(!isRecord(v)||!exact(v,["bands","distinctions"])||!Array.isArray(v.bands)||v.bands.length!==6||!isRecord(v.distinctions))return false;
 let previous=-1;
 for(let i=0;i<v.bands.length;i++){
  const b=v.bands[i];
  if(!isRecord(b)||!exact(b,["min","text"])||!threshold(b.min)||(i===0?b.min!==0:b.min<=previous)||typeof b.text!=="string"||b.text.trim().length<1||Array.from(b.text).length>300)return false;
  previous=b.min;
 }
 const d=v.distinctions;
 return exact(d,["enabled","honorRoll","encouragement","congratulations"])&&typeof d.enabled==="boolean"&&threshold(d.honorRoll)&&threshold(d.encouragement)&&threshold(d.congratulations)&&d.honorRoll>0&&d.honorRoll<d.encouragement&&d.encouragement<d.congratulations;
}
export function isSuggestionRuleRead(v:unknown,s:DraftScope):v is SuggestionRuleRead{
 return isRecord(v)&&validDraftScope(s)&&exact(v,["schoolId","schoolYearId","classId","periodId","version","policy","updatedAt","canEdit"])&&v.schoolId===s.schoolId&&v.schoolYearId===s.schoolYearId&&v.classId===s.classId&&v.periodId===s.periodId&&typeof v.version==="number"&&Number.isSafeInteger(v.version)&&v.version>=0&&typeof v.canEdit==="boolean"&&(v.version===0?v.policy===null&&v.updatedAt===null:isSuggestionRules(v.policy)&&typeof v.updatedAt==="string"&&Number.isFinite(Date.parse(v.updatedAt)));
}
export function appreciationFromRules(value:number|null|undefined,rules:SuggestionRules|null):string|null{
 if(!score(value)||!isSuggestionRules(rules))return null;
 return [...rules.bands].reverse().find(b=>value>=b.min)?.text.trim()??null;
}
export function distinctionFromRules(value:number|null|undefined,rules:SuggestionRules|null):Exclude<Distinction,"none">|null{
 if(!score(value)||!isSuggestionRules(rules)||!rules.distinctions.enabled)return null;
 const d=rules.distinctions;
 return value>=d.congratulations?"honor_congratulations":value>=d.encouragement?"honor_encouragement":value>=d.honorRoll?"honor_roll":null;
}
