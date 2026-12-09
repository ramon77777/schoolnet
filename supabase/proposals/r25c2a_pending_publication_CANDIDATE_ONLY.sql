-- R2.5-C.2-A CANDIDATE ONLY. Pending publication lifecycle, not a release.
-- Requires B and C.1. No public RPC, GRANT, published event or family reader.
BEGIN;
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';

-- Explicit owner-approved, bounded authority for the frozen roster.
CREATE TABLE schoolnet_private.school_bulletin_publication_windows (
 binding_id uuid PRIMARY KEY REFERENCES schoolnet_private.school_bulletin_publication_bindings(id),
 actor_id uuid NOT NULL REFERENCES public.profiles(id),
 valid_from timestamptz NOT NULL,
 valid_until timestamptz NOT NULL,
 reason text NOT NULL CHECK(char_length(btrim(reason)) BETWEEN 5 AND 500),
 CHECK(valid_until>valid_from AND valid_until<=valid_from+interval '7 days')
);

-- One chain per immutable binding. A pending event is never publication proof.
CREATE TABLE schoolnet_private.school_bulletin_publication_pending_events (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 binding_id uuid NOT NULL REFERENCES schoolnet_private.school_bulletin_publication_bindings(id),
 sequence_no integer NOT NULL CHECK(sequence_no>0),
 previous_event_id uuid,
 operation_key uuid NOT NULL,
 actor_id uuid NOT NULL REFERENCES public.profiles(id),
 action text NOT NULL CHECK(action IN ('authorize','request','cancel','abandon')),
 reason text,
 artifact_id uuid REFERENCES schoolnet_private.school_bulletin_v2_pdf_artifacts(id),
 visa_id uuid REFERENCES schoolnet_private.school_bulletin_v2_pilot_visas(id),
 pdf_sha256 text CHECK(pdf_sha256 ~ '^[0-9a-f]{64}$'),
 source_digest text CHECK(source_digest ~ '^[0-9a-f]{64}$'),
 object_fingerprint text CHECK(object_fingerprint ~ '^[0-9a-f]{64}$'),
 bytes integer CHECK(bytes BETWEEN 500 AND 1048576),
 created_at timestamptz NOT NULL,
 expires_at timestamptz,
 UNIQUE(binding_id,id),
 UNIQUE(binding_id,sequence_no),
 UNIQUE(binding_id,operation_key),
 FOREIGN KEY(binding_id,previous_event_id) REFERENCES schoolnet_private.school_bulletin_publication_pending_events(binding_id,id),
 CHECK((sequence_no=1 AND previous_event_id IS NULL) OR (sequence_no>1 AND previous_event_id IS NOT NULL)),
 CHECK((action IN ('authorize','request') AND artifact_id IS NOT NULL AND visa_id IS NOT NULL AND pdf_sha256 IS NOT NULL AND source_digest IS NOT NULL AND object_fingerprint IS NOT NULL AND bytes IS NOT NULL AND expires_at IS NOT NULL AND expires_at>created_at AND expires_at<=created_at+interval '7 days' AND reason IS NULL)
 OR (action IN ('cancel','abandon') AND artifact_id IS NULL AND visa_id IS NULL AND pdf_sha256 IS NULL AND source_digest IS NULL AND object_fingerprint IS NULL AND bytes IS NULL AND expires_at IS NULL AND reason IS NOT NULL AND char_length(btrim(reason)) BETWEEN 5 AND 500))
);
ALTER TABLE schoolnet_private.school_bulletin_publication_windows ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE schoolnet_private.school_bulletin_publication_windows FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER r25_windows_immutable_rows BEFORE UPDATE OR DELETE ON schoolnet_private.school_bulletin_publication_windows FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_config_immutable();
CREATE TRIGGER r25_windows_immutable_truncate BEFORE TRUNCATE ON schoolnet_private.school_bulletin_publication_windows FOR EACH STATEMENT EXECUTE FUNCTION schoolnet_private.r25_config_immutable();
ALTER TABLE schoolnet_private.school_bulletin_publication_pending_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE schoolnet_private.school_bulletin_publication_pending_events FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER r25_pending_events_immutable_rows BEFORE UPDATE OR DELETE ON schoolnet_private.school_bulletin_publication_pending_events FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_config_immutable();
CREATE TRIGGER r25_pending_events_immutable_truncate BEFORE TRUNCATE ON schoolnet_private.school_bulletin_publication_pending_events FOR EACH STATEMENT EXECUTE FUNCTION schoolnet_private.r25_config_immutable();

