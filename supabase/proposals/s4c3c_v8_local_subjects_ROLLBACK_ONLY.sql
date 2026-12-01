-- SCHOOLNET V8 / S4-C.3-C local subjects: guarded schema rollback.
-- NOT A MIGRATION; do not execute without separate GO. Only safe before local data exists.
BEGIN;
SET LOCAL lock_timeout='10s';
LOCK TABLE public.academic_subjects IN ACCESS EXCLUSIVE MODE;
DO $guard$
BEGIN
 IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='academic_subjects' AND column_name='school_id')
 THEN RAISE EXCEPTION 'ROLLBACK_NOT_INSTALLED'; END IF;
 IF EXISTS(SELECT 1 FROM public.academic_subjects WHERE school_id IS NOT NULL)
 THEN RAISE EXCEPTION 'ROLLBACK_STOP_LOCAL_DATA_EXISTS'; END IF;
 IF EXISTS(SELECT 1 FROM public.academic_subjects GROUP BY code HAVING count(*)>1)
 THEN RAISE EXCEPTION 'ROLLBACK_STOP_DUPLICATE_CODE'; END IF;
END $guard$;
-- Restore the original S3-C catalogue function source before removing school_id.
DO $restore$
DECLARE def text; old_fragment text := 'FROM public.academic_subjects s WHERE s.is_active AND (s.school_id IS NULL OR s.school_id=p_school_id)';
BEGIN
 SELECT pg_get_functiondef('schoolnet_private.local_school_assignment_catalog(uuid)'::regprocedure) INTO def;
 IF (length(def)-length(replace(def,old_fragment,'')))<>length(old_fragment)
 THEN RAISE EXCEPTION 'ROLLBACK_STOP_CATALOG_CHANGED'; END IF;
 EXECUTE replace(def,old_fragment,'FROM public.academic_subjects s WHERE s.is_active');
END $restore$;
DO $triggers$
DECLARE t text; parts text[];
BEGIN
 FOREACH t IN ARRAY ARRAY['public.schoolnet_school_teacher_subject_assignments','schoolnet_private.school_course_links','public.schoolnet_school_assignment_events','schoolnet_private.school_teacher_coefficient_events','schoolnet_private.school_official_curriculum_subjects','schoolnet_private.school_period_subject_coefficients','public.class_subject_settings','public.course_subjects'] LOOP
  parts:=string_to_array(t,'.');
  EXECUTE format('DROP TRIGGER c3c_local_fk_scope_guard ON %I.%I',parts[1],parts[2]);
 END LOOP;
END $triggers$;
DROP FUNCTION schoolnet_private.c3c_subject_fk_scope_guard();
DROP TRIGGER c3c_local_subject_write_guard ON public.academic_subjects;
DROP FUNCTION schoolnet_private.c3c_local_subject_write_guard();
DROP POLICY academic_subjects_catalog_read ON public.academic_subjects;
DROP POLICY academic_subjects_common_insert ON public.academic_subjects;
DROP POLICY academic_subjects_common_update ON public.academic_subjects;
DROP POLICY academic_subjects_common_delete ON public.academic_subjects;
DROP POLICY academic_subjects_local_insert ON public.academic_subjects;
DROP POLICY academic_subjects_local_update ON public.academic_subjects;
CREATE POLICY academic_subjects_read_authenticated ON public.academic_subjects FOR SELECT TO authenticated USING (true);
CREATE POLICY academic_subjects_admin_all ON public.academic_subjects FOR ALL TO authenticated USING (public.is_admin()) WITH CHECK (public.is_admin());
ALTER TABLE public.academic_subjects ADD CONSTRAINT academic_subjects_code_key UNIQUE(code);
DROP INDEX public.academic_subjects_school_id_idx;
DROP INDEX public.academic_subjects_global_code_ci_idx;
DROP INDEX public.academic_subjects_local_code_ci_idx;
DROP INDEX public.academic_subjects_global_name_ci_idx;
DROP INDEX public.academic_subjects_local_name_ci_idx;
ALTER TABLE public.academic_subjects DROP COLUMN school_id;
-- RLS and least-privilege revocations stay enabled intentionally; no restoration of anon/TRUNCATE/REFERENCES/TRIGGER grants.
COMMIT;
