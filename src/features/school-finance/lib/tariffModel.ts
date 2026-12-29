export type Installment={due_on:string;amount:number};
export type Fee={code:string;label:string;gross:number;discount:number;discount_reason:string|null;installments:Installment[]};
export type DraftFee={code:string;label:string;gross:string;discount:string;discount_reason:string;installments:{due_on:string;amount:string}[]};
export type Year={id:string;name:string;starts_on:string;ends_on:string;is_current:boolean};
export const emptyFee=():DraftFee=>({code:"",label:"",gross:"",discount:"0",discount_reason:"",installments:[{due_on:"",amount:""}]});
export const feeDraft=(i:Fee):DraftFee=>({...i,gross:String(i.gross),discount:String(i.discount),discount_reason:i.discount_reason??"",installments:i.installments.map(d=>({...d,amount:String(d.amount)}))});
export const money=(n:number)=>new Intl.NumberFormat("fr-FR",{maximumFractionDigits:0}).format(n)+" FCFA";
const int=(s:string)=>/^\d{1,10}$/.test(s)&&Number(s)<=1000000000?Number(s):NaN;
export function validateFees(rows:DraftFee[],year:Year):{items:Fee[];error:string;gross:number;discount:number;net:number}{
 const items:Fee[]=[],codes=new Set<string>();let gross=0,discount=0;const fail=(error:string)=>({items:[],error,gross,discount,net:gross-discount});
 if(!rows.length||rows.length>20)return fail("Ajoutez entre 1 et 20 frais.");
 for(const r of rows){
  const code=r.code.trim().toUpperCase(),label=r.label.trim(),g=int(r.gross),d=int(r.discount),reason=r.discount_reason.trim();
  if(!/^[A-Z][A-Z0-9_-]{1,39}$/.test(code)||codes.has(code)||label.length<3||label.length>120)return fail("Chaque frais doit avoir un code unique et un libellé d'au moins 3 caractères.");
  if(!Number.isSafeInteger(g)||g<=0||!Number.isSafeInteger(d)||d<0||d>g)return fail("Vérifiez les montants entiers et les remises.");
  if((d>0&&(reason.length<3||reason.length>500))||(d===0&&reason))return fail("Précisez un motif pour chaque remise non nulle.");
  if(r.installments.length>12)return fail("12 échéances maximum par frais.");
  const dates=new Set<string>();let sum=0;const installments:Installment[]=[];
  for(const row of r.installments){const a=int(row.amount),date=row.due_on;
   if(!/^\d{4}-\d{2}-\d{2}$/.test(date)||date<year.starts_on||date>year.ends_on||dates.has(date)||!Number.isSafeInteger(a)||a<=0)return fail("Chaque échéance doit être datée dans l'année, unique et positive.");
   dates.add(date);sum+=a;installments.push({due_on:date,amount:a});}
  if(sum!==g-d)return fail("La somme des échéances doit être égale au montant net de chaque frais.");
  gross+=g;discount+=d;codes.add(code);items.push({code,label,gross:g,discount:d,discount_reason:reason||null,installments});
 }
 return {items,error:"",gross,discount,net:gross-discount};
}
