-- Separate ACL hardening candidate, never automatic. Explicit approval required:
-- remove implicit public schema usage only for future/new roles, keep all current
-- non-system roles' effective existing rights (except the new gateway).
BEGIN;
SET LOCAL lock_timeout='3s';
SET LOCAL statement_timeout='30s';
DO $isolate$
DECLARE r record;
BEGIN
 IF current_setting('schoolnet.lot5d_acl_authorization',true) IS DISTINCT FROM 'reviewed-acl-v1'
 OR current_database() NOT IN ('postgres','schoolnet_lot5d_recovery_ci') OR current_user<>'postgres'
 OR NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='lot5d_recovery_gateway' AND NOT rolcanlogin)
 OR NOT EXISTS(SELECT 1 FROM aclexplode((SELECT nspacl FROM pg_namespace WHERE nspname='public')) WHERE grantee=0 AND privilege_type='USAGE')
 OR EXISTS(SELECT 1 FROM pg_auth_members WHERE member=(SELECT oid FROM pg_roles WHERE rolname='lot5d_recovery_gateway'))
 THEN RAISE EXCEPTION 'Preflight isolation ou accord manquant'; END IF;
 -- Preserve every existing non-system role that previously used the schema.
 FOR r IN SELECT oid,rolname FROM pg_roles WHERE rolname NOT LIKE 'pg_%'
   AND rolname<>'lot5d_recovery_gateway' AND has_schema_privilege(oid,'public','USAGE')
   AND NOT EXISTS(SELECT 1 FROM aclexplode((SELECT nspacl FROM pg_namespace WHERE nspname='public')) a WHERE a.grantee=pg_roles.oid AND a.privilege_type='USAGE')
 LOOP EXECUTE format('GRANT USAGE ON SCHEMA public TO %I',r.rolname); END LOOP;
 REVOKE USAGE ON SCHEMA public FROM PUBLIC;
 IF has_schema_privilege('lot5d_recovery_gateway','public','USAGE')
 OR EXISTS(SELECT 1 FROM pg_namespace WHERE nspname NOT IN ('pg_catalog','information_schema','schoolnet_private') AND nspname NOT LIKE 'pg_%' AND has_schema_privilege('lot5d_recovery_gateway',oid,'USAGE'))
 OR EXISTS(SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='schoolnet_private'
  AND p.proname<>'recover_lot5d_release' AND has_function_privilege('lot5d_recovery_gateway',p.oid,'EXECUTE'))
 THEN RAISE EXCEPTION 'Passerelle encore trop privilégiée : schémas % ; fonctions privées %',
 (SELECT string_agg(nspname,',') FROM pg_namespace WHERE nspname NOT IN ('pg_catalog','information_schema','schoolnet_private') AND nspname NOT LIKE 'pg_%' AND has_schema_privilege('lot5d_recovery_gateway',oid,'USAGE')),
 (SELECT string_agg(p.proname,',') FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='schoolnet_private' AND p.proname<>'recover_lot5d_release' AND has_function_privilege('lot5d_recovery_gateway',p.oid,'EXECUTE'));
 END IF;
END $isolate$;
COMMIT;
