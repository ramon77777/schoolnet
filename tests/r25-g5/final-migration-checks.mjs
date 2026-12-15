// Full real local Auth/PostgREST/Storage/Edge integration AND separate committed inverse.
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {buildFinal} from "../../scripts/schoolnet-v8-r25-g5-final-migration.mjs";
import {snapshotReadOnly,baseline} from "../../scripts/schoolnet-v8-r25-g5-hosted-review.mjs";
import {gitBlob,normalize} from "../../scripts/schoolnet-v8-r25-g4-sql-package.mjs";
import {exercise as recovery} from "./postcommit-recovery-checks.mjs";
assert.equal(process.env.CI,"true");assert.equal(process.env.GITHUB_ACTIONS,"true");
assert.equal(gitBlob(normalize(readFileSync("tests/r25-g5/postcommit-recovery-checks.mjs","utf8"))),"5c253706be288149d0eb71eee29467b9003e99c8");
export async function exercise(ctx){
 const {exec,packageSql}=ctx;
 const capture=()=>JSON.parse(exec(snapshotReadOnly));
 const before=capture();
 assert.notEqual(before.catalog_sha256,baseline.catalog.catalog_sha256);
 const hosted=buildFinal(),fixture=buildFinal(before);
 assert.equal(hosted.plan.qualifiedG4Sha256,packageSql.plan.installSha256);
 assert.equal(fixture.plan.qualifiedG4Sha256,packageSql.plan.installSha256);
 assert.equal(hosted.plan.outerStatementCount,1);
 assert.equal(hosted.plan.internalCommit,false);
 assert.equal(hosted.plan.activationIncluded,false);
 assert.match(hosted.sql,/R25_G5_MAINTENANCE_WINDOW/);
 assert.match(hosted.sql,/R25_G51_CATALOG_DRIFT/);
 assert.notEqual(hosted.plan.sqlSha256,fixture.plan.sqlSha256);
 exec(hosted.sql,/R25_G5_MAINTENANCE_WINDOW|R25_G51_CATALOG_DRIFT/);
 assert.deepEqual(capture(),before);
 exec(fixture.sql,/R25_G4_ISOLATED_FIXTURE_ONLY/);
 assert.deepEqual(capture(),before);
 // This invokes the unchanged G4.3 checks, including injected failure after all
 // 36 bodies, then commits the one-statement install and exercises the tested
 // post-COMMIT inverse, five denial paths, historic values and private PDF bytes.
 await recovery({...ctx,packageSql:{...packageSql,install:fixture.sql}});
 assert.deepEqual(capture(),before);
 console.log("R25_G5_FINAL_ATOMIC_PASS: exact 36 bodies, single-statement commit, injected failure, dormant API and separate committed recovery; wrong catalog/fixture refused");
 console.log("R25_G5_FINAL_HOSTED_SHA256 "+hosted.plan.sqlSha256+" bytes="+hosted.plan.bytes);
}
