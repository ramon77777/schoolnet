import {test} from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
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
