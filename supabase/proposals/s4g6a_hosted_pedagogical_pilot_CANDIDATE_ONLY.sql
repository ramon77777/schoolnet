-- SCHOOLNET V8 S4-G.6-A — hosted pilot candidate, additive only.
-- Source: b77eb36c, validated G4B kernel; no disposable scripts executed.
BEGIN;
SET LOCAL lock_timeout='4s';
SET LOCAL statement_timeout='60s';
DO $guard$
BEGIN
 IF to_regclass('schoolnet_private.school_bulletin_v2_cases') IS NOT NULL
 OR to_regclass('schoolnet_private.school_bulletin_v2_pdf_artifacts') IS NOT NULL
 OR to_regclass('schoolnet_private.school_bulletin_v2_publications') IS NOT NULL
 OR to_regprocedure('schoolnet_private.s4g4_coordination_preview(uuid,uuid,uuid,uuid)') IS NULL
 OR NOT EXISTS(SELECT 1 FROM public.schoolnet_schools WHERE id='815e981c-b28a-4007-8f1a-7c5d53b7923e' AND code='SCH-000001' AND name='Collège Test Code Auto' AND status='active')
 OR NOT EXISTS(SELECT 1 FROM public.classes WHERE id='87c9efab-0a3d-4926-b713-cea0e35c0e32' AND school_id='815e981c-b28a-4007-8f1a-7c5d53b7923e' AND school_year_id='9583e1c8-528e-42f8-ac43-197da5a988d0' AND name='6e A' AND learning_context='school')
 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_grading_periods WHERE id='1908827c-7349-442c-9ff8-8ff33835636e' AND school_id='815e981c-b28a-4007-8f1a-7c5d53b7923e' AND school_year_id='9583e1c8-528e-42f8-ac43-197da5a988d0' AND code='T1')
 OR NOT schoolnet_private.s4g4_student_current('815e981c-b28a-4007-8f1a-7c5d53b7923e','87c9efab-0a3d-4926-b713-cea0e35c0e32','9583e1c8-528e-42f8-ac43-197da5a988d0','3610b265-040c-48b8-8a52-15da7d2185be')
 THEN RAISE EXCEPTION 'S4G6A_HOSTED_PREFLIGHT';END IF;
END $guard$;
CREATE TABLE schoolnet_private.school_bulletin_v2_policy_versions (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 school_id uuid NOT NULL REFERENCES public.schoolnet_schools(id),
 school_year_id uuid NOT NULL REFERENCES public.school_years(id),
 class_id uuid NOT NULL REFERENCES public.classes(id),
 period_id uuid NOT NULL REFERENCES schoolnet_private.school_grading_periods(id),
 revision text NOT NULL CHECK(length(revision) BETWEEN 1 AND 100),
 required_fields jsonb NOT NULL DEFAULT '[]'::jsonb
   CHECK(jsonb_typeof(required_fields)='array'),
 status text NOT NULL CHECK(status IN ('draft','approved','withdrawn')),
 approved_at timestamptz,
 UNIQUE(school_id,id),
 UNIQUE(school_id,school_year_id,class_id,period_id,revision),
 CHECK (status<>'approved' OR approved_at IS NOT NULL)
);
CREATE UNIQUE INDEX s4d3k_one_active_policy
 ON schoolnet_private.school_bulletin_v2_policy_versions
 (school_id,school_year_id,class_id,period_id) WHERE status='approved';

CREATE TABLE schoolnet_private.school_bulletin_v2_grants (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 school_id uuid NOT NULL REFERENCES public.schoolnet_schools(id),
 user_id uuid NOT NULL REFERENCES public.profiles(id),
 capability text NOT NULL CHECK (capability IN
  ('submit','decide')),
 valid_from timestamptz NOT NULL,
 valid_until timestamptz NOT NULL,
 mandate_verified boolean NOT NULL DEFAULT false,
 revoked_at timestamptz,
 UNIQUE(school_id,id),
 CHECK(valid_from < valid_until)
);
CREATE INDEX s4d3k_active_grants ON schoolnet_private.school_bulletin_v2_grants
 (school_id,user_id,capability,valid_until);

