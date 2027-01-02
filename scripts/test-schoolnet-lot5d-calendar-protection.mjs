import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
import { test } from 'node:test';

const page = readFileSync('src/features/admin/pages/AdminSchoolYears.tsx', 'utf8');
const sql = readFileSync('release-candidates/lot5d-annual-decisions/calendar/01-calendar-LOCK-REVIEW-ONLY.sql', 'utf8');
test('calendar retains read and inactive creation only', () => {
  assert.match(page, /\.from\("school_years"\)\s*\.select\(/);
  assert.match(page, /\.insert\(\{[\s\S]*?is_current: false,/);
  assert.doesNotMatch(page, /admin_set_current_school_year|\.delete\(|\.update\(|is_current: rows\.length/);
  assert.match(page, /to="\/app\/admin\/year-rollover"/);
  assert.match(page, /23P01/);
});
test('calendar candidate is atomic, owner-reviewed, fails closed and prevents overlap', () => {
  assert.match(sql, /BEGIN;[\s\S]*COMMIT;/);
  assert.match(sql, /current_user <> 'postgres' OR session_user <> 'postgres'/);
  assert.match(sql, /md5\(pg_get_functiondef\(oid\)\)/);
  assert.match(sql, /BEFORE INSERT OR UPDATE OR DELETE/);
  assert.match(sql, /BEFORE TRUNCATE/);
  assert.equal((sql.match(/ENABLE ALWAYS TRIGGER/g) ?? []).length, 2);
  assert.match(sql, /EXCLUDE USING gist/);
  assert.match(sql, /Legacy year activation locked/);
  assert.match(sql, /REVOKE ALL PRIVILEGES ON FUNCTION/);
  assert.doesNotMatch(sql, /UPDATE\s+public\.school_years|DELETE\s+FROM\s+public\.school_years/i);
});
