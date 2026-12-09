-- R2.5-C.3-A CANDIDATE ONLY. Bounded family reader and download proof.
-- Internal INVOKER functions only; no hosted migration, RPC, grants or Edge.
-- Requires scoped pedagogical, PDF and publication candidates.
BEGIN;
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';
CREATE TABLE schoolnet_private.school_bulletin_r25_family_grants (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 binding_id uuid NOT NULL REFERENCES schoolnet_private.school_bulletin_publication_bindings(id) ON DELETE RESTRICT,
 recipient_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 recipient_role text NOT NULL CHECK(recipient_role IN ('parent','student')),
 parent_link_id uuid,
 actor_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 reason text NOT NULL CHECK(char_length(btrim(reason)) BETWEEN 5 AND 500),
 valid_from timestamptz NOT NULL,
 valid_until timestamptz NOT NULL CHECK(valid_until>valid_from AND valid_until<=valid_from+interval '7 days'),
 UNIQUE(binding_id,recipient_id),
 CHECK((recipient_role='parent' AND parent_link_id IS NOT NULL) OR (recipient_role='student' AND parent_link_id IS NULL))
 -- Deliberately no FK on parent_link_id: a family relation can be removed.
);
CREATE TABLE schoolnet_private.school_bulletin_r25_family_revocations (
 grant_id uuid PRIMARY KEY REFERENCES schoolnet_private.school_bulletin_r25_family_grants(id) ON DELETE RESTRICT,
 actor_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 reason text NOT NULL CHECK(char_length(btrim(reason)) BETWEEN 5 AND 500),
 revoked_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
ALTER TABLE schoolnet_private.school_bulletin_r25_family_grants ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE schoolnet_private.school_bulletin_r25_family_grants FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER r25_family_grants_immutable BEFORE UPDATE OR DELETE ON schoolnet_private.school_bulletin_r25_family_grants FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_config_immutable();
CREATE TRIGGER r25_family_grants_no_truncate BEFORE TRUNCATE ON schoolnet_private.school_bulletin_r25_family_grants FOR EACH STATEMENT EXECUTE FUNCTION schoolnet_private.r25_config_immutable();
ALTER TABLE schoolnet_private.school_bulletin_r25_family_revocations ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE schoolnet_private.school_bulletin_r25_family_revocations FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER r25_family_revocations_immutable BEFORE UPDATE OR DELETE ON schoolnet_private.school_bulletin_r25_family_revocations FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_config_immutable();
CREATE TRIGGER r25_family_revocations_no_truncate BEFORE TRUNCATE ON schoolnet_private.school_bulletin_r25_family_revocations FOR EACH STATEMENT EXECUTE FUNCTION schoolnet_private.r25_config_immutable();
CREATE INDEX r25_family_grants_recipient ON schoolnet_private.school_bulletin_r25_family_grants(recipient_id,binding_id);

-- Validate real roles, active accounts and the live enrollment/parent link.
-- No role, relationship or child list taken from user-editable JWT metadata.
-- The no-email student lifecycle is checked for both parent and student.
CREATE FUNCTION schoolnet_private.r25_family_recipient_current(p_school uuid,p_year uuid,p_class uuid,p_student uuid,p_recipient uuid,p_role text,p_link uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT coalesce(p_student IS NOT NULL AND p_recipient IS NOT NULL AND p_role IN ('parent','student')
 AND EXISTS(SELECT 1 FROM public.profiles p JOIN auth.users u ON u.id=p.id
 WHERE p.id=p_recipient AND p.role::text=p_role AND u.deleted_at IS NULL AND (u.banned_until IS NULL OR u.banned_until<statement_timestamp()) AND NOT coalesce(u.is_anonymous,false) AND u.email_confirmed_at IS NOT NULL)
 AND EXISTS(SELECT 1 FROM auth.users child WHERE child.id=p_student AND child.deleted_at IS NULL AND (child.banned_until IS NULL OR child.banned_until<statement_timestamp()) AND NOT coalesce(child.is_anonymous,false) AND child.email_confirmed_at IS NOT NULL
 AND (coalesce(child.raw_app_meta_data->'schoolnet_no_email_student','false'::jsonb)<>'true'::jsonb OR EXISTS(SELECT 1 FROM public.schoolnet_student_no_email_requests i WHERE i.student_auth_user_id=child.id AND i.status='enabled' AND i.activated_at IS NOT NULL)))
 AND schoolnet_private.s4g4_student_current(p_school,p_class,p_year,p_student)
 AND ((p_role='student' AND p_recipient=p_student AND p_link IS NULL) OR (p_role='parent' AND p_recipient<>p_student AND p_link IS NOT NULL AND EXISTS(SELECT 1 FROM public.parent_links l WHERE l.id=p_link AND l.parent_id=p_recipient AND l.student_id=p_student))),false);
$f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_family_recipient_current(uuid,uuid,uuid,uuid,uuid,text,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Owner-only explicit, bounded pilot grants. An allowlist entry is never
-- sufficient without the live relationship and an actual final publication.
CREATE FUNCTION schoolnet_private.r25_family_grant(p_school uuid,p_binding uuid,p_recipient uuid,p_role text,p_link uuid,p_days integer,p_reason text)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; ps schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; stamp timestamptz; deadline timestamptz; result uuid; why text:=btrim(p_reason);
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_config_scope(p_school,true,true);
 IF p_days IS NULL OR p_days NOT BETWEEN 1 AND 7 OR why IS NULL OR char_length(why) NOT BETWEEN 5 AND 500 OR p_recipient IS NULL OR p_role IS NULL OR p_role NOT IN ('parent','student') THEN RAISE EXCEPTION 'R25_FAMILY_GRANT_INVALID' USING ERRCODE='22023';END IF;
 SELECT * INTO b FROM schoolnet_private.school_bulletin_publication_bindings x WHERE x.id=p_binding AND x.school_id=p_school;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases x WHERE x.id=b.case_id AND x.school_id=b.school_id FOR UPDATE;
 IF NOT FOUND OR c.row_version IS DISTINCT FROM b.case_version OR c.document_revision IS DISTINCT FROM b.document_revision OR c.snapshot_id IS DISTINCT FROM b.snapshot_id THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 ps:=schoolnet_private.r25_scope_for_case(c.id,b.configuration_id);
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_pending_events x WHERE x.binding_id=b.id AND x.action='abandon') OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events x WHERE x.binding_id=b.id AND x.action='withdrawn') THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM auth.users WHERE id IN(p_recipient,c.student_id) ORDER BY id FOR SHARE;
 IF p_role='parent' THEN
  PERFORM 1 FROM public.parent_links WHERE id=p_link AND parent_id=p_recipient AND student_id=c.student_id FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 END IF;
 IF NOT schoolnet_private.r25_family_recipient_current(c.school_id,c.school_year_id,c.class_id,c.student_id,p_recipient,p_role,p_link) THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_r25_family_grants g WHERE g.binding_id=b.id AND g.recipient_id=p_recipient) THEN RAISE EXCEPTION 'R25_FAMILY_GRANT_EXISTS' USING ERRCODE='PT409';END IF;
 stamp:=clock_timestamp(); deadline:=least(stamp+make_interval(days=>p_days),ps.valid_until);
 IF deadline<=stamp THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 INSERT INTO schoolnet_private.school_bulletin_r25_family_grants(binding_id,recipient_id,recipient_role,parent_link_id,actor_id,reason,valid_from,valid_until)
 VALUES(b.id,p_recipient,p_role,p_link,auth.uid(),why,stamp,deadline) RETURNING id INTO result;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN result;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_family_grant(uuid,uuid,uuid,text,uuid,integer,text) FROM PUBLIC,anon,authenticated,service_role;

