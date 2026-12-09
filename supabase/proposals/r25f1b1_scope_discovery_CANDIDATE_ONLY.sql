-- R2.5-F.1-B.1 CANDIDATE ONLY: bounded read-only eligibility discovery.
BEGIN;
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';

-- Shortlist only. The original opening transaction revalidates everything.
CREATE FUNCTION schoolnet_private.r25_admin_discovery_contexts(p_school uuid,p_configuration_version integer,p_curriculum uuid,p_after uuid,p_limit integer)
RETURNS TABLE(curriculum_id uuid,school_year_id uuid,class_id uuid,period_id uuid,principal_id uuid,teacher_id uuid,subject_count integer)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 WITH config AS MATERIALIZED (
 SELECT v.id,v.version FROM schoolnet_private.school_bulletin_publication_config_versions v WHERE v.school_id=p_school ORDER BY v.version DESC LIMIT 1
 ), contexts AS (
 SELECT cu.id AS curriculum_id,cu.school_year_id,cu.class_id,cu.period_id,d.id AS principal_id,d.teacher_id,
 (SELECT count(*)::integer FROM schoolnet_private.school_official_curriculum_subjects cs WHERE cs.curriculum_id=cu.id) AS subject_count
 FROM config cfg
 JOIN schoolnet_private.school_official_curricula cu ON cu.school_id=p_school AND cu.status='approved'
 JOIN public.classes k ON k.id=cu.class_id AND k.school_id=cu.school_id AND k.school_year_id=cu.school_year_id AND k.learning_context='school'
 JOIN schoolnet_private.school_grading_periods gp ON gp.id=cu.period_id AND gp.school_id=cu.school_id AND gp.school_year_id=cu.school_year_id
 JOIN schoolnet_private.school_class_principal_mandates d ON d.school_id=cu.school_id AND d.class_id=cu.class_id AND d.school_year_id=cu.school_year_id AND d.revoked_at IS NULL
 JOIN auth.users u ON u.id=d.teacher_id AND u.deleted_at IS NULL AND (u.banned_until IS NULL OR u.banned_until<statement_timestamp()) AND NOT coalesce(u.is_anonymous,false) AND u.email_confirmed_at IS NOT NULL
 WHERE cfg.version=p_configuration_version AND p_school<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid
 AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes ps WHERE ps.school_id=p_school AND ps.configuration_id=cfg.id)
 AND (p_curriculum IS NULL OR cu.id=p_curriculum) AND (p_after IS NULL OR cu.id>p_after)
 AND (SELECT count(*) FROM schoolnet_private.school_official_curricula c2 WHERE c2.school_id=cu.school_id AND c2.school_year_id=cu.school_year_id AND c2.class_id=cu.class_id AND c2.period_id=cu.period_id AND c2.status='approved')=1
 AND (SELECT count(*) FROM schoolnet_private.school_class_principal_mandates d2 WHERE d2.school_id=cu.school_id AND d2.class_id=cu.class_id AND d2.school_year_id=cu.school_year_id AND d2.revoked_at IS NULL)=1
 AND schoolnet_private.s4g1_principal_effective(d.id)
 AND NOT EXISTS (
 SELECT 1 FROM schoolnet_private.school_official_curriculum_subjects cs WHERE cs.curriculum_id=cu.id
 AND ((SELECT count(*) FROM public.schoolnet_school_teacher_subject_assignments a WHERE a.school_id=cu.school_id AND a.school_year_id=cu.school_year_id AND a.class_id=cu.class_id AND a.subject_id=cs.subject_id AND a.status='active' AND a.revoked_at IS NULL)<>1
 OR NOT EXISTS(SELECT 1 FROM public.schoolnet_school_teacher_subject_assignments a JOIN public.academic_subjects sub ON sub.id=a.subject_id AND sub.is_active AND (sub.school_id IS NULL OR sub.school_id=cu.school_id)
 WHERE a.school_id=cu.school_id AND a.school_year_id=cu.school_year_id AND a.class_id=cu.class_id AND a.subject_id=cs.subject_id AND a.teacher_id=d.teacher_id AND a.status='active' AND a.revoked_at IS NULL AND (d.assignment_snapshot->>a.id::text)::timestamptz=a.assigned_at))
 )
 )
 SELECT x.curriculum_id,x.school_year_id,x.class_id,x.period_id,x.principal_id,x.teacher_id,x.subject_count
 FROM contexts x WHERE x.subject_count BETWEEN 1 AND 2 ORDER BY x.curriculum_id LIMIT p_limit;
