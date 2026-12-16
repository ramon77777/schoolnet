-- R2.5-F.2-C.3-B CANDIDATE ONLY: consume a previously recorded reopening.
-- Install after F2C3A and F2C2B. Frontend contract extension is F2C3C.
-- No hosted migration, grants or activation.
BEGIN;
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='60s';

-- Exact immutable proof. Does not depend on the current caller's identity:
-- it is used both before resubmission and while checking historical events.
-- All actual writers separately require the nominated user's live session.
CREATE FUNCTION schoolnet_private.r25_reopening_proof(p_case uuid,p_scope uuid,p_revision integer,p_version integer,p_snapshot uuid,p_approver uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT coalesce(EXISTS(
  SELECT 1 FROM schoolnet_private.school_bulletin_r25_approval_reopenings r
  JOIN schoolnet_private.school_bulletin_v2_snapshots x ON x.id=r.snapshot_id AND x.r25_scope_id=r.scope_id AND x.school_id=r.school_id AND x.document_revision=r.document_revision AND x.source_digest=r.source_digest
  JOIN schoolnet_private.school_bulletin_v2_events a ON a.case_id=r.case_id AND a.r25_scope_id=r.scope_id AND a.school_id=r.school_id AND a.actor_id=r.actor_id AND a.action='approval_granted' AND a.from_state='submitted' AND a.to_state='approved' AND a.from_version=r.case_version-1 AND a.to_version=r.case_version
  WHERE r.case_id=p_case AND r.scope_id=p_scope AND r.document_revision=p_revision AND r.case_version=p_version AND r.snapshot_id=p_snapshot AND r.actor_id=p_approver
  AND x.source_digest=encode(sha256(convert_to(x.source_projection::text,'UTF8')),'hex')
  AND ((r.binding_id IS NULL AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_bindings b WHERE b.case_id=r.case_id AND b.document_revision=r.document_revision))
   OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_bindings b WHERE b.id=r.binding_id AND b.case_id=r.case_id AND b.school_id=r.school_id AND b.document_revision=r.document_revision AND b.case_version=r.case_version AND b.snapshot_id=r.snapshot_id AND b.approver_id=r.actor_id
    AND ((r.withdrawn_event_id IS NOT NULL AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events f JOIN schoolnet_private.school_bulletin_publication_final_events pub ON pub.binding_id=f.binding_id AND pub.id=f.previous_event_id AND pub.action='published' WHERE f.binding_id=b.id AND f.id=r.withdrawn_event_id AND f.action='withdrawn' AND f.request_id=pub.request_id))
    OR (r.abandoned_event_id IS NOT NULL AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_pending_events p WHERE p.binding_id=b.id AND p.id=r.abandoned_event_id AND p.action='abandon' AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_pending_events later WHERE later.binding_id=b.id AND later.sequence_no>p.sequence_no)) AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events f WHERE f.binding_id=b.id)))))
 ),false)
$f$;

CREATE FUNCTION schoolnet_private.r25_revision_editable(c schoolnet_private.school_bulletin_v2_cases)
RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT coalesce(c.r25_scope_id IS NOT NULL AND c.document_revision BETWEEN 1 AND 49 AND c.row_version=3*c.document_revision
 AND (c.state IN ('correction_requested','refused') OR (c.state='approved' AND c.approver_id IS NOT NULL
 AND schoolnet_private.r25_reopening_proof(c.id,c.r25_scope_id,c.document_revision,c.row_version,c.snapshot_id,c.approver_id))),false)
$f$;

CREATE OR REPLACE FUNCTION schoolnet_private.r25_ped_writer_scope(p_school uuid,p_period uuid,p_class uuid,p_student uuid,p_role text,p_preparation boolean)
RETURNS schoolnet_private.school_bulletin_r25_pedagogical_scopes LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' OR p_role IS NULL OR p_role NOT IN ('teacher','approver') OR p_preparation IS NULL THEN RAISE EXCEPTION 'R25_PED_WRITE_DENIED' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.s4g6b25_session(true);
 PERFORM 1 FROM public.schoolnet_schools WHERE id=p_school AND status='active' FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_PED_SCOPE_DENIED' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.s4g6b25_lock_sources();
 LOCK TABLE schoolnet_private.school_bulletin_r25_pedagogical_scopes,schoolnet_private.school_bulletin_publication_config_versions,schoolnet_private.school_bulletin_r25_scope_closures IN SHARE MODE NOWAIT;
 SELECT x.* INTO s FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes x WHERE x.school_id=p_school AND x.period_id=p_period AND x.class_id=p_class AND x.student_id=p_student AND auth.uid()=CASE p_role WHEN 'teacher' THEN x.teacher_id ELSE x.approver_id END;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_PED_WRITE_DENIED' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM auth.users WHERE id IN(s.teacher_id,s.approver_id) ORDER BY id FOR SHARE;
 IF NOT schoolnet_private.r25_ped_valid(s) OR s.valid_until<=clock_timestamp() THEN RAISE EXCEPTION 'R25_PED_SCOPE_DENIED' USING ERRCODE='42501';END IF;
 IF p_preparation AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_cases c WHERE c.r25_scope_id=s.id AND NOT schoolnet_private.r25_revision_editable(c)) THEN RAISE EXCEPTION 'R25_PED_CASE_ALREADY_SUBMITTED' USING ERRCODE='PT409';END IF;
 RETURN s;
END $f$;

