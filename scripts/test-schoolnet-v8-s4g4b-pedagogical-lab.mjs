import {test} from "node:test";
import {isHostedIdentityAttendance,isIdentityForm} from "../src/features/official-documents/lib/hostedIdentityAttendanceModel.ts";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {isCouncilDecision,isHostedCouncilRead} from "../src/features/official-documents/lib/hostedCouncilModel.ts";
import {isHostedSubjectVisas} from "../src/features/official-documents/lib/hostedSubjectVisaModel.ts";
import {isHostedBulletinRanking,formatBulletinRank} from "../src/features/official-documents/lib/hostedBulletinRankingModel.ts";
import {isPedagogicalCaseRead,isPedagogicalTransition,isVisaControls,isEmissionControls} from "../src/features/official-documents/lib/pedagogicalBulletinLabModel.ts";
const id=n=>"00000000-0000-4000-8000-"+String(n).padStart(12,"0");
const scope={schoolId:id(1),schoolYearId:id(2),classId:id(3),periodId:id(4)},student=id(5),subject=id(6);
const base={...scope,studentId:student,canSubmit:true,canDecide:false};
const snapshot={...scope,studentId:student,studentName:"Fictif",projection:"schoolnet_v2_pedagogical_draft_v1",pedagogicalScoped:true,previewOnly:true,documentState:"provisional",state:"ready",averageOn20:20,expectedSubjects:1,readySubjects:1,subjects:[{subjectId:subject,subjectName:"Mathématiques",coefficient:2,averageOn20:20,state:"ready",includedAssessments:1,publishedAssessments:1,missingAssessments:0}],comments:[{id:id(8),subjectId:subject,authorName:"Enseignant fictif",body:"Fictif",createdAt:"2026-12-01T10:00:00Z"}]};
test("case contract accepts frozen snapshot and rejects cross-scope or raw source",()=>{
 const row={caseId:id(7),state:"submitted",version:2,documentRevision:1,snapshot,history:["case_opened","review_submitted"].map((action,i)=>({action,version:i+1,reason:null,createdAt:"2026-12-01T10:00:00Z",authorName:"Fictif"}))};
 const v={...base,case:row};
 assert.equal(isPedagogicalCaseRead({...base,case:null},scope,student),true);
 assert.equal(isPedagogicalCaseRead(v,scope,student),true);
 assert.equal(isPedagogicalCaseRead(v,scope,id(9)),false);
 assert.equal(isPedagogicalCaseRead({...v,case:{...row,snapshot:{...snapshot,sourceEvidenceDigest:"secret"}}},scope,student),false);
 assert.equal(isPedagogicalCaseRead({...v,case:{...row,history:[]}},scope,student),false);
 assert.equal(isPedagogicalTransition({caseId:id(7),state:"published",version:2,replayed:false}),true);
 assert.equal(isPedagogicalTransition({caseId:id(7),state:"draft",version:2,replayed:false}),false);
});
test("UI commands remain explicit loopback development only",()=>{
 const read=p=>readFileSync(p,"utf8");
 const api=read("src/features/official-documents/lib/pedagogicalBulletinLabApi.ts");
 assert.match(api,/VITE_SCHOOLNET_S4G4B_LAB/);
 assert.match(api,/isS4D3LLocalLab/);
 assert.match(api,/schoolnet_s4g4b_lab/);
 assert.doesNotMatch(api,/publication_authorized|publication_executed/);
 const ui=read("src/features/official-documents/pages/PedagogicalBulletinLab.tsx");
 assert.match(ui,/row.snapshot.subjects/);assert.match(ui,/readPedagogicalLabCase/);assert.match(ui,/const canDecide=Boolean\(!teacher&&data\?\.canDecide&&row\?\.state==="submitted"\)/);
 assert.match(ui,/const canCorrect=Boolean\(!teacher&&data\?\.canDecide&&row&&\["submitted","approved","authorized_for_publication"\]\.includes\(row\.state\)\)/);
 assert.match(ui,/\{emission\.canPublish&&<button/);
 assert.match(ui,/\{emission\.canWithdraw&&<div/);
 assert.match(ui,/\{emission\.canPreview&&<button/);
 assert.match(ui,/\{emission\.canPrepare&&<button/);
 assert.match(api,/if\(!permitted\)throw new Error/);
 assert.match(api,/crypto\.subtle\.digest\("SHA-256",bytes\)/);
});

test("G5-B visa control is tied to exact case, row version and PDF, without path exposure",()=>{
 const row={caseId:id(7),state:"approved",version:6,documentRevision:2,snapshot,history:[]};
 const v={caseId:row.caseId,version:6,documentRevision:2,state:"approved",canAuthorize:true,sourceReady:true,pdf:{sha256:"a".repeat(64),bytes:900,preparedAt:"2026-12-01T10:00:00Z"}};
 assert.equal(isVisaControls(v,row),true);
 assert.equal(isVisaControls({...v,version:5},row),false);
 assert.equal(isVisaControls({...v,pdf:{...v.pdf,objectPath:"private"}},row),false);
 assert.equal(isVisaControls({...v,sourceReady:false},row),false);
 assert.equal(isVisaControls({...v,pdf:null},row),false);
 assert.equal(isPedagogicalTransition({caseId:id(7),state:"authorized_for_publication",version:7,replayed:false}),true);
});

test("G5-C2 controls match state, exact PDF and timestamps",()=>{
 const row={caseId:id(7),state:"authorized_for_publication",version:7,documentRevision:2,snapshot,history:[]};
 const v={caseId:row.caseId,version:7,documentRevision:2,state:row.state,pdf:{sha256:"a".repeat(64),bytes:900,preparedAt:"2026-12-01T10:00:00Z"},canPrepare:false,canPreview:true,canPublish:true,canWithdraw:false,publishedAt:null,withdrawnAt:null};
 assert.equal(isEmissionControls(v,row),true);
 assert.equal(isEmissionControls({...v,version:6},row),false);
 assert.equal(isEmissionControls({...v,canWithdraw:true},row),false);
 assert.equal(isEmissionControls({...v,pdf:{...v.pdf,path:"private"}},row),false);
 assert.equal(isEmissionControls({...v,pdf:null},row),false);
 const published={...row,state:"published",version:8};
 const pv={...v,state:"published",version:8,canPublish:false,canWithdraw:true,publishedAt:"2026-12-01T10:01:00Z"};
 assert.equal(isEmissionControls(pv,published),true);
 assert.equal(isEmissionControls({...pv,publishedAt:null},published),false);
 assert.equal(isEmissionControls({...pv,canPublish:true},published),false);
});

test("G6-B2.1 ranking preview contract forbids peer scores and wrong scope",()=>{
 const v={...scope,studentId:student,previewOnly:true,rule:"COMPETITION_ROUNDED_2_V1",state:"ready",studentCount:5,readyCount:5,rank:2,tied:true,classAverage:13.16,classMin:0,classMax:17.5,subjects:[{subjectId:subject,rank:3,tied:true}]};
 const check=x=>isHostedBulletinRanking(x,scope,student,[subject]);
 assert.equal(check(v),true);
 assert.equal(check({...v,studentId:id(9)}),false);
 assert.equal(check({...v,rank:6}),false);
 assert.equal(check({...v,students:[]}),false);
 assert.equal(check({...v,subjects:[{...v.subjects[0],averageOn20:18}]}),false);
 assert.equal(check({...v,subjects:[{subjectId:id(9),rank:1,tied:false}]}),false);
 assert.equal(check({...v,classMin:19}),false);
 const incomplete={...v,state:"incomplete",readyCount:4,rank:null,tied:null,classAverage:null,classMin:null,classMax:null,subjects:[]};
 assert.equal(check(incomplete),true);
 assert.equal(check({...incomplete,rank:1}),false);
 assert.equal(check({...incomplete,readyCount:5}),false);
 assert.equal(check({...incomplete,state:"cohort_review",readyCount:null}),true);
 assert.equal(formatBulletinRank(2,true),"2e ex æquo");
 assert.equal(formatBulletinRank(1,false),"1er");
 const source=readFileSync("src/features/official-documents/components/HostedBulletinPilotPanel.tsx","utf8");
 assert.ok(source.includes("M*Coeff"));
 assert.ok(source.includes("<HostedBulletinRankingPanel"));
});

test("G6-B2.2 subject visa read contract and independent write gates",()=>{
 const row={subjectId:subject,subjectName:"Français",teachers:["Enseignant fictif"],state:"ready",visaState:"pending",visaAt:null,averageOn20:20,coefficient:2,appreciation:"Très bien",expectedDigest:"a".repeat(64),lastEventId:null,canSign:true,canRevoke:false};
 const own={...scope,studentId:student,subjectId:subject,previewOnly:true,subjects:[row]};
 assert.equal(isHostedSubjectVisas(own,scope,student,subject),true);
 assert.equal(isHostedSubjectVisas({...own,subjects:[{...row,subjectId:id(9)}]},scope,student,subject),false);
 assert.equal(isHostedSubjectVisas({...own,subjects:[{...row,expectedDigest:null}]},scope,student,subject),false);
 assert.equal(isHostedSubjectVisas({...own,subjects:[{...row,rawGrades:[]}]},scope,student,subject),false);
 const signed={...row,visaState:"valid",visaAt:"2026-12-04T14:00:00Z",lastEventId:id(8),canSign:false,canRevoke:true};
 assert.equal(isHostedSubjectVisas({...own,subjects:[signed]},scope,student,subject),true);
 assert.equal(isHostedSubjectVisas({...own,subjects:[{...signed,state:"results_incomplete"}]},scope,student,subject),false);
 const view={...own,subjectId:null,subjects:[{...signed,appreciation:null,expectedDigest:null,lastEventId:null,canSign:false,canRevoke:false}]};
 assert.equal(isHostedSubjectVisas(view,scope,student,null),true);
 assert.equal(isHostedSubjectVisas({...view,subjects:[signed]},scope,student,null),false);
 const draft=readFileSync("src/features/official-documents/components/PedagogicalBulletinDraftPanels.tsx","utf8");
 const panel=readFileSync("src/features/official-documents/components/HostedSubjectVisaPanel.tsx","utf8");
 assert.ok(draft.includes('disabled={saving||body.trim()!==(current?.body??"")}'));
 assert.ok(panel.includes('subjectId!==null'));
 assert.ok(panel.includes('row.appreciation===savedBody'));
 assert.ok(panel.includes('subjectVisaLabels'));
});

test("G6-B2.3 council requires explicit decisions, exact scope and distinct control actions",()=>{
 const decision={councilDate:"2026-12-04",reference:"PV-TEST",appreciation:"Excellent",distinction:"honor_congratulations",workSanction:"none",attendanceSanction:"none"};
 assert.equal(isCouncilDecision(decision),true);
 assert.equal(isCouncilDecision({...decision,councilDate:"2026-02-30"}),false);
 assert.equal(isCouncilDecision({...decision,distinction:""}),false);
 assert.equal(isCouncilDecision({...decision,workSanction:"automatic"}),false);
 assert.equal(isCouncilDecision({...decision,attendanceSanction:null}),false);
 assert.equal(isCouncilDecision({...decision,averageOn20:20}),false);
 const base={...scope,studentId:student,previewOnly:true,sourceState:"ready",state:"none",expectedDigest:"a".repeat(64),eventId:null,decision:null,canPropose:true,canConfirm:false,canReturn:false,history:[]};
 const check=x=>isHostedCouncilRead(x,scope,student);
 assert.equal(check(base),true);
 assert.equal(check({...base,studentId:id(9)}),false);
 assert.equal(check({...base,sourceState:"subject_visas_pending",expectedDigest:null}),false);
 assert.equal(check({...base,sourceState:"subject_visas_pending",expectedDigest:null,canPropose:false}),true);
 const e={eventId:id(20),sequence:1,action:"proposed",actorName:"Principal fictif",createdAt:"2026-12-04T14:00:00Z",reason:null};
 const proposal={...base,state:"proposed",eventId:e.eventId,decision,canPropose:false,canConfirm:true,canReturn:true,history:[e]};
 assert.equal(check(proposal),true);
 assert.equal(check({...proposal,canPropose:true}),false);
 assert.equal(check({...proposal,decision:{...decision,workSanction:"unknown"}}),false);
 const confirm={eventId:id(21),sequence:2,action:"confirmed",actorName:"Responsable fictif",createdAt:"2026-12-04T14:01:00Z",reason:null};
 const confirmed={...proposal,state:"confirmed",eventId:confirm.eventId,canConfirm:false,history:[e,confirm]};
 assert.equal(check(confirmed),true);
 assert.equal(check({...confirmed,state:"stale",sourceState:"subject_visas_pending",expectedDigest:null}),true);
 assert.equal(check({...confirmed,history:[confirm]}),false);
 assert.equal(check({...confirmed,state:"returned"}),false);
 const panel=readFileSync("src/features/official-documents/components/HostedCouncilPanel.tsx","utf8");
 const parent=readFileSync("src/features/official-documents/components/HostedBulletinPilotPanel.tsx","utf8");
 assert.ok(panel.includes("teacher&&data.canPropose"));
 assert.ok(panel.includes("!teacher&&(data.canConfirm||data.canReturn)"));
 assert.ok(panel.includes('distinction:"",workSanction:"",attendanceSanction:""'));
 assert.ok(parent.includes("<HostedCouncilPanel"));
});

test("B2.4 identity and attendance preview refuses fake zeros and private photo paths",()=>{
 const identity={fullName:"Fictif",schoolName:"École",className:"6e A",schoolYearName:"2026-2027",periodName:"T1",declaredGender:null,photoState:"not_provided",photoSha256:null,internalEnrollmentNumber:null,nationalMatricule:null,birthDate:null,birthPlace:null,repeatingStatus:null,officialName:null,schoolGender:null,recordId:null,recordVersion:0,recordedAt:null,sourceReference:null,canEdit:true};
 const attendance={state:"no_sessions",closedSessions:0,unfinishedSessions:0,cancelledSessions:0,observedSessions:0,unusableClosedSessions:0,unlinkedSessions:0,overlap:false,present:null,justifiedAbsences:null,unjustifiedAbsences:null,pendingAbsences:null,late:null,pendingLateJustifications:null,justifiedMinutes:null,unjustifiedMinutes:null,pendingMinutes:null,lateMinutes:null};
 const v={...scope,studentId:student,previewOnly:true,rule:"OBSERVED_SESSIONS_V1",asOf:"2026-12-04",identity,attendance};
 assert.equal(isHostedIdentityAttendance(v,scope,student),true);
 assert.equal(isHostedIdentityAttendance({...v,studentId:id(9)},scope,student),false);
 assert.equal(isHostedIdentityAttendance({...v,identity:{...identity,avatarUrl:"private"}},scope,student),false);
 assert.equal(isHostedIdentityAttendance({...v,identity:{...identity,nationalMatricule:"invented"}},scope,student),false);
 assert.equal(isHostedIdentityAttendance({...v,attendance:{...attendance,late:0}},scope,student),false);
 const observed={...attendance,state:"observed",closedSessions:1,observedSessions:1,present:1,justifiedAbsences:0,unjustifiedAbsences:0,pendingAbsences:0,late:0,pendingLateJustifications:0,justifiedMinutes:0,unjustifiedMinutes:0,pendingMinutes:0,lateMinutes:0};
 assert.equal(isHostedIdentityAttendance({...v,attendance:observed},scope,student),true);
 assert.equal(isHostedIdentityAttendance({...v,attendance:{...observed,unjustifiedAbsences:1}},scope,student),false);
 const pending={...observed,state:"partial",present:0,pendingAbsences:1,pendingMinutes:60};
 assert.equal(isHostedIdentityAttendance({...v,attendance:pending},scope,student),true);
 assert.equal(isHostedIdentityAttendance({...v,attendance:{...pending,state:"observed"}},scope,student),false);
 assert.equal(isHostedIdentityAttendance({...v,attendance:{...pending,overlap:true}},scope,student),false);
});

test("B2.4 administrative identity validates version, absence and photo binding",()=>{
 const d={officialName:"Fictif",nationalMatricule:null,birthDate:"2014-02-01",birthPlace:null,schoolGender:null,repeatingStatus:null,sourceReference:"QA-001",correctionReason:null};
 assert.equal(isIdentityForm(d,false),true);
 assert.equal(isIdentityForm(d,true),false);
 assert.equal(isIdentityForm({...d,correctionReason:"Motif valide"},true),true);
 assert.equal(isIdentityForm({...d,birthDate:"2014-02-30"},false),false);
 assert.equal(isIdentityForm({...d,sourceReference:""},false),false);
 assert.equal(isIdentityForm({...d,schoolGender:"guess"},false),false);
 assert.equal(isIdentityForm({...d,photoUrl:"https://example.test"},false),false);
 const api=readFileSync("src/features/official-documents/lib/hostedIdentityAttendanceApi.ts","utf8");
 assert.ok(api.includes("isHostedPilot"));assert.ok(api.includes("crypto.subtle.digest"));assert.ok(api.includes("p_expected_event_id:current.identity.recordId"));
 const panel=readFileSync("src/features/official-documents/components/HostedAdministrativeIdentity.tsx","utf8");
 assert.ok(panel.includes("URL.revokeObjectURL"));assert.ok(panel.includes("i.canEdit"));assert.ok(panel.includes("window.confirm"));
});

test("B2.5 professional submission uses the digest and explicit unknown attendance acknowledgement",()=>{
 const api=readFileSync("src/features/official-documents/lib/hostedProfessionalApi.ts","utf8");
 const panel=readFileSync("src/features/official-documents/components/HostedBulletinPilotPanel.tsx","utf8");
 assert.ok(api.includes("p_expected_digest:current.digest"));assert.ok(api.includes("p_ack_unknown:ackUnknown"));assert.ok(panel.includes("proof.digest===proof.frozenDigest"));assert.ok(panel.includes("submitHostedProfessional"));
 assert.doesNotMatch(readFileSync("src/features/official-documents/lib/pedagogicalBulletinPilotApi.ts","utf8"),/schoolnet_bulletin_v2_pilot_principal_resubmit/);
});

test("B2.6 candidate keeps old RPCs and uses invoker auto-reference wrappers",()=>{
 const sql=readFileSync("supabase/proposals/s4g6b26a_auto_references_CANDIDATE_ONLY.sql","utf8");
 assert.ok(sql.includes("schoolnet_bulletin_v2_pilot_identity_save_auto"));
 assert.ok(sql.includes("schoolnet_bulletin_v2_pilot_council_action_auto"));
 assert.ok(sql.includes("SECURITY INVOKER"));
 assert.doesNotMatch(sql,/SECURITY DEFINER|CREATE TABLE|UPDATE schoolnet_private|DELETE FROM/i);
 assert.ok(sql.includes("RETURN public.schoolnet_bulletin_v2_pilot_identity_save("));
 assert.ok(sql.includes("RETURN public.schoolnet_bulletin_v2_pilot_council_action("));
 assert.ok(sql.includes("SN-DOS-")&&sql.includes("SN-PV-"));
 const id=readFileSync("src/features/official-documents/lib/hostedIdentityAttendanceApi.ts","utf8");
 const council=readFileSync("src/features/official-documents/lib/hostedCouncilApi.ts","utf8");
 assert.ok(id.includes('rpc("schoolnet_bulletin_v2_pilot_identity_save_auto"'));
 assert.ok(council.includes('rpc("schoolnet_bulletin_v2_pilot_council_action_auto"'));
});
test("B2.6 reference, score suggestions and unusual birth-year warning",async()=>{
 const {bulletinReference,suggestedAppreciation,pilotBirthDateWarning}=await import("../src/features/official-documents/lib/hostedBulletinAutomation.ts");
 const caseId="00000000-0000-4000-8000-000000000001";
 assert.equal(bulletinReference(caseId,2),"SN-BLT-"+caseId+"-R02");
 assert.notEqual(bulletinReference(caseId,1),bulletinReference(caseId,2));
 assert.equal(bulletinReference("bad",2),null);
 assert.equal(suggestedAppreciation(null),null);
 assert.equal(suggestedAppreciation(21),null);
 assert.equal(suggestedAppreciation(NaN),null);
 assert.match(suggestedAppreciation(20),/Excellent/);
 assert.match(suggestedAppreciation(10),/satisfaisant/);
 assert.equal(pilotBirthDateWarning("2026-01-02","2026-12-07"),true);
 assert.equal(pilotBirthDateWarning("2014-01-02","2026-12-07"),false);
 assert.equal(pilotBirthDateWarning("2014-02-30","2026-12-07"),false);
 const panel=readFileSync("src/features/official-documents/components/PedagogicalBulletinDraftPanels.tsx","utf8");
 assert.ok(panel.includes("setBody(suggestion)"));assert.ok(panel.includes("!body.trim()&&!current"));
});

test("B2.6 batch drafts: existing comments protected, source drift and bounded explicit selection",async()=>{
 const {makeBatchDraftRow,planBatchDrafts,sameBatchSource}=await import("../src/features/official-documents/lib/hostedBatchDraftModel.ts");
 const student={studentId:"00000000-0000-4000-8000-000000000001",studentName:"Élève fictif",state:"ready",averageOn20:14};
 const row=makeBatchDraftRow(student,null);
 assert.equal(row.selected,false);assert.equal(row.status,"eligible");
 assert.deepEqual(planBatchDrafts([row]),[]);
 assert.equal(planBatchDrafts([{...row,selected:true}]).length,1);
 const prior=makeBatchDraftRow(student,{id:student.studentId,body:"Appréciation existante",createdAt:"2026-12-07"});
 assert.equal(prior.status,"existing");assert.equal(prior.body,"Appréciation existante");
 assert.deepEqual(planBatchDrafts([{...prior,selected:true}]),[]);
 assert.equal(makeBatchDraftRow({...student,state:"incomplete",averageOn20:null},null).status,"incomplete");
 assert.equal(makeBatchDraftRow(student,null,true).status,"unavailable");
 assert.equal(sameBatchSource(student,{...student,averageOn20:13}),false);
 assert.equal(sameBatchSource(student,student),true);
 assert.deepEqual(planBatchDrafts([{...row,selected:true},{...row,selected:true}]),[]);
 assert.deepEqual(planBatchDrafts(Array.from({length:26},(_,i)=>({...row,studentId:"00000000-0000-4000-8000-"+String(i+1).padStart(12,"0"),selected:true}))),[]);
 const ui=readFileSync("src/features/official-documents/components/HostedBatchDraftPanel.tsx","utf8");
 assert.ok(ui.includes("saveOwnDraft(scope,row.studentId,subjectId,null,row.body)"));
 assert.ok(ui.includes("if(current.draft)"));assert.ok(ui.includes("window.confirm"));
 assert.doesNotMatch(ui,/actPilot\(|submitHostedProfessional\(|visa_action|\.publish\(/);
});

test("B2.6 reviewed batch: mixed students, changed proof, unconfirmed write, no implicit retry",async()=>{
 const {executeReviewedBatch,reviewPlan,emptyDecision}=await import("../src/features/official-documents/lib/hostedBatchReviewModel.ts");
 const id=n=>"00000000-0000-4000-8000-"+String(n).padStart(12,"0");
 const proof={kind:"visa",row:{subjectId:id(99),subjectName:"Français",teachers:["QA"],state:"ready",visaState:"pending",visaAt:null,averageOn20:14,coefficient:2,appreciation:"Test",expectedDigest:"a".repeat(64),lastEventId:null,canSign:true,canRevoke:false}};
 const rows=[1,2,3,4].map(n=>({studentId:id(n),studentName:"QA "+n,proof,form:emptyDecision(),selected:n!==4,outcome:"review"}));
 assert.equal(reviewPlan(rows,"visa","").length,3);
 assert.deepEqual(reviewPlan([rows[0],rows[0]],"visa",""),[]);
 const seen=[],outcomes=[];
 const result=await executeReviewedBatch(reviewPlan(rows,"visa",""),"visa","",{
  stopped:()=>false,read:async row=>row.studentId===id(2)?{...proof,row:{...proof.row,expectedDigest:"b".repeat(64)}}:proof,
  write:async row=>{seen.push(row.studentId);if(row.studentId===id(3))throw Error("unconfirmed");},
  result:(row,status)=>outcomes.push([row.studentId,status])
 });
 assert.deepEqual(seen,[id(1),id(3)]);assert.deepEqual(outcomes,[[id(1),"saved"],[id(2),"changed"],[id(3),"unconfirmed"]]);
 assert.deepEqual(result,{saved:1,changed:1,unconfirmed:1,remaining:0});
 let writes=0,stop=false;
 const halted=await executeReviewedBatch(reviewPlan(rows,"visa",""),"visa","",{stopped:()=>stop,read:async()=>{stop=true;return proof;},write:async()=>{writes++;},result:()=>{}});
 assert.equal(writes,0);assert.equal(halted.remaining,3);
});
test("B2.6 council batches require individual explicit decisions and identical proof",async()=>{
 const {canReview,reviewPlan,sameReviewProof,proposedDecision,emptyDecision}=await import("../src/features/official-documents/lib/hostedBatchReviewModel.ts");
 const id="00000000-0000-4000-8000-000000000001";
 const view={canPropose:true,canConfirm:false,expectedDigest:"a".repeat(64),eventId:null,state:"none",sourceState:"ready",decision:null};
 const proof={kind:"council",view,average:14};
 const row={studentId:id,studentName:"QA",proof,form:emptyDecision(),selected:true,outcome:"review"};
 assert.equal(canReview(row,"council-propose","2026-12-07"),false);
 const form={appreciation:"Bon trimestre",distinction:"honor_roll",workSanction:"none",attendanceSanction:"none"};
 assert.equal(canReview({...row,form},"council-propose","2026-12-07"),true);
 assert.equal(proposedDecision(form,"2026-12-07").reference,"AUTO");
 assert.equal(proposedDecision({...form,attendanceSanction:""},"2026-12-07"),null);
 assert.equal(proposedDecision(form,"2026-02-30"),null);
 assert.equal(sameReviewProof(proof,{...proof,view:{...view,expectedDigest:"b".repeat(64)}},"council-propose"),false);
 assert.deepEqual(reviewPlan([{...row,form},{...row,selected:true}],"council-propose","2026-12-07"),[]);
 const ui=readFileSync("src/features/official-documents/components/HostedBatchReviewPanel.tsx","utf8");
 assert.ok(ui.includes("students.filter(s=>isHostedPilot(scope,s.studentId))"));
 assert.ok(ui.includes("actHostedSubjectVisa(scope,row.studentId,subjectId,proof.row"));
 assert.ok(ui.includes('actHostedCouncil(scope,row.studentId,proof.view,"confirmed",null,null)'));
 assert.doesNotMatch(ui,/submitHostedProfessional|actPilot\(|\.publish\(/);
});

test("B2.6-C.3 production requires reviewed exact frozen revision and separates PDF from approval",async()=>{
 const {productionEligible,productionPlan,sameProductionProof,executeProductionBatch}=await import("../src/features/official-documents/lib/hostedBatchProductionModel.ts");
 const id=n=>"00000000-0000-4000-8000-"+String(n).padStart(12,"0");
 const digest="a".repeat(64);
 const fixture=(n,state="submitted")=>{const studentId=id(n),caseId=id(n+100);return {studentId,studentName:"QA "+n,selected:true,reviewed:true,ackUnknown:false,previewSha:null,outcome:"review",proof:{caseRead:{studentId,canDecide:true,canSubmit:false,case:{caseId,version:7,documentRevision:2,state}},professional:{studentId,caseId,version:7,documentRevision:2,caseState:state,state:"ready",digest,frozenDigest:digest,frozenProfessional:true,frozenDetails:{format:"SCHOOLNET_PROFESSIONAL_A4_V1"},attendanceState:"observed"},pdf:null,live:null}};};
 const a=fixture(1),b=fixture(2);
 assert.equal(productionEligible(a,"approve"),true);
 assert.equal(productionEligible({...a,reviewed:false},"approve"),false);
 assert.equal(productionEligible({...a,proof:{...a.proof,professional:{...a.proof.professional,attendanceState:"no_sessions"}}},"approve"),false);
 assert.equal(productionEligible({...a,ackUnknown:true,proof:{...a.proof,professional:{...a.proof.professional,attendanceState:"no_sessions"}}},"approve"),true);
 assert.equal(productionEligible(a,"prepare"),false);
 assert.deepEqual(productionPlan([a,{...b,reviewed:false}],"approve"),[]);
 assert.deepEqual(productionPlan([a,a],"approve"),[]);
 assert.equal(sameProductionProof(a.proof,{...a.proof,professional:{...a.proof.professional,digest:"b".repeat(64)}}),false);
 const seen=[];
 const out=await executeProductionBatch([a,b],"approve",{stopped:()=>false,read:async row=>row.studentId===a.studentId?row.proof:{...row.proof,professional:{...row.proof.professional,digest:"b".repeat(64)}},write:async row=>seen.push(row.studentId),result:()=>{}});
 assert.deepEqual(seen,[a.studentId]);assert.deepEqual(out,{saved:1,changed:1,unconfirmed:0,remaining:0});
 const c=fixture(3,"approved"),row=c.proof.caseRead.case;
 c.proof.pdf={caseId:row.caseId,version:row.version,documentRevision:2,sourceReady:true,canPrepare:true,canPreview:false,canVisa:false,pdf:null};
 assert.equal(productionEligible(c,"prepare"),true);
 assert.equal(productionEligible(c,"approve"),false);
 c.proof.pdf={...c.proof.pdf,canPrepare:false,canPreview:true,canVisa:true,pdf:{sha256:digest,bytes:1000,objectValid:true}};
 assert.equal(productionEligible(c,"visa"),false);
 assert.equal(productionEligible({...c,previewSha:digest},"visa"),true);
 assert.equal(productionEligible({...c,previewSha:"b".repeat(64)},"visa"),false);
 assert.equal(productionEligible({...c,previewSha:digest,reviewed:false},"visa"),false);
 const errors=await executeProductionBatch([a,b],"approve",{stopped:()=>false,read:async row=>row.proof,write:async()=>{throw Error("lost response");},result:()=>{}});
 assert.deepEqual(errors,{saved:0,changed:0,unconfirmed:2,remaining:0});
});
test("B2.6-C.3 transport keeps pilot gates, original RPCs, explicit private PDF review",()=>{
 const api=readFileSync("src/features/official-documents/lib/hostedBatchProductionApi.ts","utf8");
 const ui=readFileSync("src/features/official-documents/components/HostedBatchProductionPanel.tsx","utf8");
 assert.ok(api.includes("submitHostedProfessional(")&&api.includes('"approval_granted"')&&api.includes("performHostedPdf(")&&api.includes("isHostedPilot("));
 assert.ok(ui.includes("students.filter(s=>isHostedPilot(scope,s.studentId))")&&ui.includes("URL.revokeObjectURL")&&ui.includes("window.confirm"));
 assert.ok(ui.includes("J’ai ouvert et contrôlé le PDF exact"));
 assert.doesNotMatch(api,/activatePilot|publication_executed|\.publish\(|principal_submit/);
});

test("B2.6-C.3 submission only for authorized correction, no auto creation or approval",async()=>{
 const {productionEligible,productionPlan,executeProductionBatch}=await import("../src/features/official-documents/lib/hostedBatchProductionModel.ts");
 const studentId="00000000-0000-4000-8000-000000000001",caseId="00000000-0000-4000-8000-000000000002",subjectId="00000000-0000-4000-8000-000000000003";
 const live={pedagogy:{state:"ready",readySubjects:1,expectedSubjects:1,subjects:[{subjectId}],comments:[{subjectId:null},{subjectId}]},identityAttendance:{identity:{recordId:caseId},attendance:{state:"no_sessions"}},ranking:{state:"ready"},council:{state:"confirmed"},visas:{subjects:[{visaState:"valid"}]}};
 const proof={caseRead:{studentId,canSubmit:true,canDecide:false,case:{caseId,version:8,documentRevision:2,state:"correction_requested"}},professional:{studentId,caseId,version:8,documentRevision:2,caseState:"correction_requested",state:"ready",digest:"a".repeat(64),canSubmit:true,attendanceState:"no_sessions"},pdf:null,live};
 const row={studentId,studentName:"QA",proof,selected:true,reviewed:true,ackUnknown:true,previewSha:null,outcome:"review"};
 assert.equal(productionEligible(row,"submit"),true);
 assert.equal(productionEligible({...row,ackUnknown:false},"submit"),false);
 assert.equal(productionEligible({...row,proof:{...proof,live:{...live,visas:{subjects:[{visaState:"stale"}]}}}},"submit"),false);
 assert.equal(productionEligible({...row,proof:{...proof,caseRead:{...proof.caseRead,case:null}}},"submit"),false);
 assert.equal(productionEligible({...row,proof:{...proof,caseRead:{...proof.caseRead,canSubmit:false}}},"submit"),false);
 assert.equal(productionEligible(row,"approve"),false);
 assert.deepEqual(productionPlan([{...row,selected:false}],"submit"),[]);
 let stop=false,writes=0;
 const out=await executeProductionBatch([row],"submit",{stopped:()=>stop,read:async()=>{stop=true;return proof;},write:async()=>{writes++;},result:()=>{}});
 assert.equal(writes,0);assert.equal(out.remaining,1);
});

test("B2.6-D editable suggestion bands and distinct optional awards never infer sanctions",async()=>{
 const {defaultSuggestionRules,isSuggestionRules,appreciationFromRules,distinctionFromRules}=await import("../src/features/official-documents/lib/hostedSuggestionRulesModel.ts");
 const rule=defaultSuggestionRules();assert.equal(isSuggestionRules(rule),true);
 assert.equal(distinctionFromRules(20,rule),null);
 assert.equal(appreciationFromRules(null,rule),null);
 rule.bands[5].text="Excellent trimestre personnalisé";rule.distinctions.enabled=true;
 assert.equal(appreciationFromRules(16,rule),"Excellent trimestre personnalisé");
 assert.equal(distinctionFromRules(11.99,rule),null);
 assert.equal(distinctionFromRules(12,rule),"honor_roll");
 assert.equal(distinctionFromRules(14,rule),"honor_encouragement");
 assert.equal(distinctionFromRules(16,rule),"honor_congratulations");
 assert.equal(distinctionFromRules(NaN,rule),null);
 assert.equal(distinctionFromRules(21,rule),null);
 const bad=structuredClone(rule);bad.bands[2].min=8;assert.equal(isSuggestionRules(bad),false);
 bad.bands[2].min=10.001;assert.equal(isSuggestionRules(bad),false);
 assert.equal(isSuggestionRules({...rule,workSanction:"warning"}),false);
 assert.equal(isSuggestionRules({...rule,distinctions:{...rule.distinctions,congratulations:14}}),false);
 const {makeBatchDraftRow}=await import("../src/features/official-documents/lib/hostedBatchDraftModel.ts");
 const s={studentId:"00000000-0000-4000-8000-000000000001",studentName:"QA",averageOn20:17,state:"ready"};
 assert.equal(makeBatchDraftRow(s,null,false,rule).body,"Excellent trimestre personnalisé");
 assert.equal(makeBatchDraftRow(s,null,false,null).body,"");
 assert.equal(makeBatchDraftRow(s,{id:s.studentId,body:"Texte conservé",createdAt:"2026-12-07"},false,rule).body,"Texte conservé");
 const sql=readFileSync("supabase/proposals/s4g6b26d_suggestion_rules_CANDIDATE_ONLY.sql","utf8");
 assert.ok(sql.includes("ENABLE ROW LEVEL SECURITY")&&sql.includes("s4g6a_scope")&&sql.includes("auth.sessions")&&sql.includes("s4g4b_has_grant"));
 assert.ok(sql.includes("p_expected IS DISTINCT FROM")&&sql.includes("SECURITY INVOKER"));
 assert.doesNotMatch(sql,/UPDATE schoolnet_private\.school_bulletin_v2_(cases|snapshots|policy_versions)|DELETE FROM|publication_executed/i);
});

test("B2.6-B canonical enrollment bridge blocks conflicting years and never invents a number",async()=>{
 const {isEnrollmentRead,validEnrollmentInput}=await import("../src/features/official-documents/lib/hostedEnrollmentBridgeModel.ts");
 const id=n=>"00000000-0000-4000-8000-"+String(n).padStart(12,"0");
 const scope={schoolId:id(1),schoolYearId:id(2),classId:id(3),periodId:id(4)},studentId=id(5);
 const base={...scope,studentId,state:"missing",blocker:null,enrollmentNumber:null,yearStart:"2026-09-15",yearEnd:"2027-06-15",today:"2026-12-07",enrolledOn:null,admissionType:null,canCreate:true};
 assert.equal(isEnrollmentRead(base,scope,studentId),true);
 assert.equal(validEnrollmentInput(base,"2026-11-01","new"),true);
 assert.equal(validEnrollmentInput(base,"2026-12-08","new"),false);
 assert.equal(validEnrollmentInput(base,"2026-02-30","new"),false);
 assert.equal(validEnrollmentInput(base,"2026-11-01",""),false);
 const blocked={...base,state:"blocked",blocker:"year_alignment_required",canCreate:false};
 assert.equal(isEnrollmentRead(blocked,scope,studentId),true);
 assert.equal(validEnrollmentInput(blocked,"2026-11-01","new"),false);
 assert.equal(isEnrollmentRead({...blocked,canCreate:true},scope,studentId),false);
 assert.equal(isEnrollmentRead({...base,enrollmentNumber:"FAKE"},scope,studentId),false);
 assert.equal(isEnrollmentRead({...base,studentId:id(6)},scope,studentId),false);
 assert.equal(isEnrollmentRead({...base,state:"registered",enrollmentNumber:"INS-2026-000001",enrolledOn:"2026-11-01",admissionType:"new",canCreate:false},scope,studentId),true);
 const sql=readFileSync("supabase/proposals/s4g6b26b_enrollment_bridge_CANDIDATE_ONLY.sql","utf8");
 assert.ok(sql.includes("s4g6a_scope")&&sql.includes("auth.sessions")&&sql.includes("s4g6b24_read")&&sql.includes("year_alignment_required"));
 assert.match(sql,/INSERT INTO public\.student_enrollments\(student_id,school_year_id,class_id,status,enrolled_on,admission_type,created_by,updated_by\)/);
 assert.doesNotMatch(sql,/CREATE SEQUENCE|nextval\(|UPDATE public\.(school_years|student_enrollments|profiles)|INSERT INTO public\.class_students|DELETE FROM/i);
});

test("B2.6 class draft plan refuses a partially invalid explicit selection",async()=>{
 const {makeBatchDraftRow,planBatchDrafts}=await import("../src/features/official-documents/lib/hostedBatchDraftModel.ts");
 const row=(n)=>({...makeBatchDraftRow({studentId:"00000000-0000-4000-8000-"+String(n).padStart(12,"0"),studentName:"QA "+n,averageOn20:14,state:"ready"},null),selected:true});
 assert.equal(planBatchDrafts([row(1),row(2)]).length,2);
 assert.deepEqual(planBatchDrafts([row(1),{...row(2),body:" "}]),[]);
 assert.deepEqual(planBatchDrafts([row(1),{...row(2),status:"existing"}]),[]);
});

test("B2.6 integrated class orchestration: comments, visas, council, submission, approval, PDF, explicit visa",async()=>{
 const {makeBatchDraftRow,planBatchDrafts}=await import("../src/features/official-documents/lib/hostedBatchDraftModel.ts");
 const {defaultSuggestionRules,appreciationFromRules,distinctionFromRules}=await import("../src/features/official-documents/lib/hostedSuggestionRulesModel.ts");
 const {reviewPlan,executeReviewedBatch,emptyDecision}=await import("../src/features/official-documents/lib/hostedBatchReviewModel.ts");
 const {productionPlan,executeProductionBatch}=await import("../src/features/official-documents/lib/hostedBatchProductionModel.ts");
 const {bulletinReference}=await import("../src/features/official-documents/lib/hostedBulletinAutomation.ts");
 const {createHash}=await import("node:crypto");
 const id=n=>"00000000-0000-4000-8000-"+String(n).padStart(12,"0"),hash=s=>createHash("sha256").update(s).digest("hex"),day="2026-12-07",subjectId=id(90);
 const rules=defaultSuggestionRules();rules.distinctions.enabled=true;
 const pupils=[18,14,12,null,16,11].map((score,i)=>({studentId:id(i+1),studentName:"QA "+(i+1),averageOn20:score,state:score===null?"incomplete":"ready",draft:i===4?{id:id(95),body:"Texte déjà enregistré",createdAt:day}:null,visas:false,council:null,councilEvent:null,confirmed:false,caseState:"correction_requested",version:8,revision:2,artifact:null,visa:false}));
 const lookup=row=>pupils.find(p=>p.studentId===row.studentId);
 const old=structuredClone(pupils);
 const history=Object.freeze([{revision:1,hash:hash("R1")},{revision:2,hash:hash("R2")}]);
 const drafts=pupils.map(p=>makeBatchDraftRow(p,p.draft,false,rules));
 assert.equal(drafts.filter(r=>r.status==="eligible").length,4);
 assert.equal(drafts[3].status,"incomplete");assert.equal(drafts[4].body,"Texte déjà enregistré");
 for(const row of planBatchDrafts(drafts.map(r=>({...r,selected:r.status==="eligible"}))))lookup(row).draft={id:id(100+Number(row.studentId.slice(-2))),body:row.body,createdAt:day};
 assert.equal(pupils[4].draft.body,old[4].draft.body);
 const vp=p=>({kind:"visa",row:{subjectId,subjectName:"Français",teachers:["QA"],state:p.state,visaState:p.visas?"valid":"pending",visaAt:null,averageOn20:p.averageOn20,coefficient:2,appreciation:p.draft?.body??null,expectedDigest:hash(p.studentId+"|"+p.averageOn20+"|"+p.draft?.body),lastEventId:null,canSign:!!p.draft&&p.state==="ready",canRevoke:false}});
 const rr=(p,proof,form=emptyDecision())=>({studentId:p.studentId,studentName:p.studentName,proof,form,selected:true,outcome:"review"});
 const batch=async(rows,kind,read,write)=>executeReviewedBatch(reviewPlan(rows,kind,day),kind,day,{stopped:()=>false,read:async row=>read(lookup(row)),write:async(row,proof,decision)=>write(lookup(row),proof,decision),result:()=>{}});
 const visaRows=pupils.filter(p=>p.draft).map(p=>rr(p,vp(p)));
 // Third pupil's grades change after review. Sixth write's response is uncertain.
 pupils[2].averageOn20=13;
 const visaResult=await batch(visaRows,"visa",vp,p=>{if(p===pupils[5])throw Error("unconfirmed");p.visas=true;});
 assert.deepEqual(visaResult,{saved:3,changed:1,unconfirmed:1,remaining:0});
 assert.deepEqual(pupils.filter(p=>p.visas).map(p=>p.studentId),[id(1),id(2),id(5)]);
 const cp=p=>({kind:"council",average:p.averageOn20,view:{canPropose:p.visas&&!p.council,canConfirm:p.visas&&!!p.council&&!p.confirmed,expectedDigest:hash(p.studentId+"|"+p.averageOn20+"|"+p.visas),eventId:p.councilEvent,state:p.confirmed?"confirmed":p.council?"proposed":"none",sourceState:p.visas?"ready":"incomplete",decision:p.council}});
 const ready=pupils.filter(p=>p.visas);
 const councilRows=ready.map(p=>rr(p,cp(p),{appreciation:appreciationFromRules(p.averageOn20,rules),distinction:distinctionFromRules(p.averageOn20,rules)??"none",workSanction:"none",attendanceSanction:"none"}));
 assert.equal(reviewPlan([{...councilRows[0],form:{...councilRows[0].form,workSanction:""}}],"council-propose",day).length,0);
 assert.equal((await batch(councilRows,"council-propose",cp,(p,_,decision)=>{p.council={...decision,reference:"QA-COMMON-PV"};p.councilEvent=id(200+Number(p.studentId.slice(-2)));})).saved,3);
 const councilSnapshot=structuredClone(ready.map(p=>p.council));
 assert.equal((await batch(ready.map(p=>rr(p,cp(p))),"council-confirm",cp,p=>{p.confirmed=true;})).saved,3);
 assert.deepEqual(ready.map(p=>p.council),councilSnapshot);
 const pp=p=>{
  const caseId=id(300+Number(p.studentId.slice(-2))),state=p.caseState,digest=hash(p.studentId+"|"+p.averageOn20+"|"+p.draft?.body+"|"+JSON.stringify(p.council)),isReady=p.confirmed&&p.visas;
  const attendanceState=p===pupils[1]?"no_sessions":"observed";
  const live={pedagogy:{state:isReady?"ready":"incomplete",readySubjects:isReady?1:0,expectedSubjects:1,subjects:[{subjectId}],comments:[{subjectId:null},{subjectId}]},identityAttendance:{identity:{recordId:id(400+Number(p.studentId.slice(-2)))},attendance:{state:attendanceState}},ranking:{state:"ready"},council:{state:p.confirmed?"confirmed":"none"},visas:{subjects:[{visaState:p.visas?"valid":"stale"}]}};
  return {caseRead:{studentId:p.studentId,canSubmit:state==="correction_requested",canDecide:state!=="correction_requested",case:{caseId,version:p.version,documentRevision:p.revision,state}},professional:{studentId:p.studentId,caseId,version:p.version,documentRevision:p.revision,caseState:state,state:isReady?"ready":"incomplete",digest,canSubmit:state==="correction_requested",attendanceState,frozenProfessional:state!=="correction_requested",frozenDigest:state!=="correction_requested"?digest:null,frozenDetails:state!=="correction_requested"?{format:"SCHOOLNET_PROFESSIONAL_A4_V1"}:null},live:state==="correction_requested"?live:null,pdf:state==="approved"?{caseId,version:p.version,documentRevision:p.revision,sourceReady:true,canPrepare:!p.artifact,canPreview:!!p.artifact,canVisa:!!p.artifact&&!p.visa,pdf:p.artifact}:null};
 };
 const pr=(p,ack=false,previewSha=null)=>({studentId:p.studentId,studentName:p.studentName,proof:pp(p),selected:true,reviewed:true,ackUnknown:ack,previewSha,outcome:"review"});
 const produce=async(rows,action,write)=>executeProductionBatch(productionPlan(rows,action),action,{stopped:()=>false,read:async row=>pp(lookup(row)),write:async row=>write(lookup(row)),result:()=>{}});
 assert.deepEqual(productionPlan(ready.map(p=>pr(p)),"submit"),[]); // Unknown attendance not silently accepted.
 assert.deepEqual(productionPlan([pr(pupils[3])],"submit"),[]);
 assert.equal((await produce(ready.map(p=>pr(p,true)),"submit",p=>{p.caseState="submitted";p.version+=2;p.revision++;})).saved,3);
 assert.equal(pupils.filter(p=>p.artifact).length,0);
 const approvals=ready.map(p=>pr(p,true));
 // Do not approve a version that changes after selection.
 pupils[4].version++;
 const appr=await produce(approvals,"approve",p=>{p.caseState="approved";p.version++;});
 assert.deepEqual(appr,{saved:2,changed:1,unconfirmed:0,remaining:0});
 const approved=ready.filter(p=>p.caseState==="approved");
 assert.equal((await produce(approved.map(p=>pr(p)),"prepare",p=>{p.artifact={sha256:hash(bulletinReference(pp(p).caseRead.case.caseId,p.revision)),bytes:1000,objectValid:true};})).saved,2);
 assert.deepEqual(productionPlan(approved.map(p=>pr(p)),"visa"),[]);
 assert.deepEqual(productionPlan([pr(approved[0],true,hash("wrong"))],"visa"),[]);
 assert.equal((await produce(approved.map(p=>pr(p,true,p.artifact.sha256)),"visa",p=>{p.visa=true;})).saved,2);
 assert.equal(pupils.filter(p=>p.visa).length,2);
 assert.equal(pupils[4].caseState,"submitted");
 assert.equal(pupils[2].caseState,"correction_requested");
 assert.equal(pupils[3].caseState,"correction_requested");
 assert.equal(pupils[5].caseState,"correction_requested");
 assert.deepEqual(history,[{revision:1,hash:hash("R1")},{revision:2,hash:hash("R2")}]);
 // This is an orchestration test with synthetic I/O and PDF manifests, not actual RPC/Storage traffic.
});

test("S4-G.6-C1 preparation verifies four current proofs but never enables family publication",async()=>{
 const {publicationPreparation}=await import("../src/features/official-documents/lib/hostedPublicationPreparationModel.ts");
 const id=n=>"00000000-0000-4000-8000-"+String(n).padStart(12,"0");
 const scope={schoolId:id(1),schoolYearId:id(2),classId:id(3),periodId:id(4)},studentId=id(5),caseId=id(6),digest="a".repeat(64);
 const p={caseRead:{...scope,studentId,canDecide:true,case:{caseId,state:"approved",version:11,documentRevision:3}},professional:{...scope,studentId,caseId,version:11,documentRevision:3,caseState:"approved",state:"ready",digest,frozenDigest:digest,frozenProfessional:true,frozenDetails:{pilotOnly:true}},pdf:{caseId,version:11,documentRevision:3,state:"approved",sourceReady:true,canPreview:true,canVisa:false,visaAt:"2026-12-07T12:00:00Z",pdf:{sha256:"b".repeat(64),bytes:30901,objectValid:true}},live:null};
 const read=x=>publicationPreparation(scope,studentId,x);
 assert.equal(read(p).documentChecked,true);assert.equal(read(p).publicationEnabled,false);assert.equal(read(p).checks.filter(x=>x.status==="verified").length,4);
 for(const invalid of [null,{...p,caseRead:{...p.caseRead,canDecide:false}},{...p,caseRead:{...p.caseRead,studentId:id(7)}},{...p,professional:{...p.professional,version:10}},{...p,professional:{...p.professional,digest:"c".repeat(64)}},{...p,pdf:{...p.pdf,documentRevision:2}},{...p,pdf:{...p.pdf,pdf:{...p.pdf.pdf,objectValid:false}}},{...p,pdf:{...p.pdf,visaAt:null,canVisa:true}}]){
  const r=read(invalid);assert.equal(r.documentChecked,false);assert.equal(r.publicationEnabled,false);
 }
 assert.equal(read({...p,pdf:null}).checks[2].status,"unverified");
 assert.equal(read({...p,pdf:{...p.pdf,visaAt:null,canVisa:true}}).checks[3].status,"missing");
 const ui=readFileSync("src/features/official-documents/components/HostedPublicationPreparationPanel.tsx","utf8");
 assert.match(ui,/readProductionProof\(scope,student.studentId,"visa"\)/);
 assert.doesNotMatch(ui,/actProduction\(|performHostedPdf\(|\.rpc\(|\.functions\.invoke\(|\.storage\.|publication_executed|publication_authorized/);
 assert.match(ui,/Accès des familles fermé/);
 const batch=readFileSync("src/features/official-documents/components/HostedBatchProductionPanel.tsx","utf8");
 assert.match(batch,/Enregistrer le visa administratif/);
 assert.match(batch,/Visa administratif enregistré/);
});
