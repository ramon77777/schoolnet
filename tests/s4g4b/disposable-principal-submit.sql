-- S4-G.4-B1: DISPOSABLE ONLY. Never install on hosted Supabase.
-- Reuse D3k cases/snapshots/events. New pedagogical policy is deliberately
-- blocked by existing D4-D8 decisions/PDF/publication until their adaptation.
DO $guard$
BEGIN
 IF to_regclass('schoolnet_private.school_bulletin_v2_cases') IS NULL
 OR to_regclass('schoolnet_private.school_bulletin_pedagogical_draft_events') IS NULL
 OR (SELECT count(*) FROM public.schoolnet_schools)<>2
 OR NOT EXISTS(SELECT 1 FROM public.schoolnet_schools WHERE id='00000000-0000-4000-8000-000000000010')
 OR NOT EXISTS(SELECT 1 FROM public.schoolnet_schools WHERE id='00000000-0000-4000-8000-000000000011')
 OR (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_cases)<>0
 OR (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_policy_versions)<>0
 THEN RAISE EXCEPTION 'S4G4B_FRESH_DISPOSABLE_ONLY'; END IF;
END $guard$;


-- S4-G.4-B2: exact D3b/G4A eligibility query reused for a private evidence
-- fingerprint (scores, source publication times, assessment coefficients).
CREATE FUNCTION schoolnet_private.s4g4b_evidence_digest(
 p_school_id uuid, p_period_id uuid, p_class_id uuid, p_student_id uuid
) RETURNS text
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC'
AS $report$
DECLARE
 v_year uuid;
 v_curriculum uuid;
 v_student_name text;
 v_roster_count integer;
 v_enrollment_state text := 'active';
 v_expected jsonb := '[]'::jsonb;
 v_eligible jsonb := '[]'::jsonb;
 v_evaluations jsonb := '[]'::jsonb;
 v_average jsonb;
 v_subjects jsonb := '[]'::jsonb;
 v_subject_count integer;
