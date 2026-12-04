import {supabase} from "@/lib/supabaseClient";
import {isHostedPilot} from "./pedagogicalBulletinPilotApi";
import {type DraftScope,isUuid} from "./pedagogicalBulletinDraftModel";
import {type PedagogicalCase} from "./pedagogicalBulletinLabModel";
import {isHostedPdfControls,type HostedPdfControls} from "./hostedBulletinPdfModel";
export async function readHostedPdfControls(scope:DraftScope,studentId:string,row:PedagogicalCase){
 if(!isHostedPilot(scope,studentId)||!isUuid(row.caseId))throw Error("Périmètre pilote indisponible.");
 const {data,error}=await supabase.rpc("schoolnet_bulletin_v2_pilot_pdf_controls",{p_case_id:row.caseId,p_expected_version:row.version});
 if(error)throw error;
 if(!isHostedPdfControls(data,row))throw Error("Dossier modifié.");
 return data;
}
export async function performHostedPdf(scope:DraftScope,studentId:string,row:PedagogicalCase,controls:HostedPdfControls,action:"prepare"|"preview"|"visa"):Promise<Blob|null>{
 if(!isHostedPilot(scope,studentId)||!isHostedPdfControls(controls,row))throw Error("Périmètre ou version invalide.");
 const allowed={prepare:controls.canPrepare,preview:controls.canPreview,visa:controls.canVisa}[action];
 if(!allowed||action!=="prepare"&&!controls.pdf)throw Error("Action non autorisée.");
 const {data:before,error:be}=await supabase.auth.getUser();
 if(be||!before.user||before.user.id!=="616cd60a-5d06-4451-8e85-9fcc583f2774")throw Error("Session non autorisée.");
 const {data,error}=await supabase.functions.invoke("schoolnet-pilot-bulletin-pdf",{body:{action,caseId:row.caseId,version:row.version,...(row.documentRevision>=2?{format:"SCHOOLNET_PROFESSIONAL_A4_V1"}:{}),...(action==="prepare"?{}:{sha256:controls.pdf!.sha256,bytes:controls.pdf!.bytes})}});
 if(error)throw error;
 const {data:after,error:ae}=await supabase.auth.getUser();
 if(ae||after.user?.id!==before.user.id)throw Error("Session modifiée.");
 if(action==="preview"){
  if(!(data instanceof Blob)||data.type!=="application/pdf"||data.size!==controls.pdf!.bytes||data.size>1048576)throw Error("PDF non conforme.");
  const bytes=await data.arrayBuffer();
  const digest=Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",bytes))).map(b=>b.toString(16).padStart(2,"0")).join("");
  if(digest!==controls.pdf!.sha256||new TextDecoder().decode(bytes.slice(0,5))!=="%PDF-")throw Error("Intégrité PDF non confirmée.");
  return new Blob([bytes],{type:"application/pdf"});
 }
 if(!data||data.caseId!==row.caseId||data.version!==row.version||action==="prepare"&&data.pdfPrepared!==true
 ||action==="visa"&&(typeof data.visaAt!=="string"||!Number.isFinite(Date.parse(data.visaAt))))throw Error("Opération non confirmée.");
 return null;
}
