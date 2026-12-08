import {readFileSync} from "node:fs";
import {test} from "node:test";
import assert from "node:assert/strict";
const read=p=>readFileSync(p,"utf8");
const sql=read("supabase/proposals/s4g1_class_principal_mandate_CANDIDATE_ONLY.sql");
const api=read("src/features/schools/lib/schoolClassPrincipalApi.ts");
const ui=read("src/features/schools/components/ClassPrincipalPanel.tsx");
const page=read("src/features/schools/pages/LocalSchoolAssignments.tsx");
test("S4G1 private versioned mandate, no client table writes",()=>{
 assert.match(sql,/CREATE UNIQUE INDEX school_class_principal_one_current/);
 assert.match(sql,/ENABLE ROW LEVEL SECURITY/);
 assert.match(sql,/REVOKE ALL ON schoolnet_private\.school_class_principal_mandates FROM PUBLIC,anon,authenticated/);
 assert.match(sql,/m\.assigned_at=d\.membership_assigned_at/);
 assert.match(sql,/assignment_snapshot->>a\.id::text\)::timestamptz=a\.assigned_at/);
});
test("S4G1 nomination preserves existing authorization and origin checks",()=>{
 assert.match(sql,/assert_s3c_access\(p_school,true\)/);
 assert.match(sql,/c3c_catalog_admin\(p_school\)/);
 assert.match(sql,/old_id IS DISTINCT FROM p_expected/);
 assert.match(sql,/S4G1_TEACHER_NOT_ASSIGNED/);
 assert.match(sql,/SECURITY INVOKER/);
 assert.doesNotMatch(sql,/UPDATE schoolnet_private\.school_official_assessment_coefficients/);
});
test("S4G1 UI uses scoped RPC and read-only build policy",()=>{
 assert.match(api,/value\.schoolId!==schoolId\|\|value\.classId!==classId\|\|value\.schoolYearId!==yearId/);
 assert.match(api,/areSchoolAssignmentsReadOnly\(\)/);
 assert.match(api,/p_expected_mandate_id:expectedId/);
 assert.match(page,/<ClassPrincipalPanel key=\{user\.id/);
 assert.match(page,/readOnly=\{readOnlyPreview\}/);
 assert.match(ui,/!readOnly&&!busy&&!saving/);
});
