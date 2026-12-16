-- R2.5-D.2-B.1 CANDIDATE ONLY: narrow operator API and trusted worker contract.
-- No activation, no hosted migration, no exposed private schema or direct ACLs.
BEGIN;
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';

-- Bounded, paginated discovery. Exact current roster membership is required,
-- not just the school_admin role. No document bytes or storage path returned.
CREATE FUNCTION schoolnet_private.r25_operator_list(p_school uuid,p_after uuid,p_limit integer)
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
 WHERE b.school_id=p_school AND b.document_revision=1 AND (p_after IS NULL OR b.id>p_after)
 AND schoolnet_private.r25_actor_matrix(cv.mode,b.requester_id,b.approver_id,b.authorizer_id,b.publisher_id)
 ORDER BY b.id LIMIT p_limit
 ) x;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN result;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_operator_list(uuid,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;

-- All state-sensitive commands use exact versions and the expected event.
-- Browser actions never receive the byte-taking kernels. No blind replay:
-- an uncertain normal transition must be refreshed from the server.
CREATE FUNCTION schoolnet_private.r25_operator_transition(p_school uuid,p_case uuid,p_binding uuid,p_action text,p_configuration_version integer,p_case_version integer,p_expected uuid,p_sha text,p_key uuid,p_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE ctl jsonb; result jsonb; expected uuid; why text:=nullif(btrim(p_reason),'');
BEGIN
 IF p_action IS NULL OR p_action NOT IN ('authorize','request','cancel','withdraw') OR p_key IS NULL OR p_configuration_version IS NULL OR p_case_version IS NULL
 OR (p_action IN ('authorize','request') AND (p_sha IS NULL OR p_sha!~'^[0-9a-f]{64}$' OR why IS NOT NULL))
 OR (p_action IN ('cancel','withdraw') AND (p_sha IS NOT NULL OR why IS NULL OR char_length(why) NOT BETWEEN 5 AND 500))
 THEN RAISE EXCEPTION 'R25_OPERATOR_COMMAND_INVALID' USING ERRCODE='22023';END IF;
 ctl:=schoolnet_private.r25_operator_controls(p_school,p_case,p_binding);
 IF (ctl->>'configurationVersion')::integer IS DISTINCT FROM p_configuration_version OR (ctl->>'caseVersion')::integer IS DISTINCT FROM p_case_version THEN RAISE EXCEPTION 'R25_OPERATOR_CHANGED' USING ERRCODE='PT409';END IF;
 expected:=(CASE WHEN p_action='withdraw' THEN ctl->>'publicationId' ELSE ctl->>'latestPendingId' END)::uuid;
 IF expected IS DISTINCT FROM p_expected THEN RAISE EXCEPTION 'R25_OPERATOR_CHANGED' USING ERRCODE='PT409';END IF;
 IF (ctl->'capabilities'->>p_action)::boolean IS DISTINCT FROM true THEN RAISE EXCEPTION 'R25_OPERATOR_ACTION_DENIED' USING ERRCODE='42501';END IF;
 IF p_action IN ('authorize','request') AND ctl->>'sha256' IS DISTINCT FROM p_sha THEN RAISE EXCEPTION 'R25_OPERATOR_CHANGED' USING ERRCODE='PT409';END IF;
 IF p_action='withdraw' THEN result:=schoolnet_private.r25_withdraw(p_school,p_case,p_binding,p_expected,p_key,why);
 ELSE result:=schoolnet_private.r25_pending_transition(p_school,p_case,p_binding,p_action,p_expected,p_key,p_sha,why);END IF;
 RETURN jsonb_build_object('bindingId',p_binding,'caseId',p_case,'eventId',result->>'eventId','action',result->>'action','replayed',coalesce((result->>'replayed')::boolean,false));
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_operator_transition(uuid,uuid,uuid,text,integer,integer,uuid,text,uuid,text) FROM PUBLIC,anon,authenticated,service_role;

-- Preflight with ORIGINAL authenticated JWT: only the actual approver can
-- request this manifest. The worker derives the private path from these IDs.
-- Exact simplified retries are permitted; advanced uncertain results require
-- refresh. No storage path, service key or PDF bytes in this response.
CREATE FUNCTION schoolnet_private.r25_operator_file_proof(p_school uuid,p_case uuid,p_binding uuid,p_action text,p_configuration_version integer,p_case_version integer,p_expected uuid,p_sha text,p_key uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE ctl jsonb; proof jsonb; b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; saved schoolnet_private.school_bulletin_r25_simplified_commands%ROWTYPE; retry boolean:=false;
BEGIN
 IF p_action IS NULL OR p_action NOT IN ('publish','finalize') OR p_key IS NULL OR p_sha IS NULL OR p_sha!~'^[0-9a-f]{64}$' OR p_configuration_version IS NULL OR p_case_version IS NULL THEN RAISE EXCEPTION 'R25_OPERATOR_COMMAND_INVALID' USING ERRCODE='22023';END IF;
 ctl:=schoolnet_private.r25_operator_controls(p_school,p_case,p_binding);
 IF (ctl->>'configurationVersion')::integer IS DISTINCT FROM p_configuration_version OR (ctl->>'caseVersion')::integer IS DISTINCT FROM p_case_version THEN RAISE EXCEPTION 'R25_OPERATOR_CHANGED' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_require_binding_actor(p_school,p_case,p_binding,'finalize');
 IF (p_action='publish' AND ctl->>'mode'<>'simplified') OR (p_action='finalize' AND ctl->>'mode'<>'advanced') THEN RAISE EXCEPTION 'R25_OPERATOR_ACTION_DENIED' USING ERRCODE='42501';END IF;
 IF p_action='publish' AND ctl->>'status'='published' THEN
  SELECT * INTO saved FROM schoolnet_private.school_bulletin_r25_simplified_commands x WHERE x.binding_id=p_binding AND x.operation_key=p_key AND x.actor_id=auth.uid() AND x.session_id::text=auth.jwt()->>'session_id' AND x.expected_previous IS NOT DISTINCT FROM p_expected AND x.pdf_sha256=p_sha AND x.publication_id::text=ctl->>'publicationId';
  IF NOT FOUND THEN RAISE EXCEPTION 'R25_SIMPLE_REPLAY_CONFLICT' USING ERRCODE='PT409';END IF;
  retry:=true;
 ELSE
  IF (ctl->>'latestPendingId')::uuid IS DISTINCT FROM p_expected OR ctl->>'sha256' IS DISTINCT FROM p_sha THEN RAISE EXCEPTION 'R25_OPERATOR_CHANGED' USING ERRCODE='PT409';END IF;
  IF (ctl->'capabilities'->>p_action)::boolean IS DISTINCT FROM true THEN RAISE EXCEPTION 'R25_OPERATOR_ACTION_DENIED' USING ERRCODE='42501';END IF;
 END IF;
 proof:=schoolnet_private.r25_pending_evidence(p_binding,p_sha);
 SELECT * INTO STRICT b FROM schoolnet_private.school_bulletin_publication_bindings WHERE id=p_binding;
 SELECT * INTO STRICT c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=b.case_id AND school_id=b.school_id;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN jsonb_build_object('schoolId',b.school_id,'schoolYearId',c.school_year_id,'classId',c.class_id,'periodId',c.period_id,'caseId',b.case_id,'bindingId',b.id,'revision',b.document_revision,'configurationVersion',p_configuration_version,'caseVersion',p_case_version,'action',p_action,'expectedEventId',p_expected,'operationKey',p_key,'sha256',proof->>'sha256','sourceDigest',proof->>'sourceDigest','fingerprint',proof->>'fingerprint','bytes',(proof->>'bytes')::integer,'replayed',retry,'specimenOnly',true);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_operator_file_proof(uuid,uuid,uuid,text,integer,integer,uuid,text,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Worker-only trust boundary: service credential + authenticated identity
-- independently verified by GoTrue from the original bearer token. The
-- worker MUST NOT accept actor/session/exp or file bytes from browser input.
-- SQL independently checks actual session/account, original roster, version,
-- evidence and exact bytes. The temporary claims context is scoped to this
-- transaction and restored on success and error. The role itself is not
-- changed. No browser grant to this gate or any byte-taking kernel.
CREATE FUNCTION schoolnet_private.r25_operator_worker_commit(p_school uuid,p_case uuid,p_binding uuid,p_action text,p_configuration_version integer,p_case_version integer,p_expected uuid,p_sha text,p_key uuid,p_actor uuid,p_session uuid,p_exp bigint,p_content bytea)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE original text:=current_setting('request.jwt.claims',true); proof jsonb; result jsonb; receipt uuid;
BEGIN
 IF auth.jwt()->>'role' IS DISTINCT FROM 'service_role' OR current_setting('role',true) IS DISTINCT FROM 'service_role' OR p_actor IS NULL OR p_session IS NULL OR p_exp IS NULL OR p_exp<=extract(epoch FROM clock_timestamp()) OR p_exp>extract(epoch FROM clock_timestamp()+interval '24 hours') OR p_content IS NULL OR octet_length(p_content) NOT BETWEEN 500 AND 1048576 THEN RAISE EXCEPTION 'R25_WORKER_DENIED' USING ERRCODE='42501';END IF;
 BEGIN
  PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',p_actor,'role','authenticated','session_id',p_session,'exp',p_exp)::text,true);
  IF auth.uid() IS DISTINCT FROM p_actor THEN RAISE EXCEPTION 'R25_WORKER_DENIED' USING ERRCODE='42501';END IF;
  PERFORM schoolnet_private.s4g6b25_session(true);
  proof:=schoolnet_private.r25_operator_file_proof(p_school,p_case,p_binding,p_action,p_configuration_version,p_case_version,p_expected,p_sha,p_key);
  IF NOT schoolnet_private.s4g6c_verify_pdf_bytes(p_content,(proof->>'bytes')::integer,proof->>'sha256') THEN RAISE EXCEPTION 'R25_FILE_MISMATCH' USING ERRCODE='PT409';END IF;
  IF p_action='publish' THEN
   result:=schoolnet_private.r25_publish_simplified(p_school,p_case,p_binding,p_expected,p_sha,p_key,p_content);
  ELSE
   receipt:=schoolnet_private.r25_issue_receipt_core(p_school,p_binding,p_expected,p_actor,p_session,p_exp,p_key,p_content);
   result:=schoolnet_private.r25_finalize(p_school,p_case,p_binding,receipt,p_key,p_content);
   result:=jsonb_build_object('bindingId',p_binding,'caseId',p_case,'eventId',result->>'eventId','action','published','replayed',false);
  END IF;
  PERFORM set_config('request.jwt.claims',coalesce(original,''),true);
 EXCEPTION WHEN OTHERS THEN
  PERFORM set_config('request.jwt.claims',coalesce(original,''),true);
  RAISE;
 END;
 RETURN result;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_operator_worker_commit(uuid,uuid,uuid,text,integer,integer,uuid,text,uuid,uuid,uuid,bigint,bytea) FROM PUBLIC,anon,authenticated,service_role;

-- Exposed schema only INVOKER wrappers; private definer gates have exact
-- signatures, fixed search path, independent identity checks and no grants.
CREATE FUNCTION schoolnet_private.r25_api_operator_list(p_school uuid,p_after uuid,p_limit integer)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
BEGIN
 IF auth.jwt()->>'role' IS DISTINCT FROM 'authenticated' OR auth.uid() IS NULL THEN RAISE EXCEPTION 'R25_OPERATOR_DENIED' USING ERRCODE='42501';END IF;
 RETURN schoolnet_private.r25_operator_list(p_school,p_after,p_limit);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_operator_list(uuid,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_operator_list(p_school uuid,p_after uuid,p_limit integer)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_operator_list(p_school,p_after,p_limit);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_operator_list(uuid,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_api_operator_controls(p_school uuid,p_case uuid,p_binding uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
BEGIN
 IF auth.jwt()->>'role' IS DISTINCT FROM 'authenticated' OR auth.uid() IS NULL THEN RAISE EXCEPTION 'R25_OPERATOR_DENIED' USING ERRCODE='42501';END IF;
 RETURN schoolnet_private.r25_operator_controls(p_school,p_case,p_binding);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_operator_controls(uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_operator_controls(p_school uuid,p_case uuid,p_binding uuid)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_operator_controls(p_school,p_case,p_binding);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_operator_controls(uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_api_operator_transition(p_school uuid,p_case uuid,p_binding uuid,p_action text,p_configuration_version integer,p_case_version integer,p_expected uuid,p_sha text,p_key uuid,p_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
BEGIN
 IF auth.jwt()->>'role' IS DISTINCT FROM 'authenticated' OR auth.uid() IS NULL THEN RAISE EXCEPTION 'R25_OPERATOR_DENIED' USING ERRCODE='42501';END IF;
 RETURN schoolnet_private.r25_operator_transition(p_school,p_case,p_binding,p_action,p_configuration_version,p_case_version,p_expected,p_sha,p_key,p_reason);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_operator_transition(uuid,uuid,uuid,text,integer,integer,uuid,text,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_operator_transition(p_school uuid,p_case uuid,p_binding uuid,p_action text,p_configuration_version integer,p_case_version integer,p_expected uuid,p_sha text,p_key uuid,p_reason text)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_operator_transition(p_school,p_case,p_binding,p_action,p_configuration_version,p_case_version,p_expected,p_sha,p_key,p_reason);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_operator_transition(uuid,uuid,uuid,text,integer,integer,uuid,text,uuid,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_api_operator_file_proof(p_school uuid,p_case uuid,p_binding uuid,p_action text,p_configuration_version integer,p_case_version integer,p_expected uuid,p_sha text,p_key uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
BEGIN
 IF auth.jwt()->>'role' IS DISTINCT FROM 'authenticated' OR auth.uid() IS NULL THEN RAISE EXCEPTION 'R25_OPERATOR_DENIED' USING ERRCODE='42501';END IF;
 RETURN schoolnet_private.r25_operator_file_proof(p_school,p_case,p_binding,p_action,p_configuration_version,p_case_version,p_expected,p_sha,p_key);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_operator_file_proof(uuid,uuid,uuid,text,integer,integer,uuid,text,uuid) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_operator_file_proof(p_school uuid,p_case uuid,p_binding uuid,p_action text,p_configuration_version integer,p_case_version integer,p_expected uuid,p_sha text,p_key uuid)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_operator_file_proof(p_school,p_case,p_binding,p_action,p_configuration_version,p_case_version,p_expected,p_sha,p_key);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_operator_file_proof(uuid,uuid,uuid,text,integer,integer,uuid,text,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_api_operator_worker_commit(p_school uuid,p_case uuid,p_binding uuid,p_action text,p_configuration_version integer,p_case_version integer,p_expected uuid,p_sha text,p_key uuid,p_actor uuid,p_session uuid,p_exp bigint,p_content bytea)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
BEGIN
 IF auth.jwt()->>'role' IS DISTINCT FROM 'service_role' OR current_setting('role',true) IS DISTINCT FROM 'service_role' THEN RAISE EXCEPTION 'R25_OPERATOR_DENIED' USING ERRCODE='42501';END IF;
 RETURN schoolnet_private.r25_operator_worker_commit(p_school,p_case,p_binding,p_action,p_configuration_version,p_case_version,p_expected,p_sha,p_key,p_actor,p_session,p_exp,p_content);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_operator_worker_commit(uuid,uuid,uuid,text,integer,integer,uuid,text,uuid,uuid,uuid,bigint,bytea) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_operator_worker_commit(p_school uuid,p_case uuid,p_binding uuid,p_action text,p_configuration_version integer,p_case_version integer,p_expected uuid,p_sha text,p_key uuid,p_actor uuid,p_session uuid,p_exp bigint,p_content bytea)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_operator_worker_commit(p_school,p_case,p_binding,p_action,p_configuration_version,p_case_version,p_expected,p_sha,p_key,p_actor,p_session,p_exp,p_content);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_operator_worker_commit(uuid,uuid,uuid,text,integer,integer,uuid,text,uuid,uuid,uuid,bigint,bytea) FROM PUBLIC,anon,authenticated,service_role;
COMMIT;
