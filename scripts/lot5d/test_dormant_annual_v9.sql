\set ON_ERROR_STOP on
DO $$
DECLARE r record; role_name text; n int;
BEGIN
 IF current_database()<>'schoolnet_lot5d_ci' THEN RAISE EXCEPTION 'Recette jetable uniquement'; END IF;
 SELECT count(*) INTO n FROM pg_class c JOIN pg_namespace s ON s.oid=c.relnamespace WHERE s.nspname IN ('public','schoolnet_private') AND c.relkind='r' AND (c.relname LIKE 'annual_%' OR c.relname LIKE 'school_year_rollover_%' OR c.relname='lot5d_year_switch_permits');
 IF n<>8 THEN RAISE EXCEPTION '8 tables attendues, obtenu %',n; END IF;
 FOR r IN SELECT c.oid,c.oid::regclass::text AS name,c.relrowsecurity FROM pg_class c JOIN pg_namespace s ON s.oid=c.relnamespace WHERE s.nspname IN ('public','schoolnet_private') AND c.relkind='r' AND (c.relname LIKE 'annual_%' OR c.relname LIKE 'school_year_rollover_%' OR c.relname='lot5d_year_switch_permits') LOOP
  IF NOT r.relrowsecurity THEN RAISE EXCEPTION 'RLS absent %',r.name; END IF;
  EXECUTE format('SELECT count(*) FROM %s',r.name) INTO n;
  IF n<>0 THEN RAISE EXCEPTION 'Table dormante non vide %',r.name; END IF;
  FOREACH role_name IN ARRAY ARRAY['anon','authenticated','service_role','annual_extra_probe_ci'] LOOP
   IF has_table_privilege(role_name,r.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') OR has_any_column_privilege(role_name,r.oid,'SELECT,INSERT,UPDATE,REFERENCES') THEN RAISE EXCEPTION 'Table accessible % à %',r.name,role_name; END IF;
  END LOOP;
 END LOOP;
 RAISE NOTICE 'PASS DORMANT 03 eight empty RLS tables and no effective API/extra role rights';
 SELECT count(*) INTO n FROM pg_proc p JOIN pg_namespace s ON s.oid=p.pronamespace WHERE s.nspname='schoolnet_private' AND (p.proname LIKE 'annual_%' OR p.proname IN('review_lot5d_scoped_annual','finalize_lot5d_scoped_annual_v9','reject_lot5d_immutable_change'));
 IF n<>16 THEN RAISE EXCEPTION '16 fonctions attendues, obtenu %',n; END IF;
 FOR r IN SELECT p.oid,p.oid::regprocedure::text name FROM pg_proc p JOIN pg_namespace s ON s.oid=p.pronamespace WHERE s.nspname='schoolnet_private' AND (p.proname LIKE 'annual_%' OR p.proname IN('review_lot5d_scoped_annual','finalize_lot5d_scoped_annual_v9','reject_lot5d_immutable_change')) LOOP
  FOREACH role_name IN ARRAY ARRAY['anon','authenticated','service_role','annual_extra_probe_ci'] LOOP
   IF has_function_privilege(role_name,r.oid,'EXECUTE') THEN RAISE EXCEPTION 'Fonction accessible % à %',r.name,role_name; END IF;
  END LOOP;
 END LOOP;
 RAISE NOTICE 'PASS DORMANT 04 sixteen owner-only functions without direct API access';
END $$;
DO $$
DECLARE a constant uuid:='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'; y constant uuid:='20252025-2025-4025-8025-202520252025'; t constant uuid:='20262026-2026-4026-8026-202620262026'; en uuid;
BEGIN
 PERFORM set_config('request.jwt.claim.sub',a::text,true);
 PERFORM set_config('schoolnet.annual_install_authorization','reviewed-dormant-v1',true);
 PERFORM set_config('schoolnet.annual_enabled','true',true);
 IF schoolnet_private.annual_release_enabled_v9() OR NOT public.is_admin() THEN RAISE EXCEPTION 'Bad recipe'; END IF;
 SELECT id INTO en FROM public.student_enrollments LIMIT 1;
 BEGIN PERFORM schoolnet_private.review_lot5d_scoped_annual(y,t,'[]',a); RAISE EXCEPTION 'review open'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM schoolnet_private.annual_rollover_list_v9(t,NULL,10); RAISE EXCEPTION 'list open'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM schoolnet_private.annual_rollover_action_v9(en,t,'propose',0,'leave'); RAISE EXCEPTION 'action open'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM schoolnet_private.annual_rollover_ready_v9(y,t); RAISE EXCEPTION 'ready open'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM schoolnet_private.annual_execution_plan_v9(y,t); RAISE EXCEPTION 'plan open'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM schoolnet_private.finalize_lot5d_scoped_annual_v9(y,t,'2026-2027',a,gen_random_uuid(),repeat('0',64)); RAISE EXCEPTION 'execution open'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 IF EXISTS(SELECT 1 FROM public.school_year_rollover_runs) OR EXISTS(SELECT 1 FROM schoolnet_private.annual_rollover_decisions_v9) THEN RAISE EXCEPTION 'Unexpected write'; END IF;
 RAISE NOTICE 'PASS DORMANT 05 all six entrypoints refuse even a verified synthetic central admin and GUC';
 IF NOT has_function_privilege('authenticated','public.r25_annual_ci_probe()','EXECUTE') OR NOT has_function_privilege('service_role','schoolnet_private.r25_annual_ci_probe()','EXECUTE')
  OR NOT (SELECT enabled FROM schoolnet_private.r25_annual_ci_scope) THEN RAISE EXCEPTION 'R25 changed'; END IF;
 RAISE NOTICE 'PASS DORMANT 06 prior R2.5 sentinel activation and rights preserved';
END $$;
