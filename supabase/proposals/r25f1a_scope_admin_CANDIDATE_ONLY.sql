-- R2.5-F.1-A SCOPE ADMIN — CANDIDATE ONLY.
-- Install in dependency order. No hosted migration, grants, or UI activation.
BEGIN;
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';
-- Private helper for nominated Super Admin ONLY. Suspended schools remain
-- readable for supervision, emergency withdrawal and family revocation.
CREATE FUNCTION schoolnet_private.r25_admin_context(p_school uuid,p_active boolean,p_write boolean)
RETURNS void LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET lock_timeout='2s' AS $f$
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 IF auth.jwt()->>'role' IS DISTINCT FROM 'authenticated' OR current_setting('role',true) IS DISTINCT FROM 'authenticated' OR auth.uid() IS NULL OR p_school IS NULL OR p_active IS NULL OR p_write IS NULL THEN RAISE EXCEPTION 'R25_ADMIN_DENIED' USING ERRCODE='42501';END IF;
 IF p_active THEN
  PERFORM schoolnet_private.r25_config_scope(p_school,true,p_write);
 ELSE
  PERFORM schoolnet_private.s4g6b25_session(true);
  PERFORM 1 FROM auth.users WHERE id=auth.uid() AND email_confirmed_at IS NOT NULL AND NOT coalesce(is_anonymous,false) FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'R25_ADMIN_DENIED' USING ERRCODE='42501';END IF;
  PERFORM 1 FROM public.profiles WHERE id=auth.uid() AND role::text='admin' FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'R25_ADMIN_DENIED' USING ERRCODE='42501';END IF;
  IF p_write THEN PERFORM 1 FROM public.schoolnet_schools WHERE id=p_school FOR UPDATE;
  ELSE PERFORM 1 FROM public.schoolnet_schools WHERE id=p_school FOR SHARE;END IF;
  IF NOT FOUND THEN RAISE EXCEPTION 'R25_ADMIN_DENIED' USING ERRCODE='42501';END IF;
 END IF;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_admin_context(uuid,boolean,boolean) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_api_admin_open_scope(p_school uuid,p_period uuid,p_class uuid,p_student uuid,p_principal uuid,p_approver uuid,p_configuration_version integer,p_days integer,p_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE sid uuid; policy_id uuid; s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE;
BEGIN
 PERFORM schoolnet_private.r25_admin_context(p_school,true,true);
 -- Serialize scope and policy creation. Failure of either rolls back both.
 PERFORM schoolnet_private.s4g6b25_lock_sources();
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes existing JOIN schoolnet_private.school_bulletin_publication_config_versions v ON v.id=existing.configuration_id AND v.school_id=existing.school_id WHERE existing.school_id=p_school AND v.version=p_configuration_version) THEN RAISE EXCEPTION 'R25_ADMIN_SCOPE_EXISTS' USING ERRCODE='PT409';END IF;
 sid:=schoolnet_private.r25_register_ped_scope(p_school,p_period,p_class,p_student,p_principal,p_approver,p_configuration_version,p_days,p_reason);
 policy_id:=schoolnet_private.r25_ped_activate_policy(p_school,sid);
 SELECT * INTO STRICT s FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes WHERE id=sid AND school_id=p_school;
 RETURN jsonb_build_object('schoolId',p_school,'scopeId',sid,'policyId',policy_id,'configurationVersion',p_configuration_version,'validUntil',s.valid_until,'specimenOnly',true);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_admin_open_scope(uuid,uuid,uuid,uuid,uuid,uuid,integer,integer,text) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_admin_open_scope(p_school uuid,p_period uuid,p_class uuid,p_student uuid,p_principal uuid,p_approver uuid,p_configuration_version integer,p_days integer,p_reason text)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_admin_open_scope(p_school,p_period,p_class,p_student,p_principal,p_approver,p_configuration_version,p_days,p_reason);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_admin_open_scope(uuid,uuid,uuid,uuid,uuid,uuid,integer,integer,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_api_admin_scope_list(p_school uuid,p_after uuid,p_limit integer)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE result jsonb;
BEGIN
 PERFORM schoolnet_private.r25_admin_context(p_school,false,false);
 IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 50 THEN RAISE EXCEPTION 'R25_ADMIN_LIST_INVALID' USING ERRCODE='22023';END IF;
 SELECT coalesce(jsonb_agg(x.item ORDER BY x.id),'[]'::jsonb) INTO result FROM (
  SELECT s.id,jsonb_build_object('scopeId',s.id,'schoolId',s.school_id,'configurationId',v.id,'configurationVersion',v.version,'mode',v.mode,'schoolYearId',s.school_year_id,'classId',s.class_id,'periodId',s.period_id,'studentId',s.student_id,'principalId',s.principal_id,'teacherId',s.teacher_id,'approverId',s.approver_id,'studentName',student.full_name,'className',klass.name,'periodName',gp.name,'schoolYearName',yr.name,'validUntil',s.valid_until,'scopeValid',schoolnet_private.r25_ped_valid(s),'policyId',(SELECT id FROM schoolnet_private.school_bulletin_v2_policy_versions WHERE r25_scope_id=s.id),'caseId',c.id,'caseVersion',c.row_version,'caseState',c.state,'specimenOnly',true) AS item
  FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes s JOIN schoolnet_private.school_bulletin_publication_config_versions v ON v.id=s.configuration_id AND v.school_id=s.school_id
  JOIN public.profiles student ON student.id=s.student_id
  JOIN public.classes klass ON klass.id=s.class_id AND klass.school_id=s.school_id AND klass.school_year_id=s.school_year_id
  JOIN public.school_years yr ON yr.id=s.school_year_id
  JOIN schoolnet_private.school_grading_periods gp ON gp.id=s.period_id AND gp.school_id=s.school_id AND gp.school_year_id=s.school_year_id
  LEFT JOIN schoolnet_private.school_bulletin_v2_cases c ON c.r25_scope_id=s.id AND c.school_id=s.school_id
  WHERE s.school_id=p_school AND (p_after IS NULL OR s.id>p_after) ORDER BY s.id LIMIT p_limit
 ) x;
 RETURN result;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_admin_scope_list(uuid,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_admin_scope_list(p_school uuid,p_after uuid,p_limit integer)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_admin_scope_list(p_school,p_after,p_limit);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_admin_scope_list(uuid,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
COMMIT;
