-- Disposable PostgreSQL 17 only. No live IDs, keys or student data.
\set ON_ERROR_STOP on
DO $$ BEGIN
  IF current_database() <> 's4d1_family_ci' OR to_regclass('public.profiles') IS NOT NULL THEN
    RAISE EXCEPTION 'S4D1_CI_EMPTY_DATABASE_REQUIRED';
  END IF;
END $$;
CREATE ROLE anon NOLOGIN;
CREATE ROLE authenticated NOLOGIN;
CREATE ROLE service_role NOLOGIN;
CREATE SCHEMA auth;
CREATE SCHEMA schoolnet_private;
CREATE SCHEMA qa;
GRANT USAGE ON SCHEMA auth,schoolnet_private,qa TO authenticated;
CREATE FUNCTION qa.id(text) RETURNS uuid LANGUAGE sql IMMUTABLE AS $$ SELECT md5($1)::uuid $$;
CREATE FUNCTION qa.ok(boolean,text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
 IF $1 IS DISTINCT FROM true THEN RAISE EXCEPTION 'FAILED %', $2; END IF;
 RAISE NOTICE 'PASS %', $2;
END $$;
CREATE FUNCTION qa.actor(text) RETURNS void LANGUAGE sql AS $$
 SELECT set_config('request.jwt.claim.sub',coalesce(qa.id($1)::text,''),false);
$$;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$
 SELECT nullif(current_setting('request.jwt.claim.sub',true),'')::uuid;
$$;
CREATE FUNCTION schoolnet_private.c3c_catalog_admin(uuid) RETURNS boolean LANGUAGE sql STABLE AS $$ SELECT false $$;
CREATE TYPE public.user_role AS ENUM ('admin','school_admin','student','teacher','parent');
CREATE TYPE public.notification_type AS ENUM ('info','success','warning','error');
CREATE TYPE public.attendance_justification_status AS ENUM ('pending','approved','rejected');
CREATE TABLE public.profiles(id uuid PRIMARY KEY,role public.user_role,full_name text,avatar_url text);
CREATE TABLE public.parent_links(parent_id uuid,student_id uuid,PRIMARY KEY(parent_id,student_id));
CREATE TABLE public.schoolnet_schools(id uuid PRIMARY KEY,name text,status text);
CREATE TABLE public.school_years(id uuid PRIMARY KEY,name text,is_current bool,starts_on date,ends_on date);
CREATE TABLE public.classes(id uuid PRIMARY KEY,name text,school_id uuid,school_year_id uuid,learning_context text,level_id bigint);
CREATE TABLE public.courses(id uuid PRIMARY KEY,title text,class_id uuid,status text,join_code text);
CREATE TABLE public.schoolnet_school_memberships(school_id uuid,user_id uuid,member_role text,status text,revoked_at timestamptz);
CREATE TABLE public.schoolnet_school_student_class_assignments(school_id uuid,school_year_id uuid,class_id uuid,student_id uuid,status text,revoked_at timestamptz);
CREATE TABLE public.schoolnet_school_teacher_subject_assignments(id uuid,school_id uuid,school_year_id uuid,class_id uuid,teacher_id uuid,subject_id uuid,status text,revoked_at timestamptz);
CREATE TABLE schoolnet_private.school_course_links(course_id uuid,school_id uuid,school_year_id uuid,class_id uuid,teacher_id uuid,subject_id uuid,teacher_assignment_id uuid,status text,revoked_at timestamptz);
CREATE TABLE public.attendance_sessions(id uuid PRIMARY KEY,class_id uuid,course_id uuid,teacher_id uuid,status text,session_date date,starts_at time,ends_at time,created_by uuid,closed_by uuid,closed_at timestamptz);
CREATE TABLE public.attendance_records(id uuid PRIMARY KEY,session_id uuid,student_id uuid,status text,marked_by uuid,minutes_late integer,arrival_time time,marked_at timestamptz,UNIQUE(session_id,student_id));
CREATE TABLE public.attendance_justifications(id uuid PRIMARY KEY,attendance_record_id uuid UNIQUE REFERENCES public.attendance_records(id),submitted_by uuid,reason text,status public.attendance_justification_status,reviewed_by uuid,reviewed_at timestamptz,review_note text);
CREATE TABLE public.notifications(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),user_id uuid REFERENCES public.profiles(id),title text,body text,type public.notification_type,is_read bool,event_key text,related_id uuid,action_url text CHECK (action_url ~ '^/app(/|$)'));
CREATE UNIQUE INDEX idx_notifications_event_unique ON public.notifications(user_id,event_key,related_id) WHERE event_key IS NOT NULL AND related_id IS NOT NULL;
ALTER TABLE public.attendance_sessions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.attendance_records ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.attendance_justifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;
CREATE POLICY read_own ON public.notifications FOR SELECT TO authenticated USING(user_id=auth.uid());
CREATE POLICY existing_insert ON public.attendance_justifications FOR INSERT TO authenticated WITH CHECK(submitted_by=auth.uid());
CREATE POLICY existing_update ON public.attendance_justifications FOR UPDATE TO authenticated USING(true) WITH CHECK(true);
GRANT SELECT ON public.attendance_sessions,public.attendance_records,public.attendance_justifications,public.notifications TO authenticated;
GRANT INSERT,UPDATE ON public.attendance_justifications TO authenticated;
INSERT INTO public.profiles(id,role)
 SELECT qa.id(k),r::public.user_role FROM (VALUES ('p','parent'),('p2','parent'),('stranger','parent'),('s','student'),('s2','student'),('teacher','teacher'),('other','teacher'),('admin','school_admin')) t(k,r);
