#!/usr/bin/env bash
# Dedicated disposable PG17 CI, no hosted mode or operational activation.
set -euo pipefail
test "${CI:-}" = true
test "${PGHOST:-}" = 127.0.0.1
test "${PGDATABASE:-}" = schoolnet_lot5d_ci
test "${PGUSER:-}" = postgres
for k in SUPABASE_ACCESS_TOKEN SUPABASE_DB_URL DATABASE_URL SUPABASE_PROJECT_ID SUPABASE_SERVICE_ROLE_KEY VITE_SUPABASE_URL PGSERVICE PGOPTIONS; do
 test -z "$(printenv "$k" || true)"
done
test "$(psql -X -qAt -c 'SELECT current_database()')" = "$PGDATABASE"
d=release-candidates/lot5d-annual-decisions/dormant
python3 "$d/build-dormant.py"
git diff --exit-code -- "$d/sql/01-application-DORMANT-REVIEW-ONLY.sql"
psql -X -v ON_ERROR_STOP=1 -f scripts/lot5d/fixture_postgresql17.sql
bash scripts/lot5d/install_v9_sg_guards_fixture.sh
psql -X -v ON_ERROR_STOP=1 -f scripts/lot5d/fixture_scoped_annual_v9.sql
psql -X -v ON_ERROR_STOP=1 -f scripts/lot5d/fixture_scoped_annual_decisions_v9.sql
bash scripts/lot5d/install_annual_execution_fixture.sh
# Match the production school name used by the read-only class planner.
psql -X -v ON_ERROR_STOP=1 -c 'ALTER TABLE public.schoolnet_schools ADD COLUMN name text NOT NULL'
# Simulate broader platform defaults and existing public/private R2.5 ACL.
psql -X -v ON_ERROR_STOP=1 <<'SQL'
CREATE ROLE annual_extra_probe_ci NOLOGIN;
GRANT USAGE ON SCHEMA schoolnet_private TO authenticated,annual_extra_probe_ci;
CREATE FUNCTION public.r25_annual_ci_probe() RETURNS boolean LANGUAGE sql AS $$SELECT true$$;
REVOKE ALL ON FUNCTION public.r25_annual_ci_probe() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.r25_annual_ci_probe() TO authenticated;
CREATE FUNCTION schoolnet_private.r25_annual_ci_probe() RETURNS boolean LANGUAGE sql AS $$SELECT true$$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_annual_ci_probe() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION schoolnet_private.r25_annual_ci_probe() TO service_role;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA schoolnet_private,public GRANT ALL ON TABLES TO annual_extra_probe_ci,authenticated,service_role;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA schoolnet_private,public GRANT EXECUTE ON FUNCTIONS TO annual_extra_probe_ci,authenticated,service_role;
INSERT INTO auth.users(id,email_confirmed_at,last_sign_in_at) SELECT id,now(),now() FROM public.profiles;
CREATE TABLE schoolnet_private.r25_annual_ci_scope(enabled boolean NOT NULL);
INSERT INTO schoolnet_private.r25_annual_ci_scope VALUES(true);
SQL
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# Snapshot definitions and ACLs only on existing objects, and all business data.
psql -X -qAt -f scripts/lot5d/dormant_annual_fingerprint_v9.sql > "$work/before"
sql="$d/sql/01-application-DORMANT-REVIEW-ONLY.sql"
if psql -X -v ON_ERROR_STOP=1 -f "$sql"; then echo "Unauthorized install accepted"; exit 1; fi
test "$(psql -X -qAt -c "SELECT to_regclass('schoolnet_private.annual_execution_receipts_v9') IS NULL")" = t
echo "PASS DORMANT 01 no installation without explicit owner review"
PGOPTIONS="-c schoolnet.annual_install_authorization=reviewed-dormant-v1" psql -X -v ON_ERROR_STOP=1 -f "$sql"
psql -X -qAt -f scripts/lot5d/dormant_annual_fingerprint_v9.sql > "$work/after"
cmp "$work/before" "$work/after"
echo "PASS DORMANT 02 existing records, ACLs, functions and triggers unchanged"
psql -X -v ON_ERROR_STOP=1 -f scripts/lot5d/test_dormant_annual_v9.sql
# A new installation attempt must not overwrite the first one.
if PGOPTIONS="-c schoolnet.annual_install_authorization=reviewed-dormant-v1" psql -X -v ON_ERROR_STOP=1 -f "$sql"; then echo "Duplicate install accepted"; exit 1; fi
psql -X -qAt -f scripts/lot5d/dormant_annual_fingerprint_v9.sql > "$work/final"
cmp "$work/before" "$work/final"
echo "PASS DORMANT 07 duplicate install refused, existing footprint preserved"
psql -X -qAt -v ON_ERROR_STOP=1 -f "$d/sql/00-catalog-and-class-plan-READONLY.sql" > "$work/class-plan"
python3 - "$work/class-plan" <<'PYPLAN'
import json,sys
p=json.load(open(sys.argv[1]))
assert p["source_year"]=="2025-2026" and p["target_year"]=="2026-2027"
assert p["historic_active"]==0 and p["candidate_installed"] is True
assert len(p["targets"])==2 and all(t["active_dossiers"]==1 for t in p["targets"])
assert {t["decision"]:t["target_level"] for t in p["targets"]}=={"repeat":"6e","re_enroll":"5e"}
assert {t["decision"]:t["existing_target_classes"] for t in p["targets"]}=={"repeat":["6e B"],"re_enroll":["5e A"]}
PYPLAN
echo "PASS DORMANT 08 actual read-only class planner"
