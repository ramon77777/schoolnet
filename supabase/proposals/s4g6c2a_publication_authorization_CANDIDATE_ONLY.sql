-- S4-G.6-C2A CANDIDATE ONLY. Authorization ledger, not family publication.
-- Keep the existing pedagogical case, grant and event pilot restrictions unchanged.
-- No API wrapper, no grant assignment, no family reader, no publication writer.
BEGIN;

CREATE TABLE schoolnet_private.school_bulletin_v2_publication_mandates (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 school_id uuid NOT NULL,
 case_id uuid NOT NULL,
 user_id uuid NOT NULL REFERENCES public.profiles(id),
 membership_id uuid NOT NULL REFERENCES public.schoolnet_school_memberships(id),
 membership_assigned_at timestamptz NOT NULL,
 capability text NOT NULL CHECK(capability IN ('authorize_publication','execute_publication','withdraw')),
 decision_reference text NOT NULL CHECK(length(btrim(decision_reference)) BETWEEN 5 AND 200),
 valid_from timestamptz NOT NULL,
 valid_until timestamptz NOT NULL,
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 revoked_at timestamptz,
 revoke_reason text,
 CHECK(school_id='815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid),
 CHECK(user_id NOT IN ('d93e36b4-c161-4855-a825-8978ecd7b744'::uuid,'616cd60a-5d06-4451-8e85-9fcc583f2774'::uuid,'3610b265-040c-48b8-8a52-15da7d2185be'::uuid)),
 CHECK(valid_from<valid_until AND valid_until<=valid_from+interval '30 days'),
 CHECK((revoked_at IS NULL AND revoke_reason IS NULL) OR
       (revoked_at IS NOT NULL AND revoked_at>=created_at AND revoke_reason IS NOT NULL AND length(btrim(revoke_reason)) BETWEEN 5 AND 2000)),
 FOREIGN KEY(school_id,case_id) REFERENCES schoolnet_private.school_bulletin_v2_cases(school_id,id),
 UNIQUE(id,school_id,case_id,user_id)
);
CREATE UNIQUE INDEX s4g6c_one_unrevoked_publication_mandate
 ON schoolnet_private.school_bulletin_v2_publication_mandates(case_id,user_id,capability)
 WHERE revoked_at IS NULL;
ALTER TABLE schoolnet_private.school_bulletin_v2_publication_mandates ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE schoolnet_private.school_bulletin_v2_publication_mandates FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.s4g6c_mandate_revoke_only()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $f$
BEGIN
 IF TG_OP='DELETE' THEN RAISE EXCEPTION 'S4G6C_MANDATE_HISTORY' USING ERRCODE='42501';END IF;
 IF OLD.revoked_at IS NOT NULL OR NEW.revoked_at IS NULL OR NEW.revoked_at>clock_timestamp()
 OR (to_jsonb(NEW)-'revoked_at'-'revoke_reason') IS DISTINCT FROM (to_jsonb(OLD)-'revoked_at'-'revoke_reason')
 THEN RAISE EXCEPTION 'S4G6C_MANDATE_HISTORY' USING ERRCODE='42501';END IF;
 RETURN NEW;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g6c_mandate_revoke_only() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER s4g6c_mandate_history BEFORE UPDATE OR DELETE ON schoolnet_private.school_bulletin_v2_publication_mandates
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4g6c_mandate_revoke_only();

CREATE TABLE schoolnet_private.school_bulletin_v2_publication_authorization_events (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 school_id uuid NOT NULL,
 case_id uuid NOT NULL,
 actor_id uuid NOT NULL,
 mandate_id uuid NOT NULL,
 action text NOT NULL CHECK(action IN ('authorized_pending_checks','authorization_cancelled')),
 sequence_no integer NOT NULL CHECK(sequence_no>0),
 case_version integer NOT NULL CHECK(case_version>0),
 document_revision integer NOT NULL CHECK(document_revision BETWEEN 2 AND 50),
 snapshot_id uuid NOT NULL,
 artifact_id uuid NOT NULL REFERENCES schoolnet_private.school_bulletin_v2_pdf_artifacts(id),
 visa_id uuid NOT NULL REFERENCES schoolnet_private.school_bulletin_v2_pilot_visas(id),
 pdf_sha256 text NOT NULL CHECK(pdf_sha256 ~ '^[0-9a-f]{64}$'),
 bytes integer NOT NULL CHECK(bytes BETWEEN 500 AND 1048576),
 source_digest text NOT NULL CHECK(source_digest ~ '^[0-9a-f]{64}$'),
 object_fingerprint text NOT NULL CHECK(object_fingerprint ~ '^[0-9a-f]{64}$'),
 previous_event_id uuid,
 idempotency_key uuid NOT NULL,
 reason text,
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK((action='authorized_pending_checks' AND reason IS NULL) OR
       (action='authorization_cancelled' AND previous_event_id IS NOT NULL AND reason IS NOT NULL AND length(btrim(reason)) BETWEEN 5 AND 2000)),
 FOREIGN KEY(school_id,case_id) REFERENCES schoolnet_private.school_bulletin_v2_cases(school_id,id),
 FOREIGN KEY(school_id,snapshot_id) REFERENCES schoolnet_private.school_bulletin_v2_snapshots(school_id,id),
 FOREIGN KEY(mandate_id,school_id,case_id,actor_id) REFERENCES schoolnet_private.school_bulletin_v2_publication_mandates(id,school_id,case_id,user_id),
 UNIQUE(case_id,id), UNIQUE(case_id,sequence_no), UNIQUE(case_id,idempotency_key),
 FOREIGN KEY(case_id,previous_event_id) REFERENCES schoolnet_private.school_bulletin_v2_publication_authorization_events(case_id,id)
);
ALTER TABLE schoolnet_private.school_bulletin_v2_publication_authorization_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE schoolnet_private.school_bulletin_v2_publication_authorization_events FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER s4g6c_authorization_history BEFORE UPDATE OR DELETE ON schoolnet_private.school_bulletin_v2_publication_authorization_events
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4d3k_immutable();

-- The owner assigns mandates only after explicit business approval in a later
-- installation. No grant-management RPC and no assignment are part of C2A.
CREATE FUNCTION schoolnet_private.s4g6c_publication_mandate(p_case uuid,p_cap text)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
DECLARE actor uuid:=auth.uid(); result uuid;
BEGIN
 IF actor IS NULL OR p_cap IS NULL OR p_cap NOT IN ('authorize_publication','execute_publication','withdraw')
 THEN RAISE EXCEPTION 'S4G6C_MANDATE_DENIED' USING ERRCODE='42501';END IF;
 SELECT g.id INTO result
 FROM schoolnet_private.school_bulletin_v2_publication_mandates g
 JOIN schoolnet_private.school_bulletin_v2_cases c ON c.id=g.case_id AND c.school_id=g.school_id
 JOIN public.schoolnet_schools s ON s.id=g.school_id AND s.status='active'
 JOIN public.profiles p ON p.id=g.user_id AND p.role::text='school_admin'
 JOIN public.schoolnet_school_memberships m ON m.id=g.membership_id AND m.school_id=g.school_id AND m.user_id=g.user_id
 AND m.member_role='school_admin' AND m.status='active' AND m.revoked_at IS NULL AND m.assigned_at=g.membership_assigned_at
 WHERE g.case_id=p_case AND g.user_id=actor AND g.capability=p_cap AND g.revoked_at IS NULL
 AND g.valid_from<=clock_timestamp() AND g.valid_until>clock_timestamp()
 AND c.school_id='815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid AND c.school_year_id='9583e1c8-528e-42f8-ac43-197da5a988d0'::uuid
 AND c.class_id='87c9efab-0a3d-4926-b713-cea0e35c0e32'::uuid AND c.period_id='1908827c-7349-442c-9ff8-8ff33835636e'::uuid
 AND c.student_id='3610b265-040c-48b8-8a52-15da7d2185be'::uuid
 AND actor IS DISTINCT FROM c.requester_id AND actor IS DISTINCT FROM c.approver_id
;
 IF result IS NULL THEN RAISE EXCEPTION 'S4G6C_MANDATE_DENIED' USING ERRCODE='42501';END IF;
 RETURN result;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g6c_publication_mandate(uuid,text) FROM PUBLIC,anon,authenticated,service_role;

-- Owner-only internal contract. It cannot make a document readable by families.
-- The existing professional live-source helpers are bound to the old two actors.
-- Therefore this records a conditional authorization of frozen evidence, NOT a
-- fresh source validation by the new actor. The final publication worker must
-- independently revalidate source, mandates, exact bytes and object fingerprint.
CREATE FUNCTION schoolnet_private.s4g6c_record_authorization(p_case uuid,p_version integer,p_sha text,p_action text,p_expected_event uuid,p_key uuid,p_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; s schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE;
 a schoolnet_private.school_bulletin_v2_pdf_artifacts%ROWTYPE; v schoolnet_private.school_bulletin_v2_pilot_visas%ROWTYPE;
 last_event schoolnet_private.school_bulletin_v2_publication_authorization_events%ROWTYPE;
 previous_request schoolnet_private.school_bulletin_v2_publication_authorization_events%ROWTYPE;
 recorded schoolnet_private.school_bulletin_v2_publication_authorization_events%ROWTYPE;
 actor uuid:=auth.uid(); mandate uuid; reason text:=NULLIF(btrim(p_reason),''); replay boolean:=false;
BEGIN
 IF actor IS NULL OR p_case IS NULL OR p_version IS NULL OR p_version NOT BETWEEN 1 AND 200
 OR p_sha IS NULL OR p_sha !~ '^[0-9a-f]{64}$' OR p_key IS NULL
 OR p_action IS NULL OR p_action NOT IN ('authorize','cancel')
 OR (p_action='authorize' AND reason IS NOT NULL)
 OR (p_action='cancel' AND (reason IS NULL OR length(reason) NOT BETWEEN 5 AND 2000 OR p_expected_event IS NULL))
 THEN RAISE EXCEPTION 'S4G6C_REQUEST_DENIED' USING ERRCODE='22023';END IF;
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'S4G6C_ISOLATION' USING ERRCODE='PT409';END IF;
 -- First check permission before taking a case/class write lock.
 PERFORM schoolnet_private.s4g6b25_session(false);
 PERFORM schoolnet_private.s4g6c_publication_mandate(p_case,'authorize_publication');
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case;
 IF NOT FOUND THEN RAISE EXCEPTION 'S4G6C_MANDATE_DENIED' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM public.classes WHERE id=c.class_id FOR UPDATE;
 SELECT * INTO STRICT c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case FOR UPDATE;
 PERFORM schoolnet_private.s4g6b25_session(true);
 -- Same class/case/source lock order as the existing professional workflow.
 -- Cancellation does not depend on the academic sources being available.
 IF p_action='authorize' THEN
  PERFORM schoolnet_private.s4g6b25_lock_sources();
 ELSE
  BEGIN
   LOCK TABLE public.profiles,public.schoolnet_school_memberships,public.schoolnet_schools IN SHARE MODE NOWAIT;
  EXCEPTION WHEN lock_not_available THEN RAISE EXCEPTION 'S4G6C_MANDATE_BUSY' USING ERRCODE='PT409';END;
 END IF;
 BEGIN
  LOCK TABLE schoolnet_private.school_bulletin_v2_publication_mandates IN SHARE MODE NOWAIT;
 EXCEPTION WHEN lock_not_available THEN RAISE EXCEPTION 'S4G6C_MANDATE_BUSY' USING ERRCODE='PT409';END;
 mandate:=schoolnet_private.s4g6c_publication_mandate(p_case,'authorize_publication');
 SELECT * INTO last_event FROM schoolnet_private.school_bulletin_v2_publication_authorization_events WHERE case_id=p_case ORDER BY sequence_no DESC LIMIT 1;
 SELECT * INTO previous_request FROM schoolnet_private.school_bulletin_v2_publication_authorization_events WHERE case_id=p_case AND idempotency_key=p_key;
 IF FOUND THEN
  IF previous_request.actor_id IS DISTINCT FROM actor OR previous_request.mandate_id IS DISTINCT FROM mandate
  OR previous_request.id IS DISTINCT FROM last_event.id OR previous_request.case_version IS DISTINCT FROM p_version
  OR previous_request.pdf_sha256 IS DISTINCT FROM p_sha OR previous_request.previous_event_id IS DISTINCT FROM p_expected_event
  OR previous_request.reason IS DISTINCT FROM reason OR previous_request.action IS DISTINCT FROM (CASE WHEN p_action='authorize' THEN 'authorized_pending_checks' ELSE 'authorization_cancelled' END)
  THEN RAISE EXCEPTION 'S4G6C_REPLAY_CONFLICT' USING ERRCODE='PT409';END IF;
  replay:=true;
 ELSIF last_event.id IS DISTINCT FROM p_expected_event THEN
  RAISE EXCEPTION 'S4G6C_AUTHORIZATION_CHANGED' USING ERRCODE='PT409';
 END IF;
 IF p_action='authorize' THEN
  IF c.state<>'approved' OR c.row_version<>p_version OR c.document_revision<2
  OR c.requester_id IS NULL OR c.approver_id IS NULL OR c.requester_id=c.approver_id
  OR (NOT replay AND last_event.action='authorized_pending_checks' AND last_event.case_version=c.row_version)
  THEN RAISE EXCEPTION 'S4G6C_VERSION_OR_STATE' USING ERRCODE='PT409';END IF;
  IF NOT EXISTS(SELECT 1 FROM public.schoolnet_schools sc JOIN public.classes cl ON cl.school_id=sc.id
   JOIN schoolnet_private.school_grading_periods gp ON gp.school_id=sc.id AND gp.school_year_id=cl.school_year_id
   WHERE sc.id=c.school_id AND sc.code='SCH-000001' AND sc.name='Collège Test Code Auto' AND sc.status='active'
   AND cl.id=c.class_id AND cl.school_year_id=c.school_year_id AND cl.name='6e A' AND cl.learning_context='school'
   AND gp.id=c.period_id AND gp.code='T1')
  OR NOT schoolnet_private.s4g4_student_current(c.school_id,c.class_id,c.school_year_id,c.student_id)
  OR NOT schoolnet_private.s4g4b_has_grant(c.school_id,c.requester_id,'submit')
  OR NOT schoolnet_private.s4g4b_has_grant(c.school_id,c.approver_id,'decide')
  OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events e WHERE e.case_id=c.id AND e.school_id=c.school_id AND e.actor_id=c.approver_id AND e.action='approval_granted' AND e.to_version=c.row_version)
  THEN RAISE EXCEPTION 'S4G6C_APPROVAL_REQUIRED' USING ERRCODE='42501';END IF;
  SELECT x.* INTO s FROM schoolnet_private.school_bulletin_v2_snapshots x
   JOIN schoolnet_private.school_bulletin_v2_policy_versions p ON p.id=x.policy_id AND p.school_id=x.school_id
   WHERE x.id=c.snapshot_id AND x.school_id=c.school_id AND x.school_year_id=c.school_year_id AND x.class_id=c.class_id
   AND x.period_id=c.period_id AND x.student_id=c.student_id AND x.document_revision=c.document_revision
   AND p.school_year_id=c.school_year_id AND p.class_id=c.class_id AND p.period_id=c.period_id AND p.status='approved'
   AND p.required_fields='["subject_appreciations","general_appreciation"]'::jsonb
   AND x.source_projection->>'projection'='schoolnet_v2_pedagogical_draft_v1'
   AND x.source_projection->'professional'->>'format'='SCHOOLNET_PROFESSIONAL_A4_V1'
   AND x.source_projection->'professional'->'pilotOnly'='true'::jsonb
   AND x.source_digest=encode(sha256(convert_to(x.source_projection::text,'UTF8')),'hex');
  IF NOT FOUND OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_class_principal_mandates d
   WHERE d.id::text=s.source_projection->>'principalMandateId' AND d.teacher_id=c.requester_id
   AND d.school_id=c.school_id AND d.class_id=c.class_id AND d.school_year_id=c.school_year_id
   AND schoolnet_private.s4g1_principal_effective(d.id))
  THEN RAISE EXCEPTION 'S4G6C_SNAPSHOT_REQUIRED' USING ERRCODE='42501';END IF;
  SELECT * INTO a FROM schoolnet_private.school_bulletin_v2_pdf_artifacts
   WHERE school_id=c.school_id AND case_id=c.id AND snapshot_id=c.snapshot_id AND document_revision=c.document_revision
   AND prepared_case_version=c.row_version AND prepared_by=c.approver_id AND status='prepared'
   AND source_digest=s.source_digest AND pdf_sha256=p_sha;
  IF NOT FOUND THEN RAISE EXCEPTION 'S4G6C_PDF_REQUIRED' USING ERRCODE='42501';END IF;
  SELECT * INTO v FROM schoolnet_private.school_bulletin_v2_pilot_visas
   WHERE artifact_id=a.id AND actor_id=c.approver_id AND case_version=c.row_version AND pdf_sha256=a.pdf_sha256;
  IF NOT FOUND THEN RAISE EXCEPTION 'S4G6C_VISA_REQUIRED' USING ERRCODE='42501';END IF;
  PERFORM 1 FROM storage.objects o JOIN storage.buckets b ON b.id=o.bucket_id WHERE o.bucket_id=a.bucket_id AND o.name=a.object_path FOR SHARE OF o,b;
  IF NOT FOUND OR schoolnet_private.s4g6b_object_fingerprint(a.object_path,a.bytes) IS DISTINCT FROM a.object_fingerprint
  THEN RAISE EXCEPTION 'S4G6C_PRIVATE_FILE_REQUIRED' USING ERRCODE='42501';END IF;
  IF replay THEN
   IF previous_request.artifact_id IS DISTINCT FROM a.id OR previous_request.visa_id IS DISTINCT FROM v.id
   OR previous_request.snapshot_id IS DISTINCT FROM s.id OR previous_request.object_fingerprint IS DISTINCT FROM a.object_fingerprint
   THEN RAISE EXCEPTION 'S4G6C_REPLAY_CONFLICT' USING ERRCODE='PT409';END IF;
   recorded:=previous_request;
  ELSE
   INSERT INTO schoolnet_private.school_bulletin_v2_publication_authorization_events
   (school_id,case_id,actor_id,mandate_id,action,sequence_no,case_version,document_revision,snapshot_id,artifact_id,visa_id,pdf_sha256,bytes,source_digest,object_fingerprint,previous_event_id,idempotency_key)
   VALUES(c.school_id,c.id,actor,mandate,'authorized_pending_checks',coalesce(last_event.sequence_no,0)+1,c.row_version,c.document_revision,s.id,a.id,v.id,a.pdf_sha256,a.bytes,s.source_digest,a.object_fingerprint,last_event.id,p_key)
   RETURNING * INTO recorded;
  END IF;
 ELSE
  -- Cancellation must remain possible when grades, case version, file or
  -- original authorizer changed. It is never an actual published withdrawal.
  IF replay THEN recorded:=previous_request;
  ELSE
   IF last_event.action IS DISTINCT FROM 'authorized_pending_checks' OR last_event.case_version IS DISTINCT FROM p_version OR last_event.pdf_sha256 IS DISTINCT FROM p_sha
   THEN RAISE EXCEPTION 'S4G6C_CANCEL_TARGET_CHANGED' USING ERRCODE='PT409';END IF;
   INSERT INTO schoolnet_private.school_bulletin_v2_publication_authorization_events
   (school_id,case_id,actor_id,mandate_id,action,sequence_no,case_version,document_revision,snapshot_id,artifact_id,visa_id,pdf_sha256,bytes,source_digest,object_fingerprint,previous_event_id,idempotency_key,reason)
   VALUES(last_event.school_id,c.id,actor,mandate,'authorization_cancelled',last_event.sequence_no+1,last_event.case_version,last_event.document_revision,last_event.snapshot_id,last_event.artifact_id,last_event.visa_id,last_event.pdf_sha256,last_event.bytes,last_event.source_digest,last_event.object_fingerprint,last_event.id,p_key,reason)
   RETURNING * INTO recorded;
  END IF;
 END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 IF schoolnet_private.s4g6c_publication_mandate(p_case,'authorize_publication') IS DISTINCT FROM mandate THEN RAISE EXCEPTION 'S4G6C_MANDATE_DENIED' USING ERRCODE='42501';END IF;
 -- The recorded action is not a capability token and never exposes a file path.
 RETURN jsonb_build_object('eventId',recorded.id,'caseId',c.id,'caseVersion',recorded.case_version,'documentRevision',recorded.document_revision,
 'status',recorded.action,'sha256',recorded.pdf_sha256,'replayed',replay,'publicationEnabled',false);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g6c_record_authorization(uuid,integer,text,text,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;

COMMIT;