-- Revocation is independent of expiry, roster changes, and document state.
-- Permit emergency revocation even for an inactive school. No grant is renewed
-- or overwritten. A new specimen/explicit decision is required for regrant.
CREATE FUNCTION schoolnet_private.r25_family_revoke(p_school uuid,p_grant uuid,p_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET lock_timeout='2s' AS $f$
DECLARE g schoolnet_private.school_bulletin_r25_family_grants%ROWTYPE; z schoolnet_private.school_bulletin_r25_family_revocations%ROWTYPE; why text:=btrim(p_reason);
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.s4g6b25_session(true);
 PERFORM 1 FROM auth.users WHERE id=auth.uid() AND email_confirmed_at IS NOT NULL AND NOT coalesce(is_anonymous,false) FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM public.profiles WHERE id=auth.uid() AND role::text='admin' FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 IF why IS NULL OR char_length(why) NOT BETWEEN 5 AND 500 THEN RAISE EXCEPTION 'R25_FAMILY_GRANT_INVALID' USING ERRCODE='22023';END IF;
 PERFORM 1 FROM public.schoolnet_schools WHERE id=p_school FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 SELECT g0.* INTO g FROM schoolnet_private.school_bulletin_r25_family_grants g0 JOIN schoolnet_private.school_bulletin_publication_bindings b0 ON b0.id=g0.binding_id WHERE g0.id=p_grant AND b0.school_id=p_school;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 SELECT * INTO z FROM schoolnet_private.school_bulletin_r25_family_revocations WHERE grant_id=g.id;
 IF FOUND THEN
  IF z.actor_id IS DISTINCT FROM auth.uid() OR z.reason IS DISTINCT FROM why THEN RAISE EXCEPTION 'R25_FAMILY_REVOKED' USING ERRCODE='PT409';END IF;
  RETURN jsonb_build_object('revoked',true,'replayed',true);
 END IF;
 INSERT INTO schoolnet_private.school_bulletin_r25_family_revocations(grant_id,actor_id,reason) VALUES(g.id,auth.uid(),why);
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN jsonb_build_object('revoked',true,'replayed',false);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_family_revoke(uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;

-- One statement snapshot for publication, immutable evidence, account, school,
-- recipient link, enrollment, grant and Storage metadata. Only auth.uid().
-- Published evidence stays frozen; no recomputation as the family and no
-- dependence on a teacher's continuing appointment after publication.
-- Expiration/closure of the bounded specimen, suspension, withdrawal, removal
-- of recipient rights or link and changed storage all fail closed.
-- The point lookup joins 17 relations by immutable IDs. Preserve explicit
-- join order starting at the requested case; prevent expensive planner search
-- and JIT compilation for this small, security-sensitive read. Function-local
-- settings only: do not raise statement_timeout or change database defaults.
CREATE FUNCTION schoolnet_private.r25_family_manifest(p_case uuid,p_publication uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET join_collapse_limit=1 SET from_collapse_limit=1 SET jit=off AS $f$
 SELECT jsonb_build_object('caseId',c.id,'publicationId',e.id,'revision',b.document_revision,
 'schoolId',c.school_id,'schoolYearId',c.school_year_id,'classId',c.class_id,'periodId',c.period_id,
 'sourceDigest',p.source_digest,'sha256',p.pdf_sha256,'bytes',p.bytes,'fingerprint',p.object_fingerprint,
 'schoolName',school.name,'schoolYearName',yr.name,'className',klass.name,'periodName',gp.name,
 'studentName',child.full_name,'publishedAt',e.created_at,'specimenOnly',true)
 FROM schoolnet_private.school_bulletin_v2_cases c
 JOIN schoolnet_private.school_bulletin_publication_bindings b ON b.case_id=c.id AND b.school_id=c.school_id AND b.case_version=c.row_version AND b.document_revision=c.document_revision AND b.snapshot_id=c.snapshot_id AND b.requester_id=c.requester_id AND b.approver_id=c.approver_id
 JOIN schoolnet_private.school_bulletin_r25_pedagogical_scopes ps ON ps.id=c.r25_scope_id AND ps.school_id=c.school_id AND ps.configuration_id=b.configuration_id AND ps.school_year_id=c.school_year_id AND ps.class_id=c.class_id AND ps.period_id=c.period_id AND ps.student_id=c.student_id AND ps.teacher_id=c.requester_id AND ps.approver_id=c.approver_id AND ps.valid_from<=statement_timestamp() AND ps.valid_until>statement_timestamp()
 JOIN schoolnet_private.school_bulletin_publication_config_versions cv ON cv.id=b.configuration_id AND cv.school_id=b.school_id AND schoolnet_private.r25_actor_matrix(cv.mode,b.requester_id,b.approver_id,b.authorizer_id,b.publisher_id)
 JOIN schoolnet_private.school_bulletin_r25_family_grants g ON g.binding_id=b.id AND g.recipient_id=auth.uid() AND g.valid_from<=statement_timestamp() AND g.valid_until>statement_timestamp() AND g.valid_until<=ps.valid_until
 JOIN public.schoolnet_schools school ON school.id=c.school_id AND school.status='active'
 JOIN public.school_years yr ON yr.id=c.school_year_id
 JOIN public.classes klass ON klass.id=c.class_id AND klass.school_id=c.school_id AND klass.school_year_id=c.school_year_id AND klass.learning_context='school'
 JOIN schoolnet_private.school_grading_periods gp ON gp.id=c.period_id AND gp.school_id=c.school_id AND gp.school_year_id=c.school_year_id
 JOIN public.profiles child ON child.id=c.student_id AND child.role::text='student'
 JOIN schoolnet_private.school_bulletin_publication_final_events e ON e.binding_id=b.id AND e.id=p_publication AND e.action='published' AND e.actor_id=b.approver_id
 JOIN schoolnet_private.school_bulletin_publication_pending_events p ON p.id=e.request_id AND p.binding_id=b.id AND p.action='request' AND p.actor_id=b.publisher_id
 JOIN schoolnet_private.school_bulletin_publication_pending_events au ON au.id=p.previous_event_id AND au.binding_id=b.id AND au.action='authorize' AND au.actor_id=b.authorizer_id AND au.sequence_no+1=p.sequence_no AND (au.artifact_id,au.visa_id,au.pdf_sha256,au.bytes,au.source_digest,au.object_fingerprint)=(p.artifact_id,p.visa_id,p.pdf_sha256,p.bytes,p.source_digest,p.object_fingerprint)
 JOIN schoolnet_private.school_bulletin_publication_windows win ON win.binding_id=b.id AND p.created_at>=win.valid_from AND e.created_at<=win.valid_until AND win.valid_until<=ps.valid_until
 JOIN schoolnet_private.school_bulletin_publication_receipts rr ON rr.id=e.receipt_id AND rr.binding_id=b.id AND rr.request_id=p.id AND rr.actor_id=e.actor_id AND rr.operation_key=e.operation_key AND rr.pdf_sha256=p.pdf_sha256 AND rr.bytes=p.bytes AND rr.created_at>=p.created_at AND e.created_at>=rr.created_at AND e.created_at<=rr.expires_at AND e.created_at<=p.expires_at
 JOIN schoolnet_private.school_bulletin_v2_snapshots snap ON snap.id=c.snapshot_id AND snap.school_id=c.school_id AND snap.r25_scope_id=ps.id AND snap.school_year_id=c.school_year_id AND snap.class_id=c.class_id AND snap.period_id=c.period_id AND snap.student_id=c.student_id AND snap.document_revision=b.document_revision AND snap.source_digest=p.source_digest AND snap.source_digest=encode(sha256(convert_to(snap.source_projection::text,'UTF8')),'hex') AND snap.source_projection->'professional'->>'format'='SCHOOLNET_PROFESSIONAL_A4_V1' AND snap.source_projection->'professional'->'pilotOnly'='true'::jsonb
 JOIN schoolnet_private.school_bulletin_v2_pdf_artifacts a ON a.id=p.artifact_id AND a.r25_scope_id=ps.id AND a.case_id=c.id AND a.school_id=c.school_id AND a.snapshot_id=snap.id AND a.document_revision=b.document_revision AND a.prepared_case_version=b.case_version AND a.prepared_by=b.approver_id AND a.status='prepared' AND a.bucket_id='schoolnet-v2-pilot-private-pdf' AND (a.pdf_sha256,a.bytes,a.source_digest,a.object_fingerprint)=(p.pdf_sha256,p.bytes,p.source_digest,p.object_fingerprint)
 JOIN schoolnet_private.school_bulletin_v2_pilot_visas v ON v.id=p.visa_id AND v.r25_scope_id=ps.id AND v.artifact_id=a.id AND v.actor_id=b.approver_id AND v.case_version=b.case_version AND v.pdf_sha256=p.pdf_sha256
 WHERE c.id=p_case AND c.state='approved'
 AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_r25_family_revocations z WHERE z.grant_id=g.id)
 AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_r25_scope_closures z WHERE z.scope_id=ps.id)
 AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events x WHERE x.binding_id=b.id AND x.action='withdrawn')
 AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_pending_events x WHERE x.binding_id=b.id AND x.sequence_no>p.sequence_no)
 AND cv.id=(SELECT x.id FROM schoolnet_private.school_bulletin_publication_config_versions x WHERE x.school_id=c.school_id ORDER BY x.version DESC LIMIT 1)
 AND schoolnet_private.r25_family_recipient_current(c.school_id,c.school_year_id,c.class_id,c.student_id,g.recipient_id,g.recipient_role,g.parent_link_id)
 AND a.object_path=schoolnet_private.r25_pdf_path(c,p.source_digest,p.pdf_sha256)
 AND schoolnet_private.s4g6b_object_fingerprint(a.object_path,a.bytes)=p.object_fingerprint;
