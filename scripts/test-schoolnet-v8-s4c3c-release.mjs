import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import {
  isOfficialCurriculum, isOfficialGeneralPreview, displayGeneralAverage,
  summarizeGeneralStudents, filterGeneralStudents,
} from "../src/features/schools/lib/schoolOfficialGeneralAveragesModel.ts";

const read = (name) => readFileSync(new URL("../" + name, import.meta.url), "utf8");
const page = read("src/features/schools/pages/LocalSchoolOfficialGeneralAverages.tsx");
const api = read("src/features/schools/lib/schoolOfficialGeneralAveragesApi.ts");
const nav = read("src/layouts/DashboardLayout.tsx");
const router = read("src/routes/router.tsx");
const kernel = read("supabase/proposals/s4c3c3_official_curriculum_and_general_average_kernel.sql");
const rpc = read("supabase/proposals/s4c3c3_school_admin_official_general_averages_rpc.sql");
const scope = {
  schoolId: "00000000-0000-4000-8000-000000000011",
  schoolYearId: "00000000-0000-4000-8000-000000000020",
  classId: "00000000-0000-4000-8000-000000000031",
  periodId: "00000000-0000-4000-8000-000000000041",
};
const student = (state,averageOn20,readySubjects) => ({
  studentId: "00000000-0000-4000-8000-000000000052",
  studentName: "Élève de vérification",
  state,averageOn20,expectedSubjects:2,readySubjects,
});

test("V8 C3C: reuse real school-management context, no hardcoded students or mock UI", () => {
  assert.match(page,/getAdminSchools\(\)/);
  assert.match(page,/getActiveSchoolAdmins\(\)/);
  assert.match(page,/filterSchoolsForLocalAdmin/);
  assert.match(page,/getSchoolGradeConfiguration\(schoolIdToLoad\)/);
  assert.doesNotMatch(page,/schoolnet_c3c4_demo|localDemo|makeDemo|DEMO_SCHOOLS|makeDemoCurriculum/);
});

test("V8 C3C: auth role and user scope gate each school configuration and preview", () => {
  assert.match(page,/user\.role === "school_admin"/);
  assert.match(page,/!user\.isDemo/);
  assert.match(page,/ownerKey, selectedSchoolId, revision/);
  assert.match(page,/ownerKey, selectedSchool\.id, activeYearId, activeClassId, activePeriodId/);
});

