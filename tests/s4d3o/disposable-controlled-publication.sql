-- SCHOOLNET V8 S4-D.7 — publication/withdrawal/reader in DISPOSABLE LAB ONLY.
-- Explicitly NOT a production migration; no V1 reports, no hosted writes.
DO $preflight$
BEGIN
 IF to_regprocedure('auth.uid()') IS NULL
 OR to_regprocedure('public.schoolnet_bulletin_v2_prototype_transition(uuid,text,integer,text,text)') IS NULL
 OR to_regprocedure('public.schoolnet_bulletin_v2_prototype_restart_revision(uuid,integer,text)') IS NULL
 OR to_regclass('storage.objects') IS NULL
 OR to_regclass('schoolnet_private.school_bulletin_v2_pdf_artifacts') IS NULL
 OR to_regclass('public.parent_links') IS NOT NULL
 OR to_regprocedure('public.schoolnet_v8_s4d7_publication_transition(uuid,text,integer,text,text)') IS NOT NULL
 OR (SELECT count(*) FROM public.schoolnet_schools)<>2
 OR (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_cases)<>0
 THEN RAISE EXCEPTION 'S4D7_DISPOSABLE_STORAGE_LAB_REQUIRED'; END IF;
END $preflight$;

-- Mirrors SCHOOLNET's verified relation, never profiles.child_ids.
-- Fixture only; production parent_links schema and governance are unchanged.
CREATE TABLE public.parent_links (
 parent_id uuid NOT NULL REFERENCES public.profiles(id),
 student_id uuid NOT NULL REFERENCES public.profiles(id),
 CONSTRAINT parent_links_unique UNIQUE(parent_id,student_id)
);
ALTER TABLE public.parent_links ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.parent_links FROM PUBLIC,anon,authenticated;

-- Prevent alteration of publication identity; only first withdrawal timestamp
-- may be set, in the same transaction as the immutable event.
CREATE FUNCTION schoolnet_private.s4d7_publication_update_guard() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog
AS $guard$
BEGIN
 IF TG_OP='DELETE'
 OR OLD.withdrawn_at IS NOT NULL
 OR NEW.withdrawn_at IS NULL
 OR ROW(OLD.id,OLD.school_id,OLD.case_id,OLD.artifact_ref,OLD.artifact_digest,OLD.published_at)
    IS DISTINCT FROM
    ROW(NEW.id,NEW.school_id,NEW.case_id,NEW.artifact_ref,NEW.artifact_digest,NEW.published_at)
 THEN
  RAISE EXCEPTION 'S4D7_PUBLICATION_HISTORY_IMMUTABLE' USING ERRCODE='42501';
 END IF;
 RETURN NEW;
END $guard$;
REVOKE ALL ON FUNCTION schoolnet_private.s4d7_publication_update_guard() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER s4d7_publication_guard
 BEFORE UPDATE OR DELETE ON schoolnet_private.school_bulletin_v2_publications
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4d7_publication_update_guard();