$f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_family_manifest(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- The eventual gateway calls this with the ORIGINAL caller JWT, both before
-- and after object I/O. No URL or Storage path returned to the client.
CREATE FUNCTION schoolnet_private.r25_family_download_proof(p_case uuid,p_publication uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE proof jsonb;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 proof:=schoolnet_private.r25_family_manifest(p_case,p_publication);
 IF proof IS NULL THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN proof-ARRAY['schoolName','schoolYearName','className','periodName','studentName','publishedAt'];
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_family_download_proof(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_family_list()
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE result jsonb; who uuid:=auth.uid();
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 IF NOT EXISTS(SELECT 1 FROM public.profiles p JOIN auth.users u ON u.id=p.id WHERE p.id=who AND p.role::text IN ('parent','student') AND u.deleted_at IS NULL AND (u.banned_until IS NULL OR u.banned_until<clock_timestamp()) AND NOT coalesce(u.is_anonymous,false) AND u.email_confirmed_at IS NOT NULL) THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 -- A materialized result prevents expansion of the expensive manifest call
 -- into the NULL filter, aggregate sort keys and aggregate argument. Exactly
 -- the same caller-specific candidates and predicates; one proof per row.
 WITH manifests AS MATERIALIZED (
  SELECT schoolnet_private.r25_family_manifest(b.case_id,e.id) AS j
  FROM schoolnet_private.school_bulletin_r25_family_grants g
  JOIN schoolnet_private.school_bulletin_publication_bindings b ON b.id=g.binding_id
  JOIN schoolnet_private.school_bulletin_publication_final_events e ON e.binding_id=b.id AND e.action='published'
  WHERE g.recipient_id=who AND g.valid_until>statement_timestamp()
  AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_r25_family_revocations z WHERE z.grant_id=g.id)
 )
 SELECT coalesce(jsonb_agg(j ORDER BY j->>'publishedAt' DESC,j->>'caseId'),'[]'::jsonb) INTO result
 FROM manifests WHERE j IS NOT NULL;
 PERFORM schoolnet_private.s4g6b25_session(false);
 -- Family screen only needs safe labels and document reference, not digests or scope identifiers.
 RETURN coalesce((SELECT jsonb_agg(j-ARRAY['schoolId','schoolYearId','classId','periodId','sourceDigest','sha256','fingerprint'] ORDER BY j->>'publishedAt' DESC,j->>'caseId') FROM jsonb_array_elements(result) j),'[]'::jsonb);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_family_list() FROM PUBLIC,anon,authenticated,service_role;

-- Internal post-I/O check. Gateway must compare with its pre-I/O proof,
-- verify bytes itself, then respond private/no-store; never return bytes
-- from SQL or expose the service key. No API or Edge is installed here.
CREATE FUNCTION schoolnet_private.r25_family_verify_bytes(p_case uuid,p_publication uuid,p_before jsonb,p_content bytea)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE current_proof jsonb;
BEGIN
 current_proof:=schoolnet_private.r25_family_download_proof(p_case,p_publication);
 IF p_before IS DISTINCT FROM current_proof OR NOT schoolnet_private.s4g6c_verify_pdf_bytes(p_content,(current_proof->>'bytes')::integer,current_proof->>'sha256') THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 RETURN current_proof;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_family_verify_bytes(uuid,uuid,jsonb,bytea) FROM PUBLIC,anon,authenticated,service_role;
COMMIT;