-- Reciprocal fence: serialize against r25_bind_case's case lock. Existing
-- R2 rows remain intact; updates/revocations of old mandates stay possible.
CREATE FUNCTION schoolnet_private.r25_legacy_insert_fence()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog SET lock_timeout='2s' AS $f$
BEGIN
 PERFORM 1 FROM schoolnet_private.school_bulletin_v2_cases WHERE id=NEW.case_id FOR UPDATE;
 IF NOT FOUND OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_bindings WHERE case_id=NEW.case_id)
 THEN RAISE EXCEPTION 'R25_LEGACY_BOUND_CASE' USING ERRCODE='PT409';END IF;
 RETURN NEW;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_legacy_insert_fence() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER r25_legacy_insert_fence BEFORE INSERT ON schoolnet_private.school_bulletin_v2_publication_mandates FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_legacy_insert_fence();
CREATE TRIGGER r25_legacy_insert_fence BEFORE INSERT ON schoolnet_private.school_bulletin_v2_publication_authorization_events FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_legacy_insert_fence();
CREATE TRIGGER r25_legacy_insert_fence BEFORE INSERT ON schoolnet_private.school_bulletin_v2_publication_requests FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_legacy_insert_fence();
CREATE TRIGGER r25_legacy_insert_fence BEFORE INSERT ON schoolnet_private.school_bulletin_v2_publication_events FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_legacy_insert_fence();
CREATE TRIGGER r25_legacy_insert_fence BEFORE INSERT ON schoolnet_private.school_bulletin_v2_publication_file_receipts FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_legacy_insert_fence();
CREATE TRIGGER r25_legacy_insert_fence BEFORE INSERT ON schoolnet_private.school_bulletin_v2_publication_receipt_uses FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_legacy_insert_fence();
CREATE TRIGGER r25_legacy_insert_fence BEFORE INSERT ON schoolnet_private.school_bulletin_v2_family_test_access FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_legacy_insert_fence();

