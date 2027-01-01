-- EXT-C: verified Auth session bridge in the disposable CI database ONLY.
-- No public RPC, no changes to enrolments/years, no production role grants.
BEGIN;
DO $$ BEGIN
 IF current_database()<>'schoolnet_lot5d_ci' OR to_regclass('auth.sessions') IS NULL
 OR to_regprocedure('schoolnet_private.annual_rollover_action_v9(uuid,uuid,text,integer,text,uuid,text)') IS NULL
 THEN RAISE EXCEPTION 'Recette Auth annuelle jetable uniquement'; END IF;
END $$;
CREATE FUNCTION schoolnet_private.annual_bootstrap_v9() RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE a uuid:=auth.uid(); r text; s public.school_years%ROWTYPE; t public.school_years%ROWTYPE;
BEGIN
 SELECT role::text INTO r FROM public.profiles WHERE id=a;
 IF r IS NULL OR r NOT IN ('admin','school_admin','parent') OR NOT schoolnet_private.annual_actor_active_v9(a,r)
 THEN RAISE EXCEPTION 'Accès réservé aux profils de préparation' USING ERRCODE='42501'; END IF;
 SELECT * INTO s FROM public.school_years WHERE is_current;
 SELECT * INTO t FROM public.school_years WHERE starts_on>s.starts_on ORDER BY starts_on,id LIMIT 1;
 IF NOT schoolnet_private.annual_year_pair_v9(s.id,t.id)
 THEN RAISE EXCEPTION 'Calendrier à préparer' USING ERRCODE='22023'; END IF;
 RETURN jsonb_build_object('role',r,'source_year',s.id,'target_year',t.id,'source_name',s.name,'target_name',t.name,'can_write_enrollments',false);
END $$;
CREATE FUNCTION schoolnet_private.annual_session_dispatch_v9(p_actor uuid,p_session uuid,p_exp bigint,p_operation text,p_args jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE result jsonb;
BEGIN
 IF current_database()<>'schoolnet_lot5d_ci' THEN RAISE EXCEPTION 'Recette jetable uniquement' USING ERRCODE='42501'; END IF;
 PERFORM set_config('lock_timeout','3s',true);
 -- A revoked session cannot pass this gate even with an otherwise valid JWT.
 PERFORM 1 FROM auth.sessions WHERE id=p_session AND user_id=p_actor
 AND (not_after IS NULL OR not_after>clock_timestamp()) FOR SHARE;
 IF NOT FOUND OR p_exp IS NULL OR to_timestamp(p_exp)<=clock_timestamp()
 THEN RAISE EXCEPTION 'Session inactive' USING ERRCODE='P0401'; END IF;
 IF jsonb_typeof(p_args) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Arguments invalides' USING ERRCODE='22023'; END IF;
 PERFORM set_config('request.jwt.claim.sub',p_actor::text,true);
 CASE p_operation
 WHEN 'annual_bootstrap_v9' THEN
   IF p_args<>'{}'::jsonb THEN RAISE EXCEPTION 'Arguments invalides' USING ERRCODE='22023'; END IF;
   result:=schoolnet_private.annual_bootstrap_v9();
 WHEN 'annual_rollover_list_v9' THEN
   IF NOT (p_args ?& ARRAY['p_target','p_after','p_limit']) OR (SELECT count(*) FROM jsonb_object_keys(p_args))<>3 THEN RAISE EXCEPTION 'Arguments invalides' USING ERRCODE='22023'; END IF;
   result:=schoolnet_private.annual_rollover_list_v9((p_args->>'p_target')::uuid,(p_args->>'p_after')::uuid,(p_args->>'p_limit')::integer);
 WHEN 'annual_rollover_action_v9' THEN
   IF NOT (p_args ?& ARRAY['p_enrollment','p_target','p_action','p_version','p_decision','p_class','p_note']) OR (SELECT count(*) FROM jsonb_object_keys(p_args))<>7 THEN RAISE EXCEPTION 'Arguments invalides' USING ERRCODE='22023'; END IF;
   result:=schoolnet_private.annual_rollover_action_v9((p_args->>'p_enrollment')::uuid,(p_args->>'p_target')::uuid,p_args->>'p_action',(p_args->>'p_version')::integer,p_args->>'p_decision',(p_args->>'p_class')::uuid,p_args->>'p_note');
 WHEN 'annual_rollover_ready_v9' THEN
   IF NOT (p_args ?& ARRAY['p_source','p_target']) OR (SELECT count(*) FROM jsonb_object_keys(p_args))<>2 THEN RAISE EXCEPTION 'Arguments invalides' USING ERRCODE='22023'; END IF;
   result:=schoolnet_private.annual_rollover_ready_v9((p_args->>'p_source')::uuid,(p_args->>'p_target')::uuid);
 ELSE RAISE EXCEPTION 'Opération non exposée' USING ERRCODE='42501';
 END CASE;
 IF to_timestamp(p_exp)<=clock_timestamp() OR EXISTS(SELECT 1 FROM auth.sessions WHERE id=p_session AND not_after<=clock_timestamp())
 THEN RAISE EXCEPTION 'Session inactive' USING ERRCODE='P0401'; END IF;
 RETURN result;
END $$;
REVOKE ALL ON FUNCTION schoolnet_private.annual_bootstrap_v9(),schoolnet_private.annual_session_dispatch_v9(uuid,uuid,bigint,text,jsonb)
 FROM PUBLIC,anon,authenticated,service_role;
-- CI role only, isolated from direct data/table permissions.
CREATE ROLE lot5d_annual_gateway_ci LOGIN PASSWORD 'annual_gateway_fixture_only' NOINHERIT NOBYPASSRLS;
GRANT CONNECT ON DATABASE schoolnet_lot5d_ci TO lot5d_annual_gateway_ci;
-- The isolated fixture has legacy functions with PUBLIC default EXECUTE.
-- Remove public schema access from the gateway without changing API roles.
REVOKE USAGE ON SCHEMA public FROM PUBLIC;
GRANT USAGE ON SCHEMA public TO anon,authenticated,service_role;
GRANT USAGE ON SCHEMA schoolnet_private TO lot5d_annual_gateway_ci;
GRANT EXECUTE ON FUNCTION schoolnet_private.annual_session_dispatch_v9(uuid,uuid,bigint,text,jsonb) TO lot5d_annual_gateway_ci;
COMMIT;
