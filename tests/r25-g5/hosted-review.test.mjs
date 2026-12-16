import assert from "node:assert/strict";
import test from "node:test";
import {readFileSync} from "node:fs";
import {buildReview,baseline,snapshotReadOnly} from "../../scripts/schoolnet-v8-r25-g5-hosted-review.mjs";
import {normalize} from "../../scripts/schoolnet-v8-r25-g4-sql-package.mjs";
test("hosted review preserves all 36 bodies, has unconditional STOP and no COMMIT",()=>{
 const a=buildReview(),b=buildReview();
 assert.deepEqual(a,b);
 assert.equal(a.plan.status,"HOSTED_REVIEW_BLOCKED");
 assert.equal(a.plan.hostedExecutionAuthorized,false);
 assert.equal(a.plan.commitAuthorized,false);
 assert.match(a.sql,/RAISE EXCEPTION 'R25_G51_HOSTED_GO_NOT_GRANTED';/);
 assert.match(a.sql,/R25_G51_CATALOG_DRIFT/);
 assert.ok(a.sql.indexOf("R25_G51_HOSTED_GO_NOT_GRANTED")<a.sql.indexOf("-- G4 CHECKPOINT 01"));
 assert.match(a.sql,/\nROLLBACK;\n$/);
 assert.doesNotMatch(a.sql,/^COMMIT;$/m);
 for(const step of a.g4.plan.steps){
  const s=normalize(readFileSync(step.path,"utf8")).replace(/^BEGIN;$/m,"-- G4: outer BEGIN").replace(/^COMMIT;$/m,"-- G4: outer COMMIT");
  assert.ok(a.sql.includes(s),step.path);
 }
 assert.equal(baseline.catalog.r25_relation_collisions,0);
 assert.equal(baseline.catalog.r25_routine_collisions,0);
 assert.match(snapshotReadOnly,/^BEGIN READ ONLY;/);
 assert.doesNotMatch(snapshotReadOnly,/INSERT INTO|UPDATE [a-z]|DELETE FROM|CREATE TABLE|ALTER TABLE/i);
 console.log("R25_G51_STATIC_PASS "+a.plan.reviewSha256);
});
