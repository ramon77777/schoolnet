import { supabase } from "@/lib/supabaseClient";
import { areSchoolAssignmentsReadOnly } from "./schoolAssignmentWritePolicy";

type TeacherOption = {id:string;name:string};
type PrincipalMandate = {id:string;teacherId:string;teacherName:string;effective:boolean;grantedAt:string};
type PrincipalHistory = {id:string;teacherId:string;teacherName:string;grantedAt:string;grantReason:string;revokedAt:string|null;revokeReason:string|null};
export type ClassPrincipalStatus = {schoolId:string;classId:string;schoolYearId:string;eligibleTeachers:TeacherOption[];current:PrincipalMandate|null;history:PrincipalHistory[]};
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
function isObject(value:unknown):value is Record<string,unknown>{return value!==null&&typeof value==="object"&&!Array.isArray(value);}
function isUuid(value:unknown):value is string{return typeof value==="string"&&uuid.test(value);}
function isText(value:unknown):value is string{return typeof value==="string";}
function validStatus(value:unknown,schoolId:string,classId:string,yearId:string):value is ClassPrincipalStatus{
 if(!isObject(value)||value.schoolId!==schoolId||value.classId!==classId||value.schoolYearId!==yearId)return false;
 if(!Array.isArray(value.eligibleTeachers)||!value.eligibleTeachers.every(t=>isObject(t)&&isUuid(t.id)&&isText(t.name)))return false;
 if(value.current!==null&&(!isObject(value.current)||!isUuid(value.current.id)||!isUuid(value.current.teacherId)||!isText(value.current.teacherName)||typeof value.current.effective!=="boolean"||!isText(value.current.grantedAt)))return false;
 return Array.isArray(value.history)&&value.history.length<=50&&value.history.every(h=>isObject(h)&&isUuid(h.id)&&isUuid(h.teacherId)&&isText(h.teacherName)&&isText(h.grantedAt)&&isText(h.grantReason)&&(h.revokedAt===null||isText(h.revokedAt))&&(h.revokeReason===null||isText(h.revokeReason)));
}

export async function readClassPrincipal(schoolId:string,classId:string,yearId:string):Promise<ClassPrincipalStatus>{
 if(![schoolId,classId,yearId].every(isUuid))throw new Error("Périmètre invalide.");
 const {data,error}=await supabase.rpc("schoolnet_school_class_principal_status",{p_school_id:schoolId,p_class_id:classId});
 if(error)throw error;
 if(!validStatus(data,schoolId,classId,yearId))throw new Error("Périmètre de mandat non conforme.");
 return data;
}
export async function setClassPrincipal(schoolId:string,classId:string,teacherId:string|null,expectedId:string|null,reason:string):Promise<void>{
 if(areSchoolAssignmentsReadOnly())throw new Error("Aperçu en lecture seule.");
 if(![schoolId,classId].every(isUuid)||(teacherId!==null&&!isUuid(teacherId))||(expectedId!==null&&!isUuid(expectedId))||reason.trim().length<3||reason.trim().length>500)throw new Error("Mandat invalide.");
 const {data,error}=await supabase.rpc("schoolnet_school_set_class_principal",{p_school_id:schoolId,p_class_id:classId,p_teacher_id:teacherId,p_expected_mandate_id:expectedId,p_reason:reason.trim()});
 if(error)throw error;
 if(!isObject(data)||data.classId!==classId||data.revokedMandateId!==expectedId||(teacherId===null?data.mandateId!==null:!isUuid(data.mandateId)))throw new Error("Résultat non confirmé. Actualisez le mandat.");
}
