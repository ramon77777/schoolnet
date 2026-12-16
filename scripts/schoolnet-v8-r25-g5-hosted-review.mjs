// G5.1 only: deterministic text generation, no DB/network client.
// The hosted review contains an unconditional STOP even if the catalogue matches.
// The isolated trial has no COMMIT and cannot be produced by the command-line interface.
import assert from "node:assert/strict";
import {createHash} from "node:crypto";
import {readFileSync} from "node:fs";
import {pathToFileURL} from "node:url";
import {buildPackage,gitBlob,normalize} from "./schoolnet-v8-r25-g4-sql-package.mjs";
const root="release-candidates/r25-g5-hosted";
const read=p=>normalize(readFileSync(p,"utf8"));
const sha=s=>createHash("sha256").update(s).digest("hex");
const lit=s=>"'"+s.replaceAll("'","''")+"'";
const once=(s,a,b)=>{assert.equal(s.split(a).length,2,a);return s.replace(a,()=>b);};
export const baseline=JSON.parse(read(root+"/baseline.json"));
export const snapshotQuery=read(root+"/catalog-snapshot.sql").trim();
assert.equal(gitBlob(read(root+"/catalog-snapshot.sql")),"61732ec5cdd8d3672e5307cea9548019f0fc3cc1");
assert.equal(baseline.snapshotQueryBlob,"61732ec5cdd8d3672e5307cea9548019f0fc3cc1");
assert.equal(baseline.projectRef,"anttmbhaphkhmkoqsofd");
assert.equal(baseline.hostedExecutionAuthorized,false);
assert.equal(baseline.commitAuthorized,false);
export const snapshotReadOnly="BEGIN READ ONLY;\nSET LOCAL search_path=pg_catalog;\nSET LOCAL timezone='UTC';\n"+snapshotQuery+";\nCOMMIT;\n";
function validate(s){
 assert.deepEqual(Object.keys(s).sort(),Object.keys(baseline.catalog).sort());
 assert.match(s.catalog_sha256,/^[a-f0-9]{64}$/);
 assert.match(s.version_num,/^17\d{4}$/);
 assert.equal(s.database,"postgres");assert.equal(s.role,"postgres");
 for(const k of ["entries","relations","routines"])assert.ok(Number.isSafeInteger(s[k])&&s[k]>0,k);
 assert.equal(s.r25_routine_collisions,0);assert.equal(s.r25_relation_collisions,0);
 assert.equal(s.pdf_bucket_ok,true);
 assert.equal(s.private_usage.anon,false);
 for(const k of ["authenticated","service_role"])assert.equal(typeof s.private_usage[k],"boolean");
}
export function buildReview(fixture=null){
 const isFixture=fixture!==null;
 if(isFixture){
  assert.equal(process.env.CI,"true");assert.equal(process.env.GITHUB_ACTIONS,"true");
  assert.ok(!process.env.SUPABASE_ACCESS_TOKEN&&!process.env.SUPABASE_DB_PASSWORD);
 }
 const expected=fixture??baseline.catalog;
 validate(expected);
 if(isFixture)assert.notEqual(expected.catalog_sha256,baseline.catalog.catalog_sha256,"G51_FIXTURE_MUST_NOT_MATCH_HOSTED");
 const g4=buildPackage();
 assert.equal(g4.plan.installSha256,baseline.g4InstallSha256);
 assert.equal(g4.plan.installSha256,"b475b14f47a6e9ace1da89285294e630b4c7a8e5baaeb2b968db4270e2c0d665");
 const gate=isFixture
  ?"IF current_setting('schoolnet.r25_g5_review',true) IS DISTINCT FROM 'isolated-rollback-review' THEN RAISE EXCEPTION 'R25_G51_FIXTURE_ONLY'; END IF;"
  :"RAISE EXCEPTION 'R25_G51_HOSTED_GO_NOT_GRANTED';";
 const guard="DO $g51_catalog$\nDECLARE actual jsonb; old_path text:=current_setting('search_path'); old_tz text:=current_setting('TimeZone'); BEGIN\n"+
  " PERFORM set_config('search_path','pg_catalog',true); PERFORM set_config('TimeZone','UTC',true);\n"+
  " SELECT q.snapshot INTO actual FROM (\n"+snapshotQuery+"\n ) q;\n"+
  " PERFORM set_config('search_path',old_path,true); PERFORM set_config('TimeZone',old_tz,true);\n"+
  " IF actual IS DISTINCT FROM "+lit(JSON.stringify(expected))+"::jsonb THEN RAISE EXCEPTION 'R25_G51_CATALOG_DRIFT'; END IF;\n "+
  gate+"\nEND $g51_catalog$;\n";
 let sql=once(g4.install,"DO $g4_preflight$",guard+"DO $g4_preflight$");
 sql=once(sql,"IF current_setting('schoolnet.r25_g4_fixture',true) IS DISTINCT FROM 'disconnected-qualification' THEN RAISE EXCEPTION 'R25_G4_ISOLATED_FIXTURE_ONLY'; END IF;","NULL; -- G5.1 guard above; G4 body unchanged");
 sql=once(sql,"-- SCHOOLNET R25 G4.1 CANDIDATE ONLY / ISOLATED TEST ONLY. NO HOSTED GO.","-- SCHOOLNET R25 G5.1 REVIEW ONLY. DO NOT EXECUTE ON HOSTED. NO COMMIT AUTHORIZATION.");
 sql=once(sql,"-- G4 FINAL CHECKPOINT: all assertions passed, one commit follows.\nCOMMIT;\n","-- G5.1 review proof only. Do not persist changes.\nSELECT 'R25_G51_REVIEW_BODY_OK';\nROLLBACK;\n");
 assert.equal((sql.match(/^COMMIT;$/gm)||[]).length,0);
 assert.equal((sql.match(/^ROLLBACK;$/gm)||[]).length,1);
 assert.equal((sql.match(/^-- G4 CHECKPOINT \d\d /gm)||[]).length,36);
 return {sql,plan:{status:isFixture?"ISOLATED_ROLLBACK_TRIAL":"HOSTED_REVIEW_BLOCKED",catalogSha256:expected.catalog_sha256,reviewSha256:sha(sql),g4InstallSha256:g4.plan.installSha256,sourceCount:g4.plan.steps.length,hostedExecutionAuthorized:false,commitAuthorized:false},g4};
}
if(process.argv[1]&&import.meta.url===pathToFileURL(process.argv[1]).href){
 assert.ok(["snapshot","review","plan"].includes(process.argv[2]),"Choose snapshot, review or plan only");
 const p=buildReview();
 process.stdout.write(process.argv[2]==="snapshot"?snapshotReadOnly:process.argv[2]==="review"?p.sql:JSON.stringify(p.plan,null,2)+"\n");
}