-- Closed pre-publication chains no longer prevent configuration changes.
-- Any future publish/withdraw path must retain this invariant and must not
-- permit abandon after publication. C.2-A has no such publish transition.
CREATE OR REPLACE FUNCTION schoolnet_private.r25_config_binding_fence()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $f$
BEGIN
 PERFORM 1 FROM public.schoolnet_schools WHERE id=NEW.school_id FOR UPDATE;
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_bindings b
 WHERE b.school_id=NEW.school_id AND NOT EXISTS(
 SELECT 1 FROM schoolnet_private.school_bulletin_publication_pending_events e WHERE e.binding_id=b.id AND e.action='abandon'))
 THEN RAISE EXCEPTION 'R25_CONFIG_BOUND_CIRCUIT' USING ERRCODE='PT409';END IF;
 RETURN NEW;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_config_binding_fence() FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_open_publication_window(p_school uuid,p_binding uuid,p_days integer,p_reason text)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET lock_timeout='2s' AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; stamped timestamptz;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_config_scope(p_school,true,true);
 IF p_days IS NULL OR p_days NOT BETWEEN 1 AND 7 OR p_reason IS NULL OR char_length(btrim(p_reason)) NOT BETWEEN 5 AND 500
 THEN RAISE EXCEPTION 'R25_WINDOW_INVALID' USING ERRCODE='22023';END IF;
 SELECT * INTO b FROM schoolnet_private.school_bulletin_publication_bindings WHERE id=p_binding AND school_id=p_school;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_WINDOW_DENIED' USING ERRCODE='42501';END IF;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=b.case_id AND school_id=b.school_id FOR UPDATE;
 IF NOT FOUND OR c.state IS DISTINCT FROM 'approved' OR c.row_version IS DISTINCT FROM b.case_version OR c.document_revision IS DISTINCT FROM b.document_revision OR c.snapshot_id IS DISTINCT FROM b.snapshot_id OR c.requester_id IS DISTINCT FROM b.requester_id OR c.approver_id IS DISTINCT FROM b.approver_id THEN RAISE EXCEPTION 'R25_BINDING_STALE' USING ERRCODE='PT409';END IF;
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_pending_events WHERE binding_id=b.id AND action='abandon')
 OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_windows WHERE binding_id=b.id)
 THEN RAISE EXCEPTION 'R25_WINDOW_CLOSED_OR_EXISTS' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_binding_no_legacy(c.id);
 PERFORM schoolnet_private.r25_membership(b.school_id,b.approver_id,b.approver_membership_id,b.approver_assigned_at);
 PERFORM schoolnet_private.r25_membership(b.school_id,b.authorizer_id,b.authorizer_membership_id,b.authorizer_assigned_at);
 PERFORM schoolnet_private.r25_membership(b.school_id,b.publisher_id,b.publisher_membership_id,b.publisher_assigned_at);
 stamped:=clock_timestamp();
 INSERT INTO schoolnet_private.school_bulletin_publication_windows VALUES(b.id,auth.uid(),stamped,stamped+make_interval(days=>p_days),btrim(p_reason));
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN b.id;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_open_publication_window(uuid,uuid,integer,text) FROM PUBLIC,anon,authenticated,service_role;