CREATE OR REPLACE FUNCTION schoolnet_private.r25_ped_physical_guard()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; j jsonb:=to_jsonb(NEW); c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; a schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE; prior_scope uuid; prior_seq integer; expected uuid; previous_snapshot schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE;
BEGIN
 IF TG_OP='UPDATE' AND NEW.r25_scope_id IS DISTINCT FROM OLD.r25_scope_id THEN RAISE EXCEPTION 'R25_PED_MARKER_IMMUTABLE' USING ERRCODE='42501';END IF;
 IF NEW.r25_scope_id IS NULL THEN RETURN NEW;END IF;
 SELECT * INTO s FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes WHERE id=NEW.r25_scope_id FOR SHARE;
 IF NOT FOUND OR NEW.school_id IS DISTINCT FROM s.school_id OR NOT schoolnet_private.r25_ped_valid(s) OR s.valid_until<=clock_timestamp() THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_SCOPE' USING ERRCODE='42501';END IF;
 IF j ? 'school_year_id' AND j->>'school_year_id' IS DISTINCT FROM s.school_year_id::text
 OR j ? 'class_id' AND j->>'class_id' IS DISTINCT FROM s.class_id::text
 OR j ? 'period_id' AND j->>'period_id' IS DISTINCT FROM s.period_id::text
 OR j ? 'student_id' AND j->>'student_id' IS DISTINCT FROM s.student_id::text THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_SCOPE' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 -- Marked preparation events must also obey the current case state at
 -- the physical write boundary, not only the public API.
 IF TG_TABLE_NAME IN ('school_bulletin_v2_subject_visa_events','school_bulletin_v2_council_events','school_student_identity_events') THEN
  SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE r25_scope_id=s.id FOR UPDATE;
  IF FOUND AND NOT schoolnet_private.r25_revision_editable(c) THEN RAISE EXCEPTION 'R25_PED_CASE_ALREADY_SUBMITTED' USING ERRCODE='PT409';END IF;
 END IF;
 CASE TG_TABLE_NAME
 WHEN 'school_bulletin_v2_policy_versions' THEN
  IF auth.uid() IS DISTINCT FROM s.created_by OR public.get_my_role()::text IS DISTINCT FROM 'admin' OR NEW.status<>'approved' OR NEW.approved_at IS NULL THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_ACTOR' USING ERRCODE='42501';END IF;
 WHEN 'school_bulletin_v2_subject_visa_events' THEN
  IF NEW.teacher_id IS DISTINCT FROM s.teacher_id OR auth.uid() IS DISTINCT FROM s.teacher_id OR NOT (NEW.subject_id=ANY(s.subject_ids)) THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_ACTOR' USING ERRCODE='42501';END IF;
  IF NEW.previous_id IS NOT NULL THEN SELECT r25_scope_id,sequence_no INTO prior_scope,prior_seq FROM schoolnet_private.school_bulletin_v2_subject_visa_events WHERE id=NEW.previous_id AND subject_id=NEW.subject_id; IF NOT FOUND OR prior_scope IS DISTINCT FROM s.id OR prior_seq+1<>NEW.sequence_no THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_CHAIN' USING ERRCODE='42501';END IF;END IF;
 WHEN 'school_bulletin_v2_council_events' THEN
  expected:=CASE WHEN NEW.action='proposed' THEN s.teacher_id ELSE s.approver_id END;
  IF NEW.principal_mandate_id IS DISTINCT FROM s.principal_id OR NEW.actor_id IS DISTINCT FROM expected OR auth.uid() IS DISTINCT FROM expected THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_ACTOR' USING ERRCODE='42501';END IF;
  IF NEW.previous_id IS NOT NULL THEN SELECT r25_scope_id,sequence_no INTO prior_scope,prior_seq FROM schoolnet_private.school_bulletin_v2_council_events WHERE id=NEW.previous_id; IF NOT FOUND OR prior_scope IS DISTINCT FROM s.id OR prior_seq+1<>NEW.sequence_no THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_CHAIN' USING ERRCODE='42501';END IF;END IF;
 WHEN 'school_student_identity_events' THEN
  IF NEW.actor_id IS DISTINCT FROM s.approver_id OR auth.uid() IS DISTINCT FROM s.approver_id THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_ACTOR' USING ERRCODE='42501';END IF;
  IF NEW.previous_id IS NOT NULL THEN SELECT r25_scope_id,sequence_no INTO prior_scope,prior_seq FROM schoolnet_private.school_student_identity_events WHERE id=NEW.previous_id; IF NOT FOUND OR prior_scope IS DISTINCT FROM s.id OR prior_seq+1<>NEW.sequence_no THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_CHAIN' USING ERRCODE='42501';END IF;END IF;
 WHEN 'school_bulletin_v2_snapshots' THEN
  IF auth.uid() IS DISTINCT FROM s.teacher_id OR NEW.document_revision NOT BETWEEN 1 AND 50 OR NEW.source_projection->>'principalMandateId' IS DISTINCT FROM s.principal_id::text OR NEW.source_projection->'professional'->>'format' IS DISTINCT FROM 'SCHOOLNET_PROFESSIONAL_A4_V1' OR NEW.source_digest IS DISTINCT FROM encode(sha256(convert_to(NEW.source_projection::text,'UTF8')),'hex') OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_policy_versions WHERE id=NEW.policy_id AND r25_scope_id=s.id AND status='approved') THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_SNAPSHOT' USING ERRCODE='42501';END IF;
  IF NEW.document_revision>1 THEN
   SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE r25_scope_id=s.id FOR UPDATE;
   IF NOT FOUND OR NOT schoolnet_private.r25_revision_editable(c) OR NEW.document_revision<>c.document_revision+1 THEN RAISE EXCEPTION 'R25_REV_SNAPSHOT_ORDER' USING ERRCODE='42501';END IF;
   SELECT * INTO previous_snapshot FROM schoolnet_private.school_bulletin_v2_snapshots WHERE id=c.snapshot_id AND r25_scope_id=s.id;
   IF NOT FOUND OR NEW.policy_id IS DISTINCT FROM previous_snapshot.policy_id OR NEW.source_digest IS NOT DISTINCT FROM previous_snapshot.source_digest THEN RAISE EXCEPTION 'R25_REV_SNAPSHOT_ORDER' USING ERRCODE='42501';END IF;
  END IF;
 WHEN 'school_bulletin_v2_cases' THEN
  SELECT * INTO a FROM schoolnet_private.school_bulletin_v2_snapshots WHERE id=NEW.snapshot_id AND r25_scope_id=s.id;
  IF NOT FOUND OR NEW.requester_id IS DISTINCT FROM s.teacher_id OR NEW.document_revision IS DISTINCT FROM a.document_revision OR NEW.publication_authorizer_id IS NOT NULL THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_CASE' USING ERRCODE='42501';END IF;
  IF TG_OP='INSERT' THEN
   IF auth.uid() IS DISTINCT FROM s.teacher_id OR NEW.state<>'submitted' OR NEW.row_version<>2 OR NEW.document_revision<>1 OR NEW.approver_id IS NOT NULL THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_CASE' USING ERRCODE='42501';END IF;
  ELSE
   IF OLD.state='submitted' AND NEW.state IN ('correction_requested','refused') THEN
    IF auth.uid() IS DISTINCT FROM s.approver_id OR OLD.approver_id IS NOT NULL OR NEW.approver_id IS NOT NULL OR NEW.row_version<>OLD.row_version+1 OR (to_jsonb(NEW)-ARRAY['state','row_version','updated_at']) IS DISTINCT FROM (to_jsonb(OLD)-ARRAY['state','row_version','updated_at'])
    OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=OLD.id AND r25_scope_id=s.id AND action='review_submitted' AND to_version=OLD.row_version)
    THEN RAISE EXCEPTION 'R25_REV_DECISION_TRANSITION' USING ERRCODE='42501';END IF;
   ELSIF OLD.state='approved' AND NEW.state='submitted' THEN
    IF auth.uid() IS DISTINCT FROM s.teacher_id OR OLD.approver_id IS DISTINCT FROM s.approver_id OR NEW.approver_id IS NOT NULL OR NEW.row_version<>OLD.row_version+2 OR NEW.document_revision<>OLD.document_revision+1 OR NEW.snapshot_id=OLD.snapshot_id OR NOT schoolnet_private.r25_revision_editable(OLD) OR (to_jsonb(NEW)-ARRAY['state','row_version','document_revision','snapshot_id','approver_id','updated_at']) IS DISTINCT FROM (to_jsonb(OLD)-ARRAY['state','row_version','document_revision','snapshot_id','approver_id','updated_at']) THEN RAISE EXCEPTION 'R25_REOPEN_RESUBMIT_TRANSITION' USING ERRCODE='42501';END IF;
   ELSIF OLD.state IN ('correction_requested','refused') AND NEW.state='submitted' THEN
    IF auth.uid() IS DISTINCT FROM s.teacher_id OR NEW.approver_id IS NOT NULL OR NEW.row_version<>OLD.row_version+2 OR NEW.document_revision<>OLD.document_revision+1 OR NEW.snapshot_id=OLD.snapshot_id OR (to_jsonb(NEW)-ARRAY['state','row_version','document_revision','snapshot_id','updated_at']) IS DISTINCT FROM (to_jsonb(OLD)-ARRAY['state','row_version','document_revision','snapshot_id','updated_at'])
    OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=OLD.id AND r25_scope_id=s.id AND action IN ('correction_requested','approval_refused') AND to_version=OLD.row_version)
    THEN RAISE EXCEPTION 'R25_REV_RESUBMIT_TRANSITION' USING ERRCODE='42501';END IF;
   ELSE
    -- Approval concerns only the exact currently submitted revision and its causal event.
    IF auth.uid() IS DISTINCT FROM s.approver_id OR OLD.state<>'submitted' OR OLD.row_version<2 OR NEW.state<>'approved' OR NEW.row_version<>OLD.row_version+1 OR NEW.approver_id IS DISTINCT FROM s.approver_id OR (to_jsonb(NEW)-ARRAY['state','row_version','approver_id','updated_at']) IS DISTINCT FROM (to_jsonb(OLD)-ARRAY['state','row_version','approver_id','updated_at']) OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=OLD.id AND r25_scope_id=s.id AND action='review_submitted' AND actor_id=s.teacher_id AND to_version=OLD.row_version) THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_CASE' USING ERRCODE='42501';END IF;
   END IF;
  END IF;
 WHEN 'school_bulletin_v2_events' THEN
  SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=NEW.case_id AND r25_scope_id=s.id;
  IF NOT FOUND THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_CASE' USING ERRCODE='42501';END IF;
  expected:=CASE WHEN NEW.action IN ('approval_granted','correction_requested','approval_refused') THEN s.approver_id ELSE s.teacher_id END;
  IF NEW.actor_id IS DISTINCT FROM expected OR auth.uid() IS DISTINCT FROM expected OR (CASE WHEN NEW.action IN ('correction_requested','approval_refused') THEN NEW.reason IS NULL OR char_length(btrim(NEW.reason)) NOT BETWEEN 5 AND 2000 ELSE NEW.reason IS NOT NULL END) OR NOT (
   (NEW.action='case_opened' AND c.state='submitted' AND NEW.from_state='none' AND NEW.to_state='draft' AND NEW.from_version=0 AND NEW.to_version=1)
   OR (NEW.action='review_submitted' AND c.state='submitted' AND NEW.from_state='draft' AND NEW.to_state='submitted' AND NEW.from_version=1 AND NEW.to_version=2 AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND r25_scope_id=s.id AND action='case_opened' AND to_version=1))
   OR (NEW.action='approval_granted' AND c.state='approved' AND NEW.from_state='submitted' AND NEW.to_state='approved' AND NEW.to_version=c.row_version AND NEW.from_version+1=NEW.to_version AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND r25_scope_id=s.id AND action='review_submitted' AND actor_id=s.teacher_id AND to_version=NEW.from_version))
   OR (NEW.action IN ('correction_requested','approval_refused') AND c.state=CASE NEW.action WHEN 'correction_requested' THEN 'correction_requested' ELSE 'refused' END AND NEW.from_state='submitted' AND NEW.to_state=c.state AND NEW.to_version=c.row_version AND NEW.from_version+1=NEW.to_version AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND r25_scope_id=s.id AND action='review_submitted' AND to_version=NEW.from_version))
   OR (NEW.action='revision_started' AND c.state='submitted' AND c.document_revision>1 AND NEW.from_state IN ('correction_requested','refused') AND NEW.to_state='draft' AND NEW.to_version=c.row_version-1 AND NEW.from_version+1=NEW.to_version AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND r25_scope_id=s.id AND action IN ('correction_requested','approval_refused') AND to_state=NEW.from_state AND to_version=NEW.from_version))
   OR (NEW.action='revision_started' AND c.state='submitted' AND c.document_revision>1 AND NEW.from_state='approved' AND NEW.to_state='draft' AND NEW.to_version=c.row_version-1 AND NEW.from_version+1=NEW.to_version AND EXISTS(
    SELECT 1 FROM schoolnet_private.school_bulletin_v2_snapshots x WHERE x.r25_scope_id=s.id AND x.document_revision=c.document_revision-1
    AND schoolnet_private.r25_reopening_proof(c.id,s.id,c.document_revision-1,NEW.from_version,x.id,s.approver_id)))
   OR (NEW.action='review_submitted' AND c.state='submitted' AND c.document_revision>1 AND NEW.from_state='draft' AND NEW.to_state='submitted' AND NEW.to_version=c.row_version AND NEW.from_version+1=NEW.to_version AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND r25_scope_id=s.id AND action='revision_started' AND to_version=NEW.from_version))
  ) THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_ACTOR' USING ERRCODE='42501';END IF;
 ELSE RAISE EXCEPTION 'R25_PED_PHYSICAL_SCOPE' USING ERRCODE='42501';
 END CASE;
 RETURN NEW;