CREATE TABLE schoolnet_private.school_bulletin_v2_snapshots (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 school_id uuid NOT NULL REFERENCES public.schoolnet_schools(id),
 school_year_id uuid NOT NULL REFERENCES public.school_years(id),
 class_id uuid NOT NULL REFERENCES public.classes(id),
 period_id uuid NOT NULL REFERENCES schoolnet_private.school_grading_periods(id),
 student_id uuid NOT NULL REFERENCES public.profiles(id),
 policy_id uuid NOT NULL,
 source_projection jsonb NOT NULL,
 source_digest text NOT NULL CHECK(source_digest ~ '^[0-9a-f]{64}$'),
 captured_at timestamptz NOT NULL DEFAULT now(),
 UNIQUE(school_id,id),
 FOREIGN KEY(school_id,policy_id)
  REFERENCES schoolnet_private.school_bulletin_v2_policy_versions(school_id,id)
);
CREATE INDEX s4d3k_snapshot_scope ON schoolnet_private.school_bulletin_v2_snapshots
 (school_id,school_year_id,class_id,period_id,student_id);

CREATE TABLE schoolnet_private.school_bulletin_v2_cases (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 school_id uuid NOT NULL REFERENCES public.schoolnet_schools(id),
 school_year_id uuid NOT NULL REFERENCES public.school_years(id),
 class_id uuid NOT NULL REFERENCES public.classes(id),
 period_id uuid NOT NULL REFERENCES schoolnet_private.school_grading_periods(id),
 student_id uuid NOT NULL REFERENCES public.profiles(id),
 snapshot_id uuid NOT NULL,
 state text NOT NULL CHECK(state IN
 ('submitted','correction_requested','refused','approved')),
 requester_id uuid,
 approver_id uuid,
 publication_authorizer_id uuid,
 row_version integer NOT NULL DEFAULT 1 CHECK(row_version>0),
 open_key text NOT NULL CHECK(length(open_key) BETWEEN 8 AND 128),
 created_at timestamptz NOT NULL DEFAULT now(),
 updated_at timestamptz NOT NULL DEFAULT now(),
 UNIQUE(school_id,id),
 UNIQUE(school_id,school_year_id,class_id,period_id,student_id),
 FOREIGN KEY(school_id,snapshot_id)
  REFERENCES schoolnet_private.school_bulletin_v2_snapshots(school_id,id)
);
CREATE INDEX s4d3k_case_scope ON schoolnet_private.school_bulletin_v2_cases
 (school_id,school_year_id,class_id,period_id);

CREATE TABLE schoolnet_private.school_bulletin_v2_events (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 school_id uuid NOT NULL REFERENCES public.schoolnet_schools(id),
 case_id uuid NOT NULL,
 actor_id uuid NOT NULL REFERENCES public.profiles(id),
 action text NOT NULL CHECK(action IN
 ('case_opened','review_submitted','correction_requested','approval_refused',
  'approval_granted','revision_started')),
 from_state text NOT NULL,
 to_state text NOT NULL,
 from_version integer NOT NULL CHECK(from_version>=0),
 to_version integer NOT NULL CHECK(to_version>0),
 idempotency_key text NOT NULL CHECK(length(idempotency_key) BETWEEN 8 AND 128),
 reason text,
 created_at timestamptz NOT NULL DEFAULT now(),
 UNIQUE(case_id,idempotency_key),
 FOREIGN KEY(school_id,case_id)
  REFERENCES schoolnet_private.school_bulletin_v2_cases(school_id,id)
);
CREATE INDEX s4d3k_event_history ON schoolnet_private.school_bulletin_v2_events
 (school_id,case_id,created_at,id);

