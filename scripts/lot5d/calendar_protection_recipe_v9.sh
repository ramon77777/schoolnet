#!/usr/bin/env bash
# Requires the dormant recipe's already-qualified disposable PostgreSQL service.
set -euo pipefail
test "${CI:-}" = true
test "${PGHOST:-}" = 127.0.0.1
test "${PGDATABASE:-}" = schoolnet_lot5d_ci
test "${PGUSER:-}" = postgres
test -n "${PG_SERVICE_CONTAINER:-}"
for k in SUPABASE_ACCESS_TOKEN SUPABASE_DB_URL DATABASE_URL SUPABASE_PROJECT_ID SUPABASE_SERVICE_ROLE_KEY VITE_SUPABASE_URL PGSERVICE PGOPTIONS; do
 test -z "$(printenv "$k" || true)"
done
psql=(psql -X -v ON_ERROR_STOP=1)
test "$("${psql[@]}" -qAt -c 'SELECT current_database()')" = "$PGDATABASE"
test "$(docker exec "$PG_SERVICE_CONTAINER" psql -X -U postgres -d "$PGDATABASE" -qAt -c 'SELECT current_database()')" = "$PGDATABASE"
work=$(mktemp -d)
before_db=schoolnet_lot5d_calendar_before_ci
restore_db=schoolnet_lot5d_calendar_restore_ci
cleanup() {
 docker exec "$PG_SERVICE_CONTAINER" dropdb -U postgres --if-exists --force "$before_db"
 docker exec "$PG_SERVICE_CONTAINER" dropdb -U postgres --if-exists --force "$restore_db"
 rm -rf "$work"
}
trap cleanup EXIT
# Fixture-only: reproduce broad calendar ACL/RLS observed in the application catalog.
"${psql[@]}" <<'SQL'
ALTER TABLE public.school_years ENABLE ROW LEVEL SECURITY;
CREATE POLICY school_years_admin_all ON public.school_years FOR ALL TO authenticated USING(public.is_admin()) WITH CHECK(public.is_admin());
CREATE POLICY school_years_select_authenticated ON public.school_years FOR SELECT TO authenticated USING(true);
GRANT SELECT,INSERT,UPDATE,DELETE,TRUNCATE ON public.school_years TO authenticated,service_role,anon,annual_extra_probe_ci;
GRANT EXECUTE ON FUNCTION public.admin_set_current_school_year(uuid) TO service_role,annual_extra_probe_ci;
GRANT USAGE ON SCHEMA auth TO authenticated;
ALTER ROLE service_role BYPASSRLS;
CREATE FUNCTION public.fixture_calendar_updated_at() RETURNS trigger LANGUAGE plpgsql AS $$BEGIN NEW.updated_at=now(); RETURN NEW; END;$$;
CREATE TRIGGER trg_school_years_set_updated_at BEFORE UPDATE ON public.school_years FOR EACH ROW EXECUTE FUNCTION public.fixture_calendar_updated_at();
SQL
fingerprint() { PGDATABASE="$1" "${psql[@]}" -qAt -v preserve_only="$2" -f scripts/lot5d/calendar_fingerprint_v9.sql; }
dump() { docker exec "$PG_SERVICE_CONTAINER" pg_dump -U postgres -Fc "$PGDATABASE" > "$1"; }
restore() {
 docker exec "$PG_SERVICE_CONTAINER" createdb -U postgres "$1"
 docker exec -i "$PG_SERVICE_CONTAINER" pg_restore --exit-on-error -U postgres -d "$1" < "$2"
}
fingerprint "$PGDATABASE" false > "$work/before-full"
fingerprint "$PGDATABASE" true > "$work/before-preserve"
dump "$work/pre.dump"
sql=release-candidates/lot5d-annual-decisions/calendar/01-calendar-LOCK-REVIEW-ONLY.sql
legacy=$("${psql[@]}" -qAt -c "SELECT md5(pg_get_functiondef('public.admin_set_current_school_year(uuid)'::regprocedure))")
marker='-c schoolnet.calendar_install_authorization=reviewed-calendar-lock-v1'
if "${psql[@]}" -f "$sql"; then echo 'Unauthorized installation accepted'; exit 1; fi
if PGOPTIONS="$marker -c schoolnet.calendar_expected_legacy_md5=invalid" "${psql[@]}" -f "$sql"; then echo 'Stale legacy signature accepted'; exit 1; fi
fingerprint "$PGDATABASE" false > "$work/refused"
cmp "$work/before-full" "$work/refused"
echo 'PASS CALENDAR 01 unapproved/stale installs refused without modifications'
PGOPTIONS="$marker -c schoolnet.calendar_expected_legacy_md5=$legacy" "${psql[@]}" -f "$sql"
fingerprint "$PGDATABASE" true > "$work/after-preserve"
cmp "$work/before-preserve" "$work/after-preserve"
echo 'PASS CALENDAR 02 existing data, RLS, unrelated catalog and R2.5 preserved'
fingerprint "$PGDATABASE" false > "$work/after-full"
if PGOPTIONS="$marker -c schoolnet.calendar_expected_legacy_md5=$legacy" "${psql[@]}" -f "$sql"; then echo 'Repeated installation accepted'; exit 1; fi
fingerprint "$PGDATABASE" false > "$work/duplicate"
cmp "$work/after-full" "$work/duplicate"
echo 'PASS CALENDAR 03 duplicate install refused'
"${psql[@]}" -f scripts/lot5d/test_calendar_protection_v9.sql
fingerprint "$PGDATABASE" false > "$work/after-tests"
cmp "$work/after-full" "$work/after-tests"
echo 'PASS CALENDAR 05 fingerprints unchanged after adversarial tests'
# Test both archives in distinct clones; no hosted backup or restore.
dump "$work/protected.dump"
sha256sum "$work/pre.dump" "$work/protected.dump"
restore "$before_db" "$work/pre.dump"
fingerprint "$before_db" false > "$work/pre-restored"
cmp "$work/before-full" "$work/pre-restored"
echo 'PASS CALENDAR 06 pre-install backup restored exactly in isolated clone'
restore "$restore_db" "$work/protected.dump"
fingerprint "$restore_db" false > "$work/post-restored"
cmp "$work/after-full" "$work/post-restored"
PGDATABASE="$restore_db" "${psql[@]}" -f scripts/lot5d/test_calendar_protection_v9.sql
fingerprint "$restore_db" false > "$work/post-tested"
cmp "$work/after-full" "$work/post-tested"
echo 'PASS CALENDAR 07 protected backup restored exactly; guards remain effective'
cleanup
trap - EXIT
test "$(docker exec "$PG_SERVICE_CONTAINER" psql -U postgres -d postgres -X -qAt -c "SELECT count(*) FROM pg_database WHERE datname IN ('$before_db','$restore_db')")" = 0
echo 'PASS CALENDAR 08 isolated restore clones destroyed'
