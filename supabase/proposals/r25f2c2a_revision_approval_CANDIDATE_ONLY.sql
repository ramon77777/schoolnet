-- R2.5-F.2-C.2-A CANDIDATE ONLY. Approve revised submissions without opening publication.
-- Depends on F2C1. Original approval RPC remains R1-only.
BEGIN;
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='60s';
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
   IF NOT FOUND OR c.state NOT IN ('correction_requested','refused') OR NEW.document_revision<>c.document_revision+1 THEN RAISE EXCEPTION 'R25_REV_SNAPSHOT_ORDER' USING ERRCODE='42501';END IF;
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
 ELSIF OLD.state IN ('correction_requested','refused') AND NEW.state='submitted' THEN
  IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events e JOIN schoolnet_private.school_bulletin_v2_events n ON n.case_id=e.case_id AND n.r25_scope_id=e.r25_scope_id AND n.from_version=e.to_version AND n.to_version=NEW.row_version AND n.action='review_submitted' AND n.from_state='draft' AND n.to_state='submitted' WHERE e.case_id=NEW.id AND e.r25_scope_id=NEW.r25_scope_id AND e.action='revision_started' AND e.from_state=OLD.state AND e.to_state='draft' AND e.from_version=OLD.row_version AND e.to_version=OLD.row_version+1) THEN RAISE EXCEPTION 'R25_REV_EVENT_REQUIRED' USING ERRCODE='42501';END IF;
 END IF;
 RETURN NULL;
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
 editable:=c.state IN ('correction_requested','refused') AND c.document_revision<50;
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
CREATE FUNCTION schoolnet_private.r25_api_pedagogical_revision_approve(p_school uuid,p_scope uuid,p_case uuid,p_revision integer,p_version integer,p_key text,p_expected_digest text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; snap schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE; pkg jsonb; k text; prior schoolnet_private.school_bulletin_v2_events%ROWTYPE; replayed boolean:=false;
BEGIN
 s:=schoolnet_private.r25_ped_api_scope(p_school,p_scope,'approver',false);
 IF p_revision IS NULL OR p_revision NOT BETWEEN 2 AND 50 OR p_version IS NULL OR p_version NOT BETWEEN 5 AND 149 OR p_key IS NULL OR char_length(p_key) NOT BETWEEN 8 AND 100 OR p_expected_digest IS NULL OR p_expected_digest!~'^[0-9a-f]{64}$' THEN RAISE EXCEPTION 'R25_REV_APPROVE_INVALID' USING ERRCODE='22023';END IF;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case AND school_id=s.school_id AND r25_scope_id=s.id FOR UPDATE;
 IF NOT FOUND OR c.requester_id IS DISTINCT FROM s.teacher_id OR c.requester_id=auth.uid() THEN RAISE EXCEPTION 'R25_REV_DENIED' USING ERRCODE='42501';END IF;
 IF c.document_revision IS DISTINCT FROM p_revision THEN RAISE EXCEPTION 'R25_REV_CHANGED' USING ERRCODE='PT409';END IF;
 snap:=schoolnet_private.r25_ped_current_snapshot(c);
 pkg:=schoolnet_private.r25_ped_package(s.school_id,s.period_id,s.class_id,s.student_id);
 IF pkg->>'state' IS DISTINCT FROM 'ready' OR pkg->>'digest' IS DISTINCT FROM p_expected_digest OR snap.source_digest IS DISTINCT FROM p_expected_digest OR pkg->'source' IS DISTINCT FROM snap.source_projection OR pkg->'source'->>'principalMandateId' IS DISTINCT FROM s.principal_id::text THEN RAISE EXCEPTION 'R25_PED_SOURCE_CHANGED' USING ERRCODE='PT409';END IF;
 k:='r25-revision-approve:'||p_key;
 SELECT * INTO prior FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND idempotency_key=k;
 IF FOUND THEN
  IF c.state<>'approved' OR c.row_version<>p_version+1 OR c.approver_id IS DISTINCT FROM auth.uid() OR prior.actor_id IS DISTINCT FROM auth.uid() OR prior.action<>'approval_granted' OR prior.from_version<>p_version OR prior.to_version<>c.row_version THEN RAISE EXCEPTION 'R25_REV_KEY_CONFLICT' USING ERRCODE='PT409';END IF;
  replayed:=true;
 ELSE
  IF c.state<>'submitted' OR c.row_version<>p_version OR c.approver_id IS NOT NULL OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND r25_scope_id=s.id AND action='review_submitted' AND actor_id=s.teacher_id AND to_version=p_version) THEN RAISE EXCEPTION 'R25_REV_CHANGED' USING ERRCODE='PT409';END IF;
  UPDATE schoolnet_private.school_bulletin_v2_cases SET state='approved',approver_id=auth.uid(),row_version=row_version+1,updated_at=clock_timestamp() WHERE id=c.id RETURNING * INTO c;
  INSERT INTO schoolnet_private.school_bulletin_v2_events(r25_scope_id,school_id,case_id,actor_id,action,from_state,to_state,from_version,to_version,idempotency_key,created_at)
  VALUES(s.id,s.school_id,c.id,auth.uid(),'approval_granted','submitted','approved',p_version,c.row_version,k,greatest(clock_timestamp(),(SELECT max(created_at)+interval '1 microsecond' FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id)));
 END IF;
 PERFORM schoolnet_private.r25_ped_writer_finish(s);
 RETURN jsonb_build_object('scopeId',s.id,'caseId',c.id,'state',c.state,'version',c.row_version,'documentRevision',c.document_revision,'replayed',replayed,'specimenOnly',true);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_pedagogical_revision_approve(uuid,uuid,uuid,integer,integer,text,text) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_pedagogical_revision_approve(p_school uuid,p_scope uuid,p_case uuid,p_revision integer,p_version integer,p_key text,p_expected_digest text)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_pedagogical_revision_approve(p_school,p_scope,p_case,p_revision,p_version,p_key,p_expected_digest);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_pedagogical_revision_approve(uuid,uuid,uuid,integer,integer,text,text) FROM PUBLIC,anon,authenticated,service_role;
COMMIT;