-- Defense in depth, including non-exposed schema.
ALTER TABLE schoolnet_private.school_bulletin_v2_policy_versions ENABLE ROW LEVEL SECURITY;
ALTER TABLE schoolnet_private.school_bulletin_v2_grants ENABLE ROW LEVEL SECURITY;
ALTER TABLE schoolnet_private.school_bulletin_v2_snapshots ENABLE ROW LEVEL SECURITY;
ALTER TABLE schoolnet_private.school_bulletin_v2_cases ENABLE ROW LEVEL SECURITY;
ALTER TABLE schoolnet_private.school_bulletin_v2_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE
 schoolnet_private.school_bulletin_v2_policy_versions,
 schoolnet_private.school_bulletin_v2_grants,
 schoolnet_private.school_bulletin_v2_snapshots,
 schoolnet_private.school_bulletin_v2_cases,
 schoolnet_private.school_bulletin_v2_events
 FROM PUBLIC, anon, authenticated, service_role;

-- Even the local postgres owner should not casually rewrite audit/snapshots.
CREATE FUNCTION schoolnet_private.s4d3k_immutable() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog
AS $guard$
BEGIN
 RAISE EXCEPTION 'S4D3K_IMMUTABLE_%',TG_TABLE_NAME USING ERRCODE='42501';
END $guard$;
REVOKE ALL ON FUNCTION schoolnet_private.s4d3k_immutable()
 FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER s4d3k_snapshot_no_mutation
 BEFORE UPDATE OR DELETE ON schoolnet_private.school_bulletin_v2_snapshots
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4d3k_immutable();
CREATE TRIGGER s4d3k_events_no_mutation
 BEFORE UPDATE OR DELETE ON schoolnet_private.school_bulletin_v2_events
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4d3k_immutable();
CREATE TRIGGER s4d3k_policy_no_mutation
 BEFORE UPDATE OR DELETE ON schoolnet_private.school_bulletin_v2_policy_versions
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4d3k_immutable();


