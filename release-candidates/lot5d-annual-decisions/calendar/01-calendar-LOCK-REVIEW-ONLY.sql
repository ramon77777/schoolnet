-- Candidate only. Do not apply as a migration. Requires separate reviewed GO.
BEGIN;
SET LOCAL lock_timeout = '3s';
SET LOCAL statement_timeout = '30s';
DO $preflight$
BEGIN
 IF current_user <> 'postgres' OR session_user <> 'postgres'
 OR current_setting('schoolnet.calendar_install_authorization', true) IS DISTINCT FROM 'reviewed-calendar-lock-v1' THEN
  RAISE EXCEPTION 'Calendar owner review required' USING ERRCODE='42501';
 END IF;
 IF NOT EXISTS (
  SELECT 1 FROM pg_class WHERE oid='public.school_years'::regclass AND relowner='postgres'::regrole AND relrowsecurity
 ) OR NOT EXISTS (
  SELECT 1 FROM pg_namespace WHERE nspname='schoolnet_private' AND nspowner='postgres'::regrole
 ) OR NOT EXISTS (
  SELECT 1 FROM pg_proc WHERE oid=to_regprocedure('public.admin_set_current_school_year(uuid)')
   AND proowner='postgres'::regrole AND prosecdef AND prorettype='jsonb'::regtype
   AND proargnames=ARRAY['p_school_year_id']::text[]
   AND md5(pg_get_functiondef(oid))=current_setting('schoolnet.calendar_expected_legacy_md5',true)
 ) THEN
  RAISE EXCEPTION 'Calendar catalog or reviewed legacy signature has changed';
 END IF;
END
$preflight$;
LOCK TABLE public.school_years IN ACCESS EXCLUSIVE MODE;
DO $check$
BEGIN
 IF (SELECT count(*) FROM public.school_years WHERE is_current) <> 1 THEN
  RAISE EXCEPTION 'Exactly one existing active year required';
 END IF;
 IF EXISTS(SELECT 1 FROM public.school_years a JOIN public.school_years b ON a.id<b.id
   AND daterange(a.starts_on,a.ends_on,'[]') && daterange(b.starts_on,b.ends_on,'[]')) THEN
  RAISE EXCEPTION 'Existing dates overlap; separate reviewed remediation required';
 END IF;
END
$check$;
CREATE FUNCTION schoolnet_private.guard_school_year_calendar_v9() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $guard$
BEGIN
 IF TG_OP='INSERT' THEN
  IF NEW.is_current IS DISTINCT FROM false THEN
   RAISE EXCEPTION 'Direct year activation locked' USING ERRCODE='42501';
  END IF;
  RETURN NEW;
 ELSIF TG_OP='UPDATE' THEN
  IF ROW(NEW.id,NEW.name,NEW.starts_on,NEW.ends_on,NEW.is_current,NEW.created_at)
     IS DISTINCT FROM ROW(OLD.id,OLD.name,OLD.starts_on,OLD.ends_on,OLD.is_current,OLD.created_at) THEN
   RAISE EXCEPTION 'Calendar amendment locked' USING ERRCODE='42501';
  END IF;
  RETURN NEW;
 ELSE
  RAISE EXCEPTION 'Calendar destruction locked' USING ERRCODE='42501';
 END IF;
END
$guard$;
CREATE TRIGGER zz_schoolnet_calendar_guard_v9 BEFORE INSERT OR UPDATE OR DELETE
 ON public.school_years FOR EACH ROW EXECUTE FUNCTION schoolnet_private.guard_school_year_calendar_v9();
CREATE TRIGGER zz_schoolnet_calendar_truncate_v9 BEFORE TRUNCATE
 ON public.school_years FOR EACH STATEMENT EXECUTE FUNCTION schoolnet_private.guard_school_year_calendar_v9();
ALTER TABLE public.school_years ENABLE ALWAYS TRIGGER zz_schoolnet_calendar_guard_v9;
ALTER TABLE public.school_years ENABLE ALWAYS TRIGGER zz_schoolnet_calendar_truncate_v9;
ALTER TABLE public.school_years ADD CONSTRAINT schoolnet_year_dates_no_overlap_v9
 EXCLUDE USING gist (daterange(starts_on,ends_on,'[]') WITH &&);
CREATE OR REPLACE FUNCTION public.admin_set_current_school_year(p_school_year_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $locked$
BEGIN
 RAISE EXCEPTION 'Legacy year activation locked; use reviewed annual workflow' USING ERRCODE='42501';
END
$locked$;
-- Strip all non-owner privileges, including managed/default ACL grants.
DO $acl$
DECLARE f regprocedure; grantee_name text;
BEGIN
 FOREACH f IN ARRAY ARRAY['public.admin_set_current_school_year(uuid)'::regprocedure,
 'schoolnet_private.guard_school_year_calendar_v9()'::regprocedure] LOOP
  FOR grantee_name IN SELECT DISTINCT CASE WHEN a.grantee=0 THEN 'PUBLIC' ELSE quote_ident(r.rolname) END
   FROM pg_proc p CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
   LEFT JOIN pg_roles r ON r.oid=a.grantee WHERE p.oid=f AND a.grantee<>p.proowner LOOP
   EXECUTE format('REVOKE ALL PRIVILEGES ON FUNCTION %s FROM %s CASCADE',f,grantee_name);
  END LOOP;
 END LOOP;
END
$acl$;
COMMIT;
