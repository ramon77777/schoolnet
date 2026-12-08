-- S4-G.6-C2B CANDIDATE ONLY: explicit publication request and final live check.
-- No publication, family access, account creation, API grants or existing-function changes.
BEGIN;

CREATE TABLE schoolnet_private.school_bulletin_v2_publication_requests(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 school_id uuid NOT NULL,
 case_id uuid NOT NULL,
 authorization_event_id uuid NOT NULL,
 publisher_id uuid NOT NULL,
 publisher_mandate_id uuid NOT NULL,
 case_version integer NOT NULL CHECK(case_version BETWEEN 1 AND 200),
 pdf_sha256 text NOT NULL CHECK(pdf_sha256 ~ '^[0-9a-f]{64}$'),
 sequence_no integer NOT NULL CHECK(sequence_no>0),
 previous_request_id uuid,
 idempotency_key uuid NOT NULL,
 created_at timestamptz NOT NULL,
 expires_at timestamptz NOT NULL,
 CHECK(school_id='815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid),
 CHECK(publisher_id NOT IN ('d93e36b4-c161-4855-a825-8978ecd7b744'::uuid,'616cd60a-5d06-4451-8e85-9fcc583f2774'::uuid,'3610b265-040c-48b8-8a52-15da7d2185be'::uuid)),
 CHECK(expires_at>created_at AND expires_at<=created_at+interval '24 hours'),
 CHECK((sequence_no=1 AND previous_request_id IS NULL) OR (sequence_no>1 AND previous_request_id IS NOT NULL)),
 FOREIGN KEY(school_id,case_id) REFERENCES schoolnet_private.school_bulletin_v2_cases(school_id,id),
 FOREIGN KEY(case_id,authorization_event_id) REFERENCES schoolnet_private.school_bulletin_v2_publication_authorization_events(case_id,id),
 FOREIGN KEY(publisher_mandate_id,school_id,case_id,publisher_id) REFERENCES schoolnet_private.school_bulletin_v2_publication_mandates(id,school_id,case_id,user_id),
 UNIQUE(case_id,authorization_event_id,id),
 UNIQUE(case_id,authorization_event_id,sequence_no),
 UNIQUE(case_id,idempotency_key),
 FOREIGN KEY(case_id,authorization_event_id,previous_request_id) REFERENCES schoolnet_private.school_bulletin_v2_publication_requests(case_id,authorization_event_id,id)
);
ALTER TABLE schoolnet_private.school_bulletin_v2_publication_requests ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE schoolnet_private.school_bulletin_v2_publication_requests FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER s4g6c_request_history BEFORE UPDATE OR DELETE ON schoolnet_private.school_bulletin_v2_publication_requests
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4d3k_immutable();

-- Evaluate an existing business mandate, not another person's session.
-- No impersonation, JWT writes, role changes or privileged API exposure.
CREATE FUNCTION schoolnet_private.s4g6c_mandate_effective(p_id uuid,p_case uuid,p_actor uuid,p_cap text)
RETURNS boolean LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT auth.uid() IS NOT NULL AND p_cap IN ('authorize_publication','execute_publication','withdraw')
 AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_publication_mandates g
 JOIN schoolnet_private.school_bulletin_v2_cases c ON c.id=g.case_id AND c.school_id=g.school_id
 JOIN public.schoolnet_schools sc ON sc.id=g.school_id AND sc.status='active'
 JOIN public.profiles p ON p.id=g.user_id AND p.role::text='school_admin'
 JOIN public.schoolnet_school_memberships m ON m.id=g.membership_id AND m.school_id=g.school_id AND m.user_id=g.user_id
  AND m.assigned_at=g.membership_assigned_at AND m.member_role='school_admin' AND m.status='active' AND m.revoked_at IS NULL
 JOIN auth.users u ON u.id=g.user_id AND u.deleted_at IS NULL AND (u.banned_until IS NULL OR u.banned_until<clock_timestamp())
 WHERE g.id=p_id AND g.case_id=p_case AND g.user_id=p_actor AND g.capability=p_cap
 AND g.revoked_at IS NULL AND g.valid_from<=clock_timestamp() AND g.valid_until>clock_timestamp()
 AND c.school_id='815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid AND c.school_year_id='9583e1c8-528e-42f8-ac43-197da5a988d0'::uuid
 AND c.class_id='87c9efab-0a3d-4926-b713-cea0e35c0e32'::uuid AND c.period_id='1908827c-7349-442c-9ff8-8ff33835636e'::uuid
 AND c.student_id='3610b265-040c-48b8-8a52-15da7d2185be'::uuid
 AND p_actor IS DISTINCT FROM c.requester_id AND p_actor IS DISTINCT FROM c.approver_id);
