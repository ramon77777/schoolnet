-- Disposable test sentinels only: no real R25 data, no operating scope.
\set ON_ERROR_STOP on
BEGIN;
DO $$ BEGIN
 IF current_database()<>'schoolnet_lot5d_recovery_ci' THEN RAISE EXCEPTION 'Recette jetable requise'; END IF;
END $$;
-- Model an already accessible R25-style API and a restricted private helper.
CREATE FUNCTION public.r25_lot5d_ci_public_probe() RETURNS boolean LANGUAGE sql SECURITY INVOKER AS $$ SELECT true $$;
REVOKE ALL ON FUNCTION public.r25_lot5d_ci_public_probe() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.r25_lot5d_ci_public_probe() TO authenticated;
CREATE FUNCTION schoolnet_private.r25_lot5d_ci_private_probe() RETURNS boolean LANGUAGE sql SECURITY INVOKER AS $$ SELECT true $$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_lot5d_ci_private_probe() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION schoolnet_private.r25_lot5d_ci_private_probe() TO service_role;
CREATE TABLE schoolnet_private.lot5d_ci_v9_acl_before AS
 SELECT (SELECT proacl::text FROM pg_proc WHERE oid='public.r25_lot5d_ci_public_probe()'::regprocedure) AS public_acl,
        (SELECT proacl::text FROM pg_proc WHERE oid='schoolnet_private.r25_lot5d_ci_private_probe()'::regprocedure) AS private_acl,
        has_schema_privilege('authenticated','public','USAGE') AS auth_usage,
        has_schema_privilege('service_role','schoolnet_private','USAGE') AS service_usage;
COMMIT;
