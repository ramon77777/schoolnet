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
 IF v_subjects NOT BETWEEN 1 AND 80 THEN RETURN 'SUBJECTS_INVALID'; END IF;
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

create temporary table r25_qa_results(passed integer,label text);
do $qa$
declare
 a uuid:='8a020002-0000-4000-8000-000000000001';
 b uuid:='8a020002-0000-4000-8000-000000000002';
 ca uuid:='8a020003-0000-4000-8000-000000000001';
 cb uuid:='8a020003-0000-4000-8000-000000000002';
 u uuid[]:=array(select ('8a020000-0000-4000-8000-'||lpad(g::text,12,'0'))::uuid from generate_series(1,8)g);
 y public.school_years%rowtype;
 p1 uuid:='8a020005-0000-4000-8000-000000000001';
 p2 uuid:='8a020005-0000-4000-8000-000000000002';
 cu uuid:='8a020006-0000-4000-8000-000000000001';
 sb uuid[]:=array(select ('8a020007-0000-4000-8000-'||lpad(g::text,12,'0'))::uuid from generate_series(1,3)g);
 n int:=0; i int; before_hash text; after_hash text;
begin
 select * into strict y from public.school_years where is_current;
 insert into schoolnet_private.school_grading_periods(id,school_id,school_year_id,code,name,starts_on,ends_on,created_by,updated_by) values
 (p1,a,y.id,'R25QA1','Période QA 1',y.starts_on,y.ends_on,u[5],u[5]),(p2,a,y.id,'R25QA2','Période QA 2',y.starts_on,y.ends_on,u[5],u[5]);
 if schoolnet_private.r25_operational_open_guard(a,y.id,ca,p2,u[6])<>'YEAR_NOT_OPEN' then raise exception 'default denial';end if;n:=n+1;
 insert into schoolnet_private.r25_operational_years(school_id,school_year_id,enabled,authorized_by,reason) values(a,y.id,true,u[5],'Synthetic isolated qualification');
 if schoolnet_private.r25_operational_open_guard(a,y.id,cb,p2,u[6])<>'INVALID_SCOPE' then raise exception 'foreign class';end if;n:=n+1;
 if schoolnet_private.r25_operational_open_guard(a,y.id,ca,p2,u[8])<>'NO_CURRENT_OFFICIAL_ENROLLMENT' then raise exception 'foreign enrollment';end if;n:=n+1;
 insert into schoolnet_private.school_bulletin_v2_cases(school_id,school_year_id,class_id,period_id,student_id) values(a,y.id,ca,p1,u[6]);
 if schoolnet_private.r25_operational_open_guard(a,y.id,ca,p1,u[6])<>'DOSSIER_ALREADY_EXISTS' then raise exception 'legacy dossier not preserved';end if;n:=n+1;
 if schoolnet_private.r25_operational_open_guard(a,y.id,ca,p2,u[6])<>'CURRICULUM_NOT_APPROVED' then raise exception 'missing curriculum';end if;n:=n+1;
 insert into schoolnet_private.school_official_curricula(id,school_id,school_year_id,class_id,period_id,status,approved_at,approved_by) values(cu,a,y.id,ca,p2,'approved',now(),u[1]);
 if schoolnet_private.r25_operational_open_guard(a,y.id,ca,p2,u[6])<>'SUBJECTS_INVALID' then raise exception 'empty curriculum';end if;n:=n+1;
 for i in 1..3 loop
  insert into public.academic_subjects(id,code,name,school_id,created_by) values(sb[i],'R25-QA-'||i,'R25 Matière '||i,a,u[5]);
  insert into schoolnet_private.school_official_curriculum_subjects(curriculum_id,subject_id) values(cu,sb[i]);
 end loop;
 if schoolnet_private.r25_operational_open_guard(a,y.id,ca,p2,u[6])<>'TEACHING_ASSIGNMENT_INVALID' then raise exception 'missing teacher';end if;n:=n+1;
 for i in 1..3 loop
  insert into public.schoolnet_school_teacher_subject_assignments(school_id,class_id,school_year_id,teacher_id,subject_id,assigned_by) values(a,ca,y.id,u[2+(i%2)],sb[i],u[5]);
 end loop;
 select md5(string_agg(to_jsonb(e)::text,'' order by e.id)) into before_hash from public.student_enrollments e;
 if schoolnet_private.r25_operational_open_guard(a,y.id,ca,p2,u[6])<>'READY_FOR_ROLE_CHECKS' then raise exception 'multiple teachers, first student';end if;n:=n+1;
 if schoolnet_private.r25_operational_open_guard(a,y.id,ca,p2,u[7])<>'READY_FOR_ROLE_CHECKS' then raise exception 'multiple students';end if;n:=n+1;
 insert into schoolnet_private.school_bulletin_v2_cases(school_id,school_year_id,class_id,period_id,student_id,r25_scope_id) values(a,y.id,ca,p2,u[6],gen_random_uuid());
 if schoolnet_private.r25_operational_open_guard(a,y.id,ca,p2,u[6])<>'DOSSIER_ALREADY_EXISTS' then raise exception 'duplicate R25';end if;n:=n+1;
 if schoolnet_private.r25_operational_open_guard(a,y.id,ca,p2,u[7])<>'READY_FOR_ROLE_CHECKS' then raise exception 'other student blocked';end if;n:=n+1;
 if schoolnet_private.r25_operational_open_guard(b,y.id,cb,p2,u[8])<>'YEAR_NOT_OPEN' then raise exception 'other school denied';end if;n:=n+1;
 if schoolnet_private.r25_operational_open_guard(a,y.id,ca,null,u[7])<>'INVALID_SCOPE' then raise exception 'null input';end if;n:=n+1;
 if exists(select 1 from unnest(array['anon','authenticated','service_role']) x where has_table_privilege(x,'schoolnet_private.r25_operational_years','SELECT,INSERT,UPDATE,DELETE') or has_function_privilege(x,'schoolnet_private.r25_operational_open_guard(uuid,uuid,uuid,uuid,uuid)','EXECUTE')) then raise exception 'unsafe privilege';end if;n:=n+1;
 select md5(string_agg(to_jsonb(e)::text,'' order by e.id)) into after_hash from public.student_enrollments e;
 if before_hash is distinct from after_hash then raise exception 'registry modified';end if;n:=n+1;
 insert into r25_qa_results values(n,'Private opening guard: isolated rollback; not complete R25 activation qualification');
end $qa$;
select * from r25_qa_results;
rollback;
