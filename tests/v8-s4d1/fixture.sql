-- S4-D.1 disposable test database, only fictional IDs and classes.
\set ON_ERROR_STOP on
DO $$ BEGIN IF to_regclass('public.attendance_sessions') IS NOT NULL
THEN RAISE EXCEPTION 'S4D1_NOT_EMPTY_DATABASE'; END IF; END $$;
CREATE ROLE authenticated NOLOGIN;
CREATE ROLE anon NOLOGIN;
CREATE SCHEMA auth;
CREATE SCHEMA schoolnet_private;
GRANT USAGE ON SCHEMA schoolnet_private TO authenticated;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE
AS $$ SELECT nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
CREATE TABLE public.schoolnet_schools(id uuid PRIMARY KEY,status text NOT NULL);
CREATE TABLE public.schoolnet_school_memberships(
 user_id uuid,school_id uuid,member_role text,status text,revoked_at timestamptz);
CREATE FUNCTION schoolnet_private.is_school_admin_for(p_school_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog
AS $$ SELECT coalesce(EXISTS(
 SELECT 1 FROM public.schoolnet_school_memberships m
 JOIN public.schoolnet_schools s ON s.id=m.school_id
 WHERE m.user_id=auth.uid() AND m.school_id=p_school_id
 AND m.member_role='school_admin' AND m.status='active'
 AND s.status='active'
),false) $$;
CREATE TABLE public.classes(id uuid PRIMARY KEY,name text,school_id uuid,school_year_id uuid,learning_context text);
CREATE TABLE public.attendance_sessions(id uuid PRIMARY KEY,class_id uuid,session_date date,status text);
CREATE TABLE public.attendance_records(id uuid PRIMARY KEY,session_id uuid,status text);
INSERT INTO public.schoolnet_schools VALUES
 ('00000000-0000-4000-8000-000000000001','active'),
 ('00000000-0000-4000-8000-000000000002','active');
INSERT INTO public.schoolnet_school_memberships VALUES
 ('00000000-0000-4000-8000-000000000011','00000000-0000-4000-8000-000000000001','school_admin','active',NULL),
 ('00000000-0000-4000-8000-000000000012','00000000-0000-4000-8000-000000000002','school_admin','active',NULL),
 ('00000000-0000-4000-8000-000000000013','00000000-0000-4000-8000-000000000001','teacher','active',NULL);
INSERT INTO public.classes VALUES
 ('00000000-0000-4000-8000-000000000021','6e A','00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000030','school'),
 ('00000000-0000-4000-8000-000000000022','6e A','00000000-0000-4000-8000-000000000002','00000000-0000-4000-8000-000000000030','school'),
 ('00000000-0000-4000-8000-000000000023','Ancien cours libre','00000000-0000-4000-8000-000000000001',NULL,'free');
INSERT INTO public.attendance_sessions VALUES
 ('00000000-0000-4000-8000-000000000041','00000000-0000-4000-8000-000000000021','2026-11-27','closed'),
 ('00000000-0000-4000-8000-000000000042','00000000-0000-4000-8000-000000000021','2026-11-28','open'),
 ('00000000-0000-4000-8000-000000000043','00000000-0000-4000-8000-000000000021','2026-11-29','cancelled'),
 ('00000000-0000-4000-8000-000000000044','00000000-0000-4000-8000-000000000022','2026-11-29','closed'),
 ('00000000-0000-4000-8000-000000000045','00000000-0000-4000-8000-000000000023','2026-11-29','closed');
INSERT INTO public.attendance_records VALUES
 ('00000000-0000-4000-8000-000000000051','00000000-0000-4000-8000-000000000041','present'),
 ('00000000-0000-4000-8000-000000000052','00000000-0000-4000-8000-000000000041','absent'),
 ('00000000-0000-4000-8000-000000000053','00000000-0000-4000-8000-000000000042','present'),
 ('00000000-0000-4000-8000-000000000054','00000000-0000-4000-8000-000000000043','late'),
 ('00000000-0000-4000-8000-000000000055','00000000-0000-4000-8000-000000000044','late'),
 ('00000000-0000-4000-8000-000000000056','00000000-0000-4000-8000-000000000045','present');
\echo S4D1_SYNTHETIC_DATA_READY