END $f$;

CREATE OR REPLACE FUNCTION schoolnet_private.r25_revision_transition_complete()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $f$
BEGIN
 IF NEW.r25_scope_id IS NULL THEN RETURN NULL;END IF;
 IF OLD.state='submitted' AND NEW.state='approved' THEN
  IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events e WHERE e.case_id=NEW.id AND e.r25_scope_id=NEW.r25_scope_id AND e.from_version=OLD.row_version AND e.to_version=NEW.row_version AND e.from_state=OLD.state AND e.to_state=NEW.state AND e.actor_id=NEW.approver_id AND e.action='approval_granted' AND e.reason IS NULL) THEN RAISE EXCEPTION 'R25_REV_EVENT_REQUIRED' USING ERRCODE='42501';END IF;
 ELSIF OLD.state='submitted' AND NEW.state IN ('correction_requested','refused') THEN
  IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events e WHERE e.case_id=NEW.id AND e.r25_scope_id=NEW.r25_scope_id AND e.from_version=OLD.row_version AND e.to_version=NEW.row_version AND e.from_state=OLD.state AND e.to_state=NEW.state AND e.action=CASE NEW.state WHEN 'refused' THEN 'approval_refused' ELSE 'correction_requested' END) THEN RAISE EXCEPTION 'R25_REV_EVENT_REQUIRED' USING ERRCODE='42501';END IF;
 ELSIF OLD.state='approved' AND NEW.state='submitted' THEN
  IF NOT schoolnet_private.r25_revision_editable(OLD) OR NOT EXISTS(
   SELECT 1 FROM schoolnet_private.school_bulletin_v2_events e JOIN schoolnet_private.school_bulletin_v2_events n ON n.case_id=e.case_id AND n.r25_scope_id=e.r25_scope_id AND n.from_version=e.to_version AND n.to_version=NEW.row_version AND n.action='review_submitted' AND n.from_state='draft' AND n.to_state='submitted' AND n.actor_id=NEW.requester_id
   WHERE e.case_id=NEW.id AND e.r25_scope_id=NEW.r25_scope_id AND e.action='revision_started' AND e.from_state='approved' AND e.to_state='draft' AND e.actor_id=NEW.requester_id AND e.from_version=OLD.row_version AND e.to_version=OLD.row_version+1)
  THEN RAISE EXCEPTION 'R25_REV_EVENT_REQUIRED' USING ERRCODE='42501';END IF;
 ELSIF OLD.state IN ('correction_requested','refused') AND NEW.state='submitted' THEN
  IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events e JOIN schoolnet_private.school_bulletin_v2_events n ON n.case_id=e.case_id AND n.r25_scope_id=e.r25_scope_id AND n.from_version=e.to_version AND n.to_version=NEW.row_version AND n.action='review_submitted' AND n.from_state='draft' AND n.to_state='submitted' WHERE e.case_id=NEW.id AND e.r25_scope_id=NEW.r25_scope_id AND e.action='revision_started' AND e.from_state=OLD.state AND e.to_state='draft' AND e.from_version=OLD.row_version AND e.to_version=OLD.row_version+1) THEN RAISE EXCEPTION 'R25_REV_EVENT_REQUIRED' USING ERRCODE='42501';END IF;
 END IF;
 RETURN NULL;
