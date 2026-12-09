-- R2.5-C.2-B.1 CANDIDATE ONLY: internal publication/withdrawal kernel.
-- No API grants, hosted installation or generalization. Existing approved-source
-- guard deliberately remains fixed-scope; C.2-B.2 must qualify a new scope.
BEGIN;
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';
CREATE TABLE schoolnet_private.school_bulletin_publication_receipts (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 binding_id uuid NOT NULL REFERENCES schoolnet_private.school_bulletin_publication_bindings(id),
 request_id uuid NOT NULL,
 actor_id uuid NOT NULL REFERENCES public.profiles(id),
 session_id uuid NOT NULL,
 operation_key uuid NOT NULL,
 pdf_sha256 text NOT NULL CHECK(pdf_sha256 ~ '^[0-9a-f]{64}$'),
 bytes integer NOT NULL CHECK(bytes BETWEEN 500 AND 1048576),
 created_at timestamptz NOT NULL,
 expires_at timestamptz NOT NULL CHECK(expires_at>created_at AND expires_at<=created_at+interval '90 seconds'),
 UNIQUE(binding_id,id),
 FOREIGN KEY(binding_id,request_id) REFERENCES schoolnet_private.school_bulletin_publication_pending_events(binding_id,id)
);
CREATE TABLE schoolnet_private.school_bulletin_publication_final_events (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 binding_id uuid NOT NULL REFERENCES schoolnet_private.school_bulletin_publication_bindings(id),
 request_id uuid NOT NULL,
 receipt_id uuid,
 previous_event_id uuid,
 operation_key uuid NOT NULL,
 actor_id uuid NOT NULL REFERENCES public.profiles(id),
 action text NOT NULL CHECK(action IN ('published','withdrawn')),
 reason text,
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(binding_id,id), UNIQUE(binding_id,action), UNIQUE(binding_id,operation_key), UNIQUE(receipt_id),
 FOREIGN KEY(binding_id,request_id) REFERENCES schoolnet_private.school_bulletin_publication_pending_events(binding_id,id),
 FOREIGN KEY(binding_id,receipt_id) REFERENCES schoolnet_private.school_bulletin_publication_receipts(binding_id,id),
 FOREIGN KEY(binding_id,previous_event_id) REFERENCES schoolnet_private.school_bulletin_publication_final_events(binding_id,id),
 CHECK((action='published' AND receipt_id IS NOT NULL AND previous_event_id IS NULL AND reason IS NULL)
 OR (action='withdrawn' AND receipt_id IS NULL AND previous_event_id IS NOT NULL AND reason IS NOT NULL AND char_length(btrim(reason)) BETWEEN 5 AND 500))
);
ALTER TABLE schoolnet_private.school_bulletin_publication_receipts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE schoolnet_private.school_bulletin_publication_receipts FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER r25_receipts_immutable_rows BEFORE UPDATE OR DELETE ON schoolnet_private.school_bulletin_publication_receipts FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_config_immutable();
CREATE TRIGGER r25_receipts_immutable_truncate BEFORE TRUNCATE ON schoolnet_private.school_bulletin_publication_receipts FOR EACH STATEMENT EXECUTE FUNCTION schoolnet_private.r25_config_immutable();
ALTER TABLE schoolnet_private.school_bulletin_publication_final_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE schoolnet_private.school_bulletin_publication_final_events FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER r25_final_events_immutable_rows BEFORE UPDATE OR DELETE ON schoolnet_private.school_bulletin_publication_final_events FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_config_immutable();
CREATE TRIGGER r25_final_events_immutable_truncate BEFORE TRUNCATE ON schoolnet_private.school_bulletin_publication_final_events FOR EACH STATEMENT EXECUTE FUNCTION schoolnet_private.r25_config_immutable();

CREATE FUNCTION schoolnet_private.r25_pending_final_fence()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $f$
BEGIN
 PERFORM 1 FROM schoolnet_private.school_bulletin_v2_cases c JOIN schoolnet_private.school_bulletin_publication_bindings b ON b.case_id=c.id WHERE b.id=NEW.binding_id FOR UPDATE OF c;
 IF NOT FOUND OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events WHERE binding_id=NEW.binding_id) THEN RAISE EXCEPTION 'R25_FINAL_TERMINAL' USING ERRCODE='PT409'; END IF;
 RETURN NEW;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_pending_final_fence() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER r25_pending_final_fence BEFORE INSERT ON schoolnet_private.school_bulletin_publication_pending_events FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_pending_final_fence();

