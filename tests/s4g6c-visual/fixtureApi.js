// Synthetic UI transport. Never import this from src. No network or credentials.
// It exercises real UI models; it is not a substitute for the SQL/Edge recipes.
import {accounts} from "./fixtureAuth.jsx";
import {allowedViewer,parseControls,parseDocuments,planPublication,validateCommandResult} from "@/features/official-documents/lib/hostedPublicationModel";
const labels={schoolName:"Collège Test Code Auto",schoolYear:"2026-2027",className:"6e A",periodName:"Premier trimestre",specimen:true};
const caseId="00000000-0000-4000-8000-000000000010";
const origin="http://127.0.0.1:5176";
const copy=v=>structuredClone(v);
const abort=signal=>{if(signal.aborted)throw Error("SESSION_CHANGED")};
const check=(viewer,role,signal)=>{abort(signal);if(!canOpenPublicationPilot(viewer,role))throw Error("PILOT_UNAVAILABLE")};
const is=(viewer,key)=>viewer.id===accounts[key].id;
const state={authorization:null,request:null,publication:null};
function makePdf(){
 // Self-contained valid one-page ASCII PDF with accurate xref offsets.
 const stream="BT /F1 22 Tf 56 760 Td (SCHOOLNET - SPECIMEN FICTIF) Tj 0 -36 Td /F1 12 Tf (Laboratoire visuel uniquement - aucune donnee reelle) Tj 0 -24 Td (Revision 3 - non officiel) Tj ET\n";
 const objects=["<< /Type /Catalog /Pages 2 0 R >>","<< /Type /Pages /Kids [3 0 R] /Count 1 >>","<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>","<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>","<< /Length "+stream.length+" >>\nstream\n"+stream+"endstream"];
 let text="%PDF-1.4\n",offsets=[0];
 objects.forEach((o,i)=>{offsets.push(text.length);text+=(i+1)+" 0 obj\n"+o+"\nendobj\n"});
 const xref=text.length;text+="xref\n0 "+offsets.length+"\n0000000000 65535 f \n"+offsets.slice(1).map(x=>String(x).padStart(10,"0")+" 00000 n \n").join("")+"trailer\n<< /Size "+offsets.length+" /Root 1 0 R >>\nstartxref\n"+xref+"\n%%EOF\n";
 return new TextEncoder().encode(text);
}
const bytes=makePdf();
async function sha(){return Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",bytes)),x=>x.toString(16).padStart(2,"0")).join("")}
export function canOpenPublicationPilot(user,role){
 return import.meta.env.DEV&&window.location.origin===origin&&allowedViewer(user,role)&&Object.values(accounts).some(a=>a.id===user.id&&a.role===user.role);
}
export async function readPublicationControls(viewer,signal){
 check(viewer,"school_admin",signal);
 if(is(viewer,"otherAdmin"))return parseControls({available:false});
 const hash=await sha();abort(signal);
 return parseControls({available:true,...labels,caseId,version:11,revision:3,state:"approved",
 capabilities:{authorize:is(viewer,"authorizer"),request:is(viewer,"publisher"),finalize:is(viewer,"approver"),withdraw:is(viewer,"publisher")},
 document:{sha256:hash,bytes:bytes.length},...copy(state)});
}
export async function executePublication(viewer,shown,action,reason,signal){
 const key=crypto.randomUUID(),planned=planPublication(shown,action,reason,key,Date.now());
 const latest=await readPublicationControls(viewer,signal);
 if(!latest.available)throw Error("CONTROLS_CHANGED");
 const cmd=planPublication(latest,action,reason,key,Date.now());
 if(JSON.stringify(cmd)!==JSON.stringify(planned))throw Error("CONTROLS_CHANGED");
 abort(signal);
 const id=crypto.randomUUID(),revision=3,version=11;
 let response;
 if(action==="authorize"||action==="cancel"){
  state.authorization={eventId:id,status:cmd.expectedStatus,version,revision,sha256:latest.document.sha256};state.request=null;
  response={eventId:id,caseId,caseVersion:version,documentRevision:revision,status:cmd.expectedStatus,sha256:latest.document.sha256,replayed:false,publicationEnabled:false};
 }else if(action==="request"){
  const expiresAt=new Date(Date.now()+86400000).toISOString();
  state.request={requestId:id,expiresAt,current:true};
  response={requestId:id,caseId,authorizationEventId:state.authorization.eventId,version,revision,expiresAt,status:cmd.expectedStatus,replayed:false,publicationEnabled:false};
 }else{
  state.publication={eventId:id,status:cmd.expectedStatus,version,revision,currentRevision:true};
  response={caseId,eventId:id,revision,status:cmd.expectedStatus,replayed:false,...(action==="finalize"?{recipientAccessRequiresVerification:true}:{familyAccessEnabled:false})};
 }
 validateCommandResult(response,cmd);
}
export async function readPublishedDocuments(viewer,role,signal){
 check(viewer,role,signal);
 if(!(is(viewer,"parent")||is(viewer,"student"))||state.publication?.status!=="published_specimen")return parseDocuments([]);
 return parseDocuments([{...labels,caseId,publicationId:state.publication.eventId,revision:3,bytes:bytes.length}]);
}
export async function downloadPublishedDocument(viewer,role,doc,signal){
 const rows=await readPublishedDocuments(viewer,role,signal);
 if(JSON.stringify(rows[0])!==JSON.stringify(doc))throw Error("CONTROLS_CHANGED");
 const before=await sha();const buffer=bytes.slice().buffer;
 const after=Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",buffer)),x=>x.toString(16).padStart(2,"0")).join("");
 abort(signal);if(before!==after||!isPdf(buffer))throw Error("PDF_INVALID");
 const current=await readPublishedDocuments(viewer,role,signal);
 if(JSON.stringify(current[0])!==JSON.stringify(doc))throw Error("CONTROLS_CHANGED");
 return new Blob([buffer],{type:"application/pdf"});
}
function isPdf(buffer){return new TextDecoder().decode(buffer.slice(0,5))==="%PDF-"}
export function publicationUiError(error){
 return error?.message==="CONTROLS_CHANGED"||error?.message==="ACTION_NOT_AVAILABLE"?"Le bulletin ou les autorisations ont changé. Consultez l’état actualisé avant de continuer.":"Opération de laboratoire non confirmée. Vérifiez l’état.";
}
