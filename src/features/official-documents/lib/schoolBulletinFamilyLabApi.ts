import { supabase } from "@/lib/supabaseClient";
import { isS4D3LLocalLab, isS4D3LLabRequested } from "./schoolBulletinLocalLabGuard";
import type { LabCaseState, LabTransitionResult } from "./schoolBulletinLocalLabApi";

// S4-D.8: the browser handles ONLY local PostgREST JWTs and ephemeral PDF bytes.
// No Storage path, service_role, signed URL, or production data can be used.
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const hash=/^[0-9a-f]{64}$/;
const gateway="http://127.0.0.1:55977";
const object=(v:unknown):v is Record<string,unknown> =>
  v!==null && typeof v==="object" && !Array.isArray(v);
const validUuid=(value:unknown):value is string =>
  typeof value==="string"&&uuid.test(value);
const int=(value:unknown):value is number =>
  typeof value==="number"&&Number.isSafeInteger(value)&&value>=1;
const optionalDate=(value:unknown):value is string|null =>
  value===null||(typeof value==="string"&&Number.isFinite(Date.parse(value)));
const isHash=(value:unknown):value is string =>
  typeof value==="string"&&hash.test(value);

export type LabReaderRole="parent"|"student";
export type LabActualViewer={id:string;role:string;isDemo?:boolean};
export type LabFamilyDocument={
  caseId:string;studentId:string;studentName:string;
  schoolId:string;schoolYearId:string;classId:string;periodId:string;
  documentRevision:number;documentStatus:"published";
  publishedAt:string;pdfSha256:string;bytes:number;
};
export type LabAdminControls={
  caseId:string;schoolId:string;state:LabCaseState;version:number;
  documentRevision:number;pdfPrepared:boolean;
  canPrepare:boolean;canPublish:boolean;canWithdraw:boolean;
  publishedAt:string|null;withdrawnAt:string|null;
};

export function isS4D8LocalLabEnabled():boolean {
  return typeof window!=="undefined" &&
    isS4D3LLocalLab({
      dev:import.meta.env.DEV,
      explicitLabOptIn:import.meta.env.VITE_SCHOOLNET_S4D3L_LAB,
      locationHostname:window.location.hostname,
      supabaseUrl:String(import.meta.env.VITE_SUPABASE_URL??""),
    }) && isS4D3LLabRequested(import.meta.env.DEV,window.location.search);
}

function requireLocalRole(viewer:LabActualViewer|null,roles:string[]):void {
  if(!isS4D8LocalLabEnabled()||!viewer||viewer.isDemo!==false||
    !validUuid(viewer.id)||!roles.includes(viewer.role)){
    throw new Error("Laboratoire V2 indisponible : accès fictif local obligatoire.");
  }
}
function assertFamilyDocument(value:unknown):value is LabFamilyDocument {
  if(!object(value))return false;
  return ["caseId","studentId","schoolId","schoolYearId","classId","periodId"]
    .every(k=>validUuid(value[k])) &&
    typeof value.studentName==="string"&&value.studentName.length>0&&
    value.studentName.length<=180 &&
    int(value.documentRevision)&&value.documentRevision<=50 &&
    value.documentStatus==="published" &&
    typeof value.publishedAt==="string"&&Number.isFinite(Date.parse(value.publishedAt))&&
    isHash(value.pdfSha256)&&int(value.bytes)&&value.bytes<=1048576;
}

export async function readS4D8FamilyDocuments(
  viewer:LabActualViewer|null,
):Promise<LabFamilyDocument[]>{
  requireLocalRole(viewer,["parent","student"]);
  const {data,error}=await supabase.rpc("schoolnet_v8_s4d8_my_documents");
  if(error)throw error;
  if(!object(data)||data.viewerRole!==viewer!.role||
    !Array.isArray(data.documents)||data.documents.length>200||
    !data.documents.every(assertFamilyDocument)){
    throw new Error("Liste des bulletins non conforme au serveur.");
  }
  const cases=new Set((data.documents as LabFamilyDocument[]).map(d=>d.caseId));
  if(cases.size!==data.documents.length){
    throw new Error("Doublon de bulletin dans la réponse serveur.");
  }
  return data.documents as LabFamilyDocument[];
}

export async function readS4D8AdminControls(
  viewer:LabActualViewer|null,caseId:string,
):Promise<LabAdminControls>{
  requireLocalRole(viewer,["school_admin"]);
  if(!validUuid(caseId))throw new Error("Dossier de bulletin invalide.");
  const {data,error}=await supabase.rpc("schoolnet_v8_s4d8_admin_controls",{
    p_case_id:caseId,
  });
  if(error)throw error;
  const states=["draft","submitted","correction_requested","refused","approved",
    "authorized_for_publication","published","withdrawn"];
  if(!object(data)||data.caseId!==caseId||!validUuid(data.schoolId)||
    !states.includes(String(data.state))||!int(data.version)||
    !int(data.documentRevision)||data.documentRevision>50||
    typeof data.pdfPrepared!=="boolean"||
    typeof data.canPrepare!=="boolean"||
    typeof data.canPublish!=="boolean"||
    typeof data.canWithdraw!=="boolean"||
    !optionalDate(data.publishedAt)||!optionalDate(data.withdrawnAt)){
    throw new Error("État de publication local non conforme au serveur.");
  }
  return data as LabAdminControls;
}

