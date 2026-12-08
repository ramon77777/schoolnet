-- MANUAL ROLLBACK ONLY. Never apply automatically. Reopens school admin writes;
-- requires explicit approval and coordinated UI rollback.
-- Exact pre-change definitions captured from hosted schema 2026-12-01.
-- Original ACLs: schoolnet_private.school_set_assessment_coefficient {postgres=X/postgres,authenticated=X/postgres}; public.schoolnet_school_set_assessment_coefficient {postgres=X/postgres,service_role=X/postgres,authenticated=X/postgres}
BEGIN;
CREATE OR REPLACE FUNCTION schoolnet_private.school_set_assessment_coefficient(p_school_id uuid, p_period_id uuid, p_assessment_id uuid, p_coefficient numeric, p_include_in_average boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
DECLARE v_year uuid;v_locked boolean;v_old_period uuid;v_old_locked boolean;v_old_school uuid;
BEGIN
 PERFORM schoolnet_private.assert_s3c_access(p_school_id,true);
 SELECT school_year_id,is_locked INTO v_year,v_locked
 FROM schoolnet_private.school_grading_periods
 WHERE id=p_period_id AND school_id=p_school_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'S4C3A_PERIOD_OUTSIDE_SCHOOL' USING ERRCODE='42501'; END IF;
 IF v_locked THEN RAISE EXCEPTION 'S4C3A_PERIOD_LOCKED' USING ERRCODE='42501'; END IF;
 IF p_coefficient IS NULL OR p_coefficient<0.25 OR p_coefficient>20
    OR p_coefficient<>round(p_coefficient,2) OR p_include_in_average IS NULL
 THEN RAISE EXCEPTION 'S4C3A_INVALID_COEFFICIENT' USING ERRCODE='23514'; END IF;
 IF NOT EXISTS(
   SELECT 1 FROM schoolnet_private.school_assessment_links al
   JOIN schoolnet_private.school_course_links l
     ON l.id=al.school_course_link_id AND l.school_id=p_school_id
     AND l.school_year_id=v_year AND l.status='active' AND l.revoked_at IS NULL
   JOIN public.assessments a ON a.id=al.assessment_id AND a.course_id=l.course_id
     AND a.created_by=l.teacher_id
   JOIN public.courses co ON co.id=a.course_id AND co.created_by=l.teacher_id
     AND co.status::text='active'
   JOIN public.classes cl ON cl.id=l.class_id AND cl.school_id=l.school_id
     AND cl.school_year_id=l.school_year_id AND cl.learning_context='school'
   JOIN public.schoolnet_school_teacher_subject_assignments ta
     ON ta.id=l.teacher_assignment_id AND ta.school_id=l.school_id
     AND ta.class_id=l.class_id AND ta.school_year_id=l.school_year_id
     AND ta.teacher_id=l.teacher_id AND ta.subject_id=l.subject_id
     AND ta.status='active' AND ta.revoked_at IS NULL
   JOIN public.schoolnet_school_memberships tm
     ON tm.school_id=l.school_id AND tm.user_id=l.teacher_id
     AND tm.member_role='teacher' AND tm.status='active'
   WHERE al.assessment_id=p_assessment_id AND al.status='active' AND al.revoked_at IS NULL
 ) THEN RAISE EXCEPTION 'S4C3A_ASSESSMENT_OUTSIDE_SCHOOL' USING ERRCODE='42501'; END IF;

 SELECT old.period_id,p.is_locked,p.school_id INTO v_old_period,v_old_locked,v_old_school
 FROM schoolnet_private.school_official_assessment_coefficients old
 JOIN schoolnet_private.school_grading_periods p ON p.id=old.period_id
 WHERE old.assessment_id=p_assessment_id FOR UPDATE OF old,p;
 IF FOUND AND v_old_school IS DISTINCT FROM p_school_id
 THEN RAISE EXCEPTION 'S4C3A_PREVIOUS_PERIOD_OTHER_SCHOOL' USING ERRCODE='42501'; END IF;
 IF FOUND AND v_old_period<>p_period_id AND v_old_locked
 THEN RAISE EXCEPTION 'S4C3A_PREVIOUS_PERIOD_LOCKED' USING ERRCODE='42501'; END IF;
 INSERT INTO schoolnet_private.school_official_assessment_coefficients AS a(
   assessment_id,period_id,coefficient,include_in_average,updated_by)
 VALUES(p_assessment_id,p_period_id,p_coefficient,p_include_in_average,auth.uid())
 ON CONFLICT(assessment_id)
 DO UPDATE SET period_id=EXCLUDED.period_id,coefficient=EXCLUDED.coefficient,
   include_in_average=EXCLUDED.include_in_average,updated_by=EXCLUDED.updated_by,updated_at=now();
 RETURN true;
END $function$;
CREATE OR REPLACE FUNCTION public.schoolnet_school_set_assessment_coefficient(p_school_id uuid, p_period_id uuid, p_assessment_id uuid, p_coefficient numeric, p_include_in_average boolean)
 RETURNS boolean
 LANGUAGE sql
 SET search_path TO 'pg_catalog'
AS $function$ SELECT schoolnet_private.school_set_assessment_coefficient(
 p_school_id,p_period_id,p_assessment_id,p_coefficient,p_include_in_average); $function$;
REVOKE ALL ON FUNCTION public.schoolnet_school_set_assessment_coefficient(uuid,uuid,uuid,numeric,boolean),schoolnet_private.school_set_assessment_coefficient(uuid,uuid,uuid,numeric,boolean) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.schoolnet_school_set_assessment_coefficient(uuid,uuid,uuid,numeric,boolean),schoolnet_private.school_set_assessment_coefficient(uuid,uuid,uuid,numeric,boolean) TO authenticated;
NOTIFY pgrst,'reload schema';
COMMIT;
