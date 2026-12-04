import {readFileSync} from "node:fs";
import {test} from "node:test";
import assert from "node:assert/strict";
const read=p=>readFileSync(p,"utf8");
const sql=read("supabase/proposals/s4g2a_teacher_assessment_coefficient_ownership_CANDIDATE_ONLY.sql");
const admin=read("src/features/schools/pages/LocalSchoolGradeConfiguration.tsx");
const api=read("src/features/schools/lib/schoolGradeConfigurationApi.ts");
const teacher=read("src/features/teacher/pages/TeacherCoefficients.tsx");
const teacherApi=read("src/features/teacher/lib/teacherCoefficientApi.ts");
test("S4G2A: retire both administrative write paths, preserve teacher access",()=>{
 assert.match(sql,/CREATE OR REPLACE FUNCTION schoolnet_private\.school_set_assessment_coefficient/);
 assert.match(sql,/CREATE OR REPLACE FUNCTION public\.schoolnet_school_set_assessment_coefficient/);
 assert.equal((sql.match(/RAISE EXCEPTION 'S4G2A_ASSESSMENT_COEFFICIENT_TEACHER_ONLY'/g)||[]).length,2);
 assert.match(sql,/REVOKE ALL ON FUNCTION public\.schoolnet_school_set_assessment_coefficient/);
 assert.match(sql,/schoolnet_private\.school_set_assessment_coefficient\(uuid,uuid,uuid,numeric,boolean\)\s+FROM PUBLIC,anon,authenticated/);
 assert.doesNotMatch(sql,/(INSERT INTO|UPDATE|DELETE FROM)\s+(public\.|schoolnet_private\.)/i);
});
test("S4G2A: admin reads saved values only; teacher retains write form",()=>{
 assert.doesNotMatch(admin,/saveSchoolAssessmentCoefficient|setAssessmentValues|function saveAssessment/);
 assert.doesNotMatch(api,/schoolnet_school_set_assessment_coefficient/);
 assert.match(admin,/Consultation uniquement/);
 assert.match(admin,/configured&&existingHere\?a\.coefficient:"Non défini"/);
 assert.match(teacher,/saveTeacherAssessmentCoefficient/);
 assert.match(teacherApi,/rpc\("schoolnet_teacher_set_assessment_coefficient"/);
});
test("S4G2A: subject transition and administrative calendar remain explicit",()=>{
 assert.match(admin,/configuration transitoire/);
 assert.match(admin,/saveSchoolSubjectCoefficient/);
 assert.match(admin,/saveSchoolGradePeriod/);
 assert.match(admin,/lockSchoolGradePeriod/);
 assert.match(teacher,/référentiel réglementaire/);
});
