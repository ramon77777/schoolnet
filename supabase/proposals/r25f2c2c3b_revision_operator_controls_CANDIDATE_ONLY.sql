-- R2.5-F.2-C.2-C.3-B CANDIDATE ONLY. After C3A kernel/companion and D2A; exact nominated revision controls.
-- No hosted grants, migrations or activation.
BEGIN;
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='60s';
CREATE OR REPLACE FUNCTION schoolnet_private.r25_operator_controls(p_school uuid,p_case uuid,p_binding uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; cv schoolnet_private.school_bulletin_publication_config_versions%ROWTYPE; prev schoolnet_private.school_bulletin_publication_pending_events%ROWTYPE; final_event schoolnet_private.school_bulletin_publication_final_events%ROWTYPE; win schoolnet_private.school_bulletin_publication_windows%ROWTYPE;
 a schoolnet_private.school_bulletin_v2_pdf_artifacts%ROWTYPE; proof jsonb; role_action text; who uuid:=auth.uid(); guard_ok boolean:=false; window_ok boolean:=false; pending_ok boolean:=false;
 state text; can_publish boolean:=false; can_authorize boolean:=false; can_request boolean:=false; can_finalize boolean:=false; can_cancel boolean:=false; can_withdraw boolean:=false;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 IF schoolnet_private.r25_config_scope(p_school,false,true) IS DISTINCT FROM 'school_admin' THEN RAISE EXCEPTION 'R25_OPERATOR_DENIED' USING ERRCODE='42501';END IF;
 SELECT * INTO b FROM schoolnet_private.school_bulletin_publication_bindings x WHERE x.id=p_binding AND x.school_id=p_school AND x.case_id=p_case AND who IN(x.approver_id,x.authorizer_id,x.publisher_id) AND x.document_revision BETWEEN 1 AND 50 AND x.case_version=3*x.document_revision;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_OPERATOR_DENIED' USING ERRCODE='42501';END IF;
 IF who=b.approver_id THEN PERFORM schoolnet_private.r25_membership(b.school_id,who,b.approver_membership_id,b.approver_assigned_at);role_action:='finalize';
 ELSIF who=b.authorizer_id THEN PERFORM schoolnet_private.r25_membership(b.school_id,who,b.authorizer_membership_id,b.authorizer_assigned_at);role_action:='authorize';
 ELSE PERFORM schoolnet_private.r25_membership(b.school_id,who,b.publisher_membership_id,b.publisher_assigned_at);role_action:='request';END IF;
 SELECT * INTO STRICT c FROM schoolnet_private.school_bulletin_v2_cases x WHERE x.id=b.case_id AND x.school_id=b.school_id AND x.r25_scope_id IS NOT NULL FOR UPDATE;
 SELECT * INTO STRICT cv FROM schoolnet_private.school_bulletin_publication_config_versions x WHERE x.id=b.configuration_id AND x.school_id=b.school_id;
 IF NOT schoolnet_private.r25_actor_matrix(cv.mode,b.requester_id,b.approver_id,b.authorizer_id,b.publisher_id) THEN RAISE EXCEPTION 'R25_OPERATOR_DENIED' USING ERRCODE='42501';END IF;
 SELECT * INTO prev FROM schoolnet_private.school_bulletin_publication_pending_events x WHERE x.binding_id=b.id ORDER BY sequence_no DESC LIMIT 1;
 SELECT * INTO final_event FROM schoolnet_private.school_bulletin_publication_final_events x WHERE x.binding_id=b.id ORDER BY CASE x.action WHEN 'withdrawn' THEN 1 ELSE 0 END DESC LIMIT 1;
 SELECT * INTO win FROM schoolnet_private.school_bulletin_publication_windows x WHERE x.binding_id=b.id;
 state:=CASE WHEN final_event.id IS NOT NULL THEN final_event.action WHEN prev.action='abandon' THEN 'abandoned' WHEN prev.action='request' THEN 'requested' WHEN prev.action='authorize' THEN 'authorized' WHEN prev.action='cancel' THEN 'cancelled' ELSE 'ready' END;
 IF final_event.action='published' AND who=b.publisher_id THEN
  PERFORM schoolnet_private.r25_membership(b.school_id,who,b.publisher_membership_id,b.publisher_assigned_at);can_withdraw:=true;
 END IF;
 IF final_event.id IS NULL AND state<>'abandoned' THEN
  BEGIN
   PERFORM schoolnet_private.r25_require_binding_actor(p_school,p_case,b.id,role_action);guard_ok:=true;
  EXCEPTION WHEN insufficient_privilege OR SQLSTATE 'PT409' THEN guard_ok:=false;
  END;
  window_ok:=coalesce(win.valid_from<=clock_timestamp() AND win.valid_until>clock_timestamp(),false);
  pending_ok:=coalesce(prev.expires_at>clock_timestamp(),false);
  IF guard_ok AND window_ok THEN
   SELECT * INTO a FROM schoolnet_private.school_bulletin_v2_pdf_artifacts x WHERE x.case_id=b.case_id AND x.school_id=b.school_id AND x.snapshot_id=b.snapshot_id AND x.document_revision=b.document_revision AND x.r25_scope_id=c.r25_scope_id;
   IF FOUND THEN
    BEGIN proof:=schoolnet_private.r25_pending_evidence(b.id,a.pdf_sha256);
    EXCEPTION WHEN insufficient_privilege OR SQLSTATE 'PT409' THEN proof:=NULL;
    END;
   END IF;
   can_cancel:=who=b.authorizer_id AND state IN ('authorized','requested');
   IF proof IS NOT NULL THEN
    can_authorize:=cv.mode='advanced' AND who=b.authorizer_id AND state IN ('ready','cancelled');
    can_request:=cv.mode='advanced' AND who=b.publisher_id AND state='authorized' AND pending_ok AND prev.pdf_sha256=proof->>'sha256';
    can_finalize:=cv.mode='advanced' AND who=b.approver_id AND state='requested' AND pending_ok AND prev.pdf_sha256=proof->>'sha256';
    can_publish:=cv.mode='simplified' AND who=b.approver_id AND (state IN ('ready','cancelled') OR (state IN ('authorized','requested') AND pending_ok AND prev.pdf_sha256=proof->>'sha256'));
   END IF;
  END IF;
 END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN jsonb_build_object('schoolId',b.school_id,'caseId',b.case_id,'bindingId',b.id,'configurationId',cv.id,'configurationVersion',cv.version,'caseVersion',b.case_version,'revision',b.document_revision,'mode',cv.mode,'status',state,'latestPendingId',prev.id,'publicationId',final_event.id,'windowUntil',win.valid_until,'pendingUntil',prev.expires_at,'sha256',proof->>'sha256','bytes',(proof->>'bytes')::integer,'specimenOnly',true,'capabilities',jsonb_build_object('publish',can_publish,'authorize',can_authorize,'request',can_request,'finalize',can_finalize,'cancel',can_cancel,'withdraw',can_withdraw));
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_operator_controls(uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
COMMIT;
