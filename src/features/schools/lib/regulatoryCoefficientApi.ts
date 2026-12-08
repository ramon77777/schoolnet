import {supabase} from "@/lib/supabaseClient";
import {validCoefficient} from "./schoolGradeConfigurationModel";

export type RegulatoryStatus="local_subject"|"unbound"|"missing_rule"|"not_configured"|"match"|"different";
type Reference={programme:string;version:number;cycle:string;series:string;variant:string;source:string;locator:string|null};
export type RegulatoryRow={classId:string;className:string;subjectId:string;subjectName:string;
 savedCoefficient:number|null;referenceCoefficient:number|null;status:RegulatoryStatus;reference:Reference|null};
export type RegulatoryComparison={schoolId:string;periodId:string;schoolYearId:string;previewOnly:true;rows:RegulatoryRow[]};

const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const isUuid=(v:unknown):v is string=>typeof v==="string"&&uuid.test(v);
const isText=(v:unknown):v is string=>typeof v==="string"&&v.trim().length>0&&v.length<=300;
const isRecord=(v:unknown):v is Record<string,unknown>=>v!==null&&typeof v==="object"&&!Array.isArray(v);
const isCoefficient=(v:unknown):v is number|null=>v===null||(typeof v==="number"&&validCoefficient(v));
function validReference(v:unknown):v is Reference{
 return isRecord(v)&&isText(v.programme)&&typeof v.version==="number"&&Number.isSafeInteger(v.version)&&v.version>0
 &&isText(v.cycle)&&isText(v.series)&&isText(v.variant)&&isText(v.source)&&(v.locator===null||isText(v.locator));
}
function validRow(v:unknown):v is RegulatoryRow{
 if(!isRecord(v)||!isUuid(v.classId)||!isUuid(v.subjectId)||!isText(v.className)||!isText(v.subjectName)
 ||!isCoefficient(v.savedCoefficient)||!isCoefficient(v.referenceCoefficient)
 ||!(v.reference===null||validReference(v.reference)))return false;
 const hasRule=v.reference!==null&&v.reference.locator!==null&&v.referenceCoefficient!==null;
 switch(v.status){
  case "local_subject": return v.referenceCoefficient===null;
  case "unbound": return v.reference===null&&v.referenceCoefficient===null;
  case "missing_rule": return v.reference!==null&&v.reference.locator===null&&v.referenceCoefficient===null;
  case "not_configured": return hasRule&&v.savedCoefficient===null;
  case "match": return hasRule&&v.savedCoefficient!==null&&v.savedCoefficient===v.referenceCoefficient;
  case "different": return hasRule&&v.savedCoefficient!==null&&v.savedCoefficient!==v.referenceCoefficient;
  default: return false;
 }
}
export function isRegulatoryComparison(v:unknown,schoolId:string,periodId:string,yearId:string):v is RegulatoryComparison{
 if(!isRecord(v)||v.schoolId!==schoolId||v.periodId!==periodId||v.schoolYearId!==yearId||v.previewOnly!==true
 ||!Array.isArray(v.rows)||!v.rows.every(validRow))return false;
 return new Set(v.rows.map(r=>r.classId+"|"+r.subjectId)).size===v.rows.length;
}
export async function getRegulatoryComparison(schoolId:string,periodId:string,yearId:string):Promise<RegulatoryComparison>{
 if(![schoolId,periodId,yearId].every(isUuid))throw new Error("Périmètre invalide.");
 const {data,error}=await supabase.rpc("schoolnet_regulatory_coefficient_comparison",{p_school_id:schoolId,p_period_id:periodId});
 if(error)throw error;
 if(!isRegulatoryComparison(data,schoolId,periodId,yearId))throw new Error("Comparaison réglementaire non conforme.");
 return data;
}
