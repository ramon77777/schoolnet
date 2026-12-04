#!/usr/bin/env bash
# Synthetic-school-only isolated dump/restore of candidate local subjects SQL.
set -Eeuo pipefail
if [[ "$(printenv GITHUB_ACTIONS || true)" != true ||
      "$(printenv CI || true)" != true ||
      "$(printenv RUNNER_OS || true)" != Linux ||
      -z "$(printenv RUNNER_TEMP || true)" ||
      -z "$(printenv GITHUB_WORKSPACE || true)" ]]; then
  echo "C3C_LOCAL_FAIL_CLOSED_NOT_CI" >&2; exit 66
fi
for name in SUPABASE_DB_URL DATABASE_URL SUPABASE_SERVICE_ROLE_KEY SUPABASE_ACCESS_TOKEN PGHOST PGPORT PGUSER; do
  if printenv "$name" >/dev/null; then
    echo "C3C_LOCAL_FAIL_CLOSED_EXTERNAL_DB_ENV" >&2; exit 67
  fi
done
SOURCE=55442
TARGET=55443
DB=schoolnet_local_synthetic
export PGPASSWORD=schoolnet_local_synthetic_ci_only
TMP="$(mktemp -d "$RUNNER_TEMP/schoolnet-v8-local-c3c-XXXXXXXX")"
trap 'rm -rf "$TMP"' EXIT
pg() {
  docker run --rm --network host -e PGPASSWORD \
    -v "$GITHUB_WORKSPACE:/repo:ro" -v "$TMP:/proof" \
    -w /repo postgres:17.6 "$@"
}
stmt() {
  pg psql -X -qAt -v ON_ERROR_STOP=1 -h 127.0.0.1 -p "$1" \
    -U postgres -d "$DB" -c "$2" | tr -d '\r'
}
file() {
  pg psql -X -q -v ON_ERROR_STOP=1 -h 127.0.0.1 -p "$1" \
    -U postgres -d "$DB" -f "/repo/tests/v8-s4c3c-local-subjects/$2"
}
ensure() {
  if [[ "$1" != "$2" ]]; then echo "C3C_LOCAL_FAIL_$3" >&2; exit 1; fi
  echo "C3C_LOCAL_PASS_$3"
}
ensure "$(stmt "$SOURCE" 'SHOW server_version_num' | cut -c1-2)" 17 "SOURCE_PG17"
ensure "$(stmt "$TARGET" 'SHOW server_version_num' | cut -c1-2)" 17 "TARGET_PG17"
ensure "$(stmt "$SOURCE" "SELECT to_regclass('public.academic_subjects') IS NULL")" t "PRISTINE_SOURCE"
ensure "$(stmt "$TARGET" "SELECT to_regclass('public.academic_subjects') IS NULL")" t "PRISTINE_TARGET"
file "$SOURCE" fixture.sql
file "$SOURCE" verify-before-restore.sql
pg pg_dump -Fc --no-owner -h 127.0.0.1 -p "$SOURCE" -U postgres \
  -d "$DB" -f /proof/before-local.dump
test -s "$TMP/before-local.dump"
(cd "$TMP" && sha256sum before-local.dump > before-local.dump.sha256 && sha256sum -c before-local.dump.sha256)
pg pg_restore -l /proof/before-local.dump | grep -F 'academic_subjects' >/dev/null
echo "C3C_LOCAL_PASS_BEFORE_BACKUP"
pg psql -X -q -v ON_ERROR_STOP=1 -h 127.0.0.1 -p "$SOURCE" \
  -U postgres -d "$DB" \
  -f /repo/supabase/proposals/s4c3c_v8_school_local_academic_subjects_CANDIDATE_ONLY.sql
file "$SOURCE" assert.sql
file "$SOURCE" verify-after-restore.sql
pg pg_dump -Fc --no-owner -h 127.0.0.1 -p "$SOURCE" -U postgres \
  -d "$DB" -f /proof/after-local.dump
test -s "$TMP/after-local.dump"
(cd "$TMP" && sha256sum after-local.dump > after-local.dump.sha256 && sha256sum -c after-local.dump.sha256)
pg pg_restore -l /proof/after-local.dump | grep -F 'c3c_subject_fk_scope_guard' >/dev/null
echo "C3C_LOCAL_PASS_AFTER_BACKUP"

# Roles do not live in individual database archives; bootstrap on empty target.
stmt "$TARGET" 'CREATE ROLE authenticated NOLOGIN; CREATE ROLE anon NOLOGIN;' >/dev/null
pg pg_restore --single-transaction --exit-on-error --no-owner -h 127.0.0.1 \
  -p "$TARGET" -U postgres -d "$DB" /proof/after-local.dump
file "$TARGET" verify-after-restore.sql
ensure "$(stmt "$SOURCE" 'SELECT count(*) FROM public.academic_subjects')" \
  "$(stmt "$TARGET" 'SELECT count(*) FROM public.academic_subjects')" "SUBJECT_PARITY"
echo "C3C_LOCAL_PASS_INDEPENDENT_RESTORE"

# Destroy only a GitHub CI disposable target. NEVER any production database.
pg dropdb -h 127.0.0.1 -p "$TARGET" -U postgres "$DB"
pg createdb -h 127.0.0.1 -p "$TARGET" -U postgres "$DB"
pg pg_restore --single-transaction --exit-on-error --no-owner -h 127.0.0.1 \
  -p "$TARGET" -U postgres -d "$DB" /proof/before-local.dump
file "$TARGET" verify-before-restore.sql
echo "C3C_LOCAL_PASS_SYNTHETIC_ROLLBACK"
echo "C3C_LOCAL_REAL_PRIVATE_ARCHIVE_RESTORED=FALSE"
echo "C3C_LOCAL_GO_TRUE_STORAGE_FULL_RESTORE_PROVED=FALSE"
echo "C3C_LOCAL_PRODUCTION_SQL_APPROVED=FALSE"
