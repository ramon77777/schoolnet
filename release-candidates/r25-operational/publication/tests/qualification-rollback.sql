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

-- Only in the isolated sandbox, transaction inherited from pedagogy recipe.
-- Minimal missing source structures, same columns/relationships used by the
-- pinned live functions. No real data and no persistent installation.
CREATE TABLE public.attendance_sessions(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),class_id uuid NOT NULL REFERENCES public.classes(id),course_id uuid REFERENCES public.courses(id),teacher_id uuid NOT NULL REFERENCES public.profiles(id),session_date date NOT NULL,starts_at time,ends_at time,status text NOT NULL,created_at timestamptz NOT NULL DEFAULT clock_timestamp(),updated_at timestamptz NOT NULL DEFAULT clock_timestamp());
CREATE TABLE public.attendance_records(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),session_id uuid NOT NULL REFERENCES public.attendance_sessions(id),student_id uuid NOT NULL REFERENCES public.profiles(id),status text NOT NULL,minutes_late int NOT NULL DEFAULT 0,created_at timestamptz DEFAULT now(),updated_at timestamptz DEFAULT now(),UNIQUE(session_id,student_id));
CREATE TABLE public.attendance_justifications(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),attendance_record_id uuid NOT NULL UNIQUE REFERENCES public.attendance_records(id),status text NOT NULL,updated_at timestamptz NOT NULL DEFAULT now());
CREATE TABLE schoolnet_private.school_student_identity_events(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),school_id uuid NOT NULL,school_year_id uuid NOT NULL,class_id uuid NOT NULL,student_id uuid NOT NULL,sequence_no int NOT NULL,official_name text NOT NULL,national_matricule text,birth_date date,birth_place text,school_gender text,repeating_status text,photo_bytes bytea);
ALTER TABLE public.attendance_sessions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.attendance_records ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.attendance_justifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE schoolnet_private.school_student_identity_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.attendance_sessions,public.attendance_records,public.attendance_justifications,schoolnet_private.school_student_identity_events FROM PUBLIC,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION schoolnet_private.s4g6b21_rank(p_rows jsonb, p_student uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO 'pg_catalog'
AS $function$
DECLARE r jsonb; s jsonb; own jsonb; n integer; ready_count integer:=0;
 expected jsonb; ids jsonb; value numeric; result jsonb; subject_ranks jsonb;
BEGIN
 IF p_student IS NULL OR jsonb_typeof(p_rows) IS DISTINCT FROM 'array'
 THEN RAISE EXCEPTION 'S4G6B21_INVALID_INPUT' USING ERRCODE='22023';END IF;
 n:=jsonb_array_length(p_rows);
 IF n NOT BETWEEN 1 AND 250 THEN RAISE EXCEPTION 'S4G6B21_COHORT_SIZE' USING ERRCODE='22023';END IF;
 IF (SELECT count(DISTINCT (x->>'studentId')::uuid) FROM jsonb_array_elements(p_rows) x)<>n
 THEN RAISE EXCEPTION 'S4G6B21_DUPLICATE_STUDENT' USING ERRCODE='22023';END IF;
 SELECT x INTO own FROM jsonb_array_elements(p_rows) x WHERE (x->>'studentId')::uuid=p_student;
 IF NOT FOUND THEN RAISE EXCEPTION 'S4G6B21_STUDENT_MISSING' USING ERRCODE='22023';END IF;
 IF jsonb_typeof(own->'subjects') IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'S4G6B21_SUBJECTS' USING ERRCODE='22023';END IF;
 SELECT jsonb_agg((x->>'subjectId')::uuid ORDER BY (x->>'subjectId')::uuid)
 INTO expected FROM jsonb_array_elements(own->'subjects') x;
 IF expected IS NULL OR jsonb_array_length(expected) NOT BETWEEN 1 AND 60
 OR (SELECT count(DISTINCT x) FROM jsonb_array_elements(expected) x)<>jsonb_array_length(expected)
 OR expected @> '[null]'::jsonb
 THEN RAISE EXCEPTION 'S4G6B21_SUBJECTS' USING ERRCODE='22023';END IF;
 FOR r IN SELECT x FROM jsonb_array_elements(p_rows) x LOOP
  IF jsonb_typeof(r->'subjects') IS DISTINCT FROM 'array'
  THEN RAISE EXCEPTION 'S4G6B21_SUBJECTS' USING ERRCODE='22023';END IF;
  SELECT jsonb_agg((x->>'subjectId')::uuid ORDER BY (x->>'subjectId')::uuid) INTO ids FROM jsonb_array_elements(r->'subjects') x;
  IF ids IS DISTINCT FROM expected THEN RAISE EXCEPTION 'S4G6B21_SUBJECT_MISMATCH' USING ERRCODE='22023';END IF;
  IF r->>'state' IS DISTINCT FROM 'ready' THEN CONTINUE;END IF;
  IF jsonb_typeof(r->'averageOn20') IS DISTINCT FROM 'number' THEN RAISE EXCEPTION 'S4G6B21_AVERAGE' USING ERRCODE='22023';END IF;
  value:=(r->>'averageOn20')::numeric;
  IF value NOT BETWEEN 0 AND 20 THEN RAISE EXCEPTION 'S4G6B21_AVERAGE' USING ERRCODE='22023';END IF;
  FOR s IN SELECT x FROM jsonb_array_elements(r->'subjects') x LOOP
   IF s->>'state' IS DISTINCT FROM 'ready' OR jsonb_typeof(s->'averageOn20') IS DISTINCT FROM 'number'
   THEN RAISE EXCEPTION 'S4G6B21_SUBJECT_AVERAGE' USING ERRCODE='22023';END IF;
   value:=(s->>'averageOn20')::numeric;
   IF value NOT BETWEEN 0 AND 20 THEN RAISE EXCEPTION 'S4G6B21_SUBJECT_AVERAGE' USING ERRCODE='22023';END IF;
  END LOOP;
  ready_count:=ready_count+1;
 END LOOP;
 IF ready_count<>n THEN
  RETURN jsonb_build_object('state','incomplete','studentCount',n,'readyCount',ready_count,'rank',NULL,'tied',NULL,
   'classAverage',NULL,'classMin',NULL,'classMax',NULL,'subjects','[]'::jsonb);
 END IF;
 WITH averages AS (
  SELECT (x->>'studentId')::uuid AS id,round((x->>'averageOn20')::numeric,2) AS score FROM jsonb_array_elements(p_rows) x
 ), ranked AS (
  SELECT id,rank() OVER(ORDER BY score DESC) AS position,count(*) OVER(PARTITION BY score)>1 AS tied,
   round(avg(score) OVER(),2) AS class_average,min(score) OVER() AS class_min,max(score) OVER() AS class_max FROM averages
 )
 SELECT jsonb_build_object('state','ready','studentCount',n,'readyCount',n,'rank',position,'tied',tied,
 'classAverage',class_average,'classMin',class_min,'classMax',class_max) INTO result FROM ranked WHERE id=p_student;
 WITH scores AS (
  SELECT (r0->>'studentId')::uuid AS id,(s0->>'subjectId')::uuid AS subject_id,round((s0->>'averageOn20')::numeric,2) AS score
  FROM jsonb_array_elements(p_rows) r0 CROSS JOIN LATERAL jsonb_array_elements(r0->'subjects') s0
 ), ranked AS (
  SELECT id,subject_id,rank() OVER(PARTITION BY subject_id ORDER BY score DESC) AS position,
  count(*) OVER(PARTITION BY subject_id,score)>1 AS tied FROM scores
 )
 SELECT jsonb_agg(jsonb_build_object('subjectId',subject_id,'rank',position,'tied',tied) ORDER BY subject_id)
 INTO subject_ranks FROM ranked WHERE id=p_student;
 RETURN result||jsonb_build_object('subjects',subject_ranks);
END $function$
;

CREATE OR REPLACE FUNCTION schoolnet_private.s4g6b25_attendance_evidence(p_school uuid, p_year uuid, p_period uuid, p_class uuid, p_student uuid)
 RETURNS text
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'pg_catalog'
 SET "TimeZone" TO 'UTC'
AS $function$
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
END $function$
;

CREATE OR REPLACE FUNCTION schoolnet_private.s4g6b24_read(p_school uuid, p_period uuid, p_class uuid, p_student uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
 SET "TimeZone" TO 'UTC'
AS $function$
DECLARE yr uuid; actor uuid:=auth.uid(); claims jsonb:=auth.jwt(); identity_data jsonb; attendance_data jsonb; start_day date; end_day date; as_of date; e schoolnet_private.school_student_identity_events%ROWTYPE; can_edit boolean;
BEGIN
 PERFORM schoolnet_private.s4g6a_scope(p_school,p_period,p_class,p_student);
 yr:=schoolnet_private.s4g4_read_scope(p_school,p_period,p_class);
 IF ((schoolnet_private.s4g1_is_class_principal(p_school,p_class,yr) AND schoolnet_private.s4g4b_has_grant(p_school,actor,'submit'))
 OR (public.get_my_role()::text='school_admin' AND schoolnet_private.s4g4b_has_grant(p_school,actor,'decide'))) IS NOT TRUE
 OR claims->>'sub' IS DISTINCT FROM actor::text OR claims->>'role' IS DISTINCT FROM 'authenticated'
 OR NOT (CASE WHEN COALESCE(claims->>'exp','') ~ '^[0-9]{1,12}$' THEN (claims->>'exp')::bigint>extract(epoch FROM now()) ELSE false END)
 OR NOT EXISTS(SELECT 1 FROM auth.sessions s JOIN auth.users u ON u.id=s.user_id WHERE s.id::text=claims->>'session_id' AND s.user_id=actor
 AND (s.not_after IS NULL OR s.not_after>now()) AND (u.banned_until IS NULL OR u.banned_until<now()) AND u.deleted_at IS NULL)
 THEN RAISE EXCEPTION 'S4G6B24_DENIED' USING ERRCODE='42501';END IF;
 SELECT g.starts_on,g.ends_on INTO STRICT start_day,end_day FROM schoolnet_private.school_grading_periods g WHERE g.id=p_period AND g.school_id=p_school AND g.school_year_id=yr;
 as_of:=least(current_date,end_day);
 can_edit:=COALESCE(actor='616cd60a-5d06-4451-8e85-9fcc583f2774'::uuid AND public.get_my_role()::text='school_admin' AND schoolnet_private.s4g4b_has_grant(p_school,actor,'decide'),false);
 SELECT * INTO e FROM schoolnet_private.school_student_identity_events x WHERE x.school_id=p_school AND x.school_year_id=yr AND x.student_id=p_student ORDER BY x.sequence_no DESC LIMIT 1;
 SELECT jsonb_build_object('fullName',NULLIF(btrim(pr.full_name),''),'schoolName',sc.name,'className',c.name,'schoolYearName',y.name,'periodName',g.name,
 'declaredGender',NULLIF(btrim(pr.gender),''),
 'photoState',CASE WHEN e.photo_bytes IS NOT NULL THEN 'recorded' WHEN NULLIF(btrim(pr.avatar_url),'') IS NULL THEN 'not_provided' ELSE 'verification_required' END,
 'photoSha256',CASE WHEN e.photo_bytes IS NOT NULL THEN encode(sha256(e.photo_bytes),'hex') END,
 'internalEnrollmentNumber',(SELECT CASE WHEN count(*)=1 THEN min(NULLIF(btrim(enr.enrollment_number),'')) END FROM public.student_enrollments enr
 WHERE enr.student_id=p_student AND enr.class_id=p_class AND enr.school_year_id=yr AND enr.status::text='active'),
 'nationalMatricule',e.national_matricule,'birthDate',e.birth_date,'birthPlace',e.birth_place,'repeatingStatus',e.repeating_status,
 'officialName',e.official_name,'schoolGender',e.school_gender,'recordId',e.id,'recordVersion',COALESCE(e.sequence_no,0),'recordedAt',e.created_at,
 'sourceReference',CASE WHEN can_edit THEN e.source_reference END,'canEdit',can_edit AND COALESCE(e.sequence_no,0)<100)
 INTO STRICT identity_data FROM public.profiles pr JOIN public.classes c ON c.id=p_class AND c.school_id=p_school AND c.school_year_id=yr
 JOIN public.schoolnet_schools sc ON sc.id=p_school JOIN public.school_years y ON y.id=yr
 JOIN schoolnet_private.school_grading_periods g ON g.id=p_period AND g.school_id=p_school AND g.school_year_id=yr WHERE pr.id=p_student;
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
 RETURN jsonb_build_object('schoolId',p_school,'schoolYearId',yr,'classId',p_class,'periodId',p_period,'studentId',p_student,
 'previewOnly',true,'rule','OBSERVED_SESSIONS_V1','asOf',as_of,'identity',identity_data,'attendance',attendance_data);
END $function$
;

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

CREATE TEMP TABLE r25_document_qa_results(n int,renderer_input jsonb);
DO $qa$ BEGIN
 IF has_function_privilege('authenticated','public.schoolnet_r25_operational_document(text,uuid,uuid,uuid,uuid,uuid,text,uuid,uuid,jsonb)','EXECUTE') OR has_function_privilege('anon','public.schoolnet_r25_operational_document(text,uuid,uuid,uuid,uuid,uuid,text,uuid,uuid,jsonb)','EXECUTE') OR has_table_privilege('authenticated','schoolnet_private.r25_op_document_events','SELECT') THEN RAISE EXCEPTION 'R25 doc ACL';END IF;
END $qa$;
GRANT EXECUTE ON FUNCTION schoolnet_r25_operational_api.document(text,uuid,uuid,uuid,uuid,uuid,text,uuid,uuid,jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.schoolnet_r25_operational_document(text,uuid,uuid,uuid,uuid,uuid,text,uuid,uuid,jsonb) TO authenticated;
DO $qa$
DECLARE a uuid:='8a020002-0000-4000-8000-000000000001';ca uuid:='8a020003-0000-4000-8000-000000000001';
 u uuid[]:=array(select ('8a020000-0000-4000-8000-'||lpad(g::text,12,'0'))::uuid from generate_series(1,8)g);
 ses uuid[]:=array(select ('8a020009-0000-4000-8000-'||lpad(g::text,12,'0'))::uuid from generate_series(1,8)g);
 y public.school_years%rowtype; p2 uuid:='8a020005-0000-4000-8000-000000000002';
 r jsonb; d jsonb; council uuid; frozen uuid; pdf jsonb; n int:=1; start_date date; choice jsonb; grade_hash text; enrol_hash text; old_hash text;
BEGIN
 SELECT * INTO STRICT y FROM public.school_years WHERE is_current;
 SELECT starts_on INTO STRICT start_date FROM schoolnet_private.school_grading_periods WHERE id=p2;
 INSERT INTO auth.sessions(id,user_id,created_at,updated_at) VALUES(ses[1],u[1],now(),now());
 SELECT md5(string_agg(to_jsonb(e)::text,'' ORDER BY e.id)) INTO grade_hash FROM public.assessment_submissions e;
 SELECT md5(string_agg(to_jsonb(e)::text,'' ORDER BY e.id)) INTO enrol_hash FROM public.student_enrollments e;
 SELECT md5(string_agg(to_jsonb(e)::text,'' ORDER BY e.id)) INTO old_hash FROM schoolnet_private.school_bulletin_v2_cases e;
 -- Actual values only in private source; no raw cohort grade list or invented attendance.
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',u[2],'role','authenticated','session_id',ses[2],'exp',extract(epoch FROM now()+interval '1 hour')::bigint)::text,true);
 EXECUTE 'set local role authenticated';
 r:=public.schoolnet_r25_operational_document('read',a,y.id,ca,p2,u[6]);
 IF r->>'state'<>'council_required' OR r->>'canPropose'<>'true' OR r->'ranking'->>'rank'<>'1' OR r->'ranking'->>'studentCount'<>'2'
 OR r->'attendance'->>'state'<>'no_sessions' OR r->'attendance'->'present'<>'null'::jsonb
 OR r->'identity'->>'internalEnrollmentNumber'<>'S8-TEST-001' OR r->'identity'->'schoolGender'<>'null'::jsonb
 THEN RAISE EXCEPTION 'QA document context %',r;END IF;n:=n+1;
 choice:=jsonb_build_object('councilDate',greatest(start_date,least(current_date,y.ends_on)),'reference','PV QA 001','appreciation','Décision de conseil saisie par le principal','distinction','none','workSanction','none','attendanceSanction','none');
 BEGIN PERFORM public.schoolnet_r25_operational_document('propose_council',a,y.id,ca,p2,u[6],r->>'contextDigest',NULL,NULL,choice||jsonb_build_object('councilDate',current_date+1));RAISE EXCEPTION 'future council accepted';EXCEPTION WHEN invalid_parameter_value THEN NULL;END;n:=n+1;
 d:=public.schoolnet_r25_operational_document('propose_council',a,y.id,ca,p2,u[6],r->>'contextDigest',NULL,NULL,choice);
 council:=(d->>'eventId')::uuid;n:=n+1;
 BEGIN PERFORM public.schoolnet_r25_operational_document('freeze',a,y.id,ca,p2,u[6],r->>'contextDigest',council,NULL,'{"identityConfirmed":true,"noSessionsAcknowledged":true}');RAISE EXCEPTION 'principal froze own council';EXCEPTION WHEN insufficient_privilege THEN NULL;END;n:=n+1;
 EXECUTE 'reset role';
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',u[3],'role','authenticated','session_id',ses[3],'exp',extract(epoch FROM now()+interval '1 hour')::bigint)::text,true);
 EXECUTE 'set local role authenticated';
 BEGIN PERFORM public.schoolnet_r25_operational_document('read',a,y.id,ca,p2,u[6]);RAISE EXCEPTION 'other teacher accessed council';EXCEPTION WHEN insufficient_privilege THEN NULL;END;n:=n+1;
 EXECUTE 'reset role';
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',u[4],'role','authenticated','session_id',ses[4],'exp',extract(epoch FROM now()+interval '1 hour')::bigint)::text,true);
 EXECUTE 'set local role authenticated';
 BEGIN PERFORM public.schoolnet_r25_operational_document('read',a,y.id,ca,p2,u[6]);RAISE EXCEPTION 'family accessed source';EXCEPTION WHEN insufficient_privilege THEN NULL;END;n:=n+1;
 EXECUTE 'reset role';
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',u[1],'role','authenticated','session_id',ses[1],'exp',extract(epoch FROM now()+interval '1 hour')::bigint)::text,true);
 EXECUTE 'set local role authenticated';
 r:=public.schoolnet_r25_operational_document('read',a,y.id,ca,p2,u[6]);
 IF r->>'canFreeze'<>'true' OR r->>'councilId'<>council::text THEN RAISE EXCEPTION 'QA cannot freeze %',r;END IF;n:=n+1;
 BEGIN PERFORM public.schoolnet_r25_operational_document('freeze',a,y.id,ca,p2,u[6],r->>'contextDigest',council,NULL,'{"identityConfirmed":true,"noSessionsAcknowledged":false}');RAISE EXCEPTION 'unacknowledged attendance accepted';EXCEPTION WHEN invalid_parameter_value THEN NULL;END;n:=n+1;
 BEGIN PERFORM public.schoolnet_r25_operational_document('freeze',a,y.id,ca,p2,u[6],r->>'contextDigest',council,NULL,'{"identityConfirmed":false,"noSessionsAcknowledged":true}');RAISE EXCEPTION 'unconfirmed identity accepted';EXCEPTION WHEN invalid_parameter_value THEN NULL;END;n:=n+1;
 d:=public.schoolnet_r25_operational_document('freeze',a,y.id,ca,p2,u[6],r->>'contextDigest',council,NULL,'{"identityConfirmed":true,"noSessionsAcknowledged":true}');
 frozen:=(d->>'eventId')::uuid;n:=n+1;
 r:=public.schoolnet_r25_operational_document('read',a,y.id,ca,p2,u[6]);
 IF r->>'state'<>'frozen' OR r->>'snapshotId'<>frozen::text THEN RAISE EXCEPTION 'snapshot not frozen';END IF;n:=n+1;
 pdf:=public.schoolnet_r25_operational_document('source',a,y.id,ca,p2,u[6],NULL,NULL,frozen);
 IF pdf->'source'->'projection'->>'documentState'<>'administratively_validated' OR pdf->'source'->'projection'->'professional'->>'pilotOnly'<>'false'
 OR jsonb_array_length(pdf->'source'->'projection'->'professional'->'subjectVisas')<>3
 OR pdf->'expected'->>'snapshotId'<>frozen::text OR pdf->'expected'->>'sourceDigest'<>encode(sha256(convert_to(pdf->>'sourceText','UTF8')),'hex')
 THEN RAISE EXCEPTION 'bad frozen source';END IF;n:=n+1;
 BEGIN PERFORM public.schoolnet_r25_operational_document('source',a,y.id,ca,p2,u[6],NULL,NULL,gen_random_uuid());RAISE EXCEPTION 'wrong snapshot accepted';EXCEPTION WHEN insufficient_privilege THEN NULL;END;n:=n+1;
 EXECUTE 'reset role';
 BEGIN UPDATE schoolnet_private.r25_op_document_events SET payload='{}';RAISE EXCEPTION 'mutable document';EXCEPTION WHEN insufficient_privilege THEN NULL;END;n:=n+1;
 -- Add even a cancelled session: the observed result remains indeterminate but
 -- actual attendance evidence is changed and the frozen source must not render.
 INSERT INTO public.attendance_sessions(class_id,teacher_id,session_date,status) VALUES(ca,u[2],start_date,'cancelled');
 EXECUTE 'set local role authenticated';
 BEGIN PERFORM public.schoolnet_r25_operational_document('source',a,y.id,ca,p2,u[6],NULL,NULL,frozen);RAISE EXCEPTION 'stale attendance rendered';EXCEPTION WHEN insufficient_privilege THEN NULL;END;n:=n+1;
 EXECUTE 'reset role';
 IF grade_hash IS DISTINCT FROM (SELECT md5(string_agg(to_jsonb(e)::text,'' ORDER BY e.id)) FROM public.assessment_submissions e)
 OR enrol_hash IS DISTINCT FROM (SELECT md5(string_agg(to_jsonb(e)::text,'' ORDER BY e.id)) FROM public.student_enrollments e)
 OR old_hash IS DISTINCT FROM (SELECT md5(string_agg(to_jsonb(e)::text,'' ORDER BY e.id)) FROM schoolnet_private.school_bulletin_v2_cases e)
 THEN RAISE EXCEPTION 'source data modified';END IF;n:=n+1;
 INSERT INTO r25_document_qa_results VALUES(n,pdf);
END $qa$;
CREATE FUNCTION schoolnet_private.r25_family_recipient_current(p_school uuid,p_year uuid,p_class uuid,p_student uuid,p_recipient uuid,p_role text,p_link uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT coalesce(p_student IS NOT NULL AND p_recipient IS NOT NULL AND p_role IN ('parent','student')
 AND EXISTS(SELECT 1 FROM public.profiles p JOIN auth.users u ON u.id=p.id
 WHERE p.id=p_recipient AND p.role::text=p_role AND u.deleted_at IS NULL AND (u.banned_until IS NULL OR u.banned_until<statement_timestamp()) AND NOT coalesce(u.is_anonymous,false) AND u.email_confirmed_at IS NOT NULL)
 AND EXISTS(SELECT 1 FROM auth.users child WHERE child.id=p_student AND child.deleted_at IS NULL AND (child.banned_until IS NULL OR child.banned_until<statement_timestamp()) AND NOT coalesce(child.is_anonymous,false) AND child.email_confirmed_at IS NOT NULL
 AND (coalesce(child.raw_app_meta_data->'schoolnet_no_email_student','false'::jsonb)<>'true'::jsonb OR EXISTS(SELECT 1 FROM public.schoolnet_student_no_email_requests i WHERE i.student_auth_user_id=child.id AND i.status='enabled' AND i.activated_at IS NOT NULL)))
 AND schoolnet_private.s4g4_student_current(p_school,p_class,p_year,p_student)
 AND ((p_role='student' AND p_recipient=p_student AND p_link IS NULL) OR (p_role='parent' AND p_recipient<>p_student AND p_link IS NOT NULL AND EXISTS(SELECT 1 FROM public.parent_links l WHERE l.id=p_link AND l.parent_id=p_recipient AND l.student_id=p_student))),false);
$f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_family_recipient_current(uuid,uuid,uuid,uuid,uuid,text,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.s4g6b_object_fingerprint(p_path text,p_bytes integer)
RETURNS text LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
 SELECT encode(sha256(convert_to(jsonb_build_object('id',o.id,'version',o.version,'updated',o.updated_at,'metadata',o.metadata)::text,'UTF8')),'hex')
 FROM storage.objects o JOIN storage.buckets b ON b.id=o.bucket_id
 WHERE o.bucket_id='schoolnet-v2-pilot-private-pdf' AND o.name=p_path AND NOT b.public AND o.archived_at IS NULL
 AND COALESCE(o.is_delete_marker,false)=false AND o.metadata->>'size'=p_bytes::text
 AND o.metadata->>'mimetype'='application/pdf';
$f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g6b_object_fingerprint(text,integer) FROM PUBLIC,anon,authenticated,service_role;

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
CREATE TEMP TABLE r25_pub_qa_results(n int);
DO $qa$ BEGIN
 IF has_function_privilege('authenticated','public.schoolnet_r25_operational_publish_worker(uuid,uuid,uuid,uuid,bigint,bytea)','EXECUTE') OR has_function_privilege('anon','public.schoolnet_r25_operational_family(uuid)','EXECUTE') OR has_table_privilege('authenticated','schoolnet_private.r25_op_publications','SELECT') THEN RAISE EXCEPTION 'publication ACL';END IF;
END $qa$;
GRANT EXECUTE ON FUNCTION public.schoolnet_r25_operational_publication(text,uuid,uuid,uuid[],uuid,text),schoolnet_r25_operational_api.publication(text,uuid,uuid,uuid[],uuid,text), public.schoolnet_r25_operational_family(uuid),schoolnet_r25_operational_api.family(uuid) TO authenticated;
GRANT USAGE ON SCHEMA schoolnet_r25_operational_api TO service_role;
GRANT EXECUTE ON FUNCTION public.schoolnet_r25_operational_publish_worker(uuid,uuid,uuid,uuid,bigint,bytea),schoolnet_r25_operational_api.publish_worker(uuid,uuid,uuid,uuid,bigint,bytea) TO service_role;
INSERT INTO storage.buckets(id,name,public,file_size_limit,allowed_mime_types) VALUES('schoolnet-v2-pilot-private-pdf','schoolnet-v2-pilot-private-pdf',false,1048576,ARRAY['application/pdf']);
DO $qa$
DECLARE a uuid:='8a020002-0000-4000-8000-000000000001'; ca uuid:='8a020003-0000-4000-8000-000000000001';
 u uuid[]:=array(select ('8a020000-0000-4000-8000-'||lpad(g::text,12,'0'))::uuid from generate_series(1,8)g);
 ses uuid[]:=array(select ('8a020009-0000-4000-8000-'||lpad(g::text,12,'0'))::uuid from generate_series(1,8)g);
 sb uuid[]:=array(select ('8a020007-0000-4000-8000-'||lpad(g::text,12,'0'))::uuid from generate_series(1,3)g);
 y uuid; p2 uuid:='8a020005-0000-4000-8000-000000000002'; d schoolnet_private.r25_op_dossiers; rq schoolnet_private.r25_op_pub_requests; f uuid; appr uuid; pub uuid; req uuid; rev uuid; c uuid; r jsonb; src jsonb; n int:=1; i int; j int; link uuid; exp bigint:=extract(epoch FROM now()+interval '1 hour')::bigint;
 payload bytea:=convert_to('%PDF-1.7'||repeat('QA SQL receipt only',55),'UTF8'); path text; choice jsonb; old_hash text;
BEGIN
 SELECT id INTO STRICT y FROM public.school_years WHERE is_current;
 SELECT * INTO STRICT d FROM schoolnet_private.r25_op_dossiers WHERE school_id=a AND year_id=y AND class_id=ca AND period_id=p2 AND student_id=u[6];
 SELECT id,approval_id INTO STRICT f,appr FROM schoolnet_private.r25_op_document_events WHERE dossier_id=d.id AND kind='frozen';
 SELECT id INTO STRICT link FROM public.parent_links WHERE parent_id=u[4] AND student_id=u[6];
 -- Reverse the cancelled-session synthetic drift introduced by the preceding test.
 DELETE FROM public.attendance_sessions WHERE class_id=ca AND status='cancelled';
 SELECT md5(string_agg(to_jsonb(e)::text,'' ORDER BY e.id)) INTO old_hash FROM schoolnet_private.r25_op_document_events e WHERE e.dossier_id=d.id;
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',u[1],'role','authenticated','session_id',ses[1],'exp',exp)::text,true);EXECUTE 'set local role authenticated';
 r:=public.schoolnet_r25_operational_publication('read',d.id);
 IF jsonb_array_length(r->'recipients')<>2 OR r->>'published'<>'false' THEN RAISE EXCEPTION 'recipient candidates %',r;END IF;n:=n+1;
 BEGIN PERFORM public.schoolnet_r25_operational_publication('request',d.id,f,ARRAY[u[7]]);RAISE EXCEPTION 'unlinked student selected';EXCEPTION WHEN insufficient_privilege THEN NULL;END;n:=n+1;
 BEGIN PERFORM public.schoolnet_r25_operational_publication('request',d.id,f,ARRAY[u[6],u[6]]);RAISE EXCEPTION 'duplicate selected';EXCEPTION WHEN insufficient_privilege THEN NULL;END;n:=n+1;
 req:=(public.schoolnet_r25_operational_publication('request',d.id,f,ARRAY[u[4],u[6]])->>'requestId')::uuid;
 IF (public.schoolnet_r25_operational_publication('request',d.id,f,ARRAY[u[6],u[4]])->>'requestId')::uuid<>req THEN RAISE EXCEPTION 'request replay created duplicate';END IF;n:=n+1;
 src:=public.schoolnet_r25_operational_publication('source',d.id,NULL,NULL,req);
 IF src->'expected'->>'snapshotId'<>f::text OR src->>'requestId'<>req::text THEN RAISE EXCEPTION 'source wrong';END IF;n:=n+1;
 BEGIN PERFORM public.schoolnet_r25_operational_publish_worker(d.id,req,u[1],ses[1],exp,payload);RAISE EXCEPTION 'browser worker';EXCEPTION WHEN insufficient_privilege THEN NULL;END;n:=n+1;
 EXECUTE 'reset role';
 SELECT * INTO STRICT rq FROM schoolnet_private.r25_op_pub_requests WHERE id=req;
 path:=schoolnet_private.r25_op_pub_path(d,rq,encode(sha256(payload),'hex'));
 PERFORM set_config('request.jwt.claims','{"role":"service_role"}',true);EXECUTE 'set local role service_role';
 BEGIN PERFORM public.schoolnet_r25_operational_publish_worker(d.id,req,u[1],ses[1],exp,payload);RAISE EXCEPTION 'missing object committed';EXCEPTION WHEN insufficient_privilege THEN NULL;END;n:=n+1;
 EXECUTE 'reset role';
 INSERT INTO storage.objects(bucket_id,name,metadata) VALUES('schoolnet-v2-pilot-private-pdf',path,jsonb_build_object('size',octet_length(payload),'mimetype','application/pdf'));
 EXECUTE 'set local role service_role';
 BEGIN PERFORM public.schoolnet_r25_operational_publish_worker(d.id,req,u[1],ses[1],exp,payload||convert_to('changed','UTF8'));RAISE EXCEPTION 'wrong hash accepted';EXCEPTION WHEN insufficient_privilege THEN NULL;END;n:=n+1;
 pub:=(public.schoolnet_r25_operational_publish_worker(d.id,req,u[1],ses[1],exp,payload)->>'publicationId')::uuid;n:=n+1;
 BEGIN PERFORM public.schoolnet_r25_operational_publish_worker(d.id,req,u[1],ses[1],exp,payload);RAISE EXCEPTION 'duplicate publish';EXCEPTION WHEN insufficient_privilege THEN NULL;END;n:=n+1;
 EXECUTE 'reset role';
 FOR i IN 4..7 LOOP CONTINUE WHEN i=5;
  PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',u[i],'role','authenticated','session_id',ses[i],'exp',exp)::text,true);EXECUTE 'set local role authenticated';
  IF EXISTS(SELECT 1 FROM storage.objects o WHERE o.bucket_id='schoolnet-v2-pilot-private-pdf' AND o.name=path) THEN RAISE EXCEPTION 'direct object access';END IF;n:=n+1;
  r:=public.schoolnet_r25_operational_family();
  IF jsonb_array_length(r)<>(CASE WHEN i=7 THEN 0 ELSE 1 END) OR r::text LIKE '%object_path%' OR r::text LIKE '%r25-operational/%' THEN RAISE EXCEPTION 'family list %',i;END IF;n:=n+1;
  IF i=7 THEN
   BEGIN PERFORM public.schoolnet_r25_operational_family(pub);RAISE EXCEPTION 'other pupil proof';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
  ELSE
   IF public.schoolnet_r25_operational_family(pub)->>'sha256'<>encode(sha256(payload),'hex') THEN RAISE EXCEPTION 'proof hash';END IF;
  END IF;n:=n+1;EXECUTE 'reset role';
 END LOOP;
 DELETE FROM public.parent_links WHERE id=link;
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',u[4],'role','authenticated','session_id',ses[4],'exp',exp)::text,true);EXECUTE 'set local role authenticated';
 BEGIN PERFORM public.schoolnet_r25_operational_family(pub);RAISE EXCEPTION 'removed parent link allowed';EXCEPTION WHEN insufficient_privilege THEN NULL;END;n:=n+1;
 EXECUTE 'reset role';
 INSERT INTO public.parent_links(parent_id,student_id,relation_type) VALUES(u[4],u[6],'parent');
 EXECUTE 'set local role authenticated';
 IF jsonb_array_length(public.schoolnet_r25_operational_family())<>0 THEN RAISE EXCEPTION 'replacement link granted';END IF;n:=n+1;
 EXECUTE 'reset role';
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',u[1],'role','authenticated','session_id',ses[1],'exp',exp)::text,true);EXECUTE 'set local role authenticated';
 BEGIN PERFORM public.schoolnet_r25_operational_publication('reopen',d.id,NULL,NULL,appr,'QA correction');RAISE EXCEPTION 'published correction allowed';EXCEPTION WHEN serialization_failure THEN NULL;END;n:=n+1;
 PERFORM public.schoolnet_r25_operational_publication('withdraw',d.id,f,NULL,pub,'QA withdrawal');n:=n+1;
 rev:=(public.schoolnet_r25_operational_publication('reopen',d.id,NULL,NULL,appr,'QA correction')->>'reopened')::uuid;n:=n+1;
 r:=public.schoolnet_r25_operational_pedagogy('read_dossier',a,y,ca,p2,u[6]);
 IF r->>'state'<>'returned' OR r->>'reviewEventId'<>rev::text OR EXISTS(SELECT 1 FROM jsonb_array_elements(r->'subjects') x WHERE x.value->'visa'<>'null'::jsonb) THEN RAISE EXCEPTION 'old visas survived';END IF;n:=n+1;
 EXECUTE 'reset role';
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',u[6],'role','authenticated','session_id',ses[6],'exp',exp)::text,true);EXECUTE 'set local role authenticated';
 IF jsonb_array_length(public.schoolnet_r25_operational_family())<>0 THEN RAISE EXCEPTION 'withdrawn listed';END IF;n:=n+1;
 BEGIN PERFORM public.schoolnet_r25_operational_family(pub);RAISE EXCEPTION 'withdrawn downloadable';EXCEPTION WHEN insufficient_privilege THEN NULL;END;n:=n+1;
 EXECUTE 'reset role';
 IF old_hash IS DISTINCT FROM (SELECT md5(string_agg(to_jsonb(e)::text,'' ORDER BY e.id)) FROM schoolnet_private.r25_op_document_events e WHERE e.dossier_id=d.id) THEN RAISE EXCEPTION 'old document changed';END IF;n:=n+1;
 -- The real correction uses the ordinary subject, principal, admin and council APIs again.
 FOR i IN 1..3 LOOP
  j:=2+(i%2);
  PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',u[j],'role','authenticated','session_id',ses[j],'exp',exp)::text,true);EXECUTE 'set local role authenticated';
  r:=public.schoolnet_r25_operational_pedagogy('read_subject',a,y,ca,p2,u[6],sb[i]);
  PERFORM public.schoolnet_r25_operational_pedagogy('visa',a,y,ca,p2,u[6],sb[i],r->'subject'->>'writeDigest',rev,'Visa correction QA '||i);
  EXECUTE 'reset role';n:=n+1;
 END LOOP;
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',u[2],'role','authenticated','session_id',ses[2],'exp',exp)::text,true);EXECUTE 'set local role authenticated';
 r:=public.schoolnet_r25_operational_pedagogy('read_dossier',a,y,ca,p2,u[6]);
 c:=(public.schoolnet_r25_operational_pedagogy('submit',a,y,ca,p2,u[6],NULL,r->>'sourceDigest',rev,'Synthèse correction QA')->>'eventId')::uuid;
 EXECUTE 'reset role';
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',u[1],'role','authenticated','session_id',ses[1],'exp',exp)::text,true);EXECUTE 'set local role authenticated';
 r:=public.schoolnet_r25_operational_pedagogy('read_dossier',a,y,ca,p2,u[6]);
 PERFORM public.schoolnet_r25_operational_pedagogy('approve',a,y,ca,p2,u[6],NULL,r->>'sourceDigest',c);
 EXECUTE 'reset role';n:=n+1;
 SELECT e.payload INTO choice FROM schoolnet_private.r25_op_document_events e WHERE dossier_id=d.id AND approval_id=appr AND kind='council';
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',u[2],'role','authenticated','session_id',ses[2],'exp',exp)::text,true);EXECUTE 'set local role authenticated';
 r:=public.schoolnet_r25_operational_document('read',a,y,ca,p2,u[6]);
 c:=(public.schoolnet_r25_operational_document('propose_council',a,y,ca,p2,u[6],r->>'contextDigest',NULL,NULL,choice)->>'eventId')::uuid;
 EXECUTE 'reset role';
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',u[1],'role','authenticated','session_id',ses[1],'exp',exp)::text,true);EXECUTE 'set local role authenticated';
 r:=public.schoolnet_r25_operational_document('read',a,y,ca,p2,u[6]);
 rev:=(public.schoolnet_r25_operational_document('freeze',a,y,ca,p2,u[6],r->>'contextDigest',c,NULL,'{"identityConfirmed":true,"noSessionsAcknowledged":true}')->>'eventId')::uuid;
 src:=public.schoolnet_r25_operational_document('source',a,y,ca,p2,u[6],NULL,NULL,rev);
 IF src->'expected'->>'documentRevision'<>'2' OR rev=f THEN RAISE EXCEPTION 'revision 2 missing';END IF;n:=n+1;
 r:=public.schoolnet_r25_operational_publication('read',d.id);
 IF r->>'published'<>'false' OR r->>'alreadyPublished'<>'false' THEN RAISE EXCEPTION 'revision automatically published';END IF;n:=n+1;
 EXECUTE 'reset role';
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',u[6],'role','authenticated','session_id',ses[6],'exp',exp)::text,true);EXECUTE 'set local role authenticated';
 IF jsonb_array_length(public.schoolnet_r25_operational_family())<>0 THEN RAISE EXCEPTION 'new revision automatically visible';END IF;n:=n+1;
 EXECUTE 'reset role';
 INSERT INTO r25_pub_qa_results VALUES(n);
END $qa$;
SELECT (SELECT n FROM r25_ped_qa_results) pedagogy_checks,(SELECT n FROM r25_document_qa_results) document_checks,n publication_checks FROM r25_pub_qa_results;
ROLLBACK;