-- Preserve published evidence and conservative policy: mode change only after
-- a pre-publication abandonment or the withdrawal of an actual publication.
CREATE OR REPLACE FUNCTION schoolnet_private.r25_config_binding_fence()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $f$
BEGIN
 PERFORM 1 FROM public.schoolnet_schools WHERE id=NEW.school_id FOR UPDATE;
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_bindings b WHERE b.school_id=NEW.school_id
 AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_pending_events p WHERE p.binding_id=b.id AND p.action='abandon')
 AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events e WHERE e.binding_id=b.id AND e.action='withdrawn'))
 THEN RAISE EXCEPTION 'R25_CONFIG_BOUND_CIRCUIT' USING ERRCODE='PT409';END IF;
 RETURN NEW;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_config_binding_fence() FROM PUBLIC,anon,authenticated,service_role;

-- Caller must hold school and case locks; checks exact current evidence, not
-- user-provided flags or a preflight result.
CREATE FUNCTION schoolnet_private.r25_final_request(p_binding uuid,p_request uuid)
RETURNS schoolnet_private.school_bulletin_publication_pending_events LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE;
 p schoolnet_private.school_bulletin_publication_pending_events%ROWTYPE; a schoolnet_private.school_bulletin_publication_pending_events%ROWTYPE; proof jsonb;
