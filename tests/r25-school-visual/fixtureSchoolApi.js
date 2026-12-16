// Pure browser fixture; all authorization here is synthetic. Production
// transport is forbidden by the dev harness. Actual models remain in use.
import {id,accounts} from "./fixtureAuth.jsx";
import {revisionFixture} from "../r25/revision-ui-fixture.mjs";
import {allowedR25Viewer,parseSchools,parseConfig,parseOperatorPage,parseOperatorControls,R25_ACTIONS,operatorCommand,parseOperatorResult,sameOperatorControls,parsePdfStatus,pdfPreparationCommand,samePdfStatus,parsePdfMutation,pedPdfEntry} from "@/features/official-documents/lib/r25PublicationUiModel";
import {parsePedPage,parsePedDetail,parsePedRevision,attachPedRevision,samePedDetail,pedCommand,parsePedMutation} from "@/features/official-documents/lib/r25PedagogicalModel";
const origin="http://127.0.0.1:5178",date="2099-12-10T12:00:00Z",school={id:id(1),code:"QA-A",name:"Collège fictif SCHOOLNET",status:"active"};
const copy=x=>structuredClone(x),deny=(message="CONTROLS_CHANGED")=>{throw Error(message);};
const is=(v,k)=>v.id===accounts[k].id;
const caps=(...actions)=>Object.fromEntries(R25_ACTIONS.map(a=>[a,actions.includes(a)]));
function makePdf(){
 const stream="BT /F1 22 Tf 50 760 Td (SCHOOLNET - SPECIMEN FICTIF) Tj 0 -35 Td /F1 12 Tf (Recette locale, aucune donnee reelle) Tj ET\n";
 const objects=["<< /Type /Catalog /Pages 2 0 R >>","<< /Type /Pages /Kids [3 0 R] /Count 1 >>","<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>","<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>","<< /Length "+stream.length+" >>\nstream\n"+stream+"endstream"];
 let out="%PDF-1.4\n",offsets=[0];
 objects.forEach((o,i)=>{offsets.push(out.length);out+=(i+1)+" 0 obj\n"+o+"\nendobj\n";});
 const xref=out.length;out+="xref\n0 "+offsets.length+"\n0000000000 65535 f \n"+offsets.slice(1).map(x=>String(x).padStart(10,"0")+" 00000 n \n").join("")+"trailer\n<< /Size "+offsets.length+" /Root 1 0 R >>\nstartxref\n"+xref+"\n%%EOF\n";
 return new TextEncoder().encode(out);
}
const bytes=makePdf(),digest=async()=>Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",bytes)),n=>n.toString(16).padStart(2,"0")).join("");
let state;
const pedScenario=s=>s.startsWith("ped-");
const newId=()=>id(state.next++);
function row(revision,mode){return {schoolId:school.id,caseId:id(7),bindingId:id(30+revision),mode,configurationVersion:1,caseVersion:3*revision,revision,studentName:"Élève fictif",className:"6e A",schoolYearName:"2026-2027",periodName:"Trimestre 1",specimenOnly:true};}
function setPdf(entry,prepared){state.pdf={caseId:entry.caseId,caseVersion:entry.caseVersion,artifactId:prepared?id(60):null,visaId:prepared?id(61):null,sha256:null,bytes:null,specimenOnly:true};}
function buildPed({status=state.pedStatus,selected=2}={}){
 const opts={selected,changed:state.scenario==="ped-stale",reopeningState:status==="approved"?state.reopening:"not_approved"};
 const f=revisionFixture("approver",status,2,opts);
 if(status==="approved"&&state.reopening==="authorized"){
  const history=f.raw.reopening.history[0];history.reason=state.reopenReason;history.authorizationId=state.reopenId;
 }
 if(["correction_requested","refused"].includes(status)&&state.reason)f.raw.events.at(-1).reason=state.reason;
 return f;
}
export function resetSchoolFixture(scenario){
 if(!["simple","advanced","stale","uncertain","ped-review","ped-stale","ped-refusal","ped-published","ped-abandon","ped-reopen","ped-pdf"].includes(scenario))deny("FIXTURE_UNKNOWN");
 const mode=scenario==="advanced"?"advanced":"simplified",revision=mode==="advanced"?2:1;
 state={scenario,mode,entry:row(revision,mode),status:"ready",latestPendingId:null,publicationId:null,writes:[],next:500,pedStatus:["ped-review","ped-stale","ped-refusal"].includes(scenario)?"submitted":"approved",reopening:scenario==="ped-published"?"withdraw_required":scenario==="ped-abandon"?"abandon_required":scenario==="ped-reopen"?"withdrawn":"unbound",reopenId:null,reopenReason:null,reason:null};
 setPdf(pedScenario(scenario)?buildPed().entry:state.entry,!pedScenario(scenario)&&scenario!=="simple");
}
export const schoolAudit=()=>copy({writes:state.writes,status:state.status,pdf:state.pdf,pedStatus:state.pedStatus,reopening:state.reopening});
export function concurrentSchoolEvent(){
 if(state.scenario!=="stale"||state.status!=="ready")deny();
 state.status="published";state.latestPendingId=newId();state.publicationId=newId();
}
export function canOpenR25Ui(v,role){return import.meta.env.DEV&&location.origin===origin&&role==="school_admin"&&allowedR25Viewer(v,role)&&Object.values(accounts).some(a=>a.id===v.id&&a.role===role);}
function requireSchool(v,s){if(s.aborted)deny("SESSION_CHANGED");if(!canOpenR25Ui(v,"school_admin"))deny("UNAVAILABLE");}
const exactSchool=x=>{if(x!==school.id)deny();};
const eligible=v=>state.mode==="simplified"?is(v,"approver"):["approver","authorizer","publisher"].some(k=>is(v,k));
export async function readR25Schools(v,role,s){requireSchool(v,s);if(role!=="school_admin")deny();return parseSchools([copy(school)]);}
export async function readR25Config(v,role,schoolId,s){requireSchool(v,s);exactSchool(schoolId);return {config:parseConfig({schoolId,configured:true,configurationId:id(40),version:1,mode:state.mode,configuredAt:date,canConfigure:false},schoolId,role),history:[]};}
export async function saveR25Config(){deny("UNAVAILABLE");}
export async function readR25OperatorPage(v,schoolId,after,s){
 requireSchool(v,s);exactSchool(schoolId);
 const rows=eligible(v)?[...(state.mode==="advanced"?[row(1,state.mode)]:[]),state.entry]:[];
 return parseOperatorPage(copy(rows.filter(r=>after===null||r.bindingId>after)),schoolId,after);
}
async function pdfStatus(entry){
 const p=copy(state.pdf);if(p.caseId!==entry.caseId||p.caseVersion!==entry.caseVersion)deny("PDF_INVALID");
 if(p.artifactId){p.sha256=await digest();p.bytes=bytes.length;}return parsePdfStatus(p,entry);
}
export async function readR25OperatorControls(v,entry,s){
 requireSchool(v,s);if(!eligible(v)||!(await readR25OperatorPage(v,entry.schoolId,null,s)).some(r=>JSON.stringify(r)===JSON.stringify(entry)))deny();
 const historical=entry.revision<state.entry.revision,status=historical?"withdrawn":state.status;
 const terminal=["published","withdrawn","abandoned"].includes(status);
 const proof=!terminal&&(await pdfStatus(state.entry)).visaId!==null;
 const actions=[];
 if(!historical){
  if(state.mode==="simplified"&&is(v,"approver")){
   if(proof&&["ready","cancelled"].includes(status))actions.push("publish");
   if(status==="published")actions.push("withdraw");
  }
  if(state.mode==="advanced"){
   if(is(v,"authorizer")&&proof&&["ready","cancelled"].includes(status))actions.push("authorize");
   if(is(v,"authorizer")&&status==="authorized")actions.push("cancel");
   if(is(v,"publisher")&&proof&&status==="authorized")actions.push("request");
   if(is(v,"approver")&&proof&&status==="requested")actions.push("finalize");
   if(is(v,"publisher")&&status==="published")actions.push("withdraw");
  }
 }
 const {studentName,className,schoolYearName,periodName,...core}=entry;void [studentName,className,schoolYearName,periodName];
 return parseOperatorControls({...core,configurationId:id(40),status,latestPendingId:historical?id(41):state.latestPendingId,publicationId:historical?id(42):state.publicationId,windowUntil:date,pendingUntil:["authorized","requested"].includes(status)?date:null,sha256:proof?await digest():null,bytes:proof?bytes.length:null,capabilities:caps(...actions)},entry);
}
export async function executeR25OperatorAction(v,entry,current,action,key,reason,s){
 requireSchool(v,s);operatorCommand(entry,current,action,key,reason);
 const fresh=await readR25OperatorControls(v,entry,s);if(!sameOperatorControls(current,fresh))deny();
 const command=operatorCommand(entry,fresh,action,key,reason),eventId=newId();
 if(action==="publish"||action==="finalize"){state.status="published";state.latestPendingId??=newId();state.publicationId=eventId;}
 else if(action==="withdraw"){state.status="withdrawn";state.publicationId=eventId;}
 else{state.status={authorize:"authorized",request:"requested",cancel:"cancelled"}[action];state.latestPendingId=eventId;}
 state.writes.push({endpoint:action,...command});
 const result=parseOperatorResult({bindingId:entry.bindingId,caseId:entry.caseId,eventId,action:action==="publish"||action==="finalize"?"published":action==="withdraw"?"withdrawn":action,replayed:false},entry,action);
 if(state.scenario==="uncertain")deny("PUBLICATION_UNCONFIRMED");
 return result;
}
async function checkPdf(v,entry,s,context){
 requireSchool(v,s);if(!is(v,"approver"))deny("SERVER_REFUSED");
 if(context){
  const d=await readR25PedDetail(v,context.entry,s),p=pedPdfEntry(context.entry,d,null);
  if(!p||!samePedDetail(d,context.detail)||p.caseVersion!==entry.caseVersion||p.caseId!==entry.caseId)deny("PDF_INVALID");
 }else if(entry.revision!==1||state.entry.bindingId!==entry.bindingId||["published","withdrawn"].includes(state.status))deny("SERVER_REFUSED");
}
export async function readR25PdfPreparation(v,entry,s,context){await checkPdf(v,entry,s,context);return pdfStatus(entry);}
export async function executeR25PdfPreparation(v,entry,current,action,s,context){
 await checkPdf(v,entry,s,context);
 const fresh=await pdfStatus(entry);if(!samePdfStatus(current,fresh))deny();
 const command=pdfPreparationCommand(entry,action,fresh);
 if(action==="prepare")state.pdf.artifactId=newId();else state.pdf.visaId=newId();
 const next=await pdfStatus(entry);
 const result=parsePdfMutation({...next,action:action==="prepare"?"register":"visa",replayed:false},entry,fresh,action);
 state.writes.push({endpoint:action,body:command});return result;
}
export async function previewR25PreparedPdf(v,entry,current,s,context){
 await checkPdf(v,entry,s,context);
 const fresh=await pdfStatus(entry);if(!samePdfStatus(current,fresh))deny();
 pdfPreparationCommand(entry,"preview",fresh);return new Blob([bytes],{type:"application/pdf"});
}
export async function readR25PedSchools(v,s){requireSchool(v,s);return parseSchools([copy(school)]);}
export async function readR25PedPage(v,schoolId,after,s){
 requireSchool(v,s);exactSchool(schoolId);
 return parsePedPage(is(v,"approver")&&pedScenario(state.scenario)&&after===null?[buildPed().entry]:[],schoolId,"approver",after);
}
export async function readR25PedDetail(v,entry,s){
 requireSchool(v,s);if(!is(v,"approver")||!pedScenario(state.scenario)||entry.scopeId!==buildPed().entry.scopeId)deny();
 const f=buildPed(),r=parsePedRevision(f.raw,entry,null);return attachPedRevision(parsePedDetail(f.detail,entry,r),r);
}
export async function readR25PedRevision(v,entry,current,revision,s){
 const fresh=await readR25PedDetail(v,entry,s);if(!samePedDetail(current,fresh)||revision!==1)deny();
 return parsePedRevision(buildPed({selected:revision}).raw,entry,revision);
}
export async function readR25PedAppreciation(){deny("UNAVAILABLE");}
export async function executeR25PedAction(v,entry,current,action,key,s){
 const d=await readR25PedDetail(v,entry,s);if(!samePedDetail(current,d))deny();
 const command=pedCommand(d,action,key),r=d.revision,common={scopeId:d.scopeId,caseId:d.caseId,replayed:false,specimenOnly:true};
 let result;
 if(action.kind==="approval_reopen"){
  state.reopenId=newId();state.reopenReason=action.reason;
  result={...common,documentRevision:r.documentRevision,caseVersion:r.caseVersion,authorizationId:state.reopenId,publicationState:r.reopening.state};
  state.reopening="authorized";
 }else if(action.kind==="revision_decide"||action.kind==="revision_approve"){
  state.pedStatus=action.kind==="revision_approve"?"approved":action.decision==="approval_refused"?"refused":"correction_requested";state.reason=action.reason??null;
  result={...common,state:state.pedStatus,version:r.caseVersion+1,documentRevision:r.documentRevision};
  if(state.pedStatus==="approved")setPdf({...entry,caseVersion:r.caseVersion+1},false);
 }else deny("UNAVAILABLE");
 parsePedMutation(result,d,action);state.writes.push(command);
}
export function r25UiError(e){
 if(e?.message==="CONTROLS_CHANGED")return "La configuration ou les droits ont changé. Actualisez les informations avant de continuer.";
 if(e?.message==="PUBLICATION_UNCONFIRMED")return "Résultat non confirmé. La commande a pu être enregistrée. Relisez l’état du dossier avant toute nouvelle action ; aucune relance automatique n’a été effectuée.";
 if(e?.message==="SERVER_REFUSED")return "Préparation indisponible pour ce dossier. Seul l’approbateur habilité d’un dossier valide peut y accéder.";
 return "Ce service R2.5 n’est pas encore disponible.";
}
// Gate lazily imports all workspaces. The bundler must resolve their named
// exports even though this school-only laboratory never opens those routes.
// Deny all out-of-scope operations explicitly; do not import real transport.
export async function readR25AdminSchools(){deny("UNAVAILABLE");}
export async function readR25AdminScopes(){deny("UNAVAILABLE");}
export async function readR25AdminOpening(){deny("UNAVAILABLE");}
export async function readR25AdminStudents(){deny("UNAVAILABLE");}
export async function readR25AdminStaff(){deny("UNAVAILABLE");}
export async function readR25AdminCircuit(){deny("UNAVAILABLE");}
export async function readR25AdminRecipients(){deny("UNAVAILABLE");}
export async function readR25AdminGrants(){deny("UNAVAILABLE");}
export async function executeR25Admin(){deny("UNAVAILABLE");}
export async function readR25Documents(){deny("UNAVAILABLE");}
export async function downloadR25Document(){deny("UNAVAILABLE");}
export const r25OperatorError=r25UiError,r25PdfPreparationError=r25UiError,r25AdminError=r25UiError;
resetSchoolFixture("simple");