BEGIN
 -- Rechecks actual class principal mandate or school administrator scope.
 v_year := schoolnet_private.s4g4_read_scope(
  p_school_id,p_period_id,p_class_id
 );
 IF p_student_id IS NULL THEN
  RAISE EXCEPTION 'S4D3B_ACCESS_DENIED' USING ERRCODE='42501';
 END IF;

 -- Student must belong to the requested class, school and year through both
 -- current class assignment and active (not revoked) school membership.
 SELECT NULLIF(btrim(p.full_name),'') INTO v_student_name
 FROM public.schoolnet_school_student_class_assignments sa
 JOIN public.schoolnet_school_memberships sm
  ON sm.school_id=sa.school_id AND sm.user_id=sa.student_id
  AND sm.member_role='student' AND sm.status='active'
  AND sm.revoked_at IS NULL
 JOIN public.profiles p
  ON p.id=sa.student_id AND p.role::text='student'
 WHERE sa.student_id=p_student_id AND sa.school_id=p_school_id
  AND sa.school_year_id=v_year AND sa.class_id=p_class_id
  AND sa.status='active' AND sa.revoked_at IS NULL;
 IF v_student_name IS NULL THEN
  RAISE EXCEPTION 'S4D3B_ACCESS_DENIED' USING ERRCODE='42501';
 END IF;

 SELECT count(*) INTO v_roster_count
 FROM public.schoolnet_school_student_class_assignments sa
 JOIN public.schoolnet_school_memberships sm
  ON sm.school_id=sa.school_id AND sm.user_id=sa.student_id
  AND sm.member_role='student' AND sm.status='active'
  AND sm.revoked_at IS NULL
 JOIN public.profiles p ON p.id=sa.student_id AND p.role::text='student'
 WHERE sa.school_id=p_school_id AND sa.school_year_id=v_year
  AND sa.class_id=p_class_id AND sa.status='active' AND sa.revoked_at IS NULL;
 IF v_roster_count>250 THEN
  RAISE EXCEPTION 'S4D3B_TOO_MANY_STUDENTS' USING ERRCODE='54000';
 END IF;

 SELECT ca.id INTO v_curriculum
 FROM schoolnet_private.school_official_curricula ca
 WHERE ca.school_id=p_school_id AND ca.school_year_id=v_year
  AND ca.class_id=p_class_id AND ca.period_id=p_period_id
  AND ca.status='approved';
 IF v_curriculum IS NULL THEN
  RAISE EXCEPTION 'S4D3B_CURRICULUM_NOT_APPROVED' USING ERRCODE='42501';
 END IF;

 SELECT count(*) INTO v_subject_count
 FROM schoolnet_private.school_official_curriculum_subjects
 WHERE curriculum_id=v_curriculum;
 IF v_subject_count<1 OR v_subject_count>60 THEN
  RAISE EXCEPTION 'S4D3B_INVALID_CURRICULUM' USING ERRCODE='22023';
 END IF;
 SELECT COALESCE(jsonb_agg(jsonb_build_object(
  'subjectId',cs.subject_id::text,
  'coefficient',coef.coefficient,
  'participation','required'
 ) ORDER BY subj.sort_order,subj.name,cs.subject_id),'[]'::jsonb)
 INTO v_expected
 FROM schoolnet_private.school_official_curriculum_subjects cs
 JOIN public.academic_subjects subj
  ON subj.id=cs.subject_id AND subj.is_active
 LEFT JOIN schoolnet_private.school_period_subject_coefficients coef
  ON coef.period_id=p_period_id AND coef.class_id=p_class_id
  AND coef.subject_id=cs.subject_id
 WHERE cs.curriculum_id=v_curriculum;
 IF jsonb_array_length(v_expected)<>v_subject_count THEN
  RAISE EXCEPTION 'S4D3B_INACTIVE_EXPECTED_SUBJECT' USING ERRCODE='42501';
 END IF;

 -- Exactly the same eligible school links/teachers/assessments as C3-C3.
 -- DISTINCT prevents double-counting an assessment in concurrent teaching.
 WITH eligible AS (
  SELECT DISTINCT a.id AS assessment_id,cl.subject_id,
   setting.coefficient,a.max_score
  FROM schoolnet_private.school_official_assessment_coefficients setting
  JOIN public.assessments a
   ON a.id=setting.assessment_id AND a.status::text IN ('published','closed')
  JOIN schoolnet_private.school_assessment_links al
   ON al.assessment_id=a.id AND al.status='active' AND al.revoked_at IS NULL
  JOIN schoolnet_private.school_course_links cl
   ON cl.id=al.school_course_link_id AND cl.course_id=a.course_id
   AND cl.school_id=p_school_id AND cl.school_year_id=v_year
   AND cl.class_id=p_class_id AND cl.status='active'
   AND cl.revoked_at IS NULL AND cl.teacher_id=a.created_by
  JOIN public.courses course
   ON course.id=cl.course_id AND course.created_by=cl.teacher_id
   AND course.status::text='active'
  JOIN public.schoolnet_school_teacher_subject_assignments ta
   ON ta.id=cl.teacher_assignment_id
   AND ta.school_id=cl.school_id AND ta.school_year_id=cl.school_year_id
   AND ta.class_id=cl.class_id AND ta.subject_id=cl.subject_id
   AND ta.teacher_id=cl.teacher_id
   AND ta.status='active' AND ta.revoked_at IS NULL
  JOIN public.schoolnet_school_memberships tm
   ON tm.school_id=p_school_id AND tm.user_id=cl.teacher_id
   AND tm.member_role='teacher' AND tm.status='active'
   AND tm.revoked_at IS NULL
  JOIN public.profiles teacher
   ON teacher.id=cl.teacher_id AND teacher.role::text='teacher'
  JOIN schoolnet_private.school_official_curriculum_subjects cs
   ON cs.curriculum_id=v_curriculum AND cs.subject_id=cl.subject_id
  WHERE setting.period_id=p_period_id AND setting.include_in_average=true
 )
 SELECT COALESCE(jsonb_agg(jsonb_build_object(
  'assessment_id',e.assessment_id,
  'subject_id',e.subject_id,
  'coefficient',e.coefficient,
  'max_score',e.max_score
 ) ORDER BY e.assessment_id),'[]'::jsonb)
 INTO v_eligible FROM eligible e;
 IF jsonb_array_length(v_eligible)>500 THEN
  RAISE EXCEPTION 'S4D3B_TOO_MANY_ASSESSMENTS' USING ERRCODE='54000';
 END IF;

 -- Ambiguous simultaneous class assignments are not considered completed.
 IF (SELECT count(*)
  FROM public.schoolnet_school_student_class_assignments sa
  WHERE sa.student_id=p_student_id AND sa.school_year_id=v_year
   AND sa.status='active' AND sa.revoked_at IS NULL)<>1
 THEN v_enrollment_state:='transfer_review'; END IF;

 -- Internal raw notes are never returned to the public API.
 SELECT COALESCE(jsonb_agg(jsonb_build_object(
   'assessmentId',e.assessment_id::text,
   'subjectId',e.subject_id::text,'coefficient',e.coefficient,
   'includeInAverage',true,
   'status',CASE WHEN sub.status::text='published'
       AND sub.published_at IS NOT NULL AND sub.score IS NOT NULL
       AND e.max_score>0 AND sub.score>=0 AND sub.score<=e.max_score
       THEN 'published' ELSE 'unpublished' END,
   'score',CASE WHEN sub.status::text='published'
       AND sub.published_at IS NOT NULL AND sub.score IS NOT NULL
       AND e.max_score>0 AND sub.score>=0 AND sub.score<=e.max_score
       THEN sub.score ELSE NULL END,
   'maxScore',CASE WHEN e.max_score>0 THEN e.max_score ELSE NULL END,
   'publishedAt',CASE WHEN sub.status::text='published'
       AND sub.published_at IS NOT NULL AND sub.score IS NOT NULL
       AND e.max_score>0 AND sub.score>=0 AND sub.score<=e.max_score
       THEN sub.published_at::text ELSE NULL END
 ) ORDER BY e.assessment_id),'[]'::jsonb)
 INTO v_evaluations
 FROM jsonb_to_recordset(v_eligible) AS e(
  assessment_id uuid,subject_id uuid,coefficient numeric,max_score numeric
 )
 LEFT JOIN public.assessment_submissions sub
  ON sub.assessment_id=e.assessment_id AND sub.student_id=p_student_id;


 -- No raw grade leaves this private digest helper.
 RETURN encode(sha256(convert_to(jsonb_build_object('curriculumId',v_curriculum,
  'expected',v_expected,'evaluations',v_evaluations,'enrollment',v_enrollment_state)::text,'UTF8')),'hex');
