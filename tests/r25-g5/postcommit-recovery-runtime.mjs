// CI-only: retain the exact G4.3 fixture, local stack and all its previous checks.
import assert from "node:assert/strict";
import {readFileSync,writeFileSync,unlinkSync} from "node:fs";
import {resolve} from "node:path";
import {pathToFileURL} from "node:url";
import {gitBlob,normalize} from "../../scripts/schoolnet-v8-r25-g4-sql-package.mjs";
assert.equal(process.env.CI,"true");assert.equal(process.env.GITHUB_ACTIONS,"true");
assert.ok(!process.env.SUPABASE_ACCESS_TOKEN&&!process.env.SUPABASE_DB_PASSWORD);
assert.ok(["stage","run"].includes(process.argv[2]));
const original=normalize(readFileSync("tests/r25-g4/integrated-runtime.mjs","utf8"));
assert.equal(gitBlob(original),"533d68856a4fe94d023db6e4cc3affeb84c0b9bf");
const old='import {exercise} from "../r25-g4/integrated-checks.mjs";';
const next='import {exercise} from "../r25-g5/postcommit-recovery-checks.mjs";';
assert.equal(original.split(old).length,2);
const path=resolve("tests/r25-g4/.r25-postcommit-runtime-generated.mjs");
writeFileSync(path,original.replace(old,next),{flag:"wx"});
try{await import(pathToFileURL(path).href);}finally{unlinkSync(path);}
