import {test} from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {createHash} from "node:crypto";
import {parseDossier,parseSubject,allowedActions,command} from "../../src/features/official-documents/lib/r25OperationalModel.ts";
import {parseDocument,documentCommand,councilValid} from "../../src/features/official-documents/lib/r25OperationalDocumentModel.ts";
import {createOperationalPreviewHandler,isOperationalPreviewPath,createOperationalPreviewIO} from "../../supabase/functions/schoolnet-r25-pdf-preparation/operationalPreview.mjs";
import {renderR25OperationalBulletin} from "../../supabase/functions/schoolnet-r25-pdf-preparation/schoolnetR25OperationalPdf.mjs";
import {ORIGIN} from "../../supabase/functions/schoolnet-r25-pdf-preparation/publication.mjs";
const f=JSON.parse(readFileSync(new URL("./isolated-source-fixture.json",import.meta.url),"utf8"));
const e=f.expected,scope=Object.fromEntries(["schoolId","schoolYearId","classId","periodId","studentId"].map(k=>[k,e[k]])),p=f.source.projection,k=p.professional;
const hash="b".repeat(64),uid="8a020000-0000-4000-8000-000000000001",session="8a020009-0000-4000-8000-000000000001";
const item=p.subjects.map(s=>{const v=k.subjectVisas.find(v=>v.subjectId===s.subjectId),c=p.comments.find(c=>c.subjectId===s.subjectId);return {subject:s,teacherId:v.teacherId,teacherName:v.teacherName,assignmentId:v.eventId,sourceDigest:v.sourceDigest,writeDigest:hash,suggestedDraft:null,visa:{...v,body:c.body}};});
const snapshot={...p,previewOnly:true,documentState:"provisional"};delete snapshot.professional;delete snapshot.sourceEvidenceDigest;delete snapshot.comments;delete snapshot.principalMandateId;
const summary={teacherId:item[1].teacherId,teacherName:k.principalName,body:p.comments.find(c=>c.subjectId===null).body,mandateId:p.principalMandateId};
const dossier={dossierId:e.caseId,reviewEventId:e.snapshotId,state:"submitted",sourceDigest:hash,projection:snapshot,subjects:item,review:{sourceDigest:hash,summary}};
const doc={scope,dossierId:e.caseId,approvalId:e.snapshotId,state:"council_recorded",contextDigest:hash,identity:{...k.identity,identityRegistrySource:"official_enrollment_profile_to_confirm"},ranking:k.ranking,attendance:k.attendance,councilId:k.council.eventId,council:k.council.decision,snapshotId:null,canPropose:false,canFreeze:true,documentKind:"OPERATIONAL_UNSIGNED"};
const clone=v=>structuredClone(v);
function mutate(v,fn){const x=clone(v);fn(x);return x;}
test("teacher scope, actor and matter validated; no full projection",()=>{
 const r={state:"draft",dossierId:null,reviewEventId:null,scope,subject:item[0]};
 assert.deepEqual(allowedActions("subject",parseSubject(r,scope,item[0].subject.subjectId,item[0].teacherId)),["visa"]);
 assert.equal(command("subject",r,"visa","Appréciation réelle").p_expected_digest,hash);
 assert.throws(()=>parseSubject(r,scope,item[1].subject.subjectId,item[0].teacherId));
 assert.throws(()=>parseSubject(r,scope,item[0].subject.subjectId,uid));
 assert.throws(()=>parseSubject({...r,projection:snapshot},scope,item[0].subject.subjectId,item[0].teacherId));
 assert.throws(()=>parseSubject({...r,scope:{...scope,studentId:uid}},scope,item[0].subject.subjectId,item[0].teacherId));
});
test("principal cannot approve, admin cannot sign; stale current sources only allow return",()=>{
 const r=parseDossier(dossier,scope);
 assert.deepEqual(allowedActions("admin",r),["approve","return"]);assert.deepEqual(allowedActions("principal",r),[]);
 assert.deepEqual(allowedActions("admin",{...r,sourceDigest:"c".repeat(64)}),["return"]);
 assert.throws(()=>command("principal",r,"approve",""));
 assert.throws(()=>parseDossier(mutate(dossier,d=>d.subjects[1].subject.subjectId=d.subjects[0].subject.subjectId),scope));
 assert.throws(()=>parseDossier(mutate(dossier,d=>d.projection.studentId=uid),scope));
 const draft={...r,state:"draft",reviewEventId:null,review:null};
 assert.deepEqual(allowedActions("principal",draft),["submit"]);
 assert.deepEqual(allowedActions("principal",mutate(draft,d=>d.subjects[0].visa=null)),[]);
});
test("document controls require complete class, identity confirmation and attendance acknowledgement",()=>{
 const r=parseDocument(doc,scope);
 assert.equal(documentCommand(r,"admin","freeze",{identityConfirmed:true,noSessionsAcknowledged:true}).p_expected_digest,hash);
 assert.throws(()=>documentCommand(r,"admin","freeze",{identityConfirmed:false,noSessionsAcknowledged:true}));
 assert.throws(()=>documentCommand(r,"admin","freeze",{identityConfirmed:true,noSessionsAcknowledged:false}));
 assert.throws(()=>documentCommand(r,"principal","freeze",{identityConfirmed:true,noSessionsAcknowledged:true}));
 assert.throws(()=>parseDocument(mutate(doc,d=>d.attendance.justifiedAbsences=0),scope));
 assert.throws(()=>parseDocument(mutate(doc,d=>d.ranking.readyCount=1),scope));
 assert.throws(()=>parseDocument(mutate(doc,d=>d.scope.studentId=uid),scope));
 assert.equal(councilValid({...doc.council,councilDate:"2026-02-30"}),false);
 assert.equal(councilValid({...doc.council,distinction:""}),false);
});
const actor={actorId:uid,sessionId:session,exp:Math.floor(Date.now()/1000)+3600},input={...scope,snapshotId:e.snapshotId};
const req=(body=input,origin=ORIGIN)=>new Request("https://example.invalid/functions/v1/schoolnet-r25-pdf-preparation/operational",{method:"POST",headers:{origin,authorization:"Bearer a.b.c","content-type":"application/json"},body:JSON.stringify(body)});
const io=(over={})=>({enabled:()=>true,verifyUser:async()=>actor,source:async()=>clone(f),...over});
test("real SQL frozen source renders with exact SHA, read twice and private headers",async()=>{
 let calls=0,auths=0;
 const h=createOperationalPreviewHandler(io({source:async()=>{calls++;return clone(f);},verifyUser:async()=>{auths++;return actor;}}),renderR25OperationalBulletin);
 const r=await h(req());assert.equal(r.status,200);assert.equal(calls,2);assert.equal(auths,2);
 assert.match(r.headers.get("cache-control"),/no-store/);assert.equal(r.headers.get("content-type"),"application/pdf");
 const bytes=Buffer.from(await r.arrayBuffer());assert.equal(bytes.subarray(0,5).toString(),"%PDF-");
 assert.equal(createHash("sha256").update(bytes).digest("hex"),r.headers.get("x-schoolnet-sha256"));
});
test("disabled route, untrusted origin, arbitrary path and client supplied file/identity denied",async()=>{
 const h=createOperationalPreviewHandler(io({enabled:()=>false}),renderR25OperationalBulletin);
 assert.equal((await h(req())).status,403);
 const active=createOperationalPreviewHandler(io(),renderR25OperationalBulletin);
 assert.equal((await active(req(input,"https://other.invalid"))).status,403);
 assert.equal((await active(req({...input,actorId:uid}))).status,403);
 assert.equal((await active(req({...input,snapshotId:uid}))).status,403);
 assert.equal(isOperationalPreviewPath("https://example.invalid/functions/v1/schoolnet-r25-pdf-preparation/operational"),true);
 assert.equal(isOperationalPreviewPath("https://example.invalid/functions/v1/schoolnet-r25-pdf-preparation"),false);
});
test("changed source, revoked session, tampered render and mismatched scope all denied",async()=>{
 let n=0;
 const a=createOperationalPreviewHandler(io({source:async()=>{n++;return n===1?clone(f):mutate(f,x=>x.sourceText+=" ");}}),renderR25OperationalBulletin);
 assert.equal((await a(req())).status,403);
 let j=0;const b=createOperationalPreviewHandler(io({verifyUser:async()=>++j===1?actor:{...actor,sessionId:uid}}),renderR25OperationalBulletin);assert.equal((await b(req())).status,403);
 const c=createOperationalPreviewHandler(io(),(...x)=>({...renderR25OperationalBulletin(...x),sha256:hash}));assert.equal((await c(req())).status,403);
 const d=createOperationalPreviewHandler(io({source:async()=>mutate(f,x=>x.expected.schoolId=uid)}),renderR25OperationalBulletin);assert.equal((await d(req())).status,403);
});
test("I/O rejects incorrect project and default-off environment; never accepts service credential",()=>{
 assert.equal(createOperationalPreviewIO({url:"https://wrong.supabase.co",anon:"a",enabled:"true"}).enabled(),false);
 assert.equal(createOperationalPreviewIO({url:"https://anttmbhaphkhmkoqsofd.supabase.co",anon:"a",enabled:undefined}).enabled(),false);
 assert.equal(createOperationalPreviewIO({url:"https://anttmbhaphkhmkoqsofd.supabase.co",anon:"a",enabled:"true"}).enabled(),true);
});
