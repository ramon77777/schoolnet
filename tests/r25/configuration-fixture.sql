-- Synthetic fixture for disconnected PostgreSQL only. No production identifiers.
CREATE ROLE anon NOLOGIN;
CREATE ROLE authenticated NOLOGIN;
CREATE ROLE service_role NOLOGIN BYPASSRLS;
CREATE SCHEMA auth;
CREATE SCHEMA schoolnet_private;
GRANT USAGE ON SCHEMA auth,schoolnet_private TO authenticated,anon,service_role;
CREATE TABLE auth.users(id uuid PRIMARY KEY, deleted_at timestamptz,banned_until timestamptz,email_confirmed_at timestamptz,is_anonymous boolean DEFAULT false);
CREATE TABLE auth.sessions(id uuid PRIMARY KEY,user_id uuid REFERENCES auth.users(id),not_after timestamptz);
CREATE FUNCTION auth.jwt() RETURNS jsonb LANGUAGE sql STABLE AS $$ SELECT coalesce(nullif(current_setting('request.jwt.claims',true),''),'{}')::jsonb $$;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT nullif(auth.jwt()->>'sub','')::uuid $$;
CREATE TABLE public.profiles(id uuid PRIMARY KEY REFERENCES auth.users(id),role text NOT NULL);
CREATE TABLE public.schoolnet_schools(id uuid PRIMARY KEY,status text NOT NULL);
CREATE TABLE public.schoolnet_school_memberships(id uuid PRIMARY KEY,school_id uuid REFERENCES public.schoolnet_schools(id),user_id uuid REFERENCES public.profiles(id),member_role text,status text,revoked_at timestamptz);
-- Simulate default API grants and ensure candidate explicitly removes them.
ALTER DEFAULT PRIVILEGES IN SCHEMA public,schoolnet_private GRANT EXECUTE ON FUNCTIONS TO anon,authenticated,service_role;
ALTER DEFAULT PRIVILEGES IN SCHEMA schoolnet_private GRANT ALL ON TABLES TO anon,authenticated,service_role;
INSERT INTO public.schoolnet_schools VALUES
 ('10000000-0000-4000-8000-000000000001','active'),('10000000-0000-4000-8000-000000000002','active'),('10000000-0000-4000-8000-000000000003','inactive');
INSERT INTO auth.users(id,email_confirmed_at) SELECT ('20000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid,clock_timestamp() FROM generate_series(1,7) n;
INSERT INTO auth.sessions SELECT ('30000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid,('20000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid,clock_timestamp()+interval '1 hour' FROM generate_series(1,7) n;
INSERT INTO public.profiles SELECT ('20000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid,CASE n WHEN 1 THEN 'admin' WHEN 2 THEN 'school_admin' WHEN 3 THEN 'school_admin' WHEN 4 THEN 'parent' WHEN 5 THEN 'student' WHEN 6 THEN 'teacher' ELSE 'school_admin' END FROM generate_series(1,7) n;
INSERT INTO public.schoolnet_school_memberships VALUES
 (gen_random_uuid(),'10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000002','school_admin','active',NULL),
 (gen_random_uuid(),'10000000-0000-4000-8000-000000000002','20000000-0000-4000-8000-000000000003','school_admin','active',NULL),
 (gen_random_uuid(),'10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000007','school_admin','active',clock_timestamp());
