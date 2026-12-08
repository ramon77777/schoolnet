-- S4-G.6-C3A CANDIDATE ONLY. Canonical append-only specimen publication ledger.
-- No API, grants, family reader or Storage policy; never install as a standalone release.
-- Existing pedagogical case state remains approved; the separate ledger is the
-- sole publication state for this hosted pilot, not the older disposable lab.
BEGIN;

CREATE TABLE schoolnet_private.school_bulletin_v2_publication_events (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 school_id uuid NOT NULL CHECK(school_id='815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid),
 case_id uuid NOT NULL,
 authorization_event_id uuid NOT NULL,
 request_id uuid NOT NULL,
 actor_id uuid NOT NULL REFERENCES public.profiles(id),
 withdraw_mandate_id uuid,
 action text NOT NULL CHECK(action IN ('published_specimen','withdrawn_specimen')),
 sequence_no integer NOT NULL CHECK(sequence_no>0),
 previous_event_id uuid,
 idempotency_key uuid NOT NULL,
 case_version integer NOT NULL CHECK(case_version BETWEEN 1 AND 200),
 document_revision integer NOT NULL CHECK(document_revision BETWEEN 2 AND 50),
 artifact_id uuid NOT NULL REFERENCES schoolnet_private.school_bulletin_v2_pdf_artifacts(id),
 visa_id uuid NOT NULL REFERENCES schoolnet_private.school_bulletin_v2_pilot_visas(id),
 snapshot_id uuid NOT NULL,
 pdf_sha256 text NOT NULL CHECK(pdf_sha256 ~ '^[0-9a-f]{64}$'),
 bytes integer NOT NULL CHECK(bytes BETWEEN 500 AND 1048576),
 source_digest text NOT NULL CHECK(source_digest ~ '^[0-9a-f]{64}$'),
 object_fingerprint text NOT NULL CHECK(object_fingerprint ~ '^[0-9a-f]{64}$'),
 reason text,
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK((sequence_no=1 AND previous_event_id IS NULL) OR (sequence_no>1 AND previous_event_id IS NOT NULL)),
 CHECK((action='published_specimen' AND actor_id='616cd60a-5d06-4451-8e85-9fcc583f2774'::uuid AND withdraw_mandate_id IS NULL AND reason IS NULL)
 OR (action='withdrawn_specimen' AND withdraw_mandate_id IS NOT NULL AND previous_event_id IS NOT NULL AND reason IS NOT NULL AND length(btrim(reason)) BETWEEN 5 AND 2000)),
 FOREIGN KEY(school_id,case_id) REFERENCES schoolnet_private.school_bulletin_v2_cases(school_id,id),
 FOREIGN KEY(school_id,snapshot_id) REFERENCES schoolnet_private.school_bulletin_v2_snapshots(school_id,id),
 FOREIGN KEY(case_id,authorization_event_id) REFERENCES schoolnet_private.school_bulletin_v2_publication_authorization_events(case_id,id),
 FOREIGN KEY(case_id,authorization_event_id,request_id) REFERENCES schoolnet_private.school_bulletin_v2_publication_requests(case_id,authorization_event_id,id),
 FOREIGN KEY(withdraw_mandate_id,school_id,case_id,actor_id) REFERENCES schoolnet_private.school_bulletin_v2_publication_mandates(id,school_id,case_id,user_id),
 UNIQUE(case_id,id), UNIQUE(case_id,sequence_no), UNIQUE(case_id,idempotency_key),
 FOREIGN KEY(case_id,previous_event_id) REFERENCES schoolnet_private.school_bulletin_v2_publication_events(case_id,id)
);
CREATE UNIQUE INDEX s4g6c_publish_request_once ON schoolnet_private.school_bulletin_v2_publication_events(request_id) WHERE action='published_specimen';
CREATE UNIQUE INDEX s4g6c_publish_artifact_once ON schoolnet_private.school_bulletin_v2_publication_events(artifact_id) WHERE action='published_specimen';
ALTER TABLE schoolnet_private.school_bulletin_v2_publication_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE schoolnet_private.school_bulletin_v2_publication_events FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER s4g6c_publication_history BEFORE UPDATE OR DELETE ON schoolnet_private.school_bulletin_v2_publication_events
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4d3k_immutable();

-- Internal binary verifier. Exact byte count + cryptographic digest are checked
-- against the existing visa-linked artifact, not caller-supplied digest alone.
-- Header is a sanity check, not a PDF parser or a signature validation.
CREATE FUNCTION schoolnet_private.s4g6c_verify_pdf_bytes(p_content bytea,p_bytes integer,p_sha text)
RETURNS boolean LANGUAGE sql IMMUTABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT CASE WHEN p_content IS NULL OR p_bytes IS NULL OR p_bytes NOT BETWEEN 500 AND 1048576
 OR p_sha IS NULL OR p_sha !~ '^[0-9a-f]{64}$' OR octet_length(p_content) IS DISTINCT FROM p_bytes THEN false
 ELSE substring(p_content FROM 1 FOR 5)=decode('255044462d','hex') AND encode(sha256(p_content),'hex')=p_sha END;
$f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g6c_verify_pdf_bytes(bytea,integer,text) FROM PUBLIC,anon,authenticated,service_role;

-- Final check and recording are atomic. Future server transport MUST fetch the
-- exact private Storage object and pass its bytes using the real approver's
-- verified session. This unexposed candidate alone cannot distribute a file.
CREATE FUNCTION schoolnet_private.s4g6c_publish_specimen(p_case uuid,p_version integer,p_request uuid,p_sha text,p_previous uuid,p_key uuid,p_content bytea)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE proof jsonb; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE;
 e schoolnet_private.school_bulletin_v2_publication_authorization_events%ROWTYPE;
 last_event schoolnet_private.school_bulletin_v2_publication_events%ROWTYPE;
 prior schoolnet_private.school_bulletin_v2_publication_events%ROWTYPE;
 recorded schoolnet_private.school_bulletin_v2_publication_events%ROWTYPE;
 actor uuid:=auth.uid(); replay boolean:=false;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'S4G6C_ISOLATION' USING ERRCODE='PT409';END IF;
 IF p_key IS NULL OR p_content IS NULL OR octet_length(p_content) NOT BETWEEN 500 AND 1048576 THEN RAISE EXCEPTION 'S4G6C_FILE_REQUIRED' USING ERRCODE='22023';END IF;
 -- Acquires all source and authorization locks, including case and Storage
 -- metadata. No client-side preflight result is accepted.
 proof:=schoolnet_private.s4g6c_final_publication_check(p_case,p_version,p_request,p_sha);
 IF proof->'liveInformationMatches' IS DISTINCT FROM 'true'::jsonb OR proof->'byteVerificationRequired' IS DISTINCT FROM 'true'::jsonb
 OR NOT schoolnet_private.s4g6c_verify_pdf_bytes(p_content,(proof->>'bytes')::integer,proof->>'sha256')
 THEN RAISE EXCEPTION 'S4G6C_FILE_MISMATCH' USING ERRCODE='PT409';END IF;
 SELECT * INTO STRICT c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case;
 SELECT * INTO STRICT e FROM schoolnet_private.school_bulletin_v2_publication_authorization_events WHERE id=(proof->>'authorizationEventId')::uuid AND case_id=p_case;
 IF proof->>'caseId' IS DISTINCT FROM p_case::text OR proof->>'requestId' IS DISTINCT FROM p_request::text
 OR e.case_version IS DISTINCT FROM p_version OR e.pdf_sha256 IS DISTINCT FROM p_sha
 OR proof->>'artifactId' IS DISTINCT FROM e.artifact_id::text OR proof->>'visaId' IS DISTINCT FROM e.visa_id::text
 THEN RAISE EXCEPTION 'S4G6C_PROOF_MISMATCH' USING ERRCODE='PT409';END IF;
 SELECT * INTO last_event FROM schoolnet_private.school_bulletin_v2_publication_events WHERE case_id=p_case ORDER BY sequence_no DESC LIMIT 1;
 SELECT * INTO prior FROM schoolnet_private.school_bulletin_v2_publication_events WHERE case_id=p_case AND idempotency_key=p_key;
 IF FOUND THEN
  IF prior.id IS DISTINCT FROM last_event.id OR prior.action IS DISTINCT FROM 'published_specimen'
  OR prior.actor_id IS DISTINCT FROM actor OR prior.request_id IS DISTINCT FROM p_request
  OR prior.previous_event_id IS DISTINCT FROM p_previous OR prior.case_version IS DISTINCT FROM p_version
  OR prior.artifact_id IS DISTINCT FROM e.artifact_id OR prior.pdf_sha256 IS DISTINCT FROM p_sha
  THEN RAISE EXCEPTION 'S4G6C_REPLAY_CONFLICT' USING ERRCODE='PT409';END IF;
  recorded:=prior;replay:=true;
 ELSE
  IF last_event.id IS DISTINCT FROM p_previous OR (last_event.id IS NOT NULL AND last_event.action IS DISTINCT FROM 'withdrawn_specimen')
  OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_publication_events x WHERE x.action='published_specimen' AND (x.request_id=p_request OR x.artifact_id=e.artifact_id))
  THEN RAISE EXCEPTION 'S4G6C_PUBLICATION_CHANGED' USING ERRCODE='PT409';END IF;
  INSERT INTO schoolnet_private.school_bulletin_v2_publication_events
   (school_id,case_id,authorization_event_id,request_id,actor_id,action,sequence_no,previous_event_id,idempotency_key,case_version,document_revision,artifact_id,visa_id,snapshot_id,pdf_sha256,bytes,source_digest,object_fingerprint)
  VALUES(c.school_id,c.id,e.id,p_request,actor,'published_specimen',coalesce(last_event.sequence_no,0)+1,last_event.id,p_key,p_version,e.document_revision,e.artifact_id,e.visa_id,e.snapshot_id,e.pdf_sha256,e.bytes,e.source_digest,e.object_fingerprint)
  RETURNING * INTO recorded;
 END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 -- Recheck temporal expiry just before return, with original locks held.
 IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_publication_requests r WHERE r.id=p_request
  AND r.expires_at>clock_timestamp()
  AND schoolnet_private.s4g6c_mandate_effective(r.publisher_mandate_id,p_case,r.publisher_id,'execute_publication'))
 OR NOT schoolnet_private.s4g6c_mandate_effective(e.mandate_id,p_case,e.actor_id,'authorize_publication')
 THEN RAISE EXCEPTION 'S4G6C_MANDATE_EXPIRED' USING ERRCODE='42501';END IF;
 RETURN jsonb_build_object('eventId',recorded.id,'caseId',c.id,'revision',recorded.document_revision,'status',recorded.action,'replayed',replay,'familyAccessEnabled',false);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g6c_publish_specimen(uuid,integer,uuid,text,uuid,uuid,bytea) FROM PUBLIC,anon,authenticated,service_role;

