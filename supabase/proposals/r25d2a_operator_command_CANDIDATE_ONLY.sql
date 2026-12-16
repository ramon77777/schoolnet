-- R2.5-D.2-A CANDIDATE ONLY. Atomic simplified publication and operator controls.
-- No public RPC, hosted grant or deployable worker.
BEGIN;
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';
-- Preserve the original receipt checks. The shared implementation has no
-- EXECUTE grants; the original service-only entrypoint retains its guard.
CREATE FUNCTION schoolnet_private.r25_issue_receipt_core(p_school uuid,p_binding uuid,p_request uuid,p_actor uuid,p_session uuid,p_exp bigint,p_key uuid,p_content bytea)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; p schoolnet_private.school_bulletin_publication_pending_events%ROWTYPE; deadline timestamptz; stamped timestamptz; sess_end timestamptz; receipt uuid;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 IF p_key IS NULL OR p_actor IS NULL OR p_session IS NULL OR p_exp IS NULL OR p_exp<=extract(epoch FROM clock_timestamp()) OR p_exp>extract(epoch FROM clock_timestamp()+interval '24 hours') OR p_content IS NULL OR octet_length(p_content) NOT BETWEEN 500 AND 1048576 THEN RAISE EXCEPTION 'R25_RECEIPT_DENIED' USING ERRCODE='42501';END IF;
 SELECT s.not_after INTO sess_end FROM auth.sessions s JOIN auth.users u ON u.id=s.user_id WHERE s.id=p_session AND s.user_id=p_actor AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) AND u.deleted_at IS NULL AND (u.banned_until IS NULL OR u.banned_until<clock_timestamp()) AND NOT coalesce(u.is_anonymous,false) AND u.email_confirmed_at IS NOT NULL FOR SHARE OF s,u;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_RECEIPT_DENIED' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM public.schoolnet_schools WHERE id=p_school AND status='active' FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_RECEIPT_DENIED' USING ERRCODE='42501';END IF;
 SELECT * INTO b FROM schoolnet_private.school_bulletin_publication_bindings WHERE id=p_binding AND school_id=p_school AND approver_id=p_actor;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_RECEIPT_DENIED' USING ERRCODE='42501';END IF;
 p:=schoolnet_private.r25_final_request(b.id,p_request);
 IF NOT schoolnet_private.s4g6c_verify_pdf_bytes(p_content,p.bytes,p.pdf_sha256) THEN RAISE EXCEPTION 'R25_FILE_MISMATCH' USING ERRCODE='PT409';END IF;
 stamped:=clock_timestamp();deadline:=least(stamped+interval '90 seconds',p.expires_at,to_timestamp(p_exp),coalesce(sess_end,stamped+interval '90 seconds'));
 IF deadline<=stamped THEN RAISE EXCEPTION 'R25_RECEIPT_DENIED' USING ERRCODE='42501';END IF;
 INSERT INTO schoolnet_private.school_bulletin_publication_receipts(binding_id,request_id,actor_id,session_id,operation_key,pdf_sha256,bytes,created_at,expires_at)
 VALUES(b.id,p.id,p_actor,p_session,p_key,p.pdf_sha256,p.bytes,stamped,deadline) RETURNING id INTO receipt;
 RETURN receipt;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_issue_receipt_core(uuid,uuid,uuid,uuid,uuid,bigint,uuid,bytea) FROM PUBLIC,anon,authenticated,service_role;
CREATE OR REPLACE FUNCTION schoolnet_private.r25_issue_receipt(p_school uuid,p_binding uuid,p_request uuid,p_actor uuid,p_session uuid,p_exp bigint,p_key uuid,p_content bytea)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 IF auth.jwt()->>'role' IS DISTINCT FROM 'service_role' THEN RAISE EXCEPTION 'R25_RECEIPT_DENIED' USING ERRCODE='42501';END IF;
 RETURN schoolnet_private.r25_issue_receipt_core(p_school,p_binding,p_request,p_actor,p_session,p_exp,p_key,p_content);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_issue_receipt(uuid,uuid,uuid,uuid,uuid,bigint,uuid,bytea) FROM PUBLIC,anon,authenticated,service_role;

