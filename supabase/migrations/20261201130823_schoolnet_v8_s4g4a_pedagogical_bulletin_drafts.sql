-- S4-G.4-A: pedagogical draft inputs, no freeze, PDF, approval or publication.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='60s';
CREATE TABLE schoolnet_private.school_bulletin_pedagogical_draft_events (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 school_id uuid NOT NULL REFERENCES public.schoolnet_schools(id) ON DELETE RESTRICT,
 school_year_id uuid NOT NULL REFERENCES public.school_years(id) ON DELETE RESTRICT,
 class_id uuid NOT NULL REFERENCES public.classes(id) ON DELETE RESTRICT,
 period_id uuid NOT NULL REFERENCES schoolnet_private.school_grading_periods(id) ON DELETE RESTRICT,
 student_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 subject_id uuid REFERENCES public.academic_subjects(id) ON DELETE RESTRICT,
 actor_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 teacher_assignment_id uuid REFERENCES public.schoolnet_school_teacher_subject_assignments(id) ON DELETE RESTRICT,
 principal_mandate_id uuid REFERENCES schoolnet_private.school_class_principal_mandates(id) ON DELETE RESTRICT,
 authority_stamp text NOT NULL CHECK(char_length(authority_stamp)=32),
 previous_id uuid REFERENCES schoolnet_private.school_bulletin_pedagogical_draft_events(id) ON DELETE RESTRICT,
 body text NOT NULL CHECK(char_length(btrim(body)) BETWEEN 1 AND 1000),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK ((subject_id IS NOT NULL AND teacher_assignment_id IS NOT NULL AND principal_mandate_id IS NULL)
 OR (subject_id IS NULL AND teacher_assignment_id IS NULL AND principal_mandate_id IS NOT NULL))
);
CREATE INDEX s4g4_draft_scope ON schoolnet_private.school_bulletin_pedagogical_draft_events
 (school_id,class_id,period_id,student_id,actor_id,subject_id,created_at DESC,id DESC);
CREATE UNIQUE INDEX s4g4_draft_previous_unique ON schoolnet_private.school_bulletin_pedagogical_draft_events(previous_id) WHERE previous_id IS NOT NULL;
ALTER TABLE schoolnet_private.school_bulletin_pedagogical_draft_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON schoolnet_private.school_bulletin_pedagogical_draft_events FROM PUBLIC,anon,authenticated;
CREATE FUNCTION schoolnet_private.s4g4_no_draft_mutation() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog AS $f$
BEGIN RAISE EXCEPTION 'S4G4_HISTORY_IMMUTABLE' USING ERRCODE='42501'; END $f$;
CREATE TRIGGER s4g4_draft_history_guard BEFORE UPDATE OR DELETE ON schoolnet_private.school_bulletin_pedagogical_draft_events
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4g4_no_draft_mutation();
REVOKE ALL ON FUNCTION schoolnet_private.s4g4_no_draft_mutation() FROM PUBLIC,anon,authenticated;

CREATE FUNCTION schoolnet_private.s4g4_read_scope(p_school uuid,p_period uuid,p_class uuid)
RETURNS uuid LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE yr uuid;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'S4G4_DENIED' USING ERRCODE='42501'; END IF;
 SELECT gp.school_year_id INTO yr FROM schoolnet_private.school_grading_periods gp
 JOIN public.schoolnet_schools s ON s.id=gp.school_id AND s.status='active'
 JOIN public.classes c ON c.id=p_class AND c.school_id=gp.school_id AND c.school_year_id=gp.school_year_id AND c.learning_context='school'
 WHERE gp.id=p_period AND gp.school_id=p_school;
 IF yr IS NULL THEN RAISE EXCEPTION 'S4G4_DENIED' USING ERRCODE='42501'; END IF;
 IF NOT schoolnet_private.s4g1_is_class_principal(p_school,p_class,yr)
 THEN PERFORM schoolnet_private.c3c3_require_school_admin(p_school); END IF;
 RETURN yr;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g4_read_scope(uuid,uuid,uuid) FROM PUBLIC,anon,authenticated;

