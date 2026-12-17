-- CI fixture ONLY, never hosted. Run before stripping fixture postgres superuser.
DO $$ BEGIN
 IF current_database()<>'schoolnet_lot5d_recovery_ci' OR current_user<>'postgres' THEN RAISE EXCEPTION 'Fixture only'; END IF;
END $$;
CREATE ROLE supabase_auth_admin NOLOGIN NOINHERIT;
CREATE ROLE supabase_storage_admin NOLOGIN NOINHERIT;
ALTER SCHEMA auth OWNER TO supabase_auth_admin;
ALTER TABLE auth.sessions OWNER TO supabase_auth_admin;
ALTER FUNCTION auth.uid() OWNER TO supabase_auth_admin;
REVOKE ALL ON SCHEMA auth FROM PUBLIC;
GRANT USAGE ON SCHEMA auth TO postgres,anon,authenticated,service_role;
GRANT ALL ON auth.sessions TO postgres;
ALTER TABLE storage.objects OWNER TO supabase_storage_admin;
GRANT USAGE ON SCHEMA storage TO supabase_storage_admin;
GRANT ALL ON storage.objects TO postgres;
-- The Storage and Auth services use postgres in this disposable harness.
GRANT anon,authenticated,service_role TO postgres WITH SET TRUE;
-- The 19-table browser reconstruction did not reproduce every ACL on the
-- private helper functions. Match catalog results from actual production.
REVOKE ALL ON FUNCTION schoolnet_private.is_active_school_member(uuid),schoolnet_private.is_school_admin_for(uuid),
 schoolnet_private.validate_s3c_assignment(),schoolnet_private.validate_school_membership() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION schoolnet_private.is_active_school_member(uuid),schoolnet_private.is_school_admin_for(uuid) TO authenticated;
ALTER ROLE postgres NOSUPERUSER BYPASSRLS CREATEROLE;
