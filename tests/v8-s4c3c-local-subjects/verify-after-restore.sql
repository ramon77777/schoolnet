-- Synthetic post-restore verification. No production data or credentials.
\set ON_ERROR_STOP on
DO $$
BEGIN
 IF (SELECT count(*) FROM public.academic_subjects)<>3
 OR (SELECT count(*) FROM public.academic_subjects WHERE school_id IS NULL)<>1
 OR (SELECT count(*) FROM public.academic_subjects WHERE code='ATEL')<>2
 OR NOT EXISTS (SELECT 1 FROM public.academic_subjects WHERE id='00000000-0000-4000-8000-000000000050' AND school_id IS NULL)
 OR to_regprocedure('schoolnet_private.c3c_subject_fk_scope_guard()') IS NULL
 OR EXISTS (SELECT 1 FROM pg_policies WHERE tablename='academic_subjects' AND policyname='academic_subjects_read_authenticated')
 OR NOT EXISTS (SELECT 1 FROM schoolnet_private.school_official_curriculum_subjects WHERE subject_id='00000000-0000-4000-8000-000000000060')
 OR NOT EXISTS (SELECT 1 FROM schoolnet_private.school_period_subject_coefficients WHERE subject_id='00000000-0000-4000-8000-000000000060')
 OR NOT EXISTS (SELECT 1 FROM public.course_subjects WHERE subject_id='00000000-0000-4000-8000-000000000060')
 OR NOT EXISTS (SELECT 1 FROM public.schoolnet_school_memberships WHERE user_id='00000000-0000-4000-8000-000000000001' AND revoked_at IS NOT NULL)
 THEN RAISE EXCEPTION 'SCHOOLNET_LOCAL_C3C_AFTER_RESTORE_DIFFERENCE'; END IF;
END $$;
BEGIN;
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claim.sub='00000000-0000-4000-8000-000000000002';
DO $$ BEGIN
 IF (SELECT count(*) FROM public.academic_subjects)<>2 OR
   EXISTS (SELECT 1 FROM public.academic_subjects
     WHERE id='00000000-0000-4000-8000-000000000060')
 THEN RAISE EXCEPTION 'SCHOOLNET_LOCAL_C3C_RESTORED_B_READ_LEAK'; END IF;
END $$;
COMMIT;
BEGIN;
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claim.sub='00000000-0000-4000-8000-000000000001';
DO $$ BEGIN
 IF (SELECT count(*) FROM public.academic_subjects)<>1
 THEN RAISE EXCEPTION 'SCHOOLNET_LOCAL_C3C_RESTORED_REVOKED_READ_LEAK'; END IF;
END $$;
COMMIT;
\echo SCHOOLNET_LOCAL_C3C_AFTER_RESTORE_OK