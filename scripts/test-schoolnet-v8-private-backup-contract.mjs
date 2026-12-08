import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const read = (p) => readFileSync(new URL("../" + p, import.meta.url), "utf8").replace(/\r\n?/g,"\n");
const backup = read("scripts/private-backups/Schoolnet-V8-Backup-Principal.ps1");
const restore = read("scripts/private-backups/Schoolnet-V8-Verify-Private-Restore.ps1");
const doc = read("docs/releases/SCHOOLNET_V8_S4C3C_R2_PRIVATE_BACKUP_2026-11-30.md");

test("V8 private R2: scripts are inert when imported, no credentials in files",() => {
 for (const s of [backup, restore]) {
   assert.doesNotMatch(s,/https?:\/\/.*@|postgresql:\/\/[^ \n]+@/i);
   assert.doesNotMatch(s,/supabase link|db push|migration repair|apply_migration|vercel deploy/i);
   assert.match(s,/GITHUB_ACTIONS/);
 }
 assert.doesNotMatch(backup,/\$env:PGPASSWORD\s*=/);
 assert.match(backup,/--password/);
 assert.match(backup,/Read-Host/);
});

test("V8 private R2: backup is restricted to real SCHOOLNET project not an unrelated host",() => {
 assert.match(backup,/anttmbhaphkhmkoqsofd/);
 assert.match(backup,/db\.\$projectRef\.supabase\.co/);
 assert.match(backup,/pooler\\.supabase\\.com/);
 assert.match(backup,/BACKUP_REFUSED: host\/user/);
 assert.match(backup,/5432/);
});

test("V8 private R2: no old archive overwritten and no backup committed to GitHub",() => {
 assert.match(backup,/SCHOOLNET_BACKUPS_PRIVES/);
 assert.match(backup,/Test-Path -LiteralPath \$finalPath/);
 assert.match(backup,/\.partial/);
 assert.match(backup,/--format=custom/);
 assert.match(backup,/--no-owner/);
 assert.match(backup,/Get-FileHash -LiteralPath \$finalPath -Algorithm SHA256/);
 assert.match(backup,/BACKUP_CREATED_AND_CATALOGUE_READABLE/);
});

test("V8 private R2: dump catalogue has real school and profile object checks",() => {
 assert.match(backup,/TABLE DATA\\s\+public\\s\+profiles/);
 assert.match(backup,/TABLE DATA\\s\+public\\s\+schoolnet_schools/);
 assert.match(backup,/TABLE DATA\\s\+auth\\s\+users/);
 assert.match(backup,/pgRestore --list/);
 assert.match(backup,/RESTORE_NOT_YET_VALIDATED/);
});

test("V8 private R2: restoration accepts only SHA-matched private archives",() => {
 assert.match(restore,/SCHOOLNET_V8_AVANT_C3C/);
 assert.match(restore,/SHA256/);
 assert.match(restore,/Get-FileHash/);
 assert.match(restore,/RESTORE_REFUSED: archive SHA256/);
 assert.match(restore,/SCHOOLNET_BACKUPS_PRIVES/);
});

test("V8 private R2: Docker target cannot be remote or network accessible",() => {
 assert.match(restore,/docker context show/);
 assert.match(restore,/desktop-linux/);
 assert.match(restore,/npipe:\/\//);
 assert.match(restore,/--network none/);
 assert.doesNotMatch(restore,/docker run[^\n]*\s-p\s|--publish|--network host|--volume/);
 assert.match(restore,/postgres:17\.6/);
 assert.match(restore,/docker cp/);
 assert.match(restore,/docker rm --force/);
});

test("V8 private R2: actual restore checks only existing aggregate school data",() => {
 assert.match(restore,/pg_restore --username=postgres --dbname=postgres --single-transaction --exit-on-error/);
 assert.match(restore,/public\.profiles/);
 assert.match(restore,/public\.schoolnet_schools/);
 assert.match(restore,/public\.assessment_submissions/);
 assert.match(restore,/RESTORE_NOT_VALIDATED/);
 assert.match(restore,/AUTH_SERVICE_AND_STORAGE_BYTES_NOT_RESTORED/);
});

test("V8 private R2: documentation keeps distinct product/SQL/recovery permissions",() => {
 assert.match(doc,/aucun SQL appliqué/i);
 assert.match(doc,/GO|autorisation/i);
 assert.match(doc,/main/);
 assert.match(doc,/Storage/i);
 assert.match(doc,/Aucune archive|aucune archive/i);
 assert.match(doc,/seulement|uniquement/i);
});

test("V8 private R2: official Supabase PG17 image handles pg_cron before copy",() => {
 assert.match(restore,/supabase\/postgres:17\.6\.1\.136/);
 assert.match(restore,/pg_available_extensions WHERE name='pg_cron'/);
 assert.match(restore,/SUPABASE_PG_CRON_EXTENSION_AVAILABLE/);
 assert.ok(restore.indexOf("SUPABASE_PG_CRON_EXTENSION_AVAILABLE") < restore.indexOf("docker cp"));
 assert.match(restore,/\$savedErrorAction = \$ErrorActionPreference/);
 assert.match(restore,/\$restoreExit = \$LASTEXITCODE/);
 assert.match(restore,/RESTORE_NOT_VALIDATED/);
 assert.match(doc,/supabase\/postgres:17\.6\.1\.136/);
});

const diagnose = read("scripts/private-backups/Schoolnet-V8-Diagnose-Restore-Local.ps1");
test("V8 private R2: local failure diagnostic never publishes raw SQL or private log",() => {
 assert.match(diagnose,/D:\\SCHOOLNET_BACKUPS_PRIVES/);
 assert.match(diagnose,/GITHUB_ACTIONS/);
 assert.match(diagnose,/Get-Content -LiteralPath \$log\.FullName/);
 assert.match(diagnose,/SCHOOLNET_V8_RESTORE_DIAGNOSTIC_/);
 assert.match(diagnose,/PRIVATE_RESTORE_DIAG=\$category/);
 assert.match(diagnose,/PRIVATE_RESTORE_DIAG_NO_RAW_ERROR_DISCLOSED=TRUE/);
 assert.doesNotMatch(diagnose,/Write-Host\s+(?:\$line|\$firstError|\$log\b)/);
 assert.doesNotMatch(diagnose,/^\s*(?:&\s*)?(?:Invoke-WebRequest|Invoke-RestMethod|curl\.exe|Send-MailMessage|pg_restore|pg_dump|docker|supabase)\b/im);
 assert.match(diagnose,/ROLE_MISSING/);
 assert.match(diagnose,/EXTENSION_MISSING/);
 assert.match(diagnose,/OBJECT_ALREADY_PRESENT/);
 assert.match(diagnose,/OTHER_SQL_ERROR/);
 assert.match(diagnose,/PRIVATE_RESTORE_OBJECT_KIND=\$kind/);
 assert.match(diagnose,/PRIVATE_RESTORE_OBJECT_SCOPE=\$scope/);
 assert.match(diagnose,/BUILTIN_SCHEMA/);
 assert.match(diagnose,/SCHOOLNET_SCHEMA/);
 assert.doesNotMatch(diagnose,/Write-Host\s+\$matches/);
});
