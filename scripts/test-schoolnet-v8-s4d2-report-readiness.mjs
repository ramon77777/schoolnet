import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import {
  isOfficialReportReadiness, reportReadinessLabel,
  validOfficialReportScope,
} from "../src/features/schools/lib/schoolOfficialReportReadinessModel.ts";

const school="00000000-0000-4000-8000-000000000001";
const other="00000000-0000-4000-8000-000000000002";
const year="00000000-0000-4000-8000-000000000051";
const classId="00000000-0000-4000-8000-000000000031";
const period="00000000-0000-4000-8000-000000000041";
const scope={schoolId:school,schoolYearId:year,classId,periodId:period};
const ready={
  ...scope,previewOnly:true,state:"preview",expectedSubjects:3,studentCount:2,
  readyCount:2,incompleteCount:0,notConfiguredCount:0,
  canGenerate:false,canPublish:false,
};
const source=path=>readFileSync(new URL("../"+path,import.meta.url),"utf8");

test("S4-D.2: strict school+year+class+period and complete preview",()=>{
  assert.equal(validOfficialReportScope(scope),true);
  assert.equal(isOfficialReportReadiness(ready,scope),true);
  assert.match(reportReadinessLabel(ready),/validation du bulletin encore requise/);
  assert.equal(isOfficialReportReadiness(ready,{...scope,schoolId:other}),false);
  assert.equal(validOfficialReportScope({...scope,schoolId:"invalid"}),false);
});
test("S4-D.2: no curriculum is not a fabricated zero or a ready class",()=>{
  const pending={...ready,state:"not_configured",expectedSubjects:0,
    studentCount:0,readyCount:0};
  assert.equal(isOfficialReportReadiness(pending,scope),true);
  assert.match(reportReadinessLabel(pending),/Programme officiel/);
  assert.equal(isOfficialReportReadiness({...pending,studentCount:3},scope),false);
  assert.equal(isOfficialReportReadiness({...ready,studentCount:0,readyCount:0},scope),true);
  assert.match(reportReadinessLabel({...ready,studentCount:0,readyCount:0}),/Aucun élève/);
});
test("S4-D.2: incomplete, missing coefficients and malformed counts are rejected or labelled",()=>{
  const incomplete={...ready,readyCount:1,incompleteCount:1};
  const missing={...ready,readyCount:0,notConfiguredCount:2};
  assert.equal(isOfficialReportReadiness(incomplete,scope),true);
  assert.equal(isOfficialReportReadiness(missing,scope),true);
  assert.match(reportReadinessLabel(incomplete),/incomplètes/);
  assert.match(reportReadinessLabel(missing),/non configurés/);
  for(const x of [
    {...ready,readyCount:1},
    {...ready,expectedSubjects:-1},
    {...ready,studentCount:NaN},
    {...ready,canGenerate:true},
    {...ready,canPublish:true},
    {...ready,previewOnly:false},
    {...ready,generalAverage:12.4},
    {...ready,students:[{studentName:"PII"}]},
    {...ready,rank:1},
    {...ready,schoolYearId:other},
    {...ready,state:"published"},
  ])assert.equal(isOfficialReportReadiness(x,scope),false);
});
test("S4-D.2: browser never fetches individual official averages or legacy report cards",()=>{
  const api=source("src/features/schools/lib/schoolOfficialReportReadinessApi.ts");
  const page=source("src/features/schools/pages/LocalSchoolOfficialReportReadiness.tsx");
  assert.match(api,/supabase\.rpc\(\s*"schoolnet_school_official_report_readiness"/);
  assert.doesNotMatch(api+page,/supabase\.rpc\(\s*"(?:generate_report_card|publish_admin_report_card|schoolnet_school_official_general_averages)"/);
  assert.doesNotMatch(api+page,/\.from\(["'](?:report_cards|report_card_subjects|assessment_submissions|profiles)["']\)/);
  assert.match(page,/getLocalSchoolClasses/);
  assert.match(page,/getSchoolGradeConfiguration/);
  assert.match(page,/filterSchoolsForLocalAdmin/);
  assert.match(page,/readinessFor === previewKey/);
  assert.match(page,/user\.role === "school_admin"/);
  assert.doesNotMatch(api+page,/\.(?:insert|upsert|update|delete)\(/);
});
test("S4-D.2: only the school_admin route and its menu contain the feature",()=>{
  const routes=source("src/routes/router.tsx");
  const layout=source("src/layouts/DashboardLayout.tsx");
  assert.match(routes,/element: <RoleGate allowed=\{\["school_admin"\]\} \/>/);
  assert.match(routes,/path: "school\/report-readiness", element: <LocalSchoolOfficialReportReadiness \/>/);
  assert.match(layout,/to="\/app\/school\/report-readiness"/);
});
test("S4-D.2: SQL is an invoker-only aggregation and explicitly forbids publication",()=>{
  const sql=source("supabase/proposals/s4d2_official_report_readiness_CANDIDATE_ONLY.sql");
  assert.match(sql,/CANDIDATE ONLY/);
  assert.match(sql,/SECURITY INVOKER/);
  assert.match(sql,/schoolnet_private\.school_official_general_averages/);
  assert.match(sql,/schoolnet_private\.is_school_admin_for\(p_school_id\)/);
  assert.match(sql,/'canGenerate',false,'canPublish',false/);
  assert.match(sql,/REVOKE ALL ON FUNCTION/);
  assert.match(sql,/GRANT EXECUTE ON FUNCTION/);
  assert.doesNotMatch(sql,/\b(?:INSERT INTO|UPDATE public\.|DELETE FROM|DROP TABLE|TRUNCATE)\b/i);
});


test("S4-D.2 integrated: no false zero before programme approval, prior routes preserved",()=>{
 const p=source("src/features/schools/pages/LocalSchoolOfficialReportReadiness.tsx");
 assert.match(p,/shown\.state === "not_configured" \? "—" : shown\.studentCount/);
 assert.match(p,/to="\/app\/school\/official-general-averages"/);
 const routes=source("src/routes/router.tsx");
 for(const route of ["school/academic-subjects","school/official-general-averages","school/attendance","school/report-readiness","school/report-specimen","school/approval-lab","student/bulletins-v2-lab","parent/bulletins-v2-lab"])
  assert.ok(routes.includes('path: "'+route+'"'));
});
