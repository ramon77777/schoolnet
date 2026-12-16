-- R2.5-F.2-A CANDIDATE ONLY: original-session pedagogical RPCs, initial revision.
-- Depends on R25B and R25C2B2A/B. Release after C2B2C (closure-aware validity).
-- No new tables, role grants, source formula, renderer, or legacy changes.
BEGIN;
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';

CREATE FUNCTION schoolnet_private.r25_ped_api_actor()
RETURNS text LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
DECLARE actor_role text;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' OR current_setting('role',true) IS DISTINCT FROM 'authenticated' OR auth.jwt()->>'role' IS DISTINCT FROM 'authenticated' OR auth.uid() IS NULL THEN RAISE EXCEPTION 'R25_PED_API_DENIED' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.s4g6b25_session(true);
 PERFORM 1 FROM auth.users u WHERE u.id=auth.uid() AND u.email_confirmed_at IS NOT NULL AND NOT coalesce(u.is_anonymous,false) FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_PED_API_DENIED' USING ERRCODE='42501';END IF;
 SELECT p.role::text INTO actor_role FROM public.profiles p WHERE p.id=auth.uid() FOR SHARE;
 IF actor_role IS NULL OR actor_role NOT IN ('teacher','school_admin') THEN RAISE EXCEPTION 'R25_PED_API_DENIED' USING ERRCODE='42501';END IF;
 RETURN CASE actor_role WHEN 'teacher' THEN 'teacher' ELSE 'approver' END;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_api_actor() FROM PUBLIC,anon,authenticated,service_role;

-- Resolve the exact scope by immutable ID and actual actor. All commands
-- derive the entire student/class/period tuple server-side, never a caller's
-- alleged actor, role, curriculum, or source projection.
CREATE FUNCTION schoolnet_private.r25_ped_api_scope(p_school uuid,p_scope uuid,p_required_role text,p_preparation boolean)
RETURNS schoolnet_private.school_bulletin_r25_pedagogical_scopes LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE actor_role text; s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; checked schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE;
BEGIN
 actor_role:=schoolnet_private.r25_ped_api_actor();
 IF p_school IS NULL OR p_scope IS NULL OR p_preparation IS NULL OR (p_required_role IS NOT NULL AND p_required_role IS DISTINCT FROM actor_role) THEN RAISE EXCEPTION 'R25_PED_API_DENIED' USING ERRCODE='42501';END IF;
 SELECT x.* INTO s FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes x WHERE x.id=p_scope AND x.school_id=p_school AND auth.uid()=CASE actor_role WHEN 'teacher' THEN x.teacher_id ELSE x.approver_id END;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_PED_API_DENIED' USING ERRCODE='42501';END IF;
 checked:=schoolnet_private.r25_ped_writer_scope(s.school_id,s.period_id,s.class_id,s.student_id,actor_role,p_preparation);
 IF checked.id IS DISTINCT FROM p_scope OR checked.configuration_id IS DISTINCT FROM s.configuration_id OR checked.school_year_id IS DISTINCT FROM s.school_year_id THEN RAISE EXCEPTION 'R25_PED_API_DENIED' USING ERRCODE='42501';END IF;
 RETURN checked;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_api_scope(uuid,uuid,text,boolean) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION schoolnet_private.r25_api_pedagogical_list(p_school uuid,p_after uuid,p_limit integer)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE actor_role text; result jsonb;
