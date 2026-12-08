-- S4-G.6-B2.5-B integrated candidate: snapshot + versioned private PDF bridge. NOT installed.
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
-- Pilot-only source barrier; short-lived SHARE locks on audited source relations.
-- Called only after the exact pilot scope, class/case and actor are verified.
-- NOWAIT fails closed if a source writer is in flight. No lock spans HTTP or upload.
-- Do not generalize this coarse barrier to all schools without a scoped design.
CREATE FUNCTION schoolnet_private.s4g6b25_lock_sources()
RETURNS void LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN
  RAISE EXCEPTION 'S4G6B25_ISOLATION_REQUIRED' USING ERRCODE='PT409';
 END IF;
 BEGIN
  LOCK TABLE public.academic_subjects,
   public.assessment_submissions,
   public.assessments,
   public.attendance_justifications,
   public.attendance_records,
   public.attendance_sessions,
   public.classes,
   public.courses,
   public.profiles,
   public.school_years,
   public.schoolnet_school_memberships,
   public.schoolnet_school_student_class_assignments,
   public.schoolnet_school_teacher_subject_assignments,
   public.schoolnet_schools,
   public.student_enrollments,
   schoolnet_private.school_assessment_links,
   schoolnet_private.school_bulletin_pedagogical_draft_events,
   schoolnet_private.school_bulletin_v2_council_events,
   schoolnet_private.school_bulletin_v2_grants,
   schoolnet_private.school_bulletin_v2_policy_versions,
   schoolnet_private.school_bulletin_v2_subject_visa_events,
   schoolnet_private.school_class_principal_mandates,
   schoolnet_private.school_course_links,
   schoolnet_private.school_grading_periods,
   schoolnet_private.school_official_assessment_coefficients,
   schoolnet_private.school_official_curricula,
   schoolnet_private.school_official_curriculum_subjects,
   schoolnet_private.school_period_subject_coefficients,
   schoolnet_private.school_student_identity_events IN SHARE MODE NOWAIT;
 EXCEPTION WHEN lock_not_available THEN
  RAISE EXCEPTION 'S4G6B25_SOURCE_BUSY_RETRY' USING ERRCODE='PT409';
 END;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g6b25_lock_sources() FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.s4g6b25_attendance_evidence(p_school uuid,p_year uuid,p_period uuid,p_class uuid,p_student uuid)
