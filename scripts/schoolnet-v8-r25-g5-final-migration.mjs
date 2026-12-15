// G5 release candidate: generation only. No connection, migration or deployment client.
// Owner authorized dormant G5, not G6/G7/G8. Actual submission is a separate guarded action.
import assert from "node:assert/strict";
import {createHash} from "node:crypto";
import {pathToFileURL} from "node:url";
import {readFileSync} from "node:fs";
import {buildReview,baseline} from "./schoolnet-v8-r25-g5-hosted-review.mjs";
import {normalize} from "./schoolnet-v8-r25-g4-sql-package.mjs";
const endOfMaintenance="2026-12-15 15:15:00+00";
const maintenanceGuard="IF clock_timestamp() < TIMESTAMPTZ '"+endOfMaintenance+"' THEN RAISE EXCEPTION 'R25_G5_MAINTENANCE_WINDOW'; END IF;";
const once=(s,a,b)=>{assert.equal(s.split(a).length,2,a);return s.replace(a,()=>b);};
const sha=s=>createHash("sha256").update(s).digest("hex");
export function buildFinal(fixture=null){
 const review=buildReview(fixture);
 assert.equal(review.g4.plan.installSha256,baseline.g4InstallSha256);
 const fixtureMode=fixture!==null;
 let body=review.sql;
 body=once(body,"-- SCHOOLNET R25 G5.1 REVIEW ONLY. DO NOT EXECUTE ON HOSTED. NO COMMIT AUTHORIZATION.\nBEGIN;\n","");
 body=once(body,"-- G5.1 review proof only. Do not persist changes.\nSELECT 'R25_G51_REVIEW_BODY_OK';\nROLLBACK;\n","-- G4 FINAL CHECKPOINT: all assertions passed, one commit follows.\n");
 body=fixtureMode
  ?once(body,"IF current_setting('schoolnet.r25_g5_review',true) IS DISTINCT FROM 'isolated-rollback-review' THEN RAISE EXCEPTION 'R25_G51_FIXTURE_ONLY'; END IF;","IF current_setting('schoolnet.r25_g4_fixture',true) IS DISTINCT FROM 'disconnected-qualification' THEN RAISE EXCEPTION 'R25_G4_ISOLATED_FIXTURE_ONLY'; END IF;")
  :once(body,"RAISE EXCEPTION 'R25_G51_HOSTED_GO_NOT_GRANTED';","NULL; -- exact catalog matched; owner's G5 authorization, maintenance guard outside body");
 // Exactly one top-level statement; no inner transaction control or swallowed errors.
 // The server's outer transaction commits it, not this script.
 assert.doesNotMatch(body,/^(?:BEGIN|COMMIT|ROLLBACK|START TRANSACTION);\s*$/gm);
 assert.equal((body.match(/^-- G4 CHECKPOINT \d\d /gm)||[]).length,36);
 assert.ok(!body.includes("$r25_g5_atomic$")&&!body.includes("$r25_g5_sql$"));
 for(const step of review.g4.plan.steps){
  const src=normalize(readFileSync(step.path,"utf8")).replace(/^BEGIN;$/m,"-- G4: outer BEGIN").replace(/^COMMIT;$/m,"-- G4: outer COMMIT");
  assert.ok(body.includes(src),step.path);
 }
 const sql="-- SCHOOLNET R25 G5 DORMANT "+(fixtureMode?"ISOLATED TEST ONLY":"HOSTED CANDIDATE")+"\n"+
  "-- One atomic statement; exact reviewed catalog; no grants or activation.\n"+
  "DO $r25_g5_atomic$\nBEGIN\n"+
  (fixtureMode?" IF current_setting('schoolnet.r25_g4_fixture',true) IS DISTINCT FROM 'disconnected-qualification' THEN RAISE EXCEPTION 'R25_G4_ISOLATED_FIXTURE_ONLY'; END IF;\n":" "+maintenanceGuard+"\n")+
  " EXECUTE $r25_g5_sql$\n"+body+"$r25_g5_sql$;\nEND $r25_g5_atomic$;\n";
 assert.ok(Buffer.byteLength(sql)<900000,"Keep a single migration below tool limit");
 assert.equal(sql.split("$r25_g5_atomic$").length,3);
 assert.equal(sql.split("$r25_g5_sql$").length,3);
 return {sql,plan:{format:"SCHOOLNET_R25_G5_ATOMIC_RELEASE_V1",mode:fixtureMode?"ISOLATED_TEST_ONLY":"DORMANT_HOSTED_CANDIDATE",projectRef:baseline.projectRef,sourceCount:36,qualifiedG4Sha256:review.g4.plan.installSha256,catalogSha256:(fixture??baseline.catalog).catalog_sha256,sqlSha256:sha(sql),bytes:Buffer.byteLength(sql),notBeforeUtc:fixtureMode?null:endOfMaintenance,outerStatementCount:1,internalCommit:false,activationIncluded:false,productionExecuted:false},g4:review.g4};
}
if(process.argv[1]&&import.meta.url===pathToFileURL(process.argv[1]).href){
 assert.ok(["sql","plan"].includes(process.argv[2]),"Generate sql or plan only");
 const p=buildFinal();
 process.stdout.write(process.argv[2]==="sql"?p.sql:JSON.stringify(p.plan,null,2)+"\n");
}
