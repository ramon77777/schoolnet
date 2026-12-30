import {supabase} from "@/lib/supabaseClient";
import {DOCUMENTS_RELEASED} from "../lib/documentsRelease";
export type Mode="TEST"|"REAL";
export type Role="school_admin"|"parent"|"student";
export type Scope={school_id:string;school_name:string;year_id:string;year_name:string;mode:Mode;version:number|null;signer_title:string|null};
export type Enrollment={enrollment_id:string;enrollment_number:string;student_name:string;school_name:string;school_year:string;class_name:string;mode:Mode;template_ready:boolean};
export type RequestState="submitted"|"issued"|"rejected"|"revoked";
export type DocumentRequest={id:string;school_id:string;school_name:string;school_year_id:string;year_name:string;student_name:string;state:RequestState;mode:Mode;template_version:number;requested_at:string;decision_reason:string|null;number:string|null;sha256:string|null;size_bytes:number|null};
export type Context={role:Role;scopes:Scope[];enrollments:Enrollment[]};
export type Event={action:string;at:string;actor:string|null};
const object=(v:unknown):v is Record<string,unknown>=>!!v&&typeof v==="object"&&!Array.isArray(v);
const uuid=(v:unknown)=>typeof v==="string"&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(v);
const mode=(v:unknown)=>v==="TEST"||v==="REAL";
const request=(v:unknown):v is DocumentRequest=>object(v)&&uuid(v.id)&&uuid(v.school_id)&&typeof v.student_name==="string"&&typeof v.school_name==="string"&&mode(v.mode)&&["submitted","issued","rejected","revoked"].includes(String(v.state))&&Number.isInteger(v.template_version);
async function rpc<T>(name:string,args:Record<string,unknown>={}):Promise<T>{
 if(!DOCUMENTS_RELEASED)throw Error("Module non ouvert.");
 const {data,error}=await supabase.rpc(name,args);
 if(error)throw error;if(data===null||data===undefined)throw Error("Réponse non confirmée.");
 return data as T;
}
export async function context(offset=0):Promise<Context>{
 const d=await rpc<Context>("schoolnet_s8_context",{p_offset:offset});
 if(!object(d)||!["school_admin","parent","student"].includes(d.role)||!Array.isArray(d.scopes)||!Array.isArray(d.enrollments)||!d.scopes.every(s=>uuid(s.school_id)&&uuid(s.year_id)&&mode(s.mode))||!d.enrollments.every(e=>uuid(e.enrollment_id)&&mode(e.mode)&&typeof e.student_name==="string"))throw Error("Périmètre non confirmé.");
 return d;
}
export async function list(offset=0):Promise<DocumentRequest[]>{
 const d=await rpc<{rows:unknown[]}>("schoolnet_s8_list",{p_school:null,p_offset:offset});
 if(!object(d)||!Array.isArray(d.rows)||!d.rows.every(request))throw Error("Dossiers non confirmés.");
 return d.rows;
}
export async function template(s:Scope,title:string,reference:string){return rpc<{id:string;version:number}>("schoolnet_s8_template",{p_school:s.school_id,p_year:s.year_id,p_mode:s.mode,p_expected:s.version??0,p_title:title,p_reference:reference});}
export async function submit(id:string,enrollment:string){
 const d=await rpc<unknown>("schoolnet_s8_request",{p_id:id,p_enrollment:enrollment});if(!request(d))throw Error("Demande non confirmée.");return d;
}
export async function review(id:string,action:"issue"|"reject"|"revoke",reason:string|null){
 const d=await rpc<unknown>("schoolnet_s8_review",{p_id:id,p_action:action,p_confirmed:true,p_reason:reason});if(!request(d)||d.id!==id)throw Error("Décision non confirmée.");return d;
}
export async function history(id:string):Promise<Event[]>{
 const d=await rpc<Event[]>("schoolnet_s8_history",{p_id:id});if(!Array.isArray(d)||!d.every(e=>typeof e.action==="string"&&typeof e.at==="string"))throw Error("Historique non confirmé.");return d;
}
export async function checkFrozenPdf(encoded:string,size:number,sha:string):Promise<Blob>{
 if(!Number.isInteger(size)||size<500||size>131072||!/^[0-9a-f]{64}$/.test(sha)||typeof encoded!=="string"||encoded.length>180000)throw Error("Intégrité non confirmée.");
 const raw=atob(encoded);if(raw.length!==size||!raw.startsWith("%PDF-1.4")||!raw.endsWith("%%EOF\n"))throw Error("Intégrité non confirmée.");
 const bytes=Uint8Array.from(raw,c=>c.charCodeAt(0));const digest=await crypto.subtle.digest("SHA-256",bytes.buffer);
 const hash=Array.from(new Uint8Array(digest),b=>b.toString(16).padStart(2,"0")).join("");
 if(hash!==sha)throw Error("Intégrité non confirmée.");return new Blob([bytes.buffer],{type:"application/pdf"});
}
export async function download(r:DocumentRequest){
 const d=await rpc<{number:string;sha256:string;size_bytes:number;pdf_base64:string}>("schoolnet_s8_download",{p_id:r.id});
 if(!object(d)||d.number!==r.number||d.sha256!==r.sha256||d.size_bytes!==r.size_bytes||!/^ATT-(TEST|SCOL)-\d{10}$/.test(d.number))throw Error("Document non confirmé.");
 return {blob:await checkFrozenPdf(d.pdf_base64,d.size_bytes,d.sha256),filename:d.number+".pdf"};
}
export type VerifyResult={status:"unknown"|"valid"|"revoked"|"unavailable";mode?:Mode};
export async function verify(token:string):Promise<VerifyResult>{
 if(!/^[0-9a-f]{64}$/.test(token))throw Error("Jeton invalide.");
 const d=await rpc<VerifyResult>("schoolnet_s8_verify",{p_token:token});
 if(!object(d)||!["unknown","valid","revoked","unavailable"].includes(d.status)||(d.status!=="unknown"&&!mode(d.mode))||Object.keys(d).some(k=>k!=="status"&&k!=="mode"))throw Error("Vérification non confirmée.");
 return d;
}
export function documentError(e:unknown){if(object(e)&&e.code==="42501")return "Accès refusé ou périmètre documentaire fermé.";if(object(e)&&e.code==="PT409")return "Le dossier a changé ou son état ne permet pas cette action. Actualisez.";if(object(e)&&e.code==="22023")return "Données ou confirmation invalides.";return "Le serveur n’a pas confirmé l’opération. Actualisez avant de recommencer.";}
