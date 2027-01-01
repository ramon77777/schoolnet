#!/usr/bin/env bash
# Add exact S3-C student validator from the already-installed migration.
set -euo pipefail
test "${PGHOST:-}" = 127.0.0.1
test "${PGDATABASE:-}" = schoolnet_lot5d_ci
test "$(psql -X -qAt -c 'SELECT current_database()')" = "$PGDATABASE"
work=$(mktemp)
trap 'rm -f "$work"' EXIT
source_file=supabase/migrations/20261118083254_schoolnet_s3c_class_assignments.sql
awk '/^CREATE FUNCTION schoolnet_private.validate_s3c_assignment\(\)/{on=1} on{print} /^\$validate\$;/{if(on)exit}' "$source_file" > "$work"
test "$(grep -c '^CREATE FUNCTION schoolnet_private.validate_s3c_assignment()' "$work")" = 1
test "$(grep -c '^\$validate\$;' "$work")" = 1
psql -X -v ON_ERROR_STOP=1 -f scripts/lot5d/fixture_annual_execution_v9.sql
psql -X -v ON_ERROR_STOP=1 --single-transaction -f "$work" -c 'CREATE TRIGGER trg_schoolnet_s3c_student_integrity BEFORE INSERT OR UPDATE ON public.schoolnet_school_student_class_assignments FOR EACH ROW EXECUTE FUNCTION schoolnet_private.validate_s3c_assignment(); REVOKE ALL ON FUNCTION schoolnet_private.validate_s3c_assignment() FROM PUBLIC,anon,authenticated,service_role;'
