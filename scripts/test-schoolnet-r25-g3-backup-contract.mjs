import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
const s=readFileSync(new URL("./private-backups/Schoolnet-R25-G3-Export-Compatible.ps1",import.meta.url),"utf8").replace(/\r\n?/g,"\n");
test("private Windows execution, default preflight without credentials",()=>{
 for(const x of ["G3_PRIVATE_WINDOWS_ONLY","GITHUB_ACTIONS","SCHOOLNET_BACKUPS_PRIVES","ReparsePoint","G3_LOCAL_DOCKER_REQUIRED","desktop-linux","G3_ENV_OVERRIDE_PRESENT"])assert.ok(s.includes(x),x);
 assert.match(s,/\[switch\]\$RunExport/);
 assert.ok(s.indexOf("if (-not $RunExport)")<s.indexOf("Read-Host 'Existing SCHOOLNET database password'"));
 assert.match(s,/G3_PREFLIGHT_ONLY_NO_HOSTED_CONNECTION/);
});
test("pinned local CLI and fresh explicit workdir; no hosted mutations",()=>{
 assert.match(s,/supabase@3\.4\.0/);
 assert.match(s,/& \$npx --offline --yes \$cliPackage --version/);
 assert.match(s,/& \$node \$shim @Arguments/);
 assert.match(s,/pkg\.version -ne '3\.4\.0'/);
 assert.ok(s.indexOf("& $npm exec --offline")<s.indexOf("Read-Host 'Existing SCHOOLNET database password'"));
 assert.match(s,/G3_CLI_FLAGS_UNEXPECTED/);
 assert.match(s,/"--remote=\$projectRef",'--workdir',\$workdir,'--file',\$partial/);
 assert.match(s,/anttmbhaphkhmkoqsofd/);
 assert.match(s,/G3_WORKDIR_NOT_FRESH/);
 assert.doesNotMatch(s,/(?:'|")(?:(?:db push)|(?:migration repair)|(?:link)|(?:--password)|(?:--debug)|(?:--dry-run)|(?:restore)|(?:--force))(?:'|")/i);
 assert.doesNotMatch(s,/postgres(?:ql)?:\/\/[^ \r\n]+@/i);
});
test("local masked password only, fail on fallback, clear in finally",()=>{
 assert.match(s,/Read-Host .* -AsSecureString/);
 assert.match(s,/SetEnvironmentVariable\('SUPABASE_DB_PASSWORD',\$plain,'Process'\)/);
 assert.match(s,/temporary login role\|Not sending SUPABASE_DB_PASSWORD/);
 assert.match(s,/finally \{\n    \[Environment\]::SetEnvironmentVariable\('SUPABASE_DB_PASSWORD',\$null,'Process'\)/);
 assert.match(s,/ZeroFreeBSTR/);
 assert.doesNotMatch(s,/Write-Host\s+\$(plain|secret|ptr|privateLog|message)/);
});
test("all three exports, core anchors, new files and hashes only",()=>{
 for(const x of ["--role-only","--data-only","--use-copy","storage.buckets_vectors,storage.vector_indexes","G3_SCHEMA_CORE_MARKER_MISSING","G3_DATA_CORE_MARKER_MISSING","G3_OUTPUT_EXISTS","$file.partial","Get-FileHash","manifest.sha256","G3_LOGICAL_EXPORT_HASHED=3/3"])assert.ok(s.includes(x),x);
 assert.match(s,/snapshot='SEPARATE_EXPORTS_NOT_ATOMIC'/);
 assert.match(s,/restoreValidated=\$false/);
 assert.match(s,/storageBytesIncluded=\$false/);
 assert.match(s,/G3_INCOMPLETE_KEEP_PRIVATE_DO_NOT_RESTORE/);
 assert.doesNotMatch(s,/Invoke-WebRequest|Invoke-RestMethod|git push|docker exec|pg_restore/);
});
