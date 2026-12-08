-- Fresh disposable database only. No actual accounts, data or JWTs.
DO $roles$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='anon') THEN CREATE ROLE anon NOLOGIN;END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='authenticated') THEN CREATE ROLE authenticated NOLOGIN;END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='service_role') THEN CREATE ROLE service_role NOLOGIN;END IF;
END $roles$;
CREATE SCHEMA auth;
CREATE SCHEMA storage;
CREATE SCHEMA schoolnet_private;
REVOKE ALL ON SCHEMA schoolnet_private FROM PUBLIC,anon,authenticated,service_role;
GRANT USAGE ON SCHEMA schoolnet_private TO authenticated;
CREATE TABLE auth.users(id uuid PRIMARY KEY,banned_until timestamptz,deleted_at timestamptz);
CREATE TABLE auth.sessions(id uuid PRIMARY KEY,user_id uuid REFERENCES auth.users(id),not_after timestamptz);
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $f$ SELECT NULLIF(current_setting('qa.actor',true),'')::uuid $f$;
CREATE FUNCTION auth.jwt() RETURNS jsonb LANGUAGE sql STABLE AS $f$ SELECT NULLIF(current_setting('qa.claims',true),'')::jsonb $f$;
CREATE TABLE public.schoolnet_schools(id uuid PRIMARY KEY,code text,name text,status text);
CREATE TABLE public.school_years(id uuid PRIMARY KEY);
CREATE TABLE public.profiles(id uuid PRIMARY KEY,role text);
CREATE TABLE public.classes(id uuid PRIMARY KEY,school_id uuid REFERENCES public.schoolnet_schools(id),school_year_id uuid REFERENCES public.school_years(id),name text,learning_context text);
CREATE TABLE schoolnet_private.school_grading_periods(id uuid PRIMARY KEY,school_id uuid REFERENCES public.schoolnet_schools(id),school_year_id uuid REFERENCES public.school_years(id),code text);
CREATE TABLE public.schoolnet_school_memberships(id uuid PRIMARY KEY,school_id uuid,user_id uuid,member_role text,status text,assigned_at timestamptz,revoked_at timestamptz);
CREATE TABLE public.schoolnet_school_student_class_assignments(id uuid PRIMARY KEY,school_id uuid,class_id uuid,school_year_id uuid,student_id uuid,status text,revoked_at timestamptz);
CREATE TABLE public.academic_subjects(id uuid PRIMARY KEY,school_id uuid,is_active boolean);
CREATE TABLE public.schoolnet_school_teacher_subject_assignments(id uuid PRIMARY KEY,school_id uuid,class_id uuid,school_year_id uuid,teacher_id uuid,subject_id uuid,status text,assigned_at timestamptz,revoked_at timestamptz);
CREATE TABLE storage.buckets(id text PRIMARY KEY,public boolean);
CREATE TABLE storage.objects(id uuid PRIMARY KEY,bucket_id text REFERENCES storage.buckets(id),name text,version text,updated_at timestamptz,metadata jsonb,archived_at timestamptz,is_delete_marker boolean,UNIQUE(bucket_id,name));