CREATE TABLE schoolnet_private.school_bulletin_r25_simplified_commands (
 binding_id uuid PRIMARY KEY REFERENCES schoolnet_private.school_bulletin_publication_bindings(id) ON DELETE RESTRICT,
 operation_key uuid NOT NULL,
 actor_id uuid NOT NULL REFERENCES public.profiles(id),
 session_id uuid NOT NULL,
 expected_previous uuid,
 pdf_sha256 text NOT NULL CHECK(pdf_sha256~'^[0-9a-f]{64}$'),
 publication_id uuid NOT NULL UNIQUE,
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 FOREIGN KEY(binding_id,expected_previous) REFERENCES schoolnet_private.school_bulletin_publication_pending_events(binding_id,id),
 FOREIGN KEY(binding_id,publication_id) REFERENCES schoolnet_private.school_bulletin_publication_final_events(binding_id,id)
);
ALTER TABLE schoolnet_private.school_bulletin_r25_simplified_commands ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE schoolnet_private.school_bulletin_r25_simplified_commands FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER r25_simplified_immutable BEFORE UPDATE OR DELETE ON schoolnet_private.school_bulletin_r25_simplified_commands FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_config_immutable();
CREATE TRIGGER r25_simplified_no_truncate BEFORE TRUNCATE ON schoolnet_private.school_bulletin_r25_simplified_commands FOR EACH STATEMENT EXECUTE FUNCTION schoolnet_private.r25_config_immutable();

-- Future trusted worker only: actual Storage bytes and independently verified
-- original JWT. Never expose this byte-taking function as a browser RPC.
CREATE FUNCTION schoolnet_private.r25_publish_simplified(p_school uuid,p_case uuid,p_binding uuid,p_previous uuid,p_sha text,p_key uuid,p_content bytea)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; prev schoolnet_private.school_bulletin_publication_pending_events%ROWTYPE; published schoolnet_private.school_bulletin_publication_final_events%ROWTYPE; saved schoolnet_private.school_bulletin_r25_simplified_commands%ROWTYPE;
 config_mode text; proof jsonb; result jsonb; receipt uuid; request_id uuid; predecessor uuid; sid uuid; token_exp bigint; auth_key uuid; req_key uuid;
