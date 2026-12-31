import {financeReleased,financeRpc,type FinanceMode} from "../lib/financeMode";
import {supabase} from "@/lib/supabaseClient";
import {CLAIMS_RELEASED} from "../lib/claimsRelease";
import {tariffError} from "./tariffsApi";
import type {Tariff} from "./tariffsApi";
import type {Fee} from "../lib/tariffModel";
export type ClaimScope={school:string;year:string;mode?:FinanceMode};
export type Enrollment={enrollment_id:string;enrollment_number:string;student_id:string;student_name:string;class_id:string;class_name:string;level_id:number};
export type Eligible=Enrollment&{claim_id:string|null;tariff_id:string|null;tariff_version:number|null};
export type Claim=Enrollment&{id:string;school_id:string;school_year_id:string;tariff_id:string;tariff_version:number;currency:"XOF";gross_total:number;discount_total:number;net_total:number;issued_at:string;reason:string;items:(Fee&{net:number})[]};
export type ClaimSummary=Omit<Claim,"items"|"reason">;
export type Page<T>={rows:T[];has_more:boolean;registry_available:boolean};
export type Preview={enrollment:Enrollment;tariff:Tariff};
const rec=(x:unknown):x is Record<string,unknown>=>!!x&&typeof x==="object"&&!Array.isArray(x);
const str=(x:unknown)=>typeof x==="string"&&x.length>0;
const int=(x:unknown)=>Number.isSafeInteger(x)&&Number(x)>=0;
const ident=(x:unknown)=>rec(x)&&["enrollment_id","enrollment_number","student_id","student_name","class_id","class_name"].every(k=>str(x[k]))&&int(x.level_id);
const totals=(x:Record<string,unknown>)=>x.currency==="XOF"&&int(x.gross_total)&&int(x.discount_total)&&int(x.net_total)&&Number(x.gross_total)-Number(x.discount_total)===x.net_total;
const fees=(x:unknown):x is Fee[]=>Array.isArray(x)&&x.length>0&&x.length<=20&&x.every(f=>rec(f)&&str(f.code)&&str(f.label)&&int(f.gross)&&int(f.discount)&&Number(f.gross)>=Number(f.discount)&&Array.isArray(f.installments)&&f.installments.every(d=>rec(d)&&str(d.due_on)&&int(d.amount)&&Number(d.amount)>0)&&f.installments.reduce((a:number,d:{amount:number})=>a+d.amount,0)===Number(f.gross)-Number(f.discount));
const plan=(x:Record<string,unknown>)=>totals(x)&&fees(x.items)&&x.items.reduce((a,f)=>a+f.gross,0)===x.gross_total&&x.items.reduce((a,f)=>a+f.discount,0)===x.discount_total;
const eligible=(x:unknown)=>rec(x)&&ident(x)&&(x.claim_id===null||str(x.claim_id))&&(x.tariff_id===null||str(x.tariff_id))&&(x.tariff_version===null||int(x.tariff_version));
const claim=(x:unknown)=>rec(x)&&ident(x)&&str(x.id)&&str(x.school_id)&&str(x.school_year_id)&&str(x.tariff_id)&&int(x.tariff_version)&&str(x.issued_at)&&totals(x);
async function rpc(name:string,args:Record<string,unknown>,mode:FinanceMode="TEST"){
 if(!financeReleased(mode,CLAIMS_RELEASED))throw Error("Module indisponible.");
 const {data,error}=await supabase.rpc(financeRpc(name,mode),args);
 if(error)throw error;if(!rec(data))throw Error("Réponse non confirmée.");return data;
}
const scoped=(s:ClaimScope)=>({p_school:s.school,p_year:s.year});
export async function claimList<K extends "eligible"|"issued">(scope:ClaimScope,kind:K,offset=0):Promise<Page<K extends "eligible"?Eligible:ClaimSummary>>{
 const x=await rpc("schoolnet_s7b_list",{...scoped(scope),p_kind:kind,p_limit:30,p_offset:offset},scope.mode);
 if(!Array.isArray(x.rows)||!x.rows.every(kind==="eligible"?eligible:claim)||typeof x.has_more!=="boolean"||typeof x.registry_available!=="boolean")throw Error("Liste non confirmée.");
 return x as unknown as Page<K extends "eligible"?Eligible:ClaimSummary>;
}
export async function claimPreview(s:ClaimScope,id:string):Promise<Preview>{
 const x=await rpc("schoolnet_s7b_preview",{...scoped(s),p_enrollment:id},s.mode);
 if(!rec(x.enrollment)||!ident(x.enrollment)||x.enrollment.enrollment_id!==id||!rec(x.tariff)||!str(x.tariff.id)||x.tariff.school_id!==s.school||x.tariff.school_year_id!==s.year||x.tariff.state!=="active"||!plan(x.tariff))throw Error("Aperçu non confirmé.");
 return x as unknown as Preview;
}
export async function claimGet(s:ClaimScope,id:string):Promise<Claim>{
 const x=await rpc("schoolnet_s7b_get",{p_school:s.school,p_id:id},s.mode);
 if(!claim(x)||x.id!==id||x.school_id!==s.school||x.school_year_id!==s.year||!plan(x))throw Error("Créance non confirmée.");
 return x as unknown as Claim;
}
export async function claimIssue(s:ClaimScope,p:Preview,operation:string,reason:string):Promise<Claim>{
 const x=await rpc("schoolnet_s7b_issue",{...scoped(s),p_enrollment:p.enrollment.enrollment_id,p_expected_tariff:p.tariff.id,p_operation:operation,p_reason:reason},s.mode);
 if(!claim(x)||x.school_id!==s.school||x.school_year_id!==s.year||x.tariff_id!==p.tariff.id||x.enrollment_id!==p.enrollment.enrollment_id||!plan(x))throw Error("Créance non confirmée.");
 return x as unknown as Claim;
}
export function claimError(e:unknown){if(rec(e)&&e.code==="PT503")return "Registre officiel des inscriptions indisponible. Aucune créance ne peut être créée.";if(rec(e)&&e.code==="PT409")return "Créance existante, barème absent ou modifié. Actualisez avant une nouvelle action.";return tariffError(e);}
