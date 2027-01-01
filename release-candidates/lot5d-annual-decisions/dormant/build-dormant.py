#!/usr/bin/env python3
"""Generate a permanently closed DDL review candidate, never a migration."""
from pathlib import Path
import re

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
PROPOSALS = ROOT / "supabase" / "proposals"
legacy = (PROPOSALS / "20261118_schoolnet_lot5d_ab_consolidated_SANDBOX_ONLY.sql").read_text()

def between(text, start, end):
    assert text.count(start) == 1 and text.count(end) == 1, (start, end)
    a, b = text.index(start), text.index(end)
    assert a < b
    return text[a:b].strip() + "\n"

# Reuse only empty legacy infrastructure and immutable journals; no public RPC,
# no granted SELECT policy and no trigger on an existing business table.
base = between(legacy, "CREATE TABLE schoolnet_private.lot5d_year_switch_permits", "GRANT SELECT ON public.school_year_rollover_decisions")
immutable = between(legacy, "CREATE FUNCTION schoolnet_private.reject_lot5d_immutable_change()", "-- Enregistrement de decision")
def source(kind):
    return (PROPOSALS / f"20270101_schoolnet_lot5d_scoped_annual_{kind}_SANDBOX_ONLY.sql").read_text()
review = between(source("review"), "CREATE FUNCTION schoolnet_private.review_lot5d_scoped_annual(", "\nCOMMIT;")
decisions = between(source("decisions"), "CREATE TABLE schoolnet_private.annual_rollover_decisions_v9(", "\nCOMMIT;")
execution = between(source("execution"), "CREATE TABLE schoolnet_private.annual_execution_receipts_v9(", "\nCOMMIT;")
# In the dormant phase the production SG function is deliberately untouched.
patch = between(execution, "-- Extend only the admission check", "-- Preview binds exact approved decisions")
execution = execution.replace(patch, "")
body = base + "\n" + immutable + "\n" + review + "\n" + decisions + "\n" + execution
assert body.count("current_database()<>'schoolnet_lot5d_ci'") == 6
assert body.count("current_database()='schoolnet_lot5d_ci'") == 1
body = body.replace("current_database()<>'schoolnet_lot5d_ci'", "NOT schoolnet_private.annual_release_enabled_v9()")
body = body.replace("current_database()='schoolnet_lot5d_ci'", "schoolnet_private.annual_release_enabled_v9()")
assert not re.search(r"CREATE OR REPLACE FUNCTION|CREATE POLICY|GRANT (?:SELECT|EXECUTE)|DISABLE TRIGGER|DO \$patch\$|CREATE TRIGGER.* ON public\.(?:school_years|student_enrollments|classes|profiles)\b", body)
tables = re.findall(r"^CREATE TABLE ([\w.]+)\s*\(", body, re.M)
functions = re.findall(r"^CREATE FUNCTION ([\w.]+)\(", body, re.M)
functions = ["schoolnet_private.annual_release_enabled_v9"] + functions
assert len(tables) == 8, tables
assert len(functions) == 16, functions
quotes = lambda names: ",".join("'" + name + "'" for name in names)
preflight = f"""-- GENERATED; source is build-dormant.py. REVIEW ONLY, NOT A MIGRATION.
-- Never deploy or activate without a separate owner decision.
BEGIN;
SET LOCAL search_path=pg_catalog;
SET LOCAL lock_timeout='3s';
SET LOCAL statement_timeout='60s';
DO $install$
DECLARE object_name text;
BEGIN
 IF current_user<>'postgres' OR session_user<>'postgres'
 OR current_setting('schoolnet.annual_install_authorization',true) IS DISTINCT FROM 'reviewed-dormant-v1'
 THEN RAISE EXCEPTION 'Autorisation distincte de livraison dormante requise' USING ERRCODE='42501'; END IF;
 IF (SELECT pg_get_userbyid(nspowner) FROM pg_namespace WHERE nspname='schoolnet_private') IS DISTINCT FROM current_user
 THEN RAISE EXCEPTION 'Propriétaire du schéma privé inattendu'; END IF;
 FOREACH object_name IN ARRAY ARRAY[{quotes(tables)}] LOOP
  IF to_regclass(object_name) IS NOT NULL THEN RAISE EXCEPTION 'Objet annuel déjà présent : %',object_name; END IF;
 END LOOP;
 IF EXISTS(SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname||'.'||p.proname=ANY(ARRAY[{quotes(functions)}]))
 THEN RAISE EXCEPTION 'Fonction annuelle déjà présente'; END IF;
 FOREACH object_name IN ARRAY ARRAY['public.school_years','public.levels','public.classes','public.profiles','public.student_enrollments','public.student_enrollment_events','public.class_students','public.schoolnet_schools','public.schoolnet_school_memberships','public.schoolnet_school_student_class_assignments','public.schoolnet_school_teacher_subject_assignments','public.schoolnet_school_audit','public.schoolnet_school_assignment_events','public.parent_links','public.public_enrollment_request_resolutions','auth.users','schoolnet_private.sg_admission_intents'] LOOP
  IF to_regclass(object_name) IS NULL THEN RAISE EXCEPTION 'Dépendance absente : %',object_name; END IF;
 END LOOP;
 IF to_regprocedure('auth.uid()') IS NULL OR to_regprocedure('public.is_admin()') IS NULL OR to_regprocedure('public.admin_set_current_school_year(uuid)') IS NULL OR to_regprocedure('schoolnet_private.sg_guard_enrollment()') IS NULL
 THEN RAISE EXCEPTION 'Fonctions de production attendues absentes'; END IF;
END $install$;
-- A deliberately constant false gate. No activation RPC, setting, row or grant.
CREATE FUNCTION schoolnet_private.annual_release_enabled_v9() RETURNS boolean
LANGUAGE sql IMMUTABLE SECURITY INVOKER SET search_path=pg_catalog AS $$ SELECT false $$;
REVOKE ALL ON FUNCTION schoolnet_private.annual_release_enabled_v9() FROM PUBLIC,anon,authenticated,service_role;
"""
# Owner-only on exact newly created objects, including extra default grantees
# inherited from the hosted project. No schema-wide ACL changes.
postflight = f"""
DO $acl$
DECLARE obj record; g record; role_sql text;
BEGIN
 FOR obj IN SELECT c.oid,format('%I.%I',n.nspname,c.relname) objname,c.relowner owner,c.relacl acl
  FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
  WHERE n.nspname||'.'||c.relname=ANY(ARRAY[{quotes(tables)}])
 LOOP
  FOR g IN SELECT DISTINCT grantee FROM aclexplode(coalesce(obj.acl,acldefault('r',obj.owner))) WHERE grantee<>obj.owner LOOP
   role_sql:=CASE WHEN g.grantee=0 THEN 'PUBLIC' ELSE quote_ident(pg_get_userbyid(g.grantee)) END;
   EXECUTE format('REVOKE ALL ON TABLE %s FROM %s CASCADE',obj.objname,role_sql);
  END LOOP;
 END LOOP;
 FOR obj IN SELECT p.oid,p.oid::regprocedure::text objname,p.proowner owner,p.proacl acl
  FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
  WHERE n.nspname||'.'||p.proname=ANY(ARRAY[{quotes(functions)}])
 LOOP
  FOR g IN SELECT DISTINCT grantee FROM aclexplode(coalesce(obj.acl,acldefault('f',obj.owner))) WHERE grantee<>obj.owner LOOP
   role_sql:=CASE WHEN g.grantee=0 THEN 'PUBLIC' ELSE quote_ident(pg_get_userbyid(g.grantee)) END;
   EXECUTE format('REVOKE ALL ON FUNCTION %s FROM %s CASCADE',obj.objname,role_sql);
  END LOOP;
 END LOOP;
END $acl$;
DO $verify$
BEGIN
 IF schoolnet_private.annual_release_enabled_v9()
 OR EXISTS(SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace CROSS JOIN LATERAL aclexplode(coalesce(c.relacl,acldefault('r',c.relowner))) a
  WHERE n.nspname||'.'||c.relname=ANY(ARRAY[{quotes(tables)}]) AND (NOT c.relrowsecurity OR a.grantee<>c.relowner))
 OR EXISTS(SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
  WHERE n.nspname||'.'||p.proname=ANY(ARRAY[{quotes(functions)}]) AND a.grantee<>p.proowner)
 THEN RAISE EXCEPTION 'Contrôle dormant/ACL échoué'; END IF;
END $verify$;
COMMIT;
"""
(HERE / "sql" / "01-application-DORMANT-REVIEW-ONLY.sql").write_text(preflight + "\n" + body + postflight)