test("V8 C3C: missing SQL remains explicit, never replaced by test scores", () => {
  assert.match(page,/officialGeneralActivationPending\(cause\)/);
  assert.match(page,/Activation SQL en attente/);
  assert.match(page,/Aucune note fictive ne remplace les données réelles/);
  assert.doesNotMatch(api,/fallback|DEMO|makeDemo/);
  assert.match(api,/supabase\.rpc\("schoolnet_school_official_curriculum"/);
  assert.match(api,/supabase\.rpc\("schoolnet_school_official_general_averages"/);
});

test("V8 C3C: a published genuine zero remains a result and missing data is not zero", () => {
  const ready=student("ready",0,2);
  assert.equal(isOfficialGeneralPreview({
    ...scope,schoolAdminScoped:true,previewOnly:true,state:"preview",
    expectedSubjects:2,studentCount:1,students:[ready],
  },scope),true);
  assert.equal(displayGeneralAverage(ready).includes("0,00"),true);
  const missing=student("incomplete",null,1);
  assert.equal(displayGeneralAverage(missing),"—");
  assert.equal(isOfficialGeneralPreview({
    ...scope,schoolAdminScoped:true,previewOnly:true,state:"preview",
    expectedSubjects:2,studentCount:1,students:[{...missing,averageOn20:0}],
  },scope),false);
});

test("V8 C3C: unchanged official curriculum schema, no cross-school injection", () => {
  const curriculum = {...scope,status:"approved",approvedAt:new Date().toISOString(),
    subjects:[{subjectId:"math",subjectName:"Mathématiques",coefficient:2}]};
  assert.equal(isOfficialCurriculum(curriculum,scope),true);
  assert.equal(isOfficialCurriculum({...curriculum,schoolId:"other"},scope),false);
  assert.equal(isOfficialCurriculum({...curriculum,subjects:[]},scope),false);
  assert.equal(isOfficialCurriculum({...curriculum,subjects:[...curriculum.subjects,...curriculum.subjects]},scope),false);
});

test("V8 C3C: filter is presentation-only and does not invent results", () => {
  const rows=[student("ready",0,2),{...student("incomplete",null,1),studentId:"a2",studentName:"Autre élève"}];
  assert.equal(summarizeGeneralStudents(rows).ready,1);
  assert.equal(summarizeGeneralStudents(rows).incomplete,1);
  assert.equal(filterGeneralStudents(rows,"AUTRE","incomplete").length,1);
  assert.equal(rows[1].averageOn20,null);
});

test("V8 C3C: existing school routes are reused; no separate mock application", () => {
  assert.match(router,/path: "school\/official-general-averages", element: <LocalSchoolOfficialGeneralAverages/);
  assert.match(nav,/to="\/app\/school\/official-general-averages"/);
  assert.match(router,/RoleGate/);
  assert.doesNotMatch(router,/schoolnet_c3c4_demo/);
});

test("V8 C3C: private SQL and grants never publish or rewrite submitted marks", () => {
  assert.match(kernel,/school_official_curricula ENABLE ROW LEVEL SECURITY/);
  assert.match(kernel,/school_official_curriculum_subjects ENABLE ROW LEVEL SECURITY/);
  assert.match(rpc,/auth\.uid\(\) IS NULL/);
  assert.match(rpc,/m\.member_role='school_admin' AND m\.status='active'/);
  assert.match(rpc,/submission\.status::text='published'/);
  assert.match(rpc,/submission\.published_at IS NOT NULL/);
  assert.doesNotMatch(rpc,/\b(INSERT|UPDATE|DELETE)\s+(INTO\s+|FROM\s+)?public\.(assessment_submissions|report_cards|student_period_averages)/i);
  assert.doesNotMatch(kernel,/\b(INSERT|UPDATE|DELETE)\s+(INTO\s+|FROM\s+)?public\.(assessment_submissions|report_cards)/i);
});

test("V8 C3C: production SQL migration is archived once, and real JWT test stack stays localhost", () => {
  const migrations = readdirSync(new URL("../supabase/migrations/",import.meta.url));
  const official = migrations.filter((x)=>/schoolnet_v8_s4c3c_official_general_averages_20261130/i.test(x));
  assert.deepEqual(official,["20261130091246_schoolnet_v8_s4c3c_official_general_averages_20261130.sql"]);
  const installed = read("supabase/migrations/" + official[0]);
  assert.match(installed,/CREATE TABLE schoolnet_private\.school_official_curricula/);
  assert.match(installed,/CREATE FUNCTION public\.schoolnet_school_official_general_averages/);
  assert.doesNotMatch(installed,/\bDROP\s+(TABLE|SCHEMA|FUNCTION)\b|\bTRUNCATE\b/i);
  const ci=read(".github/workflows/schoolnet-v8-s4c3c-release-ci.yml");
  assert.match(ci,/supabase start/);
  assert.match(ci,/supabase stop --no-backup/);
  assert.match(ci,/127\.0\.0\.1:55421/);
  assert.doesNotMatch(ci,/db push|apply_migration|SUPABASE_ACCESS_TOKEN|SUPABASE_DB_URL/);
});

test("V8 C3C: branch preview disabled until official approval", () => {
  const file=JSON.parse(read("vercel.json"));
  assert.equal(file.git.deploymentEnabled["feature/schoolnet-v8-s4c3c-release-candidate-20261130"],false);
});