END $report$;

REVOKE ALL ON FUNCTION schoolnet_private.s4g4b_evidence_digest(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated;

-- One stable statement snapshot for the projection, contributions and evidence.
-- Permission flags are deliberately excluded from the immutable source.
CREATE FUNCTION schoolnet_private.s4g4b_live_source(p_school uuid,p_period uuid,p_class uuid,p_student uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE yr uuid; mandate uuid; dossier jsonb;
BEGIN
 yr:=schoolnet_private.s4g4_read_scope(p_school,p_period,p_class);
 IF NOT schoolnet_private.s4g4_student_current(p_school,p_class,yr,p_student) THEN RAISE EXCEPTION 'S4G4B_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 SELECT d.id INTO mandate FROM schoolnet_private.school_class_principal_mandates d
 WHERE d.school_id=p_school AND d.class_id=p_class AND d.school_year_id=yr AND schoolnet_private.s4g1_principal_effective(d.id);
 IF NOT FOUND THEN RAISE EXCEPTION 'S4G4B_PRINCIPAL_REQUIRED' USING ERRCODE='42501'; END IF;
 dossier:=schoolnet_private.s4g4_coordination_preview(p_school,p_period,p_class,p_student);
 IF dossier->>'projection' IS DISTINCT FROM 'schoolnet_v2_pedagogical_draft_v1'
 OR dossier->>'state' IS DISTINCT FROM 'ready'
 OR dossier->'previewOnly' IS DISTINCT FROM 'true'::jsonb
 OR dossier->>'schoolId' IS DISTINCT FROM p_school::text
 OR dossier->>'schoolYearId' IS DISTINCT FROM yr::text
 OR dossier->>'classId' IS DISTINCT FROM p_class::text
 OR dossier->>'periodId' IS DISTINCT FROM p_period::text
 OR dossier->>'studentId' IS DISTINCT FROM p_student::text
 OR jsonb_typeof(dossier->'averageOn20') IS DISTINCT FROM 'number'
 OR jsonb_typeof(dossier->'subjects') IS DISTINCT FROM 'array'
 OR jsonb_typeof(dossier->'comments') IS DISTINCT FROM 'array'
 OR COALESCE((dossier->>'expectedSubjects')::integer,0)<1
 OR dossier->>'readySubjects' IS DISTINCT FROM dossier->>'expectedSubjects'
 OR jsonb_array_length(dossier->'subjects')<>(dossier->>'expectedSubjects')::integer
 THEN RAISE EXCEPTION 'S4G4B_INCOMPLETE_RESULTS' USING ERRCODE='42501'; END IF;
 IF EXISTS(SELECT 1 FROM jsonb_array_elements(dossier->'subjects') s
  WHERE NOT EXISTS(SELECT 1 FROM jsonb_array_elements(dossier->'comments') x
   WHERE x->>'subjectId'=s->>'subjectId' AND char_length(btrim(x->>'body')) BETWEEN 1 AND 1000))
 OR (SELECT count(*) FROM jsonb_array_elements(dossier->'comments') x
 WHERE x->'subjectId'='null'::jsonb AND char_length(btrim(x->>'body')) BETWEEN 1 AND 1000)<>1
 THEN RAISE EXCEPTION 'S4G4B_APPRECIATIONS_REQUIRED' USING ERRCODE='42501'; END IF;
 RETURN (dossier-'canEditGeneral')||jsonb_build_object('principalMandateId',mandate,'sourceEvidenceDigest',schoolnet_private.s4g4b_evidence_digest(p_school,p_period,p_class,p_student));

END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g4b_live_source(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated;
CREATE FUNCTION schoolnet_private.s4g4b_principal_submit(p_school uuid,p_period uuid,p_class uuid,p_student uuid,p_key text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path=pg_catalog SET timezone='UTC' AS $fn$
DECLARE
 actor uuid:=auth.uid(); yr uuid; mandate uuid; policy uuid;
 dossier jsonb; digest text; snapshot_id uuid; case_id uuid;
 existing schoolnet_private.school_bulletin_v2_cases%ROWTYPE;
 v_open_key text; v_event_time timestamptz;
BEGIN
 IF actor IS NULL OR public.get_my_role()::text IS DISTINCT FROM 'teacher'
 OR p_key IS NULL OR char_length(p_key) NOT BETWEEN 8 AND 100
 OR p_student IS NULL THEN RAISE EXCEPTION 'S4G4B_DENIED' USING ERRCODE='42501'; END IF;
 -- Same class lock as designation; do not bypass the active mandate.
 SELECT c.school_year_id INTO yr FROM public.classes c
 JOIN schoolnet_private.school_grading_periods p ON p.id=p_period AND p.school_id=c.school_id AND p.school_year_id=c.school_year_id
 WHERE c.id=p_class AND c.school_id=p_school AND c.learning_context='school'
 FOR UPDATE OF c;
 IF NOT FOUND OR NOT schoolnet_private.s4g1_is_class_principal(p_school,p_class,yr)
 OR NOT schoolnet_private.s4g4_student_current(p_school,p_class,yr,p_student)
 THEN RAISE EXCEPTION 'S4G4B_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 SELECT d.id INTO STRICT mandate FROM schoolnet_private.school_class_principal_mandates d
 WHERE d.school_id=p_school AND d.class_id=p_class AND d.school_year_id=yr AND d.teacher_id=actor
 AND schoolnet_private.s4g1_principal_effective(d.id);
 IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_grants g
 WHERE g.school_id=p_school AND g.user_id=actor AND g.capability='submit'
 AND g.mandate_verified AND g.revoked_at IS NULL AND g.valid_from<=now() AND g.valid_until>now())
 THEN RAISE EXCEPTION 'S4G4B_SUBMIT_GRANT_REQUIRED' USING ERRCODE='42501'; END IF;
 -- This is an explicit fictitious policy, not a claim of national requirements.
 SELECT p.id INTO policy FROM schoolnet_private.school_bulletin_v2_policy_versions p
 WHERE p.school_id=p_school AND p.school_year_id=yr AND p.class_id=p_class AND p.period_id=p_period
 AND p.status='approved' AND p.required_fields='["subject_appreciations","general_appreciation"]'::jsonb
 FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'S4G4B_PEDAGOGICAL_POLICY_REQUIRED' USING ERRCODE='42501'; END IF;
 v_open_key:='principal-open:'||p_key;
 SELECT * INTO existing FROM schoolnet_private.school_bulletin_v2_cases c
 WHERE c.school_id=p_school AND c.school_year_id=yr AND c.class_id=p_class AND c.period_id=p_period AND c.student_id=p_student;
 IF FOUND THEN
  IF existing.open_key=v_open_key AND existing.requester_id=actor
  AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_snapshots s WHERE s.id=existing.snapshot_id
   AND s.school_id=p_school AND s.policy_id=policy AND s.source_projection->>'principalMandateId'=mandate::text)
  AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events e WHERE e.case_id=existing.id
   AND e.actor_id=actor AND e.action='review_submitted' AND e.idempotency_key='principal-submit:'||p_key
   AND e.from_version=1 AND e.to_version=2)
  THEN RETURN jsonb_build_object('caseId',existing.id,'state','submitted','version',2,'replayed',true); END IF;
  RAISE EXCEPTION 'S4G4B_CASE_EXISTS' USING ERRCODE='23505';
 END IF;
 -- One stable, server-derived source, including the private evidence fingerprint.
 dossier:=schoolnet_private.s4g4b_live_source(p_school,p_period,p_class,p_student);
 IF dossier->>'principalMandateId' IS DISTINCT FROM mandate::text THEN RAISE EXCEPTION 'S4G4B_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 digest:=encode(sha256(convert_to(dossier::text,'UTF8')),'hex');
 INSERT INTO schoolnet_private.school_bulletin_v2_snapshots(school_id,school_year_id,class_id,period_id,student_id,policy_id,source_projection,source_digest)
 VALUES(p_school,yr,p_class,p_period,p_student,policy,dossier,digest) RETURNING id INTO snapshot_id;
 INSERT INTO schoolnet_private.school_bulletin_v2_cases(school_id,school_year_id,class_id,period_id,student_id,snapshot_id,open_key,state,requester_id,row_version)
 VALUES(p_school,yr,p_class,p_period,p_student,snapshot_id,v_open_key,'submitted',actor,2) RETURNING id INTO case_id;
 -- The existing audit reader sorts by timestamp/id: preserve causal order even
 -- though the two events are written in one transaction.
 v_event_time:=clock_timestamp();
 INSERT INTO schoolnet_private.school_bulletin_v2_events(school_id,case_id,actor_id,action,from_state,to_state,from_version,to_version,idempotency_key,created_at)
 VALUES(p_school,case_id,actor,'case_opened','none','draft',0,1,v_open_key,v_event_time),
 (p_school,case_id,actor,'review_submitted','draft','submitted',1,2,'principal-submit:'||p_key,v_event_time+interval '1 microsecond');
 RETURN jsonb_build_object('caseId',case_id,'state','submitted','version',2,'replayed',false);
END $fn$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g4b_principal_submit(uuid,uuid,uuid,uuid,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4g4b_principal_submit(uuid,uuid,uuid,uuid,text) TO authenticated;
CREATE FUNCTION public.schoolnet_bulletin_v2_prototype_principal_submit(p_school_id uuid,p_period_id uuid,p_class_id uuid,p_student_id uuid,p_idempotency_key text)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $fn$
 SELECT schoolnet_private.s4g4b_principal_submit(p_school_id,p_period_id,p_class_id,p_student_id,p_idempotency_key);
$fn$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_v2_prototype_principal_submit(uuid,uuid,uuid,uuid,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.schoolnet_bulletin_v2_prototype_principal_submit(uuid,uuid,uuid,uuid,text) TO authenticated;
