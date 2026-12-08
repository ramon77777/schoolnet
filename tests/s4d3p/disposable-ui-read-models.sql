-- SCHOOLNET V8 / S4-D.8 — disposable lab read models for UI.
-- NOT a production migration; no RLS shortcuts and no Storage paths exposed.
DO $preflight$
BEGIN
 IF to_regprocedure('public.schoolnet_v8_s4d7_read_document(uuid)') IS NULL
 OR to_regprocedure('public.schoolnet_v8_s4d7_publication_transition(uuid,text,integer,text,text)') IS NULL
 OR to_regclass('public.parent_links') IS NULL
 OR to_regclass('schoolnet_private.school_bulletin_v2_pdf_artifacts') IS NULL
 OR to_regprocedure('public.schoolnet_v8_s4d8_my_documents()') IS NOT NULL
 OR to_regprocedure('public.schoolnet_v8_s4d8_admin_controls(uuid)') IS NOT NULL
 OR (SELECT count(*) FROM public.schoolnet_schools)<>2
 OR (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_cases)<>0
 THEN RAISE EXCEPTION 'S4D8_FRESH_DISPOSABLE_PUBLICATION_LAB_REQUIRED'; END IF;
END $preflight$;

-- Read-only indexed listing. The underlying document RPC S4-D.7 remains
-- the mandatory authorization for each actual PDF byte download.
-- Neither profiles.child_ids nor any Storage object path is used here.
CREATE FUNCTION public.schoolnet_v8_s4d8_my_documents()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog
AS $list$
DECLARE
 v_actor uuid:=auth.uid();
 v_role text;
 v_documents jsonb;
BEGIN
 IF v_actor IS NULL THEN
  RAISE EXCEPTION 'S4D8_AUTH_REQUIRED' USING ERRCODE='42501';
 END IF;
 SELECT p.role::text INTO v_role
 FROM public.profiles p WHERE p.id=v_actor;
 IF v_role NOT IN ('student','parent') OR v_role IS NULL THEN
  RAISE EXCEPTION 'S4D8_STUDENT_OR_PARENT_ONLY' USING ERRCODE='42501';
 END IF;

 SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'caseId',c.id,
    'studentId',c.student_id,
    'studentName',coalesce(child.full_name,'Élève'),
    'schoolId',c.school_id,
    'schoolYearId',c.school_year_id,
    'classId',c.class_id,
    'periodId',c.period_id,
    'documentRevision',c.document_revision,
    'documentStatus','published',
    'publishedAt',pub.published_at,
    'pdfSha256',artifact.pdf_sha256,
    'bytes',artifact.bytes
  ) ORDER BY pub.published_at DESC,c.id),'[]'::jsonb)
 INTO v_documents
 FROM schoolnet_private.school_bulletin_v2_cases c
 JOIN schoolnet_private.school_bulletin_v2_publications pub
  ON pub.school_id=c.school_id AND pub.case_id=c.id
   AND pub.withdrawn_at IS NULL
 JOIN schoolnet_private.school_bulletin_v2_pdf_artifacts artifact
  ON artifact.school_id=c.school_id AND artifact.case_id=c.id
   AND artifact.snapshot_id=c.snapshot_id
   AND artifact.document_revision=c.document_revision
   AND artifact.object_path=pub.artifact_ref
   AND artifact.pdf_sha256=pub.artifact_digest
   AND artifact.status='prepared'
 JOIN public.profiles child
  ON child.id=c.student_id AND child.role::text='student'
 JOIN public.schoolnet_schools sch
  ON sch.id=c.school_id AND sch.status='active'
 JOIN public.schoolnet_school_memberships m
  ON m.school_id=c.school_id AND m.user_id=c.student_id
   AND m.member_role='student' AND m.status='active' AND m.revoked_at IS NULL
 JOIN public.schoolnet_school_student_class_assignments assignment
  ON assignment.school_id=c.school_id AND assignment.school_year_id=c.school_year_id
   AND assignment.class_id=c.class_id AND assignment.student_id=c.student_id
   AND assignment.status='active' AND assignment.revoked_at IS NULL
 JOIN public.classes cl ON cl.id=c.class_id AND cl.school_id=c.school_id
 WHERE c.state='published' AND (
  (v_role='student' AND c.student_id=v_actor)
  OR
  (v_role='parent' AND EXISTS(
    SELECT 1 FROM public.parent_links family
    WHERE family.parent_id=v_actor AND family.student_id=c.student_id
  ))
 );
 RETURN jsonb_build_object('viewerRole',v_role,'documents',v_documents);
END
$list$;
REVOKE ALL ON FUNCTION public.schoolnet_v8_s4d8_my_documents()
 FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.schoolnet_v8_s4d8_my_documents()
 TO authenticated;