$f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_admin_discovery_contexts(uuid,integer,uuid,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION schoolnet_private.r25_api_admin_context_options(p_school uuid,p_configuration_version integer,p_after uuid,p_limit integer)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE result jsonb;
BEGIN
 PERFORM schoolnet_private.r25_admin_context(p_school,true,false);
 IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 50 THEN RAISE EXCEPTION 'R25_ADMIN_LIST_INVALID' USING ERRCODE='22023';END IF;
 IF p_configuration_version IS NULL OR p_configuration_version<1 THEN RAISE EXCEPTION 'R25_ADMIN_LIST_INVALID' USING ERRCODE='22023';END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('curriculumId',x.curriculum_id,'schoolId',p_school,'configurationVersion',p_configuration_version,'schoolYearId',x.school_year_id,'classId',x.class_id,'periodId',x.period_id,'principalId',x.principal_id,'teacherId',x.teacher_id,'teacherName',coalesce(nullif(btrim(pr.full_name),''),'Enseignant sans nom renseigné'),'schoolYearName',yr.name,'className',k.name,'periodName',gp.name,'subjectCount',x.subject_count,'specimenOnly',true) ORDER BY x.curriculum_id),'[]'::jsonb) INTO result
 FROM schoolnet_private.r25_admin_discovery_contexts(p_school,p_configuration_version,NULL,p_after,p_limit) x
 JOIN public.school_years yr ON yr.id=x.school_year_id JOIN public.classes k ON k.id=x.class_id
 JOIN schoolnet_private.school_grading_periods gp ON gp.id=x.period_id JOIN public.profiles pr ON pr.id=x.teacher_id;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN result;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_admin_context_options(uuid,integer,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_admin_context_options(p_school uuid,p_configuration_version integer,p_after uuid,p_limit integer)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_admin_context_options(p_school,p_configuration_version,p_after,p_limit);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_admin_context_options(uuid,integer,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION schoolnet_private.r25_api_admin_student_options(p_school uuid,p_configuration_version integer,p_curriculum uuid,p_principal uuid,p_after uuid,p_limit integer)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE result jsonb; ctx record;
BEGIN
 PERFORM schoolnet_private.r25_admin_context(p_school,true,false);
 IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 50 THEN RAISE EXCEPTION 'R25_ADMIN_LIST_INVALID' USING ERRCODE='22023';END IF;
 IF p_configuration_version IS NULL OR p_configuration_version<1 OR p_curriculum IS NULL OR p_principal IS NULL THEN RAISE EXCEPTION 'R25_ADMIN_LIST_INVALID' USING ERRCODE='22023';END IF;
 SELECT * INTO ctx FROM schoolnet_private.r25_admin_discovery_contexts(p_school,p_configuration_version,p_curriculum,NULL,1);
 IF NOT FOUND OR ctx.principal_id IS DISTINCT FROM p_principal THEN RAISE EXCEPTION 'R25_ADMIN_SCOPE_MISMATCH' USING ERRCODE='42501';END IF;
 SELECT coalesce(jsonb_agg(x.item ORDER BY x.id),'[]'::jsonb) INTO result FROM (
 SELECT pr.id,jsonb_build_object('studentId',pr.id,'schoolId',p_school,'curriculumId',p_curriculum,'principalId',p_principal,'studentName',coalesce(nullif(btrim(pr.full_name),''),'Élève sans nom renseigné'),'specimenOnly',true) AS item
 FROM public.profiles pr JOIN auth.users u ON u.id=pr.id AND u.deleted_at IS NULL AND (u.banned_until IS NULL OR u.banned_until<statement_timestamp()) AND NOT coalesce(u.is_anonymous,false) AND u.email_confirmed_at IS NOT NULL
 JOIN public.schoolnet_school_student_class_assignments a ON a.student_id=pr.id AND a.school_id=p_school AND a.school_year_id=ctx.school_year_id AND a.class_id=ctx.class_id AND a.status='active' AND a.revoked_at IS NULL
 WHERE pr.role::text='student' AND (p_after IS NULL OR pr.id>p_after) AND schoolnet_private.s4g4_student_current(p_school,ctx.class_id,ctx.school_year_id,pr.id)
 ORDER BY pr.id LIMIT p_limit
 ) x;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN result;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_admin_student_options(uuid,integer,uuid,uuid,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_admin_student_options(p_school uuid,p_configuration_version integer,p_curriculum uuid,p_principal uuid,p_after uuid,p_limit integer)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_admin_student_options(p_school,p_configuration_version,p_curriculum,p_principal,p_after,p_limit);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_admin_student_options(uuid,integer,uuid,uuid,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION schoolnet_private.r25_api_admin_staff_options(p_school uuid,p_after uuid,p_limit integer)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE result jsonb;
BEGIN
 PERFORM schoolnet_private.r25_admin_context(p_school,true,false);
 IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 50 THEN RAISE EXCEPTION 'R25_ADMIN_LIST_INVALID' USING ERRCODE='22023';END IF;
 SELECT coalesce(jsonb_agg(x.item ORDER BY x.id),'[]'::jsonb) INTO result FROM (
 SELECT pr.id,jsonb_build_object('userId',pr.id,'schoolId',p_school,'name',coalesce(nullif(btrim(pr.full_name),''),'Administrateur sans nom renseigné'),'specimenOnly',true) AS item
 FROM public.profiles pr JOIN auth.users u ON u.id=pr.id AND u.deleted_at IS NULL AND (u.banned_until IS NULL OR u.banned_until<statement_timestamp()) AND NOT coalesce(u.is_anonymous,false) AND u.email_confirmed_at IS NOT NULL
 JOIN public.schoolnet_school_memberships m ON m.user_id=pr.id AND m.school_id=p_school AND m.member_role='school_admin' AND m.status='active' AND m.revoked_at IS NULL AND m.assigned_at IS NOT NULL
 WHERE pr.role::text='school_admin' AND (p_after IS NULL OR pr.id>p_after)
 AND (SELECT count(*) FROM public.schoolnet_school_memberships m2 WHERE m2.user_id=pr.id AND m2.school_id=p_school AND m2.member_role='school_admin' AND m2.status='active' AND m2.revoked_at IS NULL)=1
 ORDER BY pr.id LIMIT p_limit
 ) x;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN result;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_admin_staff_options(uuid,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_admin_staff_options(p_school uuid,p_after uuid,p_limit integer)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_admin_staff_options(p_school,p_after,p_limit);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_admin_staff_options(uuid,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
COMMIT;
