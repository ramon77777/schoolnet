#!/usr/bin/env bash
set -euo pipefail
test "${PGHOST:-}" = 127.0.0.1
test "${PGDATABASE:-}" = schoolnet_lot5d_recovery_ci
test "$(psql -X -qAt -c "SELECT count(*) FROM schoolnet_private.lot5d_recovery_receipts")" = 0
test "$(psql -X -qAt -c "SELECT count(*) FROM public.student_enrollments")" = 2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cat > "$work/call.sql" <<'SQL'
\set ON_ERROR_STOP on
BEGIN;
SELECT set_config('request.jwt.claim.sub','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',true);
SELECT schoolnet_private.recover_lot5d_enrollment(
 '10000000-0000-4000-8000-000000000099','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
 (SELECT id FROM public.student_enrollments WHERE student_id='11111111-1111-4111-8111-111111111111'
   AND school_year_id='20252025-2025-4025-8025-202520252025'),
 '11111111-1111-4111-8111-111111111111','20252025-2025-4025-8025-202520252025',
 'c0250000-0000-4000-8000-000000000025','20262026-2026-4026-8026-202620262026',
 're_enroll','c0270000-0000-4000-8000-000000000027',current_date);
SELECT pg_sleep(1.2);
COMMIT;
SQL
psql -X -qAt -f "$work/call.sql" > "$work/a" & a=$!
psql -X -qAt -f "$work/call.sql" > "$work/b" & b=$!
wait "$a"
wait "$b"
grep '^{' "$work/a" > "$work/ar"
grep '^{' "$work/b" > "$work/br"
cmp "$work/ar" "$work/br"
test "$(psql -X -qAt -c "SELECT count(*) FROM schoolnet_private.lot5d_recovery_receipts")" = 1
test "$(psql -X -qAt -c "SELECT count(*) FROM public.student_enrollments WHERE status='active' AND school_year_id='20262026-2026-4026-8026-202620262026'")" = 2
test "$(psql -X -qAt -c "SELECT count(*) FROM public.school_years WHERE is_current AND name='2026-2027'")" = 1
echo 'PASS 28 deux transactions concurrentes : reçu identique, une seule inscription, année active intacte'