-- Document is emitted only after distinct approval and publication authorization.
-- This RPC may NOT be called without a live, verified capability.
CREATE FUNCTION public.schoolnet_v8_s4d7_publication_transition(
 p_case_id uuid,p_action text,p_expected_version integer,
 p_idempotency_key text,p_reason text DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
 SET search_path=pg_catalog
AS $publish$
DECLARE
 v_actor uuid := auth.uid();
 v_case schoolnet_private.school_bulletin_v2_cases%ROWTYPE;
 v_snapshot schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE;
 v_pdf schoolnet_private.school_bulletin_v2_pdf_artifacts%ROWTYPE;
 v_prior schoolnet_private.school_bulletin_v2_events%ROWTYPE;
 v_publication schoolnet_private.school_bulletin_v2_publications%ROWTYPE;
 v_next text;
 v_capability text;
 v_projection jsonb;
 v_digest text;
BEGIN
 IF v_actor IS NULL OR p_case_id IS NULL
 OR p_action NOT IN ('publication_executed','publication_revoked')
 OR p_expected_version IS NULL OR p_expected_version<1
 OR p_idempotency_key IS NULL OR length(p_idempotency_key) NOT BETWEEN 8 AND 128
 THEN RAISE EXCEPTION 'S4D7_ACCESS_DENIED' USING ERRCODE='42501'; END IF;

 SELECT * INTO v_case FROM schoolnet_private.school_bulletin_v2_cases
 WHERE id=p_case_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'S4D7_ACCESS_DENIED' USING ERRCODE='42501'; END IF;
 v_capability:=CASE WHEN p_action='publication_executed'
  THEN 'execute_publication' ELSE 'withdraw' END;

 -- Enforce live school membership + explicit capability BEFORE replay checks.
 IF NOT EXISTS (
  SELECT 1 FROM public.profiles p
  JOIN public.schoolnet_school_memberships m ON m.user_id=p.id
  JOIN public.schoolnet_schools sch ON sch.id=m.school_id
  WHERE p.id=v_actor AND p.role::text='school_admin'
   AND m.school_id=v_case.school_id AND m.member_role='school_admin'
   AND m.status='active' AND m.revoked_at IS NULL AND sch.status='active'
 ) OR NOT EXISTS (
  SELECT 1 FROM schoolnet_private.school_bulletin_v2_grants g
  WHERE g.school_id=v_case.school_id AND g.user_id=v_actor
   AND g.capability=v_capability AND g.mandate_verified
   AND g.revoked_at IS NULL AND g.valid_from<=now() AND g.valid_until>now()
 ) THEN RAISE EXCEPTION 'S4D7_MANDATE_REQUIRED' USING ERRCODE='42501'; END IF;

 SELECT * INTO v_prior FROM schoolnet_private.school_bulletin_v2_events
 WHERE case_id=v_case.id AND idempotency_key=p_idempotency_key;
 IF FOUND THEN
  IF v_prior.actor_id<>v_actor OR v_prior.action<>p_action
   OR v_prior.from_version<>p_expected_version
  THEN RAISE EXCEPTION 'S4D7_IDEMPOTENCY_CONFLICT' USING ERRCODE='42501'; END IF;
  RETURN jsonb_build_object('caseId',v_case.id,'state',v_prior.to_state,
   'version',v_prior.to_version,'replayed',true);
 END IF;
 IF v_case.row_version<>p_expected_version
 THEN RAISE EXCEPTION 'S4D7_STALE_VERSION' USING ERRCODE='PT409'; END IF;

 IF p_action='publication_executed' THEN
  v_next:='published';
  IF v_case.state<>'authorized_for_publication'
   OR v_case.requester_id IS NULL OR v_case.approver_id IS NULL
   OR v_case.publication_authorizer_id IS NULL
   OR v_case.requester_id=v_case.approver_id
   OR EXISTS (SELECT 1 FROM schoolnet_private.school_bulletin_v2_publications
              WHERE school_id=v_case.school_id AND case_id=v_case.id)
  THEN RAISE EXCEPTION 'S4D7_SEPARATION_OR_STATE' USING ERRCODE='42501'; END IF;
  -- Review/authorization mandates must still be valid at publication time.
  IF NOT EXISTS (
    SELECT 1 FROM public.schoolnet_school_memberships m
    JOIN schoolnet_private.school_bulletin_v2_grants g
      ON g.school_id=m.school_id AND g.user_id=m.user_id
    WHERE m.school_id=v_case.school_id AND m.user_id=v_case.approver_id
     AND m.member_role='school_admin' AND m.status='active' AND m.revoked_at IS NULL
     AND g.capability='decide' AND g.mandate_verified
     AND g.revoked_at IS NULL AND g.valid_from<=now() AND g.valid_until>now()
  ) OR NOT EXISTS (
    SELECT 1 FROM public.schoolnet_school_memberships m
    JOIN schoolnet_private.school_bulletin_v2_grants g
      ON g.school_id=m.school_id AND g.user_id=m.user_id
    WHERE m.school_id=v_case.school_id
     AND m.user_id=v_case.publication_authorizer_id
     AND m.member_role='school_admin' AND m.status='active' AND m.revoked_at IS NULL
     AND g.capability='authorize_publication' AND g.mandate_verified
     AND g.revoked_at IS NULL AND g.valid_from<=now() AND g.valid_until>now()
  ) THEN RAISE EXCEPTION 'S4D7_PREVIOUS_AUTHORITY_REVOKED' USING ERRCODE='42501'; END IF;

  SELECT * INTO v_snapshot FROM schoolnet_private.school_bulletin_v2_snapshots s
  WHERE s.school_id=v_case.school_id AND s.id=v_case.snapshot_id
   AND s.document_revision=v_case.document_revision
   AND s.school_year_id=v_case.school_year_id AND s.class_id=v_case.class_id
   AND s.period_id=v_case.period_id AND s.student_id=v_case.student_id;
  IF NOT FOUND OR NOT EXISTS(
    SELECT 1 FROM schoolnet_private.school_bulletin_v2_policy_versions pol
    WHERE pol.id=v_snapshot.policy_id AND pol.school_id=v_case.school_id
     AND pol.status='approved' AND pol.required_fields='[]'::jsonb
  ) THEN RAISE EXCEPTION 'S4D7_SNAPSHOT_POLICY_INVALID' USING ERRCODE='42501'; END IF;

  v_projection:=schoolnet_private.school_report_card_preview(
    v_case.school_id,v_case.period_id,v_case.class_id,v_case.student_id);
  v_digest:=encode(sha256(convert_to(v_projection::text,'UTF8')),'hex');
  IF v_digest IS DISTINCT FROM v_snapshot.source_digest
   OR v_projection->>'state'<>'ready'
   OR v_projection->'averageOn20'='null'::jsonb
  THEN RAISE EXCEPTION 'S4D7_SOURCE_OBSOLETE' USING ERRCODE='42501'; END IF;

  SELECT * INTO v_pdf FROM schoolnet_private.school_bulletin_v2_pdf_artifacts a
  WHERE a.school_id=v_case.school_id AND a.case_id=v_case.id
   AND a.snapshot_id=v_snapshot.id AND a.document_revision=v_case.document_revision
   AND a.status='prepared' AND a.source_digest=v_snapshot.source_digest;
  IF NOT FOUND OR NOT EXISTS(
   SELECT 1 FROM storage.buckets b
   JOIN storage.objects o ON o.bucket_id=b.id
   WHERE b.id=v_pdf.bucket_id AND b.public=false AND o.name=v_pdf.object_path
     AND b.id='schoolnet-v8-s4d6-private-lab'
  ) THEN RAISE EXCEPTION 'S4D7_PRIVATE_PDF_MISSING' USING ERRCODE='42501'; END IF;
  -- Only this state transition creates the publication marker.
  INSERT INTO schoolnet_private.school_bulletin_v2_publications(
   school_id,case_id,artifact_ref,artifact_digest
  ) VALUES (v_case.school_id,v_case.id,v_pdf.object_path,v_pdf.pdf_sha256);

 ELSE
  v_next:='withdrawn';
  IF v_case.state<>'published' OR p_reason IS NULL
   OR length(btrim(p_reason)) NOT BETWEEN 5 AND 2000
  THEN RAISE EXCEPTION 'S4D7_WITHDRAW_REASON_OR_STATE' USING ERRCODE='42501'; END IF;
  SELECT * INTO v_publication FROM schoolnet_private.school_bulletin_v2_publications
  WHERE school_id=v_case.school_id AND case_id=v_case.id FOR UPDATE;
  IF NOT FOUND OR v_publication.withdrawn_at IS NOT NULL
  THEN RAISE EXCEPTION 'S4D7_NOT_LIVE_PUBLICATION' USING ERRCODE='42501'; END IF;
  UPDATE schoolnet_private.school_bulletin_v2_publications
   SET withdrawn_at=now() WHERE id=v_publication.id;
 END IF;

 UPDATE schoolnet_private.school_bulletin_v2_cases
 SET state=v_next,row_version=row_version+1,updated_at=now()
 WHERE id=v_case.id;
 INSERT INTO schoolnet_private.school_bulletin_v2_events(
  school_id,case_id,actor_id,action,from_state,to_state,from_version,to_version,
  idempotency_key,reason
 ) VALUES (v_case.school_id,v_case.id,v_actor,p_action,v_case.state,v_next,
   v_case.row_version,v_case.row_version+1,p_idempotency_key,
   CASE WHEN p_action='publication_revoked' THEN btrim(p_reason) ELSE NULL END);
 RETURN jsonb_build_object('caseId',v_case.id,'state',v_next,
  'version',v_case.row_version+1,'replayed',false);
END
$publish$;

REVOKE ALL ON FUNCTION public.schoolnet_v8_s4d7_publication_transition(uuid,text,integer,text,text)
 FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.schoolnet_v8_s4d7_publication_transition(uuid,text,integer,text,text)
 TO authenticated;

-- Authorized family/learner read: metadata only, no underlying Storage paths
-- and NO signed URL. Must be rechecked for each subsequent file download.
CREATE FUNCTION public.schoolnet_v8_s4d7_read_document(p_case_id uuid)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path=pg_catalog
AS $read$
DECLARE
 v_actor uuid:=auth.uid();
 v_case schoolnet_private.school_bulletin_v2_cases%ROWTYPE;
 v_art schoolnet_private.school_bulletin_v2_pdf_artifacts%ROWTYPE;
BEGIN
 IF v_actor IS NULL OR p_case_id IS NULL
 THEN RAISE EXCEPTION 'S4D7_DOCUMENT_ACCESS_DENIED' USING ERRCODE='42501'; END IF;

 SELECT c.* INTO v_case FROM schoolnet_private.school_bulletin_v2_cases c
 JOIN schoolnet_private.school_bulletin_v2_publications p
  ON p.school_id=c.school_id AND p.case_id=c.id AND p.withdrawn_at IS NULL
 WHERE c.id=p_case_id AND c.state='published';
 IF NOT FOUND THEN RAISE EXCEPTION 'S4D7_DOCUMENT_ACCESS_DENIED' USING ERRCODE='42501'; END IF;

 -- All access (including parents) requires a genuinely active student-school
 -- relation for this exact class/year; child_ids is NEVER authorization.
 IF NOT EXISTS (
  SELECT 1 FROM public.profiles child
  JOIN public.schoolnet_school_memberships m ON m.user_id=child.id
  JOIN public.schoolnet_school_student_class_assignments assignment
    ON assignment.school_id=m.school_id AND assignment.student_id=m.user_id
  JOIN public.classes cl ON cl.id=assignment.class_id AND cl.school_id=m.school_id
  JOIN public.schoolnet_schools sch ON sch.id=m.school_id AND sch.status='active'
  WHERE child.id=v_case.student_id AND child.role::text='student'
   AND m.member_role='student' AND m.school_id=v_case.school_id
   AND m.status='active' AND m.revoked_at IS NULL
   AND assignment.class_id=v_case.class_id
   AND assignment.school_year_id=v_case.school_year_id
   AND assignment.status='active' AND assignment.revoked_at IS NULL
 ) THEN RAISE EXCEPTION 'S4D7_DOCUMENT_ACCESS_DENIED' USING ERRCODE='42501'; END IF;

 IF NOT (
  (v_actor=v_case.student_id AND EXISTS(
    SELECT 1 FROM public.profiles own
    WHERE own.id=v_actor AND own.role::text='student'
  ))
  OR EXISTS(
    SELECT 1 FROM public.profiles parent
    JOIN public.parent_links link ON link.parent_id=parent.id
    WHERE parent.id=v_actor AND parent.role::text='parent'
     AND link.student_id=v_case.student_id
  )
 ) THEN RAISE EXCEPTION 'S4D7_DOCUMENT_ACCESS_DENIED' USING ERRCODE='42501'; END IF;

 SELECT * INTO v_art FROM schoolnet_private.school_bulletin_v2_pdf_artifacts a
 JOIN schoolnet_private.school_bulletin_v2_publications p
  ON p.school_id=a.school_id AND p.case_id=a.case_id AND p.withdrawn_at IS NULL
  AND p.artifact_ref=a.object_path AND p.artifact_digest=a.pdf_sha256
 WHERE a.school_id=v_case.school_id AND a.case_id=v_case.id
  AND a.snapshot_id=v_case.snapshot_id AND a.document_revision=v_case.document_revision
  AND a.status='prepared';
 IF NOT FOUND THEN RAISE EXCEPTION 'S4D7_DOCUMENT_ACCESS_DENIED' USING ERRCODE='42501'; END IF;

 RETURN jsonb_build_object('caseId',v_case.id,'schoolId',v_case.school_id,
   'studentId',v_case.student_id,'documentRevision',v_case.document_revision,
   'pdfSha256',v_art.pdf_sha256,'bytes',v_art.bytes,
   'documentStatus','published','publishedAt',(
     SELECT p.published_at FROM schoolnet_private.school_bulletin_v2_publications p
     WHERE p.school_id=v_case.school_id AND p.case_id=v_case.id
   ));
END
$read$;

REVOKE ALL ON FUNCTION public.schoolnet_v8_s4d7_read_document(uuid)
 FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.schoolnet_v8_s4d7_read_document(uuid)
 TO authenticated;
SELECT 'S4D7_DISPOSABLE_PUBLICATION_AND_FAMILY_ACCESS_READY' AS verdict;
