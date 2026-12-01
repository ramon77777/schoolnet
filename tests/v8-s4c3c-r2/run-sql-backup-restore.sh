#!/usr/bin/env bash
# SCHOOLNET V8 R2: independent PostgreSQL 17 hosts, synthetic-only school data.
# NEVER run on Windows or against a hosted database. CI-specific hard gate.
set -Eeuo pipefail
if [[ "$(printenv GITHUB_ACTIONS || true)" != true ||
      "$(printenv CI || true)" != true ||
      "$(printenv RUNNER_OS || true)" != Linux ||
      -z "$(printenv RUNNER_TEMP || true)" ||
      -z "$(printenv GITHUB_WORKSPACE || true)" ]]; then
  echo "R2_RESTORE_FAIL_CLOSED_NOT_GITHUB_CI" >&2; exit 66
fi
for forbidden in SUPABASE_DB_URL DATABASE_URL SUPABASE_ACCESS_TOKEN SUPABASE_SERVICE_ROLE_KEY; do
  if printenv "$forbidden" >/dev/null; then
    echo "R2_RESTORE_FAIL_CLOSED_HOSTED_CREDENTIAL_PRESENT" >&2; exit 67
  fi
done
SOURCE=55432
TARGET=55433
DB=schoolnet_r2_synthetic
export PGPASSWORD=schoolnet_r2_synthetic_ci_only
TMP="$(mktemp -d "$RUNNER_TEMP/schoolnet-v8-r2-XXXXXXXX")"
trap 'rm -rf "$TMP"' EXIT

# Versions are pinned, ports use localhost, and GitHub repo is mounted read-only.
pg() {
  docker run --rm --network host -e PGPASSWORD \
    -v "$GITHUB_WORKSPACE:/repo:ro" -v "$TMP:/proof" \
    -w /repo postgres:17.6 "$@"
}
sqlfile() {
  local port="$1" filename="$2"
  pg psql -X -q -v ON_ERROR_STOP=1 -h 127.0.0.1 -p "$port" \
    -U postgres -d "$DB" -f "/repo/tests/v8-s4c3c-r2/$filename"
}
stmt() {
  local port="$1" query="$2"
  pg psql -X -qAt -v ON_ERROR_STOP=1 -h 127.0.0.1 -p "$port" \
    -U postgres -d "$DB" -c "$query" | tr -d '\r'
}
ensure() {
  if [[ "$1" != "$2" ]]; then
    echo "R2_FAILURE_$3" >&2; exit 1
  fi
  echo "R2_PASS_$3"
}
ensure "$(stmt "$SOURCE" "SHOW server_version_num" | cut -c 1-2)" "17" "SOURCE_PG17"
ensure "$(stmt "$TARGET" "SHOW server_version_num" | cut -c 1-2)" "17" "TARGET_PG17"
ensure "$(stmt "$SOURCE" "SELECT to_regclass('public.profiles') IS NULL")" "t" "EMPTY_SOURCE"
ensure "$(stmt "$TARGET" "SELECT to_regclass('public.profiles') IS NULL")" "t" "EMPTY_TARGET"

sqlfile "$SOURCE" bootstrap-roles.sql
sqlfile "$TARGET" bootstrap-target-roles.sql
# The existing vetted SCHOOLNET C3C Auth fixture is reused, not rewritten.
pg psql -X -q -v ON_ERROR_STOP=1 -h 127.0.0.1 -p "$SOURCE" \
  -U postgres -d "$DB" -f /repo/tests/s4c3c35-supabase-ci/fixtures/official-averages-auth-schema.sql
sqlfile "$SOURCE" disposable-school-data.sql
sqlfile "$SOURCE" check-preexisting.sql

# PRE-MIGRATION backup BEFORE changing any official C3C object.
pg pg_dump -Fc --no-owner -h 127.0.0.1 -p "$SOURCE" \
  -U postgres -d "$DB" -f /proof/before-c3c.dump
