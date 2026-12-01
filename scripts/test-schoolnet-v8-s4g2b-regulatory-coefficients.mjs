import {readFileSync} from "node:fs";
import {test} from "node:test";
import assert from "node:assert/strict";
const read=p=>readFileSync(p,"utf8");
const sql=read("supabase/proposals/s4g2b_regulatory_coefficient_registry_CANDIDATE_ONLY.sql");
const api=read("src/features/schools/lib/regulatoryCoefficientApi.ts");
const panel=read("src/features/schools/components/RegulatoryCoefficientPanel.tsx");
const admin=read("src/features/schools/pages/LocalSchoolGradeConfiguration.tsx");
const teacher=read("src/features/teacher/pages/TeacherCoefficients.tsx");
test("versioned private reference and explicit scope",()=>{
 assert.equal((sql.match(/ENABLE ROW LEVEL SECURITY/g)||[]).length,4);
 assert.match(sql,/source_sha256 IS NOT NULL/);
 assert.match(sql,/S4G2B_VALIDATED_IMMUTABLE/);
 assert.match(sql,/v.school_year_id=c.school_year_id AND v.state='validated'/);
 assert.match(sql,/pr.level_id=c.level_id/);
 assert.match(sql,/PRIMARY KEY\(class_id,period_id\)/);
 assert.match(sql,/REVOKE ALL ON schoolnet_private.regulatory_coefficient_versions/);
});
test("read-only authorized comparison, no guessed weights or modification",()=>{
 assert.match(sql,/c3c_catalog_admin\(p_school\)/);
 assert.match(sql,/is_admin OR a.teacher_id=caller/);
 assert.match(sql,/m.revoked_at IS NULL/);
 assert.match(sql,/'previewOnly',true/);
 assert.match(sql,/WHEN pr.id IS NULL THEN 'unbound'/);
 assert.match(sql,/WHEN rule.subject_id IS NULL THEN 'missing_rule'/);
 assert.doesNotMatch(sql,/(INSERT INTO|UPDATE|DELETE FROM)\s+schoolnet_private\.school_period_subject_coefficients/i);
 assert.match(api,/v.previewOnly!==true/);
 assert.match(api,/v.schoolYearId!==yearId/);
});
test("existing pages render comparison without replacing configured coefficient controls",()=>{
 assert.match(admin,/<RegulatoryCoefficientPanel/);
 assert.match(teacher,/<RegulatoryCoefficientPanel/);
 assert.match(teacher,/classId=\{assigned.classId\} subjectId=\{assigned.subjectId\}/);
 assert.match(panel,/r.referenceCoefficient\?\?"—"/);
 assert.match(panel,/Aucun coefficient n'est appliqué automatiquement/);
 assert.match(admin,/saveSchoolSubjectCoefficient/);
 assert.match(teacher,/saveTeacherAssessmentCoefficient/);
});
