-- SCHOOLNET V8 / S4-D.1: CANDIDATE ONLY, NEVER APPLY TO MAIN SUPABASE WITHOUT DISTINCT GO.
-- Read-only aggregated school attendance; no names, notes, individual records or reports.
BEGIN;
SET LOCAL lock_timeout='10s';
SET LOCAL statement_timeout='90s';
DO $preflight$
BEGIN
 IF to_regclass('public.classes') IS NULL
  OR to_regclass('public.attendance_sessions') IS NULL
  OR to_regclass('public.attendance_records') IS NULL
  OR to_regclass('public.schoolnet_school_memberships') IS NULL
  OR to_regprocedure('schoolnet_private.is_school_admin_for(uuid)') IS NULL
 THEN RAISE EXCEPTION 'S4D1_MISSING_PREREQUISITES'; END IF;
 IF to_regprocedure('public.schoolnet_school_attendance_overview(uuid)') IS NOT NULL
  OR to_regprocedure('schoolnet_private.s4d1_school_attendance_overview(uuid)') IS NOT NULL
 THEN RAISE EXCEPTION 'S4D1_ALREADY_INSTALLED'; END IF;
END $preflight$;

CREATE FUNCTION schoolnet_private.s4d1_school_attendance_overview(p_school_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog
AS $fn$
DECLARE v_classes jsonb;
BEGIN
 IF p_school_id IS NULL OR auth.uid() IS NULL OR
   schoolnet_private.is_school_admin_for(p_school_id) IS DISTINCT FROM true OR
   NOT EXISTS (SELECT 1 FROM public.schoolnet_school_memberships m
    WHERE m.school_id=p_school_id AND m.user_id=auth.uid()
      AND m.member_role='school_admin' AND m.status='active' AND m.revoked_at IS NULL)
 THEN RAISE EXCEPTION 'S4D1_ACCESS_DENIED' USING ERRCODE='42501'; END IF;
 WITH summary AS (
  SELECT c.id AS class_id,c.name AS class_name,c.school_year_id,
   count(DISTINCT s.id) FILTER (WHERE s.status::text='closed') AS closed_sessions,
   count(DISTINCT s.id) FILTER (WHERE s.status::text IN ('open','draft')) AS unfinished_sessions,
   count(DISTINCT s.id) FILTER (WHERE s.status::text='cancelled') AS cancelled_sessions,
   count(r.id) FILTER (WHERE s.status::text='closed' AND r.status::text='present') AS present_marks,
   count(r.id) FILTER (WHERE s.status::text='closed' AND r.status::text='absent') AS absent_marks,
   count(r.id) FILTER (WHERE s.status::text='closed' AND r.status::text='late') AS late_marks,
   max(s.session_date) FILTER (WHERE s.status::text='closed') AS last_closed_on
  FROM public.classes c
  LEFT JOIN public.attendance_sessions s ON s.class_id=c.id
  LEFT JOIN public.attendance_records r ON r.session_id=s.id
  WHERE c.school_id=p_school_id AND c.learning_context='school'
  GROUP BY c.id,c.name,c.school_year_id
 )
 SELECT COALESCE(jsonb_agg(jsonb_build_object(
  'classId',t.class_id,
  'className',t.class_name,
  'schoolYearId',t.school_year_id,
  'closedSessions',t.closed_sessions,
  'unfinishedSessions',t.unfinished_sessions,
  'cancelledSessions',t.cancelled_sessions,
  'presentMarks',t.present_marks,
  'absentMarks',t.absent_marks,
  'lateMarks',t.late_marks,
  'lastClosedOn',t.last_closed_on
 ) ORDER BY t.class_name,t.class_id),'[]'::jsonb)
 INTO v_classes FROM summary t;
 RETURN jsonb_build_object('schoolId',p_school_id,'classes',v_classes);
END;
$fn$;
REVOKE ALL ON FUNCTION schoolnet_private.s4d1_school_attendance_overview(uuid)
 FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4d1_school_attendance_overview(uuid)
 TO authenticated;
CREATE FUNCTION public.schoolnet_school_attendance_overview(p_school_id uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog
AS $fn$
 SELECT schoolnet_private.s4d1_school_attendance_overview(p_school_id);
$fn$;
REVOKE ALL ON FUNCTION public.schoolnet_school_attendance_overview(uuid)
 FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.schoolnet_school_attendance_overview(uuid)
 TO authenticated;
NOTIFY pgrst, 'reload schema';
COMMIT;
