import {test} from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {isDraftRead,isDraftRoster,isCoordinationPreview,isPrincipalClasses} from "../src/features/official-documents/lib/pedagogicalBulletinDraftModel.ts";
const id=n=>"00000000-0000-4000-8000-"+String(n).padStart(12,"0");
const scope={schoolId:id(1),schoolYearId:id(2),classId:id(3),periodId:id(4)};
const studentId=id(5),subjectId=id(6),createdAt="2026-12-01T12:00:00Z";
const comment={id:id(7),body:"Fictif",createdAt};
test("own draft contract prevents cross-scope and unexpected data",()=>{
 const v={...scope,studentId,subjectId,draft:comment};
 assert.equal(isDraftRead(v,scope,studentId,subjectId),true);
 assert.equal(isDraftRead(v,scope,id(8),subjectId),false);
 assert.equal(isDraftRead({...v,draft:{...comment,rawScores:[]}},scope,studentId,subjectId),false);
 assert.equal(isDraftRead({...v,draft:null},scope,studentId,subjectId),true);
});
test("coordination summary excludes raw grades and validates subject/comment scope",()=>{
 const v={...scope,studentId,studentName:"Élève fictif",projection:"schoolnet_v2_pedagogical_draft_v1",pedagogicalScoped:true,previewOnly:true,documentState:"provisional",state:"ready",averageOn20:20,expectedSubjects:1,readySubjects:1,subjects:[{subjectId,subjectName:"Mathématiques",coefficient:2,averageOn20:20,state:"ready",includedAssessments:1,publishedAssessments:1,missingAssessments:0}],comments:[{...comment,subjectId,authorName:"Enseignant fictif"}],canEditGeneral:true};
 assert.equal(isCoordinationPreview(v,scope,studentId),true);
 assert.equal(isCoordinationPreview({...v,previewOnly:false},scope,studentId),false);
 assert.equal(isCoordinationPreview({...v,comments:[{...v.comments[0],subjectId:id(99)}]},scope,studentId),false);
 assert.equal(isCoordinationPreview({...v,averageOn20:21},scope,studentId),false);
 assert.equal(isCoordinationPreview({...v,schoolYearId:id(9)},scope,studentId),false);
});
test("scoped roster and principal catalog",()=>{
 const v={...scope,students:[{studentId,studentName:"Élève fictif"}],canEditGeneral:false};
 assert.equal(isDraftRoster(v,scope),true);
 assert.equal(isDraftRoster({...v,students:[v.students[0],v.students[0]]},scope),false);
 assert.equal(isPrincipalClasses([]),true);
 assert.equal(isPrincipalClasses([{id:id(8),schoolId:scope.schoolId,classId:scope.classId,schoolYearId:scope.schoolYearId,className:"6e A",schoolName:"Fictif",schoolYear:"2026-2027"}]),true);
});
test("separate authorizations, immutable history and no publication",()=>{
 const read=p=>readFileSync(p,"utf8");
 const sql=read("supabase/proposals/s4g4a_pedagogical_bulletin_drafts_CANDIDATE_ONLY.sql");
 assert.match(sql,/s4g1_principal_effective/);
 assert.match(sql,/c3c3_require_school_admin/);
 assert.match(sql,/S4G4_TEACHER_REQUIRED/);
 assert.match(sql,/S4G4_STALE_DRAFT/);
 assert.match(sql,/BEFORE UPDATE OR DELETE ON schoolnet_private\.school_bulletin_pedagogical_draft_events/);
 assert.match(sql,/compute_official_general_average_preview/);
 assert.doesNotMatch(sql,/(UPDATE|INSERT INTO|DELETE FROM)\s+public\.(assessment_submissions|report_cards)/i);
 const school=read("src/features/schools/pages/LocalSchoolBulletinConsultation.tsx");
 assert.match(school,/teacher=\{false\}/);
 const ui=read("src/features/official-documents/components/PedagogicalBulletinDraftPanels.tsx");
 assert.match(ui,/teacher&&data.canEditGeneral&&<DraftEditor/);
 assert.match(ui,/saveOwnDraft/);
 const api=read("src/features/official-documents/lib/pedagogicalBulletinDraftApi.ts");
 assert.doesNotMatch(api,/\.from\(/);
});
