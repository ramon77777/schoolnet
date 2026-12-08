-- B2.5-B targeted rollback rehearsal only; requires separate approval to execute.
-- Do NOT commit when any professional history, reservation or new council event exists.
-- Exact pre-activation definitions captured from Supabase principal (no data or secrets).
BEGIN;
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='60s';
DO $guard$ BEGIN
 IF to_regprocedure('schoolnet_private.s4g6b25_package(uuid,uuid,uuid,uuid)') IS NULL
 OR to_regclass('schoolnet_private.school_bulletin_v2_publications') IS NOT NULL
 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_cases WHERE state='approved' AND document_revision=1 AND row_version=3)
 OR (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_cases)<>1
 OR (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_snapshots)<>1
 OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_snapshots WHERE document_revision>=2 OR source_projection ? 'professional')
 OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_pdf_intents)
 OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_council_events)
 OR (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_pdf_artifacts)<>1
 OR (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_pilot_visas)<>1
 THEN RAISE EXCEPTION 'B25_ROLLBACK_REFUSED_PRESERVE_HISTORY';END IF;
END $guard$;
CREATE OR REPLACE FUNCTION schoolnet_private.s4g4b_case_read(p_school uuid, p_period uuid, p_class uuid, p_student uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
 SET "TimeZone" TO 'UTC'
AS $function$
DECLARE yr uuid; actor uuid:=auth.uid(); principal boolean; can_submit boolean; can_decide boolean;
 c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; s schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE; history jsonb; result jsonb;
BEGIN
 PERFORM schoolnet_private.s4g6a_scope(p_school,p_period,p_class,p_student);
 yr:=schoolnet_private.s4g4_read_scope(p_school,p_period,p_class);
 IF NOT schoolnet_private.s4g4_student_current(p_school,p_class,yr,p_student) THEN RAISE EXCEPTION 'S4G4B2_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 principal:=schoolnet_private.s4g1_is_class_principal(p_school,p_class,yr);
 can_submit:=principal AND schoolnet_private.s4g4b_has_grant(p_school,actor,'submit');
 can_decide:=public.get_my_role()::text='school_admin' AND schoolnet_private.s4g4b_has_grant(p_school,actor,'decide');
 IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_policy_versions p
 WHERE p.school_id=p_school AND p.school_year_id=yr AND p.class_id=p_class AND p.period_id=p_period AND p.status='approved'
 AND p.required_fields='["subject_appreciations","general_appreciation"]'::jsonb)
 THEN RAISE EXCEPTION 'S4G4B2_POLICY_REQUIRED' USING ERRCODE='42501'; END IF;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases x WHERE x.school_id=p_school AND x.school_year_id=yr
 AND x.class_id=p_class AND x.period_id=p_period AND x.student_id=p_student;
 IF FOUND THEN
  s:=schoolnet_private.s4g4b_current_snapshot(c);
  SELECT COALESCE(jsonb_agg(jsonb_build_object('action',e.action,'version',e.to_version,'reason',e.reason,'createdAt',e.created_at,
  'authorName',COALESCE(NULLIF(btrim(p.full_name),''),'Responsable')) ORDER BY e.to_version),'[]'::jsonb) INTO history
  FROM schoolnet_private.school_bulletin_v2_events e JOIN public.profiles p ON p.id=e.actor_id WHERE e.case_id=c.id AND e.school_id=p_school;
  result:=jsonb_build_object('caseId',c.id,'state',c.state,'version',c.row_version,'documentRevision',c.document_revision,
    'snapshot',s.source_projection-'sourceEvidenceDigest'-'principalMandateId','history',history);
 END IF;
 RETURN jsonb_build_object('schoolId',p_school,'schoolYearId',yr,'classId',p_class,'periodId',p_period,'studentId',p_student,
  'canSubmit',can_submit,'canDecide',can_decide AND (c.requester_id IS DISTINCT FROM actor),'case',result);
END $function$;

