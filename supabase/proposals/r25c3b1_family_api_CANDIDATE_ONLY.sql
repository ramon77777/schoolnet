-- R2.5-C.3-B.1 CANDIDATE ONLY: narrow family API boundary.
-- Requires C.3-A. No activation, no grants, no schema exposure change.
BEGIN;
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';
-- Private SECURITY DEFINER boundaries are needed for the read-only lookup
-- of protected tables; actual caller identity/session is checked by the
-- closed INVOKER kernels. No definer in the exposed public schema.
CREATE FUNCTION schoolnet_private.r25_family_api_list()
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 RETURN schoolnet_private.r25_family_list();
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_family_api_list() FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION schoolnet_private.r25_family_api_proof(p_case uuid,p_publication uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
BEGIN
 IF auth.uid() IS NULL OR p_case IS NULL OR p_publication IS NULL THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 RETURN schoolnet_private.r25_family_download_proof(p_case,p_publication);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_family_api_proof(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_family_list()
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_family_api_list();
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_family_list() FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_family_download_proof(p_case uuid,p_publication uuid)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_family_api_proof(p_case,p_publication);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_family_download_proof(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
-- Any future activation must be separately reviewed and grant EXECUTE only
-- on these four functions to authenticated; never on tables, lower-level
-- kernels, admin grant functions or service_role.
COMMIT;
