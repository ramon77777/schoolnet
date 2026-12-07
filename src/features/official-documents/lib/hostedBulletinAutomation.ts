// B2.6 presentation helpers: suggestions never persist automatically.
import {appreciationFromRules,defaultSuggestionRules} from "./hostedSuggestionRulesModel.ts";
export const AUTO_REFERENCE="AUTO";
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export function bulletinReference(caseId:string,revision:number):string|null{
 if(!uuid.test(caseId)||!Number.isInteger(revision)||revision<1||revision>50)return null;
 return "SN-BLT-"+caseId.toLowerCase()+"-R"+String(revision).padStart(2,"0");
}
export function suggestedAppreciation(score:number|null|undefined):string|null{
 return appreciationFromRules(score,defaultSuggestionRules());
}
export function pilotBirthDateWarning(birthDate:string,today:string):boolean{
 const read=(value:string)=>{
  if(!/^\d{4}-\d{2}-\d{2}$/.test(value))return null;
  const date=new Date(value+"T00:00:00Z");
  return Number.isFinite(date.getTime())&&date.toISOString().slice(0,10)===value?date:null;
 };
 const birth=read(birthDate),now=read(today);if(!birth||!now||birth>now)return false;
 let years=now.getUTCFullYear()-birth.getUTCFullYear();
 if(today.slice(5)<birthDate.slice(5))years--;
 // Advisory for the 6e pilot only, not an eligibility or admission rule.
 return years<8||years>25;
}
