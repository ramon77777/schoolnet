-- Disposable PostgreSQL fixture: all IDs are fictitious. NEVER run on a hosted database.
\set ON_ERROR_STOP on
DO $$ BEGIN IF to_regclass('public.academic_subjects') IS NOT NULL THEN RAISE EXCEPTION 'REQUIRES_PRISTINE_DB'; END IF; END $$;
CREATE ROLE authenticated NOLOGIN;
CREATE ROLE anon NOLOGIN;
CREATE SCHEMA auth;
GRANT USAGE ON SCHEMA auth TO authenticated,anon;
CREATE TABLE auth.users(id uuid PRIMARY KEY);
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
GRANT EXECUTE ON FUNCTION auth.uid() TO authenticated,anon;
CREATE SCHEMA schoolnet_private;
GRANT USAGE ON SCHEMA schoolnet_private TO authenticated;
CREATE TABLE public.profiles(id uuid PRIMARY KEY REFERENCES auth.users(id), role text NOT NULL);
CREATE FUNCTION public.get_my_role() RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$ SELECT role FROM public.profiles WHERE id=auth.uid() $$;
CREATE FUNCTION public.is_admin() RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$ SELECT coalesce(public.get_my_role()='admin',false) $$;
GRANT EXECUTE ON FUNCTION public.is_admin(),public.get_my_role() TO authenticated;
CREATE TABLE public.schoolnet_schools(id uuid PRIMARY KEY,status text NOT NULL);
CREATE TABLE public.schoolnet_school_memberships(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),school_id uuid REFERENCES public.schoolnet_schools(id),user_id uuid REFERENCES public.profiles(id),member_role text,status text,revoked_at timestamptz);
ALTER TABLE public.schoolnet_school_memberships ENABLE ROW LEVEL SECURITY;
GRANT SELECT ON public.schoolnet_school_memberships TO authenticated;
CREATE POLICY membership_self ON public.schoolnet_school_memberships FOR SELECT TO authenticated USING (user_id=auth.uid());
-- Production also grants authenticated SELECT on schools under tenant RLS.
ALTER TABLE public.schoolnet_schools ENABLE ROW LEVEL SECURITY;
GRANT SELECT ON public.schoolnet_schools TO authenticated;
CREATE POLICY schoolnet_schools_select ON public.schoolnet_schools
FOR SELECT TO authenticated
USING (
  public.is_admin()
  OR EXISTS (SELECT 1 FROM public.schoolnet_school_memberships own
    WHERE own.school_id=schoolnet_schools.id
      AND own.user_id=auth.uid() AND own.status='active'
      AND own.revoked_at IS NULL)
);
CREATE FUNCTION schoolnet_private.is_school_admin_for(p_school_id uuid) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT coalesce(EXISTS(SELECT 1 FROM public.schoolnet_school_memberships m JOIN public.schoolnet_schools s ON s.id=m.school_id
 JOIN public.profiles p ON p.id=m.user_id WHERE m.user_id=auth.uid() AND m.school_id=p_school_id
 AND m.member_role='school_admin' AND m.status='active' AND m.revoked_at IS NULL AND s.status='active' AND p.role='school_admin'),false) $$;
