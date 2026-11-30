import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

// Git for Windows may check out YAML/SQL fixtures with CRLF while CI uses LF.
// Normalize only the text read by contract tests; do not rewrite the fixtures.
const normalizeNewlines = (value) => value.replace(/\r\n?/g, "\n");
const read = (path) => normalizeNewlines(readFileSync(new URL("../" + path, import.meta.url), "utf8"));
const script = read("tests/v8-s4c3c-r2/run-sql-backup-restore.sh");
const workflow = read(".github/workflows/schoolnet-v8-s4c3c-r2-recovery-ci.yml");
const roles = read("tests/v8-s4c3c-r2/bootstrap-roles.sql");
const targetRoles = read("tests/v8-s4c3c-r2/bootstrap-target-roles.sql");
const data = read("tests/v8-s4c3c-r2/disposable-school-data.sql");
const installed = read("tests/v8-s4c3c-r2/check-installed.sql");
const original = read("tests/v8-s4c3c-r2/check-preexisting.sql");
const proposalA = read("supabase/proposals/s4c3c3_official_curriculum_and_general_average_kernel.sql");
const proposalB = read("supabase/proposals/s4c3c3_school_admin_official_general_averages_rpc.sql");
const doc = read("docs/releases/SCHOOLNET_V8_S4C3C_R2_SQL_RECOVERY_2026-11-30.md");
const pkg = JSON.parse(read("package.json"));

test("V8 R2: Windows CRLF and Linux LF yield the same workflow security checks", () => {
 const text = "source:\n        image: postgres:17.6\npermissions:\n  contents: read\n";
 const windows = text.replace(/\n/g, "\r\n");
 assert.equal(normalizeNewlines(windows), text);
 assert.match(normalizeNewlines(windows), /source:\n\s+image: postgres:17\.6/);
 assert.match(normalizeNewlines(windows), /permissions:\n  contents: read/);
});

test("V8 R2: restore executable only from isolated Linux GitHub Actions, never from Windows",() => {
 for(const s of ["GITHUB_ACTIONS","RUNNER_OS","RUNNER_TEMP","GITHUB_WORKSPACE","CI",
   "DATABASE_URL","SUPABASE_DB_URL","SUPABASE_ACCESS_TOKEN","SUPABASE_SERVICE_ROLE_KEY",
   "exit 66","exit 67"]) assert.ok(script.includes(s),"missing guard "+s);
 assert.match(script,/127\.0\.0\.1/g);
 assert.doesNotMatch(script,/supabase link|--linked|--remote|db push|migration repair|supabase\.co|curl\s|wget\s|http[s]?:\/\//i);
});

test("V8 R2: the real existing proposals are installed atomically on CI source only",() => {
 assert.match(script,/pg psql -X -q -1 -v ON_ERROR_STOP=1/);
 for(const f of ["s4c3c3_official_curriculum_and_general_average_kernel.sql",
   "s4c3c3_school_admin_official_general_averages_rpc.sql"])
   assert.ok(script.includes(f));
 assert.match(proposalA,/CREATE TABLE schoolnet_private\.school_official_curricula/);
 assert.match(proposalB,/CREATE FUNCTION public\.schoolnet_school_official_general_averages/);
 assert.match(script,/R2_ACTUAL_SQL_CANDIDATE_TESTED=TRUE/);
});

test("V8 R2: independent pinned Postgres 17 hosts and archive integrity, not a fake restore",() => {
 assert.match(workflow,/source:\n\s+image: postgres:17\.6/);
 assert.match(workflow,/target:\n\s+image: postgres:17\.6/);
 assert.match(workflow,/55432:5432/);
 assert.match(workflow,/55433:5432/);
 for(const s of ["SOURCE=55432","TARGET=55433",
 "pg pg_dump -Fc","sha256sum -c","pg pg_restore -l",
 "pg pg_restore --single-transaction --exit-on-error --no-owner",
 "pg dropdb","pg createdb","trap 'rm -rf"]) assert.ok(script.includes(s));
 assert.match(script,/R2_INDEPENDENT_PG_DUMP_RESTORE=TRUE/);
 assert.match(script,/R2_SYNTHETIC_ROLLBACK_VERIFIED=TRUE/);
});

test("V8 R2: source auth shim is identified and target obtains roles independently",() => {
 assert.match(roles,/CREATE SCHEMA auth/);
 assert.match(roles,/CREATE FUNCTION auth\.uid/);
 assert.match(roles,/CREATE ROLE authenticated/);
 assert.doesNotMatch(targetRoles,/CREATE SCHEMA auth|CREATE TABLE auth|CREATE FUNCTION auth/);
 assert.match(targetRoles,/CREATE ROLE authenticated/);
 assert.match(script,/bootstrap-roles\.sql/);
 assert.match(script,/bootstrap-target-roles\.sql/);
});

test("V8 R2: fixture contains only synthetic schools with zero and missing grades",() => {
 assert.match(data,/synthétique/);
 assert.match(data,/score,published_at/);
 assert.match(data,/'published',0,now\(\)/);
 assert.doesNotMatch(data,/schoolnet_2\.0|anttmbhaphkhmkoqsofd|@gmail|@schoolnet/);
 assert.match(installed,/R2_ZERO_AND_MISSING_CONFUSED/);
 assert.match(installed,/R2_CROSS_SCHOOL_NOT_BLOCKED/);
 assert.match(installed,/insufficient_privilege/);
});

test("V8 R2: restored functions, school grant, RLS, base grade preservation and rollback tested",() => {
 for(const s of ["school_official_curricula'::regclass","has_function_privilege",
  "has_table_privilege","school_official_general_averages","assessment_submissions",
  "R2_RESTORED_REAL_C3C_RPC_AND_RLS_OK"]) assert.ok(installed.includes(s));
 assert.match(original,/to_regclass\('schoolnet_private\.school_official_curricula'\) IS NOT NULL/);
 assert.match(original,/public\.assessment_submissions WHERE score=0/);
 assert.match(script,/check-preexisting\.sql/g);
 assert.match(script,/check-installed\.sql/g);
 assert.match(script,/R2_PASS_ROLLBACK_RESTORE_PREINSTALL_ARCHIVE/);
});

test("V8 R2: confidential actual restoration remains explicitly unproved and unauthorized",() => {
 assert.match(script,/R2_REAL_SUPABASE_ARCHIVE_TESTED=FALSE/);
 assert.match(script,/R2_REAL_AUTH_OR_STORAGE_RESTORED=FALSE/);
 assert.match(script,/R2_PRODUCTION_SQL_APPROVED=FALSE/);
 assert.match(script,/R2_MAIN_MERGED=FALSE/);
 assert.match(doc,/aucune restauration réelle/i);
 assert.match(doc,/GO SQL/i);
 assert.match(doc,/62.*54|54.*62/s);
});

test("V8 R2: GitHub CI no hosted credentials, no production or Vercel deployment",() => {
 assert.match(workflow,/permissions:\n  contents: read/);
 assert.match(workflow,/persist-credentials: false/);
 assert.match(workflow,/bash tests\/v8-s4c3c-r2\/run-sql-backup-restore\.sh/);
 assert.doesNotMatch(workflow,/secrets\.|SUPABASE_DB_URL|SUPABASE_ACCESS_TOKEN|supabase link|db push|vercel deploy|apply_migration/);
 assert.equal(pkg.scripts["qa:v8-s4c3c-r2"],
    "node --test scripts/test-schoolnet-v8-s4c3c-r2-recovery.mjs");
});
