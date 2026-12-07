// B2.6 presentation helpers: suggestions never persist automatically.
export const AUTO_REFERENCE="AUTO";
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export function bulletinReference(caseId:string,revision:number):string|null{
 if(!uuid.test(caseId)||!Number.isInteger(revision)||revision<1||revision>50)return null;
 return "SN-BLT-"+caseId.toLowerCase()+"-R"+String(revision).padStart(2,"0");
}
export function suggestedAppreciation(score:number|null|undefined):string|null{
 if(typeof score!=="number"||!Number.isFinite(score)||score<0||score>20)return null;
 if(score>=16)return "Excellent résultat. Poursuivez vos efforts.";
 if(score>=14)return "Très bon résultat. Continuez sur cette lancée.";
 if(score>=12)return "Bon résultat. Des progrès restent possibles.";
 if(score>=10)return "Résultat satisfaisant. Consolidez vos acquis.";
 if(score>=8)return "Résultat fragile. Renforcez les acquis.";
 return "Résultat insuffisant. Un accompagnement et des efforts réguliers sont nécessaires.";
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
