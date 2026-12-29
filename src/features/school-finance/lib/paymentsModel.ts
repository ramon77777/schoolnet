export const methods={cash:"Espèces",mobile_money:"Mobile Money",bank_transfer:"Virement",cheque:"Chèque encaissé"} as const;
export type Method=keyof typeof methods;
export type InstallmentBalance={code:string;label:string;due_on:string;amount:number;paid:number;balance:number};
export type Allocation={code:string;due_on:string;amount:number};
export function parseAmount(input:string,balance:number){const v=input.trim();if(!/^[0-9]{1,15}$/.test(v))return null;const n=Number(v);return Number.isSafeInteger(n)&&n>0&&n<=balance?n:null;}
export function allocationPreview(installments:InstallmentBalance[],amount:number):Allocation[]{
 let remaining=amount;const out:Allocation[]=[];
 // Order is supplied by the server (date ASC and stable fee code ASC).
 for(const i of installments){if(remaining<=0)break;if(i.balance<=0)continue;const applied=Math.min(i.balance,remaining);out.push({code:i.code,due_on:i.due_on,amount:applied});remaining-=applied;}
 return remaining===0?out:[];
}
