// Browser-only synthetic family transport. Real application contracts are
// used unchanged. Hosted authorization and actual Edge/Storage are tested
// separately by F3-A; this state is not a substitute for them.
import {allowedR25Viewer,parseDocuments,parseProof,sameDocument,sameProof} from "../../src/features/official-documents/lib/r25PublicationUiModel.ts";
export const id=n=>"a1000000-0000-4000-8000-"+String(n).padStart(12,"0");
export const accounts={
 parent:{id:id(70),role:"parent",label:"Parent de deux élèves fictifs"},
 student:{id:id(71),role:"student",label:"Élève A"},
 sibling:{id:id(72),role:"student",label:"Élève B"},
 unrelated:{id:id(73),role:"parent",label:"Parent sans lien autorisé"},
 otherStudent:{id:id(74),role:"student",label:"Élève sans autorisation"},
 admin:{id:id(75),role:"admin",label:"Super Admin fictif"},
 schoolAdmin:{id:id(76),role:"school_admin",label:"Administration fictive"},
 teacher:{id:id(77),role:"teacher",label:"Enseignant fictif"},
 demo:{id:id(78),role:"parent",isDemo:true,label:"Compte de démonstration"}
};
export const scenarios=["lifecycle","empty","expired","suspended","broken-link","corrupt","changed-proof","race","session-switch","invalid-list","limit"];
const copy=v=>structuredClone(v),date="2026-12-15T08:00:00Z";
const deny=(message="R25_FAMILY_UNAVAILABLE")=>{throw Error(message);};
const stop=signal=>{if(signal.aborted)deny("SESSION_CHANGED");};
export function pdfBytes(key,revision){
 if(!["A","B","C"].includes(key)||!Number.isInteger(revision)||revision<1||revision>50)deny("PDF_INVALID");
 const stream="BT /F1 22 Tf 50 760 Td (SCHOOLNET - SPECIMEN FICTIF) Tj 0 -35 Td /F1 12 Tf (Eleve "+key+" - Revision R"+revision+") Tj 0 -25 Td (Recette locale - aucune donnee reelle) Tj ET\n";
 const objects=["<< /Type /Catalog /Pages 2 0 R >>","<< /Type /Pages /Kids [3 0 R] /Count 1 >>","<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>","<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>","<< /Length "+stream.length+" >>\nstream\n"+stream+"endstream"];
 let out="%PDF-1.4\n",offsets=[0];objects.forEach((o,i)=>{offsets.push(out.length);out+=(i+1)+" 0 obj\n"+o+"\nendobj\n";});
 const xref=out.length;out+="xref\n0 "+offsets.length+"\n0000000000 65535 f \n"+offsets.slice(1).map(x=>String(x).padStart(10,"0")+" 00000 n \n").join("")+"trailer\n<< /Size "+offsets.length+" /Root 1 0 R >>\nstartxref\n"+xref+"\n%%EOF\n";
 return new TextEncoder().encode(out);
}
export const sha256=async bytes=>Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",bytes)),n=>n.toString(16).padStart(2,"0")).join("");
function record(key,revision,status,grants){
 const a=key==="A",b=key==="B",caseId=id(a?10:b?20:30),publicationId=id((a?100:b?200:300)+revision),bytes=pdfBytes(key,revision);
 return {key,status,grants:[...grants],expired:[],doc:{caseId,publicationId,revision,bytes:bytes.length,schoolName:"Collège fictif SCHOOLNET",schoolYearName:"2026-2027",className:a?"6e A":b?"5e B":"4e C",periodName:"Trimestre 1",studentName:"Élève fictif "+key,publishedAt:date,specimenOnly:true}};
}
let state;
export function resetFamilyFixture(scenario){
 if(!scenarios.includes(scenario))deny("FIXTURE_UNKNOWN");
 const parent=accounts.parent.id,student=accounts.student.id,sibling=accounts.sibling.id;
 state={scenario,rows:[record("A",1,"published",[parent,student]),record("A",2,"approved",[]),record("A",3,"approved",[]),record("B",2,"published",[parent,sibling]),record("C",1,"published",[])],link:true,suspended:false,reads:[],attempts:[],delivered:[],events:[],waiting:false,release:null};
 if(scenario==="empty")state.rows.forEach(r=>r.grants=[]);
 if(scenario==="expired")state.rows.forEach(r=>r.expired=[...r.grants]);
 if(scenario==="suspended")state.suspended=true;
 if(scenario==="broken-link")state.link=false;
 if(scenario==="limit")state.rows=[record("A",49,"withdrawn",[parent,student]),record("A",50,"published",[parent,student])];
}
export function familyAudit(){return copy({scenario:state.scenario,rows:state.rows,link:state.link,suspended:state.suspended,reads:state.reads,attempts:state.attempts,delivered:state.delivered,events:state.events,waiting:state.waiting});}
export function familyViewer(v,role){
 return ["parent","student"].includes(role)&&allowedR25Viewer(v,role)&&Object.values(accounts).some(a=>a.id===v.id&&a.role===role&&!a.isDemo);
}
function requireViewer(v,role,signal){stop(signal);if(!familyViewer(v,role))deny("UNAVAILABLE");}
function allowed(r,v,role){
 if(state.suspended||r.status!=="published"||!r.grants.includes(v.id)||r.expired.includes(v.id))return false;
 if(role==="parent")return state.link&&v.id===accounts.parent.id&&["A","B"].includes(r.key);
 return (r.key==="A"&&v.id===accounts.student.id)||(r.key==="B"&&v.id===accounts.sibling.id);
}
export async function familyList(v,role,signal){
 requireViewer(v,role,signal);state.reads.push({actor:v.id,role});
 const docs=state.rows.filter(r=>allowed(r,v,role)).map(r=>copy(r.doc));
 if(state.scenario==="invalid-list"&&docs.length)docs.push(copy(docs[0]));
 return parseDocuments(docs);
}
function find(v,role,doc){
 const r=state.rows.find(r=>sameDocument(r.doc,doc));
 if(!r||!allowed(r,v,role))deny();
 return r;
}
async function proof(v,role,doc){
 const r=find(v,role,doc),bytes=pdfBytes(r.key,doc.revision);
 return parseProof({caseId:doc.caseId,publicationId:doc.publicationId,revision:doc.revision,schoolId:id(1),schoolYearId:id(2),classId:id(r.key==="A"?3:4),periodId:id(5),sourceDigest:String(doc.revision).padStart(64,"0"),sha256:await sha256(bytes),bytes:bytes.length,fingerprint:"b".repeat(64),specimenOnly:true},doc);
}
function waitForRelease(owner,signal){
 return new Promise((resolve,reject)=>{
  const done=()=>{signal.removeEventListener("abort",abort);owner.release=null;owner.waiting=false;resolve();};
  const abort=()=>{signal.removeEventListener("abort",abort);owner.release=null;owner.waiting=false;reject(Error("SESSION_CHANGED"));};
  owner.waiting=true;owner.release=done;signal.addEventListener("abort",abort,{once:true});if(signal.aborted)abort();
 });
}
export async function familyDownload(v,role,doc,signal){
 requireViewer(v,role,signal);parseDocuments([doc]);const owner=state;
 const attempt={actor:v.id,role,caseId:doc.caseId,publicationId:doc.publicationId,revision:doc.revision,outcome:"pending"};
 owner.attempts.push(attempt);
 try{
  const before=await proof(v,role,doc);stop(signal);
  const r=find(v,role,doc),bytes=pdfBytes(r.key,doc.revision);
  if(["race","session-switch"].includes(owner.scenario))await waitForRelease(owner,signal);
  stop(signal);if(state!==owner)deny("SESSION_CHANGED");
  if(owner.scenario==="corrupt")bytes[30]^=1;
  if(bytes.length!==before.bytes||new TextDecoder().decode(bytes.slice(0,5))!=="%PDF-"||await sha256(bytes)!==before.sha256)deny("PDF_INVALID");
  let after=await proof(v,role,doc);
  if(owner.scenario==="changed-proof")after=parseProof({...after,fingerprint:"c".repeat(64)},doc);
  if(!sameProof(before,after))deny("CONTROLS_CHANGED");
  stop(signal);if(state!==owner)deny("SESSION_CHANGED");find(v,role,doc);
  attempt.outcome="delivered";owner.delivered.push({actor:v.id,caseId:doc.caseId,publicationId:doc.publicationId,revision:doc.revision,sha256:before.sha256,bytes:before.bytes});
  return new Blob([bytes],{type:"application/pdf"});
 }catch(e){attempt.outcome=e.message;throw e;}
}
export const externalEvents=["withdraw-R1","publish-R2","grant-parent-R2","grant-student-R2","revoke-parent-R2","break-link","withdraw-R2","publish-R3","grant-parent-R3","grant-student-R3","race-revoke","release"];
export function simulateFamilyExternal(kind){
 if(!externalEvents.includes(kind))deny("FIXTURE_UNKNOWN");
 const parent=accounts.parent.id,student=accounts.student.id;
 const get=revision=>state.rows.find(r=>r.key==="A"&&r.doc.revision===revision);
 const a=get(1),b=get(2),c=get(3);
 const grant=(r,actor)=>{if(r.status!=="published"||r.grants.includes(actor))deny();r.grants.push(actor);};
 if(kind==="withdraw-R1"&&a?.status==="published")a.status="withdrawn";
 else if(kind==="publish-R2"&&a?.status==="withdrawn"&&b?.status==="approved")b.status="published";
 else if(kind==="grant-parent-R2"&&b)grant(b,parent);
 else if(kind==="grant-student-R2"&&b)grant(b,student);
 else if(kind==="revoke-parent-R2"&&b?.grants.includes(parent))b.grants=b.grants.filter(x=>x!==parent);
 else if(kind==="break-link")state.link=false;
 else if(kind==="withdraw-R2"&&b?.status==="published")b.status="withdrawn";
 else if(kind==="publish-R3"&&b?.status==="withdrawn"&&c?.status==="approved")c.status="published";
 else if(kind==="grant-parent-R3"&&c)grant(c,parent);
 else if(kind==="grant-student-R3"&&c)grant(c,student);
 else if(kind==="race-revoke"&&state.scenario==="race"&&state.waiting&&a?.status==="published"){a.grants=a.grants.filter(x=>x!==parent);state.release();}
 else if(kind==="release"&&state.release)state.release();
 else deny();
 state.events.push(kind);
}
resetFamilyFixture("lifecycle");