ALTER TABLE schoolnet_private.school_bulletin_v2_policy_versions ADD CONSTRAINT s4g6a_policy_pilot CHECK (school_id='815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid AND school_year_id='9583e1c8-528e-42f8-ac43-197da5a988d0'::uuid AND class_id='87c9efab-0a3d-4926-b713-cea0e35c0e32'::uuid AND period_id='1908827c-7349-442c-9ff8-8ff33835636e'::uuid AND required_fields='["subject_appreciations","general_appreciation"]'::jsonb);
ALTER TABLE schoolnet_private.school_bulletin_v2_snapshots ADD CONSTRAINT s4g6a_snapshot_pilot CHECK (school_id='815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid AND school_year_id='9583e1c8-528e-42f8-ac43-197da5a988d0'::uuid AND class_id='87c9efab-0a3d-4926-b713-cea0e35c0e32'::uuid AND period_id='1908827c-7349-442c-9ff8-8ff33835636e'::uuid AND student_id='3610b265-040c-48b8-8a52-15da7d2185be'::uuid);
ALTER TABLE schoolnet_private.school_bulletin_v2_cases ADD CONSTRAINT s4g6a_case_pilot CHECK (school_id='815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid AND school_year_id='9583e1c8-528e-42f8-ac43-197da5a988d0'::uuid AND class_id='87c9efab-0a3d-4926-b713-cea0e35c0e32'::uuid AND period_id='1908827c-7349-442c-9ff8-8ff33835636e'::uuid AND student_id='3610b265-040c-48b8-8a52-15da7d2185be'::uuid AND publication_authorizer_id IS NULL);
ALTER TABLE schoolnet_private.school_bulletin_v2_grants ADD CONSTRAINT s4g6a_grant_pilot CHECK (school_id='815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid AND ((capability='submit' AND user_id='d93e36b4-c161-4855-a825-8978ecd7b744'::uuid) OR (capability='decide' AND user_id='616cd60a-5d06-4451-8e85-9fcc583f2774'::uuid)));
ALTER TABLE schoolnet_private.school_bulletin_v2_events ADD CONSTRAINT s4g6a_event_pilot CHECK (school_id='815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid AND actor_id IN ('d93e36b4-c161-4855-a825-8978ecd7b744'::uuid,'616cd60a-5d06-4451-8e85-9fcc583f2774'::uuid));
ALTER TABLE schoolnet_private.school_bulletin_v2_cases ADD COLUMN document_revision integer NOT NULL DEFAULT 1 CHECK(document_revision BETWEEN 1 AND 50);
ALTER TABLE schoolnet_private.school_bulletin_v2_snapshots ADD COLUMN document_revision integer NOT NULL DEFAULT 1 CHECK(document_revision BETWEEN 1 AND 50);
CREATE UNIQUE INDEX s4d5_one_snapshot_per_revision ON schoolnet_private.school_bulletin_v2_snapshots(school_id,school_year_id,class_id,period_id,student_id,document_revision);
CREATE UNIQUE INDEX s4g6a_one_event_per_version ON schoolnet_private.school_bulletin_v2_events(case_id,to_version);
CREATE UNIQUE INDEX s4g6a_one_pilot_capability ON schoolnet_private.school_bulletin_v2_grants(school_id,user_id,capability);
-- Explicit owner-approved, fixed test scope. No legacy prototype endpoints.
CREATE FUNCTION schoolnet_private.s4g6a_scope(p_school uuid,p_period uuid,p_class uuid,p_student uuid)
RETURNS void LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
BEGIN
 IF auth.uid() IS NULL OR p_school IS DISTINCT FROM '815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid OR p_period IS DISTINCT FROM '1908827c-7349-442c-9ff8-8ff33835636e'::uuid
 OR p_class IS DISTINCT FROM '87c9efab-0a3d-4926-b713-cea0e35c0e32'::uuid OR p_student IS DISTINCT FROM '3610b265-040c-48b8-8a52-15da7d2185be'::uuid
 OR auth.uid() NOT IN ('d93e36b4-c161-4855-a825-8978ecd7b744'::uuid,'616cd60a-5d06-4451-8e85-9fcc583f2774'::uuid)
 OR NOT EXISTS(SELECT 1 FROM public.schoolnet_schools s JOIN public.classes c ON c.school_id=s.id
 JOIN schoolnet_private.school_grading_periods p ON p.school_id=s.id AND p.school_year_id=c.school_year_id
 WHERE s.id=p_school AND s.code='SCH-000001' AND s.name='Collège Test Code Auto' AND s.status='active'
 AND c.id=p_class AND c.name='6e A' AND c.school_year_id='9583e1c8-528e-42f8-ac43-197da5a988d0'::uuid AND c.learning_context='school'
 AND p.id=p_period AND p.code='T1')
 OR NOT schoolnet_private.s4g4_student_current(p_school,p_class,'9583e1c8-528e-42f8-ac43-197da5a988d0'::uuid,p_student)
 THEN RAISE EXCEPTION 'S4G6A_PILOT_ONLY' USING ERRCODE='42501';END IF;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g6a_scope(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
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

REVOKE ALL ON FUNCTION schoolnet_private.s4g4b_evidence_digest(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- One stable statement snapshot for the projection, contributions and evidence.
-- Permission flags are deliberately excluded from the immutable source.
CREATE FUNCTION schoolnet_private.s4g4b_live_source(p_school uuid,p_period uuid,p_class uuid,p_student uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE yr uuid; mandate uuid; dossier jsonb;
BEGIN
 PERFORM schoolnet_private.s4g6a_scope(p_school,p_period,p_class,p_student);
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
REVOKE ALL ON FUNCTION schoolnet_private.s4g4b_live_source(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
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
 PERFORM schoolnet_private.s4g6a_scope(p_school,p_period,p_class,p_student);
 -- Same class lock as designation; recheck the active mandate.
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
 IF NOT schoolnet_private.s4g4b_has_grant(p_school,actor,'submit')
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
REVOKE ALL ON FUNCTION schoolnet_private.s4g4b_principal_submit(uuid,uuid,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4g4b_principal_submit(uuid,uuid,uuid,uuid,text) TO authenticated;
CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_principal_submit(p_school_id uuid,p_period_id uuid,p_class_id uuid,p_student_id uuid,p_idempotency_key text)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $fn$
 SELECT schoolnet_private.s4g4b_principal_submit(p_school_id,p_period_id,p_class_id,p_student_id,p_idempotency_key);
$fn$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_v2_pilot_principal_submit(uuid,uuid,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.schoolnet_bulletin_v2_pilot_principal_submit(uuid,uuid,uuid,uuid,text) TO authenticated;
-- Policy/snapshot integrity is checked in both the new decision and resubmit path.
CREATE FUNCTION schoolnet_private.s4g4b_current_snapshot(c schoolnet_private.school_bulletin_v2_cases)
RETURNS schoolnet_private.school_bulletin_v2_snapshots
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE s schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'S4G4B2_DENIED' USING ERRCODE='42501'; END IF;
 PERFORM schoolnet_private.s4g6a_scope(c.school_id,c.period_id,c.class_id,c.student_id);
 PERFORM schoolnet_private.s4g4_read_scope(c.school_id,c.period_id,c.class_id);
 SELECT x.* INTO s FROM schoolnet_private.school_bulletin_v2_snapshots x
 JOIN schoolnet_private.school_bulletin_v2_policy_versions p ON p.id=x.policy_id AND p.school_id=x.school_id
 WHERE x.id=c.snapshot_id AND x.school_id=c.school_id AND x.school_year_id=c.school_year_id AND x.class_id=c.class_id
 AND x.period_id=c.period_id AND x.student_id=c.student_id AND x.document_revision=c.document_revision
 AND p.school_year_id=c.school_year_id AND p.class_id=c.class_id AND p.period_id=c.period_id AND p.status='approved'
 AND p.required_fields='["subject_appreciations","general_appreciation"]'::jsonb
 AND x.source_projection->>'projection'='schoolnet_v2_pedagogical_draft_v1'
 AND x.source_digest=encode(sha256(convert_to(x.source_projection::text,'UTF8')),'hex');
 IF NOT FOUND THEN RAISE EXCEPTION 'S4G4B2_POLICY_OR_SNAPSHOT_INVALID' USING ERRCODE='42501'; END IF;
 RETURN s;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g4b_current_snapshot(schoolnet_private.school_bulletin_v2_cases) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.s4g4b_has_grant(p_school uuid,p_actor uuid,p_cap text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $f$
 SELECT auth.uid() IS NOT NULL AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_grants g
 WHERE g.school_id=p_school AND g.user_id=p_actor AND g.capability=p_cap
 AND g.mandate_verified AND g.revoked_at IS NULL AND g.valid_from<=now() AND g.valid_until>now()
 AND EXISTS(SELECT 1 FROM public.schoolnet_school_memberships m JOIN public.profiles p ON p.id=m.user_id
 WHERE m.school_id=p_school AND m.user_id=p_actor AND m.status='active' AND m.revoked_at IS NULL
 AND ((p_cap='decide' AND m.id='09b47a6f-388b-4392-9f1c-6951f59a5f90'::uuid AND m.assigned_at='2026-11-10T13:09:34.471885+00:00'::timestamptz AND m.member_role='school_admin' AND p.role::text='school_admin')
 OR (p_cap='submit' AND m.id='f1e17723-8b9f-464a-8a62-7d16fb7e948c'::uuid AND m.assigned_at='2026-11-20T08:29:51.891837+00:00'::timestamptz AND m.member_role='teacher' AND p.role::text='teacher'))));
$f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g4b_has_grant(uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.s4g4b_decide(p_case uuid,p_action text,p_version integer,p_key text,p_reason text)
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
END $f$;

CREATE FUNCTION schoolnet_private.s4g4b_resubmit(p_case uuid,p_version integer,p_key text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; s schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE;
 actor uuid:=auth.uid(); prior schoolnet_private.school_bulletin_v2_events%ROWTYPE; live jsonb; digest text;
 new_snapshot uuid; k text; event_time timestamptz;
BEGIN
 IF actor IS NULL OR public.get_my_role()::text IS DISTINCT FROM 'teacher' OR p_version IS NULL OR p_version<1
 OR p_key IS NULL OR char_length(p_key) NOT BETWEEN 8 AND 100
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
 k:='pedagogical-resubmit:'||p_key;
 SELECT * INTO prior FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND idempotency_key=k;
 IF FOUND THEN
  IF prior.actor_id<>actor OR prior.action<>'review_submitted' OR prior.from_version<>p_version+1
  OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_class_principal_mandates d
   WHERE d.id::text=s.source_projection->>'principalMandateId' AND d.teacher_id=actor AND schoolnet_private.s4g1_principal_effective(d.id))
  THEN RAISE EXCEPTION 'S4G4B2_IDEMPOTENCY_CONFLICT' USING ERRCODE='42501'; END IF;
  RETURN jsonb_build_object('caseId',c.id,'state',prior.to_state,'version',prior.to_version,'replayed',true);
 END IF;
 IF c.row_version<>p_version THEN RAISE EXCEPTION 'S4G4B2_STALE_VERSION' USING ERRCODE='PT409'; END IF;
 IF c.state NOT IN ('correction_requested','refused') OR c.document_revision>=50
 THEN RAISE EXCEPTION 'S4G4B2_INVALID_STATE' USING ERRCODE='42501'; END IF;
 live:=schoolnet_private.s4g4b_live_source(c.school_id,c.period_id,c.class_id,c.student_id);
 digest:=encode(sha256(convert_to(live::text,'UTF8')),'hex');
 IF digest=s.source_digest THEN RAISE EXCEPTION 'S4G4B2_NO_NEW_SOURCE' USING ERRCODE='PT422'; END IF;
 INSERT INTO schoolnet_private.school_bulletin_v2_snapshots(school_id,school_year_id,class_id,period_id,student_id,policy_id,source_projection,source_digest,document_revision)
 VALUES(c.school_id,c.school_year_id,c.class_id,c.period_id,c.student_id,s.policy_id,live,digest,c.document_revision+1) RETURNING id INTO new_snapshot;
 UPDATE schoolnet_private.school_bulletin_v2_cases SET snapshot_id=new_snapshot,document_revision=document_revision+1,
 state='submitted',row_version=row_version+2,requester_id=actor,approver_id=NULL,publication_authorizer_id=NULL,updated_at=clock_timestamp() WHERE id=c.id;
 event_time:=GREATEST(clock_timestamp(),(SELECT max(e.created_at)+interval '1 microsecond' FROM schoolnet_private.school_bulletin_v2_events e WHERE e.case_id=c.id));
 INSERT INTO schoolnet_private.school_bulletin_v2_events(school_id,case_id,actor_id,action,from_state,to_state,from_version,to_version,idempotency_key,created_at)
 VALUES(c.school_id,c.id,actor,'revision_started',c.state,'draft',c.row_version,c.row_version+1,'pedagogical-revision:'||p_key,event_time),
 (c.school_id,c.id,actor,'review_submitted','draft','submitted',c.row_version+1,c.row_version+2,k,event_time+interval '1 microsecond');
 RETURN jsonb_build_object('caseId',c.id,'state','submitted','version',c.row_version+2,'replayed',false);
END $f$;

-- Read the frozen record, rather than presenting the editable live draft as the submitted version.
CREATE FUNCTION schoolnet_private.s4g4b_case_read(p_school uuid,p_period uuid,p_class uuid,p_student uuid)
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
    'snapshot',s.source_projection-'sourceEvidenceDigest'-'principalMandateId','history',history);
 END IF;
 RETURN jsonb_build_object('schoolId',p_school,'schoolYearId',yr,'classId',p_class,'periodId',p_period,'studentId',p_student,
  'canSubmit',can_submit,'canDecide',can_decide AND (c.requester_id IS DISTINCT FROM actor),'case',result);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g4b_decide(uuid,text,integer,text,text),schoolnet_private.s4g4b_resubmit(uuid,integer,text),
 schoolnet_private.s4g4b_case_read(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4g4b_decide(uuid,text,integer,text,text),schoolnet_private.s4g4b_resubmit(uuid,integer,text),
 schoolnet_private.s4g4b_case_read(uuid,uuid,uuid,uuid) TO authenticated;
CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_pedagogical_decide(p_case_id uuid,p_action text,p_expected_version integer,p_idempotency_key text,p_reason text)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g4b_decide(p_case_id,p_action,p_expected_version,p_idempotency_key,p_reason);
$f$;
CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_principal_resubmit(p_case_id uuid,p_expected_version integer,p_idempotency_key text)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g4b_resubmit(p_case_id,p_expected_version,p_idempotency_key);
$f$;
CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_pedagogical_case(p_school_id uuid,p_period_id uuid,p_class_id uuid,p_student_id uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g4b_case_read(p_school_id,p_period_id,p_class_id,p_student_id);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_v2_pilot_pedagogical_decide(uuid,text,integer,text,text),
 public.schoolnet_bulletin_v2_pilot_principal_resubmit(uuid,integer,text),public.schoolnet_bulletin_v2_pilot_pedagogical_case(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.schoolnet_bulletin_v2_pilot_pedagogical_decide(uuid,text,integer,text,text),
 public.schoolnet_bulletin_v2_pilot_principal_resubmit(uuid,integer,text),public.schoolnet_bulletin_v2_pilot_pedagogical_case(uuid,uuid,uuid,uuid) TO authenticated;
-- Pilot activation is an explicit authenticated school-admin action, not
-- impersonation via SQL and not a relaxation of the existing S3C origin guard.
-- One named teacher, existing assignment snapshot, 30-day grants, no generic
-- appointment authority or publication capability.
CREATE FUNCTION schoolnet_private.s4g6a_activate(p_school uuid,p_period uuid,p_class uuid,p_student uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE actor uuid:=auth.uid(); mem uuid; mem_since timestamptz; snap jsonb; new_id uuid;
BEGIN
 PERFORM schoolnet_private.s4g6a_scope(p_school,p_period,p_class,p_student);
 PERFORM schoolnet_private.c3c3_require_school_admin(p_school);
 IF actor IS DISTINCT FROM '616cd60a-5d06-4451-8e85-9fcc583f2774'::uuid OR current_setting('transaction_isolation')<>'read committed'
 THEN RAISE EXCEPTION 'S4G6A_ACTIVATION_DENIED' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM public.classes WHERE id=p_class FOR UPDATE;
 PERFORM schoolnet_private.s4g6a_scope(p_school,p_period,p_class,p_student);
 PERFORM schoolnet_private.c3c3_require_school_admin(p_school);
 PERFORM 1 FROM public.schoolnet_school_memberships m WHERE m.id='09b47a6f-388b-4392-9f1c-6951f59a5f90'::uuid AND m.user_id=actor
 AND m.school_id=p_school AND m.member_role='school_admin' AND m.status='active' AND m.revoked_at IS NULL
 AND m.assigned_at='2026-11-10T13:09:34.471885+00:00'::timestamptz FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'S4G6A_ADMIN_MEMBERSHIP_CHANGED' USING ERRCODE='42501';END IF;
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_grants)
 OR EXISTS(SELECT 1 FROM schoolnet_private.school_class_principal_mandates WHERE school_id=p_school AND class_id=p_class AND school_year_id='9583e1c8-528e-42f8-ac43-197da5a988d0'::uuid AND revoked_at IS NULL)
 THEN RAISE EXCEPTION 'S4G6A_ALREADY_ACTIVATED_OR_MANDATE_EXISTS' USING ERRCODE='PT409';END IF;
 SELECT m.id,m.assigned_at INTO STRICT mem,mem_since FROM public.schoolnet_school_memberships m JOIN public.profiles p ON p.id=m.user_id
 WHERE m.id='f1e17723-8b9f-464a-8a62-7d16fb7e948c'::uuid AND m.user_id='d93e36b4-c161-4855-a825-8978ecd7b744'::uuid AND p.role::text='teacher' AND m.school_id=p_school AND m.member_role='teacher'
 AND m.status='active' AND m.revoked_at IS NULL AND m.assigned_at='2026-11-20T08:29:51.891837+00:00'::timestamptz FOR SHARE OF m,p;
 PERFORM 1 FROM public.schoolnet_school_teacher_subject_assignments a JOIN public.academic_subjects sub ON sub.id=a.subject_id AND sub.is_active
 WHERE a.school_id=p_school AND a.class_id=p_class AND a.school_year_id='9583e1c8-528e-42f8-ac43-197da5a988d0'::uuid AND a.teacher_id='d93e36b4-c161-4855-a825-8978ecd7b744'::uuid AND a.status='active' AND a.revoked_at IS NULL AND (sub.school_id IS NULL OR sub.school_id=p_school) FOR SHARE OF a,sub;
 SELECT jsonb_object_agg(a.id::text,to_jsonb(a.assigned_at)) INTO snap FROM public.schoolnet_school_teacher_subject_assignments a JOIN public.academic_subjects sub ON sub.id=a.subject_id AND sub.is_active
 WHERE a.school_id=p_school AND a.class_id=p_class AND a.school_year_id='9583e1c8-528e-42f8-ac43-197da5a988d0'::uuid AND a.teacher_id='d93e36b4-c161-4855-a825-8978ecd7b744'::uuid AND a.status='active' AND a.revoked_at IS NULL AND (sub.school_id IS NULL OR sub.school_id=p_school);
 IF snap IS NULL THEN RAISE EXCEPTION 'S4G6A_NO_ASSIGNMENT' USING ERRCODE='42501';END IF;
 INSERT INTO schoolnet_private.school_class_principal_mandates(school_id,class_id,school_year_id,teacher_id,membership_id,membership_assigned_at,assignment_snapshot,granted_by,grant_reason)
 VALUES(p_school,p_class,'9583e1c8-528e-42f8-ac43-197da5a988d0'::uuid,'d93e36b4-c161-4855-a825-8978ecd7b744'::uuid,mem,mem_since,snap,actor,'Activation explicite du pilote fictif S4-G.6-A par le responsable établissement; aucun droit de publication') RETURNING id INTO new_id;
 IF NOT schoolnet_private.s4g1_principal_effective(new_id) THEN RAISE EXCEPTION 'S4G6A_MANDATE_INEFFECTIVE' USING ERRCODE='42501';END IF;
 INSERT INTO schoolnet_private.school_bulletin_v2_grants(school_id,user_id,capability,valid_from,valid_until,mandate_verified)
 VALUES(p_school,'d93e36b4-c161-4855-a825-8978ecd7b744'::uuid,'submit',now(),now()+interval '30 days',true),(p_school,actor,'decide',now(),now()+interval '30 days',true);
 RETURN jsonb_build_object('activated',true,'mandateId',new_id);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g6a_activate(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4g6a_activate(uuid,uuid,uuid,uuid) TO authenticated;
CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_activate(p_school_id uuid,p_period_id uuid,p_class_id uuid,p_student_id uuid)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g6a_activate(p_school_id,p_period_id,p_class_id,p_student_id);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_v2_pilot_activate(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.schoolnet_bulletin_v2_pilot_activate(uuid,uuid,uuid,uuid) TO authenticated;
-- Pilot policy, not national rules or authorization to issue official reports.
INSERT INTO schoolnet_private.school_bulletin_v2_policy_versions(school_id,school_year_id,class_id,period_id,revision,required_fields,status,approved_at)
VALUES('815e981c-b28a-4007-8f1a-7c5d53b7923e','9583e1c8-528e-42f8-ac43-197da5a988d0','87c9efab-0a3d-4926-b713-cea0e35c0e32','1908827c-7349-442c-9ff8-8ff33835636e','pilot-g6a-non-official-v1','["subject_appreciations","general_appreciation"]','approved',now());

NOTIFY pgrst, 'reload schema';
COMMIT;
