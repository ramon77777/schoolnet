export const statuses=["all","outstanding","overdue","settled"] as const;
export type Status=typeof statuses[number];
export const labels:Record<Status,string>={all:"Tous les comptes",outstanding:"Reste à payer",overdue:"En retard",settled:"Soldés"};
export type Filter={status:Status;search:string;offset:number};
export const PAGE_SIZE=30;
type Balances={paid:number;balance:number;overdue:number;due_today:number;future:number;receipt_count:number;payment_count:number;reversal_count?:number;reversed_amount?:number;reversed_receipt_count?:number};
export type Totals=Balances&{gross:number;discounts:number;net:number;claim_count:number;settled_count:number;outstanding_count:number;overdue_count:number;outstanding_not_overdue_count:number};
export type AccountRow=Balances&{id:string;student_name:string;enrollment_number:string;class_name:string;gross_total:number;discount_total:number;net_total:number;first_unpaid_due_on:string|null};
export type Mode={method:"cash"|"mobile_money"|"bank_transfer"|"cheque";amount:number;payment_count:number};
export type Dashboard={school_id:string;school_year_id:string;server_date:string;currency:"XOF";registry_available:boolean;totals:Totals;modes:Mode[];filtered_count:number;has_more:boolean;rows:AccountRow[]};
const obj=(x:unknown):x is Record<string,unknown>=>!!x&&typeof x==="object"&&!Array.isArray(x);
const uint=(x:unknown):x is number=>typeof x==="number"&&Number.isSafeInteger(x)&&x>=0;
const keys=(x:Record<string,unknown>,names:string[])=>names.every(n=>uint(x[n]));
const validDate=(v:unknown):v is string=>typeof v==="string"&&/^\d{4}-\d{2}-\d{2}$/.test(v)&&Number.isFinite(Date.parse(v))&&new Date(v+"T00:00:00Z").toISOString().slice(0,10)===v;
const balanceKeys=["paid","balance","overdue","due_today","future","payment_count","receipt_count"];
function balances(x:Record<string,unknown>){if(!keys(x,balanceKeys))return false;const v=x as unknown as Balances;return v.overdue+v.due_today+v.future===v.balance&&v.receipt_count<=v.payment_count&&(v.reversal_count===undefined&&v.reversed_amount===undefined&&v.reversed_receipt_count===undefined||uint(v.reversal_count)&&uint(v.reversed_amount)&&uint(v.reversed_receipt_count)&&v.reversed_receipt_count<=v.reversal_count&&(v.reversal_count===0?v.reversed_amount===0:v.reversed_amount>=v.reversal_count));}
function totals(x:unknown):x is Totals{if(!obj(x)||!balances(x)||!keys(x,["gross","discounts","net","claim_count","settled_count","outstanding_count","overdue_count","outstanding_not_overdue_count"]))return false;const v=x as unknown as Totals;return v.gross-v.discounts===v.net&&v.net-v.paid===v.balance&&v.settled_count+v.outstanding_count===v.claim_count&&v.overdue_count+v.outstanding_not_overdue_count===v.outstanding_count;}
function row(x:unknown):x is AccountRow{if(!obj(x)||!balances(x)||!keys(x,["gross_total","discount_total","net_total"])||!["id","student_name","enrollment_number","class_name"].every(k=>typeof x[k]==="string"&&String(x[k]).length>0))return false;const v=x as unknown as AccountRow;return v.gross_total-v.discount_total===v.net_total&&v.net_total-v.paid===v.balance&&(v.balance===0?v.first_unpaid_due_on===null:validDate(v.first_unpaid_due_on));}
function mode(x:unknown):x is Mode{return obj(x)&&["cash","mobile_money","bank_transfer","cheque"].includes(String(x.method))&&uint(x.amount)&&uint(x.payment_count);}
export function isDashboard(x:unknown,scope:{school:string;year:string},f:Filter):x is Dashboard {
 if(!obj(x)||x.school_id!==scope.school||x.school_year_id!==scope.year||x.currency!=="XOF"||!validDate(x.server_date)||typeof x.registry_available!=="boolean"||!totals(x.totals)||!Array.isArray(x.rows)||!x.rows.every(row)||!Array.isArray(x.modes)||x.modes.length!==4||!x.modes.every(mode)||!uint(x.filtered_count)||typeof x.has_more!=="boolean")return false;
 const v=x as unknown as Dashboard,t=v.totals,expected=f.status==="all"?"claim_count":f.status==="outstanding"?"outstanding_count":f.status==="overdue"?"overdue_count":"settled_count";
 return new Set(v.modes.map(m=>m.method)).size===4&&v.modes.reduce((a,m)=>a+m.amount,0)===t.paid&&v.modes.reduce((a,m)=>a+m.payment_count,0)===t.payment_count&&v.filtered_count<=t[expected]&&(!f.search?v.filtered_count===t[expected]:true)&&v.rows.length===Math.min(PAGE_SIZE,Math.max(0,v.filtered_count-f.offset))&&v.has_more===(v.filtered_count>f.offset+PAGE_SIZE)&&new Set(v.rows.map(r=>r.id)).size===v.rows.length&&v.rows.every(r=>r.balance<=t.balance&&r.paid<=t.paid&&(f.status==="all"||f.status==="outstanding"&&r.balance>0||f.status==="overdue"&&r.overdue>0||f.status==="settled"&&r.balance===0));
}
export function coverage(n:number,d:number){if(!uint(n)||!uint(d)||n>d||!d)return null;return (n/d)*100;}
export const accountState=(r:Pick<Balances,"balance"|"overdue"|"due_today">)=>r.balance===0?"Soldé":r.overdue>0?"En retard":r.due_today>0?"Échéance aujourd’hui":"À venir";
