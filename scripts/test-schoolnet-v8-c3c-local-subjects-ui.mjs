import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const read = (path) => readFileSync(new URL("../"+path, import.meta.url), "utf8");
const api = read("src/features/schools/lib/schoolLocalAcademicSubjectsApi.ts");
const page = read("src/features/schools/pages/LocalSchoolAcademicSubjects.tsx");
const router = read("src/routes/router.tsx");
const nav = read("src/layouts/DashboardLayout.tsx");
const official = read("src/features/schools/lib/schoolOfficialSubjectCatalogApi.ts");

test("C3C local UI: route and navigation are school_admin-only", () => {
  assert.match(router,/path: "school\/academic-subjects", element: <LocalSchoolAcademicSubjects/);
  assert.match(router,/element: <RoleGate allowed=\{\["school_admin"\]\} \/>/);
  assert.match(nav,/to="\/app\/school\/academic-subjects"/);
  assert.match(page,/user\.role === "school_admin" && !user\.isDemo/);
});
test("C3C local UI: school selection derives from verified local administration", () => {
  assert.match(page,/getAdminSchools\(\)/);
  assert.match(page,/getActiveSchoolAdmins\(\)/);
  assert.match(page,/filterSchoolsForLocalAdmin\(all, members, uid\)/);
  assert.match(page,/selectedSchool\.id/);
});
test("C3C local UI: data access explicitly rejects school B subjects", () => {
  assert.match(api,/\.select\("id,school_id,code,name,is_active"\)/);
  assert.match(api,/row\.school_id !== schoolId/);
  assert.match(api,/Accès à une matière étrangère refusé/);
});
test("C3C local UI: before SQL activation, no fake school subjects or false successful writes", () => {
  assert.match(api,/localCatalogActivationPending/);
  assert.match(api,/state: "pending", subjects: \[\]/);
  assert.match(page,/migration SQL en attente de validation/);
  assert.match(page,/state === "ready"/);
  assert.doesNotMatch(page,/DEMO_SCHOOLS|mockSubjects|public_subjects/);
});
test("C3C local UI: subject creation is school-scoped with explicit consent", () => {
  assert.match(page,/window\.confirm/);
  assert.match(page,/createSchoolAcademicSubject\(selectedSchool\.id, cleanName, user\.id\)/);
  assert.match(api,/school_id: schoolId, name: name\.trim\(\)/);
  assert.match(api,/created_by: userId, updated_by: userId/);
  assert.doesNotMatch(api,/service_role|public_subjects|assessment_submissions/);
});
test("C3C local UI: official catalogue only returns selected active subjects", () => {
  assert.match(official,/loadSchoolAcademicCatalog\(schoolId\)/);
  assert.match(official,/row\.selected && row\.isActive/);
  assert.match(official,/academicCatalog\.state !== "ready"/);
  assert.doesNotMatch(official,/\.insert\(|\.update\(|\.upsert\(/);
});

test("C3C local UI: multi-school admins fetch only global + selected school", () => {
  assert.match(api, /school_id\.is\.null,school_id\.eq\./);
  assert.match(official, /loadSchoolAcademicCatalog\(schoolId\)/);
  assert.match(page, /catalogFor === schoolId/);
  assert.match(page, /catalogFor === selectedSchool\?\.id/);
});

test("C3C selects public source identities through the authorized RPC", () => {
  assert.match(api,/from\("schoolnet_school_academic_catalog"\)/);
  assert.match(api,/rpc\("schoolnet_school_public_subject_options"/);
  assert.match(api,/rpc\("schoolnet_school_select_public_subject"/);
  assert.match(api,/p_public_subject_id: publicSubjectId/);
  assert.match(page,/selectSchoolPublicSubject\(selectedSchool\.id, pendingSelection\.id\)/);
  assert.match(page,/<select id="school-public-subject"/);
  assert.match(page,/removeCommonSchoolSubject\(selectedSchool\.id, item\.id\)/);
  assert.match(page,/23503/);
  assert.doesNotMatch(page,/setCode\(|cleanCode/);
  assert.match(page,/généré automatiquement/);
});
