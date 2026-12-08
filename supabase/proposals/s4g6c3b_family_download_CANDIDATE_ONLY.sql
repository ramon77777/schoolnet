-- S4-G.6-C3B CANDIDATE ONLY. Read-only family download authorization.
-- Install only with the reviewed C2/C3 stack and an authorized test-recipient roster.
-- No recipient assignment, Storage policy, public bucket, or signed link.
BEGIN;
CREATE TABLE schoolnet_private.school_bulletin_v2_family_test_access (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 school_id uuid NOT NULL CHECK(school_id='815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid),
 case_id uuid NOT NULL,
 recipient_id uuid NOT NULL REFERENCES public.profiles(id),
 recipient_role text NOT NULL CHECK(recipient_role IN ('student','parent')),
 parent_link_id uuid,
 decision_reference text NOT NULL CHECK(length(btrim(decision_reference)) BETWEEN 5 AND 200),
 valid_from timestamptz NOT NULL,
 valid_until timestamptz NOT NULL,
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 revoked_at timestamptz,
 revoke_reason text,
 CHECK((recipient_role='student' AND parent_link_id IS NULL AND recipient_id='3610b265-040c-48b8-8a52-15da7d2185be'::uuid)
 OR (recipient_role='parent' AND parent_link_id IS NOT NULL AND recipient_id NOT IN ('3610b265-040c-48b8-8a52-15da7d2185be'::uuid,'616cd60a-5d06-4451-8e85-9fcc583f2774'::uuid,'d93e36b4-c161-4855-a825-8978ecd7b744'::uuid))),
 CHECK(valid_until>valid_from AND valid_until<=valid_from+interval '30 days'),
 CHECK((revoked_at IS NULL AND revoke_reason IS NULL) OR (revoked_at IS NOT NULL AND revoked_at>=created_at AND revoke_reason IS NOT NULL AND length(btrim(revoke_reason)) BETWEEN 5 AND 2000)),
 FOREIGN KEY(school_id,case_id) REFERENCES schoolnet_private.school_bulletin_v2_cases(school_id,id)
 -- parent_link_id deliberately has no FK: deleting a real parent link must
 -- never be blocked by pilot history, and a new link has a different UUID.
);
CREATE UNIQUE INDEX s4g6c_family_test_access_once
 ON schoolnet_private.school_bulletin_v2_family_test_access(case_id,recipient_id) WHERE revoked_at IS NULL;
ALTER TABLE schoolnet_private.school_bulletin_v2_family_test_access ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE schoolnet_private.school_bulletin_v2_family_test_access FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER s4g6c_family_test_access_history BEFORE UPDATE OR DELETE ON schoolnet_private.school_bulletin_v2_family_test_access
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4g6c_mandate_revoke_only();

-- Necessary private-table lookup: the browser receives only an authorized
-- manifest, not an object URL, raw Storage path, student identity or PDF bytes.
-- The Edge gateway uses the ORIGINAL caller JWT for this RPC before and after
-- downloading; it never impersonates the parent/child with a service key.
CREATE FUNCTION schoolnet_private.s4g6c_family_download_proof(p_case uuid,p_publication uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE actor uuid:=auth.uid(); proof jsonb;
BEGIN
 IF actor IS NULL OR p_case IS NULL OR p_publication IS NULL THEN RAISE EXCEPTION 'S4G6C_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 -- One current statement snapshot across link, account, allowlist, publication,
 -- case, approved evidence and metadata. A second call is made after I/O.
 SELECT jsonb_build_object('caseId',c.id,'publicationId',e.id,'revision',e.document_revision,
 'schoolId',c.school_id,'schoolYearId',c.school_year_id,'classId',c.class_id,'periodId',c.period_id,
 'sourceDigest',e.source_digest,'sha256',e.pdf_sha256,'bytes',e.bytes,'fingerprint',e.object_fingerprint)
 INTO proof
 FROM schoolnet_private.school_bulletin_v2_cases c
 JOIN schoolnet_private.school_bulletin_v2_family_test_access g ON g.school_id=c.school_id AND g.case_id=c.id
  AND g.recipient_id=actor AND g.revoked_at IS NULL AND g.valid_from<=clock_timestamp() AND g.valid_until>clock_timestamp()
 JOIN public.profiles p ON p.id=actor AND p.role::text=g.recipient_role
 JOIN auth.users u ON u.id=actor AND u.deleted_at IS NULL AND (u.banned_until IS NULL OR u.banned_until<clock_timestamp())
 JOIN auth.users child ON child.id=c.student_id AND child.deleted_at IS NULL AND (child.banned_until IS NULL OR child.banned_until<clock_timestamp())
 JOIN public.schoolnet_schools school ON school.id=c.school_id AND school.status='active' AND school.code='SCH-000001' AND school.name='Collège Test Code Auto'
 JOIN public.classes cl ON cl.id=c.class_id AND cl.school_id=c.school_id AND cl.school_year_id=c.school_year_id AND cl.name='6e A' AND cl.learning_context='school'
 JOIN schoolnet_private.school_grading_periods gp ON gp.id=c.period_id AND gp.school_id=c.school_id AND gp.school_year_id=c.school_year_id AND gp.code='T1'
 JOIN schoolnet_private.school_bulletin_v2_publication_events e ON e.case_id=c.id AND e.school_id=c.school_id AND e.id=p_publication
  AND e.action='published_specimen' AND e.case_version=c.row_version AND e.document_revision=c.document_revision AND e.snapshot_id=c.snapshot_id
 JOIN schoolnet_private.school_bulletin_v2_publication_authorization_events au ON au.id=e.authorization_event_id AND au.case_id=c.id
  AND au.action='authorized_pending_checks' AND au.case_version=e.case_version AND au.snapshot_id=e.snapshot_id
  AND au.artifact_id=e.artifact_id AND au.visa_id=e.visa_id AND au.pdf_sha256=e.pdf_sha256
 JOIN schoolnet_private.school_bulletin_v2_publication_requests req ON req.id=e.request_id AND req.case_id=c.id
  AND req.authorization_event_id=au.id AND req.case_version=e.case_version AND req.pdf_sha256=e.pdf_sha256
 JOIN schoolnet_private.school_bulletin_v2_publication_mandates am ON am.id=au.mandate_id AND am.case_id=c.id AND am.user_id=au.actor_id AND am.capability='authorize_publication' AND am.revoked_at IS NULL
 JOIN schoolnet_private.school_bulletin_v2_publication_mandates pm ON pm.id=req.publisher_mandate_id AND pm.case_id=c.id AND pm.user_id=req.publisher_id AND pm.capability='execute_publication' AND pm.revoked_at IS NULL
 JOIN schoolnet_private.school_bulletin_v2_snapshots s ON s.id=c.snapshot_id AND s.school_id=c.school_id AND s.student_id=c.student_id
  AND s.school_year_id=c.school_year_id AND s.class_id=c.class_id AND s.period_id=c.period_id AND s.document_revision=c.document_revision
  AND s.source_digest=e.source_digest AND s.source_digest=encode(sha256(convert_to(s.source_projection::text,'UTF8')),'hex')
  AND s.source_projection->'professional'->>'format'='SCHOOLNET_PROFESSIONAL_A4_V1' AND s.source_projection->'professional'->'pilotOnly'='true'::jsonb
 JOIN schoolnet_private.school_bulletin_v2_pdf_artifacts a ON a.id=e.artifact_id AND a.case_id=c.id AND a.school_id=c.school_id
  AND a.snapshot_id=s.id AND a.document_revision=e.document_revision AND a.prepared_case_version=e.case_version AND a.prepared_by=c.approver_id
  AND a.status='prepared' AND a.bucket_id='schoolnet-v2-pilot-private-pdf'
  AND a.pdf_sha256=e.pdf_sha256 AND a.bytes=e.bytes AND a.source_digest=e.source_digest AND a.object_fingerprint=e.object_fingerprint
 JOIN schoolnet_private.school_bulletin_v2_pilot_visas v ON v.id=e.visa_id AND v.artifact_id=a.id AND v.actor_id=c.approver_id
  AND v.case_version=e.case_version AND v.pdf_sha256=e.pdf_sha256
 WHERE c.id=p_case AND c.state='approved' AND c.approver_id=e.actor_id
 AND c.school_id='815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid AND c.school_year_id='9583e1c8-528e-42f8-ac43-197da5a988d0'::uuid
 AND c.class_id='87c9efab-0a3d-4926-b713-cea0e35c0e32'::uuid AND c.period_id='1908827c-7349-442c-9ff8-8ff33835636e'::uuid
 AND c.student_id='3610b265-040c-48b8-8a52-15da7d2185be'::uuid
 AND req.publisher_id<>au.actor_id AND req.publisher_id<>c.approver_id AND au.actor_id<>c.approver_id
 AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_publication_events x WHERE x.case_id=c.id AND x.sequence_no>e.sequence_no)
 AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_publication_authorization_events x WHERE x.case_id=c.id AND x.sequence_no>au.sequence_no)
 AND schoolnet_private.s4g4_student_current(c.school_id,c.class_id,c.school_year_id,c.student_id)
 AND (COALESCE(child.raw_app_meta_data->'schoolnet_no_email_student','false'::jsonb)<>'true'::jsonb OR EXISTS(
  SELECT 1 FROM public.schoolnet_student_no_email_requests i WHERE i.student_auth_user_id=child.id AND i.status='enabled' AND i.activated_at IS NOT NULL))
 AND ((g.recipient_role='student' AND actor=c.student_id)
 OR (g.recipient_role='parent' AND actor<>c.student_id AND EXISTS(SELECT 1 FROM public.parent_links l WHERE l.id=g.parent_link_id AND l.parent_id=actor AND l.student_id=c.student_id)))
 -- The server can reconstruct the path from the checked manifest; never
 -- accept a path supplied by the caller, and never return an object URL.
 AND a.object_path=c.school_id::text||'/'||c.school_year_id::text||'/'||c.class_id::text||'/'||c.period_id::text||'/'||c.id::text||'/revision-'||e.document_revision::text||'-'||e.source_digest||'-'||e.pdf_sha256||'.pdf'
 AND schoolnet_private.s4g6b_object_fingerprint(a.object_path,a.bytes)=e.object_fingerprint;
 IF proof IS NULL THEN RAISE EXCEPTION 'S4G6C_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN proof;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g6c_family_download_proof(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
-- Explicit, narrow metadata-only API. No other publication function is granted.
GRANT EXECUTE ON FUNCTION schoolnet_private.s4g6c_family_download_proof(uuid,uuid) TO authenticated;
CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_family_download_proof(p_case uuid,p_publication uuid)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g6c_family_download_proof(p_case,p_publication);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_v2_pilot_family_download_proof(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.schoolnet_bulletin_v2_pilot_family_download_proof(uuid,uuid) TO authenticated;
COMMIT;
