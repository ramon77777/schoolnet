-- R2.5-F.1-A CIRCUIT ADMIN — CANDIDATE ONLY.
-- Install in dependency order. No hosted migration, grants, or UI activation.
BEGIN;
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';

CREATE FUNCTION schoolnet_private.r25_api_admin_bind_open(p_school uuid,p_scope uuid,p_case uuid,p_case_version integer,p_configuration_version integer,p_authorizer uuid,p_publisher uuid,p_days integer,p_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE bid uuid; win schoolnet_private.school_bulletin_publication_windows%ROWTYPE;
BEGIN
 PERFORM schoolnet_private.r25_admin_context(p_school,true,true);
 IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_cases c JOIN schoolnet_private.school_bulletin_r25_pedagogical_scopes s ON s.id=c.r25_scope_id AND s.school_id=c.school_id JOIN schoolnet_private.school_bulletin_publication_config_versions v ON v.id=s.configuration_id AND v.school_id=s.school_id WHERE c.id=p_case AND c.school_id=p_school AND s.id=p_scope AND c.document_revision=1 AND v.version=p_configuration_version) THEN RAISE EXCEPTION 'R25_ADMIN_SCOPE_MISMATCH' USING ERRCODE='42501';END IF;
 -- Opening the window is in the same transaction as the exact roster.
 bid:=schoolnet_private.r25_bind_case(p_school,p_case,p_case_version,p_configuration_version,p_authorizer,p_publisher,p_reason);
 PERFORM schoolnet_private.r25_open_publication_window(p_school,bid,p_days,p_reason);
 SELECT * INTO STRICT win FROM schoolnet_private.school_bulletin_publication_windows WHERE binding_id=bid;
 RETURN jsonb_build_object('schoolId',p_school,'scopeId',p_scope,'caseId',p_case,'bindingId',bid,'caseVersion',p_case_version,'configurationVersion',p_configuration_version,'windowUntil',win.valid_until,'specimenOnly',true);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_admin_bind_open(uuid,uuid,uuid,integer,integer,uuid,uuid,integer,text) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_admin_bind_open(p_school uuid,p_scope uuid,p_case uuid,p_case_version integer,p_configuration_version integer,p_authorizer uuid,p_publisher uuid,p_days integer,p_reason text)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_admin_bind_open(p_school,p_scope,p_case,p_case_version,p_configuration_version,p_authorizer,p_publisher,p_days,p_reason);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_admin_bind_open(uuid,uuid,uuid,integer,integer,uuid,uuid,integer,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_api_admin_circuit_read(p_school uuid,p_scope uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; v schoolnet_private.school_bulletin_publication_config_versions%ROWTYPE; c0 schoolnet_private.school_bulletin_v2_cases%ROWTYPE; b0 schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; win schoolnet_private.school_bulletin_publication_windows%ROWTYPE; pend schoolnet_private.school_bulletin_publication_pending_events%ROWTYPE; fin schoolnet_private.school_bulletin_publication_final_events%ROWTYPE;
BEGIN
 PERFORM schoolnet_private.r25_admin_context(p_school,false,false);
 SELECT * INTO s FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes WHERE id=p_scope AND school_id=p_school;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_ADMIN_SCOPE_MISMATCH' USING ERRCODE='42501';END IF;
 SELECT * INTO STRICT v FROM schoolnet_private.school_bulletin_publication_config_versions WHERE id=s.configuration_id AND school_id=s.school_id;
 SELECT * INTO c0 FROM schoolnet_private.school_bulletin_v2_cases WHERE r25_scope_id=s.id AND school_id=s.school_id;
 SELECT * INTO b0 FROM schoolnet_private.school_bulletin_publication_bindings WHERE case_id=c0.id AND school_id=s.school_id AND document_revision=c0.document_revision;
 SELECT * INTO win FROM schoolnet_private.school_bulletin_publication_windows WHERE binding_id=b0.id;
 SELECT * INTO pend FROM schoolnet_private.school_bulletin_publication_pending_events WHERE binding_id=b0.id ORDER BY sequence_no DESC LIMIT 1;
 SELECT * INTO fin FROM schoolnet_private.school_bulletin_publication_final_events WHERE binding_id=b0.id ORDER BY CASE action WHEN 'withdrawn' THEN 1 ELSE 0 END DESC LIMIT 1;
 RETURN jsonb_build_object('schoolId',s.school_id,'scopeId',s.id,'configurationVersion',v.version,'mode',v.mode,'scopeValid',schoolnet_private.r25_ped_valid(s),'closed',EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_r25_scope_closures WHERE scope_id=s.id),'validUntil',s.valid_until,'studentId',s.student_id,'approverId',s.approver_id,'caseId',c0.id,'caseVersion',c0.row_version,'caseState',c0.state,'bindingId',b0.id,'authorizerId',b0.authorizer_id,'publisherId',b0.publisher_id,'windowUntil',win.valid_until,'latestPendingId',pend.id,'latestPendingAction',pend.action,'latestFinalId',fin.id,'latestFinalAction',fin.action,'specimenOnly',true);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_admin_circuit_read(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_admin_circuit_read(p_school uuid,p_scope uuid)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_admin_circuit_read(p_school,p_scope);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_admin_circuit_read(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_api_admin_abandon(p_school uuid,p_case uuid,p_binding uuid,p_expected uuid,p_key uuid,p_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE result jsonb;
BEGIN
 PERFORM schoolnet_private.r25_admin_context(p_school,true,true);
 result:=schoolnet_private.r25_pending_transition(p_school,p_case,p_binding,'abandon',p_expected,p_key,NULL,p_reason);
 RETURN jsonb_build_object('bindingId',p_binding,'caseId',p_case,'eventId',result->>'eventId','action',result->>'action','replayed',(result->>'replayed')::boolean);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_admin_abandon(uuid,uuid,uuid,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_admin_abandon(p_school uuid,p_case uuid,p_binding uuid,p_expected uuid,p_key uuid,p_reason text)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_admin_abandon(p_school,p_case,p_binding,p_expected,p_key,p_reason);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_admin_abandon(uuid,uuid,uuid,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_api_admin_close_scope(p_school uuid,p_scope uuid,p_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE result jsonb;
BEGIN
 PERFORM schoolnet_private.r25_admin_context(p_school,true,true);
 result:=schoolnet_private.r25_close_ped_scope(p_school,p_scope,p_reason);
 RETURN result||jsonb_build_object('scopeId',p_scope);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_admin_close_scope(uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_admin_close_scope(p_school uuid,p_scope uuid,p_reason text)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_admin_close_scope(p_school,p_scope,p_reason);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_admin_close_scope(uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_api_admin_emergency_withdraw(p_school uuid,p_case uuid,p_binding uuid,p_expected uuid,p_key uuid,p_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE result jsonb;
BEGIN
 PERFORM schoolnet_private.r25_admin_context(p_school,false,true);
 result:=schoolnet_private.r25_withdraw(p_school,p_case,p_binding,p_expected,p_key,p_reason);
 RETURN result||jsonb_build_object('bindingId',p_binding,'caseId',p_case);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_admin_emergency_withdraw(uuid,uuid,uuid,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_admin_emergency_withdraw(p_school uuid,p_case uuid,p_binding uuid,p_expected uuid,p_key uuid,p_reason text)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_admin_emergency_withdraw(p_school,p_case,p_binding,p_expected,p_key,p_reason);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_admin_emergency_withdraw(uuid,uuid,uuid,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
COMMIT;
