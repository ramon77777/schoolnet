-- Disposable PostgreSQL baseline only; do not run against a hosted database.
CREATE ROLE anon NOLOGIN;
CREATE ROLE authenticated NOLOGIN;
CREATE ROLE service_role NOLOGIN BYPASSRLS;
CREATE SCHEMA auth;
CREATE SCHEMA schoolnet_private;
GRANT USAGE ON SCHEMA auth,public TO authenticated,anon;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT nullif(current_setting('request.jwt.claim.sub', true),'')::uuid $$;
CREATE TABLE auth.users(id uuid PRIMARY KEY,email text,email_confirmed_at timestamptz,created_at timestamptz DEFAULT now());
CREATE TYPE public.user_role AS ENUM ('admin','teacher','student','parent','school_admin');
CREATE TABLE public.profiles(id uuid PRIMARY KEY,role public.user_role NOT NULL);
CREATE FUNCTION public.get_my_role() RETURNS public.user_role LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$ SELECT p.role FROM public.profiles p WHERE p.id=auth.uid() $$;
CREATE FUNCTION public.is_admin() RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$ SELECT coalesce(public.get_my_role()='admin',false) $$;
CREATE TABLE public.levels(id bigint PRIMARY KEY,name text NOT NULL,order_index integer NOT NULL);
CREATE TABLE public.school_years(id uuid PRIMARY KEY,name text NOT NULL,starts_on date NOT NULL,is_current boolean NOT NULL);
ALTER TABLE public.school_years ENABLE ROW LEVEL SECURITY;
GRANT SELECT ON public.levels,public.school_years TO authenticated;
CREATE POLICY school_years_select_authenticated ON public.school_years FOR SELECT TO authenticated USING (coalesce(public.get_my_role()::text<>'school_admin',false));
CREATE TABLE public.classes (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),level_id bigint NOT NULL REFERENCES public.levels(id),
 name text NOT NULL,school_year text NOT NULL,school_year_id uuid REFERENCES public.school_years(id),
 CONSTRAINT classes_unique_per_year UNIQUE(level_id,name,school_year)
);
CREATE UNIQUE INDEX idx_classes_unique_name_school_year_id ON public.classes(lower(name),school_year_id) WHERE school_year_id IS NOT NULL;
ALTER TABLE public.classes ENABLE ROW LEVEL SECURITY;
GRANT SELECT,INSERT,UPDATE,DELETE ON public.classes TO authenticated;
CREATE POLICY classes_admin_write ON public.classes FOR ALL TO authenticated USING(public.is_admin()) WITH CHECK(public.is_admin());
CREATE POLICY classes_select_authenticated ON public.classes FOR SELECT TO authenticated USING(coalesce(public.get_my_role()::text<>'school_admin',false));
CREATE POLICY classes_select_teacher_classes_for_owned_assessments ON public.classes FOR SELECT TO authenticated USING (coalesce(public.get_my_role()::text<>'school_admin',false) AND false);
INSERT INTO public.levels VALUES(1,'6e',1),(2,'5e',2);
INSERT INTO public.school_years VALUES('90000000-0000-0000-0000-000000000001','2026-2027','2026-09-01',true);
INSERT INTO public.classes(level_id,name,school_year,school_year_id) VALUES(1,'Legacy 6e','2026-2027','90000000-0000-0000-0000-000000000001');
