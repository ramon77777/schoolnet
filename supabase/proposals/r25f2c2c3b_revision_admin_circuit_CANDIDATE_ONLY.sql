-- R2.5-F.2-C.2-C.3-B CANDIDATE ONLY. After F1A circuit admin and C3A kernel; exact approved revision.
-- No hosted grants, migrations or activation.
BEGIN;
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='60s';
CREATE OR REPLACE FUNCTION schoolnet_private.r25_api_admin_bind_open(p_school uuid,p_scope uuid,p_case uuid,p_case_version integer,p_configuration_version integer,p_authorizer uuid,p_publisher uuid,p_days integer,p_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE bid uuid; win schoolnet_private.school_bulletin_publication_windows%ROWTYPE;
BEGIN
 PERFORM schoolnet_private.r25_admin_context(p_school,true,true);
 IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_cases c JOIN schoolnet_private.school_bulletin_r25_pedagogical_scopes s ON s.id=c.r25_scope_id AND s.school_id=c.school_id JOIN schoolnet_private.school_bulletin_publication_config_versions v ON v.id=s.configuration_id AND v.school_id=s.school_id WHERE c.id=p_case AND c.school_id=p_school AND s.id=p_scope AND c.document_revision BETWEEN 1 AND 50 AND c.row_version=3*c.document_revision AND c.row_version=p_case_version AND c.state='approved' AND v.version=p_configuration_version) THEN RAISE EXCEPTION 'R25_ADMIN_SCOPE_MISMATCH' USING ERRCODE='42501';END IF;
 -- Opening the window is in the same transaction as the exact roster.
 bid:=schoolnet_private.r25_bind_case(p_school,p_case,p_case_version,p_configuration_version,p_authorizer,p_publisher,p_reason);
 PERFORM schoolnet_private.r25_open_publication_window(p_school,bid,p_days,p_reason);
 SELECT * INTO STRICT win FROM schoolnet_private.school_bulletin_publication_windows WHERE binding_id=bid;
 RETURN jsonb_build_object('schoolId',p_school,'scopeId',p_scope,'caseId',p_case,'bindingId',bid,'caseVersion',p_case_version,'configurationVersion',p_configuration_version,'windowUntil',win.valid_until,'specimenOnly',true);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_admin_bind_open(uuid,uuid,uuid,integer,integer,uuid,uuid,integer,text) FROM PUBLIC,anon,authenticated,service_role;
COMMIT;
