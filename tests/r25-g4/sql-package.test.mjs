// Static checks and negative tests on the exact generated package; no DB access.
import assert from "node:assert/strict";
import test from "node:test";
import {readFileSync} from "node:fs";
import {buildPackage,manifestPath,normalize} from "../../scripts/schoolnet-v8-r25-g4-sql-package.mjs";
const read=p=>readFileSync(p,"utf8");
test("all 36 exact sources, deterministic order, one outer transaction and no activation",()=>{
 const p=buildPackage(),q=buildPackage();
 assert.deepEqual(p,q);
 assert.equal(p.plan.steps.length,36);
 assert.deepEqual(p.plan.steps.map(s=>s.order),Array.from({length:36},(_,i)=>i+1));
 assert.equal(p.plan.sourceBytes,605760);
 assert.equal(p.plan.newTables.length,13);
 assert.equal(p.plan.newFunctions.length,160);
 assert.equal(p.plan.activationIncluded,false);
 assert.equal(p.plan.officialMigrationsChanged,false);
 assert.equal((p.install.match(/^BEGIN;$/gm)||[]).length,1);
 assert.equal((p.install.match(/^COMMIT;$/gm)||[]).length,1);
 assert.equal((p.install.match(/^-- G4 CHECKPOINT \d\d /gm)||[]).length,36);
 assert.match(p.install,/R25_G4_ISOLATED_FIXTURE_ONLY/);
 assert.match(p.install,/R25_G4_LEGACY_DATA_CHANGED/);
 assert.match(p.install,/R25_G4_FUNCTION_ACL/);
 assert.doesNotMatch(p.install,/^\s*GRANT\b/im);
 assert.match(p.verifyDormant,/^BEGIN READ ONLY;/);
 for(const s of p.plan.steps){
  const expected=normalize(read(s.path)).replace(/^BEGIN;$/m,"-- G4: outer BEGIN").replace(/^COMMIT;$/m,"-- G4: outer COMMIT");
  assert.ok(p.install.includes(expected),s.path);
 }
 console.log("G4 source integrity 36/36; tables="+p.plan.newTables.length+" functions="+p.plan.newFunctions.length+" legacy="+p.plan.affectedLegacyRelations.length+" install sha256="+p.plan.installSha256);
});
test("reject manifest change, altered source bytes, missing file",()=>{
 const m=JSON.parse(read(manifestPath)),first=m.sqlCandidates[0].path;
 assert.throws(()=>buildPackage(p=>p===manifestPath?read(p)+" ":read(p)),/G4_MANIFEST_DRIFT/);
 assert.throws(()=>buildPackage(p=>p===first?read(p).replace("30s","31s"):read(p)),/G4_BLOB_DRIFT/);
 assert.throws(()=>buildPackage(p=>p===first?read(p)+"\n":read(p)),/G4_SIZE_DRIFT/);
 assert.throws(()=>buildPackage(p=>p===first?(()=>{throw Error("missing")})():read(p)),/missing/);
});
test("Windows newline normalization preserves exact Git blobs",()=>{
 assert.deepEqual(buildPackage(p=>normalize(read(p)).replace(/\n/g,"\r\n")),buildPackage());
});