CREATE OR REPLACE FUNCTION schoolnet_private.s4g4b_decide(p_case uuid, p_action text, p_version integer, p_key text, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
 SET "TimeZone" TO 'UTC'
AS $function$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; s schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE;
 actor uuid:=auth.uid(); prior schoolnet_private.school_bulletin_v2_events%ROWTYPE; live jsonb; next_state text; reason text; k text;
BEGIN
 IF actor IS NULL OR public.get_my_role()::text IS DISTINCT FROM 'school_admin'
 OR p_action IS NULL OR p_action NOT IN ('approval_granted','approval_refused','correction_requested')
 OR p_version IS NULL OR p_version<1 OR p_key IS NULL OR char_length(p_key) NOT BETWEEN 8 AND 100
 THEN RAISE EXCEPTION 'S4G4B2_DECISION_DENIED' USING ERRCODE='42501'; END IF;
 reason:=NULLIF(btrim(p_reason),'');
 IF p_action='approval_granted' AND reason IS NOT NULL OR p_action<>'approval_granted' AND (reason IS NULL OR length(reason) NOT BETWEEN 5 AND 2000)
 THEN RAISE EXCEPTION 'S4G4B2_REASON_INVALID' USING ERRCODE='22023'; END IF;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case;
 IF NOT FOUND THEN RAISE EXCEPTION 'S4G4B2_DECISION_DENIED' USING ERRCODE='42501'; END IF;
 PERFORM schoolnet_private.c3c3_require_school_admin(c.school_id);
 IF NOT schoolnet_private.s4g4b_has_grant(c.school_id,actor,'decide') THEN RAISE EXCEPTION 'S4G4B2_DECIDE_GRANT_REQUIRED' USING ERRCODE='42501'; END IF;
 -- Class then case lock: same order as resubmission and designation.
 PERFORM 1 FROM public.classes WHERE id=c.class_id FOR UPDATE;
 SELECT * INTO STRICT c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case FOR UPDATE;
 PERFORM schoolnet_private.c3c3_require_school_admin(c.school_id);
 IF c.requester_id IS NULL OR c.requester_id=actor OR NOT schoolnet_private.s4g4b_has_grant(c.school_id,actor,'decide')
 THEN RAISE EXCEPTION 'S4G4B2_SEPARATION_REQUIRED' USING ERRCODE='42501'; END IF;
 s:=schoolnet_private.s4g4b_current_snapshot(c);
 k:='pedagogical-decision:'||p_key;
 SELECT * INTO prior FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND idempotency_key=k;
 IF FOUND THEN
  IF prior.actor_id<>actor OR prior.action<>p_action OR prior.from_version<>p_version OR prior.reason IS DISTINCT FROM reason
  THEN RAISE EXCEPTION 'S4G4B2_IDEMPOTENCY_CONFLICT' USING ERRCODE='42501'; END IF;
  RETURN jsonb_build_object('caseId',c.id,'state',prior.to_state,'version',prior.to_version,'replayed',true);
 END IF;
 IF c.row_version<>p_version THEN RAISE EXCEPTION 'S4G4B2_STALE_VERSION' USING ERRCODE='PT409'; END IF;
 IF c.state<>'submitted' AND NOT (p_action='correction_requested' AND c.state='approved')
 THEN RAISE EXCEPTION 'S4G4B2_INVALID_STATE' USING ERRCODE='42501'; END IF;
 IF p_action='approval_granted' THEN
  -- Corrections may be requested even if source/mandate changed. Approval may not.
  IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_class_principal_mandates d
   WHERE d.id::text=s.source_projection->>'principalMandateId' AND d.teacher_id=c.requester_id
   AND d.school_id=c.school_id AND d.class_id=c.class_id AND d.school_year_id=c.school_year_id AND schoolnet_private.s4g1_principal_effective(d.id))
   OR NOT schoolnet_private.s4g4b_has_grant(c.school_id,c.requester_id,'submit')
  THEN RAISE EXCEPTION 'S4G4B2_REQUESTER_REVOKED' USING ERRCODE='42501'; END IF;
  live:=schoolnet_private.s4g4b_live_source(c.school_id,c.period_id,c.class_id,c.student_id);
  IF encode(sha256(convert_to(live::text,'UTF8')),'hex') IS DISTINCT FROM s.source_digest
  THEN RAISE EXCEPTION 'S4G4B2_OBSOLETE_SOURCE' USING ERRCODE='42501'; END IF;
 END IF;
 next_state:=CASE p_action WHEN 'approval_granted' THEN 'approved' WHEN 'approval_refused' THEN 'refused' ELSE 'correction_requested' END;
 UPDATE schoolnet_private.school_bulletin_v2_cases SET state=next_state,row_version=row_version+1,updated_at=clock_timestamp(),
 approver_id=CASE WHEN p_action='approval_granted' THEN actor ELSE NULL END,publication_authorizer_id=NULL WHERE id=c.id;
 INSERT INTO schoolnet_private.school_bulletin_v2_events(school_id,case_id,actor_id,action,from_state,to_state,from_version,to_version,idempotency_key,reason,created_at)
 VALUES(c.school_id,c.id,actor,p_action,c.state,next_state,c.row_version,c.row_version+1,k,reason,
 GREATEST(clock_timestamp(),(SELECT max(e.created_at)+interval '1 microsecond' FROM schoolnet_private.school_bulletin_v2_events e WHERE e.case_id=c.id)));
 RETURN jsonb_build_object('caseId',c.id,'state',next_state,'version',c.row_version+1,'replayed',false);