-- Frozen evidence only. Final live pedagogical recomputation, trusted file
-- receipt, byte verification and publication event belong to C.2-B.
-- Reuse the existing pilot private-bucket fingerprint; no broadening scope.
CREATE FUNCTION schoolnet_private.r25_pending_evidence(p_binding uuid,p_sha text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; a schoolnet_private.school_bulletin_v2_pdf_artifacts%ROWTYPE; v schoolnet_private.school_bulletin_v2_pilot_visas%ROWTYPE;
BEGIN
 SELECT * INTO STRICT b FROM schoolnet_private.school_bulletin_publication_bindings WHERE id=p_binding;
 IF p_sha IS NULL OR p_sha !~ '^[0-9a-f]{64}$' THEN RAISE EXCEPTION 'R25_EVIDENCE_DENIED' USING ERRCODE='42501';END IF;
 SELECT f.* INTO STRICT a FROM schoolnet_private.school_bulletin_v2_pdf_artifacts f JOIN schoolnet_private.school_bulletin_v2_snapshots s ON s.id=b.snapshot_id AND s.school_id=b.school_id AND s.document_revision=b.document_revision
 WHERE f.school_id=b.school_id AND f.case_id=b.case_id AND f.snapshot_id=b.snapshot_id AND f.document_revision=b.document_revision AND f.prepared_case_version=b.case_version AND f.prepared_by=b.approver_id AND f.status='prepared' AND f.bucket_id='schoolnet-v2-pilot-private-pdf' AND f.pdf_sha256=p_sha AND f.bytes BETWEEN 500 AND 1048576 AND f.source_digest=s.source_digest AND s.source_digest=encode(sha256(convert_to(s.source_projection::text,'UTF8')),'hex') FOR SHARE OF f,s;
 SELECT * INTO STRICT v FROM schoolnet_private.school_bulletin_v2_pilot_visas x WHERE x.artifact_id=a.id AND x.actor_id=b.approver_id AND x.case_version=b.case_version AND x.pdf_sha256=a.pdf_sha256 FOR SHARE;
 PERFORM 1 FROM storage.objects o JOIN storage.buckets k ON k.id=o.bucket_id AND NOT k.public WHERE o.bucket_id=a.bucket_id AND o.name=a.object_path FOR SHARE OF o,k;
 IF NOT FOUND OR a.object_fingerprint IS NULL OR schoolnet_private.s4g6b_object_fingerprint(a.object_path,a.bytes) IS DISTINCT FROM a.object_fingerprint THEN RAISE EXCEPTION 'R25_EVIDENCE_DENIED' USING ERRCODE='42501';END IF;
 RETURN jsonb_build_object('artifactId',a.id,'visaId',v.id,'sha256',a.pdf_sha256,'sourceDigest',a.source_digest,'fingerprint',a.object_fingerprint,'bytes',a.bytes);
EXCEPTION WHEN no_data_found OR too_many_rows THEN RAISE EXCEPTION 'R25_EVIDENCE_DENIED' USING ERRCODE='42501';
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_pending_evidence(uuid,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_pending_transition(p_school uuid,p_case uuid,p_binding uuid,p_action text,p_previous uuid,p_key uuid,p_sha text,p_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; w schoolnet_private.school_bulletin_publication_windows%ROWTYPE;
 prior schoolnet_private.school_bulletin_publication_pending_events%ROWTYPE; replay schoolnet_private.school_bulletin_publication_pending_events%ROWTYPE;
 result schoolnet_private.school_bulletin_publication_pending_events%ROWTYPE; proof jsonb; why text:=nullif(btrim(p_reason),''); stamped timestamptz; deadline timestamptz; is_replay boolean:=false;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 IF p_key IS NULL OR p_action IS NULL OR p_action NOT IN ('authorize','request','cancel','abandon')
 OR (p_action IN ('authorize','request') AND (p_sha IS NULL OR p_sha !~ '^[0-9a-f]{64}$' OR why IS NOT NULL))
 OR (p_action IN ('cancel','abandon') AND (p_sha IS NOT NULL OR why IS NULL OR char_length(why) NOT BETWEEN 5 AND 500))
 THEN RAISE EXCEPTION 'R25_TRANSITION_INVALID' USING ERRCODE='22023';END IF;
 IF p_action='abandon' THEN
  -- Super Admin can close a stale/expired/revoked pending circuit. No publication exists in this kernel.
  PERFORM schoolnet_private.r25_config_scope(p_school,true,true);
 ELSE
  PERFORM schoolnet_private.r25_require_binding_actor(p_school,p_case,p_binding,p_action);
 END IF;
 SELECT * INTO b FROM schoolnet_private.school_bulletin_publication_bindings WHERE id=p_binding AND case_id=p_case AND school_id=p_school;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_BINDING_ACTOR' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM schoolnet_private.school_bulletin_v2_cases WHERE id=b.case_id AND school_id=b.school_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_BINDING_STALE' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_binding_no_legacy(b.case_id);
 SELECT * INTO prior FROM schoolnet_private.school_bulletin_publication_pending_events WHERE binding_id=b.id ORDER BY sequence_no DESC LIMIT 1;
 SELECT * INTO replay FROM schoolnet_private.school_bulletin_publication_pending_events WHERE binding_id=b.id AND operation_key=p_key;
 IF FOUND THEN
  IF replay.id IS DISTINCT FROM prior.id OR replay.actor_id IS DISTINCT FROM auth.uid() OR replay.action IS DISTINCT FROM p_action OR replay.previous_event_id IS DISTINCT FROM p_previous OR replay.pdf_sha256 IS DISTINCT FROM p_sha OR replay.reason IS DISTINCT FROM why
  THEN RAISE EXCEPTION 'R25_TRANSITION_REPLAY_CONFLICT' USING ERRCODE='PT409';END IF;
  result:=replay;is_replay:=true;
 ELSE
  IF prior.id IS DISTINCT FROM p_previous OR prior.action='abandon' THEN RAISE EXCEPTION 'R25_TRANSITION_CHANGED' USING ERRCODE='PT409';END IF;
  IF p_action='authorize' AND prior.id IS NOT NULL AND prior.action<>'cancel' OR p_action='request' AND prior.action IS DISTINCT FROM 'authorize' OR p_action='cancel' AND (prior.action IS NULL OR prior.action NOT IN ('authorize','request')) THEN RAISE EXCEPTION 'R25_TRANSITION_ORDER' USING ERRCODE='PT409';END IF;
 END IF;
 IF p_action<>'abandon' THEN
  SELECT * INTO w FROM schoolnet_private.school_bulletin_publication_windows WHERE binding_id=b.id AND valid_from<=clock_timestamp() AND valid_until>clock_timestamp();
  IF NOT FOUND THEN RAISE EXCEPTION 'R25_WINDOW_REQUIRED' USING ERRCODE='42501';END IF;
 END IF;
 IF p_action IN ('authorize','request') THEN
  proof:=schoolnet_private.r25_pending_evidence(b.id,p_sha);
  IF NOT is_replay AND p_action='request' AND (prior.expires_at<=clock_timestamp() OR prior.pdf_sha256 IS DISTINCT FROM p_sha OR prior.artifact_id::text IS DISTINCT FROM proof->>'artifactId' OR prior.visa_id::text IS DISTINCT FROM proof->>'visaId' OR prior.source_digest IS DISTINCT FROM proof->>'sourceDigest' OR prior.object_fingerprint IS DISTINCT FROM proof->>'fingerprint' OR prior.bytes IS DISTINCT FROM (proof->>'bytes')::integer) THEN RAISE EXCEPTION 'R25_EVIDENCE_CHANGED' USING ERRCODE='PT409';END IF;
  IF is_replay AND (result.expires_at<=clock_timestamp() OR result.artifact_id::text IS DISTINCT FROM proof->>'artifactId' OR result.visa_id::text IS DISTINCT FROM proof->>'visaId' OR result.source_digest IS DISTINCT FROM proof->>'sourceDigest' OR result.object_fingerprint IS DISTINCT FROM proof->>'fingerprint' OR result.bytes IS DISTINCT FROM (proof->>'bytes')::integer) THEN RAISE EXCEPTION 'R25_EVIDENCE_CHANGED' USING ERRCODE='PT409';END IF;
 END IF;
 IF NOT is_replay THEN
  stamped:=clock_timestamp();
  IF p_action='authorize' THEN deadline:=w.valid_until;
  ELSIF p_action='request' THEN deadline:=least(w.valid_until,prior.expires_at,stamped+interval '24 hours');END IF;
  IF deadline IS NOT NULL AND deadline<=stamped THEN RAISE EXCEPTION 'R25_WINDOW_REQUIRED' USING ERRCODE='42501';END IF;
  INSERT INTO schoolnet_private.school_bulletin_publication_pending_events(binding_id,sequence_no,previous_event_id,operation_key,actor_id,action,reason,artifact_id,visa_id,pdf_sha256,source_digest,object_fingerprint,bytes,created_at,expires_at)
  VALUES(b.id,coalesce(prior.sequence_no,0)+1,prior.id,p_key,auth.uid(),p_action,why,(proof->>'artifactId')::uuid,(proof->>'visaId')::uuid,proof->>'sha256',proof->>'sourceDigest',proof->>'fingerprint',(proof->>'bytes')::integer,stamped,deadline) RETURNING * INTO result;
 END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 IF p_action<>'abandon' AND w.valid_until<=clock_timestamp() THEN RAISE EXCEPTION 'R25_WINDOW_REQUIRED' USING ERRCODE='42501';END IF;
 RETURN jsonb_build_object('eventId',result.id,'bindingId',b.id,'sequence',result.sequence_no,'action',result.action,'expiresAt',result.expires_at,'replayed',is_replay,'publicationEnabled',false);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_pending_transition(uuid,uuid,uuid,text,uuid,uuid,text,text) FROM PUBLIC,anon,authenticated,service_role;
COMMIT;
