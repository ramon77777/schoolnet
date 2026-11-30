-- S4-D.2: actual SQL/RPC tests on a disposable PostgreSQL 17 only.
\set ON_ERROR_STOP on
DO $$ BEGIN
 IF has_function_privilege('anon','public.schoolnet_school_official_report_readiness(uuid,uuid,uuid)','EXECUTE')
 THEN RAISE EXCEPTION 'S4D2_ANON_GRANT_UNSAFE'; END IF;
 IF NOT has_function_privilege('authenticated','public.schoolnet_school_official_report_readiness(uuid,uuid,uuid)','EXECUTE')
 THEN RAISE EXCEPTION 'S4D2_AUTHENTICATED_GRANT_MISSING'; END IF;
END $$;
BEGIN;
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claim.sub='00000000-0000-4000-8000-000000000011';
DO $checks$
DECLARE v jsonb; denied boolean:=false;
BEGIN
 v:=public.schoolnet_school_official_report_readiness(
 '00000000-0000-4000-8000-000000000001',
 '00000000-0000-4000-8000-000000000041',
 '00000000-0000-4000-8000-000000000031');
 IF v->>'schoolId'<>'00000000-0000-4000-8000-000000000001'
  OR v->>'state'<>'preview' OR v->>'schoolYearId'<>'00000000-0000-4000-8000-000000000051'
  OR (v->>'expectedSubjects')::int<>3 OR (v->>'studentCount')::int<>2
  OR (v->>'readyCount')::int<>1 OR (v->>'incompleteCount')::int<>1
  OR (v->>'notConfiguredCount')::int<>0
  OR v->'canGenerate'<>'false'::jsonb OR v->'canPublish'<>'false'::jsonb
  OR v ? 'students' OR v ? 'studentName' OR v ? 'averageOn20'
  OR v ? 'rank' OR v ? 'reportCardId' THEN
  RAISE EXCEPTION 'S4D2_COUNTS_OR_PRIVACY_WRONG'; END IF;
 v:=public.schoolnet_school_official_report_readiness(
 '00000000-0000-4000-8000-000000000001',
 '00000000-0000-4000-8000-000000000043',
 '00000000-0000-4000-8000-000000000031');
 IF v->>'state'<>'not_configured' OR (v->>'studentCount')::int<>0
  OR (v->>'readyCount')::int<>0 THEN
  RAISE EXCEPTION 'S4D2_NOT_CONFIGURED_SHOULD_NOT_FABRICATE'; END IF;
 BEGIN
  PERFORM public.schoolnet_school_official_report_readiness(
   '00000000-0000-4000-8000-000000000002',
   '00000000-0000-4000-8000-000000000042',
   '00000000-0000-4000-8000-000000000032');
 EXCEPTION WHEN SQLSTATE '42501' THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'S4D2_FOREIGN_SCHOOL_LEAK'; END IF;
 denied:=false;
 BEGIN
  PERFORM public.schoolnet_school_official_report_readiness(
   '00000000-0000-4000-8000-000000000001',
   '00000000-0000-4000-8000-000000000042',
   '00000000-0000-4000-8000-000000000031');
 EXCEPTION WHEN SQLSTATE '42501' THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'S4D2_FOREIGN_PERIOD_LEAK'; END IF;
END $checks$;
COMMIT;
BEGIN;
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claim.sub='00000000-0000-4000-8000-000000000012';
DO $$ DECLARE v jsonb;
BEGIN
 v:=public.schoolnet_school_official_report_readiness(
 '00000000-0000-4000-8000-000000000002',
 '00000000-0000-4000-8000-000000000042',
 '00000000-0000-4000-8000-000000000032');
 IF (v->>'studentCount')::int<>1 OR (v->>'readyCount')::int<>1
 THEN RAISE EXCEPTION 'S4D2_SCHOOL_B_WRONG'; END IF;
END $$;
COMMIT;
BEGIN;
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claim.sub='00000000-0000-4000-8000-000000000013';
DO $$ DECLARE denied boolean:=false;
BEGIN
 BEGIN
  PERFORM public.schoolnet_school_official_report_readiness(
   '00000000-0000-4000-8000-000000000001',
   '00000000-0000-4000-8000-000000000041',
   '00000000-0000-4000-8000-000000000031');
 EXCEPTION WHEN SQLSTATE '42501' THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'S4D2_TEACHER_NOT_DENIED'; END IF;
END $$;
COMMIT;
BEGIN;
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claim.sub='00000000-0000-4000-8000-000000000014';
DO $$ DECLARE denied boolean:=false;
BEGIN
 BEGIN
  PERFORM public.schoolnet_school_official_report_readiness(
   '00000000-0000-4000-8000-000000000001',
   '00000000-0000-4000-8000-000000000041',
   '00000000-0000-4000-8000-000000000031');
 EXCEPTION WHEN SQLSTATE '42501' THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'S4D2_REVOKED_MEMBER_NOT_DENIED'; END IF;
END $$;
COMMIT;
UPDATE public.schoolnet_school_memberships SET revoked_at=now()
 WHERE user_id='00000000-0000-4000-8000-000000000011';
BEGIN;
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claim.sub='00000000-0000-4000-8000-000000000011';
DO $$ DECLARE denied boolean:=false;
BEGIN
 BEGIN
  PERFORM public.schoolnet_school_official_report_readiness(
   '00000000-0000-4000-8000-000000000001',
   '00000000-0000-4000-8000-000000000041',
   '00000000-0000-4000-8000-000000000031');
 EXCEPTION WHEN SQLSTATE '42501' THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'S4D2_REVOKE_NOT_APPLIED'; END IF;
END $$;
COMMIT;
DO $$ BEGIN
 IF (SELECT count(*) FROM public.report_cards)<>1 OR
  (SELECT status FROM public.report_cards LIMIT 1)<>'published'
 THEN RAISE EXCEPTION 'S4D2_V1_BULLETINS_MUTATED'; END IF;
END $$;
\echo S4D2_READINESS_POSTGRESQL_A_B_TESTS_PASSED