END $function$;

CREATE OR REPLACE FUNCTION schoolnet_private.s4g6b23_source(p_school uuid, p_period uuid, p_class uuid, p_student uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'pg_catalog'
 SET "TimeZone" TO 'UTC'
AS $function$
DECLARE yr uuid; dossier jsonb; ranking jsonb; visas jsonb; evidence jsonb; mandate uuid;
BEGIN
 PERFORM schoolnet_private.s4g6a_scope(p_school,p_period,p_class,p_student);
 yr:=schoolnet_private.s4g4_read_scope(p_school,p_period,p_class);
 BEGIN
  dossier:=schoolnet_private.s4g4b_live_source(p_school,p_period,p_class,p_student);
 EXCEPTION WHEN insufficient_privilege THEN
  IF SQLERRM NOT IN ('S4G4B_PRINCIPAL_REQUIRED','S4G4B_INCOMPLETE_RESULTS','S4G4B_APPRECIATIONS_REQUIRED','S4D3B_CURRICULUM_NOT_APPROVED','S4D3B_INACTIVE_EXPECTED_SUBJECT') THEN RAISE;END IF;
  RETURN jsonb_build_object('state','dossier_incomplete','digest',NULL,'mandateId',NULL);
 END;
 ranking:=schoolnet_private.s4g6b21_ranking_preview(p_school,p_period,p_class,p_student);
 IF ranking->>'state' IS DISTINCT FROM 'ready' THEN RETURN jsonb_build_object('state','ranking_pending','digest',NULL,'mandateId',NULL);END IF;
 visas:=schoolnet_private.s4g6b22_read(p_school,p_period,p_class,p_student,NULL);
 IF jsonb_array_length(visas->'subjects')<>jsonb_array_length(dossier->'subjects')
 OR EXISTS(SELECT 1 FROM jsonb_array_elements(visas->'subjects') v WHERE v->>'visaState' IS DISTINCT FROM 'valid')
 OR EXISTS(SELECT 1 FROM jsonb_array_elements(dossier->'subjects') s WHERE NOT EXISTS(SELECT 1 FROM jsonb_array_elements(visas->'subjects') v WHERE v->>'subjectId'=s->>'subjectId'))
 THEN RETURN jsonb_build_object('state','subject_visas_pending','digest',NULL,'mandateId',NULL);END IF;
 SELECT jsonb_agg(jsonb_build_object('id',x.id,'subject',x.subject_id,'digest',x.source_digest,'teacher',x.teacher_id) ORDER BY x.subject_id)
 INTO evidence FROM (
  SELECT DISTINCT ON (e.subject_id) e.* FROM schoolnet_private.school_bulletin_v2_subject_visa_events e
  WHERE e.school_id=p_school AND e.school_year_id=yr AND e.class_id=p_class AND e.period_id=p_period AND e.student_id=p_student
  AND EXISTS(SELECT 1 FROM jsonb_array_elements(dossier->'subjects') s WHERE s->>'subjectId'=e.subject_id::text)
  ORDER BY e.subject_id,e.sequence_no DESC
 ) x WHERE x.action='signed';
 IF evidence IS NULL OR jsonb_array_length(evidence)<>jsonb_array_length(dossier->'subjects')
 THEN RETURN jsonb_build_object('state','subject_visas_pending','digest',NULL,'mandateId',NULL);END IF;
 mandate:=(dossier->>'principalMandateId')::uuid;
 RETURN jsonb_build_object('state','ready','mandateId',mandate,'digest',
 encode(sha256(convert_to(jsonb_build_object('rule','PILOT_COUNCIL_V1','dossier',dossier,'ranking',ranking,'subjectVisas',evidence)::text,'UTF8')),'hex'));
END $function$;

CREATE OR REPLACE FUNCTION schoolnet_private.s4g6b_approved_source(p_case uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'pg_catalog'
 SET "TimeZone" TO 'UTC'
AS $function$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; s schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE; live jsonb;
BEGIN
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case;
 IF NOT FOUND OR c.state<>'approved' OR auth.uid() IS DISTINCT FROM '616cd60a-5d06-4451-8e85-9fcc583f2774'::uuid OR auth.uid() IS DISTINCT FROM c.approver_id
 OR c.requester_id IS NULL OR c.requester_id=c.approver_id OR public.get_my_role()::text IS DISTINCT FROM 'school_admin'
 THEN RAISE EXCEPTION 'S4G6B_APPROVAL_REQUIRED' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.c3c3_require_school_admin(c.school_id);
 IF NOT EXISTS(SELECT 1 FROM public.profiles pr
 JOIN public.schoolnet_school_memberships m ON m.user_id=pr.id AND m.school_id=c.school_id
 WHERE pr.id=c.approver_id AND pr.role::text='school_admin' AND m.member_role='school_admin'
 AND m.status='active' AND m.revoked_at IS NULL)
 OR NOT schoolnet_private.s4g4b_has_grant(c.school_id,c.approver_id,'decide')
 OR NOT schoolnet_private.s4g4b_has_grant(c.school_id,c.requester_id,'submit')
 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events e
 WHERE e.case_id=c.id AND e.school_id=c.school_id AND e.actor_id=c.approver_id AND e.action='approval_granted' AND e.to_version=c.row_version)
 THEN RAISE EXCEPTION 'S4G6B_APPROVAL_REVOKED' USING ERRCODE='42501';END IF;
 s:=schoolnet_private.s4g4b_current_snapshot(c);
 IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_class_principal_mandates d
 WHERE d.id::text=s.source_projection->>'principalMandateId' AND d.teacher_id=c.requester_id
 AND d.school_id=c.school_id AND d.class_id=c.class_id AND d.school_year_id=c.school_year_id
 AND schoolnet_private.s4g1_principal_effective(d.id))
 THEN RAISE EXCEPTION 'S4G6B_MANDATE_REVOKED' USING ERRCODE='42501';END IF;
 live:=schoolnet_private.s4g4b_live_source(c.school_id,c.period_id,c.class_id,c.student_id);
 IF encode(sha256(convert_to(live::text,'UTF8')),'hex') IS DISTINCT FROM s.source_digest
 THEN RAISE EXCEPTION 'S4G6B_OBSOLETE_SOURCE' USING ERRCODE='42501';END IF;
 RETURN jsonb_build_object('caseId',c.id,'schoolId',c.school_id,'schoolYearId',c.school_year_id,'classId',c.class_id,
 'periodId',c.period_id,'studentId',c.student_id,'snapshotId',s.id,'documentRevision',c.document_revision,
 'sourceDigest',s.source_digest,'projection',s.source_projection,'caseState',c.state);