test -s "$TMP/before-c3c.dump"
(cd "$TMP" && sha256sum before-c3c.dump > before-c3c.dump.sha256)
(cd "$TMP" && sha256sum -c before-c3c.dump.sha256)
echo "R2_PASS_PREINSTALL_ARCHIVE_CHECKSUM"

# Install BOTH existing SQL proposals in ONE transaction on source only.
pg psql -X -q -1 -v ON_ERROR_STOP=1 -h 127.0.0.1 -p "$SOURCE" \
  -U postgres -d "$DB" \
  -f /repo/supabase/proposals/s4c3c3_official_curriculum_and_general_average_kernel.sql \
  -f /repo/supabase/proposals/s4c3c3_school_admin_official_general_averages_rpc.sql
sqlfile "$SOURCE" approve-synthetic-curriculum.sql
sqlfile "$SOURCE" check-installed.sql
echo "R2_PASS_REAL_C3C_DDL_AND_AUTH_SCOPE_CONTRACT"

pg pg_dump -Fc --no-owner -h 127.0.0.1 -p "$SOURCE" \
  -U postgres -d "$DB" -f /proof/after-c3c.dump
test -s "$TMP/after-c3c.dump"
(cd "$TMP" && sha256sum after-c3c.dump > after-c3c.dump.sha256)
(cd "$TMP" && sha256sum -c after-c3c.dump.sha256)
pg pg_restore -l /proof/after-c3c.dump |
  grep -F "schoolnet_school_official_general_averages" >/dev/null
echo "R2_PASS_POSTINSTALL_ARCHIVE_SIGNATURE"

# Restore INTO ANOTHER POSTGRES HOST, not a second schema on source.
pg pg_restore --single-transaction --exit-on-error --no-owner \
  -h 127.0.0.1 -p "$TARGET" -U postgres -d "$DB" \
  /proof/after-c3c.dump
sqlfile "$TARGET" check-installed.sql
ensure "$(stmt "$SOURCE" "SELECT count(*) FROM public.assessment_submissions")" \
  "$(stmt "$TARGET" "SELECT count(*) FROM public.assessment_submissions")" \
  "SOURCE_TARGET_SUBMISSION_PARITY"
ensure "$(stmt "$TARGET" "SELECT count(*) FROM schoolnet_private.school_official_curricula")" \
  "1" "RESTORED_APPROVED_CATALOGUE"
echo "R2_PASS_INDEPENDENT_C3C_RESTORE_AND_RLS"

# Roll back via THE ORIGINAL PRE-MIGRATION BACKUP on TARGET ONLY.
# Never DROP or restore the production database.
pg dropdb -h 127.0.0.1 -p "$TARGET" -U postgres "$DB"
pg createdb -h 127.0.0.1 -p "$TARGET" -U postgres "$DB"
pg pg_restore --single-transaction --exit-on-error --no-owner \
  -h 127.0.0.1 -p "$TARGET" -U postgres -d "$DB" \
  /proof/before-c3c.dump
sqlfile "$TARGET" check-preexisting.sql
ensure "$(stmt "$SOURCE" "SELECT count(*) FROM public.profiles")" \
  "$(stmt "$TARGET" "SELECT count(*) FROM public.profiles")" "ROLLBACK_BASE_PROFILES_PARITY"
echo "R2_PASS_ROLLBACK_RESTORE_PREINSTALL_ARCHIVE"

# This proves the two proposal SQL objects and fake-data restore only.
# It does NOT prove real Schoolnet backup/GoTrue/Storage restoration.
echo "R2_ACTUAL_SQL_CANDIDATE_TESTED=TRUE"
echo "R2_INDEPENDENT_PG_DUMP_RESTORE=TRUE"
echo "R2_SYNTHETIC_ROLLBACK_VERIFIED=TRUE"
echo "R2_REAL_SUPABASE_ARCHIVE_TESTED=FALSE"
echo "R2_REAL_AUTH_OR_STORAGE_RESTORED=FALSE"
echo "R2_PRODUCTION_SQL_APPROVED=FALSE"
echo "R2_MAIN_MERGED=FALSE"