END $f$;

CREATE OR REPLACE FUNCTION schoolnet_private.r25_api_pedagogical_revision_submit(p_school uuid,p_scope uuid,p_case uuid,p_version integer,p_previous_digest text,p_live_digest text,p_key text,p_ack_unknown boolean)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; old_snap schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE; prior schoolnet_private.school_bulletin_v2_events%ROWTYPE; new_snap uuid; pkg jsonb; k text; stamped timestamptz;
BEGIN
 s:=schoolnet_private.r25_ped_api_scope(p_school,p_scope,'teacher',false);
 IF p_version IS NULL OR p_version<3 OR p_previous_digest IS NULL OR p_previous_digest!~'^[0-9a-f]{64}$' OR p_live_digest IS NULL OR p_live_digest!~'^[0-9a-f]{64}$' OR p_key IS NULL OR char_length(p_key) NOT BETWEEN 8 AND 100 OR p_ack_unknown IS NULL THEN RAISE EXCEPTION 'R25_REV_SUBMIT_INVALID' USING ERRCODE='22023';END IF;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case AND r25_scope_id=s.id AND school_id=s.school_id FOR UPDATE;
 IF NOT FOUND OR c.requester_id IS DISTINCT FROM auth.uid() THEN RAISE EXCEPTION 'R25_REV_DENIED' USING ERRCODE='42501';END IF;
 old_snap:=schoolnet_private.r25_ped_current_snapshot(c);
 k:='r25-revision-submit:'||p_key;
 SELECT * INTO prior FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND idempotency_key=k;
 IF FOUND THEN
  IF c.state<>'submitted' OR c.row_version<>p_version+2 OR prior.action<>'review_submitted' OR prior.actor_id IS DISTINCT FROM auth.uid() OR prior.from_version<>p_version+1 OR prior.to_version<>c.row_version OR old_snap.source_digest IS DISTINCT FROM p_live_digest OR c.document_revision<2 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_snapshots WHERE r25_scope_id=s.id AND document_revision=c.document_revision-1 AND source_digest=p_previous_digest) OR (old_snap.source_projection->'professional'->'attendance'->>'state'='no_sessions') IS DISTINCT FROM p_ack_unknown THEN RAISE EXCEPTION 'R25_REV_KEY_CONFLICT' USING ERRCODE='PT409';END IF;
  PERFORM schoolnet_private.r25_ped_writer_finish(s);
  RETURN jsonb_build_object('scopeId',s.id,'caseId',c.id,'state',c.state,'version',c.row_version,'documentRevision',c.document_revision,'replayed',true,'specimenOnly',true);
 END IF;
 IF NOT schoolnet_private.r25_revision_editable(c) OR c.row_version<>p_version OR old_snap.source_digest IS DISTINCT FROM p_previous_digest THEN RAISE EXCEPTION 'R25_REV_CHANGED' USING ERRCODE='PT409';END IF;
 pkg:=schoolnet_private.r25_ped_package(s.school_id,s.period_id,s.class_id,s.student_id);
 IF pkg->>'state' IS DISTINCT FROM 'ready' OR pkg->>'digest' IS DISTINCT FROM p_live_digest OR pkg->'source'->>'principalMandateId' IS DISTINCT FROM s.principal_id::text OR p_live_digest IS NOT DISTINCT FROM old_snap.source_digest THEN RAISE EXCEPTION 'R25_REV_SOURCE_REQUIRED' USING ERRCODE='PT409';END IF;
 IF (pkg->'source'->'professional'->'attendance'->>'state'='no_sessions') IS DISTINCT FROM p_ack_unknown THEN RAISE EXCEPTION 'R25_PED_ATTENDANCE_ACK' USING ERRCODE='22023';END IF;
 INSERT INTO schoolnet_private.school_bulletin_v2_snapshots(r25_scope_id,school_id,school_year_id,class_id,period_id,student_id,policy_id,source_projection,source_digest,document_revision)
 VALUES(s.id,s.school_id,s.school_year_id,s.class_id,s.period_id,s.student_id,old_snap.policy_id,pkg->'source',p_live_digest,c.document_revision+1) RETURNING id INTO new_snap;
 UPDATE schoolnet_private.school_bulletin_v2_cases SET snapshot_id=new_snap,document_revision=document_revision+1,state='submitted',approver_id=NULL,row_version=row_version+2,updated_at=clock_timestamp() WHERE id=c.id;
 stamped:=greatest(clock_timestamp(),(SELECT max(created_at)+interval '1 microsecond' FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id));
 INSERT INTO schoolnet_private.school_bulletin_v2_events(r25_scope_id,school_id,case_id,actor_id,action,from_state,to_state,from_version,to_version,idempotency_key,created_at)
 VALUES(s.id,s.school_id,c.id,auth.uid(),'revision_started',c.state,'draft',c.row_version,c.row_version+1,'r25-revision-start:'||p_key,stamped),
 (s.id,s.school_id,c.id,auth.uid(),'review_submitted','draft','submitted',c.row_version+1,c.row_version+2,k,stamped+interval '1 microsecond');
 PERFORM schoolnet_private.r25_ped_writer_finish(s);
 RETURN jsonb_build_object('scopeId',s.id,'caseId',c.id,'state','submitted','version',c.row_version+2,'documentRevision',c.document_revision+1,'replayed',false,'specimenOnly',true);
