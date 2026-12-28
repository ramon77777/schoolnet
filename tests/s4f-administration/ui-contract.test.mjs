import { readFileSync } from "node:fs";
import test from "node:test";
import assert from "node:assert/strict";
const read=path=>readFileSync(path,"utf8");
const api=read("src/features/schools/lib/localSchoolAdministrationApi.ts");
const panel=read("src/features/schools/components/LocalSchoolAdministrationPanel.tsx");
const dashboard=read("src/features/schools/pages/LocalSchoolDashboard.tsx");
test("S4-F only reads current school administration and reuses S2-B",()=>{
  assert.match(api,/await getLocalSchoolClassCatalog\(schoolId\)/);
  assert.match(api,/\.eq\("user_id", userId\)\.eq\("member_role", "school_admin"\)/);
  assert.match(api,/\.select\("action,created_at"\)/);
  assert.match(api,/\.eq\("school_id", schoolId\)/);
  assert.doesNotMatch(api,/\.insert\(|\.update\(|\.delete\(|\.upsert\(|student_enrollments|service_role|auth\.users|target_user_id|actor_id/);
});
test("scope refresh and CSV cannot return another identity's data",()=>{
  assert.match(dashboard,/user\?\.role === "school_admin"/);
  assert.match(dashboard,/state\.viewerId === viewerId/);
  assert.match(dashboard,/key=\{viewerId \+ ":" \+ selectedSchool\.id\}/);
  assert.match(panel,/currentRequest !== request\.current/);
  assert.match(panel,/getLocalAdministration\(schoolId\)\.then\(fresh/);
  assert.match(api,/auditActionLabel\(event\.action\)/);
  assert.doesNotMatch(panel,/actor_id|target_user_id/);
});