RETURNS text LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE start_day date; end_day date; cutoff date; attendance_rows jsonb; course_rows jsonb; enrollment_rows jsonb;
BEGIN
 SELECT gp.starts_on,gp.ends_on INTO STRICT start_day,end_day FROM schoolnet_private.school_grading_periods gp WHERE gp.id=p_period AND gp.school_id=p_school AND gp.school_year_id=p_year;
 cutoff:=least(current_date,end_day);
 SELECT COALESCE(jsonb_agg(jsonb_build_object('session',to_jsonb(s),'record',to_jsonb(r),'justification',jsonb_build_object('id',j.id,'status',j.status,'updatedAt',j.updated_at)) ORDER BY s.id),'[]'::jsonb)
 INTO attendance_rows FROM public.attendance_sessions s LEFT JOIN public.attendance_records r ON r.session_id=s.id AND r.student_id=p_student
 LEFT JOIN public.attendance_justifications j ON j.attendance_record_id=r.id WHERE s.class_id=p_class AND s.session_date BETWEEN start_day AND cutoff;
 SELECT COALESCE(jsonb_agg(to_jsonb(l) ORDER BY l.id),'[]'::jsonb) INTO course_rows FROM schoolnet_private.school_course_links l WHERE l.school_id=p_school AND l.school_year_id=p_year AND l.class_id=p_class;
 SELECT jsonb_build_object('assignments',(SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY x.id),'[]'::jsonb) FROM public.schoolnet_school_student_class_assignments x WHERE x.student_id=p_student AND x.school_year_id=p_year),
 'memberships',(SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY x.id),'[]'::jsonb) FROM public.schoolnet_school_memberships x WHERE x.user_id=p_student AND x.school_id=p_school AND x.member_role='student')) INTO enrollment_rows;
 RETURN encode(sha256(convert_to(jsonb_build_object('sessions',attendance_rows,'courses',course_rows,'enrollment',enrollment_rows,'startsOn',start_day,'endsOn',end_day)::text,'UTF8')),'hex');
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g6b25_attendance_evidence(uuid,uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Genuine authenticated claims, with optional row locking for a sensitive write.
CREATE FUNCTION schoolnet_private.s4g6b25_session(p_lock boolean)
RETURNS void LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
DECLARE actor uuid:=auth.uid(); claims jsonb:=auth.jwt(); sess uuid; exp bigint;
BEGIN
 IF actor IS NULL OR claims->>'sub' IS DISTINCT FROM actor::text OR claims->>'role' IS DISTINCT FROM 'authenticated'
 OR COALESCE(claims->>'session_id','') !~ '^[0-9a-fA-F-]{36}$' OR COALESCE(claims->>'exp','') !~ '^[0-9]{1,12}$'
 THEN RAISE EXCEPTION 'S4G6B25_SESSION_DENIED' USING ERRCODE='42501';END IF;
 sess:=(claims->>'session_id')::uuid;exp:=(claims->>'exp')::bigint;
 IF exp<=extract(epoch FROM clock_timestamp()) OR exp>extract(epoch FROM clock_timestamp()+interval '24 hours')
 THEN RAISE EXCEPTION 'S4G6B25_SESSION_DENIED' USING ERRCODE='42501';END IF;
 IF p_lock THEN
  PERFORM 1 FROM auth.sessions s JOIN auth.users u ON u.id=s.user_id WHERE s.id=sess AND s.user_id=actor AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) AND (u.banned_until IS NULL OR u.banned_until<clock_timestamp()) AND u.deleted_at IS NULL FOR SHARE OF s,u;
 ELSE
  PERFORM 1 FROM auth.sessions s JOIN auth.users u ON u.id=s.user_id WHERE s.id=sess AND s.user_id=actor AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) AND (u.banned_until IS NULL OR u.banned_until<clock_timestamp()) AND u.deleted_at IS NULL;
 END IF;
 IF NOT FOUND THEN RAISE EXCEPTION 'S4G6B25_SESSION_DENIED' USING ERRCODE='42501';END IF;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g6b25_session(boolean) FROM PUBLIC,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION schoolnet_private.s4g6b23_source(p_school uuid,p_period uuid,p_class uuid,p_student uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE yr uuid; dossier jsonb; ranking jsonb; visas jsonb; evidence jsonb; mandate uuid; ia jsonb; identity_proof jsonb;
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
 ia:=schoolnet_private.s4g6b24_read(p_school,p_period,p_class,p_student);
 identity_proof:=jsonb_build_object('recordId',ia->'identity'->'recordId','photoSha256',ia->'identity'->'photoSha256');
 mandate:=(dossier->>'principalMandateId')::uuid;
 RETURN jsonb_build_object('state','ready','mandateId',mandate,'digest',
 encode(sha256(convert_to(jsonb_build_object('rule','PILOT_COUNCIL_V2','dossier',dossier,'ranking',ranking,'subjectVisas',evidence,'identity',identity_proof,'attendance',ia->'attendance','attendanceEvidence',schoolnet_private.s4g6b25_attendance_evidence(p_school,yr,p_period,p_class,p_student))::text,'UTF8')),'hex'));
END $f$;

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
 ident:=(ia->'identity')-'canEdit'-'sourceReference'-'declaredGender';
 -- Do not use self-edited name as verified identity. Optional absent fields stay NULL.
 IF ident->>'recordId' IS NULL OR ident->>'officialName' IS NULL THEN
  RETURN jsonb_build_object('state','identity_pending','source',NULL,'digest',NULL);
 END IF;
 IF council->>'state' IS DISTINCT FROM 'confirmed' THEN
  RETURN jsonb_build_object('state','council_pending','source',NULL,'digest',NULL);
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
 SELECT NULLIF(btrim(pr.full_name),'') INTO STRICT principal_name FROM schoolnet_private.school_class_principal_mandates m JOIN public.profiles pr ON pr.id=m.teacher_id WHERE m.id::text=dossier->>'principalMandateId';
 IF principal_name IS NULL THEN RAISE EXCEPTION 'S4G6B25_PRINCIPAL_NAME' USING ERRCODE='42501';END IF;
 -- asOf is not in the digest: an extra day without a new source is not a change.
 -- captured_at of the immutable snapshot records the actual freeze time.
 details:=jsonb_build_object('format','SCHOOLNET_PROFESSIONAL_A4_V1','pilotOnly',true,'identity',ident,'ranking',ranking,
 'cohortDigest',encode(sha256(convert_to(cohort::text,'UTF8')),'hex'),'subjectVisas',signed,
 'council',jsonb_build_object('eventId',council->'eventId','sourceDigest',council->'expectedDigest','decision',council->'decision'),
 'attendance',attendance,'attendanceDigest',schoolnet_private.s4g6b25_attendance_evidence(p_school,yr,p_period,p_class,p_student),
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
 'frozenDetails',CASE WHEN s.source_projection ? 'professional' THEN (s.source_projection->'professional')-'cohortDigest'-'attendanceDigest'-'subjectVisas' || jsonb_build_object('subjectVisas',(SELECT jsonb_agg(jsonb_build_object('subjectId',v->'subjectId','teacherName',v->'teacherName','visaAt',v->'visaAt') ORDER BY v->>'subjectId') FROM jsonb_array_elements(s.source_projection->'professional'->'subjectVisas') v)) ELSE NULL END,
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
CREATE FUNCTION schoolnet_private.s4g6b25_resubmit(p_case uuid,p_version integer,p_key text,p_expected_digest text,p_ack_unknown boolean)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; s schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE;
 actor uuid:=auth.uid(); prior schoolnet_private.school_bulletin_v2_events%ROWTYPE; live jsonb; digest text;
 new_snapshot uuid; k text; event_time timestamptz; package jsonb;
BEGIN
 IF actor IS NULL OR public.get_my_role()::text IS DISTINCT FROM 'teacher' OR p_version IS NULL OR p_version<1
 OR p_key IS NULL OR char_length(p_key) NOT BETWEEN 8 AND 100 OR p_expected_digest IS NULL OR p_expected_digest !~ '^[0-9a-f]{64}$' OR p_ack_unknown IS NULL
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
 PERFORM schoolnet_private.s4g6b25_session(true);
 s:=schoolnet_private.s4g4b_current_snapshot(c);
 k:='professional-resubmit:'||p_key;
 SELECT * INTO prior FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND idempotency_key=k;
 IF FOUND THEN
  IF prior.actor_id<>actor OR prior.action<>'review_submitted' OR prior.from_version<>p_version+1 OR s.source_digest IS DISTINCT FROM p_expected_digest OR prior.to_version<>c.row_version OR ((s.source_projection->'professional'->'attendance'->>'state'='no_sessions') IS DISTINCT FROM p_ack_unknown)
  OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_class_principal_mandates d
   WHERE d.id::text=s.source_projection->>'principalMandateId' AND d.teacher_id=actor AND schoolnet_private.s4g1_principal_effective(d.id))
  THEN RAISE EXCEPTION 'S4G4B2_IDEMPOTENCY_CONFLICT' USING ERRCODE='42501'; END IF;
  RETURN jsonb_build_object('caseId',c.id,'state',prior.to_state,'version',prior.to_version,'replayed',true);
 END IF;
 IF c.row_version<>p_version THEN RAISE EXCEPTION 'S4G4B2_STALE_VERSION' USING ERRCODE='PT409'; END IF;
 IF c.state NOT IN ('correction_requested','refused') OR c.document_revision>=50
 THEN RAISE EXCEPTION 'S4G4B2_INVALID_STATE' USING ERRCODE='42501'; END IF;
 PERFORM schoolnet_private.s4g6a_scope(c.school_id,c.period_id,c.class_id,c.student_id);
 PERFORM schoolnet_private.s4g6b25_lock_sources();
 package:=schoolnet_private.s4g6b25_package(c.school_id,c.period_id,c.class_id,c.student_id);
 IF package->>'state' IS DISTINCT FROM 'ready' OR package->>'digest' IS DISTINCT FROM p_expected_digest THEN RAISE EXCEPTION 'S4G6B25_SOURCE_CHANGED_OR_INCOMPLETE' USING ERRCODE='PT409';END IF;
 IF (package->'source'->'professional'->'attendance'->>'state'='no_sessions') IS DISTINCT FROM p_ack_unknown THEN RAISE EXCEPTION 'S4G6B25_ATTENDANCE_ACK_REQUIRED' USING ERRCODE='22023';END IF;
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
REVOKE ALL ON FUNCTION schoolnet_private.s4g6b25_resubmit(uuid,integer,text,text,boolean) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4g6b25_resubmit(uuid,integer,text,text,boolean) TO authenticated;
CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_professional_resubmit(p_case_id uuid,p_expected_version integer,p_idempotency_key text,p_expected_digest text,p_ack_unknown boolean)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g6b25_resubmit(p_case_id,p_expected_version,p_idempotency_key,p_expected_digest,p_ack_unknown);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_v2_pilot_professional_resubmit(uuid,integer,text,text,boolean) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.schoolnet_bulletin_v2_pilot_professional_resubmit(uuid,integer,text,text,boolean) TO authenticated;
CREATE OR REPLACE FUNCTION schoolnet_private.s4g4b_decide(p_case uuid,p_action text,p_version integer,p_key text,p_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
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
 IF s.source_projection ? 'professional' THEN PERFORM schoolnet_private.s4g6b25_session(true);END IF;
 k:='pedagogical-decision:'||p_key;
 SELECT * INTO prior FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND idempotency_key=k;
 IF FOUND THEN
  IF prior.actor_id<>actor OR prior.action<>p_action OR prior.from_version<>p_version OR prior.reason IS DISTINCT FROM reason OR (s.source_projection ? 'professional' AND prior.to_version<>c.row_version)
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
   PERFORM schoolnet_private.s4g6a_scope(c.school_id,c.period_id,c.class_id,c.student_id);
   PERFORM schoolnet_private.s4g6b25_lock_sources();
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
-- Reserve an exact immutable document before any upload. A failed upload or
-- a source change leaves a trace; never automatically remove a possible registered object.
CREATE TABLE schoolnet_private.school_bulletin_v2_pdf_intents(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),school_id uuid NOT NULL,case_id uuid NOT NULL,snapshot_id uuid NOT NULL,
 document_revision integer NOT NULL CHECK(document_revision BETWEEN 2 AND 50),case_version integer NOT NULL CHECK(case_version BETWEEN 1 AND 200),
 source_digest text NOT NULL CHECK(source_digest ~ '^[0-9a-f]{64}$'),pdf_sha256 text NOT NULL CHECK(pdf_sha256 ~ '^[0-9a-f]{64}$'),
 bytes integer NOT NULL CHECK(bytes BETWEEN 500 AND 1048576),object_path text NOT NULL UNIQUE,
 format text NOT NULL CHECK(format='SCHOOLNET_PROFESSIONAL_A4_V1'),actor_id uuid NOT NULL REFERENCES public.profiles(id),
 reserved_at timestamptz NOT NULL DEFAULT clock_timestamp(),UNIQUE(school_id,snapshot_id),
 FOREIGN KEY(school_id,case_id) REFERENCES schoolnet_private.school_bulletin_v2_cases(school_id,id),
 FOREIGN KEY(school_id,snapshot_id) REFERENCES schoolnet_private.school_bulletin_v2_snapshots(school_id,id)
);
ALTER TABLE schoolnet_private.school_bulletin_v2_pdf_intents ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE schoolnet_private.school_bulletin_v2_pdf_intents FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER s4g6b25_intent_immutable BEFORE UPDATE OR DELETE ON schoolnet_private.school_bulletin_v2_pdf_intents FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4d3k_immutable();

CREATE FUNCTION schoolnet_private.s4g6b25_approved_source(p_case uuid)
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
 IF c.document_revision<2 OR s.source_projection->'professional'->>'format' IS DISTINCT FROM 'SCHOOLNET_PROFESSIONAL_A4_V1' THEN RAISE EXCEPTION 'S4G6B25_FORMAT_REQUIRED' USING ERRCODE='42501';END IF;
 IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_class_principal_mandates d
 WHERE d.id::text=s.source_projection->>'principalMandateId' AND d.teacher_id=c.requester_id
 AND d.school_id=c.school_id AND d.class_id=c.class_id AND d.school_year_id=c.school_year_id
 AND schoolnet_private.s4g1_principal_effective(d.id))
 THEN RAISE EXCEPTION 'S4G6B_MANDATE_REVOKED' USING ERRCODE='42501';END IF;
 live:=schoolnet_private.s4g6b25_package(c.school_id,c.period_id,c.class_id,c.student_id)->'source';
 IF encode(sha256(convert_to(live::text,'UTF8')),'hex') IS DISTINCT FROM s.source_digest
 THEN RAISE EXCEPTION 'S4G6B_OBSOLETE_SOURCE' USING ERRCODE='42501';END IF;
 RETURN jsonb_build_object('caseId',c.id,'schoolId',c.school_id,'schoolYearId',c.school_year_id,'classId',c.class_id,
 'periodId',c.period_id,'studentId',c.student_id,'snapshotId',s.id,'documentRevision',c.document_revision,
 'sourceDigest',s.source_digest,'projection',s.source_projection,'caseState',c.state);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g6b25_approved_source(uuid) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION schoolnet_pdf_worker_private.s4g6b25_worker(p_actor uuid,p_session uuid,p_exp bigint,p_case uuid,p_version integer,p_action text,p_sha text,p_bytes integer,p_fp text,p_format text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; a schoolnet_private.school_bulletin_v2_pdf_artifacts%ROWTYPE;
 v schoolnet_private.school_bulletin_v2_pilot_visas%ROWTYPE; src jsonb; path text; fp text; digest text; before_sub text:=current_setting('request.jwt.claim.sub',true); before_claims text:=current_setting('request.jwt.claims',true); result jsonb; intent schoolnet_private.school_bulletin_v2_pdf_intents%ROWTYPE; photo bytea; photo_id uuid;
BEGIN
 IF p_actor IS DISTINCT FROM '616cd60a-5d06-4451-8e85-9fcc583f2774'::uuid OR p_session IS NULL OR p_exp IS NULL
 OR p_exp<=extract(epoch FROM clock_timestamp()) OR p_exp>extract(epoch FROM clock_timestamp()+interval '24 hours')
 OR p_case IS NULL OR p_version IS NULL OR p_version NOT BETWEEN 1 AND 200
 OR p_action IS NULL OR p_action NOT IN ('source','reserve','inspect','register','preview','visa') OR p_format IS DISTINCT FROM 'SCHOOLNET_PROFESSIONAL_A4_V1'
 OR NOT EXISTS(SELECT 1 FROM auth.sessions s JOIN auth.users u ON u.id=s.user_id
 WHERE s.id=p_session AND s.user_id=p_actor AND (s.not_after IS NULL OR s.not_after>clock_timestamp())
 AND (u.banned_until IS NULL OR u.banned_until<clock_timestamp()) AND u.deleted_at IS NULL)
 THEN RAISE EXCEPTION 'S4G6B_SESSION_DENIED' USING ERRCODE='42501';END IF;
 PERFORM set_config('request.jwt.claim.sub',p_actor::text,true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',p_actor,'role','authenticated','session_id',p_session,'exp',p_exp)::text,true);
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case;
 IF NOT FOUND OR c.row_version IS DISTINCT FROM p_version THEN RAISE EXCEPTION 'S4G6B_VERSION' USING ERRCODE='PT409';END IF;
 IF p_action IN ('reserve','register','visa') THEN
  PERFORM 1 FROM public.classes WHERE id=c.class_id FOR UPDATE;
  SELECT * INTO STRICT c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case FOR UPDATE;
  IF c.row_version IS DISTINCT FROM p_version THEN RAISE EXCEPTION 'S4G6B_VERSION' USING ERRCODE='PT409';END IF;
  -- Bound the live session through commit. No whole-school locks for preparation.
  PERFORM 1 FROM auth.sessions s JOIN auth.users u ON u.id=s.user_id WHERE s.id=p_session AND s.user_id=p_actor
  AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) AND (u.banned_until IS NULL OR u.banned_until<clock_timestamp()) AND u.deleted_at IS NULL FOR SHARE OF s,u;
  IF NOT FOUND OR p_exp<=extract(epoch FROM clock_timestamp()) THEN RAISE EXCEPTION 'S4G6B_SESSION_DENIED' USING ERRCODE='42501';END IF;
 END IF;
 IF p_action IN ('reserve','register','visa') THEN
  PERFORM schoolnet_private.s4g6a_scope(c.school_id,c.period_id,c.class_id,c.student_id);
  PERFORM schoolnet_private.s4g6b25_lock_sources();
 END IF;
 src:=schoolnet_private.s4g6b25_approved_source(c.id);
 IF src->>'snapshotId' IS DISTINCT FROM c.snapshot_id::text OR src->>'documentRevision' IS DISTINCT FROM c.document_revision::text OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_cases x WHERE x.id=c.id AND x.row_version=p_version AND x.snapshot_id=c.snapshot_id AND x.state='approved') THEN RAISE EXCEPTION 'S4G6B25_SOURCE_VERSION_CHANGED' USING ERRCODE='PT409';END IF;
 digest:=src->>'sourceDigest';
 SELECT * INTO a FROM schoolnet_private.school_bulletin_v2_pdf_artifacts x
 WHERE x.school_id=c.school_id AND x.case_id=c.id AND x.document_revision=c.document_revision;
 IF a.id IS NOT NULL AND (a.snapshot_id IS DISTINCT FROM c.snapshot_id OR a.source_digest IS DISTINCT FROM digest
 OR a.prepared_case_version IS DISTINCT FROM c.row_version) THEN RAISE EXCEPTION 'S4G6B_MANIFEST_MISMATCH' USING ERRCODE='42501';END IF;
 IF p_action='source' THEN
  IF a.id IS NOT NULL THEN result:=jsonb_build_object('exists',true); PERFORM set_config('request.jwt.claim.sub',COALESCE(before_sub,''),true); PERFORM set_config('request.jwt.claims',COALESCE(before_claims,''),true); RETURN result;END IF;
  IF src->'projection'->'professional'->'identity'->>'photoState'='recorded' THEN
   photo_id:=(src->'projection'->'professional'->'identity'->>'recordId')::uuid;
   SELECT e.photo_bytes INTO STRICT photo FROM schoolnet_private.school_student_identity_events e WHERE e.id=photo_id AND e.school_id=c.school_id AND e.school_year_id=c.school_year_id AND e.student_id=c.student_id;
   IF photo IS NULL OR encode(sha256(photo),'hex') IS DISTINCT FROM src->'projection'->'professional'->'identity'->>'photoSha256' THEN RAISE EXCEPTION 'S4G6B25_PHOTO_MISMATCH' USING ERRCODE='42501';END IF;
   src:=src||jsonb_build_object('photoBase64',replace(encode(photo,'base64'),chr(10),''));
  END IF;
  result:=jsonb_build_object('exists',false,'source',src); PERFORM set_config('request.jwt.claim.sub',COALESCE(before_sub,''),true); PERFORM set_config('request.jwt.claims',COALESCE(before_claims,''),true); RETURN result;
 END IF;
 IF p_action='preview' OR p_action='visa' THEN
  IF a.id IS NULL OR p_sha IS DISTINCT FROM a.pdf_sha256 OR p_bytes IS DISTINCT FROM a.bytes THEN RAISE EXCEPTION 'S4G6B_PDF_REQUIRED' USING ERRCODE='42501';END IF;
 END IF;
 IF p_sha IS NULL OR p_sha !~ '^[0-9a-f]{64}$' OR p_bytes IS NULL OR p_bytes NOT BETWEEN 500 AND 1048576
 THEN RAISE EXCEPTION 'S4G6B_PDF_INVALID' USING ERRCODE='22023';END IF;
 path:=concat_ws('/',c.school_id,c.school_year_id,c.class_id,c.period_id,c.id,'revision-'||c.document_revision||'-'||digest||'-'||p_sha||'.pdf');
 SELECT * INTO intent FROM schoolnet_private.school_bulletin_v2_pdf_intents x WHERE x.school_id=c.school_id AND x.snapshot_id=c.snapshot_id;
 IF intent.id IS NULL AND p_action='reserve' AND a.id IS NULL THEN
  INSERT INTO schoolnet_private.school_bulletin_v2_pdf_intents(school_id,case_id,snapshot_id,document_revision,case_version,source_digest,pdf_sha256,bytes,object_path,format,actor_id)
  VALUES(c.school_id,c.id,c.snapshot_id,c.document_revision,c.row_version,digest,p_sha,p_bytes,path,p_format,p_actor) RETURNING * INTO intent;
 END IF;
 IF intent.id IS NULL OR intent.case_id IS DISTINCT FROM c.id OR intent.document_revision IS DISTINCT FROM c.document_revision OR intent.case_version IS DISTINCT FROM c.row_version OR intent.source_digest IS DISTINCT FROM digest OR intent.pdf_sha256 IS DISTINCT FROM p_sha OR intent.bytes IS DISTINCT FROM p_bytes OR intent.object_path IS DISTINCT FROM path OR intent.actor_id IS DISTINCT FROM p_actor OR intent.format IS DISTINCT FROM p_format THEN RAISE EXCEPTION 'S4G6B25_RESERVATION_REQUIRED_OR_CHANGED' USING ERRCODE='42501';END IF;
 IF p_action='reserve' THEN
  result:=jsonb_build_object('path',path,'sha256',p_sha,'bytes',p_bytes,'reserved',true); PERFORM set_config('request.jwt.claim.sub',COALESCE(before_sub,''),true); PERFORM set_config('request.jwt.claims',COALESCE(before_claims,''),true); RETURN result;
 END IF;
 -- Bind metadata through the SQL manifest/visa transaction, without locking the
 -- entire Storage catalogue or holding a lock across HTTP.
 IF p_action IN ('register','visa') THEN
  BEGIN
   PERFORM 1 FROM storage.buckets b WHERE b.id='schoolnet-v2-pilot-private-pdf' AND NOT b.public AND b.file_size_limit=1048576 AND b.allowed_mime_types=ARRAY['application/pdf']::text[] FOR SHARE OF b NOWAIT;
   IF NOT FOUND THEN RAISE EXCEPTION 'S4G6B25_PRIVATE_BUCKET_REQUIRED' USING ERRCODE='42501';END IF;
   PERFORM 1 FROM storage.objects o WHERE o.bucket_id='schoolnet-v2-pilot-private-pdf' AND o.name=path FOR SHARE OF o NOWAIT;
   IF NOT FOUND THEN RAISE EXCEPTION 'S4G6B_PRIVATE_OBJECT_REQUIRED' USING ERRCODE='42501';END IF;
  EXCEPTION WHEN lock_not_available THEN RAISE EXCEPTION 'S4G6B25_STORAGE_BUSY_RETRY' USING ERRCODE='PT409';
  END;
 END IF;
 fp:=schoolnet_private.s4g6b_object_fingerprint(path,p_bytes);
 IF fp IS NULL THEN RAISE EXCEPTION 'S4G6B_PRIVATE_OBJECT_REQUIRED' USING ERRCODE='42501';END IF;
 IF a.id IS NOT NULL AND (a.object_path IS DISTINCT FROM path OR a.pdf_sha256 IS DISTINCT FROM p_sha
 OR a.bytes IS DISTINCT FROM p_bytes OR a.object_fingerprint IS DISTINCT FROM fp)
 THEN RAISE EXCEPTION 'S4G6B_OBJECT_CHANGED' USING ERRCODE='PT409';END IF;
 IF p_action IN ('inspect','preview') THEN
  result:=jsonb_build_object('path',path,'fingerprint',fp,'sha256',p_sha,'bytes',p_bytes); PERFORM set_config('request.jwt.claim.sub',COALESCE(before_sub,''),true); PERFORM set_config('request.jwt.claims',COALESCE(before_claims,''),true); RETURN result;
 END IF;
 IF p_fp IS DISTINCT FROM fp THEN RAISE EXCEPTION 'S4G6B_OBJECT_CHANGED' USING ERRCODE='PT409';END IF;
 IF p_action='register' THEN
  IF a.id IS NULL THEN
   INSERT INTO schoolnet_private.school_bulletin_v2_pdf_artifacts(school_id,case_id,snapshot_id,document_revision,bucket_id,object_path,pdf_sha256,source_digest,bytes,object_fingerprint,prepared_by,prepared_case_version)
   VALUES(c.school_id,c.id,c.snapshot_id,c.document_revision,'schoolnet-v2-pilot-private-pdf',path,p_sha,digest,p_bytes,fp,p_actor,c.row_version) RETURNING * INTO a;
  END IF;
  result:=jsonb_build_object('caseId',c.id,'version',c.row_version,'pdfPrepared',true); PERFORM set_config('request.jwt.claim.sub',COALESCE(before_sub,''),true); PERFORM set_config('request.jwt.claims',COALESCE(before_claims,''),true); RETURN result;
 END IF;
 -- A separate visa ledger bound to this exact approved revision and PDF.
 INSERT INTO schoolnet_private.school_bulletin_v2_pilot_visas(artifact_id,actor_id,case_version,pdf_sha256)
 VALUES(a.id,p_actor,c.row_version,p_sha) ON CONFLICT(artifact_id) DO NOTHING;
 SELECT * INTO STRICT v FROM schoolnet_private.school_bulletin_v2_pilot_visas WHERE artifact_id=a.id;
 IF v.case_version<>c.row_version OR v.pdf_sha256<>p_sha OR v.actor_id<>p_actor THEN RAISE EXCEPTION 'S4G6B_VISA_MISMATCH' USING ERRCODE='42501';END IF;
 result:=jsonb_build_object('caseId',c.id,'version',c.row_version,'visaAt',v.created_at); PERFORM set_config('request.jwt.claim.sub',COALESCE(before_sub,''),true); PERFORM set_config('request.jwt.claims',COALESCE(before_claims,''),true); RETURN result;