export async function transitionS4D8Publication(
  viewer:LabActualViewer|null,caseId:string,version:number,
  action:"publication_executed"|"publication_revoked",reason:string|null,
):Promise<LabTransitionResult>{
  requireLocalRole(viewer,["school_admin"]);
  if(!validUuid(caseId)||!int(version))throw new Error("Dossier ou version invalide.");
  if(action==="publication_revoked"&&
      (!reason||reason.trim().length<5||reason.trim().length>2000)){
    throw new Error("Motif de retrait obligatoire (5 à 2 000 caractères).");
  }
  const {data,error}=await supabase.rpc("schoolnet_v8_s4d7_publication_transition",{
    p_case_id:caseId,p_action:action,p_expected_version:version,
    p_idempotency_key:crypto.randomUUID(),
    p_reason:action==="publication_revoked"?reason!.trim():null,
  });
  if(error)throw error;
  const state=action==="publication_executed"?"published":"withdrawn";
  if(!object(data)||data.caseId!==caseId||data.state!==state||
    !int(data.version)||data.version!==version+1||
    typeof data.replayed!=="boolean"){
    throw new Error("Publication non confirmée par le serveur.");
  }
  return data as LabTransitionResult;
}

async function verifiedLocalJWT(viewer:LabActualViewer):Promise<string>{
  const {data:userResult,error:userError}=await supabase.auth.getUser();
  if(userError||userResult.user?.id!==viewer.id)throw new Error("Session expirée ou non vérifiée.");
  const {data,error}=await supabase.auth.getSession();
  if(error||!data.session?.access_token||data.session.user.id!==viewer.id){
    throw new Error("Session fictive locale indisponible.");
  }
  return data.session.access_token;
}

export async function prepareS4D8LabPdf(
  viewer:LabActualViewer|null,caseId:string,
):Promise<void>{
  requireLocalRole(viewer,["school_admin"]);
  if(!validUuid(caseId))throw new Error("Identifiant de dossier invalide.");
  const token=await verifiedLocalJWT(viewer!);
  const response=await fetch(gateway+"/v8/s4d8/prepare/"+caseId,{
    method:"POST",mode:"cors",cache:"no-store",credentials:"omit",
    headers:{"Authorization":"Bearer "+token},
  });
  if(!response.ok)throw new Error(
    "Préparation PDF refusée : habilitation ou passerelle locale indisponible.");
  const data:unknown=await response.json();
  if(!object(data)||data.caseId!==caseId||data.pdfPrepared!==true){
    throw new Error("PDF privé non confirmé par la passerelle locale.");
  }
}

export async function downloadS4D8LabPdf(
 viewer:LabActualViewer|null,doc:LabFamilyDocument,
):Promise<Blob>{
  requireLocalRole(viewer,["parent","student"]);
  if(!assertFamilyDocument(doc))throw new Error("Document non conforme.");
  const token=await verifiedLocalJWT(viewer!);
  // Revalidate the JWT and published status with PostgreSQL before fetching bytes.
  const {data,error}=await supabase.rpc("schoolnet_v8_s4d7_read_document",{
    p_case_id:doc.caseId,
  });
  if(error||!object(data)||data.caseId!==doc.caseId||
     data.documentStatus!=="published"||data.documentRevision!==doc.documentRevision||
     data.pdfSha256!==doc.pdfSha256){
    throw new Error("Bulletin retiré, modifié ou non autorisé.");
  }
  const response=await fetch(gateway+"/v8/s4d7/bulletin/"+doc.caseId,{
    method:"GET",mode:"cors",cache:"no-store",credentials:"omit",
    headers:{"Authorization":"Bearer "+token},
  });
  if(!response.ok||!(response.headers.get("content-type")||"").includes("application/pdf")){
    throw new Error("Téléchargement indisponible : accès ou passerelle locale refusé.");
  }
  const bytes=await response.arrayBuffer();
  if(bytes.byteLength!==doc.bytes||bytes.byteLength>1048576){
    throw new Error("Le PDF ne correspond pas aux métadonnées vérifiées.");
  }
  const first=new Uint8Array(bytes.slice(0,5));
  if(first[0]!==37||first[1]!==80||first[2]!==68||first[3]!==70||first[4]!==45)
    throw new Error("Format PDF invalide.");
  const digest=new Uint8Array(await crypto.subtle.digest("SHA-256",bytes));
  const hex=Array.from(digest).map(x=>x.toString(16).padStart(2,"0")).join("");
  if(hex!==doc.pdfSha256)throw new Error("Échec de l'intégrité SHA-256 du PDF.");
  return new Blob([bytes],{type:"application/pdf"});
}
export function s4d8LabError(error:unknown):string {
  void error; // Deliberately never disclose SQL errors or private paths to the browser.
  // No underlying SQL response or private file path in a browser error.
  return "Action impossible ou droits modifiés. Actualisez la liste et vérifiez le laboratoire local.";
}
