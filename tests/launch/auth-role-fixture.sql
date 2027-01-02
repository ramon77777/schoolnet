-- Only the new disposable GitHub Actions database. No hosted database.
DO $$ BEGIN
 IF current_database()<>'schoolnet_launch_fixture_ci' THEN RAISE EXCEPTION 'Base de recette jetable uniquement'; END IF;
END $$;
CREATE OR REPLACE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$
 SELECT (nullif(current_setting('request.jwt.claims',true),'')::jsonb->>'sub')::uuid
$$;
CREATE TABLE public.profiles(
 id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
 role text NOT NULL CHECK(role IN ('admin','school_admin','teacher','student','parent')),
 full_name text NOT NULL
);
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.profiles FROM PUBLIC,anon,authenticated;
GRANT SELECT ON public.profiles TO authenticated;
GRANT USAGE ON SCHEMA auth TO authenticated;
CREATE POLICY profile_self ON public.profiles FOR SELECT TO authenticated USING(id=auth.uid());
