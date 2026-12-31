import {supabase} from "@/lib/supabaseClient";
import {FOLLOWUP_RELEASED} from "../lib/followupRelease";
export type PolicyYear={id:string;name:string;starts_on:string;ends_on:string;is_current:boolean};
export type PolicyMeasure={code:string;label:string;authority_label:string;allow_self_decision:boolean};
export type PolicyDelegation={measure_code:string;authority_id:string;delegation_ref:string;valid_from:string;valid_to:string};
export type PolicyAction="create"|"approve"|"revoke"|"revoke_delegation"|"grant_review"|"revoke_review"|"allow_family"|"revoke_family";
export type Policy={
 id:string;regulation_ref:string;state:"draft"|"active"|"revoked";created_at:string;approval_ref:string|null;approved_at:string|null;revocation_ref:string|null;
 measures:PolicyMeasure[];delegations:(PolicyDelegation&{authority_name:string;current:boolean;revoked_at:string|null})[];
 reviews:{measure_code:string;authority_id:string;review_ref:string;revoked_at:string|null}[];
 family:{approval_ref:string;revoked_at:string|null;revocation_ref:string|null}|null;
 events:{action:PolicyAction;reference:string;occurred_at:string;actor_id:string}[];
};
export type PolicyContext={schools:{id:string;name:string;code:string}[];years:PolicyYear[];school_id:string|null;year_id:string|null;authorities:{id:string;name:string}[];policies:Policy[]};
export type PolicyCommand={school:string;year:string;policy:string;operation:string;action:PolicyAction;reference:string;confirmed:boolean;measures?:PolicyMeasure[];delegations?:PolicyDelegation[];measure?:string;authority?:string};
const record=(x:unknown):x is Record<string,unknown>=>typeof x==="object"&&x!==null&&!Array.isArray(x);
async function rpc(name:string,args:Record<string,unknown>){
 if(!FOLLOWUP_RELEASED)throw new Error("Module indisponible.");
 const {data,error}=await supabase.rpc(name,args);if(error)throw error;if(!record(data))throw new Error("Réponse non confirmée.");return data;
}
export async function policyContext(school:string|null=null,year:string|null=null):Promise<PolicyContext>{
 const x=await rpc("schoolnet_s6c_policy_context",{p_school:school,p_year:year});
 if(x.school_id!==school||x.year_id!==year||!Array.isArray(x.schools)||!Array.isArray(x.years)||!Array.isArray(x.authorities)||!Array.isArray(x.policies)||
 !x.policies.every(p=>record(p)&&typeof p.id==="string"&&typeof p.regulation_ref==="string"&&["draft","active","revoked"].includes(String(p.state))&&Array.isArray(p.measures)&&Array.isArray(p.delegations)&&Array.isArray(p.reviews)&&Array.isArray(p.events)))throw new Error("Périmètre non confirmé.");
 return x as unknown as PolicyContext;
}
export async function policyCommand(c:PolicyCommand){
 const x=await rpc("schoolnet_s6c_policy_command",{p_school:c.school,p_year:c.year,p_policy:c.policy,p_operation:c.operation,p_action:c.action,p_reference:c.reference,p_confirmed:c.confirmed,p_measures:c.measures??null,p_delegations:c.delegations??null,p_measure:c.measure??null,p_authority:c.authority??null});
 if(x.policy_id!==c.policy||x.action!==c.action)throw new Error("Opération non confirmée.");
 return x;
}
export function policyError(cause:unknown){
 if(record(cause)){
  if(cause.code==="42501")return "Accès refusé. Actualisez le périmètre ou vérifiez votre habilitation.";
  if((cause.code==="22023"||cause.code==="PT409")&&typeof cause.message==="string")return cause.message;
  if(cause.code==="23505")return "Version ou mesure déjà enregistrée. Actualisez.";
 }
 return "Impossible de confirmer l’opération. Actualisez et réessayez.";
}
