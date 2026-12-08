-- S4-G.2-A: assessment coefficients belong to the authorized owning teacher.
-- Subject coefficients and grading periods are not changed by this migration.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='45s';

DO $guard$
BEGIN
 IF to_regprocedure('public.schoolnet_school_set_assessment_coefficient(uuid,uuid,uuid,numeric,boolean)') IS NULL
 OR to_regprocedure('schoolnet_private.school_set_assessment_coefficient(uuid,uuid,uuid,numeric,boolean)') IS NULL
 OR to_regprocedure('public.schoolnet_teacher_set_assessment_coefficient(uuid,uuid,uuid,numeric,boolean)') IS NULL
 OR NOT has_function_privilege('authenticated','public.schoolnet_teacher_set_assessment_coefficient(uuid,uuid,uuid,numeric,boolean)','EXECUTE')
 OR NOT has_function_privilege('authenticated','schoolnet_private.teacher_set_assessment_coefficient(uuid,uuid,uuid,numeric,boolean)','EXECUTE')
 OR has_table_privilege('authenticated','schoolnet_private.school_official_assessment_coefficients','INSERT')
 OR has_table_privilege('authenticated','schoolnet_private.school_official_assessment_coefficients','UPDATE')
 OR has_table_privilege('authenticated','schoolnet_private.school_official_assessment_coefficients','DELETE')
 THEN RAISE EXCEPTION 'S4G2A_UNEXPECTED_PRIVILEGE_STATE'; END IF;
END $guard$;

-- Keep signatures for compatibility with historical clients, but remove their write path.
CREATE OR REPLACE FUNCTION schoolnet_private.school_set_assessment_coefficient(
 p_school_id uuid,p_period_id uuid,p_assessment_id uuid,p_coefficient numeric,p_include_in_average boolean)
RETURNS boolean LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $fn$
BEGIN
 RAISE EXCEPTION 'S4G2A_ASSESSMENT_COEFFICIENT_TEACHER_ONLY' USING ERRCODE='42501';
END $fn$;
CREATE OR REPLACE FUNCTION public.schoolnet_school_set_assessment_coefficient(
 p_school_id uuid,p_period_id uuid,p_assessment_id uuid,p_coefficient numeric,p_include_in_average boolean)
RETURNS boolean LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $fn$
BEGIN
 RAISE EXCEPTION 'S4G2A_ASSESSMENT_COEFFICIENT_TEACHER_ONLY' USING ERRCODE='42501';
END $fn$;
REVOKE ALL ON FUNCTION public.schoolnet_school_set_assessment_coefficient(uuid,uuid,uuid,numeric,boolean),
 schoolnet_private.school_set_assessment_coefficient(uuid,uuid,uuid,numeric,boolean)
 FROM PUBLIC,anon,authenticated;
NOTIFY pgrst,'reload schema';
COMMIT;
