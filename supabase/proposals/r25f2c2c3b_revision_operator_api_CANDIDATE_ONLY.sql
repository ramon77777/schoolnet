-- R2.5-F.2-C.2-C.3-B CANDIDATE ONLY. After D2B1 and revised operator controls; bounded roster discovery.
-- No hosted grants, migrations or activation.
BEGIN;
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='60s';
CREATE OR REPLACE FUNCTION schoolnet_private.r25_operator_list(p_school uuid,p_after uuid,p_limit integer)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE who uuid:=auth.uid(); result jsonb;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 IF schoolnet_private.r25_config_scope(p_school,false,false) IS DISTINCT FROM 'school_admin' THEN RAISE EXCEPTION 'R25_OPERATOR_DENIED' USING ERRCODE='42501';END IF;
 IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 50 THEN RAISE EXCEPTION 'R25_OPERATOR_LIST_INVALID' USING ERRCODE='22023';END IF;
 SELECT coalesce(jsonb_agg(x.j ORDER BY x.id),'[]'::jsonb) INTO result FROM (
 SELECT b.id,jsonb_build_object('schoolId',b.school_id,'caseId',b.case_id,'bindingId',b.id,'mode',cv.mode,'configurationVersion',cv.version,'caseVersion',b.case_version,'revision',b.document_revision,'studentName',student.full_name,'className',klass.name,'schoolYearName',yr.name,'periodName',gp.name,'specimenOnly',true) AS j
 FROM schoolnet_private.school_bulletin_publication_bindings b
 JOIN schoolnet_private.school_bulletin_v2_cases c ON c.id=b.case_id AND c.school_id=b.school_id AND c.r25_scope_id IS NOT NULL
 JOIN schoolnet_private.school_bulletin_r25_pedagogical_scopes sc ON sc.id=c.r25_scope_id AND sc.school_id=c.school_id AND sc.configuration_id=b.configuration_id AND sc.school_year_id=c.school_year_id AND sc.class_id=c.class_id AND sc.period_id=c.period_id AND sc.student_id=c.student_id
 JOIN schoolnet_private.school_bulletin_publication_config_versions cv ON cv.id=b.configuration_id AND cv.school_id=b.school_id
 JOIN public.schoolnet_school_memberships m ON m.school_id=b.school_id AND m.user_id=who AND m.member_role='school_admin' AND m.status='active' AND m.revoked_at IS NULL
 AND ((b.approver_id=who AND b.approver_membership_id=m.id AND b.approver_assigned_at=m.assigned_at)
 OR (b.authorizer_id=who AND b.authorizer_membership_id=m.id AND b.authorizer_assigned_at=m.assigned_at)
 OR (b.publisher_id=who AND b.publisher_membership_id=m.id AND b.publisher_assigned_at=m.assigned_at))
 JOIN public.profiles student ON student.id=c.student_id AND student.role::text='student'
 JOIN public.classes klass ON klass.id=c.class_id AND klass.school_id=c.school_id AND klass.school_year_id=c.school_year_id AND klass.learning_context='school'
 JOIN public.school_years yr ON yr.id=c.school_year_id
 JOIN schoolnet_private.school_grading_periods gp ON gp.id=c.period_id AND gp.school_id=c.school_id AND gp.school_year_id=c.school_year_id
 WHERE b.school_id=p_school AND b.document_revision BETWEEN 1 AND 50 AND b.case_version=3*b.document_revision AND (p_after IS NULL OR b.id>p_after)
 AND schoolnet_private.r25_actor_matrix(cv.mode,b.requester_id,b.approver_id,b.authorizer_id,b.publisher_id)
 ORDER BY b.id LIMIT p_limit
 ) x;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN result;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_operator_list(uuid,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
COMMIT;