END $f$;

CREATE OR REPLACE FUNCTION schoolnet_private.r25_api_pedagogical_appreciation_read(p_school uuid,p_scope uuid,p_subject uuid,p_before uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; a record; head schoolnet_private.school_bulletin_pedagogical_draft_events%ROWTYPE; cursor_event schoolnet_private.school_bulletin_pedagogical_draft_events%ROWTYPE; history jsonb; next_before uuid; can_write boolean;
BEGIN
 s:=schoolnet_private.r25_ped_api_scope(p_school,p_scope,'teacher',false);
 IF p_subject IS NOT NULL AND NOT p_subject=ANY(s.subject_ids) THEN RAISE EXCEPTION 'R25_APPRECIATION_SCOPE' USING ERRCODE='42501';END IF;
 SELECT * INTO STRICT a FROM schoolnet_private.s4g4_draft_authority(s.school_id,s.period_id,s.class_id,s.student_id,p_subject);
 IF a.yr IS DISTINCT FROM s.school_year_id OR (p_subject IS NULL AND a.mandate_id IS DISTINCT FROM s.principal_id) THEN RAISE EXCEPTION 'R25_APPRECIATION_AUTHORITY' USING ERRCODE='42501';END IF;
 SELECT e.* INTO head FROM schoolnet_private.school_bulletin_pedagogical_draft_events e WHERE e.school_id=s.school_id AND e.school_year_id=s.school_year_id AND e.class_id=s.class_id AND e.period_id=s.period_id AND e.student_id=s.student_id AND e.actor_id=s.teacher_id AND e.subject_id IS NOT DISTINCT FROM p_subject AND e.authority_stamp=a.stamp ORDER BY e.created_at DESC,e.id DESC LIMIT 1;
 IF p_before IS NOT NULL THEN
  SELECT e.* INTO cursor_event FROM schoolnet_private.school_bulletin_pedagogical_draft_events e WHERE e.id=p_before AND e.school_id=s.school_id AND e.school_year_id=s.school_year_id AND e.class_id=s.class_id AND e.period_id=s.period_id AND e.student_id=s.student_id AND e.actor_id=s.teacher_id AND e.subject_id IS NOT DISTINCT FROM p_subject AND e.authority_stamp=a.stamp;
  IF NOT FOUND THEN RAISE EXCEPTION 'R25_APPRECIATION_CURSOR' USING ERRCODE='42501';END IF;
 END IF;
 WITH latest AS (
  SELECT e.id,e.previous_id,e.body,e.created_at FROM schoolnet_private.school_bulletin_pedagogical_draft_events e WHERE e.school_id=s.school_id AND e.school_year_id=s.school_year_id AND e.class_id=s.class_id AND e.period_id=s.period_id AND e.student_id=s.student_id AND e.actor_id=s.teacher_id AND e.subject_id IS NOT DISTINCT FROM p_subject AND e.authority_stamp=a.stamp AND (p_before IS NULL OR (e.created_at,e.id)<(cursor_event.created_at,cursor_event.id)) ORDER BY e.created_at DESC,e.id DESC LIMIT 21
 ), numbered AS (
  SELECT *,row_number() OVER(ORDER BY created_at DESC,id DESC) rn FROM latest
 )
 SELECT coalesce(jsonb_agg(jsonb_build_object('eventId',id,'previousId',previous_id,'body',body,'createdAt',created_at) ORDER BY rn) FILTER(WHERE rn<=20),'[]'::jsonb),CASE WHEN count(*)>20 THEN (array_agg(id ORDER BY rn))[20] END INTO history,next_before FROM numbered;
 can_write:=NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_cases c WHERE c.r25_scope_id=s.id AND NOT schoolnet_private.r25_revision_editable(c));
 PERFORM schoolnet_private.r25_ped_writer_finish(s);
 RETURN jsonb_build_object('schoolId',s.school_id,'scopeId',s.id,'subjectId',p_subject,'current',CASE WHEN head.id IS NULL THEN NULL ELSE jsonb_build_object('eventId',head.id,'previousId',head.previous_id,'body',head.body,'createdAt',head.created_at) END,'history',history,'nextBefore',next_before,'canWrite',can_write,'specimenOnly',true);
