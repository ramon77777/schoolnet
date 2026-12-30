import {supabase} from "@/lib/supabaseClient";
import {validDraftScope,isRecord,isUuid} from "./pedagogicalBulletinDraftModel";
import {type PedagogicalScope,isDigest} from "./r25OperationalModel";
import {operationalR25Enabled,operationalError} from "./r25OperationalApi";
import {parseDocument,documentCommand,type DocumentRead} from "./r25OperationalDocumentModel";

function args(s:PedagogicalScope){
 if(!operationalR25Enabled()||!validDraftScope(s)||!isUuid(s.studentId))throw Error("R25_DOCUMENT_SCOPE");
 return {p_school:s.schoolId,p_year:s.schoolYearId,p_class:s.classId,p_period:s.periodId,p_student:s.studentId};
}
export async function readOperationalDocument(s:PedagogicalScope,signal:AbortSignal):Promise<DocumentRead>{
 const {data,error}=await supabase.rpc("schoolnet_r25_operational_document",{...args(s),p_action:"read"}).abortSignal(signal);
 if(error)throw error;return parseDocument(data,s);
}
export async function writeOperationalDocument(r:DocumentRead,role:"principal"|"admin",action:"propose_council"|"freeze",payload:unknown,signal:AbortSignal){
 const {data,error}=await supabase.rpc("schoolnet_r25_operational_document",{...args(r.scope),...documentCommand(r,role,action,payload)}).abortSignal(signal);
 if(error)throw error;if(!isRecord(data)||data.action!==action||data.dossierId!==r.dossierId||!isUuid(data.eventId))throw Error("R25_RESULT_UNCONFIRMED");
}
export async function downloadOperationalPdf(r:DocumentRead,actorId:string,signal:AbortSignal):Promise<Blob>{
 args(r.scope);
 if(r.state!=="frozen"||!isUuid(r.snapshotId)||!isUuid(actorId))throw Error("R25_DOCUMENT_SCOPE");
 const {data:before,error:be}=await supabase.auth.getUser();
 if(be||before.user?.id!==actorId||signal.aborted)throw Error("R25_ACTOR");
 const {data,error,response}=await supabase.functions.invoke("schoolnet-r25-pdf-preparation/operational",{body:{...r.scope,snapshotId:r.snapshotId},signal});
 if(error)throw error;
 const {data:after,error:ae}=await supabase.auth.getUser();
 if(ae||after.user?.id!==actorId||signal.aborted||!(data instanceof Blob)||data.type!=="application/pdf"||data.size<500||data.size>1048576)throw Error("R25_PDF_INVALID");
 const sha=response?.headers.get("x-schoolnet-sha256");
 if(!isDigest(sha))throw Error("R25_PDF_INVALID");
 const raw=await data.arrayBuffer();
 const got=Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",raw)),b=>b.toString(16).padStart(2,"0")).join("");
 if(got!==sha||new TextDecoder().decode(raw.slice(0,5))!=="%PDF-")throw Error("R25_PDF_INVALID");
 return new Blob([raw],{type:"application/pdf"});
}
export function documentError(e:unknown){
 const error=e as {message?:string;code?:string};
 if(error.message?.includes("APPROVED_SOURCE_CHANGED"))return "La source pédagogique a changé après approbation. Le PDF est bloqué.";
 if(error.message?.includes("R25_DOCUMENT_REQUIREMENTS"))return "Le classement, le conseil ou l’assiduité ne permettent pas encore la validation.";
 if(error.message?.includes("R25_CONFIRMATION_REQUIRED"))return "Confirmez l’identité et, le cas échéant, l’absence de données d’assiduité.";
 return operationalError(e);
}
