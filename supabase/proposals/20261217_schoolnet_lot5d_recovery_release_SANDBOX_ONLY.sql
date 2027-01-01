-- Strict one-dossier gate, NEVER execute in production. No real UUIDs or secrets.
BEGIN;
DO $$ BEGIN IF current_database()<>'schoolnet_lot5d_recovery_ci' THEN RAISE EXCEPTION 'Base jetable uniquement'; END IF; END $$;
CREATE ROLE lot5d_recovery_gateway LOGIN NOINHERIT NOSUPERUSER NOBYPASSRLS PASSWORD 'release_fixture_only';
CREATE TABLE schoolnet_private.lot5d_release_mandate(
 source uuid PRIMARY KEY, actor uuid NOT NULL, student uuid NOT NULL,
 source_year uuid NOT NULL, source_class uuid NOT NULL, target_year uuid NOT NULL,
 decision text NOT NULL CHECK(decision IN ('re_enroll','repeat','leave')),
 target_class uuid, effective_on date,
 enabled boolean NOT NULL DEFAULT false, expires_at timestamptz NOT NULL,
 frozen_at timestamptz NOT NULL DEFAULT clock_timestamp(), drained_at timestamptz,
 CHECK(drained_at IS NULL OR drained_at>=frozen_at+interval '2 hours')
);
ALTER TABLE schoolnet_private.lot5d_release_mandate ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON schoolnet_private.lot5d_release_mandate FROM PUBLIC,anon,authenticated,service_role;
GRANT SELECT,UPDATE ON schoolnet_private.lot5d_release_mandate TO lot5d_browser_owner;
CREATE POLICY release_read ON schoolnet_private.lot5d_release_mandate FOR SELECT TO lot5d_browser_owner USING(true);
CREATE POLICY release_lock ON schoolnet_private.lot5d_release_mandate FOR UPDATE TO lot5d_browser_owner USING(true) WITH CHECK(false);
GRANT CREATE ON SCHEMA schoolnet_private TO lot5d_browser_owner;
CREATE FUNCTION schoolnet_private.recover_lot5d_release(
 p_actor uuid,p_session uuid,p_exp bigint,p_operation uuid,p_source uuid,
 p_student uuid,p_previous uuid,p_origin uuid,p_year uuid,p_decision text,
 p_class uuid,p_date date
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE v_result jsonb;
BEGIN
 IF current_database()<>'schoolnet_lot5d_recovery_ci' THEN RAISE EXCEPTION 'Recette isolée' USING ERRCODE='42501'; END IF;
 PERFORM set_config('lock_timeout','3s',true);
 PERFORM 1 FROM schoolnet_private.lot5d_release_mandate WHERE source=p_source AND actor=p_actor
   AND student=p_student AND source_year=p_previous AND source_class=p_origin
   AND target_year=p_year AND decision=p_decision AND target_class IS NOT DISTINCT FROM p_class
   AND effective_on IS NOT DISTINCT FROM p_date AND enabled AND expires_at>clock_timestamp()
   AND drained_at>=frozen_at+interval '2 hours' AND drained_at<=clock_timestamp() FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Mandat absent ou hors périmètre' USING ERRCODE='42501'; END IF;
 v_result:=schoolnet_private.recover_lot5d_from_session(p_actor,p_session,p_exp,p_operation,p_source,p_student,p_previous,p_origin,p_year,p_decision,p_class,p_date);
 IF NOT EXISTS(SELECT 1 FROM schoolnet_private.lot5d_release_mandate WHERE source=p_source AND expires_at>clock_timestamp())
 THEN RAISE EXCEPTION 'Mandat expiré' USING ERRCODE='42501'; END IF;
 RETURN v_result;
END $$;
REVOKE ALL ON FUNCTION schoolnet_private.recover_lot5d_release(uuid,uuid,bigint,uuid,uuid,uuid,uuid,uuid,uuid,text,uuid,date) FROM PUBLIC,anon,authenticated,service_role;
ALTER FUNCTION schoolnet_private.recover_lot5d_release(uuid,uuid,bigint,uuid,uuid,uuid,uuid,uuid,uuid,text,uuid,date) OWNER TO lot5d_browser_owner;
REVOKE CREATE ON SCHEMA schoolnet_private FROM lot5d_browser_owner;
GRANT USAGE ON SCHEMA schoolnet_private TO lot5d_recovery_gateway;
GRANT EXECUTE ON FUNCTION schoolnet_private.recover_lot5d_release(uuid,uuid,bigint,uuid,uuid,uuid,uuid,uuid,uuid,text,uuid,date) TO lot5d_recovery_gateway;
REVOKE EXECUTE ON FUNCTION schoolnet_private.recover_lot5d_from_session(uuid,uuid,bigint,uuid,uuid,uuid,uuid,uuid,uuid,text,uuid,date) FROM lot5d_recovery_gateway;
COMMIT;