END $f$;

CREATE OR REPLACE FUNCTION schoolnet_private.r25_api_pedagogical_read(p_school uuid,p_scope uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; frozen schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE;
 actor_role text; identity jsonb; council jsonb; subjects jsonb:='[]'::jsonb; own_subject jsonb; sub uuid; pkg jsonb; preview jsonb; submitted_digest text; matches boolean; policy_ready boolean;
BEGIN
 s:=schoolnet_private.r25_ped_api_scope(p_school,p_scope,NULL,false);
 actor_role:=CASE WHEN auth.uid()=s.teacher_id THEN 'teacher' ELSE 'approver' END;
 SELECT x.* INTO c FROM schoolnet_private.school_bulletin_v2_cases x WHERE x.r25_scope_id=s.id AND x.school_id=s.school_id;
 IF FOUND AND (c.document_revision NOT BETWEEN 1 AND 50 OR c.state NOT IN ('submitted','approved','correction_requested','refused')) THEN RAISE EXCEPTION 'R25_PED_API_CASE' USING ERRCODE='PT409';END IF;
 identity:=schoolnet_private.r25_ped_identity_read(s.school_id,s.period_id,s.class_id,s.student_id);
 council:=schoolnet_private.r25_ped_council_read(s.school_id,s.period_id,s.class_id,s.student_id);
 IF actor_role='teacher' THEN
  FOREACH sub IN ARRAY s.subject_ids LOOP
   own_subject:=schoolnet_private.r25_ped_subject_read(s.school_id,s.period_id,s.class_id,s.student_id,sub);
   IF jsonb_array_length(own_subject->'subjects')<>1 THEN RAISE EXCEPTION 'R25_PED_API_CASE' USING ERRCODE='42501';END IF;
   subjects:=subjects||(own_subject->'subjects');
  END LOOP;
 ELSE
  subjects:=schoolnet_private.r25_ped_subject_read(s.school_id,s.period_id,s.class_id,s.student_id,NULL)->'subjects';
 END IF;
 IF jsonb_array_length(subjects) IS DISTINCT FROM cardinality(s.subject_ids) THEN RAISE EXCEPTION 'R25_PED_API_CASE' USING ERRCODE='42501';END IF;
 -- Read controls from the existing kernel, but disable all preparation
 -- actions once a case exists. Never let a stale preview imply edit rights.
 IF c.id IS NOT NULL AND NOT schoolnet_private.r25_revision_editable(c) THEN
  identity:=jsonb_set(identity,'{identity,canEdit}','false'::jsonb);
  council:=council||jsonb_build_object('canPropose',false,'canConfirm',false,'canReturn',false);
  SELECT coalesce(jsonb_agg(v.item||jsonb_build_object('canSign',false,'canRevoke',false) ORDER BY v.ordinality),'[]'::jsonb) INTO subjects FROM jsonb_array_elements(subjects) WITH ORDINALITY v(item,ordinality);
 END IF;
 pkg:=schoolnet_private.r25_ped_package(s.school_id,s.period_id,s.class_id,s.student_id);
 policy_ready:=EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_policy_versions p WHERE p.r25_scope_id=s.id AND p.school_id=s.school_id AND p.status='approved' AND p.required_fields='["subject_appreciations","general_appreciation"]'::jsonb);
 IF c.id IS NOT NULL THEN
  frozen:=schoolnet_private.r25_ped_current_snapshot(c);
  submitted_digest:=frozen.source_digest;
  matches:=coalesce(pkg->>'state'='ready' AND pkg->>'digest'=frozen.source_digest AND pkg->'source'=frozen.source_projection,false);
  preview:=frozen.source_projection;
 ELSE
  submitted_digest:=NULL;matches:=NULL;preview:=pkg->'source';
 END IF;
 -- The preview is the exact marked learner's projection, never raw
 -- attendance rows, classmate identities, photo bytes, or privileged paths.
 PERFORM schoolnet_private.r25_ped_writer_finish(s);
 RETURN jsonb_build_object('scopeId',s.id,'schoolId',s.school_id,'schoolYearId',s.school_year_id,'classId',s.class_id,'periodId',s.period_id,'studentId',s.student_id,'actorRole',actor_role,'validUntil',s.valid_until,'caseId',c.id,'caseVersion',c.row_version,'caseState',c.state,'packageState',pkg->>'state','liveDigest',pkg->>'digest','submittedDigest',submitted_digest,'sourceMatches',matches,'policyReady',policy_ready,'identity',identity,'subjects',subjects,'council',council,'preview',preview,'requiresAttendanceAck',coalesce(pkg->'source'->'professional'->'attendance'->>'state'='no_sessions',false),'canSubmit',coalesce(actor_role='teacher' AND c.id IS NULL AND policy_ready AND pkg->>'state'='ready',false),'canApprove',coalesce(actor_role='approver' AND c.state='submitted' AND c.row_version=2 AND policy_ready AND matches,false),'specimenOnly',true);