INSERT INTO public.parent_links VALUES (qa.id('p'),qa.id('s')),(qa.id('p2'),qa.id('s')),(qa.id('stranger'),qa.id('s2'));
INSERT INTO public.schoolnet_schools VALUES (qa.id('school'),'A','active'),(qa.id('school2'),'B','active');
INSERT INTO public.school_years VALUES (qa.id('year'),'2026-2027',true,'2026-09-01','2027-07-31'),(qa.id('old'),'2025-2026',false,'2025-09-01','2026-07-31');
INSERT INTO public.classes VALUES
 (qa.id('c'),'6e A',qa.id('school'),qa.id('year'),'school',1),
 (qa.id('other-c'),'Other',qa.id('school2'),qa.id('year'),'school',1),
 (qa.id('old-c'),'Ancienne',qa.id('school'),qa.id('old'),'school',1),
 (qa.id('legacy'),'V1',null,qa.id('old'),'legacy_unclassified',1);
INSERT INTO public.courses VALUES (qa.id('fr'),'Français – 6e A',null,'active','SECRET'),(qa.id('elsewhere'),'Interdit',null,'active','SECRET');
INSERT INTO public.schoolnet_school_memberships SELECT qa.id('school'),id,role::text,'active',null FROM public.profiles WHERE role IN ('student','teacher');
INSERT INTO public.schoolnet_school_student_class_assignments VALUES
 (qa.id('school'),qa.id('year'),qa.id('c'),qa.id('s'),'active',null),
 (qa.id('school'),qa.id('old'),qa.id('old-c'),qa.id('s'),'active',null);
INSERT INTO public.schoolnet_school_teacher_subject_assignments VALUES
 (qa.id('assignment'),qa.id('school'),qa.id('year'),qa.id('c'),qa.id('teacher'),qa.id('subject'),'active',null);
INSERT INTO schoolnet_private.school_course_links VALUES
 (qa.id('fr'),qa.id('school'),qa.id('year'),qa.id('c'),qa.id('teacher'),qa.id('subject'),qa.id('assignment'),'active',null),
 (qa.id('elsewhere'),qa.id('school2'),qa.id('year'),qa.id('other-c'),qa.id('teacher'),qa.id('subject'),qa.id('assignment'),'active',null);
INSERT INTO public.attendance_sessions(id,class_id,course_id,teacher_id,status)
 SELECT qa.id(k),qa.id(c),qa.id(co),qa.id('teacher'),st FROM (VALUES
 ('one','c','fr','closed'),('two','c','fr','closed'),('three','c','fr','closed'),
 ('four','c','fr','closed'),('five','c','fr','closed'),('open','c','fr','open'),
 ('mismatch','c','elsewhere','closed'),('old','old-c','fr','closed'),('legacy','legacy','fr','closed')
 ) t(k,c,co,st);
INSERT INTO public.attendance_records(id,session_id,student_id,status)
 SELECT qa.id('r-'||k),qa.id(k),qa.id('s'),CASE WHEN k='two' THEN 'absent' ELSE 'late' END
 FROM unnest(ARRAY['one','two','three','four','five','open','mismatch','old','legacy']) k;
INSERT INTO public.attendance_records(id,session_id,student_id,status) VALUES(qa.id('not-mine'),qa.id('one'),qa.id('s2'),'late');
INSERT INTO public.attendance_justifications(id,attendance_record_id,submitted_by,reason,status) VALUES
 (qa.id('initial'),qa.id('r-old'),qa.id('p'),'historical','approved');
-- Exercise the actual shipped V2 authorization helpers, policies and guards.
\ir ../../../supabase/migrations/20261201115636_schoolnet_v8_s4d1_teacher_official_attendance.sql
