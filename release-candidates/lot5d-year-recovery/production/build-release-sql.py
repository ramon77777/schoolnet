"""Deterministic candidate SQL builder. No network, no database action."""
from pathlib import Path
root=Path(__file__).resolve().parents[3]
out=Path(__file__).resolve().parent/'sql'
proposal=root/'supabase/proposals'
def trim(s):
    return s[s.index('BEGIN;')+6:s.rindex('COMMIT;')].strip()
def demand(s,a,b):
    assert s.count(a)==1,a
    return s.replace(a,b)
def read(pattern):return (proposal/pattern).read_text()
core=trim(read('20261217_schoolnet_lot5d_recovery_SANDBOX_ONLY.sql'))
core=core[core.index('CREATE TABLE'):]
core=demand(core,"  IF current_database() <> 'schoolnet_lot5d_recovery_ci' THEN\n    RAISE EXCEPTION 'Recette isolée seulement' USING ERRCODE='42501';\n  END IF;\n","")
# No USAGE grant needed on managed auth schema. The ONLY caller sets this
# transaction-local claim after session lock + authenticated user check.
core=core.replace('auth.uid()', "nullif(current_setting('request.jwt.claim.sub',true),'')::uuid")
history=trim(read('20261217_schoolnet_lot5d_recovery_history_SANDBOX_ONLY.sql'))
history=history[history.index('ALTER TABLE'):]
# Do not freeze global annual status; the historical dates/name remain protected.
history=demand(history,"IF TG_OP='DELETE' OR (to_jsonb(OLD)-'updated_at') IS DISTINCT FROM (to_jsonb(NEW)-'updated_at') THEN",
"""IF TG_OP='DELETE' OR
      (TG_TABLE_NAME='classes' AND (to_jsonb(OLD)-'updated_at') IS DISTINCT FROM (to_jsonb(NEW)-'updated_at')) OR
      (TG_TABLE_NAME='school_years' AND (to_jsonb(OLD)-'updated_at'-'is_current') IS DISTINCT FROM (to_jsonb(NEW)-'updated_at'-'is_current')) THEN""")
