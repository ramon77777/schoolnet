import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const sql = readFileSync(new URL("../supabase/proposals/s4c3c_v8_school_local_academic_subjects_CANDIDATE_ONLY.sql", import.meta.url), "utf8");

test("C3C local: candidate is a transactional proposal, never a production migration", () => {
  assert.match(sql, /CANDIDATE ONLY -- NEVER APPLY/);
  assert.match(sql, /BEGIN;/);
  assert.match(sql, /COMMIT;/);
  assert.doesNotMatch(sql, /DROP TABLE|TRUNCATE|DELETE FROM public\.academic_subjects/i);
});
test("C3C local: nullable school owner preserves all legacy global UUIDs", () => {
  assert.match(sql, /ADD COLUMN school_id uuid NULL/);
  assert.match(sql, /REFERENCES public\.schoolnet_schools\(id\) ON DELETE RESTRICT/);
  assert.doesNotMatch(sql, /UPDATE public\.academic_subjects SET|ALTER COLUMN id/i);
});
test("C3C local: code and name unique by global or local scope", () => {
  assert.match(sql, /academic_subjects_global_code_ci_idx/);
  assert.match(sql, /academic_subjects_local_code_ci_idx/);
  assert.match(sql, /academic_subjects_global_name_ci_idx/);
  assert.match(sql, /academic_subjects_local_name_ci_idx/);
  assert.match(sql, /C3C_LOCAL_CLASHES_WITH_COMMON/);
});
test("C3C local: remove permissive authenticated read and prevent writing another school's subjects", () => {
  assert.match(sql, /DROP POLICY IF EXISTS academic_subjects_read_authenticated/);
  assert.match(sql, /CREATE POLICY academic_subjects_catalog_read/);
  assert.match(sql, /member\.user_id=\(SELECT auth\.uid\(\)\)/);
  assert.match(sql, /member\.status='active' AND member\.revoked_at IS NULL/);
  assert.match(sql, /CREATE POLICY academic_subjects_local_insert/);
  assert.match(sql, /schoolnet_private\.is_school_admin_for\(school_id\)/);
  assert.match(sql, /C3C_LOCAL_OWNER_IMMUTABLE/);
});
test("C3C local: privileged foreign-key writes cannot cross schools even when school_id changes", () => {
  assert.match(sql, /CREATE FUNCTION schoolnet_private\.c3c_subject_fk_scope_guard/);
  assert.match(sql, /BEFORE INSERT OR UPDATE ON %I\.%I/);
  assert.doesNotMatch(sql, /BEFORE INSERT OR UPDATE OF subject_id ON %I\.%I/);
  for (const table of [
    "public.schoolnet_school_teacher_subject_assignments",
    "schoolnet_private.school_course_links",
    "public.schoolnet_school_assignment_events",
    "schoolnet_private.school_teacher_coefficient_events",
    "schoolnet_private.school_official_curriculum_subjects",
    "schoolnet_private.school_period_subject_coefficients",
    "public.class_subject_settings",
    "public.course_subjects"
  ]) assert.ok(sql.includes("'"+table+"'"), "missing protected reference: "+table);
  assert.match(sql, /C3C_LOCAL_SUBJECT_OUTSIDE_SCHOOL/);
  assert.match(sql, /C3C_LOCAL_PERIOD_CLASS_MISMATCH/);
});
test("C3C local: no publication or grade modifications", () => {
  assert.doesNotMatch(sql, /INSERT INTO public\.assessment_submissions|UPDATE public\.assessment_submissions|INSERT INTO public\.report_cards|UPDATE public\.report_cards/i);
});