-- Withdrawal is deliberately independent of grades, live source, authorizer,
-- former publisher and the object being present. It cannot reactivate a file.
CREATE FUNCTION schoolnet_private.s4g6c_withdraw_specimen(p_case uuid,p_expected uuid,p_key uuid,p_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE;
 last_event schoolnet_private.school_bulletin_v2_publication_events%ROWTYPE;
 prior schoolnet_private.school_bulletin_v2_publication_events%ROWTYPE;
 recorded schoolnet_private.school_bulletin_v2_publication_events%ROWTYPE;
 actor uuid:=auth.uid(); mandate uuid; why text:=NULLIF(btrim(p_reason),''); replay boolean:=false;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'S4G6C_ISOLATION' USING ERRCODE='PT409';END IF;
 IF p_case IS NULL OR p_expected IS NULL OR p_key IS NULL OR why IS NULL OR length(why) NOT BETWEEN 5 AND 2000 THEN RAISE EXCEPTION 'S4G6C_WITHDRAW_REASON_REQUIRED' USING ERRCODE='22023';END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 PERFORM schoolnet_private.s4g6c_publication_mandate(p_case,'withdraw');
 SELECT * INTO STRICT c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case;
 PERFORM 1 FROM public.classes WHERE id=c.class_id FOR UPDATE;
 SELECT * INTO STRICT c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case FOR UPDATE;
 PERFORM schoolnet_private.s4g6b25_session(true);
 BEGIN
  LOCK TABLE public.profiles,public.schoolnet_school_memberships,public.schoolnet_schools IN SHARE MODE NOWAIT;
  LOCK TABLE schoolnet_private.school_bulletin_v2_publication_mandates IN SHARE MODE NOWAIT;
 EXCEPTION WHEN lock_not_available THEN RAISE EXCEPTION 'S4G6C_MANDATE_BUSY' USING ERRCODE='PT409';END;
 mandate:=schoolnet_private.s4g6c_publication_mandate(p_case,'withdraw');
 IF NOT schoolnet_private.s4g6c_mandate_effective(mandate,p_case,actor,'withdraw') THEN RAISE EXCEPTION 'S4G6C_MANDATE_DENIED' USING ERRCODE='42501';END IF;
 SELECT * INTO last_event FROM schoolnet_private.school_bulletin_v2_publication_events WHERE case_id=p_case ORDER BY sequence_no DESC LIMIT 1;
 SELECT * INTO prior FROM schoolnet_private.school_bulletin_v2_publication_events WHERE case_id=p_case AND idempotency_key=p_key;
 IF FOUND THEN
  IF prior.id IS DISTINCT FROM last_event.id OR prior.action IS DISTINCT FROM 'withdrawn_specimen' OR prior.actor_id IS DISTINCT FROM actor
  OR prior.withdraw_mandate_id IS DISTINCT FROM mandate OR prior.previous_event_id IS DISTINCT FROM p_expected OR prior.reason IS DISTINCT FROM why
  THEN RAISE EXCEPTION 'S4G6C_REPLAY_CONFLICT' USING ERRCODE='PT409';END IF;
  recorded:=prior;replay:=true;
 ELSE
  IF last_event.id IS DISTINCT FROM p_expected OR last_event.action IS DISTINCT FROM 'published_specimen'
  THEN RAISE EXCEPTION 'S4G6C_PUBLICATION_CHANGED' USING ERRCODE='PT409';END IF;
  INSERT INTO schoolnet_private.school_bulletin_v2_publication_events
   (school_id,case_id,authorization_event_id,request_id,actor_id,withdraw_mandate_id,action,sequence_no,previous_event_id,idempotency_key,case_version,document_revision,artifact_id,visa_id,snapshot_id,pdf_sha256,bytes,source_digest,object_fingerprint,reason)
  VALUES(last_event.school_id,c.id,last_event.authorization_event_id,last_event.request_id,actor,mandate,'withdrawn_specimen',last_event.sequence_no+1,last_event.id,p_key,last_event.case_version,last_event.document_revision,last_event.artifact_id,last_event.visa_id,last_event.snapshot_id,last_event.pdf_sha256,last_event.bytes,last_event.source_digest,last_event.object_fingerprint,why)
  RETURNING * INTO recorded;
 END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 IF NOT schoolnet_private.s4g6c_mandate_effective(mandate,p_case,actor,'withdraw') THEN RAISE EXCEPTION 'S4G6C_MANDATE_DENIED' USING ERRCODE='42501';END IF;
 RETURN jsonb_build_object('eventId',recorded.id,'caseId',c.id,'revision',recorded.document_revision,'status',recorded.action,'replayed',replay,'familyAccessEnabled',false);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g6c_withdraw_specimen(uuid,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;

COMMIT;
