// Current-main smoke: keep the original historical G4 test unchanged.
// The current repository intentionally contains later lots and config sections.
import assert from "node:assert/strict";
import { readFileSync,readdirSync } from "node:fs";
import {createHash} from "node:crypto";
import {join,resolve} from "node:path";
import {test} from "node:test";
const repo=resolve(process.argv[2]??".");
const read=p=>readFileSync(join(repo,p),"utf8").replaceAll("\r\n","\n");
const blob=s=>createHash("sha1").update("blob "+Buffer.byteLength(s)+"\0").update(s).digest("hex");
const m=JSON.parse(read("release-candidates/r25-g4-edge/manifest.json"));
const config=read("supabase/config.toml");
for(const b of m.bundles){
 test(b.slug+" — exact package, official code, exact secure configuration",()=>{
  assert.equal(b.verifyJwt,true);
  assert.deepEqual(readdirSync(join(repo,"supabase/functions",b.slug)).sort(),b.files.map(f=>f.packagePath.split("/").at(-1)).sort());
  for(const f of b.files){
   const p=read("release-candidates/r25-g4-edge/"+f.packagePath);
   assert.equal(blob(p),f.packageBlob);
   assert.equal(read(f.packagePath),p);
   assert.equal(blob(read(f.sourcePath)),f.sourceBlob);
  }
  const block="[functions."+b.slug+"]";
  assert.equal(config.split(block).length,2);
  const body=config.split(block)[1].split(/^\s*\[/m)[0];
  assert.match(body,/^\s*enabled\s*=\s*true\s*$/m);
  assert.match(body,/^\s*verify_jwt\s*=\s*true\s*$/m);
  assert.ok(body.includes('entrypoint = "./functions/'+b.slug+'/index.ts"'));
 });
}
test("public business feature stays fail-closed",()=>{
 assert.match(read("src/features/official-documents/lib/r25PublicationRelease.ts"),/SCHOOLNET_R25_RELEASED:\s*boolean\s*=\s*false/);
});
test("current foundation still requires actual operational changes, not a label change",()=>{
 const src=read("supabase/proposals/r25c2b2a_pedagogical_source_CANDIDATE_ONLY.sql");
 assert.match(src,/UNIQUE\(school_id,configuration_id\)/);
 assert.match(src,/valid_until<=valid_from\+interval '7 days'/);
 assert.match(src,/cardinality\(subject_ids\) BETWEEN 1 AND 2/);
 assert.match(src,/CHECK\(school_id<>/);
 const pdf=read("supabase/functions/schoolnet-r25-pdf-preparation/schoolnetR25ProfessionalPdf.mjs");
 assert.match(pdf,/SPÉCIMEN NON OFFICIEL/);
 assert.match(pdf,/specimenOnly:true/);
});
