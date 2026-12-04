-- S4-G.6-B2.5-A candidate: snapshot assembly, not an activation migration.
-- Old revision remains readable. Extended PDF preparation is deliberately disabled
-- until the version-aware renderer and service bridge are independently verified.
BEGIN;
SET LOCAL lock_timeout='4s';
SET LOCAL statement_timeout='90s';
DO $guard$ BEGIN
 IF to_regprocedure('schoolnet_private.s4g6b25_package(uuid,uuid,uuid,uuid)') IS NOT NULL
 OR to_regclass('schoolnet_private.school_student_identity_events') IS NULL
 OR to_regclass('schoolnet_private.school_bulletin_v2_publications') IS NOT NULL
 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_cases WHERE school_id='815e981c-b28a-4007-8f1a-7c5d53b7923e' AND class_id='87c9efab-0a3d-4926-b713-cea0e35c0e32' AND student_id='3610b265-040c-48b8-8a52-15da7d2185be' AND period_id='1908827c-7349-442c-9ff8-8ff33835636e' AND state='approved' AND document_revision=1 AND row_version=3)
 THEN RAISE EXCEPTION 'S4G6B25_PREFLIGHT'; END IF;
END $guard$;
-- Internal STABLE projection: all source reads use a common statement snapshot.
-- No client/service execution. Do not return the private evidence to the browser.
CREATE FUNCTION schoolnet_private.s4g6b25_package(p_school uuid,p_period uuid,p_class uuid,p_student uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE ia jsonb; council jsonb; dossier jsonb; ranking jsonb; visas jsonb; yr uuid; ident jsonb; attendance jsonb; cohort jsonb; signed jsonb; attendance_rows jsonb; course_rows jsonb; enrollment_rows jsonb; principal_name text; start_day date; end_day date; cutoff date; details jsonb;
BEGIN
 -- B2.4 independently requires the live principal/administrator grant and valid GoTrue session.
 ia:=schoolnet_private.s4g6b24_read(p_school,p_period,p_class,p_student);
 yr:=(ia->>'schoolYearId')::uuid;
 council:=schoolnet_private.s4g6b23_read(p_school,p_period,p_class,p_student);
 IF council->>'sourceState' IS DISTINCT FROM 'ready' THEN
  RETURN jsonb_build_object('state',council->>'sourceState','source',NULL,'digest',NULL);
 END IF;
 IF council->>'state' IS DISTINCT FROM 'confirmed' THEN
  RETURN jsonb_build_object('state','council_pending','source',NULL,'digest',NULL);
 END IF;
 ident:=(ia->'identity')-'canEdit'-'sourceReference'-'declaredGender';
 -- Do not use self-edited name as verified identity. Optional absent fields stay NULL.
 IF ident->>'recordId' IS NULL OR ident->>'officialName' IS NULL THEN
  RETURN jsonb_build_object('state','identity_pending','source',NULL,'digest',NULL);
 END IF;
 attendance:=ia->'attendance';
 IF attendance->>'state' IS DISTINCT FROM 'observed' AND attendance->>'state' IS DISTINCT FROM 'no_sessions' THEN
  RETURN jsonb_build_object('state','attendance_review','source',NULL,'digest',NULL);
 END IF;
 dossier:=schoolnet_private.s4g4b_live_source(p_school,p_period,p_class,p_student);
 ranking:=schoolnet_private.s4g6b21_ranking_preview(p_school,p_period,p_class,p_student);
 visas:=schoolnet_private.s4g6b22_read(p_school,p_period,p_class,p_student,NULL);
 IF ranking->>'state' IS DISTINCT FROM 'ready' OR EXISTS(SELECT 1 FROM jsonb_array_elements(visas->'subjects') v WHERE v->>'visaState' IS DISTINCT FROM 'valid') THEN RAISE EXCEPTION 'S4G6B25_SOURCE_INCONSISTENT' USING ERRCODE='42501';END IF;
 SELECT jsonb_agg(jsonb_build_object('student',a.student_id,'assignment',a.id,'assignedAt',a.assigned_at,
 'membership',m.id,'membershipAt',m.assigned_at,'grades',schoolnet_private.s4g4b_evidence_digest(p_school,p_period,p_class,a.student_id)) ORDER BY a.student_id,a.id,m.id)
 INTO cohort FROM public.schoolnet_school_student_class_assignments a JOIN public.schoolnet_school_memberships m ON m.school_id=a.school_id AND m.user_id=a.student_id AND m.member_role='student' AND m.status='active' AND m.revoked_at IS NULL
 WHERE a.school_id=p_school AND a.school_year_id=yr AND a.class_id=p_class AND a.status='active' AND a.revoked_at IS NULL;
 IF jsonb_array_length(cohort) IS DISTINCT FROM (ranking->>'studentCount')::int THEN RAISE EXCEPTION 'S4G6B25_COHORT_INCONSISTENT' USING ERRCODE='42501';END IF;
 SELECT jsonb_agg(jsonb_build_object('subjectId',x.subject_id,'eventId',x.id,'teacherName',x.teacher_name,'teacherId',x.teacher_id,'draftId',x.draft_id,'sourceDigest',x.source_digest,'visaAt',x.created_at) ORDER BY x.subject_id)
 INTO signed FROM (SELECT DISTINCT ON (e.subject_id) e.* FROM schoolnet_private.school_bulletin_v2_subject_visa_events e WHERE e.school_id=p_school AND e.school_year_id=yr AND e.class_id=p_class AND e.period_id=p_period AND e.student_id=p_student ORDER BY e.subject_id,e.sequence_no DESC) x WHERE x.action='signed';
 IF jsonb_array_length(signed) IS DISTINCT FROM jsonb_array_length(dossier->'subjects') THEN RAISE EXCEPTION 'S4G6B25_VISA_INCONSISTENT' USING ERRCODE='42501';END IF;
 SELECT gp.starts_on,gp.ends_on INTO STRICT start_day,end_day FROM schoolnet_private.school_grading_periods gp WHERE gp.id=p_period AND gp.school_id=p_school AND gp.school_year_id=yr;
 cutoff:=least(current_date,end_day);
 -- Freeze source evidence, not just aggregate values. Do not include free-text
 -- justification reasons or other students' records in the exported document.
 SELECT COALESCE(jsonb_agg(jsonb_build_object('session',to_jsonb(s),'record',to_jsonb(r),'justification',to_jsonb(j)-'reason'-'review_note') ORDER BY s.id),'[]'::jsonb)
 INTO attendance_rows FROM public.attendance_sessions s LEFT JOIN public.attendance_records r ON r.session_id=s.id AND r.student_id=p_student
 LEFT JOIN public.attendance_justifications j ON j.attendance_record_id=r.id
 WHERE s.class_id=p_class AND s.session_date BETWEEN start_day AND cutoff;
 SELECT COALESCE(jsonb_agg(to_jsonb(l) ORDER BY l.id),'[]'::jsonb) INTO course_rows FROM schoolnet_private.school_course_links l
 WHERE l.school_id=p_school AND l.school_year_id=yr AND l.class_id=p_class;
 SELECT jsonb_build_object('assignments',(SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY x.id),'[]'::jsonb) FROM public.schoolnet_school_student_class_assignments x WHERE x.student_id=p_student AND x.school_year_id=yr),
 'memberships',(SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY x.id),'[]'::jsonb) FROM public.schoolnet_school_memberships x WHERE x.user_id=p_student AND x.school_id=p_school AND x.member_role='student')) INTO enrollment_rows;
 SELECT NULLIF(btrim(pr.full_name),'') INTO STRICT principal_name FROM schoolnet_private.school_class_principal_mandates m JOIN public.profiles pr ON pr.id=m.teacher_id WHERE m.id::text=dossier->>'principalMandateId';
 IF principal_name IS NULL THEN RAISE EXCEPTION 'S4G6B25_PRINCIPAL_NAME' USING ERRCODE='42501';END IF;
 -- asOf is not in the digest: an extra day without a new source is not a change.
 -- captured_at of the immutable snapshot records the actual freeze time.
 details:=jsonb_build_object('format','SCHOOLNET_PROFESSIONAL_A4_V1','pilotOnly',true,'identity',ident,'ranking',ranking,
 'cohortDigest',encode(sha256(convert_to(cohort::text,'UTF8')),'hex'),'subjectVisas',signed,
 'council',jsonb_build_object('eventId',council->'eventId','sourceDigest',council->'expectedDigest','decision',council->'decision'),
 'attendance',attendance,'attendanceDigest',encode(sha256(convert_to(jsonb_build_object('sessions',attendance_rows,'courses',course_rows,'enrollment',enrollment_rows)::text,'UTF8')),'hex'),
 'attendancePolicy','OBSERVED_ONLY_NOT_CERTIFIED','periodStartsOn',start_day,'periodEndsOn',end_day,'principalName',principal_name);
 dossier:=dossier||jsonb_build_object('professional',details);
 RETURN jsonb_build_object('state','ready','source',dossier,'digest',encode(sha256(convert_to(dossier::text,'UTF8')),'hex'));
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g6b25_package(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.s4g6b25_readiness(p_school uuid,p_period uuid,p_class uuid,p_student uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE package jsonb; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; s schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE; status text; teacher boolean;
BEGIN
 package:=schoolnet_private.s4g6b25_package(p_school,p_period,p_class,p_student);
 SELECT * INTO STRICT c FROM schoolnet_private.school_bulletin_v2_cases x WHERE x.school_id=p_school AND x.period_id=p_period AND x.class_id=p_class AND x.student_id=p_student;
 s:=schoolnet_private.s4g4b_current_snapshot(c);
 teacher:=schoolnet_private.s4g1_is_class_principal(c.school_id,c.class_id,c.school_year_id) AND schoolnet_private.s4g4b_has_grant(c.school_id,auth.uid(),'submit');
 status:=package->>'state';
 RETURN jsonb_build_object('schoolId',p_school,'schoolYearId',c.school_year_id,'classId',p_class,'periodId',p_period,'studentId',p_student,
 'caseId',c.id,'version',c.row_version,'documentRevision',c.document_revision,'caseState',c.state,'state',status,
 'digest',package->'digest','frozenProfessional',s.source_projection ? 'professional',
 'frozenDigest',CASE WHEN s.source_projection ? 'professional' THEN s.source_digest END,
 'attendanceState',CASE WHEN status='ready' THEN package->'source'->'professional'->'attendance'->>'state' END,
 'canSubmit',COALESCE(teacher AND status='ready' AND c.state IN ('correction_requested','refused') AND package->>'digest' IS DISTINCT FROM s.source_digest AND c.document_revision<50,false));
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g6b25_readiness(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4g6b25_readiness(uuid,uuid,uuid,uuid) TO authenticated;
CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_professional_readiness(p_school_id uuid,p_period_id uuid,p_class_id uuid,p_student_id uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g6b25_readiness(p_school_id,p_period_id,p_class_id,p_student_id);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_v2_pilot_professional_readiness(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.schoolnet_bulletin_v2_pilot_professional_readiness(uuid,uuid,uuid,uuid) TO authenticated;

-- Block old resubmission entrypoint instead of bypassing the professional proof.
-- Original private function was callable by authenticated through its wrapper.
REVOKE EXECUTE ON FUNCTION schoolnet_private.s4g4b_resubmit(uuid,integer,text) FROM authenticated;
REVOKE EXECUTE ON FUNCTION public.schoolnet_bulletin_v2_pilot_principal_resubmit(uuid,integer,text) FROM authenticated;
CREATE FUNCTION schoolnet_private.s4g6b25_resubmit(p_case uuid,p_version integer,p_key text,p_expected_digest text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; s schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE;
 actor uuid:=auth.uid(); prior schoolnet_private.school_bulletin_v2_events%ROWTYPE; live jsonb; digest text;
 new_snapshot uuid; k text; event_time timestamptz; package jsonb;
BEGIN
 IF actor IS NULL OR public.get_my_role()::text IS DISTINCT FROM 'teacher' OR p_version IS NULL OR p_version<1
 OR p_key IS NULL OR char_length(p_key) NOT BETWEEN 8 AND 100 OR p_expected_digest IS NULL OR p_expected_digest !~ '^[0-9a-f]{64}$'
 THEN RAISE EXCEPTION 'S4G4B2_RESUBMIT_DENIED' USING ERRCODE='42501'; END IF;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case;
 IF NOT FOUND OR NOT schoolnet_private.s4g1_is_class_principal(c.school_id,c.class_id,c.school_year_id)
 OR NOT schoolnet_private.s4g4b_has_grant(c.school_id,actor,'submit')
 THEN RAISE EXCEPTION 'S4G4B2_RESUBMIT_DENIED' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM public.classes WHERE id=c.class_id FOR UPDATE;
 SELECT * INTO STRICT c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case FOR UPDATE;
 IF NOT schoolnet_private.s4g1_is_class_principal(c.school_id,c.class_id,c.school_year_id)
 OR NOT schoolnet_private.s4g4b_has_grant(c.school_id,actor,'submit')
 OR NOT schoolnet_private.s4g4_student_current(c.school_id,c.class_id,c.school_year_id,c.student_id)
 THEN RAISE EXCEPTION 'S4G4B2_RESUBMIT_DENIED' USING ERRCODE='42501'; END IF;
 s:=schoolnet_private.s4g4b_current_snapshot(c);
 k:='professional-resubmit:'||p_key;
 SELECT * INTO prior FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND idempotency_key=k;
 IF FOUND THEN
  IF prior.actor_id<>actor OR prior.action<>'review_submitted' OR prior.from_version<>p_version+1 OR s.source_digest IS DISTINCT FROM p_expected_digest OR prior.to_version<>c.row_version
  OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_class_principal_mandates d
   WHERE d.id::text=s.source_projection->>'principalMandateId' AND d.teacher_id=actor AND schoolnet_private.s4g1_principal_effective(d.id))
  THEN RAISE EXCEPTION 'S4G4B2_IDEMPOTENCY_CONFLICT' USING ERRCODE='42501'; END IF;
  RETURN jsonb_build_object('caseId',c.id,'state',prior.to_state,'version',prior.to_version,'replayed',true);
 END IF;
 IF c.row_version<>p_version THEN RAISE EXCEPTION 'S4G4B2_STALE_VERSION' USING ERRCODE='PT409'; END IF;
 IF c.state NOT IN ('correction_requested','refused') OR c.document_revision>=50
 THEN RAISE EXCEPTION 'S4G4B2_INVALID_STATE' USING ERRCODE='42501'; END IF;
 package:=schoolnet_private.s4g6b25_package(c.school_id,c.period_id,c.class_id,c.student_id);
 IF package->>'state' IS DISTINCT FROM 'ready' OR package->>'digest' IS DISTINCT FROM p_expected_digest THEN RAISE EXCEPTION 'S4G6B25_SOURCE_CHANGED_OR_INCOMPLETE' USING ERRCODE='PT409';END IF;
 live:=package->'source';digest:=package->>'digest';
 IF digest=s.source_digest THEN RAISE EXCEPTION 'S4G4B2_NO_NEW_SOURCE' USING ERRCODE='PT422'; END IF;
 INSERT INTO schoolnet_private.school_bulletin_v2_snapshots(school_id,school_year_id,class_id,period_id,student_id,policy_id,source_projection,source_digest,document_revision)
 VALUES(c.school_id,c.school_year_id,c.class_id,c.period_id,c.student_id,s.policy_id,live,digest,c.document_revision+1) RETURNING id INTO new_snapshot;
 UPDATE schoolnet_private.school_bulletin_v2_cases SET snapshot_id=new_snapshot,document_revision=document_revision+1,
 state='submitted',row_version=row_version+2,requester_id=actor,approver_id=NULL,publication_authorizer_id=NULL,updated_at=clock_timestamp() WHERE id=c.id;
 event_time:=GREATEST(clock_timestamp(),(SELECT max(e.created_at)+interval '1 microsecond' FROM schoolnet_private.school_bulletin_v2_events e WHERE e.case_id=c.id));
 INSERT INTO schoolnet_private.school_bulletin_v2_events(school_id,case_id,actor_id,action,from_state,to_state,from_version,to_version,idempotency_key,created_at)
 VALUES(c.school_id,c.id,actor,'revision_started',c.state,'draft',c.row_version,c.row_version+1,'professional-revision:'||p_key,event_time),
 (c.school_id,c.id,actor,'review_submitted','draft','submitted',c.row_version+1,c.row_version+2,k,event_time+interval '1 microsecond');
 RETURN jsonb_build_object('caseId',c.id,'state','submitted','version',c.row_version+2,'replayed',false);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g6b25_resubmit(uuid,integer,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4g6b25_resubmit(uuid,integer,text,text) TO authenticated;
CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_professional_resubmit(p_case_id uuid,p_expected_version integer,p_idempotency_key text,p_expected_digest text)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g6b25_resubmit(p_case_id,p_expected_version,p_idempotency_key,p_expected_digest);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_v2_pilot_professional_resubmit(uuid,integer,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.schoolnet_bulletin_v2_pilot_professional_resubmit(uuid,integer,text,text) TO authenticated;
CREATE OR REPLACE FUNCTION schoolnet_private.s4g4b_decide(p_case uuid,p_action text,p_version integer,p_key text,p_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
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
  IF s.source_projection ? 'professional' THEN
   live:=schoolnet_private.s4g6b25_package(c.school_id,c.period_id,c.class_id,c.student_id)->'source';
  ELSE
   live:=schoolnet_private.s4g4b_live_source(c.school_id,c.period_id,c.class_id,c.student_id);
  END IF;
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
END $f$;
CREATE OR REPLACE FUNCTION schoolnet_private.s4g4b_case_read(p_school uuid,p_period uuid,p_class uuid,p_student uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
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
    'snapshot',s.source_projection-'sourceEvidenceDigest'-'principalMandateId'-'professional','history',history);
 END IF;
 RETURN jsonb_build_object('schoolId',p_school,'schoolYearId',yr,'classId',p_class,'periodId',p_period,'studentId',p_student,
  'canSubmit',can_submit,'canDecide',can_decide AND (c.requester_id IS DISTINCT FROM actor),'case',result);
END $f$;
CREATE OR REPLACE FUNCTION schoolnet_private.s4g6b_approved_source(p_case uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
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
 IF s.source_projection ? 'professional' THEN RAISE EXCEPTION 'S4G6B25_RENDERER_NOT_ACTIVATED' USING ERRCODE='42501';END IF;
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
END $f$;
NOTIFY pgrst,'reload schema';
COMMIT;