$f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g6c_mandate_effective(uuid,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;

-- Reused inside a locked transaction, after caller/session and role checks.
-- Check frozen evidence and storage metadata without reading other students.
CREATE FUNCTION schoolnet_private.s4g6c_current_authorization(p_case uuid,p_version integer,p_event uuid,p_sha text)
RETURNS schoolnet_private.school_bulletin_v2_publication_authorization_events
LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE;
 e schoolnet_private.school_bulletin_v2_publication_authorization_events%ROWTYPE;
 a schoolnet_private.school_bulletin_v2_pdf_artifacts%ROWTYPE;
BEGIN
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case;
 IF NOT FOUND OR c.state<>'approved' OR c.row_version IS DISTINCT FROM p_version
 OR c.document_revision<2 OR c.requester_id IS NULL OR c.approver_id IS NULL OR c.requester_id=c.approver_id
 THEN RAISE EXCEPTION 'S4G6C_VERSION_OR_STATE' USING ERRCODE='PT409';END IF;
 SELECT * INTO e FROM schoolnet_private.school_bulletin_v2_publication_authorization_events WHERE case_id=p_case ORDER BY sequence_no DESC LIMIT 1;
 IF NOT FOUND OR e.id IS DISTINCT FROM p_event OR e.action<>'authorized_pending_checks'
 OR e.case_version IS DISTINCT FROM c.row_version OR e.document_revision IS DISTINCT FROM c.document_revision
 OR e.snapshot_id IS DISTINCT FROM c.snapshot_id OR e.pdf_sha256 IS DISTINCT FROM p_sha OR e.school_id IS DISTINCT FROM c.school_id
 THEN RAISE EXCEPTION 'S4G6C_AUTHORIZATION_CHANGED' USING ERRCODE='PT409';END IF;
 PERFORM 1 FROM auth.users WHERE id=e.actor_id FOR SHARE;
 IF NOT schoolnet_private.s4g6c_mandate_effective(e.mandate_id,c.id,e.actor_id,'authorize_publication')
 OR NOT schoolnet_private.s4g4_student_current(c.school_id,c.class_id,c.school_year_id,c.student_id)
 OR NOT schoolnet_private.s4g4b_has_grant(c.school_id,c.requester_id,'submit')
 OR NOT schoolnet_private.s4g4b_has_grant(c.school_id,c.approver_id,'decide')
 THEN RAISE EXCEPTION 'S4G6C_AUTHORIZATION_REVOKED' USING ERRCODE='42501';END IF;
 IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_snapshots s
 JOIN schoolnet_private.school_bulletin_v2_policy_versions p ON p.id=s.policy_id AND p.school_id=s.school_id
 WHERE s.id=c.snapshot_id AND s.school_id=c.school_id AND s.school_year_id=c.school_year_id AND s.class_id=c.class_id AND s.period_id=c.period_id AND s.student_id=c.student_id
 AND s.document_revision=c.document_revision AND s.source_digest=e.source_digest AND s.source_digest=encode(sha256(convert_to(s.source_projection::text,'UTF8')),'hex')
 AND s.source_projection->'professional'->>'format'='SCHOOLNET_PROFESSIONAL_A4_V1' AND s.source_projection->'professional'->'pilotOnly'='true'::jsonb
 AND p.school_year_id=c.school_year_id AND p.class_id=c.class_id AND p.period_id=c.period_id AND p.status='approved'
 AND p.required_fields='["subject_appreciations","general_appreciation"]'::jsonb)
 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events x WHERE x.case_id=c.id AND x.school_id=c.school_id AND x.actor_id=c.approver_id AND x.action='approval_granted' AND x.to_version=c.row_version)
 THEN RAISE EXCEPTION 'S4G6C_SNAPSHOT_REQUIRED' USING ERRCODE='42501';END IF;
 SELECT * INTO a FROM schoolnet_private.school_bulletin_v2_pdf_artifacts WHERE id=e.artifact_id
 AND school_id=c.school_id AND case_id=c.id AND snapshot_id=c.snapshot_id AND document_revision=c.document_revision
 AND prepared_case_version=c.row_version AND prepared_by=c.approver_id AND status='prepared'
 AND pdf_sha256=e.pdf_sha256 AND source_digest=e.source_digest AND object_fingerprint=e.object_fingerprint AND bytes=e.bytes;
 IF NOT FOUND OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_pilot_visas v
 WHERE v.id=e.visa_id AND v.artifact_id=a.id AND v.actor_id=c.approver_id AND v.case_version=c.row_version AND v.pdf_sha256=a.pdf_sha256)
 THEN RAISE EXCEPTION 'S4G6C_PDF_OR_VISA_REQUIRED' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM storage.objects o JOIN storage.buckets b ON b.id=o.bucket_id WHERE o.bucket_id=a.bucket_id AND o.name=a.object_path FOR SHARE OF o,b;
 IF NOT FOUND OR schoolnet_private.s4g6b_object_fingerprint(a.object_path,a.bytes) IS DISTINCT FROM a.object_fingerprint
 THEN RAISE EXCEPTION 'S4G6C_PRIVATE_FILE_REQUIRED' USING ERRCODE='42501';END IF;
 RETURN e;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g6c_current_authorization(uuid,integer,uuid,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.s4g6c_request_publication(p_case uuid,p_version integer,p_event uuid,p_sha text,p_previous uuid,p_key uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE;
 e schoolnet_private.school_bulletin_v2_publication_authorization_events%ROWTYPE;
 last_req schoolnet_private.school_bulletin_v2_publication_requests%ROWTYPE;
 previous_req schoolnet_private.school_bulletin_v2_publication_requests%ROWTYPE;
 result schoolnet_private.school_bulletin_v2_publication_requests%ROWTYPE;
 actor uuid:=auth.uid(); mandate uuid; stamped timestamptz; deadline timestamptz; replay boolean:=false;
BEGIN
 IF actor IS NULL OR p_case IS NULL OR p_version IS NULL OR p_version NOT BETWEEN 1 AND 200 OR p_event IS NULL OR p_key IS NULL OR p_sha IS NULL OR p_sha !~ '^[0-9a-f]{64}$'
 THEN RAISE EXCEPTION 'S4G6C_REQUEST_DENIED' USING ERRCODE='22023';END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 PERFORM schoolnet_private.s4g6c_publication_mandate(p_case,'execute_publication');
 SELECT * INTO STRICT c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case;
 PERFORM 1 FROM public.classes WHERE id=c.class_id FOR UPDATE;
 SELECT * INTO STRICT c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case FOR UPDATE;
 PERFORM schoolnet_private.s4g6b25_session(true);
 PERFORM schoolnet_private.s4g6b25_lock_sources();
 BEGIN
  LOCK TABLE schoolnet_private.school_bulletin_v2_publication_mandates IN SHARE MODE NOWAIT;
 EXCEPTION WHEN lock_not_available THEN RAISE EXCEPTION 'S4G6C_MANDATE_BUSY' USING ERRCODE='PT409';END;
 mandate:=schoolnet_private.s4g6c_publication_mandate(p_case,'execute_publication');
 IF NOT schoolnet_private.s4g6c_mandate_effective(mandate,p_case,actor,'execute_publication') THEN RAISE EXCEPTION 'S4G6C_MANDATE_DENIED' USING ERRCODE='42501';END IF;
 e:=schoolnet_private.s4g6c_current_authorization(p_case,p_version,p_event,p_sha);
 IF actor=e.actor_id THEN RAISE EXCEPTION 'S4G6C_SEPARATION_REQUIRED' USING ERRCODE='42501';END IF;
 SELECT * INTO last_req FROM schoolnet_private.school_bulletin_v2_publication_requests WHERE case_id=p_case AND authorization_event_id=e.id ORDER BY sequence_no DESC LIMIT 1;
 SELECT * INTO previous_req FROM schoolnet_private.school_bulletin_v2_publication_requests WHERE case_id=p_case AND idempotency_key=p_key;
 IF FOUND THEN
  IF previous_req.id IS DISTINCT FROM last_req.id OR previous_req.authorization_event_id IS DISTINCT FROM e.id OR previous_req.publisher_id IS DISTINCT FROM actor
  OR previous_req.publisher_mandate_id IS DISTINCT FROM mandate OR previous_req.case_version IS DISTINCT FROM p_version OR previous_req.pdf_sha256 IS DISTINCT FROM p_sha
  OR previous_req.previous_request_id IS DISTINCT FROM p_previous OR previous_req.expires_at<=clock_timestamp()
  THEN RAISE EXCEPTION 'S4G6C_REPLAY_CONFLICT' USING ERRCODE='PT409';END IF;
  result:=previous_req;replay:=true;
 ELSE
  IF last_req.id IS DISTINCT FROM p_previous OR (last_req.id IS NOT NULL AND last_req.expires_at>clock_timestamp()
   AND schoolnet_private.s4g6c_mandate_effective(last_req.publisher_mandate_id,p_case,last_req.publisher_id,'execute_publication'))
  THEN RAISE EXCEPTION 'S4G6C_REQUEST_CHANGED' USING ERRCODE='PT409';END IF;
  stamped:=clock_timestamp();
  SELECT least(stamped+interval '24 hours',a.valid_until,b.valid_until) INTO STRICT deadline
  FROM schoolnet_private.school_bulletin_v2_publication_mandates a CROSS JOIN schoolnet_private.school_bulletin_v2_publication_mandates b
  WHERE a.id=mandate AND b.id=e.mandate_id;
  IF deadline<=stamped THEN RAISE EXCEPTION 'S4G6C_MANDATE_EXPIRED' USING ERRCODE='42501';END IF;
  INSERT INTO schoolnet_private.school_bulletin_v2_publication_requests(school_id,case_id,authorization_event_id,publisher_id,publisher_mandate_id,case_version,pdf_sha256,sequence_no,previous_request_id,idempotency_key,created_at,expires_at)
  VALUES(c.school_id,c.id,e.id,actor,mandate,p_version,p_sha,coalesce(last_req.sequence_no,0)+1,last_req.id,p_key,stamped,deadline) RETURNING * INTO result;
 END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 IF result.expires_at<=clock_timestamp() OR NOT schoolnet_private.s4g6c_mandate_effective(mandate,p_case,actor,'execute_publication')
 OR NOT schoolnet_private.s4g6c_mandate_effective(e.mandate_id,p_case,e.actor_id,'authorize_publication')
 THEN RAISE EXCEPTION 'S4G6C_MANDATE_EXPIRED' USING ERRCODE='42501';END IF;
 RETURN jsonb_build_object('requestId',result.id,'caseId',c.id,'authorizationEventId',e.id,'version',p_version,'revision',c.document_revision,'expiresAt',result.expires_at,
 'status','requested_pending_final_check','replayed',replay,'publicationEnabled',false);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g6c_request_publication(uuid,integer,uuid,text,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- The original approver uses their own genuine session and existing source
-- authorization. Publisher and authorizer never call the approver-only kernel.
-- This result is NOT a release token or persistent receipt: the future final
-- transition must call it IN THE SAME locked transaction as its write.
CREATE FUNCTION schoolnet_private.s4g6c_final_publication_check(p_case uuid,p_version integer,p_request uuid,p_sha text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE;
 r schoolnet_private.school_bulletin_v2_publication_requests%ROWTYPE;
 e schoolnet_private.school_bulletin_v2_publication_authorization_events%ROWTYPE;
 src jsonb; actor uuid:=auth.uid();
BEGIN
 IF actor IS DISTINCT FROM '616cd60a-5d06-4451-8e85-9fcc583f2774'::uuid OR p_case IS NULL OR p_version IS NULL OR p_version NOT BETWEEN 1 AND 200
 OR p_request IS NULL OR p_sha IS NULL OR p_sha !~ '^[0-9a-f]{64}$'
 THEN RAISE EXCEPTION 'S4G6C_FINAL_CHECK_DENIED' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case AND approver_id=actor;
 IF NOT FOUND THEN RAISE EXCEPTION 'S4G6C_FINAL_CHECK_DENIED' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.s4g6a_scope(c.school_id,c.period_id,c.class_id,c.student_id);
 PERFORM 1 FROM public.classes WHERE id=c.class_id FOR UPDATE;
 SELECT * INTO STRICT c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case FOR UPDATE;
 PERFORM schoolnet_private.s4g6b25_session(true);
 PERFORM schoolnet_private.s4g6b25_lock_sources();
 BEGIN
  LOCK TABLE schoolnet_private.school_bulletin_v2_publication_mandates IN SHARE MODE NOWAIT;
 EXCEPTION WHEN lock_not_available THEN RAISE EXCEPTION 'S4G6C_MANDATE_BUSY' USING ERRCODE='PT409';END;
 SELECT * INTO r FROM schoolnet_private.school_bulletin_v2_publication_requests WHERE case_id=p_case AND id=p_request;
 IF NOT FOUND OR r.case_version IS DISTINCT FROM p_version OR r.pdf_sha256 IS DISTINCT FROM p_sha OR r.expires_at<=clock_timestamp()
 OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_publication_requests x WHERE x.case_id=p_case AND x.authorization_event_id=r.authorization_event_id AND x.sequence_no>r.sequence_no)
 THEN RAISE EXCEPTION 'S4G6C_REQUEST_CHANGED' USING ERRCODE='PT409';END IF;
 e:=schoolnet_private.s4g6c_current_authorization(p_case,p_version,r.authorization_event_id,p_sha);
 PERFORM 1 FROM auth.users WHERE id=r.publisher_id FOR SHARE;
 IF r.publisher_id=e.actor_id OR r.publisher_id=actor OR e.actor_id=actor
 OR NOT schoolnet_private.s4g6c_mandate_effective(r.publisher_mandate_id,p_case,r.publisher_id,'execute_publication')
 THEN RAISE EXCEPTION 'S4G6C_SEPARATION_OR_MANDATE' USING ERRCODE='42501';END IF;
 -- Actual existing approved-source function recomputes the entire live package,
 -- requires the original approver and exact professional snapshot.
 src:=schoolnet_private.s4g6b25_approved_source(c.id);
 IF src->>'caseId' IS DISTINCT FROM c.id::text OR src->>'snapshotId' IS DISTINCT FROM e.snapshot_id::text
 OR src->>'sourceDigest' IS DISTINCT FROM e.source_digest OR src->>'documentRevision' IS DISTINCT FROM e.document_revision::text
 OR src->>'caseState' IS DISTINCT FROM 'approved'
 THEN RAISE EXCEPTION 'S4G6C_SOURCE_CHANGED' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 IF r.expires_at<=clock_timestamp()
 OR NOT schoolnet_private.s4g6c_mandate_effective(r.publisher_mandate_id,p_case,r.publisher_id,'execute_publication')
 OR NOT schoolnet_private.s4g6c_mandate_effective(e.mandate_id,p_case,e.actor_id,'authorize_publication')
 OR NOT schoolnet_private.s4g4b_has_grant(c.school_id,c.approver_id,'decide')
 OR NOT schoolnet_private.s4g4b_has_grant(c.school_id,c.requester_id,'submit')
 THEN RAISE EXCEPTION 'S4G6C_MANDATE_EXPIRED' USING ERRCODE='42501';END IF;
 RETURN jsonb_build_object('caseId',c.id,'version',c.row_version,'revision',c.document_revision,'requestId',r.id,
 'authorizationEventId',e.id,'artifactId',e.artifact_id,'visaId',e.visa_id,'sha256',e.pdf_sha256,'bytes',e.bytes,
 'liveInformationMatches',true,'byteVerificationRequired',true,'publicationEnabled',false);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g6c_final_publication_check(uuid,integer,uuid,text) FROM PUBLIC,anon,authenticated,service_role;

COMMIT;