-- Administrative readiness display only. Re-uses S4-D.7 for actual writes;
-- its flags never authorize by themselves and no object path escapes.
CREATE FUNCTION public.schoolnet_v8_s4d8_admin_controls(p_case_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog
AS $admin$
DECLARE
 v_actor uuid:=auth.uid();
 v_case schoolnet_private.school_bulletin_v2_cases%ROWTYPE;
 v_execute boolean;
 v_withdraw boolean;
 v_prepared boolean;
 v_published_at timestamptz;
 v_withdrawn_at timestamptz;
BEGIN
 IF v_actor IS NULL OR p_case_id IS NULL
 THEN RAISE EXCEPTION 'S4D8_ADMIN_ACCESS_DENIED' USING ERRCODE='42501'; END IF;
 SELECT * INTO v_case
 FROM schoolnet_private.school_bulletin_v2_cases c WHERE c.id=p_case_id;
 IF NOT FOUND THEN
  RAISE EXCEPTION 'S4D8_ADMIN_ACCESS_DENIED' USING ERRCODE='42501';
 END IF;
 IF NOT EXISTS(
  SELECT 1 FROM public.profiles p
  JOIN public.schoolnet_school_memberships m ON m.user_id=p.id
  JOIN public.schoolnet_schools sch ON sch.id=m.school_id
  WHERE p.id=v_actor AND p.role::text='school_admin'
   AND m.school_id=v_case.school_id AND m.member_role='school_admin'
   AND m.status='active' AND m.revoked_at IS NULL AND sch.status='active'
 ) OR NOT EXISTS(
  SELECT 1 FROM schoolnet_private.school_bulletin_v2_grants g
  WHERE g.school_id=v_case.school_id AND g.user_id=v_actor
   AND g.capability IN ('submit','decide','authorize_publication',
                       'execute_publication','withdraw')
   AND g.mandate_verified AND g.revoked_at IS NULL
   AND g.valid_from<=now() AND g.valid_until>now()
 ) THEN
  RAISE EXCEPTION 'S4D8_ADMIN_ACCESS_DENIED' USING ERRCODE='42501';
 END IF;

 SELECT EXISTS(
  SELECT 1 FROM schoolnet_private.school_bulletin_v2_grants g
  WHERE g.school_id=v_case.school_id AND g.user_id=v_actor
   AND g.capability='execute_publication'
   AND g.mandate_verified AND g.revoked_at IS NULL
   AND g.valid_from<=now() AND g.valid_until>now()
 ) INTO v_execute;
 SELECT EXISTS(
  SELECT 1 FROM schoolnet_private.school_bulletin_v2_grants g
  WHERE g.school_id=v_case.school_id AND g.user_id=v_actor
   AND g.capability='withdraw'
   AND g.mandate_verified AND g.revoked_at IS NULL
   AND g.valid_from<=now() AND g.valid_until>now()
 ) INTO v_withdraw;
 SELECT EXISTS(
  SELECT 1 FROM schoolnet_private.school_bulletin_v2_pdf_artifacts a
  JOIN storage.buckets bucket ON bucket.id=a.bucket_id AND bucket.public=false
  JOIN storage.objects object ON object.bucket_id=a.bucket_id
   AND object.name=a.object_path
  WHERE a.school_id=v_case.school_id AND a.case_id=v_case.id
   AND a.snapshot_id=v_case.snapshot_id
   AND a.document_revision=v_case.document_revision
   AND a.status='prepared'
   AND a.source_digest=(
    SELECT s.source_digest FROM schoolnet_private.school_bulletin_v2_snapshots s
    WHERE s.id=v_case.snapshot_id AND s.school_id=v_case.school_id
   )
 ) INTO v_prepared;
 SELECT p.published_at,p.withdrawn_at INTO v_published_at,v_withdrawn_at
 FROM schoolnet_private.school_bulletin_v2_publications p
 WHERE p.case_id=v_case.id AND p.school_id=v_case.school_id;

 RETURN jsonb_build_object(
   'caseId',v_case.id,'schoolId',v_case.school_id,
   'state',v_case.state,'version',v_case.row_version,
   'documentRevision',v_case.document_revision,
   'pdfPrepared',v_prepared,
   'canPrepare',v_execute AND v_case.state='authorized_for_publication',
   'canPublish',v_execute AND v_prepared
      AND v_case.state='authorized_for_publication',
   'canWithdraw',v_withdraw AND v_case.state='published',
   'publishedAt',v_published_at,'withdrawnAt',v_withdrawn_at
 );
END
$admin$;
REVOKE ALL ON FUNCTION public.schoolnet_v8_s4d8_admin_controls(uuid)
 FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.schoolnet_v8_s4d8_admin_controls(uuid)
 TO authenticated;

SELECT 'S4D8_DISPOSABLE_UI_READ_MODELS_READY' AS verdict;
