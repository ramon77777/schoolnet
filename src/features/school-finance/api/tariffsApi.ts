import {financeReleased,financeRpc,type FinanceMode} from "../lib/financeMode";
import {supabase} from "@/lib/supabaseClient";
import {TARIFFS_RELEASED} from "../lib/tariffsRelease";
import type {Fee,Year} from "../lib/tariffModel";
export type Scope={school:string;year:string;level:string;mode?:FinanceMode};
export type Context={schools:{id:string;name:string;code:string}[];years:Year[];levels:{id:number;name:string}[]};
export type TariffPreparationScope={school:string;year:string;level:number;open:boolean;suspended:boolean};
export type TariffPreparationContext=Context&{scopes:TariffPreparationScope[]};
export function isTariffPreparationContext(c:Context):c is TariffPreparationContext{return "scopes" in c&&Array.isArray(c.scopes);}
export type TariffState="draft"|"active"|"superseded"|"discarded";
export type Tariff={id:string;school_id:string;school_year_id:string;level_id:number;state:TariffState;version_number:number;revision:number;currency:"XOF";gross_total:number;discount_total:number;net_total:number;published_at:string|null;items:Fee[]};
export type Detail={tariff:Tariff;events:{revision:number;action:string;reason:string;occurred_at:string}[]};
export type TariffList={total:number;rows:Omit<Tariff,"items">[]};
export type Action="create"|"edit"|"publish"|"discard";
const record=(x:unknown):x is Record<string,unknown>=>typeof x==="object"&&x!==null&&!Array.isArray(x);
async function rpc(name:string,args:Record<string,unknown>={},mode:FinanceMode="TEST"){
 if(!financeReleased(mode,TARIFFS_RELEASED))throw new Error("Module indisponible.");
 const {data,error}=await supabase.rpc(financeRpc(name,mode),args);if(error)throw error;if(!record(data))throw new Error("Réponse non confirmée.");return data;
}
const scoped=(s:Scope)=>({p_school:s.school,p_year:s.year,p_level:Number(s.level)});
const row=(x:unknown)=>record(x)&&typeof x.id==="string"&&Number.isSafeInteger(x.revision)&&Number.isSafeInteger(x.version_number)&&Number.isSafeInteger(x.net_total)&&["draft","active","superseded","discarded"].includes(String(x.state))&&x.currency==="XOF";
export async function tariffContext(mode:FinanceMode="TEST"):Promise<Context>{const x=await rpc("schoolnet_s7a_context",{},mode);if(mode==="REAL"&&x.mode!=="REAL")throw new Error("Registre réel non confirmé.");if(!Array.isArray(x.schools)||!Array.isArray(x.years)||!Array.isArray(x.levels))throw new Error("Périmètre non confirmé.");return x as unknown as Context;}
export async function tariffPreparationContext():Promise<TariffPreparationContext>{
 const x=await rpc("schoolnet_s7a_tariff_context",{},"REAL");
 if(x.mode!=="REAL"||!Array.isArray(x.schools)||!Array.isArray(x.years)||!Array.isArray(x.levels)||!Array.isArray(x.scopes))throw new Error("Périmètre de préparation non confirmé.");
 const c=x as unknown as TariffPreparationContext;
 if(!c.schools.every(s=>record(s)&&typeof s.id==="string"&&typeof s.name==="string"&&typeof s.code==="string")||
 !c.years.every(y=>record(y)&&typeof y.id==="string"&&typeof y.name==="string"&&typeof y.starts_on==="string"&&typeof y.ends_on==="string"&&typeof y.is_current==="boolean")||
 !c.levels.every(l=>record(l)&&Number.isSafeInteger(l.id)&&typeof l.name==="string")||
 !c.scopes.every(s=>record(s)&&typeof s.school==="string"&&typeof s.year==="string"&&Number.isSafeInteger(s.level)&&typeof s.open==="boolean"&&typeof s.suspended==="boolean"&&c.schools.some(a=>a.id===s.school)&&c.years.some(y=>y.id===s.year)&&c.levels.some(l=>l.id===s.level)))throw new Error("Périmètre de préparation invalide.");
 return c;
}
export async function tariffList(s:Scope,offset=0):Promise<TariffList>{const x=await rpc("schoolnet_s7a_list",{...scoped(s),p_limit:30,p_offset:offset},s.mode);if(!Array.isArray(x.rows)||!x.rows.every(row)||!Number.isSafeInteger(x.total))throw new Error("Barèmes non confirmés.");return x as unknown as TariffList;}
export async function tariffGet(id:string,mode:FinanceMode="TEST"):Promise<Detail>{const x=await rpc("schoolnet_s7a_get",{p_id:id},mode);if(!row(x.tariff)||!record(x.tariff)||x.tariff.id!==id||!Array.isArray(x.tariff.items)||!Array.isArray(x.events))throw new Error("Version non confirmée.");return x as unknown as Detail;}
export async function tariffCommand(s:Scope,id:string,operation:string,action:Action,revision:number,items:Fee[]|null,reason:string){const x=await rpc("schoolnet_s7a_command",{...scoped(s),p_id:id,p_operation:operation,p_action:action,p_expected_revision:revision,p_items:items,p_reason:reason},s.mode);if(!row(x)||x.id!==id)throw new Error("Opération non confirmée.");return x as unknown as Tariff;}
export async function tariffLocalPublish(s:Scope,id:string,operation:string,revision:number,reference:string,signerTitle:string,confirmed:boolean){
 if(s.mode!=="REAL")throw new Error("Registre réel requis.");
 const x=await rpc("schoolnet_s7a_local_publish",{...scoped(s),p_id:id,p_operation:operation,p_expected_revision:revision,p_reference:reference,p_signer_title:signerTitle,p_confirmed:confirmed},"REAL");
 if(!row(x)||x.id!==id||x.state!=="active")throw new Error("Activation non confirmée.");
 return x as unknown as Tariff;
}
export function tariffError(e:unknown){if(record(e)&&e.code==="42501")return "Accès refusé. Actualisez le périmètre.";if(record(e)&&e.code==="PT409")return "Conflit de version : actualisez avant une nouvelle action.";if(record(e)&&e.code==="22023"&&typeof e.message==="string")return e.message;return "Opération impossible. Vérifiez la connexion et actualisez.";}
export const scopeDenied=(e:unknown)=>record(e)&&e.code==="42501";
