
-- S4-G.5-A: exact approved pedagogical snapshot for the existing trusted local PDF worker.
-- No new public RPC, no migration and no publication/visa.
DO $guard$
BEGIN
 IF to_regprocedure('schoolnet_private.s4g4b_live_source(uuid,uuid,uuid,uuid)') IS NULL
 OR to_regclass('schoolnet_private.school_bulletin_v2_pdf_artifacts') IS NULL
 OR (SELECT count(*) FROM public.schoolnet_schools)<>2
 OR NOT EXISTS(SELECT 1 FROM public.schoolnet_schools WHERE id='00000000-0000-4000-8000-000000000010')
 OR NOT EXISTS(SELECT 1 FROM public.schoolnet_schools WHERE id='00000000-0000-4000-8000-000000000011')
 OR (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_cases)<>0
 THEN RAISE EXCEPTION 'S4G5A_FRESH_DISPOSABLE_ONLY'; END IF;
END $guard$;
CREATE FUNCTION schoolnet_private.s4g5a_approved_source(p_case uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; s schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE; live jsonb;
BEGIN
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case;
 IF NOT FOUND OR c.state NOT IN ('approved','authorized_for_publication') OR auth.uid() IS NULL
 OR c.requester_id IS NULL OR c.requester_id=c.approver_id OR public.get_my_role()::text IS DISTINCT FROM 'school_admin'
 THEN RAISE EXCEPTION 'S4G5A_APPROVAL_REQUIRED' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.c3c3_require_school_admin(c.school_id);
 IF NOT EXISTS(SELECT 1 FROM public.profiles pr
 JOIN public.schoolnet_school_memberships m ON m.user_id=pr.id AND m.school_id=c.school_id
 WHERE pr.id=c.approver_id AND pr.role::text='school_admin' AND m.member_role='school_admin'
 AND m.status='active' AND m.revoked_at IS NULL)
 OR NOT schoolnet_private.s4g4b_has_grant(c.school_id,c.approver_id,'decide')
 OR NOT schoolnet_private.s4g4b_has_grant(c.school_id,c.requester_id,'submit')
 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events e
 WHERE e.case_id=c.id AND e.school_id=c.school_id AND e.actor_id=c.approver_id AND e.action='approval_granted' AND e.to_version=c.row_version-CASE WHEN c.state='authorized_for_publication' THEN 1 ELSE 0 END)
 THEN RAISE EXCEPTION 'S4G5A_APPROVAL_REVOKED' USING ERRCODE='42501';END IF;
 s:=schoolnet_private.s4g4b_current_snapshot(c);
 IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_class_principal_mandates d
 WHERE d.id::text=s.source_projection->>'principalMandateId' AND d.teacher_id=c.requester_id
 AND d.school_id=c.school_id AND d.class_id=c.class_id AND d.school_year_id=c.school_year_id
 AND schoolnet_private.s4g1_principal_effective(d.id))
 THEN RAISE EXCEPTION 'S4G5A_MANDATE_REVOKED' USING ERRCODE='42501';END IF;
 live:=schoolnet_private.s4g4b_live_source(c.school_id,c.period_id,c.class_id,c.student_id);
 IF encode(sha256(convert_to(live::text,'UTF8')),'hex') IS DISTINCT FROM s.source_digest
 THEN RAISE EXCEPTION 'S4G5A_OBSOLETE_SOURCE' USING ERRCODE='42501';END IF;
 RETURN jsonb_build_object('caseId',c.id,'schoolId',c.school_id,'schoolYearId',c.school_year_id,'classId',c.class_id,
 'periodId',c.period_id,'studentId',c.student_id,'snapshotId',s.id,'documentRevision',c.document_revision,
 'sourceDigest',s.source_digest,'projection',s.source_projection,'caseState',c.state);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g5a_approved_source(uuid) FROM PUBLIC,anon,authenticated,service_role;
-- Preserve the original owner-only worker identity check.
CREATE FUNCTION schoolnet_private.s4g5a_pdf_source(p_case uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_cases c WHERE c.id=p_case AND c.approver_id=auth.uid() AND c.state='approved')
 THEN RAISE EXCEPTION 'S4G5A_APPROVAL_REQUIRED' USING ERRCODE='42501';END IF;
 RETURN schoolnet_private.s4g5a_approved_source(p_case);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g5a_pdf_source(uuid) FROM PUBLIC,anon,authenticated,service_role;
-- Worker already downloaded and hashed the exact private object. Before recording
-- its immutable manifest, re-read the approved source, scope and live mandates.
-- The lock serializes case transitions; source-wide publication atomicity is
-- still a separate requirement, not asserted by this preparation step.
CREATE FUNCTION schoolnet_private.s4g5a_register_pdf(p_case uuid,p_snapshot uuid,p_revision integer,p_source text,p_pdf text,p_bytes integer,p_path text)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; expected jsonb; path_expected text; artifact_id uuid;
BEGIN
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case;
 IF NOT FOUND THEN RAISE EXCEPTION 'S4G5A_CASE_REQUIRED' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM public.classes WHERE id=c.class_id FOR UPDATE;
 SELECT * INTO STRICT c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case FOR UPDATE;
 expected:=schoolnet_private.s4g5a_pdf_source(p_case);
 IF expected->>'snapshotId' IS DISTINCT FROM p_snapshot::text OR expected->>'documentRevision' IS DISTINCT FROM p_revision::text
 OR expected->>'sourceDigest' IS DISTINCT FROM p_source OR p_pdf IS NULL OR p_pdf !~ '^[0-9a-f]{64}$'
 OR p_bytes IS NULL OR p_bytes NOT BETWEEN 500 AND 1048576
 THEN RAISE EXCEPTION 'S4G5A_MANIFEST_MISMATCH' USING ERRCODE='42501';END IF;
 path_expected:=concat_ws('/',c.school_id,c.school_year_id,c.class_id,c.period_id,c.id,'revision-'||p_revision||'-'||p_source||'-'||p_pdf||'.pdf');
 IF p_path IS DISTINCT FROM path_expected OR NOT EXISTS(SELECT 1 FROM storage.objects o JOIN storage.buckets b ON b.id=o.bucket_id
 WHERE o.bucket_id='schoolnet-v8-s4d6-private-lab' AND o.name=p_path AND b.public=false)
 THEN RAISE EXCEPTION 'S4G5A_PRIVATE_OBJECT_REQUIRED' USING ERRCODE='42501';END IF;
 INSERT INTO schoolnet_private.school_bulletin_v2_pdf_artifacts(school_id,case_id,snapshot_id,document_revision,bucket_id,object_path,pdf_sha256,source_digest,bytes)
 VALUES(c.school_id,c.id,p_snapshot,p_revision,'schoolnet-v8-s4d6-private-lab',p_path,p_pdf,p_source,p_bytes)
 RETURNING id INTO artifact_id;
 RETURN artifact_id;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g5a_register_pdf(uuid,uuid,integer,text,text,integer,text) FROM PUBLIC,anon,authenticated,service_role;
SELECT 'S4G5A_PRIVATE_WORKER_READY' AS verdict;