session=trim((root/'scripts/lot5d/recovery_session_gateway_postgresql17.sql').read_text())
session=session[session.index('CREATE FUNCTION'):]
session=demand(session," IF current_database()<>'schoolnet_lot5d_recovery_ci' THEN\n   RAISE EXCEPTION 'Isolated test required' USING ERRCODE='42501';\n END IF;\n","")
session=demand(session," PERFORM 1 FROM auth.sessions WHERE id=p_session AND user_id=p_actor\n   AND (not_after IS NULL OR not_after>clock_timestamp()) FOR SHARE;\n IF NOT FOUND OR p_exp IS NULL OR to_timestamp(p_exp)<=clock_timestamp()\n THEN RAISE EXCEPTION 'Session inactive' USING ERRCODE='P0401'; END IF;",
" PERFORM schoolnet_private.lot5d_assert_live_session(p_actor,p_session,p_exp);")
session=demand(session," IF to_timestamp(p_exp)<=clock_timestamp() OR EXISTS(\n    SELECT 1 FROM auth.sessions WHERE id=p_session AND not_after<=clock_timestamp())\n THEN RAISE EXCEPTION 'Session inactive' USING ERRCODE='P0401'; END IF;",
" PERFORM schoolnet_private.lot5d_assert_live_session(p_actor,p_session,p_exp);")
perms=trim((root/'scripts/lot5d/recovery_browser_permissions.sql').read_text())
perms=perms[perms.index('CREATE ROLE'):]
perms=perms.replace('lot5d_browser_owner','lot5d_recovery_owner')
perms=perms.replace("CREATE ROLE lot5d_browser_gateway LOGIN NOINHERIT NOSUPERUSER NOBYPASSRLS PASSWORD 'browser_fixture_only';","CREATE ROLE lot5d_recovery_gateway NOLOGIN NOINHERIT NOSUPERUSER NOBYPASSRLS NOCREATEROLE NOCREATEDB NOREPLICATION;")
perms=perms.replace('CREATE ROLE lot5d_recovery_owner NOLOGIN NOINHERIT NOSUPERUSER NOBYPASSRLS;','CREATE ROLE lot5d_recovery_owner NOLOGIN NOINHERIT NOSUPERUSER NOBYPASSRLS NOCREATEROLE NOCREATEDB NOREPLICATION;\nGRANT lot5d_recovery_owner TO CURRENT_USER WITH SET TRUE;')
perms=perms.replace('public,auth,schoolnet_private','public,schoolnet_private')
perms=perms.replace('lot5d_browser_gateway','lot5d_recovery_gateway')
perms=perms[0:perms.index('GRANT SELECT,UPDATE ON auth.sessions')]+perms[perms.index('GRANT EXECUTE ON FUNCTION schoolnet_private.recover_lot5d_enrollment'):]
perms=perms.replace('GRANT EXECUTE ON FUNCTION schoolnet_private.recover_lot5d_from_session(uuid,uuid,bigint,uuid,uuid,uuid,uuid,uuid,uuid,text,uuid,date) TO lot5d_recovery_gateway;', '')
perms=perms.replace('browser_worker_','lot5d_worker_')
release=trim(read('20261217_schoolnet_lot5d_recovery_release_SANDBOX_ONLY.sql'))
release=release[release.index('CREATE TABLE'):]
release=release.replace('lot5d_browser_owner','lot5d_recovery_owner')
release=demand(release," IF current_database()<>'schoolnet_lot5d_recovery_ci' THEN RAISE EXCEPTION 'Recette isolée' USING ERRCODE='42501'; END IF;",
" IF NOT schoolnet_private.lot5d_storage_guard_ready() THEN RAISE EXCEPTION 'Protection Storage non installée' USING ERRCODE='42501'; END IF;\n IF EXISTS(SELECT 1 FROM pg_namespace WHERE nspname NOT IN ('pg_catalog','information_schema','schoolnet_private') AND nspname NOT LIKE 'pg_%' AND has_schema_privilege('lot5d_recovery_gateway',oid,'USAGE')) THEN RAISE EXCEPTION 'Compte passerelle non isolé' USING ERRCODE='42501'; END IF;")
storage=trim(read('20261217_schoolnet_lot5d_recovery_storage_SANDBOX_ONLY.sql'))
storage=storage[storage.index('CREATE FUNCTION'):]
helper,policies=storage.split('-- The policy references the private function by OID. No grant on tables.')
# This preflight explicitly proves managed roles, and execution requires manual
# transaction-local release authorization. No hosted password/mandate.
intro="""-- CANDIDATE DDL: never put this in automatic migrations.
-- Intentionally refuses execution without the local authorization marker.
BEGIN;
SET LOCAL lock_timeout='3s';
SET LOCAL statement_timeout='30s';
DO $preflight$
BEGIN
 IF current_setting('schoolnet.lot5d_install_authorization',true) IS DISTINCT FROM 'reviewed-dormant-v1'
    OR current_database() NOT IN ('postgres','schoolnet_lot5d_recovery_ci')
    OR current_user<>'postgres' OR current_setting('server_version_num')::int<170000
    OR NOT (SELECT rolbypassrls AND rolcreaterole AND NOT rolsuper FROM pg_roles WHERE rolname=current_user)
    OR pg_has_role(current_user,'supabase_auth_admin','SET') OR pg_has_role(current_user,'supabase_storage_admin','SET')
    OR to_regclass('auth.sessions') IS NULL OR to_regclass('storage.objects') IS NULL
    OR NOT has_table_privilege(current_user,'auth.sessions','SELECT')
    OR NOT has_table_privilege(current_user,'auth.sessions','UPDATE')
    OR EXISTS(SELECT 1 FROM pg_roles WHERE rolname IN ('lot5d_recovery_owner','lot5d_recovery_gateway'))
    OR to_regclass('schoolnet_private.lot5d_recovery_receipts') IS NOT NULL
    OR to_regclass('schoolnet_private.lot5d_release_mandate') IS NOT NULL
 THEN RAISE EXCEPTION 'Lot 5.D: preflight ou autorisation manquante' USING ERRCODE='42501';
 END IF;
END $preflight$;
"""
# Narrow, private definer owned by existing postgres: no managed Auth DDL.
session_helper="""CREATE FUNCTION schoolnet_private.lot5d_assert_live_session(p_actor uuid,p_session uuid,p_exp bigint)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER VOLATILE SET search_path=pg_catalog AS $$
BEGIN
 IF p_actor IS NULL OR p_session IS NULL OR p_exp IS NULL OR to_timestamp(p_exp)<=clock_timestamp() THEN
  RAISE EXCEPTION 'Session inactive' USING ERRCODE='P0401';
 END IF;
 PERFORM 1 FROM auth.sessions WHERE id=p_session AND user_id=p_actor AND (not_after IS NULL OR not_after>clock_timestamp()) FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Session inactive' USING ERRCODE='P0401'; END IF;
END $$;
REVOKE ALL ON FUNCTION schoolnet_private.lot5d_assert_live_session(uuid,uuid,bigint) FROM PUBLIC,anon,authenticated,service_role;
"""
# Freeze protects document references as well as binary uploads.
history=demand(history, """ ELSIF TG_TABLE_SCHEMA='public' AND TG_TABLE_NAME IN ('student_enrollment_documents','student_enrollment_events') THEN
  IF TG_OP<>'INSERT' THEN
   PERFORM schoolnet_private.lot5d_history_assert_source(OLD.enrollment_id);
  END IF;
  IF TG_OP<>'DELETE' THEN
   PERFORM schoolnet_private.lot5d_history_assert_source(NEW.enrollment_id);
  END IF;""", """ ELSIF TG_TABLE_SCHEMA='public' AND TG_TABLE_NAME IN ('student_enrollment_documents','student_enrollment_events') THEN
  IF TG_TABLE_NAME='student_enrollment_documents' AND current_setting('transaction_isolation') NOT IN ('read committed','read uncommitted') THEN
   RAISE EXCEPTION 'Lot 5.D: lecture fraîche requise pour les pièces' USING ERRCODE='42501';
  END IF;
  IF TG_OP<>'INSERT' THEN
   PERFORM schoolnet_private.lot5d_history_assert_source(OLD.enrollment_id);
   IF TG_TABLE_NAME='student_enrollment_documents' AND EXISTS(SELECT 1 FROM schoolnet_private.lot5d_release_mandate WHERE source=OLD.enrollment_id) THEN
    RAISE EXCEPTION 'Lot 5.D: pièce gelée' USING ERRCODE='42501';
   END IF;
  END IF;
  IF TG_OP<>'DELETE' THEN
   PERFORM schoolnet_private.lot5d_history_assert_source(NEW.enrollment_id);
   IF TG_TABLE_NAME='student_enrollment_documents' AND EXISTS(SELECT 1 FROM schoolnet_private.lot5d_release_mandate WHERE source=NEW.enrollment_id) THEN
    RAISE EXCEPTION 'Lot 5.D: pièce gelée' USING ERRCODE='42501';
   END IF;
  END IF;""")