BEGIN
 actor_role:=schoolnet_private.r25_ped_api_actor();
 IF p_school IS NULL OR p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 50 THEN RAISE EXCEPTION 'R25_PED_API_INVALID' USING ERRCODE='22023';END IF;
 SELECT coalesce(jsonb_agg(x.item ORDER BY x.id),'[]'::jsonb) INTO result FROM (
 SELECT s.id,jsonb_build_object('scopeId',s.id,'schoolId',s.school_id,'schoolYearId',s.school_year_id,'classId',s.class_id,'periodId',s.period_id,'studentId',s.student_id,'studentName',coalesce(nullif(btrim(pr.full_name),''),'Nom non renseigné'),'className',k.name,'periodName',gp.name,'schoolYearName',yr.name,'actorRole',actor_role,'validUntil',s.valid_until,'caseId',c.id,'caseVersion',c.row_version,'caseState',c.state,'specimenOnly',true) AS item
 FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes s JOIN public.profiles pr ON pr.id=s.student_id
 JOIN public.classes k ON k.id=s.class_id AND k.school_id=s.school_id AND k.school_year_id=s.school_year_id
 JOIN public.school_years yr ON yr.id=s.school_year_id
 JOIN schoolnet_private.school_grading_periods gp ON gp.id=s.period_id AND gp.school_id=s.school_id AND gp.school_year_id=s.school_year_id
 LEFT JOIN schoolnet_private.school_bulletin_v2_cases c ON c.r25_scope_id=s.id AND c.school_id=s.school_id AND c.document_revision=1
 WHERE s.school_id=p_school AND auth.uid()=CASE actor_role WHEN 'teacher' THEN s.teacher_id ELSE s.approver_id END AND (p_after IS NULL OR s.id>p_after) AND schoolnet_private.r25_ped_valid(s) AND s.valid_until>clock_timestamp()
 ORDER BY s.id LIMIT p_limit
 ) x;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN result;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_pedagogical_list(uuid,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_pedagogical_list(p_school uuid,p_after uuid,p_limit integer)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_pedagogical_list(p_school,p_after,p_limit);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_pedagogical_list(uuid,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION schoolnet_private.r25_api_pedagogical_read(p_school uuid,p_scope uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; frozen schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE;
 actor_role text; identity jsonb; council jsonb; subjects jsonb:='[]'::jsonb; own_subject jsonb; sub uuid; pkg jsonb; preview jsonb; submitted_digest text; matches boolean; policy_ready boolean;
BEGIN
 s:=schoolnet_private.r25_ped_api_scope(p_school,p_scope,NULL,false);
 actor_role:=CASE WHEN auth.uid()=s.teacher_id THEN 'teacher' ELSE 'approver' END;
 SELECT x.* INTO c FROM schoolnet_private.school_bulletin_v2_cases x WHERE x.r25_scope_id=s.id AND x.school_id=s.school_id;
 IF FOUND AND (c.document_revision<>1 OR c.state NOT IN ('submitted','approved')) THEN RAISE EXCEPTION 'R25_PED_API_CASE' USING ERRCODE='PT409';END IF;
 identity:=schoolnet_private.r25_ped_identity_read(s.school_id,s.period_id,s.class_id,s.student_id);
 council:=schoolnet_private.r25_ped_council_read(s.school_id,s.period_id,s.class_id,s.student_id);
 IF actor_role='teacher' THEN
  FOREACH sub IN ARRAY s.subject_ids LOOP
   own_subject:=schoolnet_private.r25_ped_subject_read(s.school_id,s.period_id,s.class_id,s.student_id,sub);
   IF jsonb_array_length(own_subject->'subjects')<>1 THEN RAISE EXCEPTION 'R25_PED_API_CASE' USING ERRCODE='42501';END IF;
   subjects:=subjects||(own_subject->'subjects');
  END LOOP;
 ELSE
  subjects:=schoolnet_private.r25_ped_subject_read(s.school_id,s.period_id,s.class_id,s.student_id,NULL)->'subjects';
 END IF;
 IF jsonb_array_length(subjects) IS DISTINCT FROM cardinality(s.subject_ids) THEN RAISE EXCEPTION 'R25_PED_API_CASE' USING ERRCODE='42501';END IF;
 -- Read controls from the existing kernel, but disable all preparation
 -- actions once a case exists. Never let a stale preview imply edit rights.
 IF c.id IS NOT NULL THEN
  identity:=jsonb_set(identity,'{identity,canEdit}','false'::jsonb);
  council:=council||jsonb_build_object('canPropose',false,'canConfirm',false,'canReturn',false);
  SELECT coalesce(jsonb_agg(v.item||jsonb_build_object('canSign',false,'canRevoke',false) ORDER BY v.ordinality),'[]'::jsonb) INTO subjects FROM jsonb_array_elements(subjects) WITH ORDINALITY v(item,ordinality);
 END IF;
 pkg:=schoolnet_private.r25_ped_package(s.school_id,s.period_id,s.class_id,s.student_id);
 policy_ready:=EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_policy_versions p WHERE p.r25_scope_id=s.id AND p.school_id=s.school_id AND p.status='approved' AND p.required_fields='["subject_appreciations","general_appreciation"]'::jsonb);
 IF c.id IS NOT NULL THEN
  frozen:=schoolnet_private.r25_ped_current_snapshot(c);
  submitted_digest:=frozen.source_digest;
  matches:=coalesce(pkg->>'state'='ready' AND pkg->>'digest'=frozen.source_digest AND pkg->'source'=frozen.source_projection,false);
  preview:=frozen.source_projection;
 ELSE
  submitted_digest:=NULL;matches:=NULL;preview:=pkg->'source';
 END IF;
 -- The preview is the exact marked learner's projection, never raw
 -- attendance rows, classmate identities, photo bytes, or privileged paths.
 PERFORM schoolnet_private.r25_ped_writer_finish(s);
 RETURN jsonb_build_object('scopeId',s.id,'schoolId',s.school_id,'schoolYearId',s.school_year_id,'classId',s.class_id,'periodId',s.period_id,'studentId',s.student_id,'actorRole',actor_role,'validUntil',s.valid_until,'caseId',c.id,'caseVersion',c.row_version,'caseState',c.state,'packageState',pkg->>'state','liveDigest',pkg->>'digest','submittedDigest',submitted_digest,'sourceMatches',matches,'policyReady',policy_ready,'identity',identity,'subjects',subjects,'council',council,'preview',preview,'requiresAttendanceAck',coalesce(pkg->'source'->'professional'->'attendance'->>'state'='no_sessions',false),'canSubmit',coalesce(actor_role='teacher' AND c.id IS NULL AND policy_ready AND pkg->>'state'='ready',false),'canApprove',coalesce(actor_role='approver' AND c.state='submitted' AND c.row_version=2 AND policy_ready AND matches,false),'specimenOnly',true);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_pedagogical_read(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_pedagogical_read(p_school uuid,p_scope uuid)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_pedagogical_read(p_school,p_scope);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_pedagogical_read(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION schoolnet_private.r25_api_pedagogical_identity_write(p_school uuid,p_scope uuid,p_expected uuid,p_data jsonb,p_photo_action text,p_photo_base64 text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; result jsonb;
BEGIN
 s:=schoolnet_private.r25_ped_api_scope(p_school,p_scope,'approver',true);
 IF p_data IS NULL OR octet_length(convert_to(p_data::text,'UTF8'))>16384 OR (p_photo_base64 IS NOT NULL AND char_length(p_photo_base64)>174764) THEN RAISE EXCEPTION 'R25_PED_API_INVALID' USING ERRCODE='22023';END IF;
 result:=schoolnet_private.r25_ped_identity_write(s.school_id,s.period_id,s.class_id,s.student_id,p_expected,p_data,p_photo_action,p_photo_base64);
 RETURN result||jsonb_build_object('scopeId',s.id,'specimenOnly',true);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_pedagogical_identity_write(uuid,uuid,uuid,jsonb,text,text) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_pedagogical_identity_write(p_school uuid,p_scope uuid,p_expected uuid,p_data jsonb,p_photo_action text,p_photo_base64 text)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_pedagogical_identity_write(p_school,p_scope,p_expected,p_data,p_photo_action,p_photo_base64);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_pedagogical_identity_write(uuid,uuid,uuid,jsonb,text,text) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION schoolnet_private.r25_api_pedagogical_subject_write(p_school uuid,p_scope uuid,p_subject uuid,p_action text,p_digest text,p_previous uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; result jsonb;
BEGIN
 s:=schoolnet_private.r25_ped_api_scope(p_school,p_scope,'teacher',true);
 IF p_subject IS NULL OR NOT (p_subject=ANY(s.subject_ids)) THEN RAISE EXCEPTION 'R25_PED_API_DENIED' USING ERRCODE='42501';END IF;
 result:=schoolnet_private.r25_ped_subject_write(s.school_id,s.period_id,s.class_id,s.student_id,p_subject,p_action,p_digest,p_previous);
 RETURN result||jsonb_build_object('scopeId',s.id,'subjectId',p_subject,'specimenOnly',true);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_pedagogical_subject_write(uuid,uuid,uuid,text,text,uuid) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_pedagogical_subject_write(p_school uuid,p_scope uuid,p_subject uuid,p_action text,p_digest text,p_previous uuid)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_pedagogical_subject_write(p_school,p_scope,p_subject,p_action,p_digest,p_previous);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_pedagogical_subject_write(uuid,uuid,uuid,text,text,uuid) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION schoolnet_private.r25_api_pedagogical_council_write(p_school uuid,p_scope uuid,p_action text,p_expected_event uuid,p_expected_digest text,p_decision jsonb,p_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; result jsonb;
BEGIN
 IF p_action IS NULL OR p_action NOT IN ('proposed','confirmed','returned') OR (p_decision IS NOT NULL AND octet_length(convert_to(p_decision::text,'UTF8'))>16384) OR (p_reason IS NOT NULL AND char_length(p_reason)>2000) THEN RAISE EXCEPTION 'R25_PED_API_INVALID' USING ERRCODE='22023';END IF;
 s:=schoolnet_private.r25_ped_api_scope(p_school,p_scope,CASE p_action WHEN 'proposed' THEN 'teacher' ELSE 'approver' END,true);
 result:=schoolnet_private.r25_ped_council_write(s.school_id,s.period_id,s.class_id,s.student_id,p_action,p_expected_event,p_expected_digest,p_decision,p_reason);
 RETURN result||jsonb_build_object('scopeId',s.id,'specimenOnly',true);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_pedagogical_council_write(uuid,uuid,text,uuid,text,jsonb,text) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_pedagogical_council_write(p_school uuid,p_scope uuid,p_action text,p_expected_event uuid,p_expected_digest text,p_decision jsonb,p_reason text)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_pedagogical_council_write(p_school,p_scope,p_action,p_expected_event,p_expected_digest,p_decision,p_reason);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_pedagogical_council_write(uuid,uuid,text,uuid,text,jsonb,text) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION schoolnet_private.r25_api_pedagogical_submit(p_school uuid,p_scope uuid,p_key text,p_expected_digest text,p_ack_unknown boolean)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; result jsonb;
BEGIN
 s:=schoolnet_private.r25_ped_api_scope(p_school,p_scope,'teacher',false);
 result:=schoolnet_private.r25_ped_submit(s.school_id,s.period_id,s.class_id,s.student_id,p_key,p_expected_digest,p_ack_unknown);
 RETURN result||jsonb_build_object('scopeId',s.id,'specimenOnly',true);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_pedagogical_submit(uuid,uuid,text,text,boolean) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_pedagogical_submit(p_school uuid,p_scope uuid,p_key text,p_expected_digest text,p_ack_unknown boolean)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_pedagogical_submit(p_school,p_scope,p_key,p_expected_digest,p_ack_unknown);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_pedagogical_submit(uuid,uuid,text,text,boolean) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION schoolnet_private.r25_api_pedagogical_approve(p_school uuid,p_scope uuid,p_case uuid,p_version integer,p_key text,p_expected_digest text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; result jsonb;
BEGIN
 s:=schoolnet_private.r25_ped_api_scope(p_school,p_scope,'approver',false);
 IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_cases c WHERE c.id=p_case AND c.r25_scope_id=s.id AND c.school_id=s.school_id AND c.document_revision=1) THEN RAISE EXCEPTION 'R25_PED_API_DENIED' USING ERRCODE='42501';END IF;
 result:=schoolnet_private.r25_ped_approve(p_case,p_version,p_key,p_expected_digest);
 RETURN result||jsonb_build_object('scopeId',s.id,'specimenOnly',true);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_pedagogical_approve(uuid,uuid,uuid,integer,text,text) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_pedagogical_approve(p_school uuid,p_scope uuid,p_case uuid,p_version integer,p_key text,p_expected_digest text)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_pedagogical_approve(p_school,p_scope,p_case,p_version,p_key,p_expected_digest);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_pedagogical_approve(uuid,uuid,uuid,integer,text,text) FROM PUBLIC,anon,authenticated,service_role;
COMMIT;
