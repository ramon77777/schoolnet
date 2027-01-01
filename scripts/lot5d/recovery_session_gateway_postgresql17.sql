-- CI only. No production grant, no API RPC. The API process passes identity
-- ONLY after real Auth verification; the session and role are checked in DB.
BEGIN;
DO $guard$
BEGIN
 IF current_database()<>'schoolnet_lot5d_recovery_ci' OR
    to_regclass('auth.sessions') IS NULL OR
    to_regclass('schoolnet_private.lot5d_recovery_receipts') IS NULL
 THEN RAISE EXCEPTION 'Isolated recovery/Auth database required'; END IF;
END $guard$;

CREATE FUNCTION schoolnet_private.recover_lot5d_from_session(
 p_actor uuid,p_session uuid,p_exp bigint,p_operation uuid,p_source uuid,
 p_student uuid,p_previous uuid,p_origin uuid,p_year uuid,p_decision text,
 p_class uuid,p_date date
) RETURNS jsonb LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $gate$
DECLARE v_result jsonb;
BEGIN
 IF current_database()<>'schoolnet_lot5d_recovery_ci' THEN
   RAISE EXCEPTION 'Isolated test required' USING ERRCODE='42501';
 END IF;
 PERFORM set_config('lock_timeout','3s',true);
 -- A sign-out/delete waits for this transaction or wins first and is denied.
 PERFORM 1 FROM auth.sessions WHERE id=p_session AND user_id=p_actor
   AND (not_after IS NULL OR not_after>clock_timestamp()) FOR SHARE;
 IF NOT FOUND OR p_exp IS NULL OR to_timestamp(p_exp)<=clock_timestamp()
 THEN RAISE EXCEPTION 'Session inactive' USING ERRCODE='P0401'; END IF;
 PERFORM set_config('request.jwt.claim.sub',p_actor::text,true);
 IF NOT public.is_admin() THEN
   RAISE EXCEPTION 'Central admin required' USING ERRCODE='42501';
 END IF;
 v_result:=schoolnet_private.recover_lot5d_enrollment(
   p_operation,p_actor,p_source,p_student,p_previous,p_origin,p_year,
   p_decision,p_class,p_date);
 -- A request expiring during lock acquisition must not commit.
 IF to_timestamp(p_exp)<=clock_timestamp() OR EXISTS(
    SELECT 1 FROM auth.sessions WHERE id=p_session AND not_after<=clock_timestamp())
 THEN RAISE EXCEPTION 'Session inactive' USING ERRCODE='P0401'; END IF;
 RETURN v_result;
END $gate$;
REVOKE ALL ON FUNCTION schoolnet_private.recover_lot5d_from_session(
 uuid,uuid,bigint,uuid,uuid,uuid,uuid,uuid,uuid,text,uuid,date)
 FROM PUBLIC,anon,authenticated,service_role;
COMMIT;
