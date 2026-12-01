-- SCHOOLNET V8 R2: ONLY on two empty PostgreSQL 17 CI instances.
-- Artificial auth.uid() test shim; never install on Supabase principal.
CREATE ROLE anon NOLOGIN;
CREATE ROLE authenticated NOLOGIN;
CREATE ROLE service_role NOLOGIN;
CREATE SCHEMA auth;
CREATE TABLE auth.users (id uuid PRIMARY KEY);
CREATE FUNCTION auth.uid() RETURNS uuid
LANGUAGE sql STABLE SET search_path=pg_catalog
AS $uid$
  SELECT NULLIF(current_setting('request.jwt.claim.sub',true),'')::uuid;
$uid$;
