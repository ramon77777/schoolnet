-- Execute candidate in disposable DB, verify per-school isolation and true aggregate data.
\set ON_ERROR_STOP on
DO $$ BEGIN
 IF has_function_privilege('anon','public.schoolnet_school_attendance_overview(uuid)','EXECUTE')
 OR has_function_privilege('anon','schoolnet_private.s4d1_school_attendance_overview(uuid)','EXECUTE')
 THEN RAISE EXCEPTION 'S4D1_ANON_EXECUTE_OPEN'; END IF;
END $$;
BEGIN;
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claim.sub='00000000-0000-4000-8000-000000000011';
DO $checks$
DECLARE v jsonb; c jsonb; denied boolean;
BEGIN
 SELECT public.schoolnet_school_attendance_overview('00000000-0000-4000-8000-000000000001')
 INTO v;
 IF v->>'schoolId'<>'00000000-0000-4000-8000-000000000001'
    OR jsonb_array_length(v->'classes')<>1
 THEN RAISE EXCEPTION 'S4D1_WRONG_TENANT_OR_V1_CLASS'; END IF;
 c:=v->'classes'->0;
 IF c->>'className'<>'6e A' OR (c->>'closedSessions')::int<>1
  OR (c->>'unfinishedSessions')::int<>1 OR (c->>'cancelledSessions')::int<>1
  OR (c->>'presentMarks')::int<>1 OR (c->>'absentMarks')::int<>1
  OR (c->>'lateMarks')::int<>0 OR (c->>'lastClosedOn')<>'2026-11-27'
 THEN RAISE EXCEPTION 'S4D1_MARKS_ARE_WRONG'; END IF;
 IF c ? 'studentId' OR c ? 'studentName' OR c ? 'notes' OR c ? 'teacherId'
 THEN RAISE EXCEPTION 'S4D1_PII_IN_RESPONSE'; END IF;
 denied:=false;
 BEGIN
  PERFORM public.schoolnet_school_attendance_overview('00000000-0000-4000-8000-000000000002');
 EXCEPTION WHEN SQLSTATE '42501' THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'S4D1_FOREIGN_SCHOOL_ACCESS'; END IF;
END $checks$;
COMMIT;
BEGIN;
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claim.sub='00000000-0000-4000-8000-000000000012';
DO $$ DECLARE v jsonb;
BEGIN
 SELECT public.schoolnet_school_attendance_overview('00000000-0000-4000-8000-000000000002') INTO v;
 IF jsonb_array_length(v->'classes')<>1 OR
    (v->'classes'->0->>'lateMarks')::int<>1 OR
    (v->'classes'->0->>'absentMarks')::int<>0
 THEN RAISE EXCEPTION 'S4D1_SCHOOL_B_WRONG'; END IF;
END $$;
COMMIT;
BEGIN;
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claim.sub='00000000-0000-4000-8000-000000000013';
DO $$ DECLARE denied boolean:=false;
BEGIN
 BEGIN
  PERFORM public.schoolnet_school_attendance_overview('00000000-0000-4000-8000-000000000001');
 EXCEPTION WHEN SQLSTATE '42501' THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'S4D1_TEACHER_ACCESS'; END IF;
END $$;
COMMIT;
-- Revocation must be evaluated at request time.
UPDATE public.schoolnet_school_memberships SET revoked_at=now()
WHERE user_id='00000000-0000-4000-8000-000000000011';
BEGIN;
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claim.sub='00000000-0000-4000-8000-000000000011';
DO $$ DECLARE denied boolean:=false;
BEGIN
 BEGIN
  PERFORM public.schoolnet_school_attendance_overview('00000000-0000-4000-8000-000000000001');
 EXCEPTION WHEN SQLSTATE '42501' THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'S4D1_REVOKED_ADMIN_ACCESS'; END IF;
END $$;
COMMIT;
\echo S4D1_POSTGRESQL_A_B_SECURITY_TESTS_PASS
