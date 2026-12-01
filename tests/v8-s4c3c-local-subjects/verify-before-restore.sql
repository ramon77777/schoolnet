-- Synthetic source/rollback verification. No production data or credentials.
\set ON_ERROR_STOP on
DO $$
BEGIN
 IF EXISTS (SELECT 1 FROM information_schema.columns
            WHERE table_schema='public' AND table_name='academic_subjects'
              AND column_name='school_id')
   OR (SELECT count(*) FROM public.academic_subjects)<>1
   OR NOT EXISTS (SELECT 1 FROM public.academic_subjects
     WHERE id='00000000-0000-4000-8000-000000000050'
       AND code='MATH' AND name='Mathématiques')
   OR to_regprocedure('schoolnet_private.c3c_subject_fk_scope_guard()') IS NOT NULL
   OR NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename='academic_subjects'
                AND policyname='academic_subjects_read_authenticated')
 THEN RAISE EXCEPTION 'SCHOOLNET_LOCAL_C3C_BEFORE_RESTORE_DIFFERENCE'; END IF;
END $$;
\echo SCHOOLNET_LOCAL_C3C_BEFORE_RESTORE_OK