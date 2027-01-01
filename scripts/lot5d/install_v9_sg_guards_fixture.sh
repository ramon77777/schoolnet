#!/usr/bin/env bash
# Replay only the exact guard section of the already installed V9 SG-2/SG-3 migration.
# Never install a migration, even in a hosted sandbox.
set -euo pipefail
test "${PGHOST:-}" = 127.0.0.1
case "${PGDATABASE:-}" in schoolnet_lot5d_ci|schoolnet_lot5d_recovery_ci) ;; *) exit 1;; esac
test "$(psql -X -qAt -c 'SELECT current_database()')" = "$PGDATABASE"
work=$(mktemp)
trap 'rm -f "$work"' EXIT
source_file=supabase/migrations/20270101081624_schoolnet_sg2_sg3_free_admissions.sql
# Stop before APIs and access policies unrelated to the three cross-module triggers.
awk '/^BEGIN;/{started=1; next} /^-- Only the enrolled learner/{exit} started{print}' "$source_file" > "$work"
for fn in sg_guard_class sg_guard_enrollment sg_guard_roster; do
 test "$(grep -c "^CREATE FUNCTION schoolnet_private.$fn()" "$work")" = 1
 test "$(grep -c "^CREATE TRIGGER $fn " "$work")" = 1
done
test "$(grep -c '^ALTER TABLE public.classes ADD COLUMN max_students integer;' "$work")" = 1
# The migration's closing ACL clause also revokes these guard helpers.
grep -q '^REVOKE ALL ON FUNCTION schoolnet_private.sg_guard_class(),schoolnet_private.sg_guard_enrollment(),schoolnet_private.sg_guard_roster(),schoolnet_private.sg_next_name(uuid,bigint) FROM PUBLIC,anon,authenticated;' "$source_file"
printf '%s\n' 'REVOKE ALL ON FUNCTION schoolnet_private.sg_guard_class(),schoolnet_private.sg_guard_enrollment(),schoolnet_private.sg_guard_roster() FROM PUBLIC,anon,authenticated;' >> "$work"
psql -X -v ON_ERROR_STOP=1 --single-transaction -f "$work"