helper=demand(helper," IF p_write THEN\n", " IF p_write THEN\n  IF current_setting('transaction_isolation') NOT IN ('read committed','read uncommitted') THEN RETURN false; END IF;\n")
# No direct access to auth.sessions for either custom role.
# Checks for all six installed policies and private bucket; exact expressions
# are verified independently by deployment preflight and isolated tests.
ready="""CREATE FUNCTION schoolnet_private.lot5d_storage_guard_ready()
RETURNS boolean LANGUAGE sql SECURITY DEFINER STABLE SET search_path=pg_catalog AS $$
 SELECT COALESCE((
  SELECT c.relrowsecurity
   AND (SELECT count(*) FROM pg_policy p WHERE p.polrelid=c.oid AND
     ((p.polname='lot5d_storage_read_restrict' AND NOT p.polpermissive AND p.polcmd='r' AND p.polroles=ARRAY[(SELECT oid FROM pg_roles WHERE rolname='authenticated')] AND pg_get_expr(p.polqual,p.polrelid) LIKE '%schoolnet_private.lot5d_storage_access(name, false)%')
      OR (p.polname='lot5d_storage_insert_restrict' AND NOT p.polpermissive AND p.polcmd='a' AND p.polroles=ARRAY[(SELECT oid FROM pg_roles WHERE rolname='authenticated')] AND pg_get_expr(p.polwithcheck,p.polrelid) LIKE '%schoolnet_private.lot5d_storage_access(name, true)%')
      OR (p.polname='lot5d_storage_no_delete' AND NOT p.polpermissive AND p.polcmd='d' AND p.polroles=ARRAY[0::oid] AND pg_get_expr(p.polqual,p.polrelid)='(bucket_id IS DISTINCT FROM ''student-enrollment-documents''::text)')
      OR (p.polname='lot5d_storage_no_update' AND NOT p.polpermissive AND p.polcmd='w' AND p.polroles=ARRAY[0::oid] AND pg_get_expr(p.polqual,p.polrelid)='(bucket_id IS DISTINCT FROM ''student-enrollment-documents''::text)' AND pg_get_expr(p.polwithcheck,p.polrelid)='(bucket_id IS DISTINCT FROM ''student-enrollment-documents''::text)')
      OR (p.polname='schoolnet_enrollment_docs_storage_admin_select' AND p.polpermissive AND p.polcmd='r' AND p.polroles=ARRAY[(SELECT oid FROM pg_roles WHERE rolname='authenticated')] AND pg_get_expr(p.polqual,p.polrelid) LIKE '%schoolnet_private.lot5d_storage_access(name, false)%')
      OR (p.polname='schoolnet_enrollment_docs_storage_admin_insert' AND p.polpermissive AND p.polcmd='a' AND p.polroles=ARRAY[(SELECT oid FROM pg_roles WHERE rolname='authenticated')] AND pg_get_expr(p.polwithcheck,p.polrelid) LIKE '%schoolnet_private.lot5d_storage_access(name, true)%'))) = 6
   AND NOT EXISTS(SELECT 1 FROM pg_policy WHERE polrelid=c.oid AND polname='schoolnet_enrollment_docs_storage_admin_delete')
  FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='storage' AND c.relname='objects'
 ),false) AND EXISTS(SELECT 1 FROM storage.buckets WHERE id='student-enrollment-documents' AND NOT public);
$$;
REVOKE ALL ON FUNCTION schoolnet_private.lot5d_storage_guard_ready() FROM PUBLIC,anon,authenticated,service_role;
"""
# The bucket exists before usage, and a mandate itself freezes the folder.
freeze="""CREATE FUNCTION schoolnet_private.lot5d_freeze_mandate()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF NOT schoolnet_private.lot5d_storage_guard_ready() THEN RAISE EXCEPTION 'Protection Storage non installée' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM public.student_enrollments WHERE id=NEW.source FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Dossier source absent' USING ERRCODE='22023'; END IF;
 NEW.frozen_at:=clock_timestamp(); NEW.drained_at:=NULL; NEW.enabled:=false;
 RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION schoolnet_private.lot5d_freeze_mandate() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER lot5d_freeze_mandate BEFORE INSERT ON schoolnet_private.lot5d_release_mandate
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.lot5d_freeze_mandate();
CREATE UNIQUE INDEX lot5d_only_one_active_mandate ON schoolnet_private.lot5d_release_mandate ((true)) WHERE enabled;
"""
end="""GRANT EXECUTE ON FUNCTION schoolnet_private.lot5d_assert_live_session(uuid,uuid,bigint),schoolnet_private.lot5d_storage_guard_ready() TO lot5d_recovery_owner;
GRANT USAGE ON SCHEMA schoolnet_private TO supabase_storage_admin;
GRANT EXECUTE ON FUNCTION schoolnet_private.lot5d_storage_access(text,boolean) TO supabase_storage_admin;
-- Default grants (if any) must not leave access to anyone except intended roles.
REVOKE ALL ON FUNCTION schoolnet_private.recover_lot5d_from_session(uuid,uuid,bigint,uuid,uuid,uuid,uuid,uuid,uuid,text,uuid,date) FROM lot5d_recovery_gateway;
GRANT lot5d_recovery_owner TO CURRENT_USER WITH SET FALSE;
COMMIT;
"""
# Ensure no password or explicit API login in installation.
app='\n\n'.join([intro,core,history,session_helper,session,ready,perms,release,helper,freeze,end])
(out/'01-application-DORMANT.sql').write_text(app)
(out/'02-storage-policies-OWNER-ONLY.sql').write_text("""-- Candidate Storage policy DDL: run only via authorized platform owner route.
-- Do not change managed ownership, grant managed roles, or call it from the gateway.
BEGIN;
SET LOCAL lock_timeout='3s';
SET LOCAL statement_timeout='30s';
DO $guard$
BEGIN
 IF current_setting('schoolnet.lot5d_storage_authorization',true) IS DISTINCT FROM 'reviewed-storage-v1'
 OR current_user<>'supabase_storage_admin'
 OR current_database() NOT IN ('postgres','schoolnet_lot5d_recovery_ci')
 OR to_regprocedure('schoolnet_private.lot5d_storage_access(text,boolean)') IS NULL
 THEN RAISE EXCEPTION 'Storage: propriétaire et autorisation nécessaires' USING ERRCODE='42501'; END IF;
END $guard$;
"""+policies+"\nCOMMIT;\n")
