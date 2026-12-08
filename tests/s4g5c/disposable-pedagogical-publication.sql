-- S4-G.5-C1: DISPOSABLE local owner-only emission. Never install on hosted Supabase.
-- Reuse D7 publication markers, immutable audit, withdrawal and family read/list.
-- No public emission RPC: the loopback gateway verifies the actual private bytes.
DO $guard$
BEGIN
 IF to_regprocedure('schoolnet_private.s4g5a_approved_source(uuid)') IS NULL
 OR to_regprocedure('schoolnet_private.s4g5b_current_pdf(schoolnet_private.school_bulletin_v2_cases)') IS NULL
 OR to_regprocedure('public.schoolnet_v8_s4d7_read_document(uuid)') IS NULL
 OR to_regprocedure('public.schoolnet_v8_s4d8_my_documents()') IS NULL
 OR (SELECT count(*) FROM public.schoolnet_schools)<>2
 OR NOT EXISTS(SELECT 1 FROM public.schoolnet_schools WHERE id='00000000-0000-4000-8000-000000000010')
 OR NOT EXISTS(SELECT 1 FROM public.schoolnet_schools WHERE id='00000000-0000-4000-8000-000000000011')
 OR (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_cases)<>0
 THEN RAISE EXCEPTION 'S4G5C_FRESH_DISPOSABLE_ONLY';END IF;
END $guard$;

-- Storage metadata identity, not the content hash. The worker independently
-- checks the content SHA-256 and length. Ignore access-time-only changes.
CREATE FUNCTION schoolnet_private.s4g5c_object_fingerprint(p_bucket text,p_path text)
RETURNS text LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
 SELECT encode(sha256(convert_to(jsonb_build_object('id',o.id,'version',to_jsonb(o)->'version',
 'updatedAt',o.updated_at,'metadata',o.metadata)::text,'UTF8')),'hex')
 FROM storage.objects o JOIN storage.buckets b ON b.id=o.bucket_id AND NOT b.public
 WHERE o.bucket_id=p_bucket AND o.name=p_path;
$f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g5c_object_fingerprint(text,text) FROM PUBLIC,anon,authenticated,service_role;

-- Session/actor supplied ONLY by the trusted local gateway after GoTrue JWT
-- verification. The owner-only helpers below are not exposed by PostgREST.
CREATE FUNCTION schoolnet_private.s4g5c_candidate(p_case uuid,p_version integer,p_sha text,p_key text,p_session uuid,p_exp bigint)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE actor uuid:=auth.uid(); c schoolnet_private.school_bulletin_v2_cases%ROWTYPE;
 a schoolnet_private.school_bulletin_v2_pdf_artifacts%ROWTYPE; e schoolnet_private.school_bulletin_v2_events%ROWTYPE;
 fp text; replay boolean:=false;
