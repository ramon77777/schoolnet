-- SCHOOLNET V8 S4-D.5: DISPOSABLE LOCAL SUPABASE ONLY.
-- Extends PR #78's validated S4-D.3k case workflow; NOT a migration.
-- Never run on hosted Supabase; no PDF, family publishing or V1 mutation.

DO $guard$
BEGIN
 IF to_regprocedure('auth.uid()') IS NULL
    OR to_regprocedure('public.schoolnet_bulletin_v2_prototype_transition(uuid,text,integer,text,text)') IS NULL
    OR to_regprocedure('public.schoolnet_bulletin_v2_prototype_case_for_student(uuid,uuid,uuid,uuid)') IS NULL
    OR to_regprocedure('public.schoolnet_bulletin_v2_prototype_restart_revision(uuid,integer,text)') IS NOT NULL
    OR to_regclass('schoolnet_private.school_bulletin_v2_snapshots') IS NULL
    OR to_regclass('schoolnet_private.school_bulletin_v2_events') IS NULL
    OR to_regclass('schoolnet_private.school_bulletin_v2_cases') IS NULL
    OR (SELECT count(*) FROM public.schoolnet_schools) <> 2
    OR (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_cases) <> 0
 THEN
   RAISE EXCEPTION 'S4D5_REQUIRES_FRESH_DISPOSABLE_S4D3L_LAB';
 END IF;
END $guard$;

-- Distinguish the optimistic-lock row version from the SCHOOL REPORT revision.
-- Existing initial snapshots have revision 1; no snapshot content is updated.
ALTER TABLE schoolnet_private.school_bulletin_v2_cases
 ADD COLUMN document_revision integer NOT NULL DEFAULT 1
 CHECK (document_revision BETWEEN 1 AND 50);

ALTER TABLE schoolnet_private.school_bulletin_v2_snapshots
 ADD COLUMN document_revision integer NOT NULL DEFAULT 1
 CHECK (document_revision BETWEEN 1 AND 50);

CREATE UNIQUE INDEX s4d5_one_snapshot_per_revision
 ON schoolnet_private.school_bulletin_v2_snapshots
 (school_id,school_year_id,class_id,period_id,student_id,document_revision);

ALTER TABLE schoolnet_private.school_bulletin_v2_events
 DROP CONSTRAINT school_bulletin_v2_events_action_check;
ALTER TABLE schoolnet_private.school_bulletin_v2_events
 ADD CONSTRAINT school_bulletin_v2_events_action_check
 CHECK (action IN (
  'case_opened','review_submitted','correction_requested','approval_refused',
  'approval_granted','publication_authorized','publication_executed',
  'publication_revoked','revision_started'
 ));

-- Deliberately new, explicit API. Does NOT alter previously verified
-- submission / maker-checker / publication-authorization transitions.
CREATE FUNCTION public.schoolnet_bulletin_v2_prototype_restart_revision(
 p_case_id uuid,p_expected_version integer,p_idempotency_key text
) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path=pg_catalog
AS $restart$
DECLARE
 v_actor uuid := auth.uid();
 v_case schoolnet_private.school_bulletin_v2_cases%ROWTYPE;
 v_old schoolnet_private.school_bulletin_v2_events%ROWTYPE;
 v_original schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE;
 v_policy schoolnet_private.school_bulletin_v2_policy_versions%ROWTYPE;
 v_projection jsonb;
 v_digest text;
 v_snapshot_id uuid;
 v_document_revision integer;
