-- R2.5 operational release, 80 SQL/21 Node/27 actual HTTP checks. No activation, no data changes.

-- R2.5 REAL foundation, candidate only. No privileges or active year inserted.
-- Never run as an activation migration on its own. Existing R2 and R25 untouched.
CREATE TABLE schoolnet_private.r25_operational_years (
 school_id uuid NOT NULL REFERENCES public.schoolnet_schools(id) ON DELETE RESTRICT,
 school_year_id uuid NOT NULL REFERENCES public.school_years(id) ON DELETE RESTRICT,
 enabled boolean NOT NULL DEFAULT false,
 authorized_by uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 authorized_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 reason text NOT NULL CHECK(char_length(btrim(reason)) BETWEEN 5 AND 500),
 PRIMARY KEY(school_id,school_year_id)
);
ALTER TABLE schoolnet_private.r25_operational_years ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON schoolnet_private.r25_operational_years FROM PUBLIC,anon,authenticated,service_role;

-- Private preliminary check for a NEW operational dossier. The calling
-- transaction must still hold the school lock and independently validate
-- session, principal, approver, current source and every subject's visa.
-- Historical published data and corrections use their existing distinct flow.
CREATE FUNCTION schoolnet_private.r25_operational_open_guard(p_school uuid,p_year uuid,p_class uuid,p_period uuid,p_student uuid)
RETURNS text LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
DECLARE v_curriculum uuid; v_subjects integer;
BEGIN
 IF p_school IS NULL OR p_year IS NULL OR p_class IS NULL OR p_period IS NULL OR p_student IS NULL THEN RETURN 'INVALID_SCOPE'; END IF;
 IF NOT EXISTS(SELECT 1 FROM schoolnet_private.r25_operational_years o JOIN public.schoolnet_schools s ON s.id=o.school_id AND s.status='active'
 JOIN public.school_years y ON y.id=o.school_year_id AND y.is_current
 WHERE o.school_id=p_school AND o.school_year_id=p_year AND o.enabled) THEN RETURN 'YEAR_NOT_OPEN'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.classes c JOIN schoolnet_private.school_grading_periods p ON p.school_id=c.school_id AND p.school_year_id=c.school_year_id
 WHERE c.id=p_class AND c.school_id=p_school AND c.school_year_id=p_year AND c.learning_context='school' AND p.id=p_period) THEN RETURN 'INVALID_SCOPE'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.student_enrollments e JOIN schoolnet_private.school_grading_periods p ON p.id=p_period AND p.school_id=p_school AND p.school_year_id=p_year
 JOIN public.profiles pr ON pr.id=e.student_id AND pr.role::text='student'
 JOIN auth.users u ON u.id=pr.id AND u.deleted_at IS NULL AND (u.banned_until IS NULL OR u.banned_until<=statement_timestamp()) AND NOT coalesce(u.is_anonymous,false) AND u.email_confirmed_at IS NOT NULL
 WHERE e.student_id=p_student AND e.school_year_id=p_year AND e.class_id=p_class AND e.status::text='active'
 AND char_length(btrim(e.enrollment_number))>0 AND e.enrolled_on<=p.ends_on
 AND EXISTS(SELECT 1 FROM public.schoolnet_school_student_class_assignments a WHERE a.school_id=p_school AND a.school_year_id=p_year AND a.class_id=p_class AND a.student_id=p_student AND a.status='active' AND a.revoked_at IS NULL)
 AND EXISTS(SELECT 1 FROM public.schoolnet_school_memberships m WHERE m.school_id=p_school AND m.user_id=p_student AND m.member_role='student' AND m.status='active' AND m.revoked_at IS NULL)) THEN RETURN 'NO_CURRENT_OFFICIAL_ENROLLMENT'; END IF;
 -- Never reinterpret the original R2 dossier as R25; avoid every duplicate,
 -- including R25 dossiers. An existing dossier must be read via its own flow.
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_cases x WHERE x.school_id=p_school AND x.school_year_id=p_year AND x.class_id=p_class AND x.period_id=p_period AND x.student_id=p_student) THEN RETURN 'DOSSIER_ALREADY_EXISTS'; END IF;
 SELECT cu.id INTO v_curriculum FROM schoolnet_private.school_official_curricula cu
 WHERE cu.school_id=p_school AND cu.school_year_id=p_year AND cu.class_id=p_class AND cu.period_id=p_period AND cu.status='approved';
 IF NOT FOUND THEN RETURN 'CURRICULUM_NOT_APPROVED'; END IF;
 SELECT count(*) INTO v_subjects FROM schoolnet_private.school_official_curriculum_subjects cs WHERE cs.curriculum_id=v_curriculum;
 -- Match the current official curriculum cap, not the former 1–2 limit.
 IF v_subjects NOT BETWEEN 1 AND 60 THEN RETURN 'SUBJECTS_INVALID'; END IF;
 -- Each subject has one currently active assignment and actual teacher
 -- membership/account. The teacher need not be the principal or the same person
 -- across subjects. Visa-writing ownership must be checked separately.
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_official_curriculum_subjects cs
 WHERE cs.curriculum_id=v_curriculum AND (
 NOT EXISTS(SELECT 1 FROM public.academic_subjects sub WHERE sub.id=cs.subject_id AND sub.is_active AND (sub.school_id IS NULL OR sub.school_id=p_school))
 OR (SELECT count(*) FROM public.schoolnet_school_teacher_subject_assignments a WHERE a.school_id=p_school AND a.school_year_id=p_year AND a.class_id=p_class AND a.subject_id=cs.subject_id AND a.status='active' AND a.revoked_at IS NULL)<>1
 OR NOT EXISTS(SELECT 1 FROM public.schoolnet_school_teacher_subject_assignments a JOIN public.profiles pr ON pr.id=a.teacher_id AND pr.role::text='teacher'
 JOIN auth.users u ON u.id=pr.id AND u.deleted_at IS NULL AND (u.banned_until IS NULL OR u.banned_until<=statement_timestamp()) AND NOT coalesce(u.is_anonymous,false) AND u.email_confirmed_at IS NOT NULL
 JOIN public.schoolnet_school_memberships m ON m.school_id=a.school_id AND m.user_id=a.teacher_id AND m.member_role='teacher' AND m.status='active' AND m.revoked_at IS NULL
 WHERE a.school_id=p_school AND a.school_year_id=p_year AND a.class_id=p_class AND a.subject_id=cs.subject_id AND a.status='active' AND a.revoked_at IS NULL)
 )) THEN RETURN 'TEACHING_ASSIGNMENT_INVALID'; END IF;
 RETURN 'READY_FOR_ROLE_CHECKS';
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_operational_open_guard(uuid,uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Adapter generated from the actual live S4G4 projection; only authorization
-- boundary, pinned time zone and private evidence changed. Numeric kernel unchanged.
-- Fail closed on schema drift when installing the candidate.
DO $pin$
BEGIN
 IF md5(pg_get_functiondef('schoolnet_private.s4g4_student_projection(uuid,uuid,uuid,uuid)'::regprocedure)) <> 'ed55e53a54464c5521cc35e075a60144'
 OR md5(pg_get_functiondef('schoolnet_private.compute_official_general_average_preview(jsonb,jsonb,boolean,text)'::regprocedure)) <> 'f3a7562f6cb7e9805cfab2eea1ab598d'
 THEN RAISE EXCEPTION 'R25_OFFICIAL_ENGINE_DRIFT'; END IF;
END $pin$;
CREATE FUNCTION schoolnet_private.r25_op_projection_internal(p_school_id uuid, p_period_id uuid, p_class_id uuid, p_student_id uuid, p_year uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY INVOKER
 SET search_path TO 'pg_catalog'
 SET timezone TO 'UTC'
AS $function$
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
 -- Private only. The caller must verify real actor, school, official enrollment,
 -- subject or principal authority and the opening guard *before* this call.
 v_year := p_year;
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

 -- One and only one official numeric kernel for subject and general averages.
 v_average := schoolnet_private.compute_official_general_average_preview(
  v_expected,v_evaluations,true,v_enrollment_state
 );
 SELECT COALESCE(jsonb_agg(
  element.value || jsonb_build_object('subjectName',subj.name)
  ORDER BY element.ordinality),'[]'::jsonb)
 INTO v_subjects
 FROM jsonb_array_elements(v_average->'subjects')
  WITH ORDINALITY AS element(value,ordinality)
 JOIN public.academic_subjects subj
  ON subj.id=(element.value->>'subjectId')::uuid AND subj.is_active;
 IF jsonb_array_length(v_subjects)<>v_subject_count THEN
  RAISE EXCEPTION 'S4D3B_SUBJECT_INTEGRITY_FAILURE' USING ERRCODE='22023';
 END IF;

 RETURN jsonb_build_object(
  'projection','schoolnet_v2_pedagogical_draft_v1',
  'schoolId',p_school_id,'schoolYearId',v_year,
  'classId',p_class_id,'periodId',p_period_id,
  'studentId',p_student_id,'studentName',v_student_name,
  'pedagogicalScoped',true,'previewOnly',true,
  'documentState','provisional',
  'state',v_average->>'state',
  'averageOn20',v_average->'averageOn20',
  'expectedSubjects',v_average->'expectedSubjects',
  'readySubjects',v_average->'readySubjects',
   'subjects',v_subjects,
  -- Kept entirely inside the private layer; never emit raw marks.
  '_evidence',v_evaluations
 );
END $function$
;
REVOKE ALL ON FUNCTION schoolnet_private.r25_op_projection_internal(uuid,uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- R25 operational candidate. New private ledger ONLY, not a migration on its own.
-- No scope enabled or production grants. Old case, grade, draft, enrollment and PDF unchanged.
CREATE TABLE schoolnet_private.r25_op_dossiers (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 school_id uuid NOT NULL REFERENCES public.schoolnet_schools(id) ON DELETE RESTRICT,
 year_id uuid NOT NULL REFERENCES public.school_years(id) ON DELETE RESTRICT,
 class_id uuid NOT NULL REFERENCES public.classes(id) ON DELETE RESTRICT,
 period_id uuid NOT NULL REFERENCES schoolnet_private.school_grading_periods(id) ON DELETE RESTRICT,
 student_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 opened_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(school_id,year_id,class_id,period_id,student_id)
);
CREATE TABLE schoolnet_private.r25_op_events (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 seq bigint GENERATED ALWAYS AS IDENTITY UNIQUE,
 dossier_id uuid NOT NULL REFERENCES schoolnet_private.r25_op_dossiers(id) ON DELETE RESTRICT,
 actor_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 kind text NOT NULL CHECK(kind IN ('visa','submitted','returned','approved','reopened')),
 subject_id uuid REFERENCES public.academic_subjects(id) ON DELETE RESTRICT,
 source_digest text NOT NULL CHECK(source_digest ~ '^[0-9a-f]{64}$'),
 authority_id uuid NOT NULL,
 related_event_id uuid REFERENCES schoolnet_private.r25_op_events(id) ON DELETE RESTRICT,
 payload jsonb NOT NULL CHECK(jsonb_typeof(payload)='object'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK((kind='visa')=(subject_id IS NOT NULL)),
 CHECK((kind IN ('returned','approved','reopened'))=(related_event_id IS NOT NULL))
);
CREATE INDEX r25_op_event_lookup ON schoolnet_private.r25_op_events(dossier_id,kind,subject_id,seq DESC);
ALTER TABLE schoolnet_private.r25_op_dossiers ENABLE ROW LEVEL SECURITY;
ALTER TABLE schoolnet_private.r25_op_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON schoolnet_private.r25_op_dossiers,schoolnet_private.r25_op_events FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON SEQUENCE schoolnet_private.r25_op_events_seq_seq FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_op_immutable() RETURNS trigger
LANGUAGE plpgsql SET search_path=pg_catalog AS $f$
BEGIN RAISE EXCEPTION 'R25_EVENT_IMMUTABLE' USING ERRCODE='42501'; END $f$;
CREATE TRIGGER r25_op_events_immutable BEFORE UPDATE OR DELETE ON schoolnet_private.r25_op_events
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_op_immutable();
CREATE TRIGGER r25_op_dossiers_immutable BEFORE UPDATE OR DELETE ON schoolnet_private.r25_op_dossiers
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_op_immutable();
REVOKE ALL ON FUNCTION schoolnet_private.r25_op_immutable() FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_op_hash(p_value jsonb) RETURNS text
LANGUAGE sql IMMUTABLE SET search_path=pg_catalog AS $f$
 SELECT encode(extensions.digest(convert_to(p_value::text,'UTF8'),'sha256'),'hex');
$f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_op_hash(jsonb) FROM PUBLIC,anon,authenticated,service_role;

-- Resolve current teaching authority using the SAME stamp as S4G4.
-- Each subject must have exactly one effective assignment (guard checks).
-- A restored assignment/membership invalidates its old visa.
CREATE FUNCTION schoolnet_private.r25_op_subject_authority(p_school uuid,p_year uuid,p_class uuid,p_subject uuid)
RETURNS TABLE(assignment_id uuid,teacher_id uuid,teacher_name text,stamp text)
LANGUAGE sql STABLE SET search_path=pg_catalog AS $f$
 SELECT a.id,a.teacher_id,p.full_name,
 md5(a.id::text||':'||extract(epoch from a.assigned_at)::text||':'||m.id::text||':'||extract(epoch from m.assigned_at)::text)
 FROM public.schoolnet_school_teacher_subject_assignments a
 JOIN public.schoolnet_school_memberships m ON m.school_id=a.school_id AND m.user_id=a.teacher_id
  AND m.member_role='teacher' AND m.status='active' AND m.revoked_at IS NULL
 JOIN public.profiles p ON p.id=a.teacher_id AND p.role::text='teacher'
 JOIN public.academic_subjects s ON s.id=a.subject_id AND s.is_active AND (s.school_id IS NULL OR s.school_id=a.school_id)
 JOIN auth.users u ON u.id=a.teacher_id AND u.deleted_at IS NULL AND (u.banned_until IS NULL OR u.banned_until<=statement_timestamp())
  AND NOT coalesce(u.is_anonymous,false) AND u.email_confirmed_at IS NOT NULL
 WHERE a.school_id=p_school AND a.school_year_id=p_year AND a.class_id=p_class AND a.subject_id=p_subject
 AND a.status='active' AND a.revoked_at IS NULL;
$f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_op_subject_authority(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Source adapter: no scores from client, per-subject evidence sealed even if the
-- rounded average does not change, only eligible authorized assessment links.
CREATE FUNCTION schoolnet_private.r25_op_inputs(p_school uuid,p_year uuid,p_class uuid,p_period uuid,p_student uuid,p_dossier uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE raw jsonb; s jsonb; sid uuid; a record; digest text; v record; rows jsonb:='[]'; baseline jsonb;
BEGIN
 raw:=schoolnet_private.r25_op_projection_internal(p_school,p_period,p_class,p_student,p_year);
 FOR s IN SELECT value FROM jsonb_array_elements(raw->'subjects') LOOP
  sid:=(s->>'subjectId')::uuid;
  SELECT * INTO STRICT a FROM schoolnet_private.r25_op_subject_authority(p_school,p_year,p_class,sid);
  SELECT schoolnet_private.r25_op_hash(jsonb_build_object('scope',jsonb_build_array(p_school,p_year,p_class,p_period,p_student),
   'subject',s,'authority',a.stamp,'teacher',a.teacher_id,
   'evidence',coalesce((SELECT jsonb_agg(e.value ORDER BY e.value->>'assessmentId') FROM jsonb_array_elements(raw->'_evidence') e
    WHERE e.value->>'subjectId'=sid::text),'[]'::jsonb))) INTO digest;
  SELECT x.* INTO v FROM schoolnet_private.r25_op_events x WHERE x.dossier_id=p_dossier AND x.kind='visa' AND x.subject_id=sid AND x.seq>coalesce((SELECT max(z.seq) FROM schoolnet_private.r25_op_events z WHERE z.dossier_id=p_dossier AND z.kind='reopened'),0) ORDER BY x.seq DESC LIMIT 1;
  -- The old teaching draft may be reused by the teacher as a suggestion. It never
  -- becomes an approval implicitly; a teacher must explicitly confirm its text.
  SELECT jsonb_build_object('id',d.id,'body',d.body) INTO baseline FROM schoolnet_private.school_bulletin_pedagogical_draft_events d
   WHERE d.school_id=p_school AND d.school_year_id=p_year AND d.class_id=p_class AND d.period_id=p_period
    AND d.student_id=p_student AND d.subject_id=sid AND d.actor_id=a.teacher_id AND d.authority_stamp=a.stamp
   ORDER BY d.created_at DESC,d.id DESC LIMIT 1;
  rows:=rows||jsonb_build_array(jsonb_build_object('subject',s,'teacherId',a.teacher_id,'teacherName',a.teacher_name,
   'sourceDigest',digest,'writeDigest',schoolnet_private.r25_op_hash(jsonb_build_array(digest,v.id)),'assignmentId',a.assignment_id,'suggestedDraft',baseline,
   'visa',CASE WHEN v.id IS NOT NULL AND v.source_digest=digest AND v.authority_id=a.assignment_id AND v.actor_id=a.teacher_id
       THEN jsonb_build_object('eventId',v.id,'teacherId',v.actor_id,'teacherName',a.teacher_name,'sourceDigest',v.source_digest,
                               'visaAt',v.created_at,'body',v.payload->>'body')
       ELSE NULL END));
 END LOOP;
 -- Exclude suggested drafts from the sealed input; they are nonbinding hints.
 RETURN jsonb_build_object('projection',raw-'_evidence','subjects',rows,
  'sourceDigest',schoolnet_private.r25_op_hash(jsonb_build_object('projection',raw-'_evidence',
   'subjects',(SELECT jsonb_agg(e.value-'suggestedDraft' ORDER BY e.ordinality) FROM jsonb_array_elements(rows) WITH ORDINALITY e(value,ordinality)))));
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_op_inputs(uuid,uuid,uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Dedicated, unexposed schema. Only this entry point may eventually receive
-- authenticated EXECUTE; no other private-schema privileges are necessary.
CREATE SCHEMA schoolnet_r25_operational_api;
REVOKE ALL ON SCHEMA schoolnet_r25_operational_api FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION schoolnet_r25_operational_api.pedagogy(
 p_action text,p_school uuid,p_year uuid,p_class uuid,p_period uuid,p_student uuid,
 p_subject uuid DEFAULT NULL,p_expected_digest text DEFAULT NULL,p_expected_event uuid DEFAULT NULL,p_body text DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE actor uuid:=auth.uid(); authority record; admin_membership uuid; guard text; dossier uuid;
 current_event record; state text:='draft'; inputs jsonb; item jsonb; eid uuid; summary jsonb; manifest jsonb; principal uuid;
BEGIN
 IF p_action IS NULL OR p_action NOT IN ('read_subject','visa','read_dossier','submit','return','approve')
 OR p_school IS NULL OR p_year IS NULL OR p_class IS NULL OR p_period IS NULL OR p_student IS NULL
 OR ((p_action IN ('read_subject','visa')) IS DISTINCT FROM (p_subject IS NOT NULL))
 THEN RAISE EXCEPTION 'R25_INVALID_REQUEST' USING ERRCODE='22023'; END IF;
 PERFORM schoolnet_private.s4g6b25_session(p_action NOT LIKE 'read_%');
 IF NOT EXISTS(SELECT 1 FROM auth.users u WHERE u.id=actor AND NOT coalesce(u.is_anonymous,false) AND u.email_confirmed_at IS NOT NULL)
 THEN RAISE EXCEPTION 'R25_ACTOR_DENIED' USING ERRCODE='42501';END IF;

 -- Authorize before returning ANY scope existence or diagnostic.
 IF p_action IN ('read_subject','visa','submit') OR (p_action='read_dossier' AND public.get_my_role()::text='teacher') THEN
  SELECT * INTO STRICT authority FROM schoolnet_private.s4g4_draft_authority(p_school,p_period,p_class,p_student,p_subject);
  IF authority.yr IS DISTINCT FROM p_year THEN RAISE EXCEPTION 'R25_SCOPE_DENIED' USING ERRCODE='42501';END IF;
 ELSE
  PERFORM schoolnet_private.c3c3_require_school_admin(p_school);
  SELECT m.id INTO STRICT admin_membership FROM public.schoolnet_school_memberships m WHERE m.school_id=p_school AND m.user_id=actor
   AND m.member_role='school_admin' AND m.status='active' AND m.revoked_at IS NULL;
 END IF;
 IF p_action NOT LIKE 'read_%' THEN
  IF current_setting('transaction_isolation')<>'read committed' THEN RAISE EXCEPTION 'R25_RETRY' USING ERRCODE='40001';END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(p_school::text||':'||p_year::text||':'||p_class::text||':'||p_period::text||':'||p_student::text,8252026));
  -- Recheck after waiting on the scope lock.
  IF admin_membership IS NOT NULL THEN
   PERFORM schoolnet_private.c3c3_require_school_admin(p_school);
   PERFORM 1 FROM public.schoolnet_school_memberships m WHERE m.id=admin_membership AND m.status='active' AND m.revoked_at IS NULL FOR SHARE;
   IF NOT FOUND THEN RAISE EXCEPTION 'R25_ACTOR_DENIED' USING ERRCODE='42501';END IF;
  ELSE
   SELECT * INTO STRICT authority FROM schoolnet_private.s4g4_draft_authority(p_school,p_period,p_class,p_student,p_subject);
   IF authority.yr IS DISTINCT FROM p_year THEN RAISE EXCEPTION 'R25_SCOPE_DENIED' USING ERRCODE='42501';END IF;
  END IF;
 END IF;
 guard:=schoolnet_private.r25_operational_open_guard(p_school,p_year,p_class,p_period,p_student);
 IF guard<>'READY_FOR_ROLE_CHECKS' THEN RAISE EXCEPTION 'R25_SCOPE_BLOCKED:%',guard USING ERRCODE='42501';END IF;
 IF NOT schoolnet_private.s4g4_student_current(p_school,p_class,p_year,p_student)
 THEN RAISE EXCEPTION 'R25_STUDENT_NOT_CURRENT' USING ERRCODE='42501';END IF;
 SELECT d.id INTO dossier FROM schoolnet_private.r25_op_dossiers d WHERE d.school_id=p_school AND d.year_id=p_year
  AND d.class_id=p_class AND d.period_id=p_period AND d.student_id=p_student;
 SELECT e.* INTO current_event FROM schoolnet_private.r25_op_events e WHERE e.dossier_id=dossier AND e.kind<>'visa' ORDER BY e.seq DESC LIMIT 1;
 state:=CASE WHEN current_event.kind='reopened' THEN 'returned' ELSE coalesce(current_event.kind,'draft') END;
 inputs:=schoolnet_private.r25_op_inputs(p_school,p_year,p_class,p_period,p_student,dossier);
 IF p_subject IS NOT NULL THEN
  SELECT e.value INTO STRICT item FROM jsonb_array_elements(inputs->'subjects') e WHERE (e.value->'subject'->>'subjectId')::uuid=p_subject;
  IF (item->>'teacherId')::uuid IS DISTINCT FROM actor OR (item->>'assignmentId')::uuid IS DISTINCT FROM authority.assignment_id
  THEN RAISE EXCEPTION 'R25_ACTOR_DENIED' USING ERRCODE='42501';END IF;
  IF p_action='read_subject' THEN
   RETURN jsonb_build_object('state',state,'dossierId',dossier,'reviewEventId',current_event.id,'scope',jsonb_build_object('schoolId',p_school,'schoolYearId',p_year,'classId',p_class,'periodId',p_period,'studentId',p_student),'subject',item);
  END IF;
 ELSE
  IF p_action='read_dossier' THEN
   -- Access via effective principal or school-admin only.
   RETURN (inputs||jsonb_build_object('dossierId',dossier,'state',state,'reviewEventId',current_event.id,
    'review',CASE WHEN state IN ('submitted','approved','returned') THEN current_event.payload ELSE NULL END));
  END IF;
 END IF;

 IF p_action IN ('visa','submit') AND state NOT IN ('draft','returned') THEN RAISE EXCEPTION 'R25_REVIEW_LOCKED' USING ERRCODE='42501';END IF;
 IF p_action IN ('return','approve') AND state<>'submitted' THEN RAISE EXCEPTION 'R25_NOT_SUBMITTED' USING ERRCODE='42501';END IF;
 IF p_expected_event IS DISTINCT FROM current_event.id THEN RAISE EXCEPTION 'R25_STALE_REVIEW' USING ERRCODE='40001';END IF;
 IF p_action='visa' THEN
  IF item->'subject'->>'state'<>'ready' THEN RAISE EXCEPTION 'R25_SUBJECT_INCOMPLETE' USING ERRCODE='22023';END IF;
  IF p_expected_digest IS DISTINCT FROM item->>'writeDigest' THEN RAISE EXCEPTION 'R25_STALE_SOURCE' USING ERRCODE='40001';END IF;
 ELSIF p_action<>'return' AND p_expected_digest IS DISTINCT FROM inputs->>'sourceDigest' THEN
  RAISE EXCEPTION 'R25_STALE_SOURCE' USING ERRCODE='40001';
 END IF;
 IF p_action IN ('visa','submit','return') AND (p_body IS NULL OR char_length(btrim(p_body)) NOT BETWEEN 1 AND 1000)
 THEN RAISE EXCEPTION 'R25_COMMENT_REQUIRED' USING ERRCODE='22023';END IF;

 IF p_action IN ('visa','submit') AND dossier IS NULL THEN
  INSERT INTO schoolnet_private.r25_op_dossiers(school_id,year_id,class_id,period_id,student_id) VALUES(p_school,p_year,p_class,p_period,p_student) RETURNING id INTO dossier;
 END IF;
 IF p_action='visa' THEN
  INSERT INTO schoolnet_private.r25_op_events(dossier_id,actor_id,kind,subject_id,source_digest,authority_id,payload)
  VALUES(dossier,actor,'visa',p_subject,item->>'sourceDigest',authority.assignment_id,jsonb_build_object('body',btrim(p_body))) RETURNING id INTO eid;
 ELSIF p_action='submit' THEN
  IF inputs->'projection'->>'state'<>'ready' OR EXISTS(SELECT 1 FROM jsonb_array_elements(inputs->'subjects') e WHERE e.value->'visa'='null'::jsonb)
  THEN RAISE EXCEPTION 'R25_ALL_SUBJECT_VISAS_REQUIRED' USING ERRCODE='22023';END IF;
  SELECT jsonb_build_object('teacherId',actor,'teacherName',p.full_name,'body',btrim(p_body),'mandateId',authority.mandate_id) INTO summary FROM public.profiles p WHERE p.id=actor;
  manifest:=jsonb_build_object('sourceDigest',inputs->>'sourceDigest','projection',inputs->'projection',
   'subjects',(SELECT jsonb_agg(e.value-'suggestedDraft' ORDER BY e.ordinality) FROM jsonb_array_elements(inputs->'subjects') WITH ORDINALITY e(value,ordinality)),
   'summary',summary);
  INSERT INTO schoolnet_private.r25_op_events(dossier_id,actor_id,kind,source_digest,authority_id,payload)
  VALUES(dossier,actor,'submitted',inputs->>'sourceDigest',authority.mandate_id,manifest) RETURNING id INTO eid;
 ELSE
  IF actor=current_event.actor_id THEN RAISE EXCEPTION 'R25_DISTINCT_APPROVER_REQUIRED' USING ERRCODE='42501';END IF;
  IF p_action='approve' THEN
   IF current_event.source_digest IS DISTINCT FROM inputs->>'sourceDigest' OR NOT schoolnet_private.s4g1_principal_effective(current_event.authority_id)
   THEN RAISE EXCEPTION 'R25_SUBMISSION_CHANGED' USING ERRCODE='40001';END IF;
   manifest:=current_event.payload;
  ELSE
   manifest:=jsonb_build_object('reason',btrim(p_body));
  END IF;
  INSERT INTO schoolnet_private.r25_op_events(dossier_id,actor_id,kind,source_digest,authority_id,related_event_id,payload)
  VALUES(dossier,actor,CASE WHEN p_action='approve' THEN 'approved' ELSE 'returned' END,current_event.source_digest,admin_membership,current_event.id,manifest) RETURNING id INTO eid;
 END IF;
 RETURN jsonb_build_object('dossierId',dossier,'eventId',eid,'action',p_action);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_r25_operational_api.pedagogy(text,uuid,uuid,uuid,uuid,uuid,uuid,text,uuid,text) FROM PUBLIC,anon,authenticated,service_role;

-- Dormant invoker wrapper. NOT an enabled API: neither authenticated nor service
-- role receive schema usage or execute. Activation is separate and G3-gated.
CREATE FUNCTION public.schoolnet_r25_operational_pedagogy(
 p_action text,p_school uuid,p_year uuid,p_class uuid,p_period uuid,p_student uuid,
 p_subject uuid DEFAULT NULL,p_expected_digest text DEFAULT NULL,p_expected_event uuid DEFAULT NULL,p_body text DEFAULT NULL
) RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_r25_operational_api.pedagogy(p_action,p_school,p_year,p_class,p_period,p_student,p_subject,p_expected_digest,p_expected_event,p_body);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_r25_operational_pedagogy(text,uuid,uuid,uuid,uuid,uuid,uuid,text,uuid,text) FROM PUBLIC,anon,authenticated,service_role;

-- Exact live ranking kernel + attendance evidence; no pilot access bypass exposed.
DO $pin$ BEGIN
 IF md5(pg_get_functiondef('schoolnet_private.s4g6b21_rank(jsonb,uuid)'::regprocedure)) <> 'c7f3adc6293ae09f27a31962a15afb86'
 OR md5(pg_get_functiondef('schoolnet_private.s4g6b24_read(uuid,uuid,uuid,uuid)'::regprocedure)) <> '272a25f41672bac8d6e9f35e78e7b6d7'
 OR md5(pg_get_functiondef('schoolnet_private.s4g6b25_attendance_evidence(uuid,uuid,uuid,uuid,uuid)'::regprocedure)) <> '6743bd3831dfabe47004005ab0d5c02b'
 THEN RAISE EXCEPTION 'R25_DOCUMENT_SOURCE_DRIFT'; END IF;
END $pin$;
CREATE FUNCTION schoolnet_private.r25_op_attendance(p_school uuid,yr uuid,p_period uuid,p_class uuid,p_student uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE start_day date; end_day date; as_of date; attendance_data jsonb;
BEGIN
 SELECT g.starts_on,g.ends_on INTO STRICT start_day,end_day FROM schoolnet_private.school_grading_periods g
 WHERE g.id=p_period AND g.school_id=p_school AND g.school_year_id=yr;
 as_of:=least(current_date,end_day);
 WITH session_rows AS (
 SELECT s.id,s.session_date,s.starts_at,s.ends_at,s.status::text AS session_status,
 EXISTS(SELECT 1 FROM schoolnet_private.school_course_links l WHERE l.course_id=s.course_id AND l.school_id=p_school
 AND l.class_id=p_class AND l.school_year_id=yr AND l.teacher_id=s.teacher_id AND l.linked_at<=s.created_at
 AND (l.revoked_at IS NULL OR l.revoked_at>s.created_at))
 AND EXISTS(SELECT 1 FROM public.schoolnet_school_student_class_assignments x WHERE x.school_id=p_school AND x.school_year_id=yr AND x.class_id=p_class AND x.student_id=p_student AND x.assigned_at::date<=s.session_date AND x.assigned_at<=s.created_at AND (x.revoked_at IS NULL OR x.revoked_at>s.created_at))
 AND EXISTS(SELECT 1 FROM public.schoolnet_school_memberships m WHERE m.school_id=p_school AND m.user_id=p_student AND m.member_role='student' AND m.assigned_at::date<=s.session_date AND m.assigned_at<=s.created_at AND (m.revoked_at IS NULL OR m.revoked_at>s.created_at)) AS linked,
 r.status::text AS mark,r.minutes_late,j.status::text AS justification
 FROM public.attendance_sessions s LEFT JOIN public.attendance_records r ON r.session_id=s.id AND r.student_id=p_student
 LEFT JOIN public.attendance_justifications j ON j.attendance_record_id=r.id
 WHERE s.class_id=p_class AND s.session_date BETWEEN start_day AND as_of
 )
, marked AS (
 SELECT *, floor(extract(epoch FROM (ends_at-starts_at))/60)::integer AS duration_minutes
 FROM session_rows
 WHERE session_status='closed' AND linked AND starts_at IS NOT NULL AND ends_at>starts_at
), valid AS (
 SELECT * FROM marked WHERE duration_minutes>0 AND mark IN ('present','absent','late')
 AND (mark<>'late' OR (minutes_late>0 AND minutes_late<=duration_minutes))
), totals AS (
 SELECT count(*) FILTER (WHERE session_status='closed') AS closed_count,
 count(*) FILTER (WHERE session_status IN ('open','draft')) AS unfinished_count,
 count(*) FILTER (WHERE session_status='cancelled') AS cancelled_count,
 count(*) FILTER (WHERE session_status<>'cancelled' AND NOT linked) AS unlinked_count
 FROM session_rows
), measured AS (
 SELECT count(*) AS observed_count,
 count(*) FILTER (WHERE mark='present') AS present_count,
 count(*) FILTER (WHERE mark='absent' AND justification='approved') AS justified_count,
 count(*) FILTER (WHERE mark='absent' AND justification='pending') AS pending_count,
 count(*) FILTER (WHERE mark='absent' AND (justification IS NULL OR justification='rejected')) AS unjustified_count,
 count(*) FILTER (WHERE mark='late') AS late_count,
 count(*) FILTER (WHERE mark='late' AND justification='pending') AS pending_late_count,
 COALESCE(sum(duration_minutes) FILTER (WHERE mark='absent' AND justification='approved'),0) AS justified_minutes,
 COALESCE(sum(duration_minutes) FILTER (WHERE mark='absent' AND (justification IS NULL OR justification='rejected')),0) AS unjustified_minutes,
 COALESCE(sum(duration_minutes) FILTER (WHERE mark='absent' AND justification='pending'),0) AS pending_minutes,
 COALESCE(sum(minutes_late) FILTER (WHERE mark='late'),0) AS late_minutes
 FROM valid
), overlap_check AS (
 SELECT EXISTS(SELECT 1 FROM valid a JOIN valid b ON a.id<b.id AND a.session_date=b.session_date
 AND a.starts_at<b.ends_at AND b.starts_at<a.ends_at) AS overlapping
)
SELECT jsonb_build_object(
 'state',CASE WHEN closed_count+unfinished_count=0 THEN 'no_sessions'
 WHEN observed_count<>closed_count OR unfinished_count>0 OR unlinked_count>0 OR pending_count+pending_late_count>0 OR overlapping THEN 'partial'
 ELSE 'observed' END,
 'closedSessions',closed_count,'unfinishedSessions',unfinished_count,'cancelledSessions',cancelled_count,
 'observedSessions',observed_count,'unusableClosedSessions',closed_count-observed_count,'unlinkedSessions',unlinked_count,'overlap',overlapping,
 'present',CASE WHEN observed_count>0 THEN present_count END,
 'justifiedAbsences',CASE WHEN observed_count>0 THEN justified_count END,
 'unjustifiedAbsences',CASE WHEN observed_count>0 THEN unjustified_count END,
 'pendingAbsences',CASE WHEN observed_count>0 THEN pending_count END,
 'late',CASE WHEN observed_count>0 THEN late_count END,
 'pendingLateJustifications',CASE WHEN observed_count>0 THEN pending_late_count END,
 'justifiedMinutes',CASE WHEN observed_count>0 AND NOT overlapping THEN justified_minutes END,
 'unjustifiedMinutes',CASE WHEN observed_count>0 AND NOT overlapping THEN unjustified_minutes END,
 'pendingMinutes',CASE WHEN observed_count>0 AND NOT overlapping THEN pending_minutes END,
 'lateMinutes',CASE WHEN observed_count>0 AND NOT overlapping THEN late_minutes END
) INTO attendance_data FROM totals CROSS JOIN measured CROSS JOIN overlap_check;
 RETURN attendance_data;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_op_attendance(uuid,uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Ranking over ALL officially enrolled and assigned pupils of the class.
-- No per-student or client-selected subset; the existing ranking kernel
-- rejects incomplete averages and uses the established competition rule.
CREATE FUNCTION schoolnet_private.r25_op_cohort(p_school uuid,p_year uuid,p_class uuid,p_period uuid,p_student uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE roster uuid[]; registry uuid[]; pupil uuid; rows jsonb; evidence_digest text; rank_data jsonb;
BEGIN
 SELECT array_agg(a.student_id ORDER BY a.student_id) INTO roster
 FROM public.schoolnet_school_student_class_assignments a WHERE a.school_id=p_school AND a.school_year_id=p_year
  AND a.class_id=p_class AND a.status='active' AND a.revoked_at IS NULL;
 SELECT array_agg(e.student_id ORDER BY e.student_id) INTO registry FROM public.student_enrollments e
 JOIN schoolnet_private.school_grading_periods p ON p.id=p_period AND p.school_id=p_school AND p.school_year_id=p_year
 WHERE e.school_year_id=p_year AND e.class_id=p_class AND e.status::text='active' AND e.enrolled_on<=p.ends_on AND nullif(btrim(e.enrollment_number),'') IS NOT NULL;
 IF roster IS DISTINCT FROM registry OR coalesce(cardinality(roster),0) NOT BETWEEN 1 AND 250 OR NOT (p_student=ANY(roster))
 THEN RETURN jsonb_build_object('ranking',jsonb_build_object('state','cohort_review'),'cohortDigest',NULL);END IF;
 FOREACH pupil IN ARRAY roster LOOP
  IF NOT schoolnet_private.s4g4_student_current(p_school,p_class,p_year,pupil)
   OR EXISTS(SELECT 1 FROM public.schoolnet_school_student_class_assignments x WHERE x.student_id=pupil AND x.school_year_id=p_year
    AND (x.school_id<>p_school OR x.class_id<>p_class))
  THEN RETURN jsonb_build_object('ranking',jsonb_build_object('state','cohort_review'),'cohortDigest',NULL);END IF;
 END LOOP;
 SELECT jsonb_agg(schoolnet_private.r25_op_projection_internal(p_school,p_period,p_class,x,p_year) ORDER BY x) INTO rows FROM unnest(roster) x;
 evidence_digest:=schoolnet_private.r25_op_hash(rows);
 rank_data:=schoolnet_private.s4g6b21_rank(rows,p_student)||jsonb_build_object('schoolId',p_school,'schoolYearId',p_year,'classId',p_class,
  'periodId',p_period,'studentId',p_student,'rule','COMPETITION_ROUNDED_2_V1');
 RETURN jsonb_build_object('ranking',rank_data,'cohortDigest',evidence_digest);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_op_cohort(uuid,uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Annual identity comes from the official active inscription and existing
-- verified administrative record when present. Never infer sex, matricule,
-- birth, repeating status, or use a self-uploaded profile photo.
CREATE FUNCTION schoolnet_private.r25_op_identity(p_school uuid,p_year uuid,p_class uuid,p_period uuid,p_student uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE i record; v jsonb;
BEGIN
 SELECT x.* INTO i FROM schoolnet_private.school_student_identity_events x WHERE x.school_id=p_school AND x.school_year_id=p_year
 AND x.class_id=p_class AND x.student_id=p_student ORDER BY x.sequence_no DESC LIMIT 1;
 SELECT jsonb_build_object('recordId',i.id,'recordVersion',coalesce(i.sequence_no,1),'officialName',coalesce(i.official_name,nullif(btrim(pr.full_name),'')),
 'schoolName',s.name,'className',c.name,'schoolYearName',y.name,'periodName',btrim(g.name),
 'internalEnrollmentNumber',e.enrollment_number,'nationalMatricule',i.national_matricule,'birthDate',i.birth_date,
 'birthPlace',i.birth_place,'schoolGender',i.school_gender,'repeatingStatus',i.repeating_status,
 'photoState',CASE WHEN i.photo_bytes IS NOT NULL THEN 'recorded' WHEN nullif(btrim(pr.avatar_url),'') IS NOT NULL THEN 'verification_required' ELSE 'not_provided' END,
 'photoSha256',CASE WHEN i.photo_bytes IS NOT NULL THEN encode(sha256(i.photo_bytes),'hex') END,
 'enrollmentId',e.id,'enrollmentDigest',schoolnet_private.r25_op_hash(to_jsonb(e)),
 'identityRegistrySource',CASE WHEN i.id IS NOT NULL THEN 'administrative_record' ELSE 'official_enrollment_profile_to_confirm' END)
 INTO STRICT v FROM public.student_enrollments e JOIN public.profiles pr ON pr.id=e.student_id
 JOIN public.classes c ON c.id=e.class_id AND c.school_id=p_school AND c.school_year_id=p_year
 JOIN public.schoolnet_schools s ON s.id=c.school_id AND s.status='active'
 JOIN public.school_years y ON y.id=e.school_year_id JOIN schoolnet_private.school_grading_periods g
 ON g.id=p_period AND g.school_id=s.id AND g.school_year_id=y.id
 WHERE e.student_id=p_student AND e.school_year_id=p_year AND e.class_id=p_class AND e.status::text='active'
 AND nullif(btrim(e.enrollment_number),'') IS NOT NULL AND e.enrolled_on<=g.ends_on;
 IF v->>'officialName' IS NULL THEN RAISE EXCEPTION 'R25_IDENTITY_REQUIRED' USING ERRCODE='22023';END IF;
 RETURN v;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_op_identity(uuid,uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Candidate document layer; no direct access, no enabled scopes, no publication
-- or Storage mutation. Reuse R2.5 PDF renderer after a frozen document source.
CREATE TABLE schoolnet_private.r25_op_document_events(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 seq bigint GENERATED ALWAYS AS IDENTITY UNIQUE,
 dossier_id uuid NOT NULL REFERENCES schoolnet_private.r25_op_dossiers(id) ON DELETE RESTRICT,
 approval_id uuid NOT NULL REFERENCES schoolnet_private.r25_op_events(id) ON DELETE RESTRICT,
 actor_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 authority_id uuid NOT NULL,
 kind text NOT NULL CHECK(kind IN ('council','frozen')),
 source_digest text NOT NULL CHECK(source_digest ~ '^[0-9a-f]{64}$'),
 council_id uuid REFERENCES schoolnet_private.r25_op_document_events(id) ON DELETE RESTRICT,
 payload jsonb NOT NULL CHECK(jsonb_typeof(payload)='object'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK((kind='frozen')=(council_id IS NOT NULL))
);
CREATE UNIQUE INDEX r25_op_one_frozen_document ON schoolnet_private.r25_op_document_events(dossier_id,approval_id) WHERE kind='frozen';
CREATE INDEX r25_op_document_lookup ON schoolnet_private.r25_op_document_events(dossier_id,kind,seq DESC);
ALTER TABLE schoolnet_private.r25_op_document_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON schoolnet_private.r25_op_document_events FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON SEQUENCE schoolnet_private.r25_op_document_events_seq_seq FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER r25_op_document_immutable BEFORE UPDATE OR DELETE ON schoolnet_private.r25_op_document_events
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_op_immutable();

-- The context is built in a STABLE function for a common statement snapshot.
-- It never returns the individual grades/evidence of the other pupils.
CREATE FUNCTION schoolnet_private.r25_op_document_context(p_school uuid,p_year uuid,p_class uuid,p_period uuid,p_student uuid,p_dossier uuid,p_approval uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE a record; submitted record; inputs jsonb; cohort jsonb; attendance jsonb; identity jsonb; output jsonb;
BEGIN
 SELECT e.* INTO STRICT a FROM schoolnet_private.r25_op_events e WHERE e.id=p_approval AND e.dossier_id=p_dossier AND e.kind='approved';
 SELECT e.* INTO STRICT submitted FROM schoolnet_private.r25_op_events e WHERE e.id=a.related_event_id AND e.dossier_id=p_dossier AND e.kind='submitted';
 IF NOT schoolnet_private.s4g1_principal_effective(submitted.authority_id) THEN RAISE EXCEPTION 'R25_PRINCIPAL_REVOKED' USING ERRCODE='42501';END IF;
 IF NOT EXISTS(SELECT 1 FROM public.schoolnet_school_memberships m JOIN public.profiles p ON p.id=m.user_id AND p.role::text='school_admin'
  JOIN auth.users u ON u.id=p.id AND u.deleted_at IS NULL AND (u.banned_until IS NULL OR u.banned_until<=statement_timestamp())
  WHERE m.id=a.authority_id AND m.school_id=p_school AND m.user_id=a.actor_id AND m.member_role='school_admin' AND m.status='active' AND m.revoked_at IS NULL)
 THEN RAISE EXCEPTION 'R25_APPROVER_REVOKED' USING ERRCODE='42501';END IF;
 inputs:=schoolnet_private.r25_op_inputs(p_school,p_year,p_class,p_period,p_student,p_dossier);
 IF a.source_digest IS DISTINCT FROM inputs->>'sourceDigest' OR a.payload IS DISTINCT FROM submitted.payload
 THEN RAISE EXCEPTION 'R25_APPROVED_SOURCE_CHANGED' USING ERRCODE='40001';END IF;
 cohort:=schoolnet_private.r25_op_cohort(p_school,p_year,p_class,p_period,p_student);
 attendance:=schoolnet_private.r25_op_attendance(p_school,p_year,p_period,p_class,p_student);
 identity:=schoolnet_private.r25_op_identity(p_school,p_year,p_class,p_period,p_student);
 output:=jsonb_build_object('approvalId',a.id,'pedagogyDigest',a.source_digest,'ranking',cohort->'ranking','cohortDigest',cohort->'cohortDigest',
 'attendance',attendance,'attendanceDigest',schoolnet_private.s4g6b25_attendance_evidence(p_school,p_year,p_period,p_class,p_student),
 'identity',identity,'principalMandateId',submitted.authority_id,'summary',submitted.payload->'summary');
 RETURN output||jsonb_build_object('contextDigest',schoolnet_private.r25_op_hash(output));
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_op_document_context(uuid,uuid,uuid,uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_op_council_validate(p_data jsonb,p_school uuid,p_year uuid,p_period uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog AS $f$
DECLARE day date; min_day date;
BEGIN
 IF jsonb_typeof(p_data) IS DISTINCT FROM 'object' OR (SELECT count(*) FROM jsonb_object_keys(p_data))<>6
 OR NOT (p_data ?& ARRAY['councilDate','reference','appreciation','distinction','workSanction','attendanceSanction'])
 OR EXISTS(SELECT 1 FROM jsonb_each(p_data) p WHERE jsonb_typeof(p.value)<>'string')
 OR coalesce(char_length(btrim(p_data->>'reference')),0) NOT BETWEEN 3 AND 180
 OR coalesce(char_length(btrim(p_data->>'appreciation')),0) NOT BETWEEN 1 AND 2000
 OR p_data->>'distinction' NOT IN ('none','honor_roll','honor_encouragement','honor_congratulations')
 OR p_data->>'workSanction' NOT IN ('none','warning','reprimand')
 OR p_data->>'attendanceSanction' NOT IN ('none','warning','reprimand')
 OR coalesce(p_data->>'councilDate','') !~ '^\d{4}-\d{2}-\d{2}$'
 THEN RAISE EXCEPTION 'R25_COUNCIL_FIELDS_REQUIRED' USING ERRCODE='22023';END IF;
 BEGIN day:=(p_data->>'councilDate')::date; EXCEPTION WHEN datetime_field_overflow OR invalid_datetime_format THEN RAISE EXCEPTION 'R25_COUNCIL_DATE' USING ERRCODE='22023';END;
 SELECT g.starts_on INTO STRICT min_day FROM schoolnet_private.school_grading_periods g WHERE g.id=p_period AND g.school_id=p_school AND g.school_year_id=p_year;
 IF day<min_day OR day>current_date THEN RAISE EXCEPTION 'R25_COUNCIL_DATE' USING ERRCODE='22023';END IF;
 RETURN p_data||jsonb_build_object('councilDate',day,'reference',btrim(p_data->>'reference'),'appreciation',btrim(p_data->>'appreciation'));
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_op_council_validate(jsonb,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Actual document source from the frozen approval, professional context and
-- recorded council; no fabricated comments, zero absences or ranks.
CREATE FUNCTION schoolnet_private.r25_op_build_document(p_approval uuid,p_snapshot uuid,p_context jsonb,p_council uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE a record; c record; p jsonb; s jsonb; v jsonb; idn jsonb; comments jsonb:='[]'; visas jsonb:='[]'; general jsonb;
BEGIN
 SELECT e.* INTO STRICT a FROM schoolnet_private.r25_op_events e WHERE e.id=p_approval AND e.kind='approved';
 SELECT e.* INTO STRICT c FROM schoolnet_private.r25_op_document_events e WHERE e.id=p_council AND e.dossier_id=a.dossier_id AND e.kind='council' AND e.approval_id=a.id;
 IF p_context->>'contextDigest' IS DISTINCT FROM c.source_digest OR p_context->>'approvalId' IS DISTINCT FROM a.id::text
 THEN RAISE EXCEPTION 'R25_COUNCIL_SOURCE_CHANGED' USING ERRCODE='40001';END IF;
 p:=a.payload->'projection';
 FOR s IN SELECT value FROM jsonb_array_elements(a.payload->'subjects') LOOP
  v:=s->'visa';
  IF jsonb_typeof(v) IS DISTINCT FROM 'object' OR v->>'sourceDigest' IS DISTINCT FROM s->>'sourceDigest'
  THEN RAISE EXCEPTION 'R25_INCOMPLETE_VISA' USING ERRCODE='22023';END IF;
  -- The operational visa is itself an immutable appreciation record, hence
  -- its event id is also the referenced draft id (not a legacy draft id).
  comments:=comments||jsonb_build_array(jsonb_build_object('id',v->>'eventId','subjectId',s->'subject'->>'subjectId','authorName',v->>'teacherName','body',v->>'body'));
  visas:=visas||jsonb_build_array(jsonb_build_object('subjectId',s->'subject'->>'subjectId','eventId',v->>'eventId','teacherId',v->>'teacherId',
   'teacherName',v->>'teacherName','draftId',v->>'eventId','sourceDigest',v->>'sourceDigest','visaAt',v->>'visaAt'));
 END LOOP;
 general:=a.payload->'summary';
 comments:=comments||jsonb_build_array(jsonb_build_object('id',a.related_event_id,'subjectId',NULL,'authorName',general->>'teacherName','body',general->>'body'));
 idn:=p_context->'identity';
 IF idn->>'recordId' IS NULL THEN idn:=idn||jsonb_build_object('recordId',p_snapshot,'recordVersion',1);END IF;
 RETURN p||jsonb_build_object('previewOnly',false,'documentState','administratively_validated','sourceEvidenceDigest',p_context->>'contextDigest',
  'principalMandateId',p_context->>'principalMandateId','comments',comments,
  'professional',jsonb_build_object('format','SCHOOLNET_PROFESSIONAL_A4_V1','pilotOnly',false,'attendancePolicy','OBSERVED_ONLY_NOT_CERTIFIED',
    'cohortDigest',p_context->>'cohortDigest','attendanceDigest',p_context->>'attendanceDigest',
    'identity',idn-'enrollmentDigest'-'identityRegistrySource','ranking',p_context->'ranking','attendance',p_context->'attendance',
    'principalName',general->>'teacherName','subjectVisas',visas,
    'council',jsonb_build_object('eventId',c.id,'sourceDigest',c.source_digest,'decision',c.payload)));
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_op_build_document(uuid,uuid,jsonb,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_r25_operational_api.document(
 p_action text,p_school uuid,p_year uuid,p_class uuid,p_period uuid,p_student uuid,
 p_expected_digest text DEFAULT NULL,p_expected_council uuid DEFAULT NULL,p_expected_snapshot uuid DEFAULT NULL,p_data jsonb DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE actor uuid:=auth.uid(); authority record; principal_mandate uuid; admin_id uuid; dossier uuid; approval record; council record; frozen record;
 ctx jsonb; decision jsonb; snapshot uuid; projection jsonb; expected jsonb; photodata text; guard text; state text;
BEGIN
 IF p_action IS NULL OR p_action NOT IN ('read','propose_council','freeze','source') OR p_school IS NULL OR p_year IS NULL OR p_class IS NULL OR p_period IS NULL OR p_student IS NULL
 THEN RAISE EXCEPTION 'R25_DOCUMENT_REQUEST' USING ERRCODE='22023';END IF;
 PERFORM schoolnet_private.s4g6b25_session(p_action IN ('propose_council','freeze'));
 IF NOT EXISTS(SELECT 1 FROM auth.users u WHERE u.id=actor AND NOT coalesce(u.is_anonymous,false) AND u.email_confirmed_at IS NOT NULL)
 THEN RAISE EXCEPTION 'R25_ACTOR_DENIED' USING ERRCODE='42501';END IF;
 IF p_action IN ('propose_council','read') AND public.get_my_role()::text='teacher' THEN
  SELECT * INTO STRICT authority FROM schoolnet_private.s4g4_draft_authority(p_school,p_period,p_class,p_student,NULL);
  IF authority.yr IS DISTINCT FROM p_year THEN RAISE EXCEPTION 'R25_SCOPE_DENIED' USING ERRCODE='42501';END IF; principal_mandate:=authority.mandate_id;
 ELSE
  PERFORM schoolnet_private.c3c3_require_school_admin(p_school);
  SELECT m.id INTO STRICT admin_id FROM public.schoolnet_school_memberships m WHERE m.school_id=p_school AND m.user_id=actor AND m.member_role='school_admin' AND m.status='active' AND m.revoked_at IS NULL;
  IF p_action='propose_council' THEN RAISE EXCEPTION 'R25_PRINCIPAL_REQUIRED' USING ERRCODE='42501';END IF;
 END IF;
 IF p_action IN ('propose_council','freeze') THEN
  IF current_setting('transaction_isolation')<>'read committed' THEN RAISE EXCEPTION 'R25_RETRY' USING ERRCODE='40001';END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(p_school::text||':'||p_year::text||':'||p_class::text||':'||p_period::text||':'||p_student::text,8252026));
  IF admin_id IS NOT NULL THEN
   PERFORM schoolnet_private.c3c3_require_school_admin(p_school);
   PERFORM 1 FROM public.schoolnet_school_memberships m WHERE m.id=admin_id AND m.status='active' AND m.revoked_at IS NULL FOR SHARE;
   IF NOT FOUND THEN RAISE EXCEPTION 'R25_ACTOR_DENIED' USING ERRCODE='42501';END IF;
  ELSE
   SELECT * INTO STRICT authority FROM schoolnet_private.s4g4_draft_authority(p_school,p_period,p_class,p_student,NULL);
   IF authority.yr IS DISTINCT FROM p_year THEN RAISE EXCEPTION 'R25_SCOPE_DENIED' USING ERRCODE='42501';END IF; principal_mandate:=authority.mandate_id;
  END IF;
 END IF;
 guard:=schoolnet_private.r25_operational_open_guard(p_school,p_year,p_class,p_period,p_student);
 IF guard<>'READY_FOR_ROLE_CHECKS' OR NOT schoolnet_private.s4g4_student_current(p_school,p_class,p_year,p_student)
 THEN RAISE EXCEPTION 'R25_SCOPE_BLOCKED:%',guard USING ERRCODE='42501';END IF;
 SELECT d.id INTO dossier FROM schoolnet_private.r25_op_dossiers d WHERE d.school_id=p_school AND d.year_id=p_year AND d.class_id=p_class AND d.period_id=p_period AND d.student_id=p_student;
 SELECT e.* INTO approval FROM schoolnet_private.r25_op_events e WHERE e.dossier_id=dossier AND e.kind<>'visa' ORDER BY seq DESC LIMIT 1;
 IF approval.kind IS DISTINCT FROM 'approved' THEN RAISE EXCEPTION 'R25_PEDAGOGY_APPROVAL_REQUIRED' USING ERRCODE='42501';END IF;
 ctx:=schoolnet_private.r25_op_document_context(p_school,p_year,p_class,p_period,p_student,dossier,approval.id);
 SELECT e.* INTO council FROM schoolnet_private.r25_op_document_events e WHERE e.dossier_id=dossier AND e.approval_id=approval.id AND e.kind='council' ORDER BY seq DESC LIMIT 1;
 SELECT e.* INTO frozen FROM schoolnet_private.r25_op_document_events e WHERE e.dossier_id=dossier AND e.approval_id=approval.id AND e.kind='frozen' ORDER BY seq DESC LIMIT 1;
 state:=CASE WHEN frozen.id IS NOT NULL AND frozen.source_digest IS DISTINCT FROM ctx->>'contextDigest' THEN 'frozen_source_changed'
  WHEN frozen.id IS NOT NULL THEN 'frozen'
  WHEN council.id IS NOT NULL AND council.source_digest=ctx->>'contextDigest' THEN 'council_recorded'
  ELSE 'council_required' END;
 IF p_action='read' THEN
  RETURN jsonb_build_object('scope',jsonb_build_object('schoolId',p_school,'schoolYearId',p_year,'classId',p_class,'periodId',p_period,'studentId',p_student),
   'dossierId',dossier,'approvalId',approval.id,'state',state,'contextDigest',ctx->>'contextDigest','ranking',ctx->'ranking',
   'attendance',ctx->'attendance','identity',(ctx->'identity')-'enrollmentDigest',
   'councilId',council.id,'council',council.payload,'snapshotId',frozen.id,
   'canPropose',admin_id IS NULL AND frozen.id IS NULL AND principal_mandate::text=ctx->>'principalMandateId',
   'canFreeze',admin_id IS NOT NULL AND state='council_recorded' AND council.actor_id<>actor AND schoolnet_private.s4g1_principal_effective(council.authority_id)
    AND ctx->'ranking'->>'state'='ready' AND ctx->'attendance'->>'state' IN ('observed','no_sessions'),
   'documentKind','OPERATIONAL_UNSIGNED');
 END IF;
 IF p_action='source' THEN
  IF admin_id IS NULL OR frozen.id IS NULL OR p_expected_snapshot IS DISTINCT FROM frozen.id OR state<>'frozen'
   OR NOT schoolnet_private.s4g1_principal_effective(council.authority_id)
   OR NOT EXISTS(SELECT 1 FROM public.schoolnet_school_memberships m JOIN public.profiles p ON p.id=m.user_id AND p.role::text='school_admin'
     WHERE m.id=frozen.authority_id AND m.school_id=p_school AND m.user_id=frozen.actor_id AND m.member_role='school_admin' AND m.status='active' AND m.revoked_at IS NULL)
  THEN RAISE EXCEPTION 'R25_DOCUMENT_SOURCE_DENIED' USING ERRCODE='42501';END IF;
  projection:=schoolnet_private.r25_op_build_document(approval.id,frozen.id,ctx,council.id);
  IF projection IS DISTINCT FROM frozen.payload->'projection' THEN RAISE EXCEPTION 'R25_FROZEN_SOURCE_CHANGED' USING ERRCODE='40001';END IF;
  expected:=jsonb_build_object('schoolId',p_school,'schoolYearId',p_year,'classId',p_class,'periodId',p_period,'studentId',p_student,
   'caseId',dossier,'snapshotId',frozen.id,'sourceDigest',schoolnet_private.r25_op_hash(projection),'documentRevision',(SELECT count(*) FROM schoolnet_private.r25_op_document_events e WHERE e.dossier_id=dossier AND e.kind='frozen' AND e.seq<=frozen.seq),'documentKind','OPERATIONAL_UNSIGNED');
  IF ctx->'identity'->>'photoState'='recorded' THEN
   SELECT regexp_replace(encode(i.photo_bytes,'base64'),'[[:space:]]','','g') INTO STRICT photodata FROM schoolnet_private.school_student_identity_events i
    WHERE i.id=(ctx->'identity'->>'recordId')::uuid AND i.school_id=p_school AND i.student_id=p_student AND i.school_year_id=p_year
      AND encode(sha256(i.photo_bytes),'hex')=ctx->'identity'->>'photoSha256';
  END IF;
  RETURN jsonb_build_object('source',expected||jsonb_build_object('caseState','approved','projection',projection,'photoBase64',photodata),
   'expected',expected,'sourceText',projection::text);
 END IF;
 IF frozen.id IS NOT NULL OR p_expected_digest IS DISTINCT FROM ctx->>'contextDigest' OR p_expected_council IS DISTINCT FROM council.id
 THEN RAISE EXCEPTION 'R25_DOCUMENT_STALE' USING ERRCODE='40001';END IF;
 IF p_action='propose_council' THEN
  IF admin_id IS NOT NULL OR principal_mandate::text IS DISTINCT FROM ctx->>'principalMandateId'
  THEN RAISE EXCEPTION 'R25_PRINCIPAL_REQUIRED' USING ERRCODE='42501';END IF;
  decision:=schoolnet_private.r25_op_council_validate(p_data,p_school,p_year,p_period);
  INSERT INTO schoolnet_private.r25_op_document_events(dossier_id,approval_id,actor_id,authority_id,kind,source_digest,payload)
  VALUES(dossier,approval.id,actor,principal_mandate,'council',ctx->>'contextDigest',decision) RETURNING id INTO snapshot;
 ELSE
  IF admin_id IS NULL OR state<>'council_recorded' OR council.actor_id=actor OR NOT schoolnet_private.s4g1_principal_effective(council.authority_id)
   OR ctx->'ranking'->>'state' IS DISTINCT FROM 'ready' OR ctx->'attendance'->>'state' NOT IN ('observed','no_sessions')
  THEN RAISE EXCEPTION 'R25_DOCUMENT_REQUIREMENTS' USING ERRCODE='42501';END IF;
  IF jsonb_typeof(p_data) IS DISTINCT FROM 'object' OR (SELECT count(*) FROM jsonb_object_keys(p_data))<>2
   OR p_data->'identityConfirmed' IS DISTINCT FROM 'true'::jsonb OR jsonb_typeof(p_data->'noSessionsAcknowledged') IS DISTINCT FROM 'boolean'
   OR (ctx->'attendance'->>'state'='no_sessions' AND p_data->'noSessionsAcknowledged' IS DISTINCT FROM 'true'::jsonb)
  THEN RAISE EXCEPTION 'R25_CONFIRMATION_REQUIRED' USING ERRCODE='22023';END IF;
  IF (SELECT count(*) FROM schoolnet_private.r25_op_document_events e WHERE e.dossier_id=dossier AND e.kind='frozen')>=50 THEN RAISE EXCEPTION 'R25_REVISION_LIMIT' USING ERRCODE='22023';END IF;
  snapshot:=gen_random_uuid();
  projection:=schoolnet_private.r25_op_build_document(approval.id,snapshot,ctx,council.id);
  INSERT INTO schoolnet_private.r25_op_document_events(id,dossier_id,approval_id,actor_id,authority_id,kind,source_digest,council_id,payload)
  VALUES(snapshot,dossier,approval.id,actor,admin_id,'frozen',ctx->>'contextDigest',council.id,
   jsonb_build_object('projection',projection,'confirmation',p_data,'sourceDigest',schoolnet_private.r25_op_hash(projection)));
 END IF;
 RETURN jsonb_build_object('eventId',snapshot,'action',p_action,'dossierId',dossier);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_r25_operational_api.document(text,uuid,uuid,uuid,uuid,uuid,text,uuid,uuid,jsonb) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_r25_operational_document(
 p_action text,p_school uuid,p_year uuid,p_class uuid,p_period uuid,p_student uuid,
 p_expected_digest text DEFAULT NULL,p_expected_council uuid DEFAULT NULL,p_expected_snapshot uuid DEFAULT NULL,p_data jsonb DEFAULT NULL
) RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_r25_operational_api.document(p_action,p_school,p_year,p_class,p_period,p_student,p_expected_digest,p_expected_council,p_expected_snapshot,p_data);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_r25_operational_document(text,uuid,uuid,uuid,uuid,uuid,text,uuid,uuid,jsonb) FROM PUBLIC,anon,authenticated,service_role;

-- Candidate only. No grants, no activation, no data migration. Install after pedagogy/document.
-- A correction invalidates all previous subject visas and preserves every frozen PDF.
-- Restrict only the new namespace; no changes to legacy object access.
CREATE POLICY r25_op_private_direct_guard ON storage.objects AS RESTRICTIVE FOR ALL TO anon,authenticated
 USING (bucket_id<>'schoolnet-v2-pilot-private-pdf' OR name NOT LIKE 'r25-operational/%')
 WITH CHECK (bucket_id<>'schoolnet-v2-pilot-private-pdf' OR name NOT LIKE 'r25-operational/%');
CREATE TABLE schoolnet_private.r25_op_pub_requests(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 dossier_id uuid NOT NULL REFERENCES schoolnet_private.r25_op_dossiers(id),
 snapshot_id uuid NOT NULL REFERENCES schoolnet_private.r25_op_document_events(id),
 actor_id uuid NOT NULL, authority_id uuid NOT NULL, session_id uuid NOT NULL,
 source_digest text NOT NULL CHECK(source_digest ~ '^[0-9a-f]{64}$'),
 recipients jsonb NOT NULL CHECK(jsonb_typeof(recipients)='array' AND jsonb_array_length(recipients) BETWEEN 1 AND 20),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE TABLE schoolnet_private.r25_op_publications(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 request_id uuid NOT NULL UNIQUE REFERENCES schoolnet_private.r25_op_pub_requests(id),
 dossier_id uuid NOT NULL REFERENCES schoolnet_private.r25_op_dossiers(id),
 snapshot_id uuid NOT NULL UNIQUE REFERENCES schoolnet_private.r25_op_document_events(id),
 sha256 text NOT NULL CHECK(sha256 ~ '^[0-9a-f]{64}$'),
 bytes integer NOT NULL CHECK(bytes BETWEEN 500 AND 1048576),
 object_path text NOT NULL UNIQUE, fingerprint text NOT NULL CHECK(fingerprint ~ '^[0-9a-f]{64}$'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE TABLE schoolnet_private.r25_op_withdrawals(
 publication_id uuid PRIMARY KEY REFERENCES schoolnet_private.r25_op_publications(id),
 actor_id uuid NOT NULL, authority_id uuid NOT NULL,
 reason text NOT NULL CHECK(char_length(btrim(reason)) BETWEEN 5 AND 500),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE INDEX r25_op_publication_dossier ON schoolnet_private.r25_op_publications(dossier_id);
ALTER TABLE schoolnet_private.r25_op_pub_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE schoolnet_private.r25_op_publications ENABLE ROW LEVEL SECURITY;
ALTER TABLE schoolnet_private.r25_op_withdrawals ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON schoolnet_private.r25_op_pub_requests,schoolnet_private.r25_op_publications,schoolnet_private.r25_op_withdrawals FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER r25_op_req_immutable BEFORE UPDATE OR DELETE ON schoolnet_private.r25_op_pub_requests FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_op_immutable();
CREATE TRIGGER r25_op_pub_immutable BEFORE UPDATE OR DELETE ON schoolnet_private.r25_op_publications FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_op_immutable();
CREATE TRIGGER r25_op_withdraw_immutable BEFORE UPDATE OR DELETE ON schoolnet_private.r25_op_withdrawals FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_op_immutable();

CREATE FUNCTION schoolnet_private.r25_op_pub_recipients(d schoolnet_private.r25_op_dossiers)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog AS $f$
 SELECT coalesce(jsonb_agg(jsonb_build_object('recipientId',x.recipient,'role',x.role,'linkId',x.link) ORDER BY x.recipient,x.link),'[]')
 FROM (SELECT d.student_id recipient,'student'::text role,NULL::uuid link
       UNION ALL SELECT l.parent_id,'parent',l.id FROM public.parent_links l WHERE l.student_id=d.student_id) x
 WHERE schoolnet_private.r25_family_recipient_current(d.school_id,d.year_id,d.class_id,d.student_id,x.recipient,x.role,x.link);
$f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_op_pub_recipients(schoolnet_private.r25_op_dossiers) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_op_pub_path(d schoolnet_private.r25_op_dossiers,r schoolnet_private.r25_op_pub_requests,p_sha text)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path=pg_catalog AS $f$
 SELECT 'r25-operational/'||d.school_id||'/'||d.year_id||'/'||d.class_id||'/'||d.period_id||'/'||d.id||'/'||r.snapshot_id||'/'||r.id||'/'||p_sha||'.pdf';
$f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_op_pub_path(schoolnet_private.r25_op_dossiers,schoolnet_private.r25_op_pub_requests,text) FROM PUBLIC,anon,authenticated,service_role;

-- The same per-dossier lock serializes publish, withdrawal, reopening and pedagogical changes.
CREATE FUNCTION schoolnet_r25_operational_api.publication(p_action text,p_dossier uuid,p_snapshot uuid DEFAULT NULL,p_recipients uuid[] DEFAULT NULL,p_request uuid DEFAULT NULL,p_reason text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE d schoolnet_private.r25_op_dossiers; r schoolnet_private.r25_op_pub_requests; b schoolnet_private.r25_op_publications;
 a record; f record; actor uuid:=auth.uid(); authority uuid; src jsonb; candidates jsonb; selected jsonb; rid uuid;
BEGIN
 IF p_action IS NULL OR p_action NOT IN ('read','request','source','withdraw','reopen') OR p_dossier IS NULL THEN RAISE EXCEPTION 'R25_PUBLICATION_REQUEST' USING ERRCODE='22023';END IF;
 PERFORM schoolnet_private.s4g6b25_session(p_action IN ('request','withdraw','reopen'));
 SELECT * INTO STRICT d FROM schoolnet_private.r25_op_dossiers WHERE id=p_dossier;
 PERFORM schoolnet_private.c3c3_require_school_admin(d.school_id);
 SELECT m.id INTO STRICT authority FROM public.schoolnet_school_memberships m WHERE m.school_id=d.school_id AND m.user_id=actor AND m.member_role='school_admin' AND m.status='active' AND m.revoked_at IS NULL;
 IF p_action IN ('request','withdraw','reopen') THEN
  IF current_setting('transaction_isolation')<>'read committed' THEN RAISE EXCEPTION 'R25_RETRY' USING ERRCODE='40001';END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(d.school_id::text||':'||d.year_id::text||':'||d.class_id::text||':'||d.period_id::text||':'||d.student_id::text,8252026));
  PERFORM schoolnet_private.c3c3_require_school_admin(d.school_id);
  PERFORM 1 FROM public.schoolnet_school_memberships m WHERE m.id=authority AND m.status='active' AND m.revoked_at IS NULL FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'R25_ACTOR_DENIED' USING ERRCODE='42501';END IF;
 END IF;
 SELECT * INTO a FROM schoolnet_private.r25_op_events WHERE dossier_id=d.id AND kind<>'visa' ORDER BY seq DESC LIMIT 1;
 SELECT * INTO f FROM schoolnet_private.r25_op_document_events WHERE dossier_id=d.id AND approval_id=a.id AND kind='frozen';
 SELECT * INTO b FROM schoolnet_private.r25_op_publications WHERE dossier_id=d.id AND NOT EXISTS(SELECT 1 FROM schoolnet_private.r25_op_withdrawals w WHERE w.publication_id=r25_op_publications.id);
 candidates:=schoolnet_private.r25_op_pub_recipients(d);
 IF p_action='read' THEN
  RETURN jsonb_build_object('dossierId',d.id,'snapshotId',f.id,'approvalId',a.id,'publicationId',b.id,'published',b.id IS NOT NULL,
    'publishedRecipients',coalesce((SELECT jsonb_agg(x.value||jsonb_build_object('name',coalesce(nullif(btrim(pr.full_name),''),'Compte habilité'),'current',candidates @> jsonb_build_array(x.value)))
     FROM schoolnet_private.r25_op_pub_requests q CROSS JOIN LATERAL jsonb_array_elements(q.recipients) x JOIN public.profiles pr ON pr.id=(x.value->>'recipientId')::uuid WHERE q.id=b.request_id),'[]'),
    'canReopen',a.kind='approved' AND b.id IS NULL,'alreadyPublished',EXISTS(SELECT 1 FROM schoolnet_private.r25_op_publications WHERE snapshot_id=f.id),
    'recipients',coalesce((SELECT jsonb_agg(x.value||jsonb_build_object('name',coalesce(nullif(btrim(pr.full_name),''),'Compte habilité'))) FROM jsonb_array_elements(candidates) x JOIN public.profiles pr ON pr.id=(x.value->>'recipientId')::uuid),'[]'));
 END IF;
 IF p_action='withdraw' THEN
  IF b.id IS NULL OR b.snapshot_id IS DISTINCT FROM p_snapshot OR b.id IS DISTINCT FROM p_request OR coalesce(char_length(btrim(p_reason)),0) NOT BETWEEN 5 AND 500 THEN RAISE EXCEPTION 'R25_WITHDRAW_CHANGED' USING ERRCODE='40001';END IF;
  INSERT INTO schoolnet_private.r25_op_withdrawals VALUES(b.id,actor,authority,btrim(p_reason),clock_timestamp());
  RETURN jsonb_build_object('withdrawn',b.id);
 END IF;
 IF p_action='reopen' THEN
  IF a.kind IS DISTINCT FROM 'approved' OR a.id IS DISTINCT FROM p_request OR b.id IS NOT NULL OR coalesce(char_length(btrim(p_reason)),0) NOT BETWEEN 5 AND 500 THEN RAISE EXCEPTION 'R25_REOPEN_CHANGED' USING ERRCODE='40001';END IF;
  IF schoolnet_private.r25_operational_open_guard(d.school_id,d.year_id,d.class_id,d.period_id,d.student_id)<>'READY_FOR_ROLE_CHECKS' THEN RAISE EXCEPTION 'R25_SCOPE_BLOCKED' USING ERRCODE='42501';END IF;
  INSERT INTO schoolnet_private.r25_op_events(dossier_id,actor_id,kind,source_digest,authority_id,related_event_id,payload)
  VALUES(d.id,actor,'reopened',a.source_digest,authority,a.id,jsonb_build_object('reason',btrim(p_reason))) RETURNING id INTO rid;
  RETURN jsonb_build_object('reopened',rid);
 END IF;
 IF a.kind IS DISTINCT FROM 'approved' OR f.id IS NULL OR b.id IS NOT NULL OR EXISTS(SELECT 1 FROM schoolnet_private.r25_op_publications WHERE snapshot_id=f.id) THEN RAISE EXCEPTION 'R25_PUBLICATION_UNAVAILABLE' USING ERRCODE='42501';END IF;
 src:=schoolnet_r25_operational_api.document('source',d.school_id,d.year_id,d.class_id,d.period_id,d.student_id,NULL,NULL,f.id,NULL);
 IF p_action='request' THEN
  IF f.id IS DISTINCT FROM p_snapshot OR coalesce(cardinality(p_recipients),0) NOT BETWEEN 1 AND 20 OR array_position(p_recipients,NULL) IS NOT NULL THEN RAISE EXCEPTION 'R25_RECIPIENTS_REQUIRED' USING ERRCODE='22023';END IF;
  SELECT jsonb_agg(x.value ORDER BY x.value->>'recipientId') INTO selected FROM jsonb_array_elements(candidates) x WHERE (x.value->>'recipientId')::uuid=ANY(p_recipients);
  IF jsonb_array_length(selected) IS DISTINCT FROM cardinality(p_recipients) OR (SELECT count(DISTINCT x) FROM unnest(p_recipients) x)<>cardinality(p_recipients)
  THEN RAISE EXCEPTION 'R25_RECIPIENT_DENIED' USING ERRCODE='42501';END IF;
  -- Reuse an unexpired identical intent; cap new intent creation per snapshot.
  SELECT q.id INTO rid FROM schoolnet_private.r25_op_pub_requests q WHERE q.dossier_id=d.id AND q.snapshot_id=f.id AND q.actor_id=actor AND q.authority_id=authority AND q.session_id::text=auth.jwt()->>'session_id' AND q.source_digest=src->'expected'->>'sourceDigest' AND q.recipients=selected AND q.created_at>=clock_timestamp()-interval '5 minutes' ORDER BY q.created_at DESC LIMIT 1;
  IF rid IS NOT NULL THEN RETURN jsonb_build_object('requestId',rid);END IF;
  IF (SELECT count(*) FROM schoolnet_private.r25_op_pub_requests q WHERE q.snapshot_id=f.id AND q.created_at>=clock_timestamp()-interval '5 minutes')>=5 THEN RAISE EXCEPTION 'R25_RETRY_LATER' USING ERRCODE='22023';END IF;
  INSERT INTO schoolnet_private.r25_op_pub_requests(dossier_id,snapshot_id,actor_id,authority_id,session_id,source_digest,recipients)
  VALUES(d.id,f.id,actor,authority,(auth.jwt()->>'session_id')::uuid,src->'expected'->>'sourceDigest',selected) RETURNING id INTO rid;
  RETURN jsonb_build_object('requestId',rid);
 END IF;
 SELECT * INTO STRICT r FROM schoolnet_private.r25_op_pub_requests WHERE id=p_request AND dossier_id=d.id;
 IF r.snapshot_id<>f.id OR r.actor_id<>actor OR r.authority_id<>authority OR r.session_id::text IS DISTINCT FROM auth.jwt()->>'session_id'
 OR r.created_at<clock_timestamp()-interval '5 minutes' OR r.source_digest IS DISTINCT FROM src->'expected'->>'sourceDigest'
 OR NOT candidates @> r.recipients THEN RAISE EXCEPTION 'R25_REQUEST_STALE' USING ERRCODE='42501';END IF;
 RETURN src||jsonb_build_object('requestId',r.id);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_r25_operational_api.publication(text,uuid,uuid,uuid[],uuid,text) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_r25_operational_publication(p_action text,p_dossier uuid,p_snapshot uuid DEFAULT NULL,p_recipients uuid[] DEFAULT NULL,p_request uuid DEFAULT NULL,p_reason text DEFAULT NULL)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_r25_operational_api.publication(p_action,p_dossier,p_snapshot,p_recipients,p_request,p_reason)
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_r25_operational_publication(text,uuid,uuid,uuid[],uuid,text) FROM PUBLIC,anon,authenticated,service_role;

-- Only the trusted Edge worker can commit, following actual byte read-back.
-- Original user's verified claims are temporarily reinstated to reuse the exact source/session/role checks.
CREATE FUNCTION schoolnet_r25_operational_api.publish_worker(p_dossier uuid,p_request uuid,p_actor uuid,p_session uuid,p_exp bigint,p_content bytea)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE d schoolnet_private.r25_op_dossiers; r schoolnet_private.r25_op_pub_requests; src jsonb; sha text; path text; fp text; result uuid; claims text;
BEGIN
 IF auth.jwt()->>'role' IS DISTINCT FROM 'service_role' OR p_actor IS NULL OR p_session IS NULL OR p_exp IS NULL OR p_exp<=extract(epoch FROM clock_timestamp()) OR p_exp>extract(epoch FROM clock_timestamp()+interval '24 hours') OR p_content IS NULL OR octet_length(p_content) NOT BETWEEN 500 AND 1048576
 OR substring(p_content from 1 for 5)<>convert_to('%PDF-','UTF8') THEN RAISE EXCEPTION 'R25_WORKER_DENIED' USING ERRCODE='42501';END IF;
 SELECT * INTO STRICT d FROM schoolnet_private.r25_op_dossiers WHERE id=p_dossier;
 PERFORM pg_advisory_xact_lock(hashtextextended(d.school_id::text||':'||d.year_id::text||':'||d.class_id::text||':'||d.period_id::text||':'||d.student_id::text,8252026));
 SELECT * INTO STRICT r FROM schoolnet_private.r25_op_pub_requests WHERE id=p_request AND dossier_id=d.id AND actor_id=p_actor AND session_id=p_session;
 claims:=current_setting('request.jwt.claims',true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',p_actor,'role','authenticated','session_id',p_session,'exp',p_exp)::text,true);
 PERFORM schoolnet_private.s4g6b25_session(true);
 -- Pin the original administrative membership and nominated relationship incarnations.
 PERFORM 1 FROM public.schoolnet_school_memberships m WHERE m.id=r.authority_id AND m.school_id=d.school_id AND m.user_id=p_actor AND m.member_role='school_admin' AND m.status='active' AND m.revoked_at IS NULL FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_ACTOR_DENIED' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM schoolnet_private.r25_operational_years y WHERE y.school_id=d.school_id AND y.school_year_id=d.year_id AND y.enabled FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_SCOPE_BLOCKED' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM auth.users u WHERE u.id=d.student_id OR u.id IN (SELECT (x.value->>'recipientId')::uuid FROM jsonb_array_elements(r.recipients) x) ORDER BY u.id FOR SHARE;
 PERFORM 1 FROM public.parent_links l WHERE l.id IN (SELECT (x.value->>'linkId')::uuid FROM jsonb_array_elements(r.recipients) x WHERE x.value->>'role'='parent') ORDER BY l.id FOR SHARE;
 src:=schoolnet_r25_operational_api.publication('source',d.id,NULL,NULL,r.id,NULL);
 sha:=encode(sha256(p_content),'hex');path:=schoolnet_private.r25_op_pub_path(d,r,sha);
 PERFORM 1 FROM storage.objects o JOIN storage.buckets k ON k.id=o.bucket_id AND NOT k.public WHERE o.bucket_id='schoolnet-v2-pilot-private-pdf' AND o.name=path FOR SHARE OF o,k;
 fp:=schoolnet_private.s4g6b_object_fingerprint(path,octet_length(p_content));
 IF fp IS NULL THEN RAISE EXCEPTION 'R25_STORAGE_PROOF_REQUIRED' USING ERRCODE='42501';END IF;
 INSERT INTO schoolnet_private.r25_op_publications(request_id,dossier_id,snapshot_id,sha256,bytes,object_path,fingerprint)
 VALUES(r.id,d.id,r.snapshot_id,sha,octet_length(p_content),path,fp) RETURNING id INTO result;
 PERFORM schoolnet_private.s4g6b25_session(true);
 PERFORM set_config('request.jwt.claims',claims,true);
 RETURN jsonb_build_object('publicationId',result,'sha256',sha);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_r25_operational_api.publish_worker(uuid,uuid,uuid,uuid,bigint,bytea) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_r25_operational_publish_worker(p_dossier uuid,p_request uuid,p_actor uuid,p_session uuid,p_exp bigint,p_content bytea)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_r25_operational_api.publish_worker(p_dossier,p_request,p_actor,p_session,p_exp,p_content)
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_r25_operational_publish_worker(uuid,uuid,uuid,uuid,bigint,bytea) FROM PUBLIC,anon,authenticated,service_role;

-- Publication is immutable; availability is recalculated at every list/proof.
CREATE FUNCTION schoolnet_r25_operational_api.family(p_publication uuid DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE result jsonb; actor uuid:=auth.uid();
BEGIN
 PERFORM schoolnet_private.s4g6b25_session(false);
 IF public.get_my_role()::text NOT IN ('parent','student') THEN RAISE EXCEPTION 'R25_FAMILY_DENIED' USING ERRCODE='42501';END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('publicationId',b.id,'studentName',f.payload->'projection'->'professional'->'identity'->>'officialName',
  'schoolName',f.payload->'projection'->'professional'->'identity'->>'schoolName','periodName',f.payload->'projection'->'professional'->'identity'->>'periodName',
  'yearName',f.payload->'projection'->'professional'->'identity'->>'schoolYearName','publishedAt',b.created_at)
  ||CASE WHEN p_publication IS NULL THEN '{}'::jsonb ELSE jsonb_build_object('path',b.object_path,'sha256',b.sha256,'bytes',b.bytes,'fingerprint',b.fingerprint) END ORDER BY b.created_at DESC),'[]')
 INTO result FROM schoolnet_private.r25_op_publications b JOIN schoolnet_private.r25_op_pub_requests r ON r.id=b.request_id
 JOIN schoolnet_private.r25_op_dossiers d ON d.id=b.dossier_id JOIN schoolnet_private.r25_op_document_events f ON f.id=b.snapshot_id
 JOIN schoolnet_private.r25_operational_years y ON y.school_id=d.school_id AND y.school_year_id=d.year_id AND y.enabled
 JOIN public.schoolnet_schools s ON s.id=d.school_id AND s.status='active'
 WHERE (p_publication IS NULL OR b.id=p_publication) AND NOT EXISTS(SELECT 1 FROM schoolnet_private.r25_op_withdrawals w WHERE w.publication_id=b.id)
 AND EXISTS(SELECT 1 FROM jsonb_array_elements(r.recipients) x WHERE (x.value->>'recipientId')::uuid=actor AND schoolnet_private.r25_family_recipient_current(d.school_id,d.year_id,d.class_id,d.student_id,actor,x.value->>'role',(x.value->>'linkId')::uuid))
 AND EXISTS(SELECT 1 FROM public.student_enrollments e WHERE e.student_id=d.student_id AND e.school_year_id=d.year_id AND e.class_id=d.class_id AND e.status::text='active' AND char_length(btrim(e.enrollment_number))>0)
 AND b.fingerprint=schoolnet_private.s4g6b_object_fingerprint(b.object_path,b.bytes);
 IF p_publication IS NOT NULL THEN
  IF jsonb_array_length(result)<>1 THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;RETURN result->0;
 END IF;
 RETURN result;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_r25_operational_api.family(uuid) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_r25_operational_family(p_publication uuid DEFAULT NULL)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_r25_operational_api.family(p_publication)
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_r25_operational_family(uuid) FROM PUBLIC,anon,authenticated,service_role;


-- Exact tested role grants.
GRANT USAGE ON SCHEMA schoolnet_r25_operational_api TO authenticated;
GRANT EXECUTE ON FUNCTION schoolnet_r25_operational_api.pedagogy(text,uuid,uuid,uuid,uuid,uuid,uuid,text,uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.schoolnet_r25_operational_pedagogy(text,uuid,uuid,uuid,uuid,uuid,uuid,text,uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION schoolnet_r25_operational_api.document(text,uuid,uuid,uuid,uuid,uuid,text,uuid,uuid,jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.schoolnet_r25_operational_document(text,uuid,uuid,uuid,uuid,uuid,text,uuid,uuid,jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.schoolnet_r25_operational_publication(text,uuid,uuid,uuid[],uuid,text),schoolnet_r25_operational_api.publication(text,uuid,uuid,uuid[],uuid,text), public.schoolnet_r25_operational_family(uuid),schoolnet_r25_operational_api.family(uuid) TO authenticated;
GRANT USAGE ON SCHEMA schoolnet_r25_operational_api TO service_role;
GRANT EXECUTE ON FUNCTION public.schoolnet_r25_operational_publish_worker(uuid,uuid,uuid,uuid,bigint,bytea),schoolnet_r25_operational_api.publish_worker(uuid,uuid,uuid,uuid,bigint,bytea) TO service_role;

DO $release$ BEGIN
 IF EXISTS(SELECT 1 FROM schoolnet_private.r25_operational_years) OR has_function_privilege('anon','public.schoolnet_r25_operational_family(uuid)','EXECUTE') OR has_function_privilege('authenticated','public.schoolnet_r25_operational_publish_worker(uuid,uuid,uuid,uuid,bigint,bytea)','EXECUTE') OR has_table_privilege('authenticated','schoolnet_private.r25_op_publications','SELECT') THEN RAISE EXCEPTION 'R25 installation lock failure'; END IF;
END $release$;
