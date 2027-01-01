\set ON_ERROR_STOP on
DO $$
DECLARE baseline record;
BEGIN
 IF current_database()<>'schoolnet_lot5d_recovery_ci' THEN RAISE EXCEPTION 'Recette jetable requise'; END IF;
 SELECT * INTO STRICT baseline FROM schoolnet_private.lot5d_ci_v9_acl_before;
 IF baseline.public_acl IS DISTINCT FROM (SELECT proacl::text FROM pg_proc WHERE oid='public.r25_lot5d_ci_public_probe()'::regprocedure)
 OR baseline.private_acl IS DISTINCT FROM (SELECT proacl::text FROM pg_proc WHERE oid='schoolnet_private.r25_lot5d_ci_private_probe()'::regprocedure)
 OR baseline.auth_usage IS DISTINCT FROM has_schema_privilege('authenticated','public','USAGE')
 OR baseline.service_usage IS DISTINCT FROM has_schema_privilege('service_role','schoolnet_private','USAGE')
 OR NOT has_function_privilege('authenticated','public.r25_lot5d_ci_public_probe()','EXECUTE')
 OR NOT has_function_privilege('service_role','schoolnet_private.r25_lot5d_ci_private_probe()','EXECUTE')
 OR has_function_privilege('lot5d_recovery_gateway','public.r25_lot5d_ci_public_probe()','EXECUTE')
 OR has_function_privilege('lot5d_recovery_gateway','schoolnet_private.r25_lot5d_ci_private_probe()','EXECUTE')
 THEN RAISE EXCEPTION 'R25 fixture ACL altered'; END IF;
 IF EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
 WHERE n.nspname='schoolnet_private' AND p.proname IN ('sg_guard_class','sg_guard_enrollment','sg_guard_roster')
 AND (has_function_privilege('lot5d_recovery_gateway',p.oid,'EXECUTE') OR has_function_privilege('authenticated',p.oid,'EXECUTE') OR has_function_privilege('anon',p.oid,'EXECUTE')))
 THEN RAISE EXCEPTION 'SG guard exposed'; END IF;
 RAISE NOTICE 'PASS V9-ACL-01 R25-style ACLs and SG guard protections retained (synthetic)';
END $$;