BEGIN
 SELECT * INTO STRICT b FROM schoolnet_private.school_bulletin_publication_bindings WHERE id=p_binding;
 SELECT * INTO STRICT c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=b.case_id AND school_id=b.school_id FOR UPDATE;
 IF c.state IS DISTINCT FROM 'approved' OR c.row_version IS DISTINCT FROM b.case_version OR c.document_revision IS DISTINCT FROM b.document_revision OR c.snapshot_id IS DISTINCT FROM b.snapshot_id OR c.requester_id IS DISTINCT FROM b.requester_id OR c.approver_id IS DISTINCT FROM b.approver_id THEN RAISE EXCEPTION 'R25_BINDING_STALE' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_binding_no_legacy(b.case_id);
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events WHERE binding_id=b.id) THEN RAISE EXCEPTION 'R25_FINAL_TERMINAL' USING ERRCODE='PT409';END IF;
 SELECT * INTO p FROM schoolnet_private.school_bulletin_publication_pending_events WHERE binding_id=b.id ORDER BY sequence_no DESC LIMIT 1;
 IF NOT FOUND OR p.id IS DISTINCT FROM p_request OR p.action<>'request' OR p.actor_id IS DISTINCT FROM b.publisher_id OR p.expires_at<=clock_timestamp()
 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_windows w WHERE w.binding_id=b.id AND w.valid_from<=clock_timestamp() AND w.valid_until>clock_timestamp()) THEN RAISE EXCEPTION 'R25_FINAL_REQUEST' USING ERRCODE='PT409';END IF;
 SELECT * INTO a FROM schoolnet_private.school_bulletin_publication_pending_events WHERE binding_id=b.id AND id=p.previous_event_id;
 IF NOT FOUND OR a.action<>'authorize' OR a.actor_id IS DISTINCT FROM b.authorizer_id OR a.sequence_no+1<>p.sequence_no OR a.expires_at<=clock_timestamp() OR (a.artifact_id,a.visa_id,a.pdf_sha256,a.source_digest,a.object_fingerprint,a.bytes) IS DISTINCT FROM (p.artifact_id,p.visa_id,p.pdf_sha256,p.source_digest,p.object_fingerprint,p.bytes) THEN RAISE EXCEPTION 'R25_FINAL_REQUEST' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_membership(b.school_id,b.approver_id,b.approver_membership_id,b.approver_assigned_at);
 PERFORM schoolnet_private.r25_membership(b.school_id,b.authorizer_id,b.authorizer_membership_id,b.authorizer_assigned_at);
 PERFORM schoolnet_private.r25_membership(b.school_id,b.publisher_id,b.publisher_membership_id,b.publisher_assigned_at);
 proof:=schoolnet_private.r25_pending_evidence(b.id,p.pdf_sha256);
 IF (p.artifact_id::text,p.visa_id::text,p.pdf_sha256,p.source_digest,p.object_fingerprint,p.bytes) IS DISTINCT FROM (proof->>'artifactId',proof->>'visaId',proof->>'sha256',proof->>'sourceDigest',proof->>'fingerprint',(proof->>'bytes')::integer) THEN RAISE EXCEPTION 'R25_EVIDENCE_CHANGED' USING ERRCODE='PT409';END IF;
 RETURN p;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_final_request(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Worker-only internal contract. The future Edge worker must authenticate
-- the approver, fetch the private object itself and pass the retrieved bytes.
-- No public wrapper or EXECUTE permission for service_role in this candidate.
CREATE FUNCTION schoolnet_private.r25_issue_receipt(p_school uuid,p_binding uuid,p_request uuid,p_actor uuid,p_session uuid,p_exp bigint,p_key uuid,p_content bytea)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; p schoolnet_private.school_bulletin_publication_pending_events%ROWTYPE; deadline timestamptz; stamped timestamptz; sess_end timestamptz; receipt uuid;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 IF auth.jwt()->>'role' IS DISTINCT FROM 'service_role' OR p_key IS NULL OR p_actor IS NULL OR p_session IS NULL OR p_exp IS NULL OR p_exp<=extract(epoch FROM clock_timestamp()) OR p_exp>extract(epoch FROM clock_timestamp()+interval '24 hours') OR p_content IS NULL OR octet_length(p_content) NOT BETWEEN 500 AND 1048576 THEN RAISE EXCEPTION 'R25_RECEIPT_DENIED' USING ERRCODE='42501';END IF;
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
REVOKE ALL ON FUNCTION schoolnet_private.r25_issue_receipt(uuid,uuid,uuid,uuid,uuid,bigint,uuid,bytea) FROM PUBLIC,anon,authenticated,service_role;

-- Mandatory live source check, using the real fixed-scope R2 helper.
-- This deliberately denies unqualified new scopes. Do not replace with
-- a client claim, cached digest, or a QA stub in a hosted release.
CREATE FUNCTION schoolnet_private.r25_live_source_check(p_binding uuid,p_request uuid)
RETURNS void LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; p schoolnet_private.school_bulletin_publication_pending_events%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; live jsonb;
BEGIN
 SELECT * INTO STRICT b FROM schoolnet_private.school_bulletin_publication_bindings WHERE id=p_binding;
 SELECT * INTO STRICT p FROM schoolnet_private.school_bulletin_publication_pending_events WHERE id=p_request AND binding_id=b.id;
 SELECT * INTO STRICT c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=b.case_id AND school_id=b.school_id;
 PERFORM schoolnet_private.s4g6b25_lock_sources();
 live:=schoolnet_private.s4g6b25_approved_source(c.id);
 IF live->>'caseId' IS DISTINCT FROM c.id::text OR live->>'schoolId' IS DISTINCT FROM c.school_id::text OR live->>'schoolYearId' IS DISTINCT FROM c.school_year_id::text OR live->>'classId' IS DISTINCT FROM c.class_id::text OR live->>'periodId' IS DISTINCT FROM c.period_id::text OR live->>'studentId' IS DISTINCT FROM c.student_id::text OR live->>'snapshotId' IS DISTINCT FROM b.snapshot_id::text OR live->>'documentRevision' IS DISTINCT FROM b.document_revision::text OR live->>'caseState' IS DISTINCT FROM 'approved' OR live->>'sourceDigest' IS DISTINCT FROM p.source_digest OR encode(sha256(convert_to((live->'projection')::text,'UTF8')),'hex') IS DISTINCT FROM p.source_digest THEN RAISE EXCEPTION 'R25_LIVE_SOURCE_CHANGED' USING ERRCODE='PT409';END IF;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_live_source_check(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_finalize(p_school uuid,p_case uuid,p_binding uuid,p_receipt uuid,p_key uuid,p_content bytea)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE r schoolnet_private.school_bulletin_publication_receipts%ROWTYPE; p schoolnet_private.school_bulletin_publication_pending_events%ROWTYPE; e schoolnet_private.school_bulletin_publication_final_events%ROWTYPE;
BEGIN
 IF p_receipt IS NULL OR p_key IS NULL OR p_content IS NULL OR octet_length(p_content) NOT BETWEEN 500 AND 1048576 THEN RAISE EXCEPTION 'R25_RECEIPT_DENIED' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.r25_require_binding_actor(p_school,p_case,p_binding,'finalize');
 SELECT * INTO r FROM schoolnet_private.school_bulletin_publication_receipts WHERE id=p_receipt AND binding_id=p_binding AND actor_id=auth.uid() AND session_id::text=auth.jwt()->>'session_id' AND operation_key=p_key AND expires_at>clock_timestamp() FOR UPDATE;
 IF NOT FOUND OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events WHERE receipt_id=p_receipt) THEN RAISE EXCEPTION 'R25_RECEIPT_DENIED' USING ERRCODE='42501';END IF;
 p:=schoolnet_private.r25_final_request(p_binding,r.request_id);
 IF (r.pdf_sha256,r.bytes) IS DISTINCT FROM (p.pdf_sha256,p.bytes) OR NOT schoolnet_private.s4g6c_verify_pdf_bytes(p_content,r.bytes,r.pdf_sha256) THEN RAISE EXCEPTION 'R25_FILE_MISMATCH' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_live_source_check(p_binding,p.id);
 PERFORM schoolnet_private.s4g6b25_session(false);
 IF r.expires_at<=clock_timestamp() OR p.expires_at<=clock_timestamp() OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_windows WHERE binding_id=p_binding AND valid_until>clock_timestamp()) THEN RAISE EXCEPTION 'R25_RECEIPT_DENIED' USING ERRCODE='42501';END IF;
 INSERT INTO schoolnet_private.school_bulletin_publication_final_events(binding_id,request_id,receipt_id,operation_key,actor_id,action) VALUES(p_binding,p.id,r.id,p_key,auth.uid(),'published') RETURNING * INTO e;
 RETURN jsonb_build_object('eventId',e.id,'action',e.action,'familyAccessEnabled',false);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_finalize(uuid,uuid,uuid,uuid,uuid,bytea) FROM PUBLIC,anon,authenticated,service_role;

