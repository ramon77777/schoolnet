// Reuse the exact qualified full Supabase fixture. Only the installation envelope changes.
import assert from "node:assert/strict";
import {readFileSync,writeFileSync,unlinkSync} from "node:fs";
import {resolve} from "node:path";
import {pathToFileURL} from "node:url";
import {gitBlob,normalize} from "../../scripts/schoolnet-v8-r25-g4-sql-package.mjs";
assert.equal(process.env.CI,"true");assert.equal(process.env.GITHUB_ACTIONS,"true");
assert.ok(!process.env.SUPABASE_ACCESS_TOKEN&&!process.env.SUPABASE_DB_PASSWORD);
assert.ok(["stage","run"].includes(process.argv[2]));
const source=normalize(readFileSync("tests/r25-g4/integrated-runtime.mjs","utf8"));
assert.equal(gitBlob(source),"533d68856a4fe94d023db6e4cc3affeb84c0b9bf");
const before='import {exercise} from "../r25-g4/integrated-checks.mjs";';
const after='import {exercise} from "../r25-g5/final-migration-checks.mjs";';
assert.equal(source.split(before).length,2);
const out=resolve("tests/r25-g4/.r25-g5-final-runtime-generated.mjs");
writeFileSync(out,source.replace(before,after),{flag:"wx"});
try{await import(pathToFileURL(out).href);}finally{unlinkSync(out);}
