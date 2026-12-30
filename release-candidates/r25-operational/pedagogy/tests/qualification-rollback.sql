begin;
-- Temporary sandbox-only structural reproduction, exact canonical columns and constraints.
-- No enrollment functions, public grants, triggers, sequence or real data.
do $$ begin
 if to_regclass('public.student_enrollments') is not null or to_regtype('public.student_enrollment_status') is not null then raise exception 'Registry already exists: stop';end if;
end $$;
create type public.student_enrollment_status as enum ('draft','active','withdrawn','completed','cancelled');
create table public.student_enrollments (
  id uuid primary key default gen_random_uuid(),

  enrollment_number text not null unique,

  student_id uuid not null
    references public.profiles(id)
    on delete cascade,

  school_year_id uuid not null
    references public.school_years(id)
    on delete restrict,

  class_id uuid not null
    references public.classes(id)
    on delete restrict,

  status public.student_enrollment_status
    not null
    default 'active',

  enrolled_on date
    not null
    default current_date,

  admission_type text
    not null
    default 'continuing',

  previous_school text,

  notes text,

  created_at timestamptz
    not null
    default now(),

  updated_at timestamptz
    not null
    default now(),

  created_by uuid
    references public.profiles(id)
    on delete set null,

  updated_by uuid
    references public.profiles(id)
    on delete set null,

  constraint student_enrollments_admission_type_check
    check (
      admission_type in (
        'new',
        'continuing',
        'transfer',
        'reentry'
      )
    ),

  constraint student_enrollments_student_year_key
    unique (
      student_id,
      school_year_id
    )
);



alter table public.student_enrollments enable row level security;
revoke all on public.student_enrollments from public,anon,authenticated,service_role;
comment on table public.student_enrollments is 'S8_TEMPORARY_RECIPE_ONLY';
-- Isolated transaction only: actual period/curriculum definitions, with an intentionally
-- minimal case stub for testing the duplicate guard (not an R25 full-stack fixture).
CREATE TABLE schoolnet_private.school_grading_periods (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 school_id uuid NOT NULL REFERENCES public.schoolnet_schools(id) ON DELETE RESTRICT,
 school_year_id uuid NOT NULL REFERENCES public.school_years(id) ON DELETE RESTRICT,
 code text NOT NULL CHECK (code ~ '^[A-Z0-9][A-Z0-9_-]{0,15}$'),
 name text NOT NULL CHECK (length(btrim(name)) BETWEEN 2 AND 90),
 starts_on date NOT NULL,
 ends_on date NOT NULL,
 is_locked boolean NOT NULL DEFAULT false,
 locked_at timestamptz,
 locked_by uuid REFERENCES public.profiles(id) ON DELETE RESTRICT,
 created_by uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 updated_by uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 created_at timestamptz NOT NULL DEFAULT now(),
 updated_at timestamptz NOT NULL DEFAULT now(),
 CONSTRAINT s4c3a_period_dates CHECK (starts_on<=ends_on),
 CONSTRAINT s4c3a_period_lock CHECK (
   (NOT is_locked AND locked_at IS NULL AND locked_by IS NULL) OR
   (is_locked AND locked_at IS NOT NULL AND locked_by IS NOT NULL)
 ),
 CONSTRAINT s4c3a_period_school_year_code UNIQUE (school_id,school_year_id,code)
);
CREATE TABLE schoolnet_private.school_official_curricula (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 school_id uuid NOT NULL REFERENCES public.schoolnet_schools(id) ON DELETE RESTRICT,
 school_year_id uuid NOT NULL REFERENCES public.school_years(id) ON DELETE RESTRICT,
 class_id uuid NOT NULL REFERENCES public.classes(id) ON DELETE RESTRICT,
 period_id uuid NOT NULL REFERENCES schoolnet_private.school_grading_periods(id) ON DELETE RESTRICT,
 status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft','approved')),
 approved_at timestamptz,
 approved_by uuid REFERENCES public.profiles(id) ON DELETE RESTRICT,
 created_at timestamptz NOT NULL DEFAULT now(),
 updated_at timestamptz NOT NULL DEFAULT now(),
 CONSTRAINT c3c3_approval_consistent CHECK (
   (status='draft' AND approved_at IS NULL AND approved_by IS NULL)
   OR (status='approved' AND approved_at IS NOT NULL AND approved_by IS NOT NULL)
 ),
 CONSTRAINT c3c3_unique_class_period UNIQUE (period_id,class_id)
);
CREATE INDEX c3c3_curricula_school_year
 ON schoolnet_private.school_official_curricula(school_id,school_year_id,class_id);

CREATE TABLE schoolnet_private.school_official_curriculum_subjects (
 curriculum_id uuid NOT NULL REFERENCES schoolnet_private.school_official_curricula(id) ON DELETE RESTRICT,
 subject_id uuid NOT NULL REFERENCES public.academic_subjects(id) ON DELETE RESTRICT,
 added_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY (curriculum_id,subject_id)
);
CREATE TABLE schoolnet_private.school_bulletin_v2_cases (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 school_id uuid NOT NULL,school_year_id uuid NOT NULL,class_id uuid NOT NULL,
 period_id uuid NOT NULL,student_id uuid NOT NULL,r25_scope_id uuid,
 UNIQUE(school_id,school_year_id,class_id,period_id,student_id)
);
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

-- Sandbox-only recipe: 8 ephemeral passwords. Temporary synthetic registry, classes and subjects.
do $qa$
declare
 u uuid[]:=array(select ('8a020000-0000-4000-8000-'||lpad(g::text,12,'0'))::uuid from generate_series(1,8)g);
 sch uuid[]:=array['8a020002-0000-4000-8000-000000000001','8a020002-0000-4000-8000-000000000002']::uuid[];
 roles text[]:=array['school_admin','teacher','teacher','parent','admin','student','student','student'];pw text[]:=array(select encode(extensions.gen_random_bytes(32),'hex') from generate_series(1,8));i int;
 y public.school_years%rowtype; lev bigint;
 cl uuid[]:=array['8a020003-0000-4000-8000-000000000001','8a020003-0000-4000-8000-000000000002']::uuid[];
 e uuid[]:=array(select ('8a020004-0000-4000-8000-'||lpad(g::text,12,'0'))::uuid from generate_series(1,3)g);