END $function$;

CREATE OR REPLACE FUNCTION schoolnet_private.s4g6b_controls(p_case uuid, p_version integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
 SET "TimeZone" TO 'UTC'
AS $function$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE;
 a schoolnet_private.school_bulletin_v2_pdf_artifacts%ROWTYPE;
 v schoolnet_private.school_bulletin_v2_pilot_visas%ROWTYPE; ready boolean:=false; valid_object boolean:=false;
BEGIN
 IF auth.uid() IS DISTINCT FROM '616cd60a-5d06-4451-8e85-9fcc583f2774'::uuid THEN RAISE EXCEPTION 'S4G6B_DENIED' USING ERRCODE='42501';END IF;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case;
 IF NOT FOUND OR c.row_version IS DISTINCT FROM p_version THEN RAISE EXCEPTION 'S4G6B_VERSION' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.s4g6a_scope(c.school_id,c.period_id,c.class_id,c.student_id);
 PERFORM schoolnet_private.c3c3_require_school_admin(c.school_id);
 IF c.state='approved' AND c.approver_id=auth.uid() THEN
  BEGIN PERFORM schoolnet_private.s4g6b_approved_source(c.id);ready:=true;
  EXCEPTION WHEN insufficient_privilege OR invalid_parameter_value THEN ready:=false;END;
 END IF;
 SELECT * INTO a FROM schoolnet_private.school_bulletin_v2_pdf_artifacts x
 WHERE x.school_id=c.school_id AND x.case_id=c.id AND x.snapshot_id=c.snapshot_id AND x.document_revision=c.document_revision
 AND x.prepared_case_version=c.row_version;
 IF FOUND THEN
  valid_object:=schoolnet_private.s4g6b_object_fingerprint(a.object_path,a.bytes) IS NOT DISTINCT FROM a.object_fingerprint;
  SELECT * INTO v FROM schoolnet_private.school_bulletin_v2_pilot_visas x WHERE x.artifact_id=a.id AND x.case_version=c.row_version AND x.pdf_sha256=a.pdf_sha256;
 END IF;
 RETURN jsonb_build_object('caseId',c.id,'version',c.row_version,'documentRevision',c.document_revision,'state',c.state,
 'sourceReady',ready,'canPrepare',ready AND a.id IS NULL,'canPreview',ready AND valid_object,
 'canVisa',ready AND valid_object AND v.id IS NULL,'visaAt',CASE WHEN ready AND valid_object THEN v.created_at ELSE NULL END,
 'pdf',CASE WHEN a.id IS NOT NULL THEN jsonb_build_object('sha256',a.pdf_sha256,'bytes',a.bytes,'preparedAt',a.prepared_at,'objectValid',valid_object) ELSE NULL END);
END $function$;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4g4b_resubmit(uuid,integer,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.schoolnet_bulletin_v2_pilot_principal_resubmit(uuid,integer,text) TO authenticated;
DROP FUNCTION public.schoolnet_bulletin_v2_pilot_professional_pdf_worker(uuid,uuid,bigint,uuid,integer,text,text,integer,text,text);
DROP FUNCTION schoolnet_pdf_worker_private.s4g6b25_worker(uuid,uuid,bigint,uuid,integer,text,text,integer,text,text);
DROP FUNCTION schoolnet_private.s4g6b25_approved_source(uuid);
DROP FUNCTION public.schoolnet_bulletin_v2_pilot_professional_resubmit(uuid,integer,text,text,boolean);
DROP FUNCTION schoolnet_private.s4g6b25_resubmit(uuid,integer,text,text,boolean);
DROP FUNCTION public.schoolnet_bulletin_v2_pilot_professional_readiness(uuid,uuid,uuid,uuid);
DROP FUNCTION schoolnet_private.s4g6b25_readiness(uuid,uuid,uuid,uuid);
DROP FUNCTION schoolnet_private.s4g6b25_package(uuid,uuid,uuid,uuid);
DROP FUNCTION schoolnet_private.s4g6b25_session(boolean);
DROP FUNCTION schoolnet_private.s4g6b25_attendance_evidence(uuid,uuid,uuid,uuid,uuid);
DROP FUNCTION schoolnet_private.s4g6b25_lock_sources();
DROP TABLE schoolnet_private.school_bulletin_v2_pdf_intents;
NOTIFY pgrst,'reload schema';
-- Default non-destructive rehearsal, never change to COMMIT without separate GO.
ROLLBACK;