-- Withdrawal remains possible after expiry, stale case or revoked other
-- actors: active nominated publisher, or confirmed Super Admin for emergency.
-- Never grant publication authority through this path.
CREATE FUNCTION schoolnet_private.r25_withdraw(p_school uuid,p_case uuid,p_binding uuid,p_expected uuid,p_key uuid,p_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET lock_timeout='2s' AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; e schoolnet_private.school_bulletin_publication_final_events%ROWTYPE; prev schoolnet_private.school_bulletin_publication_final_events%ROWTYPE; who text; why text:=btrim(p_reason); school_status text;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 IF p_key IS NULL OR p_expected IS NULL OR why IS NULL OR char_length(why) NOT BETWEEN 5 AND 500 THEN RAISE EXCEPTION 'R25_WITHDRAW_INVALID' USING ERRCODE='22023';END IF;
 PERFORM schoolnet_private.s4g6b25_session(true);
 PERFORM 1 FROM auth.users WHERE id=auth.uid() AND NOT coalesce(is_anonymous,false) AND email_confirmed_at IS NOT NULL FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_WITHDRAW_DENIED' USING ERRCODE='42501';END IF;
 SELECT role::text INTO who FROM public.profiles WHERE id=auth.uid() FOR SHARE;
 IF who IS NULL OR who NOT IN ('admin','school_admin') THEN RAISE EXCEPTION 'R25_WITHDRAW_DENIED' USING ERRCODE='42501';END IF;
 SELECT status INTO school_status FROM public.schoolnet_schools WHERE id=p_school FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_WITHDRAW_DENIED' USING ERRCODE='42501';END IF;
 SELECT * INTO b FROM schoolnet_private.school_bulletin_publication_bindings WHERE id=p_binding AND school_id=p_school AND case_id=p_case;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_WITHDRAW_DENIED' USING ERRCODE='42501';END IF;
 IF who='school_admin' THEN
  IF school_status IS DISTINCT FROM 'active' OR b.publisher_id IS DISTINCT FROM auth.uid() THEN RAISE EXCEPTION 'R25_WITHDRAW_DENIED' USING ERRCODE='42501';END IF;
  PERFORM schoolnet_private.r25_membership(b.school_id,b.publisher_id,b.publisher_membership_id,b.publisher_assigned_at);
 END IF;
 PERFORM 1 FROM schoolnet_private.school_bulletin_v2_cases WHERE id=b.case_id AND school_id=b.school_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_WITHDRAW_DENIED' USING ERRCODE='42501';END IF;
 SELECT * INTO prev FROM schoolnet_private.school_bulletin_publication_final_events WHERE binding_id=b.id AND action='published';
 IF NOT FOUND OR prev.id IS DISTINCT FROM p_expected THEN RAISE EXCEPTION 'R25_WITHDRAW_CHANGED' USING ERRCODE='PT409';END IF;
 SELECT * INTO e FROM schoolnet_private.school_bulletin_publication_final_events WHERE binding_id=b.id AND action='withdrawn';
 IF FOUND THEN
  IF e.operation_key IS DISTINCT FROM p_key OR e.actor_id IS DISTINCT FROM auth.uid() OR e.reason IS DISTINCT FROM why THEN RAISE EXCEPTION 'R25_FINAL_TERMINAL' USING ERRCODE='PT409';END IF;
  RETURN jsonb_build_object('eventId',e.id,'action',e.action,'replayed',true);
 END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 INSERT INTO schoolnet_private.school_bulletin_publication_final_events(binding_id,request_id,previous_event_id,operation_key,actor_id,action,reason) VALUES(b.id,prev.request_id,prev.id,p_key,auth.uid(),'withdrawn',why) RETURNING * INTO e;
 RETURN jsonb_build_object('eventId',e.id,'action',e.action,'replayed',false);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_withdraw(uuid,uuid,uuid,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
COMMIT;
