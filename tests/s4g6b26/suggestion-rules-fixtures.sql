-- Isolated test only. Exact candidate operates against minimal synthetic prior guards/sessions.
DO $roles$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='anon') THEN CREATE ROLE anon NOLOGIN;END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='authenticated') THEN CREATE ROLE authenticated NOLOGIN;END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='service_role') THEN CREATE ROLE service_role NOLOGIN;END IF;
END $roles$;
CREATE SCHEMA auth;
CREATE SCHEMA schoolnet_private;
REVOKE ALL ON SCHEMA schoolnet_private FROM PUBLIC,anon,authenticated,service_role;
GRANT USAGE ON SCHEMA schoolnet_private TO authenticated;
CREATE TABLE auth.users(id uuid PRIMARY KEY,banned_until timestamptz,deleted_at timestamptz);
CREATE TABLE auth.sessions(id uuid PRIMARY KEY,user_id uuid REFERENCES auth.users(id),not_after timestamptz);
INSERT INTO auth.users(id) VALUES('00000000-0000-4000-8000-000000000010'),('00000000-0000-4000-8000-000000000011');
INSERT INTO auth.sessions(id,user_id,not_after) VALUES
 ('00000000-0000-4000-8000-000000000020','00000000-0000-4000-8000-000000000010',now()+interval '1 hour'),
 ('00000000-0000-4000-8000-000000000021','00000000-0000-4000-8000-000000000011',now()+interval '1 hour'),
 ('00000000-0000-4000-8000-000000000022','00000000-0000-4000-8000-000000000010',now()-interval '1 hour');
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT NULLIF(current_setting('qa.actor',true),'')::uuid $$;
CREATE FUNCTION auth.jwt() RETURNS jsonb LANGUAGE sql STABLE AS $$ SELECT NULLIF(current_setting('qa.claims',true),'')::jsonb $$;
CREATE FUNCTION public.get_my_role() RETURNS text LANGUAGE sql STABLE AS $$ SELECT current_setting('qa.role',true) $$;
CREATE FUNCTION schoolnet_private.s4g6a_scope(uuid,uuid,uuid,uuid) RETURNS void LANGUAGE plpgsql STABLE AS $f$
BEGIN
 IF $1 IS DISTINCT FROM '00000000-0000-4000-8000-000000000001'::uuid OR $2 IS DISTINCT FROM '00000000-0000-4000-8000-000000000002'::uuid OR $3 IS DISTINCT FROM '00000000-0000-4000-8000-000000000003'::uuid OR $4 IS DISTINCT FROM '00000000-0000-4000-8000-000000000004'::uuid OR auth.uid() IS NULL OR auth.uid() NOT IN ('00000000-0000-4000-8000-000000000010'::uuid,'00000000-0000-4000-8000-000000000011'::uuid)
 THEN RAISE EXCEPTION 'SCOPE_DENIED' USING ERRCODE='42501';END IF;
END $f$;
CREATE FUNCTION schoolnet_private.s4g4_read_scope(uuid,uuid,uuid) RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT '00000000-0000-4000-8000-000000000005'::uuid $$;
CREATE FUNCTION schoolnet_private.s4g4b_has_grant(uuid,uuid,text) RETURNS boolean LANGUAGE sql STABLE AS $$
 SELECT current_setting('qa.grant',true)='yes' AND (($3='decide' AND $2='00000000-0000-4000-8000-000000000010'::uuid AND public.get_my_role()='school_admin') OR ($3='submit' AND $2='00000000-0000-4000-8000-000000000011'::uuid AND public.get_my_role()='teacher'))
$$;
CREATE FUNCTION schoolnet_private.s4g4b_case_read(uuid,uuid,uuid,uuid) RETURNS jsonb LANGUAGE sql STABLE AS $$
 SELECT jsonb_build_object('canDecide',schoolnet_private.s4g4b_has_grant($1,auth.uid(),'decide'),'canSubmit',schoolnet_private.s4g4b_has_grant($1,auth.uid(),'submit'))
$$;
CREATE FUNCTION schoolnet_private.s4d3k_immutable() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'IMMUTABLE' USING ERRCODE='42501';END $$;
