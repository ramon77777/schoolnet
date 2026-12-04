import {supabase} from "@/lib/supabaseClient";
import {isTeacherOfficialAveragesCatalog,type TeacherOfficialAveragesCatalog} from "@/features/teacher/lib/teacherOfficialAveragesCatalogModel";
import {isTeacherOfficialSubjectAverages,type TeacherOfficialSubjectAverages} from "@/features/teacher/lib/teacherOfficialAveragesModel";
import {isUuid,isRecord,validDraftScope,isDraftRead,isDraftRoster,isCoordinationPreview,isPrincipalClasses,type DraftScope,type DraftRead,type DraftRoster,type CoordinationPreview,type PrincipalClass} from "./pedagogicalBulletinDraftModel";
function args(s:DraftScope){if(!validDraftScope(s))throw new Error("Périmètre invalide.");return {p_school_id:s.schoolId,p_period_id:s.periodId,p_class_id:s.classId};}
function studentArg(s:string){if(!isUuid(s))throw new Error("Élève invalide.");return {p_student_id:s};}
function subjectArg(s:string|null){if(s!==null&&!isUuid(s))throw new Error("Matière invalide.");return {p_subject_id:s};}
export async function readDraftTeacherCatalog():Promise<TeacherOfficialAveragesCatalog>{
 // Explicitly bypass the legacy browser fixture; these controls are connected to the real server.
 const {data,error}=await supabase.rpc("schoolnet_teacher_official_averages_catalog");
 if(error)throw error;
 if(!isTeacherOfficialAveragesCatalog(data))throw new Error("Catalogue non conforme.");
 return data;
}
export async function readPrincipalClasses():Promise<PrincipalClass[]>{
 const {data,error}=await supabase.rpc("schoolnet_teacher_principal_classes");
 if(error)throw error;
 if(!isPrincipalClasses(data))throw new Error("Mandats non conformes.");
 return data;
}
export async function readSubjectRoster(s:DraftScope,subject:string):Promise<TeacherOfficialSubjectAverages>{
 const {data,error}=await supabase.rpc("schoolnet_teacher_official_subject_averages",{...args(s),...subjectArg(subject)});
 if(error)throw error;
 if(!isTeacherOfficialSubjectAverages(data,{...s,subjectId:subject})||data.schoolYearId!==s.schoolYearId)throw new Error("Résultats hors périmètre.");
 return data;
}
export async function readOwnDraft(s:DraftScope,student:string,subject:string|null):Promise<DraftRead>{
 const {data,error}=await supabase.rpc("schoolnet_bulletin_draft_current",{...args(s),...studentArg(student),...subjectArg(subject)});
 if(error)throw error;
 if(!isDraftRead(data,s,student,subject))throw new Error("Brouillon hors périmètre.");
 return data;
}
export async function saveOwnDraft(s:DraftScope,student:string,subject:string|null,expected:string|null,body:string):Promise<void>{
 if((expected!==null&&!isUuid(expected))||body.trim().length<1||body.trim().length>1000)throw new Error("Appréciation invalide.");
 const {data,error}=await supabase.rpc("schoolnet_bulletin_save_draft",{...args(s),...studentArg(student),...subjectArg(subject),p_expected_id:expected,p_body:body.trim()});
 if(error)throw error;
 if(!isRecord(data)||Object.keys(data).length!==1||!isUuid(data.id))throw new Error("Enregistrement non confirmé.");
}
export async function readCoordinationRoster(s:DraftScope):Promise<DraftRoster>{
 const {data,error}=await supabase.rpc("schoolnet_bulletin_coordination_roster",args(s));
 if(error)throw error;
 if(!isDraftRoster(data,s))throw new Error("Liste hors périmètre.");
 return data;
}
export async function readCoordinationPreview(s:DraftScope,student:string):Promise<CoordinationPreview>{
 const {data,error}=await supabase.rpc("schoolnet_bulletin_coordination_preview",{...args(s),...studentArg(student)});
 if(error)throw error;
 if(!isCoordinationPreview(data,s,student))throw new Error("Aperçu hors périmètre.");
 return data;
}