END $f$;

CREATE OR REPLACE FUNCTION schoolnet_private.r25_api_pedagogical_revision_read(p_school uuid,p_scope uuid,p_revision integer)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; snap schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE; selected schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE; pkg jsonb; events jsonb; versions jsonb; actor_role text; editable boolean; ack boolean; identity jsonb; council jsonb; subjects jsonb:='[]'::jsonb; sub uuid;
BEGIN
 s:=schoolnet_private.r25_ped_api_scope(p_school,p_scope,NULL,false);
 actor_role:=CASE WHEN auth.uid()=s.teacher_id THEN 'teacher' ELSE 'approver' END;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE r25_scope_id=s.id AND school_id=s.school_id FOR SHARE;
 IF NOT FOUND OR c.state NOT IN ('submitted','correction_requested','refused','approved') THEN RAISE EXCEPTION 'R25_REV_CASE' USING ERRCODE='PT409';END IF;
 snap:=schoolnet_private.r25_ped_current_snapshot(c);
 IF p_revision IS NULL THEN p_revision:=c.document_revision;END IF;
 IF p_revision NOT BETWEEN 1 AND c.document_revision THEN RAISE EXCEPTION 'R25_REV_NUMBER' USING ERRCODE='22023';END IF;
 SELECT * INTO selected FROM schoolnet_private.school_bulletin_v2_snapshots x WHERE x.r25_scope_id=s.id AND x.school_id=s.school_id AND x.school_year_id=s.school_year_id AND x.class_id=s.class_id AND x.period_id=s.period_id AND x.student_id=s.student_id AND x.document_revision=p_revision AND x.policy_id=snap.policy_id AND x.source_digest=encode(sha256(convert_to(x.source_projection::text,'UTF8')),'hex');
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_REV_SNAPSHOT' USING ERRCODE='42501';END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('eventId',e.id,'action',e.action,'fromState',e.from_state,'toState',e.to_state,'fromVersion',e.from_version,'toVersion',e.to_version,'reason',e.reason,'actorName',coalesce(nullif(btrim(p.full_name),''),'Compte scolaire'),'createdAt',e.created_at) ORDER BY e.to_version),'[]'::jsonb) INTO events FROM schoolnet_private.school_bulletin_v2_events e JOIN public.profiles p ON p.id=e.actor_id WHERE e.case_id=c.id AND e.r25_scope_id=s.id AND e.school_id=s.school_id;
 SELECT coalesce(jsonb_agg(jsonb_build_object('revision',x.document_revision,'digest',x.source_digest,'capturedAt',x.captured_at) ORDER BY x.document_revision),'[]'::jsonb) INTO versions FROM schoolnet_private.school_bulletin_v2_snapshots x WHERE x.r25_scope_id=s.id AND x.school_id=s.school_id;
 IF jsonb_array_length(versions)<>c.document_revision OR jsonb_array_length(events)<>c.row_version OR c.row_version>150 THEN RAISE EXCEPTION 'R25_REV_CHAIN' USING ERRCODE='42501';END IF;
 editable:=schoolnet_private.r25_revision_editable(c);
 pkg:=schoolnet_private.r25_ped_package(s.school_id,s.period_id,s.class_id,s.student_id);
 ack:=coalesce(pkg->'source'->'professional'->'attendance'->>'state'='no_sessions',false);
 IF editable THEN
  identity:=schoolnet_private.r25_ped_identity_read(s.school_id,s.period_id,s.class_id,s.student_id);
  council:=schoolnet_private.r25_ped_council_read(s.school_id,s.period_id,s.class_id,s.student_id);
  IF actor_role='teacher' THEN
   FOREACH sub IN ARRAY s.subject_ids LOOP
    subjects:=subjects||(schoolnet_private.r25_ped_subject_read(s.school_id,s.period_id,s.class_id,s.student_id,sub)->'subjects');
   END LOOP;
  ELSE
   subjects:=schoolnet_private.r25_ped_subject_read(s.school_id,s.period_id,s.class_id,s.student_id,NULL)->'subjects';
  END IF;
 END IF;
 PERFORM schoolnet_private.r25_ped_writer_finish(s);
 RETURN jsonb_build_object('schoolId',s.school_id,'scopeId',s.id,'caseId',c.id,'actorRole',actor_role,'caseState',c.state,'caseVersion',c.row_version,'documentRevision',c.document_revision,'selectedRevision',p_revision,'submittedDigest',snap.source_digest,'selectedDigest',selected.source_digest,'frozenPreview',selected.source_projection,'liveState',pkg->>'state','liveDigest',pkg->>'digest','livePreview',CASE WHEN editable THEN pkg->'source' ELSE NULL END,'sourceMatches',coalesce(pkg->>'state'='ready' AND pkg->>'digest'=snap.source_digest AND pkg->'source'=snap.source_projection,false),'canPrepare',editable,'canDecide',actor_role='approver' AND c.state='submitted','canApprove',coalesce(actor_role='approver' AND c.state='submitted' AND c.document_revision>1 AND p_revision=c.document_revision AND pkg->>'state'='ready' AND pkg->>'digest'=snap.source_digest AND pkg->'source'=snap.source_projection,false),'canResubmit',coalesce(actor_role='teacher' AND editable AND pkg->>'state'='ready' AND pkg->>'digest'<>snap.source_digest,false),'requiresAttendanceAck',ack,'identity',identity,'subjects',subjects,'council',council,'events',events,'revisions',versions,'specimenOnly',true);
END $f$;

REVOKE ALL ON FUNCTION schoolnet_private.r25_reopening_proof(uuid,uuid,integer,integer,uuid,uuid),schoolnet_private.r25_revision_editable(schoolnet_private.school_bulletin_v2_cases),schoolnet_private.r25_ped_writer_scope(uuid,uuid,uuid,uuid,text,boolean),schoolnet_private.r25_ped_physical_guard(),schoolnet_private.r25_revision_transition_complete(),schoolnet_private.r25_api_pedagogical_revision_submit(uuid,uuid,uuid,integer,text,text,text,boolean),schoolnet_private.r25_api_pedagogical_appreciation_read(uuid,uuid,uuid,uuid),schoolnet_private.r25_api_pedagogical_read(uuid,uuid),schoolnet_private.r25_api_pedagogical_revision_read(uuid,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
COMMIT;