begin
 select * into strict y from public.school_years where is_current;select id into strict lev from public.levels order by id limit 1;
 if exists(select 1 from auth.users where id=any(u) or email like 's8-qa-%@example.invalid') or exists(select 1 from public.schoolnet_schools where id=any(sch) or code in('S8-UI-A','S8-UI-B')) then raise exception 'Fixture scope collision';end if;
 for i in 1..8 loop
  insert into auth.users(id,instance_id,email,email_confirmed_at,role,aud,created_at,updated_at,encrypted_password,confirmation_token,recovery_token,email_change_token_new,email_change,raw_app_meta_data,raw_user_meta_data,is_super_admin)
  values(u[i],'00000000-0000-0000-0000-000000000000','s8-qa-'||i||'@example.invalid',now(),'authenticated','authenticated',now(),now(),extensions.crypt(pw[i],extensions.gen_salt('bf')),'','','','', '{"provider":"email","providers":["email"]}',jsonb_build_object('full_name','S8 UI TEST '||i),false);
  insert into public.profiles(id,role,full_name) values(u[i],roles[i]::public.user_role,'S8 UI TEST '||i) on conflict(id) do update set role=excluded.role,full_name=excluded.full_name;
 end loop;
 insert into public.schoolnet_schools(id,code,name,status,created_by) values(sch[1],'S8-UI-A','S8 RECETTE A','active',u[5]),(sch[2],'S8-UI-B','S8 RECETTE B','active',u[5]);
 insert into public.schoolnet_school_memberships(school_id,user_id,member_role,assigned_by) values(sch[1],u[1],'school_admin',u[5]),(sch[1],u[2],'teacher',u[5]),(sch[1],u[3],'teacher',u[5]),(sch[1],u[6],'student',u[5]),(sch[1],u[7],'student',u[5]),(sch[2],u[8],'student',u[5]);
 insert into public.classes(id,level_id,name,school_year,school_year_id,learning_context,school_id) values(cl[1],lev,'S8 TEST A',y.name,y.id,'school',sch[1]),(cl[2],lev,'S8 TEST B',y.name,y.id,'school',sch[2]);
 insert into public.schoolnet_school_student_class_assignments(school_id,class_id,school_year_id,student_id,assigned_by) values(sch[1],cl[1],y.id,u[6],u[5]),(sch[1],cl[1],y.id,u[7],u[5]),(sch[2],cl[2],y.id,u[8],u[5]);
 if obj_description('public.student_enrollments'::regclass,'pg_class') is distinct from 'S8_TEMPORARY_RECIPE_ONLY' then raise exception 'Unexpected registry';end if;
 insert into public.student_enrollments(id,enrollment_number,student_id,school_year_id,class_id,status,enrolled_on) values(e[1],'S8-TEST-001',u[6],y.id,cl[1],'active',y.starts_on),(e[2],'S8-TEST-002',u[7],y.id,cl[1],'active',y.starts_on),(e[3],'S8-TEST-003',u[8],y.id,cl[2],'active',y.starts_on);
 insert into public.parent_links(parent_id,student_id,relation_type) values(u[4],u[6],'parent');

end $qa$;


-- Temporary minimal grade inputs (test fixture, not production schema).
CREATE TABLE public.assessments(id uuid PRIMARY KEY, course_id uuid NOT NULL REFERENCES public.courses(id),
 created_by uuid NOT NULL REFERENCES public.profiles(id), status text NOT NULL, max_score numeric);
CREATE TABLE public.assessment_submissions(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 assessment_id uuid NOT NULL REFERENCES public.assessments(id), student_id uuid NOT NULL REFERENCES public.profiles(id),
 status text NOT NULL, score numeric, published_at timestamptz, UNIQUE(assessment_id,student_id));
ALTER TABLE public.assessments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.assessment_submissions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.assessments,public.assessment_submissions FROM PUBLIC,anon,authenticated,service_role;
CREATE TABLE schoolnet_private.school_assessment_links (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 assessment_id uuid NOT NULL UNIQUE REFERENCES public.assessments(id) ON DELETE CASCADE,
 school_course_link_id uuid NOT NULL
   REFERENCES schoolnet_private.school_course_links(id) ON DELETE RESTRICT,
 status text NOT NULL DEFAULT 'active' CHECK (status IN ('active','revoked')),
 linked_at timestamptz NOT NULL DEFAULT now(),
 linked_by uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 revoked_at timestamptz,
 revoked_by uuid REFERENCES public.profiles(id) ON DELETE RESTRICT,
 CONSTRAINT schoolnet_s4b3a_revoke_consistency CHECK (
   (status='active' AND revoked_at IS NULL AND revoked_by IS NULL)
   OR
   (status='revoked' AND revoked_at IS NOT NULL AND revoked_by IS NOT NULL)
 )
);
CREATE INDEX schoolnet_s4b3a_course_link_idx
 ON schoolnet_private.school_assessment_links(school_course_link_id,status);
ALTER TABLE schoolnet_private.school_assessment_links ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE schoolnet_private.school_assessment_links
 FROM PUBLIC,anon,authenticated;
-- Aucune policy = pas de lecture/ecriture directe par un client.

