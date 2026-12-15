// Dedicated CI-only disconnected PostgreSQL fixture. No hosted credentials or URL.
// Reuse pinned prefixes of existing qualified test fixtures, not their temporary R25 grants.
import assert from "node:assert/strict";
import {readFileSync,writeFileSync,unlinkSync} from "node:fs";
import {fileURLToPath,pathToFileURL} from "node:url";
import {dirname,join} from "node:path";
import {gitBlob,normalize} from "../../scripts/schoolnet-v8-r25-g4-sql-package.mjs";
assert.equal(process.env.CI,"true");
const pinned=(p,sha)=>{const s=normalize(readFileSync(p,"utf8"));assert.equal(gitBlob(s),sha,p);return s;};
const a=pinned("tests/r25/pedagogical-writers-disposable.mjs","6236af848a47e002330a3e015b3a900675f2ff4a");
const b=pinned("tests/r25/scoped-publication-disposable.mjs","60275f74c16c7680a173a6932dae22d5ad9015b7");
pinned("tests/s4g6c3/family-download-fixtures.sql","a3c191cacadad1da96c68eda621333a503acd6c7");
const stop=a.indexOf('exec(read("supabase/proposals/r25b_publication_configuration_CANDIDATE_ONLY.sql"));');
const start=b.indexOf(' const pdf=mig("20261202081748_schoolnet_v8_s4g6b_hosted_private_pdf.sql");');
const end=b.indexOf(' for(const name of ["r25c1_publication_binding"',start);
assert.ok(stop>0&&start>0&&end>start);
const base=a.slice(0,stop)+b.slice(start,end)+'\nexec(read("tests/s4g6c3/family-download-fixtures.sql"));\n';
const checks=[
'import {buildPackage} from "../../scripts/schoolnet-v8-r25-g4-sql-package.mjs";',
'const pack=buildPackage();',
'const marker="SET schoolnet.r25_g4_fixture=\\'disconnected-qualification\\';\\n";',
'const before=exec("SELECT md5(string_agg(c.conname||pg_get_constraintdef(c.oid),\\'|\\' ORDER BY c.conrelid,c.conname)) FROM pg_constraint c JOIN pg_class t ON t.oid=c.conrelid JOIN pg_namespace n ON n.oid=t.relnamespace WHERE n.nspname=\\'schoolnet_private\\'");',
'const noR25=()=>assert.equal(exec("SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname=\\'schoolnet_private\\' AND p.proname LIKE \\'r25_%\\'"),"0");',
'noR25();',
'exec(pack.install,/R25_G4_ISOLATED_FIXTURE_ONLY/); noR25();',
'const last="-- G4 FINAL CHECKPOINT: all assertions passed, one commit follows.\\nCOMMIT;";',
'assert.ok(pack.install.endsWith(last+"\\n"));',
'const failed=pack.install.replace(last,"DO $injected$ BEGIN RAISE EXCEPTION \\'R25_G4_INJECTED_FAILURE\\'; END $injected$;\\nCOMMIT;");',
'exec(marker+failed,/R25_G4_INJECTED_FAILURE/); noR25();',
'assert.equal(exec("SELECT md5(string_agg(c.conname||pg_get_constraintdef(c.oid),\\'|\\' ORDER BY c.conrelid,c.conname)) FROM pg_constraint c JOIN pg_class t ON t.oid=c.conrelid JOIN pg_namespace n ON n.oid=t.relnamespace WHERE n.nspname=\\'schoolnet_private\\'"),before);',
'exec(marker+pack.install);',
'exec(pack.verifyDormant);',
'exec(marker+pack.install,/R25_G4_COLLISION/);',
'exec(pack.verifyDormant);',
'console.log("R25_G4_DISCONNECTED_PASS: atomic installation, 36 checkpoints, final ACL/RLS/empty checks, injected failure rollback, repeat refusal");'
].join("\n");
const file=join(dirname(fileURLToPath(import.meta.url)),".r25-g4-dormant-generated.mjs");
writeFileSync(file,base+checks+"\n",{flag:"wx"});
try{await import(pathToFileURL(file).href);}finally{unlinkSync(file);}