-- Same numeric kernel and eligible official assessment joins as S4-D.3b.
CREATE FUNCTION schoolnet_private.s4g4_student_projection(
 p_school_id uuid, p_period_id uuid, p_class_id uuid, p_student_id uuid
) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog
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
  'subjects',v_subjects
 );
END $report$;


REVOKE ALL ON FUNCTION schoolnet_private.s4g4_student_projection(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated;

CREATE FUNCTION schoolnet_private.s4g4_student_current(p_school uuid,p_class uuid,p_year uuid,p_student uuid)
RETURNS boolean LANGUAGE sql STABLE SET search_path=pg_catalog AS $f$
 SELECT EXISTS(SELECT 1 FROM public.schoolnet_school_student_class_assignments a
 JOIN public.schoolnet_school_memberships m ON m.school_id=a.school_id AND m.user_id=a.student_id
  AND m.member_role='student' AND m.status='active' AND m.revoked_at IS NULL
 JOIN public.profiles p ON p.id=a.student_id AND p.role::text='student'
 WHERE a.school_id=p_school AND a.class_id=p_class AND a.school_year_id=p_year AND a.student_id=p_student
  AND a.status='active' AND a.revoked_at IS NULL)
 AND (SELECT count(*) FROM public.schoolnet_school_student_class_assignments a WHERE a.student_id=p_student
  AND a.school_year_id=p_year AND a.status='active' AND a.revoked_at IS NULL)=1;
$f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g4_student_current(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated;

-- Authorizations for a subject are keyed to the original active teaching assignment and membership.
-- General synthesis is keyed to the effective principal mandate. Neither permits note edits.
CREATE FUNCTION schoolnet_private.s4g4_draft_authority(p_school uuid,p_period uuid,p_class uuid,p_student uuid,p_subject uuid)
RETURNS TABLE(yr uuid,assignment_id uuid,mandate_id uuid,stamp text)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $f$
BEGIN
 IF auth.uid() IS NULL OR public.get_my_role()::text IS DISTINCT FROM 'teacher'
 THEN RAISE EXCEPTION 'S4G4_TEACHER_REQUIRED' USING ERRCODE='42501'; END IF;
 SELECT gp.school_year_id INTO yr FROM schoolnet_private.school_grading_periods gp
 JOIN public.schoolnet_schools s ON s.id=gp.school_id AND s.status='active'
 JOIN public.classes c ON c.id=p_class AND c.school_id=gp.school_id AND c.school_year_id=gp.school_year_id AND c.learning_context='school'
 WHERE gp.id=p_period AND gp.school_id=p_school;
 IF yr IS NULL OR NOT schoolnet_private.s4g4_student_current(p_school,p_class,yr,p_student)
 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_official_curricula cu WHERE cu.school_id=p_school
  AND cu.class_id=p_class AND cu.school_year_id=yr AND cu.period_id=p_period AND cu.status='approved'
  AND (p_subject IS NULL OR EXISTS(SELECT 1 FROM schoolnet_private.school_official_curriculum_subjects cs WHERE cs.curriculum_id=cu.id AND cs.subject_id=p_subject)))
 THEN RAISE EXCEPTION 'S4G4_DRAFT_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 IF p_subject IS NULL THEN
  SELECT d.id,md5(d.id::text) INTO mandate_id,stamp FROM schoolnet_private.school_class_principal_mandates d
   WHERE d.school_id=p_school AND d.class_id=p_class AND d.school_year_id=yr AND d.teacher_id=auth.uid()
    AND schoolnet_private.s4g1_principal_effective(d.id);
 ELSE
  SELECT a.id,md5(a.id::text||':'||extract(epoch from a.assigned_at)::text||':'||m.id::text||':'||extract(epoch from m.assigned_at)::text)
   INTO assignment_id,stamp FROM public.schoolnet_school_teacher_subject_assignments a
   JOIN public.schoolnet_school_memberships m ON m.school_id=a.school_id AND m.user_id=a.teacher_id AND m.member_role='teacher' AND m.status='active' AND m.revoked_at IS NULL
   JOIN public.profiles t ON t.id=a.teacher_id AND t.role::text='teacher'
   JOIN public.academic_subjects s ON s.id=a.subject_id AND s.is_active AND (s.school_id IS NULL OR s.school_id=a.school_id)
   WHERE a.school_id=p_school AND a.class_id=p_class AND a.school_year_id=yr AND a.subject_id=p_subject
    AND a.teacher_id=auth.uid() AND a.status='active' AND a.revoked_at IS NULL;
 END IF;
 IF stamp IS NULL THEN RAISE EXCEPTION 'S4G4_DRAFT_AUTHORITY_DENIED' USING ERRCODE='42501'; END IF;
 RETURN NEXT;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g4_draft_authority(uuid,uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated;

CREATE FUNCTION schoolnet_private.s4g4_draft_current(p_school uuid,p_period uuid,p_class uuid,p_student uuid,p_subject uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE a record; e schoolnet_private.school_bulletin_pedagogical_draft_events%ROWTYPE;
BEGIN
 SELECT * INTO STRICT a FROM schoolnet_private.s4g4_draft_authority(p_school,p_period,p_class,p_student,p_subject);
 SELECT * INTO e FROM schoolnet_private.school_bulletin_pedagogical_draft_events d
 WHERE d.school_id=p_school AND d.period_id=p_period AND d.class_id=p_class AND d.school_year_id=a.yr AND d.student_id=p_student
 AND d.actor_id=auth.uid() AND d.subject_id IS NOT DISTINCT FROM p_subject AND d.authority_stamp=a.stamp
 ORDER BY d.created_at DESC,d.id DESC LIMIT 1;
 RETURN jsonb_build_object('schoolId',p_school,'schoolYearId',a.yr,'classId',p_class,'periodId',p_period,'studentId',p_student,
  'subjectId',p_subject,'draft',CASE WHEN e.id IS NULL THEN NULL ELSE jsonb_build_object('id',e.id,'body',e.body,'createdAt',e.created_at) END);
END $f$;
CREATE FUNCTION schoolnet_private.s4g4_save_draft(p_school uuid,p_period uuid,p_class uuid,p_student uuid,p_subject uuid,p_expected uuid,p_body text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE a record; old_id uuid; new_id uuid;
BEGIN
 IF p_body IS NULL OR char_length(btrim(p_body)) NOT BETWEEN 1 AND 1000 THEN RAISE EXCEPTION 'S4G4_TEXT_REQUIRED' USING ERRCODE='22023'; END IF;
 IF current_setting('transaction_isolation')<>'read committed' THEN RAISE EXCEPTION 'S4G4_RETRY' USING ERRCODE='40001'; END IF;
 SELECT * INTO STRICT a FROM schoolnet_private.s4g4_draft_authority(p_school,p_period,p_class,p_student,p_subject);
 PERFORM pg_advisory_xact_lock(hashtextextended(p_school::text||':'||p_period::text||':'||p_class::text||':'||p_student::text||':'||COALESCE(p_subject::text,'general')||':'||auth.uid()::text,84004));
 SELECT * INTO STRICT a FROM schoolnet_private.s4g4_draft_authority(p_school,p_period,p_class,p_student,p_subject);
 SELECT d.id INTO old_id FROM schoolnet_private.school_bulletin_pedagogical_draft_events d
 WHERE d.school_id=p_school AND d.period_id=p_period AND d.class_id=p_class AND d.school_year_id=a.yr AND d.student_id=p_student
 AND d.actor_id=auth.uid() AND d.subject_id IS NOT DISTINCT FROM p_subject AND d.authority_stamp=a.stamp
 ORDER BY d.created_at DESC,d.id DESC LIMIT 1;
 IF old_id IS DISTINCT FROM p_expected THEN RAISE EXCEPTION 'S4G4_STALE_DRAFT' USING ERRCODE='40001'; END IF;
 INSERT INTO schoolnet_private.school_bulletin_pedagogical_draft_events(school_id,school_year_id,class_id,period_id,student_id,subject_id,actor_id,
  teacher_assignment_id,principal_mandate_id,authority_stamp,previous_id,body)
 VALUES(p_school,a.yr,p_class,p_period,p_student,p_subject,auth.uid(),a.assignment_id,a.mandate_id,a.stamp,old_id,btrim(p_body)) RETURNING id INTO new_id;
 RETURN jsonb_build_object('id',new_id);
END $f$;

-- Teacher-owned subject preview remains unchanged; this catalogue is only for coordination/supervision.
CREATE FUNCTION schoolnet_private.s4g4_roster(p_school uuid,p_period uuid,p_class uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE yr uuid; students jsonb; n bigint;
BEGIN
 yr:=schoolnet_private.s4g4_read_scope(p_school,p_period,p_class);
 SELECT count(*) INTO n FROM public.schoolnet_school_student_class_assignments a
 JOIN public.schoolnet_school_memberships m ON m.school_id=a.school_id AND m.user_id=a.student_id AND m.member_role='student' AND m.status='active' AND m.revoked_at IS NULL
 JOIN public.profiles p ON p.id=a.student_id AND p.role::text='student'
 WHERE a.school_id=p_school AND a.class_id=p_class AND a.school_year_id=yr AND a.status='active' AND a.revoked_at IS NULL;
 IF n>250 THEN RAISE EXCEPTION 'S4G4_ROSTER_LIMIT' USING ERRCODE='54000'; END IF;
 SELECT COALESCE(jsonb_agg(jsonb_build_object('studentId',q.id,'studentName',q.name) ORDER BY q.name,q.id),'[]'::jsonb) INTO students
 FROM (SELECT DISTINCT p.id,COALESCE(NULLIF(btrim(p.full_name),''),'Élève') AS name
 FROM public.schoolnet_school_student_class_assignments a JOIN public.schoolnet_school_memberships m ON m.school_id=a.school_id AND m.user_id=a.student_id AND m.member_role='student' AND m.status='active' AND m.revoked_at IS NULL
 JOIN public.profiles p ON p.id=a.student_id AND p.role::text='student' WHERE a.school_id=p_school AND a.class_id=p_class AND a.school_year_id=yr AND a.status='active' AND a.revoked_at IS NULL) q;
 RETURN jsonb_build_object('schoolId',p_school,'schoolYearId',yr,'classId',p_class,'periodId',p_period,'students',students,
 'canEditGeneral',schoolnet_private.s4g1_is_class_principal(p_school,p_class,yr));
END $f$;

CREATE FUNCTION schoolnet_private.s4g4_coordination_preview(p_school uuid,p_period uuid,p_class uuid,p_student uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE yr uuid; result jsonb; comments jsonb; general_edit boolean;
BEGIN
 yr:=schoolnet_private.s4g4_read_scope(p_school,p_period,p_class);
 result:=schoolnet_private.s4g4_student_projection(p_school,p_period,p_class,p_student);
 general_edit:=schoolnet_private.s4g1_is_class_principal(p_school,p_class,yr);
 -- Only effective, current-authority contributions enter the live draft.
 SELECT COALESCE(jsonb_agg(jsonb_build_object('id',q.id,'subjectId',q.subject_id,'authorName',q.author_name,
  'body',q.body,'createdAt',q.created_at) ORDER BY q.subject_id NULLS LAST,q.author_name,q.id),'[]'::jsonb)
 INTO comments FROM (
 SELECT DISTINCT ON (d.subject_id,d.actor_id) d.id,d.subject_id,d.actor_id,d.body,d.created_at,
 COALESCE(NULLIF(btrim(p.full_name),''),'Enseignant') AS author_name
 FROM schoolnet_private.school_bulletin_pedagogical_draft_events d JOIN public.profiles p ON p.id=d.actor_id AND p.role::text='teacher'
 WHERE d.school_id=p_school AND d.school_year_id=yr AND d.class_id=p_class AND d.period_id=p_period AND d.student_id=p_student
 AND ((d.subject_id IS NULL AND schoolnet_private.s4g1_principal_effective(d.principal_mandate_id))
 OR (d.subject_id IS NOT NULL AND EXISTS(
  SELECT 1 FROM public.schoolnet_school_teacher_subject_assignments a
  JOIN public.schoolnet_school_memberships m ON m.school_id=a.school_id AND m.user_id=a.teacher_id AND m.member_role='teacher' AND m.status='active' AND m.revoked_at IS NULL
  JOIN public.academic_subjects s ON s.id=a.subject_id AND s.is_active AND (s.school_id IS NULL OR s.school_id=a.school_id)
  WHERE a.id=d.teacher_assignment_id AND a.teacher_id=d.actor_id AND a.school_id=p_school AND a.school_year_id=yr
   AND a.class_id=p_class AND a.subject_id=d.subject_id AND a.status='active' AND a.revoked_at IS NULL
   AND d.authority_stamp=md5(a.id::text||':'||extract(epoch from a.assigned_at)::text||':'||m.id::text||':'||extract(epoch from m.assigned_at)::text))))
 AND (d.subject_id IS NULL OR EXISTS(SELECT 1 FROM jsonb_array_elements(result->'subjects') r WHERE r->>'subjectId'=d.subject_id::text))
 ORDER BY d.subject_id,d.actor_id,d.created_at DESC,d.id DESC
 ) q;
 RETURN result||jsonb_build_object('comments',comments,'canEditGeneral',general_edit AND schoolnet_private.s4g4_student_current(p_school,p_class,yr,p_student));
END $f$;

REVOKE ALL ON FUNCTION schoolnet_private.s4g4_draft_current(uuid,uuid,uuid,uuid,uuid),
 schoolnet_private.s4g4_save_draft(uuid,uuid,uuid,uuid,uuid,uuid,text),schoolnet_private.s4g4_roster(uuid,uuid,uuid),
 schoolnet_private.s4g4_coordination_preview(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4g4_draft_current(uuid,uuid,uuid,uuid,uuid),
 schoolnet_private.s4g4_save_draft(uuid,uuid,uuid,uuid,uuid,uuid,text),schoolnet_private.s4g4_roster(uuid,uuid,uuid),
 schoolnet_private.s4g4_coordination_preview(uuid,uuid,uuid,uuid) TO authenticated;

CREATE FUNCTION public.schoolnet_bulletin_draft_current(p_school_id uuid,p_period_id uuid,p_class_id uuid,p_student_id uuid,p_subject_id uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g4_draft_current(p_school_id,p_period_id,p_class_id,p_student_id,p_subject_id);
$f$;
CREATE FUNCTION public.schoolnet_bulletin_save_draft(p_school_id uuid,p_period_id uuid,p_class_id uuid,p_student_id uuid,p_subject_id uuid,p_expected_id uuid,p_body text)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g4_save_draft(p_school_id,p_period_id,p_class_id,p_student_id,p_subject_id,p_expected_id,p_body);
$f$;
CREATE FUNCTION public.schoolnet_bulletin_coordination_roster(p_school_id uuid,p_period_id uuid,p_class_id uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g4_roster(p_school_id,p_period_id,p_class_id);
$f$;
CREATE FUNCTION public.schoolnet_bulletin_coordination_preview(p_school_id uuid,p_period_id uuid,p_class_id uuid,p_student_id uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g4_coordination_preview(p_school_id,p_period_id,p_class_id,p_student_id);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_draft_current(uuid,uuid,uuid,uuid,uuid),
 public.schoolnet_bulletin_save_draft(uuid,uuid,uuid,uuid,uuid,uuid,text),public.schoolnet_bulletin_coordination_roster(uuid,uuid,uuid),
 public.schoolnet_bulletin_coordination_preview(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.schoolnet_bulletin_draft_current(uuid,uuid,uuid,uuid,uuid),
 public.schoolnet_bulletin_save_draft(uuid,uuid,uuid,uuid,uuid,uuid,text),public.schoolnet_bulletin_coordination_roster(uuid,uuid,uuid),
 public.schoolnet_bulletin_coordination_preview(uuid,uuid,uuid,uuid) TO authenticated;
NOTIFY pgrst,'reload schema';
COMMIT;