BEGIN
 IF v_actor IS NULL OR p_case_id IS NULL
    OR p_expected_version IS NULL OR p_expected_version < 1
    OR p_idempotency_key IS NULL OR length(p_idempotency_key) NOT BETWEEN 8 AND 128
 THEN
  RAISE EXCEPTION 'S4D5_ACCESS_DENIED' USING ERRCODE='42501';
 END IF;

 SELECT * INTO v_case
 FROM schoolnet_private.school_bulletin_v2_cases c
 WHERE c.id=p_case_id FOR UPDATE;
 IF NOT FOUND THEN
  RAISE EXCEPTION 'S4D5_ACCESS_DENIED' USING ERRCODE='42501';
 END IF;

 -- Check LIVE membership and a verified SUBMIT mandate on EVERY call,
 -- including a repeated idempotency key. No browser-provided identity is trusted.
 IF NOT EXISTS (
  SELECT 1 FROM public.profiles p
  JOIN public.schoolnet_school_memberships m ON m.user_id=p.id
  JOIN public.schoolnet_schools s ON s.id=m.school_id
  WHERE p.id=v_actor AND p.role::text='school_admin'
   AND m.member_role='school_admin'
   AND m.school_id=v_case.school_id
   AND m.status='active' AND m.revoked_at IS NULL
   AND s.status='active'
 ) OR NOT EXISTS (
  SELECT 1 FROM schoolnet_private.school_bulletin_v2_grants g
  WHERE g.school_id=v_case.school_id AND g.user_id=v_actor
   AND g.capability='submit' AND g.mandate_verified
   AND g.revoked_at IS NULL
   AND g.valid_from<=now() AND g.valid_until>now()
 ) THEN
  RAISE EXCEPTION 'S4D5_CAPABILITY_OR_MEMBERSHIP_REQUIRED' USING ERRCODE='42501';
 END IF;

 -- Truly idempotent retries do not create a new snapshot or event.
 SELECT * INTO v_old
 FROM schoolnet_private.school_bulletin_v2_events e
 WHERE e.case_id=v_case.id AND e.idempotency_key=p_idempotency_key;
 IF FOUND THEN
  IF v_old.actor_id<>v_actor OR v_old.action<>'revision_started'
     OR v_old.from_version<>p_expected_version
  THEN RAISE EXCEPTION 'S4D5_IDEMPOTENCY_CONFLICT' USING ERRCODE='42501'; END IF;

  SELECT count(*)::integer INTO v_document_revision
  FROM schoolnet_private.school_bulletin_v2_events e
  WHERE e.case_id=v_case.id
    AND e.action IN ('case_opened','revision_started')
    AND e.to_version<=v_old.to_version;
  RETURN jsonb_build_object(
   'caseId',v_case.id,'state','draft','version',v_old.to_version,
   'documentRevision',v_document_revision,'replayed',true
  );
 END IF;

 IF v_case.row_version<>p_expected_version THEN
  RAISE EXCEPTION 'S4D5_STALE_VERSION' USING ERRCODE='PT409';
 END IF;
 IF v_case.state NOT IN ('correction_requested','refused')
   OR v_case.document_revision>=50
 THEN
  RAISE EXCEPTION 'S4D5_RESTART_ONLY_AFTER_CORRECTION_OR_REFUSAL'
  USING ERRCODE='42501';
 END IF;

 SELECT * INTO v_original
 FROM schoolnet_private.school_bulletin_v2_snapshots s
 WHERE s.school_id=v_case.school_id AND s.id=v_case.snapshot_id;
 IF NOT FOUND OR v_original.document_revision<>v_case.document_revision
 THEN RAISE EXCEPTION 'S4D5_SNAPSHOT_INTEGRITY_FAILURE' USING ERRCODE='42501';
 END IF;

 SELECT * INTO v_policy
 FROM schoolnet_private.school_bulletin_v2_policy_versions p
 WHERE p.id=v_original.policy_id AND p.school_id=v_case.school_id
  AND p.school_year_id=v_case.school_year_id
  AND p.class_id=v_case.class_id AND p.period_id=v_case.period_id
  AND p.status='approved'
 FOR SHARE;
 IF NOT FOUND OR v_policy.required_fields<>'[]'::jsonb THEN
  RAISE EXCEPTION 'S4D5_POLICY_INVALID' USING ERRCODE='42501';
 END IF;

 -- Existing school-admin private preview revalidates JWT, tenant, period,
 -- class, enrolment, published assessment results and all coefficients.
 v_projection:=schoolnet_private.school_report_card_preview(
   v_case.school_id,v_case.period_id,v_case.class_id,v_case.student_id
 );
 IF v_projection IS NULL
    OR v_projection->>'projection'<>'schoolnet_v2_report_card_provisional_v1'
    OR v_projection->>'previewOnly'<>'true'
    OR v_projection->>'state'<>'ready'
    OR v_projection->>'schoolYearId' IS DISTINCT FROM v_case.school_year_id::text
    OR v_projection->'averageOn20' IS NULL
    OR v_projection->'averageOn20'='null'::jsonb
    OR COALESCE((v_projection->>'readySubjects')::integer,0)<1
    OR (v_projection->>'readySubjects') IS DISTINCT FROM
       (v_projection->>'expectedSubjects')
 THEN
  RAISE EXCEPTION 'S4D5_INCOMPLETE_CORRECTED_SOURCE' USING ERRCODE='42501';
 END IF;

 v_digest:=encode(sha256(convert_to(v_projection::text,'UTF8')),'hex');
 IF v_digest=v_original.source_digest THEN
  RAISE EXCEPTION 'S4D5_NO_NEW_SCHOOL_RESULTS' USING ERRCODE='PT422';
 END IF;

 v_document_revision:=v_case.document_revision+1;
 INSERT INTO schoolnet_private.school_bulletin_v2_snapshots(
   school_id,school_year_id,class_id,period_id,student_id,
   policy_id,source_projection,source_digest,document_revision
 ) VALUES (
   v_case.school_id,v_case.school_year_id,v_case.class_id,v_case.period_id,
   v_case.student_id,v_original.policy_id,v_projection,v_digest,v_document_revision
 ) RETURNING id INTO v_snapshot_id;

 UPDATE schoolnet_private.school_bulletin_v2_cases
 SET snapshot_id=v_snapshot_id,
     document_revision=v_document_revision,
     state='draft',
     row_version=row_version+1,
     requester_id=NULL,
     approver_id=NULL,
     publication_authorizer_id=NULL,
     updated_at=now()
 WHERE id=v_case.id;

 INSERT INTO schoolnet_private.school_bulletin_v2_events(
   school_id,case_id,actor_id,action,
   from_state,to_state,from_version,to_version,idempotency_key,reason
 ) VALUES (
   v_case.school_id,v_case.id,v_actor,'revision_started',
   v_case.state,'draft',v_case.row_version,v_case.row_version+1,
   p_idempotency_key,NULL
 );

 RETURN jsonb_build_object(
  'caseId',v_case.id,'state','draft',
  'version',v_case.row_version+1,
  'documentRevision',v_document_revision,'replayed',false
 );
END
$restart$;

REVOKE ALL ON FUNCTION
 public.schoolnet_bulletin_v2_prototype_restart_revision(uuid,integer,text)
 FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION
 public.schoolnet_bulletin_v2_prototype_restart_revision(uuid,integer,text)
 TO authenticated;

SELECT 'S4D5_LOCAL_REVISION_WORKFLOW_READY' AS verdict;