CREATE TABLE schoolnet_private.school_period_subject_coefficients (
 period_id uuid NOT NULL REFERENCES schoolnet_private.school_grading_periods(id) ON DELETE RESTRICT,
 class_id uuid NOT NULL REFERENCES public.classes(id) ON DELETE RESTRICT,
 subject_id uuid NOT NULL REFERENCES public.academic_subjects(id) ON DELETE RESTRICT,
 coefficient numeric(6,2) NOT NULL CHECK (coefficient>=0.25 AND coefficient<=20),
 updated_by uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 updated_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(period_id,class_id,subject_id)
);
CREATE TABLE schoolnet_private.school_official_assessment_coefficients (
 assessment_id uuid PRIMARY KEY REFERENCES public.assessments(id) ON DELETE RESTRICT,
 period_id uuid NOT NULL REFERENCES schoolnet_private.school_grading_periods(id) ON DELETE RESTRICT,
 coefficient numeric(6,2) NOT NULL CHECK(coefficient>=0.25 AND coefficient<=20),
 include_in_average boolean NOT NULL DEFAULT false,
 updated_by uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX s4c3a_assessment_period ON schoolnet_private.school_official_assessment_coefficients(period_id);

ALTER TABLE schoolnet_private.school_grading_periods ENABLE ROW LEVEL SECURITY;
ALTER TABLE schoolnet_private.school_period_subject_coefficients ENABLE ROW LEVEL SECURITY;
ALTER TABLE schoolnet_private.school_official_assessment_coefficients ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON schoolnet_private.school_grading_periods FROM PUBLIC,anon,authenticated;
REVOKE ALL ON schoolnet_private.school_period_subject_coefficients FROM PUBLIC,anon,authenticated;
REVOKE ALL ON schoolnet_private.school_official_assessment_coefficients FROM PUBLIC,anon,authenticated;
-- Intentional: no client RLS policies. Security-definer RPCs check JWT role and local affiliation.

CREATE TABLE schoolnet_private.school_class_principal_mandates (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 school_id uuid NOT NULL REFERENCES public.schoolnet_schools(id) ON DELETE RESTRICT,
 class_id uuid NOT NULL REFERENCES public.classes(id) ON DELETE RESTRICT,
 school_year_id uuid NOT NULL REFERENCES public.school_years(id) ON DELETE RESTRICT,
 teacher_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 membership_id uuid NOT NULL REFERENCES public.schoolnet_school_memberships(id) ON DELETE RESTRICT,
 membership_assigned_at timestamptz NOT NULL,
 assignment_snapshot jsonb NOT NULL CHECK (jsonb_typeof(assignment_snapshot)='object' AND assignment_snapshot<>'{}'::jsonb),
 granted_by uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 granted_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 grant_reason text NOT NULL CHECK (char_length(btrim(grant_reason)) BETWEEN 3 AND 500),
 revoked_at timestamptz,
 revoked_by uuid REFERENCES public.profiles(id) ON DELETE RESTRICT,
 revoke_reason text,
 CHECK ((revoked_at IS NULL AND revoked_by IS NULL AND revoke_reason IS NULL)
  OR (revoked_at IS NOT NULL AND revoked_by IS NOT NULL AND revoke_reason IS NOT NULL
      AND char_length(btrim(revoke_reason)) BETWEEN 3 AND 500))
);
CREATE UNIQUE INDEX school_class_principal_one_current
 ON schoolnet_private.school_class_principal_mandates(school_id,class_id,school_year_id) WHERE revoked_at IS NULL;
CREATE INDEX school_class_principal_teacher
 ON schoolnet_private.school_class_principal_mandates(teacher_id,school_id,school_year_id);
ALTER TABLE schoolnet_private.school_class_principal_mandates ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON schoolnet_private.school_class_principal_mandates FROM PUBLIC,anon,authenticated;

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


CREATE OR REPLACE FUNCTION public.get_my_role()
 RETURNS user_role
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select p.role
  from public.profiles p
  where p.id = auth.uid()
$function$
;

CREATE OR REPLACE FUNCTION schoolnet_private.c3c3_require_school_admin(p_school_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
BEGIN
 IF auth.uid() IS NULL OR p_school_id IS NULL
  OR public.get_my_role()::text IS DISTINCT FROM 'school_admin'
  OR NOT EXISTS (
   SELECT 1 FROM public.schoolnet_school_memberships m
   JOIN public.schoolnet_schools s ON s.id=m.school_id AND s.status='active'
   JOIN public.profiles p ON p.id=m.user_id AND p.role::text='school_admin'
   WHERE m.school_id=p_school_id AND m.user_id=auth.uid()
     AND m.member_role='school_admin' AND m.status='active'
     AND m.revoked_at IS NULL
  )
 THEN RAISE EXCEPTION 'S4C3C3_ACCESS_DENIED' USING ERRCODE='42501'; END IF;
END $function$
;

CREATE OR REPLACE FUNCTION schoolnet_private.compute_official_general_average_preview(p_expected jsonb, p_assessments jsonb, p_catalog_approved boolean, p_enrollment_state text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'pg_catalog'
AS $function$
DECLARE
 v_subject jsonb; v_assessment jsonb;
 v_subject_id text; v_assessment_id text;
 v_subject_ids text[]:=ARRAY[]::text[];
 v_assessment_ids text[]:=ARRAY[]::text[];
 v_coef numeric; v_ecoef numeric; v_score numeric; v_max numeric;
 v_weighted numeric; v_weights numeric; v_subject_exact numeric;
 v_general_weighted numeric:=0; v_general_weights numeric:=0;
 v_included int; v_published int;
 v_subject_state text; v_state text;
 v_all_subjects jsonb:='[]'::jsonb;
 v_ready int:=0; v_not_configured boolean:=false;
 v_incomplete boolean:=false;
BEGIN
 IF jsonb_typeof(p_expected) IS DISTINCT FROM 'array'
   OR jsonb_typeof(p_assessments) IS DISTINCT FROM 'array'
   OR p_catalog_approved IS NULL
   OR p_enrollment_state NOT IN ('active','transfer_review')
   OR p_enrollment_state IS NULL
 THEN RAISE EXCEPTION 'C3C3_INVALID_CONTRACT' USING ERRCODE='22023'; END IF;
 IF jsonb_array_length(p_expected)>60 OR jsonb_array_length(p_assessments)>500
 THEN RAISE EXCEPTION 'C3C3_TOO_MANY_ITEMS' USING ERRCODE='54000'; END IF;

 -- Validate the entire caller-verified catalogue before the computation.
 FOR v_subject IN SELECT value FROM jsonb_array_elements(p_expected)
 LOOP
   IF jsonb_typeof(v_subject) IS DISTINCT FROM 'object'
     OR jsonb_typeof(v_subject->'subjectId') IS DISTINCT FROM 'string'
   THEN RAISE EXCEPTION 'C3C3_INVALID_SUBJECT' USING ERRCODE='22023'; END IF;
   v_subject_id:=nullif(btrim(v_subject->>'subjectId'),'');
   IF v_subject_id IS NULL OR length(v_subject_id)>100
     OR v_subject_id=ANY(v_subject_ids)
   THEN RAISE EXCEPTION 'C3C3_INVALID_OR_DUPLICATE_SUBJECT' USING ERRCODE='22023'; END IF;
   IF v_subject->>'participation' NOT IN ('required','exemption_pending')
      OR v_subject->>'participation' IS NULL
   THEN RAISE EXCEPTION 'C3C3_INVALID_PARTICIPATION' USING ERRCODE='22023'; END IF;
   IF v_subject ? 'coefficient' AND jsonb_typeof(v_subject->'coefficient')
       NOT IN ('number','null')
   THEN RAISE EXCEPTION 'C3C3_INVALID_SUBJECT_COEFFICIENT' USING ERRCODE='22023'; END IF;
   IF jsonb_typeof(v_subject->'coefficient')='number'
      AND (v_subject->>'coefficient')::numeric NOT BETWEEN 0.25 AND 20
   THEN RAISE EXCEPTION 'C3C3_INVALID_SUBJECT_COEFFICIENT' USING ERRCODE='22023'; END IF;
   v_subject_ids:=array_append(v_subject_ids,v_subject_id);
 END LOOP;

 -- Validate the full assessment set; duplicates, unexpected subjects and
 -- out-of-range scores must not become invisible through aggregation.
 FOR v_assessment IN SELECT value FROM jsonb_array_elements(p_assessments)
 LOOP
   IF jsonb_typeof(v_assessment) IS DISTINCT FROM 'object'
    OR jsonb_typeof(v_assessment->'assessmentId') IS DISTINCT FROM 'string'
    OR jsonb_typeof(v_assessment->'subjectId') IS DISTINCT FROM 'string'
    OR jsonb_typeof(v_assessment->'includeInAverage') IS DISTINCT FROM 'boolean'
    OR jsonb_typeof(v_assessment->'coefficient') IS DISTINCT FROM 'number'
    OR jsonb_typeof(v_assessment->'status') IS DISTINCT FROM 'string'
    OR jsonb_typeof(v_assessment->'score') NOT IN ('number','null')
    OR jsonb_typeof(v_assessment->'maxScore') NOT IN ('number','null')
   THEN RAISE EXCEPTION 'C3C3_INVALID_ASSESSMENT' USING ERRCODE='22023'; END IF;
   v_assessment_id:=nullif(btrim(v_assessment->>'assessmentId'),'');
   IF v_assessment_id IS NULL OR length(v_assessment_id)>100
    OR v_assessment_id=ANY(v_assessment_ids)
   THEN RAISE EXCEPTION 'C3C3_DUPLICATE_OR_EMPTY_ASSESSMENT' USING ERRCODE='22023'; END IF;
   IF NOT (v_assessment->>'subjectId'=ANY(v_subject_ids))
   THEN RAISE EXCEPTION 'C3C3_UNEXPECTED_SUBJECT' USING ERRCODE='22023'; END IF;
   v_ecoef:=(v_assessment->>'coefficient')::numeric;
   IF v_ecoef NOT BETWEEN 0.25 AND 20
   THEN RAISE EXCEPTION 'C3C3_INVALID_EVAL_COEFFICIENT' USING ERRCODE='22023'; END IF;
   IF jsonb_typeof(v_assessment->'score')='number'
     AND jsonb_typeof(v_assessment->'maxScore')='number'
   THEN
     v_score:=(v_assessment->>'score')::numeric;
     v_max:=(v_assessment->>'maxScore')::numeric;
     IF v_max<=0 OR v_score<0 OR v_score>v_max
     THEN RAISE EXCEPTION 'C3C3_INVALID_SCORE' USING ERRCODE='22023'; END IF;
   END IF;
   v_assessment_ids:=array_append(v_assessment_ids,v_assessment_id);
 END LOOP;

 FOR v_subject IN SELECT value FROM jsonb_array_elements(p_expected)
 LOOP
   v_subject_id:=v_subject->>'subjectId';
   v_coef:=NULL;
   IF jsonb_typeof(v_subject->'coefficient')='number'
   THEN v_coef:=(v_subject->>'coefficient')::numeric; END IF;
   v_included:=0; v_published:=0; v_weighted:=0; v_weights:=0;
   FOR v_assessment IN SELECT value FROM jsonb_array_elements(p_assessments)
   LOOP
     IF v_assessment->>'subjectId' <> v_subject_id
       OR (v_assessment->>'includeInAverage')::boolean IS DISTINCT FROM true
     THEN CONTINUE; END IF;
     v_included:=v_included+1;
     IF v_assessment->>'status'='published'
       AND jsonb_typeof(v_assessment->'score')='number'
       AND jsonb_typeof(v_assessment->'maxScore')='number'
       AND jsonb_typeof(v_assessment->'publishedAt')='string'
       AND nullif(btrim(v_assessment->>'publishedAt'),'') IS NOT NULL
     THEN
       v_score:=(v_assessment->>'score')::numeric;
       v_max:=(v_assessment->>'maxScore')::numeric;
       v_ecoef:=(v_assessment->>'coefficient')::numeric;
       IF v_max<=0 OR v_score<0 OR v_score>v_max
       THEN RAISE EXCEPTION 'C3C3_INVALID_SCORE' USING ERRCODE='22023'; END IF;
       v_published:=v_published+1;
       v_weighted:=v_weighted + (v_score*20/v_max)*v_ecoef;
       v_weights:=v_weights+v_ecoef;
     END IF;
   END LOOP;
   v_subject_exact:=NULL;
   IF v_coef IS NULL OR v_included=0
   THEN v_subject_state:='not_configured';v_not_configured:=true;
   ELSIF v_subject->>'participation'='exemption_pending'
     OR v_published<>v_included OR v_weights<=0
   THEN v_subject_state:='incomplete';v_incomplete:=true;
   ELSE
     v_subject_state:='ready';v_ready:=v_ready+1;
     v_subject_exact:=v_weighted/v_weights;
     v_general_weighted:=v_general_weighted + v_subject_exact*v_coef;
     v_general_weights:=v_general_weights+v_coef;
   END IF;
   v_all_subjects:=v_all_subjects||jsonb_build_array(jsonb_build_object(
     'subjectId',v_subject_id,
     'coefficient',v_coef,
     'state',v_subject_state,
     'averageOn20',CASE WHEN p_catalog_approved AND p_enrollment_state='active'
                              AND v_subject_state='ready'
                       THEN round(v_subject_exact,2) ELSE NULL END,
     'includedAssessments',v_included,
     'publishedAssessments',v_published,
     'missingAssessments',v_included-v_published
   ));
 END LOOP;

 IF NOT p_catalog_approved OR jsonb_array_length(p_expected)=0 OR v_not_configured
 THEN v_state:='not_configured';
 ELSIF p_enrollment_state<>'active' OR v_incomplete
 THEN v_state:='incomplete';
 ELSE v_state:='ready'; END IF;

 RETURN jsonb_build_object(
   'previewOnly',true,
   'state',v_state,
   'averageOn20',CASE WHEN v_state='ready' AND v_general_weights>0
                       THEN round(v_general_weighted/v_general_weights,2)
                       ELSE NULL END,
   'expectedSubjects',jsonb_array_length(p_expected),
   'readySubjects',v_ready,
   'subjects',v_all_subjects
 );
END $function$
;

CREATE OR REPLACE FUNCTION schoolnet_private.s4g1_principal_effective(p_mandate uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
 SELECT EXISTS(
  SELECT 1 FROM schoolnet_private.school_class_principal_mandates d
  JOIN public.classes c ON c.id=d.class_id AND c.school_id=d.school_id
   AND c.school_year_id=d.school_year_id AND c.learning_context='school'
  JOIN public.schoolnet_schools s ON s.id=d.school_id AND s.status='active'
  JOIN public.schoolnet_school_memberships m ON m.id=d.membership_id AND m.school_id=d.school_id
   AND m.user_id=d.teacher_id AND m.member_role='teacher' AND m.status='active'
   AND m.revoked_at IS NULL AND m.assigned_at=d.membership_assigned_at
  JOIN public.profiles p ON p.id=d.teacher_id AND p.role::text='teacher'
  WHERE d.id=p_mandate AND d.revoked_at IS NULL AND EXISTS(
    SELECT 1 FROM public.schoolnet_school_teacher_subject_assignments a
    JOIN public.academic_subjects sub ON sub.id=a.subject_id AND sub.is_active
    WHERE a.school_id=d.school_id AND a.class_id=d.class_id AND a.school_year_id=d.school_year_id
     AND a.teacher_id=d.teacher_id AND a.status='active' AND a.revoked_at IS NULL
     AND (sub.school_id IS NULL OR sub.school_id=d.school_id)
     AND (d.assignment_snapshot->>a.id::text)::timestamptz=a.assigned_at));
$function$
;

CREATE OR REPLACE FUNCTION schoolnet_private.s4g1_is_class_principal(p_school uuid, p_class uuid, p_year uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
 SELECT auth.uid() IS NOT NULL AND EXISTS(
  SELECT 1 FROM schoolnet_private.school_class_principal_mandates d
  WHERE d.school_id=p_school AND d.class_id=p_class AND d.school_year_id=p_year
   AND d.teacher_id=auth.uid() AND schoolnet_private.s4g1_principal_effective(d.id));
$function$
;

CREATE OR REPLACE FUNCTION schoolnet_private.s4g4_student_current(p_school uuid, p_class uuid, p_year uuid, p_student uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO 'pg_catalog'
AS $function$
 SELECT EXISTS(SELECT 1 FROM public.schoolnet_school_student_class_assignments a
 JOIN public.schoolnet_school_memberships m ON m.school_id=a.school_id AND m.user_id=a.student_id
  AND m.member_role='student' AND m.status='active' AND m.revoked_at IS NULL
 JOIN public.profiles p ON p.id=a.student_id AND p.role::text='student'
 WHERE a.school_id=p_school AND a.class_id=p_class AND a.school_year_id=p_year AND a.student_id=p_student
  AND a.status='active' AND a.revoked_at IS NULL)
 AND (SELECT count(*) FROM public.schoolnet_school_student_class_assignments a WHERE a.student_id=p_student
  AND a.school_year_id=p_year AND a.status='active' AND a.revoked_at IS NULL)=1;
$function$
;

CREATE OR REPLACE FUNCTION schoolnet_private.s4g4_draft_authority(p_school uuid, p_period uuid, p_class uuid, p_student uuid, p_subject uuid)
 RETURNS TABLE(yr uuid, assignment_id uuid, mandate_id uuid, stamp text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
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
END $function$
;

CREATE OR REPLACE FUNCTION schoolnet_private.s4g4_read_scope(p_school uuid, p_period uuid, p_class uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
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
END $function$
;

CREATE OR REPLACE FUNCTION schoolnet_private.s4g4_student_projection(p_school_id uuid, p_period_id uuid, p_class_id uuid, p_student_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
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
END $function$
;

CREATE OR REPLACE FUNCTION schoolnet_private.s4g6b25_session(p_lock boolean)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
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
END $function$
;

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
 kind text NOT NULL CHECK(kind IN ('visa','submitted','returned','approved')),
 subject_id uuid REFERENCES public.academic_subjects(id) ON DELETE RESTRICT,
 source_digest text NOT NULL CHECK(source_digest ~ '^[0-9a-f]{64}$'),
 authority_id uuid NOT NULL,
 related_event_id uuid REFERENCES schoolnet_private.r25_op_events(id) ON DELETE RESTRICT,
 payload jsonb NOT NULL CHECK(jsonb_typeof(payload)='object'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK((kind='visa')=(subject_id IS NOT NULL)),
 CHECK((kind IN ('returned','approved'))=(related_event_id IS NOT NULL))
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
  SELECT x.* INTO v FROM schoolnet_private.r25_op_events x WHERE x.dossier_id=p_dossier AND x.kind='visa' AND x.subject_id=sid ORDER BY x.seq DESC LIMIT 1;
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
 state:=coalesce(current_event.kind,'draft');
 inputs:=schoolnet_private.r25_op_inputs(p_school,p_year,p_class,p_period,p_student,dossier);
 IF p_subject IS NOT NULL THEN
  SELECT e.value INTO STRICT item FROM jsonb_array_elements(inputs->'subjects') e WHERE (e.value->'subject'->>'subjectId')::uuid=p_subject;
  IF (item->>'teacherId')::uuid IS DISTINCT FROM actor OR (item->>'assignmentId')::uuid IS DISTINCT FROM authority.assignment_id
  THEN RAISE EXCEPTION 'R25_ACTOR_DENIED' USING ERRCODE='42501';END IF;
  IF p_action='read_subject' THEN
   RETURN jsonb_build_object('state',state,'dossierId',dossier,'reviewEventId',current_event.id,'subject',item);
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

-- All fixtures/candidate installation are within one sandbox transaction.
-- Assert production-like closed ACL before granting temporary test access.
DO $qa$ BEGIN
 IF has_function_privilege('authenticated','public.schoolnet_r25_operational_pedagogy(text,uuid,uuid,uuid,uuid,uuid,uuid,text,uuid,text)','EXECUTE') OR
 has_function_privilege('anon','public.schoolnet_r25_operational_pedagogy(text,uuid,uuid,uuid,uuid,uuid,uuid,text,uuid,text)','EXECUTE') OR
 has_table_privilege('authenticated','schoolnet_private.r25_op_events','SELECT') THEN RAISE EXCEPTION 'default ACL';END IF;
END $qa$;
GRANT USAGE ON SCHEMA schoolnet_r25_operational_api TO authenticated;
GRANT EXECUTE ON FUNCTION schoolnet_r25_operational_api.pedagogy(text,uuid,uuid,uuid,uuid,uuid,uuid,text,uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.schoolnet_r25_operational_pedagogy(text,uuid,uuid,uuid,uuid,uuid,uuid,text,uuid,text) TO authenticated;
CREATE TEMP TABLE r25_ped_qa_results(n int, description text);
DO $qa$
DECLARE
 a uuid:='8a020002-0000-4000-8000-000000000001';
 ca uuid:='8a020003-0000-4000-8000-000000000001';
 u uuid[]:=array(select ('8a020000-0000-4000-8000-'||lpad(g::text,12,'0'))::uuid from generate_series(1,8)g);
 ses uuid[]:=array(select ('8a020009-0000-4000-8000-'||lpad(g::text,12,'0'))::uuid from generate_series(1,8)g);
 y public.school_years%rowtype; p1 uuid:='8a020005-0000-4000-8000-000000000001';p2 uuid:='8a020005-0000-4000-8000-000000000002';
 cu uuid:='8a020006-0000-4000-8000-000000000001';
 sb uuid[]:=array(select ('8a020007-0000-4000-8000-'||lpad(g::text,12,'0'))::uuid from generate_series(1,3)g);
 course uuid; ass uuid; link uuid; assignment uuid; t uuid; i int; j int; n int:=1;
 r jsonb; old jsonb; rv uuid; ret uuid; sub uuid; sha text; enrollment_hash text; legacy_hash text; grade_hash text;
 claim jsonb;
BEGIN
 SELECT * INTO STRICT y FROM public.school_years WHERE is_current;
 FOR i IN 1..8 LOOP INSERT INTO auth.sessions(id,user_id,created_at,updated_at) VALUES(ses[i],u[i],now(),now());END LOOP;
 INSERT INTO schoolnet_private.school_grading_periods(id,school_id,school_year_id,code,name,starts_on,ends_on,created_by,updated_by) VALUES
 (p1,a,y.id,'R25QA1','Période QA 1',y.starts_on,y.ends_on,u[5],u[5]),(p2,a,y.id,'R25QA2','Période QA 2',y.starts_on,y.ends_on,u[5],u[5]);
 INSERT INTO schoolnet_private.school_bulletin_v2_cases(school_id,school_year_id,class_id,period_id,student_id) VALUES(a,y.id,ca,p1,u[6]);
 INSERT INTO schoolnet_private.school_official_curricula(id,school_id,school_year_id,class_id,period_id,status,approved_at,approved_by)
 VALUES(cu,a,y.id,ca,p2,'approved',now(),u[1]);
 FOR i IN 1..3 LOOP
  t:=u[2+(i%2)];
  INSERT INTO public.academic_subjects(id,code,name,school_id,created_by) VALUES(sb[i],'R25-QA-'||i,'R25 Matière '||i,a,u[5]);
  INSERT INTO schoolnet_private.school_official_curriculum_subjects(curriculum_id,subject_id) VALUES(cu,sb[i]);
  INSERT INTO public.schoolnet_school_teacher_subject_assignments(school_id,class_id,school_year_id,teacher_id,subject_id,assigned_by)
  VALUES(a,ca,y.id,t,sb[i],u[5]) RETURNING id INTO assignment;
  INSERT INTO public.courses(title,created_by,status) VALUES('R25 QA course '||i,t,'active') RETURNING id INTO course;
  INSERT INTO schoolnet_private.school_course_links(course_id,school_id,class_id,school_year_id,teacher_assignment_id,teacher_id,subject_id,linked_by)
  VALUES(course,a,ca,y.id,assignment,t,sb[i],t) RETURNING id INTO link;
  ass:=('8a020008-0000-4000-8000-'||lpad(i::text,12,'0'))::uuid;
  INSERT INTO public.assessments VALUES(ass,course,t,'published',20);
  INSERT INTO schoolnet_private.school_assessment_links(assessment_id,school_course_link_id,linked_by) VALUES(ass,link,t);
  INSERT INTO schoolnet_private.school_period_subject_coefficients(period_id,class_id,subject_id,coefficient,updated_by) VALUES(p2,ca,sb[i],i,u[1]);
  INSERT INTO schoolnet_private.school_official_assessment_coefficients(assessment_id,period_id,coefficient,include_in_average,updated_by) VALUES(ass,p2,1,true,u[1]);
  INSERT INTO public.assessment_submissions(assessment_id,student_id,status,score,published_at) VALUES(ass,u[6],'published',10+i*2,now()),(ass,u[7],'published',8+i,now());
 END LOOP;
 INSERT INTO schoolnet_private.school_class_principal_mandates(school_id,class_id,school_year_id,teacher_id,membership_id,membership_assigned_at,assignment_snapshot,granted_by,grant_reason)
 SELECT a,ca,y.id,u[2],m.id,m.assigned_at,(SELECT jsonb_object_agg(x.id::text,x.assigned_at) FROM public.schoolnet_school_teacher_subject_assignments x WHERE x.school_id=a AND x.teacher_id=u[2]),u[1],'QA mandate'
 FROM public.schoolnet_school_memberships m WHERE m.school_id=a AND m.user_id=u[2];
 SELECT md5(string_agg(to_jsonb(e)::text,'' ORDER BY e.id)) INTO enrollment_hash FROM public.student_enrollments e;
 SELECT md5(string_agg(to_jsonb(e)::text,'' ORDER BY e.id)) INTO legacy_hash FROM schoolnet_private.school_bulletin_v2_cases e;
 -- Real server roles, auth.uid() and live session rows; synthetic JWT claim context, no HTTP JWT issuance.
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',u[1],'role','authenticated','session_id',ses[1],'exp',extract(epoch FROM now()+interval '1 hour')::bigint)::text,true);
 EXECUTE 'set local role authenticated';
 BEGIN PERFORM public.schoolnet_r25_operational_pedagogy('read_dossier',a,y.id,ca,p2,u[6]);RAISE EXCEPTION 'enabled by default';EXCEPTION WHEN insufficient_privilege THEN NULL;END;n:=n+1;
 EXECUTE 'reset role';
 INSERT INTO schoolnet_private.r25_operational_years(school_id,school_year_id,enabled,authorized_by,reason) VALUES(a,y.id,true,u[5],'QA transaction only');
 EXECUTE 'set local role authenticated';
 r:=public.schoolnet_r25_operational_pedagogy('read_dossier',a,y.id,ca,p2,u[6]);
 IF (r->'projection'->>'averageOn20')::numeric<>14.67 OR jsonb_array_length(r->'subjects')<>3 OR r::text LIKE '%_evidence%' THEN RAISE EXCEPTION 'official projection %',r;END IF;n:=n+1;
 EXECUTE 'reset role';
 -- Compare exact current live projection and new adapter, including all fields.
 IF (schoolnet_private.r25_op_projection_internal(a,p2,ca,u[6],y.id)-'_evidence') IS DISTINCT FROM schoolnet_private.s4g4_student_projection(a,p2,ca,u[6])
 THEN RAISE EXCEPTION 'projection diverges';END IF;n:=n+1;
 EXECUTE 'set local role authenticated';
 BEGIN PERFORM public.schoolnet_r25_operational_pedagogy('read_dossier',a,y.id,ca,p1,u[6]);RAISE EXCEPTION 'legacy allowed';EXCEPTION WHEN insufficient_privilege THEN NULL;END;n:=n+1;
 BEGIN PERFORM public.schoolnet_r25_operational_pedagogy('read_dossier',a,y.id,ca,p2,u[8]);RAISE EXCEPTION 'foreign allowed';EXCEPTION WHEN insufficient_privilege THEN NULL;END;n:=n+1;
 EXECUTE 'reset role';
 -- Family must have no access.
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',u[4],'role','authenticated','session_id',ses[4],'exp',extract(epoch FROM now()+interval '1 hour')::bigint)::text,true);
 EXECUTE 'set local role authenticated';
 BEGIN PERFORM public.schoolnet_r25_operational_pedagogy('read_dossier',a,y.id,ca,p2,u[6]);RAISE EXCEPTION 'family allowed';EXCEPTION WHEN insufficient_privilege THEN NULL;END;n:=n+1;
 EXECUTE 'reset role';
 -- Teacher assigned only to subjects 1 and 3; principal teaches subject 2.
 FOR i IN 1..3 LOOP
  j:=2+(i%2);
  PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',u[j],'role','authenticated','session_id',ses[j],'exp',extract(epoch FROM now()+interval '1 hour')::bigint)::text,true);
  EXECUTE 'set local role authenticated';
  r:=public.schoolnet_r25_operational_pedagogy('read_subject',a,y.id,ca,p2,u[6],sb[i]);
  IF (r->'subject'->'subject'->>'averageOn20')::numeric<>10+i*2 OR r ? 'projection' OR r ? 'subjects' THEN RAISE EXCEPTION 'subject leak or incorrect average';END IF;n:=n+1;
  IF i=1 THEN
   BEGIN PERFORM public.schoolnet_r25_operational_pedagogy('read_subject',a,y.id,ca,p2,u[6],sb[2]);RAISE EXCEPTION 'other subject allowed';EXCEPTION WHEN insufficient_privilege THEN NULL;END;n:=n+1;
   BEGIN PERFORM public.schoolnet_r25_operational_pedagogy('read_dossier',a,y.id,ca,p2,u[6]);RAISE EXCEPTION 'nonprincipal allowed';EXCEPTION WHEN insufficient_privilege THEN NULL;END;n:=n+1;
  END IF;
  old:=r;
  r:=public.schoolnet_r25_operational_pedagogy('visa',a,y.id,ca,p2,u[6],sb[i],r->'subject'->>'writeDigest',NULL,'Appréciation QA '||i);
  IF r->>'eventId' IS NULL THEN RAISE EXCEPTION 'visa not saved';END IF;n:=n+1;
  IF i=1 THEN
   BEGIN PERFORM public.schoolnet_r25_operational_pedagogy('visa',a,y.id,ca,p2,u[6],sb[i],old->'subject'->>'writeDigest',NULL,'Stale QA');RAISE EXCEPTION 'stale visa allowed';EXCEPTION WHEN serialization_failure THEN NULL;END;n:=n+1;
  END IF;
  EXECUTE 'reset role';
 END LOOP;
 -- Principal submits; additionally verify pupil 2 cannot be submitted with no visas.
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',u[2],'role','authenticated','session_id',ses[2],'exp',extract(epoch FROM now()+interval '1 hour')::bigint)::text,true);
 EXECUTE 'set local role authenticated';
 r:=public.schoolnet_r25_operational_pedagogy('read_dossier',a,y.id,ca,p2,u[7]);
 BEGIN PERFORM public.schoolnet_r25_operational_pedagogy('submit',a,y.id,ca,p2,u[7],NULL,r->>'sourceDigest',NULL,'QA');RAISE EXCEPTION 'missing visas allowed';EXCEPTION WHEN invalid_parameter_value THEN NULL;END;n:=n+1;
 r:=public.schoolnet_r25_operational_pedagogy('read_dossier',a,y.id,ca,p2,u[6]);
 r:=public.schoolnet_r25_operational_pedagogy('submit',a,y.id,ca,p2,u[6],NULL,r->>'sourceDigest',NULL,'Synthèse QA');sub:=(r->>'eventId')::uuid;n:=n+1;
 BEGIN PERFORM public.schoolnet_r25_operational_pedagogy('approve',a,y.id,ca,p2,u[6],NULL,NULL,sub);RAISE EXCEPTION 'principal self approval';EXCEPTION WHEN insufficient_privilege THEN NULL;END;n:=n+1;
 EXECUTE 'reset role';
 -- Change raw evidence, leave rounded average unchanged (published timestamp).
 UPDATE public.assessment_submissions SET published_at=published_at+interval '1 second' WHERE student_id=u[6] AND assessment_id='8a020008-0000-4000-8000-000000000001';
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',u[1],'role','authenticated','session_id',ses[1],'exp',extract(epoch FROM now()+interval '1 hour')::bigint)::text,true);
 EXECUTE 'set local role authenticated';
 r:=public.schoolnet_r25_operational_pedagogy('read_dossier',a,y.id,ca,p2,u[6]);
 BEGIN PERFORM public.schoolnet_r25_operational_pedagogy('approve',a,y.id,ca,p2,u[6],NULL,r->>'sourceDigest',sub);RAISE EXCEPTION 'changed evidence approved';EXCEPTION WHEN serialization_failure THEN NULL;END;n:=n+1;
 r:=public.schoolnet_r25_operational_pedagogy('return',a,y.id,ca,p2,u[6],NULL,NULL,sub,'Source actualisée');ret:=(r->>'eventId')::uuid;n:=n+1;
 EXECUTE 'reset role';
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',u[3],'role','authenticated','session_id',ses[3],'exp',extract(epoch FROM now()+interval '1 hour')::bigint)::text,true);
 EXECUTE 'set local role authenticated';
 r:=public.schoolnet_r25_operational_pedagogy('read_subject',a,y.id,ca,p2,u[6],sb[1]);
 IF r->'subject'->'visa' IS DISTINCT FROM 'null'::jsonb THEN RAISE EXCEPTION 'old visa not invalidated';END IF;n:=n+1;
 PERFORM public.schoolnet_r25_operational_pedagogy('visa',a,y.id,ca,p2,u[6],sb[1],r->'subject'->>'writeDigest',ret,'Visa QA révisé');
 EXECUTE 'reset role';
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',u[2],'role','authenticated','session_id',ses[2],'exp',extract(epoch FROM now()+interval '1 hour')::bigint)::text,true);
 EXECUTE 'set local role authenticated';
 r:=public.schoolnet_r25_operational_pedagogy('read_dossier',a,y.id,ca,p2,u[6]);
 r:=public.schoolnet_r25_operational_pedagogy('submit',a,y.id,ca,p2,u[6],NULL,r->>'sourceDigest',ret,'Synthèse QA révisée');sub:=(r->>'eventId')::uuid;n:=n+1;
 EXECUTE 'reset role';
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',u[1],'role','authenticated','session_id',ses[1],'exp',extract(epoch FROM now()+interval '1 hour')::bigint)::text,true);
 EXECUTE 'set local role authenticated';
 r:=public.schoolnet_r25_operational_pedagogy('read_dossier',a,y.id,ca,p2,u[6]);
 PERFORM public.schoolnet_r25_operational_pedagogy('approve',a,y.id,ca,p2,u[6],NULL,r->>'sourceDigest',sub);
 r:=public.schoolnet_r25_operational_pedagogy('read_dossier',a,y.id,ca,p2,u[6]);
 IF r->>'state'<>'approved' OR r->'review'->'summary'->>'body'<>'Synthèse QA révisée' THEN RAISE EXCEPTION 'approval not recorded';END IF;n:=n+1;
 EXECUTE 'reset role';
 BEGIN UPDATE schoolnet_private.r25_op_events SET payload='{}';RAISE EXCEPTION 'event mutable';EXCEPTION WHEN insufficient_privilege THEN NULL;END;n:=n+1;
 DELETE FROM auth.sessions WHERE id=ses[1];
 EXECUTE 'set local role authenticated';
 BEGIN PERFORM public.schoolnet_r25_operational_pedagogy('read_dossier',a,y.id,ca,p2,u[6]);RAISE EXCEPTION 'revoked session allowed';EXCEPTION WHEN insufficient_privilege THEN NULL;END;n:=n+1;
 EXECUTE 'reset role';
 IF enrollment_hash IS DISTINCT FROM (SELECT md5(string_agg(to_jsonb(e)::text,'' ORDER BY e.id)) FROM public.student_enrollments e)
 OR legacy_hash IS DISTINCT FROM (SELECT md5(string_agg(to_jsonb(e)::text,'' ORDER BY e.id)) FROM schoolnet_private.school_bulletin_v2_cases e)
 THEN RAISE EXCEPTION 'historic data changed';END IF;n:=n+1;
 INSERT INTO r25_ped_qa_results VALUES(n,'ACL, institutional scope, live official kernel, independent visas, distinct approval, stale evidence, immutable history, effective session revocation and untouched enrollments/legacy');
END $qa$;
SELECT * FROM r25_ped_qa_results;
ROLLBACK;
-- Tool returns final statement; inspect QA result separately via a SELECT before rollback
-- if the connector reports only the last command.
