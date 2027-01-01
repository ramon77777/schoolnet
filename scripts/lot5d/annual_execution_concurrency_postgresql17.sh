#!/usr/bin/env bash
# Independent committed test and a real pg_dump/pg_restore rehearsal.
# Runs only in the disposable GitHub Actions postgres:17 service.
set -euo pipefail
test "${PGHOST:-}" = 127.0.0.1
test "${PGDATABASE:-}" = schoolnet_lot5d_ci
test "${PGUSER:-}" = postgres
test "${GITHUB_ACTIONS:-}" = true
test "$(psql -X -qAt -c 'SELECT current_database()')" = schoolnet_lot5d_ci
test "$(docker inspect -f '{{.Config.Image}}' "$PG_SERVICE_CONTAINER")" = postgres:17-alpine
test "$(docker exec "$PG_SERVICE_CONTAINER" psql -U postgres -d postgres -X -qAt -c "SELECT current_setting('server_version_num')::int / 10000")" = 17
work=$(mktemp -d)
clone=schoolnet_lot5d_restore_ci
trap 'rm -rf "$work"; docker exec "$PG_SERVICE_CONTAINER" dropdb -U postgres --if-exists "$clone" >/dev/null 2>&1 || true' EXIT
query() { psql -X -qAt -v ON_ERROR_STOP=1 "$@"; }
# Reuse the same approved fixture, in a committed transaction this time.
printf '%s\n' 'BEGIN;' '\ir prepare_annual_execution_v9.sql' 'COMMIT;' > "$work/prepare.sql"
# \ir resolves relative to its containing file, so use the absolute fixture path.
sed -i "s|prepare_annual_execution_v9.sql|$PWD/scripts/lot5d/prepare_annual_execution_v9.sql|" "$work/prepare.sql"
query -f "$work/prepare.sql" > /dev/null
digest=$(query -c "SELECT set_config('request.jwt.claim.sub','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',false); SELECT schoolnet_private.annual_execution_plan_v9('20252025-2025-4025-8025-202520252025','20262026-2026-4026-8026-202620262026')->>'plan_digest'" | tail -1)
[[ "$digest" =~ ^[0-9a-f]{64}$ ]]
before=$(query -f scripts/lot5d/annual_execution_fingerprint.sql)
seq_before=$(query -c "SELECT last_value,is_called FROM public.student_enrollment_number_seq")
docker exec "$PG_SERVICE_CONTAINER" pg_dump -U postgres -d schoolnet_lot5d_ci --format=custom --no-owner > "$work/before.dump"
test -s "$work/before.dump"
cat > "$work/call.sql" <<'SQL'
\set ON_ERROR_STOP on
BEGIN;
SELECT set_config('request.jwt.claim.sub','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',true);
SELECT schoolnet_private.finalize_lot5d_scoped_annual_v9(
 '20252025-2025-4025-8025-202520252025','20262026-2026-4026-8026-202620262026','2026-2027',
 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',:'op'::uuid,:'digest');
SELECT pg_sleep(0.8);
COMMIT;
SQL
# A lock held independently must be refused, not circumvented. Wait until
# the named blocker reports the lock before attempting the finalizer.
PGAPPNAME=extd-fixture-blocker query -c 'BEGIN; LOCK TABLE public.school_years IN SHARE ROW EXCLUSIVE MODE; SELECT pg_sleep(5); COMMIT' > "$work/blocker" & blocker=$!
for i in $(seq 1 40); do
 if test "$(query -c "SELECT count(*) FROM pg_locks l JOIN pg_stat_activity a ON a.pid=l.pid WHERE a.application_name='extd-fixture-blocker' AND l.relation='public.school_years'::regclass AND l.granted AND l.mode='ShareRowExclusiveLock'")" = 1; then break; fi
 sleep 0.1
done
test "$(query -c "SELECT count(*) FROM pg_locks l JOIN pg_stat_activity a ON a.pid=l.pid WHERE a.application_name='extd-fixture-blocker' AND l.relation='public.school_years'::regclass AND l.granted AND l.mode='ShareRowExclusiveLock'")" = 1
if query -v digest="$digest" -v op=d0000000-0000-4000-8000-000000000001 -f "$work/call.sql" > "$work/blocked.out" 2> "$work/blocked.err"; then echo 'Lock bypass'; exit 1; fi
grep -qi 'lock timeout' "$work/blocked.err"
wait "$blocker"
test "$(query -f scripts/lot5d/annual_execution_fingerprint.sql)" = "$before"
echo 'PASS EXT-D12 verrou concurrent : échec contrôlé et empreinte inchangée'
# Two independent sessions, identical operation key, committed result once.
for tag in a b; do
 query -v digest="$digest" -v op=d0000000-0000-4000-8000-000000000001 -f "$work/call.sql" > "$work/$tag" &
 if test "$tag" = a; then a=$!; else b=$!; fi
done
wait "$a"; wait "$b"
grep '^{' "$work/a" > "$work/ar"; grep '^{' "$work/b" > "$work/br"; cmp "$work/ar" "$work/br"
test "$(query -c 'SELECT count(*) FROM public.school_year_rollover_runs')" = 1
test "$(query -c "SELECT count(*) FROM public.student_enrollments WHERE school_year_id='20262026-2026-4026-8026-202620262026' AND status='active'")" = 4
test "$(query -c 'SELECT count(*) FROM public.school_year_rollover_audit')" = 5
test "$(query -c 'SELECT count(*) FROM schoolnet_private.annual_execution_receipts_v9')" = 1
test "$(query -c 'SELECT count(*) FROM schoolnet_private.s4e1_authority_events')" = 2
if query -v digest="$digest" -v op=d0000000-0000-4000-8000-000000000002 -f "$work/call.sql" > "$work/different.out" 2> "$work/different.err"; then echo 'Different key accepted'; exit 1; fi
grep -q 'Bascule déjà enregistrée ou clé différente' "$work/different.err"
echo 'PASS EXT-D13 double exécution concurrente : un seul résultat, même reçu, autre clé refusée'
# Restore the pre-switch snapshot to a new disposable database, never to the
# live service, and compare business/audit/auth rows and enrollment sequence.
docker exec "$PG_SERVICE_CONTAINER" createdb -U postgres "$clone"
docker exec -i "$PG_SERVICE_CONTAINER" pg_restore -U postgres -d "$clone" --exit-on-error --no-owner < "$work/before.dump"
test "$(query -d "$clone" -f scripts/lot5d/annual_execution_fingerprint.sql)" = "$before"
test "$(query -d "$clone" -c "SELECT last_value,is_called FROM public.student_enrollment_number_seq")" = "$seq_before"
test "$(query -d "$clone" -c "SELECT name FROM public.school_years WHERE is_current")" = 2025-2026
test "$(query -d "$clone" -c 'SELECT count(*) FROM public.school_year_rollover_runs')" = 0
test "$(query -d "$clone" -c 'SELECT count(*) FROM schoolnet_private.s4e1_authority_events')" = 0
test "$(query -d "$clone" -c "SELECT count(*) FROM schoolnet_private.annual_rollover_decisions_v9 WHERE state='approved'")" = 5
echo 'PASS EXT-D14 sauvegarde PostgreSQL réelle restaurée, empreinte et séquence identiques'
docker exec "$PG_SERVICE_CONTAINER" dropdb -U postgres "$clone"
# The job is finished with both disposable databases. Drop only the exact
# source fixture DB after the restored snapshot has been verified.
docker exec "$PG_SERVICE_CONTAINER" dropdb -U postgres schoolnet_lot5d_ci
test "$(docker exec "$PG_SERVICE_CONTAINER" psql -U postgres -d postgres -X -qAt -c "SELECT count(*) FROM pg_database WHERE datname IN('schoolnet_lot5d_ci','schoolnet_lot5d_restore_ci')")" = 0
echo 'PASS EXT-D15 bases et données fictives supprimées après recette'