BEGIN
 IF p_key IS NULL OR p_sha IS NULL OR p_sha!~'^[0-9a-f]{64}$' OR p_content IS NULL OR octet_length(p_content) NOT BETWEEN 500 AND 1048576 THEN RAISE EXCEPTION 'R25_SIMPLE_INVALID' USING ERRCODE='22023';END IF;
 PERFORM schoolnet_private.r25_require_binding_actor(p_school,p_case,p_binding,'finalize');
 SELECT * INTO STRICT b FROM schoolnet_private.school_bulletin_publication_bindings WHERE id=p_binding;
 SELECT mode INTO config_mode FROM schoolnet_private.school_bulletin_publication_config_versions WHERE id=b.configuration_id AND school_id=b.school_id;
 IF config_mode IS DISTINCT FROM 'simplified' OR b.document_revision<>1 OR b.approver_id IS DISTINCT FROM b.authorizer_id OR b.approver_id IS DISTINCT FROM b.publisher_id THEN RAISE EXCEPTION 'R25_SIMPLE_MODE_DENIED' USING ERRCODE='42501';END IF;
 sid:=(auth.jwt()->>'session_id')::uuid;token_exp:=(auth.jwt()->>'exp')::bigint;
 proof:=schoolnet_private.r25_pending_evidence(b.id,p_sha);
 IF NOT schoolnet_private.s4g6c_verify_pdf_bytes(p_content,(proof->>'bytes')::integer,p_sha) THEN RAISE EXCEPTION 'R25_FILE_MISMATCH' USING ERRCODE='PT409';END IF;
 SELECT * INTO saved FROM schoolnet_private.school_bulletin_r25_simplified_commands x WHERE x.binding_id=b.id;
 IF FOUND THEN
  IF saved.operation_key IS DISTINCT FROM p_key OR saved.actor_id IS DISTINCT FROM auth.uid() OR saved.session_id IS DISTINCT FROM sid OR saved.expected_previous IS DISTINCT FROM p_previous OR saved.pdf_sha256 IS DISTINCT FROM p_sha OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events x WHERE x.binding_id=b.id AND x.action='withdrawn') THEN RAISE EXCEPTION 'R25_SIMPLE_REPLAY_CONFLICT' USING ERRCODE='PT409';END IF;
  SELECT * INTO published FROM schoolnet_private.school_bulletin_publication_final_events x WHERE x.id=saved.publication_id AND x.binding_id=b.id AND x.action='published' AND x.actor_id=auth.uid() AND x.operation_key=p_key;
  IF NOT FOUND THEN RAISE EXCEPTION 'R25_SIMPLE_REPLAY_CONFLICT' USING ERRCODE='PT409';END IF;
  PERFORM schoolnet_private.r25_live_source_check(b.id,published.request_id);
  PERFORM schoolnet_private.s4g6b25_session(false);
  RETURN jsonb_build_object('bindingId',b.id,'caseId',b.case_id,'eventId',published.id,'action','published','replayed',true);
 END IF;
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events x WHERE x.binding_id=b.id) THEN RAISE EXCEPTION 'R25_FINAL_TERMINAL' USING ERRCODE='PT409';END IF;
 SELECT * INTO prev FROM schoolnet_private.school_bulletin_publication_pending_events x WHERE x.binding_id=b.id ORDER BY sequence_no DESC LIMIT 1;
 IF prev.id IS DISTINCT FROM p_previous OR prev.action='abandon' THEN RAISE EXCEPTION 'R25_TRANSITION_CHANGED' USING ERRCODE='PT409';END IF;
 auth_key:=md5('SCHOOLNET:R25:authorize:'||p_key::text)::uuid;
 req_key:=md5('SCHOOLNET:R25:request:'||p_key::text)::uuid;
 IF auth_key=p_key OR req_key=p_key OR auth_key=req_key THEN RAISE EXCEPTION 'R25_SIMPLE_INVALID' USING ERRCODE='22023';END IF;
 predecessor:=prev.id;
 IF prev.id IS NULL OR prev.action='cancel' THEN
  result:=schoolnet_private.r25_pending_transition(p_school,p_case,b.id,'authorize',predecessor,auth_key,p_sha,NULL);
  predecessor:=(result->>'eventId')::uuid;
 END IF;
 IF prev.id IS NULL OR prev.action IN ('cancel','authorize') THEN
  result:=schoolnet_private.r25_pending_transition(p_school,p_case,b.id,'request',predecessor,req_key,p_sha,NULL);
  request_id:=(result->>'eventId')::uuid;
 ELSIF prev.action='request' THEN
  IF prev.pdf_sha256 IS DISTINCT FROM p_sha THEN RAISE EXCEPTION 'R25_EVIDENCE_CHANGED' USING ERRCODE='PT409';END IF;
  request_id:=prev.id;
 ELSE RAISE EXCEPTION 'R25_TRANSITION_ORDER' USING ERRCODE='PT409';END IF;
 receipt:=schoolnet_private.r25_issue_receipt_core(p_school,b.id,request_id,auth.uid(),sid,token_exp,p_key,p_content);
 result:=schoolnet_private.r25_finalize(p_school,p_case,b.id,receipt,p_key,p_content);
 INSERT INTO schoolnet_private.school_bulletin_r25_simplified_commands(binding_id,operation_key,actor_id,session_id,expected_previous,pdf_sha256,publication_id)
 VALUES(b.id,p_key,auth.uid(),sid,p_previous,p_sha,(result->>'eventId')::uuid);
 RETURN jsonb_build_object('bindingId',b.id,'caseId',b.case_id,'eventId',result->>'eventId','action','published','replayed',false);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_publish_simplified(uuid,uuid,uuid,uuid,text,uuid,bytea) FROM PUBLIC,anon,authenticated,service_role;

-- Operator snapshot for one exact nominated binding. No raw dossier or path.
-- Read uses the same school lock order as writes. Finalization independently
-- recomputes the live source; this snapshot never represents a final decision.
CREATE FUNCTION schoolnet_private.r25_operator_controls(p_school uuid,p_case uuid,p_binding uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; cv schoolnet_private.school_bulletin_publication_config_versions%ROWTYPE; prev schoolnet_private.school_bulletin_publication_pending_events%ROWTYPE; final_event schoolnet_private.school_bulletin_publication_final_events%ROWTYPE; win schoolnet_private.school_bulletin_publication_windows%ROWTYPE;
 a schoolnet_private.school_bulletin_v2_pdf_artifacts%ROWTYPE; proof jsonb; role_action text; who uuid:=auth.uid(); guard_ok boolean:=false; window_ok boolean:=false; pending_ok boolean:=false;
 state text; can_publish boolean:=false; can_authorize boolean:=false; can_request boolean:=false; can_finalize boolean:=false; can_cancel boolean:=false; can_withdraw boolean:=false;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 IF schoolnet_private.r25_config_scope(p_school,false,true) IS DISTINCT FROM 'school_admin' THEN RAISE EXCEPTION 'R25_OPERATOR_DENIED' USING ERRCODE='42501';END IF;
 SELECT * INTO b FROM schoolnet_private.school_bulletin_publication_bindings x WHERE x.id=p_binding AND x.school_id=p_school AND x.case_id=p_case AND who IN(x.approver_id,x.authorizer_id,x.publisher_id) AND x.document_revision=1;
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
