-- Before deployment and after full backup restore. Synthetic base preserved.
DO $assert$
BEGIN
 IF to_regclass('schoolnet_private.school_official_curricula') IS NOT NULL
 OR to_regclass('schoolnet_private.school_official_curriculum_subjects') IS NOT NULL
 OR to_regprocedure('public.schoolnet_school_official_curriculum(uuid,uuid,uuid,text,uuid[])') IS NOT NULL
 OR to_regprocedure('public.schoolnet_school_official_general_averages(uuid,uuid,uuid)') IS NOT NULL
 THEN RAISE EXCEPTION 'R2_PREINSTALL_SCOPE_NOT_CLEAN'; END IF;
 IF (SELECT count(*) FROM public.profiles)<>6
 OR (SELECT count(*) FROM public.schoolnet_schools)<>2
 OR (SELECT count(*) FROM public.assessment_submissions)<>1
 OR NOT EXISTS (
   SELECT 1 FROM public.assessment_submissions WHERE score=0 AND status='published')
 THEN RAISE EXCEPTION 'R2_PREINSTALL_DATA_NOT_PRESERVED'; END IF;
 IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid='public.assessment_submissions'::regclass)
 THEN RAISE EXCEPTION 'R2_BASE_RLS_NOT_PRESERVED'; END IF;
END $assert$;
SELECT 'R2_ORIGINAL_BASE_AND_DATA_OK' AS verdict;
