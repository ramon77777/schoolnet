-- Execute on restored disposable target, including permission and math checks.
DO $assert$
BEGIN
 IF to_regclass('schoolnet_private.school_official_curricula') IS NULL
 OR to_regclass('schoolnet_private.school_official_curriculum_subjects') IS NULL
 OR to_regprocedure('public.schoolnet_school_official_curriculum(uuid,uuid,uuid,text,uuid[])') IS NULL
 OR to_regprocedure('public.schoolnet_school_official_general_averages(uuid,uuid,uuid)') IS NULL
 THEN RAISE EXCEPTION 'R2_MIGRATED_OBJECTS_MISSING'; END IF;
 IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid='schoolnet_private.school_official_curricula'::regclass)
 OR NOT (SELECT relrowsecurity FROM pg_class WHERE oid='schoolnet_private.school_official_curriculum_subjects'::regclass)
 THEN RAISE EXCEPTION 'R2_CATALOGUE_RLS_MISSING'; END IF;
 IF has_table_privilege('authenticated','schoolnet_private.school_official_curricula','SELECT')
 OR has_table_privilege('authenticated','schoolnet_private.school_official_curriculum_subjects','SELECT')
 OR has_function_privilege('anon','public.schoolnet_school_official_general_averages(uuid,uuid,uuid)','EXECUTE')
 OR NOT has_function_privilege('authenticated','public.schoolnet_school_official_general_averages(uuid,uuid,uuid)','EXECUTE')
 OR NOT has_function_privilege('authenticated','public.schoolnet_school_official_curriculum(uuid,uuid,uuid,text,uuid[])','EXECUTE')
 THEN RAISE EXCEPTION 'R2_PRIVILEGE_DRIFT'; END IF;
 IF (SELECT count(*) FROM schoolnet_private.school_official_curricula WHERE status='approved')<>1
 OR (SELECT count(*) FROM public.assessment_submissions)<>1
 THEN RAISE EXCEPTION 'R2_RESTORED_ROWS_MISMATCH'; END IF;
END $assert$;

BEGIN;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000001',true);
DO $test$
DECLARE r jsonb; zero_row jsonb; missing_row jsonb;
BEGIN
 r := public.schoolnet_school_official_general_averages(
 '00000000-0000-4000-8000-000000000010'::uuid,
 '00000000-0000-4000-8000-000000000040'::uuid,
 '00000000-0000-4000-8000-000000000030'::uuid);
 IF r->>'studentCount'<>'2' OR r->>'previewOnly'<>'true'
 THEN RAISE EXCEPTION 'R2_RESTORED_PREVIEW_INVALID'; END IF;
 SELECT e INTO zero_row FROM jsonb_array_elements(r->'students') e
 WHERE e->>'studentId'='00000000-0000-4000-8000-000000000004';
 SELECT e INTO missing_row FROM jsonb_array_elements(r->'students') e
 WHERE e->>'studentId'='00000000-0000-4000-8000-000000000005';
 IF zero_row->>'state'<>'ready' OR (zero_row->>'averageOn20')::numeric<>0
 OR missing_row->>'state'<>'incomplete' OR missing_row->'averageOn20'<>'null'::jsonb
 THEN RAISE EXCEPTION 'R2_ZERO_AND_MISSING_CONFUSED'; END IF;
 BEGIN
  PERFORM public.schoolnet_school_official_general_averages(
  '00000000-0000-4000-8000-000000000011'::uuid,
  '00000000-0000-4000-8000-000000000041'::uuid,
  '00000000-0000-4000-8000-000000000031'::uuid);
  RAISE EXCEPTION 'R2_CROSS_SCHOOL_NOT_BLOCKED';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
END $test$;
ROLLBACK;
SELECT 'R2_RESTORED_REAL_C3C_RPC_AND_RLS_OK' AS verdict;
