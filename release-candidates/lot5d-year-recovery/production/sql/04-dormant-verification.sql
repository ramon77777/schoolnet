-- Read only after 01/02/03 have been separately authorised.
-- No mandate or login activation. All listed expected results must hold.
SELECT
 (SELECT NOT rolcanlogin AND NOT rolsuper AND NOT rolbypassrls AND NOT rolcreaterole FROM pg_roles WHERE rolname='lot5d_recovery_gateway') AS gateway_closed,
 (SELECT NOT rolcanlogin AND NOT rolsuper AND NOT rolbypassrls AND NOT rolcreaterole FROM pg_roles WHERE rolname='lot5d_recovery_owner') AS owner_limited,
 NOT has_schema_privilege('lot5d_recovery_gateway','public','USAGE') AS gateway_no_public,
 NOT has_schema_privilege('lot5d_recovery_owner','auth','USAGE') AS owner_no_auth,
 NOT has_table_privilege('lot5d_recovery_owner','auth.sessions','SELECT') AS owner_no_auth_table,
 NOT has_table_privilege('lot5d_recovery_gateway','public.student_enrollments','SELECT') AS gateway_no_data,
 NOT EXISTS(SELECT 1 FROM pg_namespace WHERE nspname NOT IN ('pg_catalog','information_schema','schoolnet_private') AND nspname NOT LIKE 'pg_%' AND has_schema_privilege('lot5d_recovery_gateway',oid,'USAGE')) AS gateway_no_other_schema,
 schoolnet_private.lot5d_storage_guard_ready() AS storage_ready,
 (SELECT count(*) FROM schoolnet_private.lot5d_release_mandate) AS mandates,
 (SELECT count(*) FROM schoolnet_private.lot5d_recovery_receipts) AS receipts,
 (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='schoolnet_private' AND p.proname LIKE '%lot5d%' AND
 (has_function_privilege('anon',p.oid,'EXECUTE') OR has_function_privilege('authenticated',p.oid,'EXECUTE') OR has_function_privilege('service_role',p.oid,'EXECUTE'))
 AND p.proname<>'lot5d_storage_access') AS forbidden_api_grants,
 (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname IN ('public','schoolnet_private','schoolnet_student_private') AND p.proname ILIKE '%r25%' AND (has_function_privilege('anon',p.oid,'EXECUTE') OR has_function_privilege('authenticated',p.oid,'EXECUTE') OR has_function_privilege('service_role',p.oid,'EXECUTE'))) AS r25_accessible;