GRANT EXECUTE ON FUNCTION schoolnet_private.is_school_admin_for(uuid) TO authenticated;
CREATE TABLE public.academic_subjects(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),code text NOT NULL,name text NOT NULL,is_active boolean NOT NULL DEFAULT true,sort_order int NOT NULL DEFAULT 0,created_by uuid REFERENCES auth.users(id),updated_by uuid REFERENCES auth.users(id),created_at timestamptz NOT NULL DEFAULT now(),updated_at timestamptz NOT NULL DEFAULT now(),CONSTRAINT academic_subjects_code_key UNIQUE(code),CONSTRAINT academic_subjects_code_not_blank CHECK(btrim(code)<>''),CONSTRAINT academic_subjects_name_not_blank CHECK(btrim(name)<>'')); 
ALTER TABLE public.academic_subjects ENABLE ROW LEVEL SECURITY;
GRANT SELECT,INSERT,UPDATE,DELETE ON public.academic_subjects TO authenticated;
CREATE POLICY academic_subjects_admin_all ON public.academic_subjects FOR ALL TO authenticated USING(public.is_admin()) WITH CHECK(public.is_admin());
CREATE POLICY academic_subjects_read_authenticated ON public.academic_subjects FOR SELECT TO authenticated USING(true);
CREATE TABLE public.school_years(id uuid PRIMARY KEY);
CREATE TABLE public.classes(id uuid PRIMARY KEY,school_id uuid REFERENCES public.schoolnet_schools(id),school_year_id uuid REFERENCES public.school_years(id),learning_context text);
CREATE TABLE schoolnet_private.school_grading_periods(id uuid PRIMARY KEY,school_id uuid REFERENCES public.schoolnet_schools(id));
CREATE TABLE schoolnet_private.school_official_curricula(id uuid PRIMARY KEY,school_id uuid REFERENCES public.schoolnet_schools(id));
CREATE TABLE schoolnet_private.school_official_curriculum_subjects(curriculum_id uuid REFERENCES schoolnet_private.school_official_curricula(id),subject_id uuid REFERENCES public.academic_subjects(id),PRIMARY KEY(curriculum_id,subject_id));
CREATE TABLE schoolnet_private.school_period_subject_coefficients(period_id uuid REFERENCES schoolnet_private.school_grading_periods(id),class_id uuid REFERENCES public.classes(id),subject_id uuid REFERENCES public.academic_subjects(id),PRIMARY KEY(period_id,class_id,subject_id));
CREATE TABLE public.schoolnet_school_teacher_subject_assignments(id uuid PRIMARY KEY,school_id uuid REFERENCES public.schoolnet_schools(id),subject_id uuid REFERENCES public.academic_subjects(id));
CREATE TABLE public.schoolnet_school_assignment_events(id uuid PRIMARY KEY,school_id uuid REFERENCES public.schoolnet_schools(id),subject_id uuid REFERENCES public.academic_subjects(id));
CREATE TABLE schoolnet_private.school_teacher_coefficient_events(id uuid PRIMARY KEY,school_id uuid REFERENCES public.schoolnet_schools(id),subject_id uuid REFERENCES public.academic_subjects(id));
CREATE TABLE schoolnet_private.school_course_links(id uuid PRIMARY KEY,school_id uuid REFERENCES public.schoolnet_schools(id),subject_id uuid REFERENCES public.academic_subjects(id));
CREATE TABLE public.class_subject_settings(id uuid PRIMARY KEY,class_id uuid REFERENCES public.classes(id),subject_id uuid REFERENCES public.academic_subjects(id));
CREATE TABLE public.courses(id uuid PRIMARY KEY,class_id uuid REFERENCES public.classes(id));
CREATE TABLE public.course_subjects(course_id uuid REFERENCES public.courses(id),subject_id uuid REFERENCES public.academic_subjects(id),PRIMARY KEY(course_id,subject_id));
INSERT INTO auth.users(id) SELECT ('00000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid FROM generate_series(1,5) n;
INSERT INTO public.profiles(id,role) VALUES ('00000000-0000-4000-8000-000000000001','school_admin'),('00000000-0000-4000-8000-000000000002','school_admin'),('00000000-0000-4000-8000-000000000003','teacher'),('00000000-0000-4000-8000-000000000004','student'),('00000000-0000-4000-8000-000000000005','admin');
INSERT INTO public.schoolnet_schools(id,status) VALUES ('00000000-0000-4000-8000-000000000010','active'),('00000000-0000-4000-8000-000000000011','active');
INSERT INTO public.schoolnet_school_memberships(school_id,user_id,member_role,status) VALUES
 ('00000000-0000-4000-8000-000000000010','00000000-0000-4000-8000-000000000001','school_admin','active'),
 ('00000000-0000-4000-8000-000000000011','00000000-0000-4000-8000-000000000002','school_admin','active'),
 ('00000000-0000-4000-8000-000000000010','00000000-0000-4000-8000-000000000003','teacher','active'),
 ('00000000-0000-4000-8000-000000000010','00000000-0000-4000-8000-000000000004','student','active');
INSERT INTO public.academic_subjects(id,code,name,created_by,updated_by) VALUES ('00000000-0000-4000-8000-000000000050','MATH','Mathématiques','00000000-0000-4000-8000-000000000005','00000000-0000-4000-8000-000000000005');
INSERT INTO public.school_years(id) VALUES('00000000-0000-4000-8000-000000000020');
INSERT INTO public.classes(id,school_id,school_year_id,learning_context) VALUES
 ('00000000-0000-4000-8000-000000000030','00000000-0000-4000-8000-000000000010','00000000-0000-4000-8000-000000000020','school'),
 ('00000000-0000-4000-8000-000000000031','00000000-0000-4000-8000-000000000011','00000000-0000-4000-8000-000000000020','school');
INSERT INTO schoolnet_private.school_grading_periods(id,school_id) VALUES ('00000000-0000-4000-8000-000000000040','00000000-0000-4000-8000-000000000010'),('00000000-0000-4000-8000-000000000041','00000000-0000-4000-8000-000000000011');
INSERT INTO schoolnet_private.school_official_curricula(id,school_id) VALUES ('00000000-0000-4000-8000-000000000070','00000000-0000-4000-8000-000000000010'),('00000000-0000-4000-8000-000000000071','00000000-0000-4000-8000-000000000011');
INSERT INTO public.courses(id,class_id) VALUES ('00000000-0000-4000-8000-000000000080','00000000-0000-4000-8000-000000000030'),('00000000-0000-4000-8000-000000000081','00000000-0000-4000-8000-000000000031');
\echo C3C_LOCAL_FIXTURE_READY