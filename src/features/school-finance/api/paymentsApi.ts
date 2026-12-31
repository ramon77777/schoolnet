import {financeReleased,financeRpc,type FinanceMode} from "../lib/financeMode";
import {supabase} from "@/lib/supabaseClient";
import {validCorrectionLinks,type Reversal} from "../lib/correctionsModel";
import {CORRECTIONS_RELEASED} from "../lib/correctionsRelease";
import {PAYMENTS_RELEASED} from "../lib/paymentsRelease";
import {methods,type Method,type Allocation,type InstallmentBalance} from "../lib/paymentsModel";
import type {ClaimScope} from "./claimsApi";
import {tariffError} from "./tariffsApi";
export type Payment={id:string;claim_id:string;amount:number;method:Method;reference:string|null;received_on:string;recorded_at:string;recorded_by:string;currency:"XOF";allocations:Allocation[];reversal?:Reversal|null;replaces_payment_id?:string|null;replacement_id?:string|null};
export type Account={claim:{id:string;student_name:string;enrollment_number:string;class_name:string;net_total:number;paid_total:number;balance:number;currency:"XOF";issued_on:string};server_date:string;installments:InstallmentBalance[];payments:Payment[];has_more:boolean};
export type PaymentInput={amount:number;method:Method;reference:string;received_on:string;expected_paid:number;operation:string};
const obj=(x:unknown):x is Record<string,unknown>=>!!x&&typeof x==="object"&&!Array.isArray(x);
const s=(x:unknown)=>typeof x==="string"&&x.length>0;
const int=(x:unknown)=>Number.isSafeInteger(x)&&Number(x)>=0;
const date=(x:unknown)=>typeof x==="string"&&/^\d{4}-\d{2}-\d{2}$/.test(x);
const alloc=(x:unknown):x is Allocation=>obj(x)&&s(x.code)&&date(x.due_on)&&int(x.amount)&&Number(x.amount)>0;
const attempt=(x:unknown,id:string,mode:FinanceMode="TEST"):x is Payment=>obj(x)&&s(x.id)&&x.claim_id===id&&x.currency==="XOF"&&int(x.amount)&&Number(x.amount)>0&&typeof x.method==="string"&&Object.prototype.hasOwnProperty.call(methods,x.method)&&(x.reference===null||s(x.reference))&&date(x.received_on)&&s(x.recorded_at)&&s(x.recorded_by)&&Array.isArray(x.allocations)&&x.allocations.every(alloc)&&x.allocations.reduce((t,a)=>t+a.amount,0)===x.amount&&validCorrectionLinks(x,mode);
const inst=(x:unknown):x is InstallmentBalance=>obj(x)&&s(x.code)&&s(x.label)&&date(x.due_on)&&int(x.amount)&&int(x.paid)&&int(x.balance)&&Number(x.amount)-Number(x.paid)===x.balance;
async function rpc(name:string,args:Record<string,unknown>,mode:FinanceMode="TEST"){if(!financeReleased(mode,PAYMENTS_RELEASED))throw Error("Module indisponible.");const {data,error}=await supabase.rpc(financeRpc(name,mode),args);if(error)throw error;if(!obj(data))throw Error("Réponse non confirmée.");return data;}
const scope=(v:ClaimScope,id:string)=>({p_school:v.school,p_year:v.year,p_claim:id});
export async function paymentAccount(v:ClaimScope,id:string,offset=0):Promise<Account>{
 const x=await rpc("schoolnet_s7c_get",{...scope(v,id),p_limit:20,p_offset:offset},v.mode),c=x.claim;
 if(!obj(c)||c.id!==id||c.currency!=="XOF"||!s(c.student_name)||!s(c.enrollment_number)||!s(c.class_name)||!date(c.issued_on)||!date(x.server_date)||!int(c.net_total)||!int(c.paid_total)||!int(c.balance)||Number(c.net_total)-Number(c.paid_total)!==c.balance||!Array.isArray(x.installments)||!x.installments.every(inst)||x.installments.reduce((t,i)=>t+i.amount,0)!==c.net_total||x.installments.reduce((t,i)=>t+i.paid,0)!==c.paid_total||!Array.isArray(x.payments)||!x.payments.every(p=>attempt(p,id,v.mode))||typeof x.has_more!=="boolean")throw Error("Compte financier non confirmé.");
 return x as unknown as Account;
}
export async function paymentRecord(v:ClaimScope,id:string,p:PaymentInput):Promise<Payment>{
 const x=await rpc("schoolnet_s7c_record",{...scope(v,id),p_amount:p.amount,p_method:p.method,p_reference:p.reference.trim()||null,p_received_on:p.received_on,p_expected_paid:p.expected_paid,p_operation:p.operation,p_confirmed:true},v.mode);
 if(!attempt(x,id,v.mode)||x.amount!==p.amount||x.method!==p.method||x.received_on!==p.received_on||x.reversal)throw Error("Encaissement non confirmé.");return x;
}
export function paymentError(e:unknown){if(obj(e)&&e.code==="PT409")return "Solde modifié, montant supérieur au reste dû ou référence déjà utilisée. Actualisez le compte avant toute nouvelle opération.";if(obj(e)&&e.code==="22023")return "Vérifiez le montant, la référence, le mode et la date.";return tariffError(e);}

export async function paymentReverse(v:ClaimScope,id:string,payment:Payment,p:{expected_paid:number;operation:string;reason:string}):Promise<Payment>{
 if(!financeReleased(v.mode,CORRECTIONS_RELEASED))throw Error("Module indisponible.");
 const x=await rpc("schoolnet_s7f_reverse",{...scope(v,id),p_payment:payment.id,p_expected_paid:p.expected_paid,p_operation:p.operation,p_reason:p.reason.trim(),p_confirmed:true},v.mode);
 if(!attempt(x,id,v.mode)||x.id!==payment.id||x.amount!==payment.amount||!x.reversal||x.reversal.reason!==p.reason.trim())throw Error("Contre-écriture non confirmée.");return x;
}
export async function paymentReplace(v:ClaimScope,id:string,payment:Payment,p:{amount:number;received_on:string;expected_paid:number;operation:string}):Promise<Payment>{
 if(!financeReleased(v.mode,CORRECTIONS_RELEASED))throw Error("Module indisponible.");
 const x=await rpc("schoolnet_s7f_replace",{...scope(v,id),p_payment:payment.id,p_amount:p.amount,p_received_on:p.received_on,p_expected_paid:p.expected_paid,p_operation:p.operation,p_confirmed:true},v.mode);
 if(!attempt(x,id,v.mode)||x.id===payment.id||x.replaces_payment_id!==payment.id||x.amount!==p.amount||x.method!==payment.method||x.reference!==payment.reference||x.received_on!==p.received_on||x.reversal)throw Error("Remplacement non confirmé.");return x;
}
export function correctionError(e:unknown){if(obj(e)&&e.code==="PT409")return "Correction non confirmée : solde modifié, opération déjà traitée ou compte incohérent. Actualisez avant de poursuivre.";if(obj(e)&&e.code==="22023")return "Vérifiez le motif, le montant, la date et la confirmation.";return tariffError(e);}