EXCEPTION WHEN OTHERS THEN
 PERFORM set_config('request.jwt.claim.sub',COALESCE(before_sub,''),true); PERFORM set_config('request.jwt.claims',COALESCE(before_claims,''),true);
 RAISE;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_pdf_worker_private.s4g6b25_worker(uuid,uuid,bigint,uuid,integer,text,text,integer,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION schoolnet_pdf_worker_private.s4g6b25_worker(uuid,uuid,bigint,uuid,integer,text,text,integer,text,text) TO service_role;
CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_professional_pdf_worker(p_actor uuid,p_session uuid,p_exp bigint,p_case_id uuid,p_expected_version integer,p_action text,p_pdf_sha256 text,p_bytes integer,p_fingerprint text,p_format text)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_pdf_worker_private.s4g6b25_worker(p_actor,p_session,p_exp,p_case_id,p_expected_version,p_action,p_pdf_sha256,p_bytes,p_fingerprint,p_format);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_v2_pilot_professional_pdf_worker(uuid,uuid,bigint,uuid,integer,text,text,integer,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.schoolnet_bulletin_v2_pilot_professional_pdf_worker(uuid,uuid,bigint,uuid,integer,text,text,integer,text,text) TO service_role;

CREATE OR REPLACE FUNCTION schoolnet_private.s4g6b_controls(p_case uuid,p_version integer)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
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
  BEGIN
   IF c.document_revision>=2 THEN PERFORM schoolnet_private.s4g6b25_approved_source(c.id);ELSE PERFORM schoolnet_private.s4g6b_approved_source(c.id);END IF;ready:=true;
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
END $f$;
NOTIFY pgrst,'reload schema';
COMMIT;