BEGIN
 IF actor IS NULL OR p_session IS NULL OR p_exp IS NULL OR p_exp<=extract(epoch FROM clock_timestamp())
 OR p_version IS NULL OR p_version NOT BETWEEN 1 AND 200 OR p_sha IS NULL OR p_sha !~ '^[0-9a-f]{64}$'
 OR p_key IS NULL OR p_key !~ '^[0-9a-f-]{36}$'
 OR NOT EXISTS(SELECT 1 FROM auth.sessions s WHERE s.id=p_session AND s.user_id=actor)
 THEN RAISE EXCEPTION 'S4G5C_SESSION_OR_REQUEST_DENIED' USING ERRCODE='42501';END IF;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case;
 IF NOT FOUND THEN RAISE EXCEPTION 'S4G5C_DENIED' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.c3c3_require_school_admin(c.school_id);
 IF NOT schoolnet_private.s4g4b_has_grant(c.school_id,actor,'execute_publication')
 OR c.requester_id IS NULL OR c.approver_id IS NULL OR c.publication_authorizer_id IS NULL
 OR actor IN (c.requester_id,c.approver_id,c.publication_authorizer_id)
 OR c.approver_id=c.publication_authorizer_id OR c.requester_id=c.publication_authorizer_id
 THEN RAISE EXCEPTION 'S4G5C_EXECUTION_MANDATE_REQUIRED' USING ERRCODE='42501';END IF;
 a:=schoolnet_private.s4g5b_current_pdf(c);
 IF a.pdf_sha256 IS DISTINCT FROM p_sha THEN RAISE EXCEPTION 'S4G5C_PDF_CHANGED' USING ERRCODE='PT409';END IF;
 SELECT * INTO e FROM schoolnet_private.school_bulletin_v2_events
 WHERE case_id=c.id AND idempotency_key='pedagogical-emission:'||p_key;
 IF FOUND THEN
  IF e.actor_id<>actor OR e.action<>'publication_executed' OR e.from_version<>p_version
  OR c.state<>'published' OR c.row_version<>e.to_version OR e.reason IS DISTINCT FROM schoolnet_private.s4g5b_visa_binding(c.snapshot_id,p_sha)
  OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_publications pub WHERE pub.case_id=c.id AND pub.school_id=c.school_id
   AND pub.withdrawn_at IS NULL AND pub.artifact_ref=a.object_path AND pub.artifact_digest=p_sha)
  THEN RAISE EXCEPTION 'S4G5C_REPLAY_CONFLICT' USING ERRCODE='PT409';END IF;
  replay:=true;
 ELSE
  IF c.row_version<>p_version OR c.state<>'authorized_for_publication'
  OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_publications pub WHERE pub.case_id=c.id)
  THEN RAISE EXCEPTION 'S4G5C_STATE_OR_VERSION' USING ERRCODE='PT409';END IF;
  PERFORM schoolnet_private.s4g5a_approved_source(c.id);
  IF NOT schoolnet_private.s4g4b_has_grant(c.school_id,c.publication_authorizer_id,'authorize_publication')
  OR NOT EXISTS(SELECT 1 FROM public.profiles p JOIN public.schoolnet_school_memberships m ON m.user_id=p.id
   WHERE p.id=c.publication_authorizer_id AND p.role::text='school_admin' AND m.school_id=c.school_id
   AND m.member_role='school_admin' AND m.status='active' AND m.revoked_at IS NULL)
  OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events v WHERE v.case_id=c.id AND v.school_id=c.school_id
   AND v.actor_id=c.publication_authorizer_id AND v.action='publication_authorized' AND v.to_version=c.row_version
   AND v.reason=schoolnet_private.s4g5b_visa_binding(c.snapshot_id,p_sha))
  THEN RAISE EXCEPTION 'S4G5C_VISA_REVOKED_OR_MISMATCH' USING ERRCODE='42501';END IF;
 END IF;
 fp:=schoolnet_private.s4g5c_object_fingerprint(a.bucket_id,a.object_path);
 IF fp IS NULL THEN RAISE EXCEPTION 'S4G5C_PRIVATE_OBJECT_REQUIRED' USING ERRCODE='42501';END IF;
 RETURN jsonb_build_object('caseId',c.id,'snapshotId',c.snapshot_id,'version',c.row_version,'documentRevision',c.document_revision,
 'sha256',a.pdf_sha256,'bytes',a.bytes,'path',a.object_path,'objectFingerprint',fp,'replayed',replay);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g5c_candidate(uuid,integer,text,text,uuid,bigint) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.s4g5c_commit_verified_pdf(p_case uuid,p_version integer,p_sha text,p_key text,p_session uuid,p_exp bigint,p_fingerprint text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; verified jsonb; actor uuid:=auth.uid();
BEGIN
 IF current_setting('transaction_isolation')<>'read committed' OR actor IS NULL
 OR p_fingerprint IS NULL OR p_fingerprint !~ '^[0-9a-f]{64}$'
 THEN RAISE EXCEPTION 'S4G5C_COMMIT_DENIED' USING ERRCODE='42501';END IF;
 -- Recheck early to avoid letting an unauthorized caller acquire locks.
 PERFORM schoolnet_private.s4g5c_candidate(p_case,p_version,p_sha,p_key,p_session,p_exp);
 SELECT * INTO STRICT c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case;
 PERFORM 1 FROM public.classes WHERE id=c.class_id FOR UPDATE;
 SELECT * INTO STRICT c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case FOR UPDATE;
 -- Coarse, fail-closed locks for the isolated lab ONLY. Block writes and
 -- phantom inserts in the actual G4A/G4B source, authority and Storage metadata
 -- tables until the publication marker commits. Existing immutable audit and
 -- snapshot rows need no table write lock. Never wait for a conflicting writer.
 LOCK TABLE public.profiles,public.schoolnet_schools,public.school_years,public.classes,
 public.academic_subjects,public.schoolnet_school_memberships,
 public.schoolnet_school_student_class_assignments,public.schoolnet_school_teacher_subject_assignments,
 public.courses,public.assessments,public.assessment_submissions,
 schoolnet_private.school_grading_periods,schoolnet_private.school_official_curricula,
 schoolnet_private.school_official_curriculum_subjects,schoolnet_private.school_period_subject_coefficients,
 schoolnet_private.school_official_assessment_coefficients,schoolnet_private.school_course_links,schoolnet_private.school_assessment_links,
 schoolnet_private.school_class_principal_mandates,schoolnet_private.school_bulletin_pedagogical_draft_events,
 schoolnet_private.school_bulletin_v2_policy_versions,schoolnet_private.school_bulletin_v2_grants,
 auth.sessions,storage.buckets,storage.objects IN SHARE MODE NOWAIT;
 verified:=schoolnet_private.s4g5c_candidate(p_case,p_version,p_sha,p_key,p_session,p_exp);
 IF verified->>'objectFingerprint' IS DISTINCT FROM p_fingerprint THEN
  RAISE EXCEPTION 'S4G5C_OBJECT_CHANGED' USING ERRCODE='PT409';END IF;
 IF verified->'replayed'='true'::jsonb THEN
  RETURN jsonb_build_object('caseId',c.id,'state','published','version',c.row_version,'replayed',true);END IF;
 INSERT INTO schoolnet_private.school_bulletin_v2_publications(school_id,case_id,artifact_ref,artifact_digest)
 VALUES(c.school_id,c.id,verified->>'path',p_sha);
 UPDATE schoolnet_private.school_bulletin_v2_cases SET state='published',row_version=row_version+1,updated_at=clock_timestamp() WHERE id=c.id;
 INSERT INTO schoolnet_private.school_bulletin_v2_events(school_id,case_id,actor_id,action,from_state,to_state,from_version,to_version,idempotency_key,reason,created_at)
 VALUES(c.school_id,c.id,actor,'publication_executed',c.state,'published',c.row_version,c.row_version+1,'pedagogical-emission:'||p_key,
 schoolnet_private.s4g5b_visa_binding(c.snapshot_id,p_sha),
 GREATEST(clock_timestamp(),(SELECT max(e.created_at)+interval '1 microsecond' FROM schoolnet_private.school_bulletin_v2_events e WHERE e.case_id=c.id)));
 RETURN jsonb_build_object('caseId',c.id,'state','published','version',c.row_version+1,'replayed',false);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g5c_commit_verified_pdf(uuid,integer,text,text,uuid,bigint,text) FROM PUBLIC,anon,authenticated,service_role;
SELECT 'S4G5C_DISPOSABLE_EMISSION_READY' AS verdict;
