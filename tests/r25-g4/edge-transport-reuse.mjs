// Run the already-qualified transport suites against the exact staged bundles.
// Only the import target changes; tests and sources remain pinned and untouched.
import assert from "node:assert/strict";
import {readFileSync,writeFileSync,mkdtempSync,rmSync} from "node:fs";
import {resolve,join,sep} from "node:path";
import {tmpdir} from "node:os";
import {pathToFileURL} from "node:url";
import {spawnSync} from "node:child_process";
import {gitBlob,normalize} from "../../scripts/schoolnet-v8-r25-g4-sql-package.mjs";
const root="release-candidates/r25-g4-edge/supabase/functions";
const specs=[
 ["family","41e626c7b6b710755979e80221e25c03a77b850b","r25-family-edge","schoolnet-r25-family-download"],
 ["publication","d94fe4c5b1262bcb6cdb74039659f79495daea89","r25-publication-edge","schoolnet-r25-publication"],
 ["pdf-preparation","858bcd39e17067346278e78024378e0b0ca7a369","r25-publication-edge","schoolnet-r25-pdf-preparation"]
];
const dir=mkdtempSync(join(tmpdir(),"schoolnet-r25-g42-transport-"));
try{
 const files=specs.map(([name,sha,from,to])=>{
  const s=normalize(readFileSync("tests/r25/"+name+"-transport.test.mjs","utf8"));assert.equal(gitBlob(s),sha);
  const prefix="../../supabase/proposals/"+from+"/";
  assert.ok(s.includes(prefix));
  const target=pathToFileURL(resolve(root,to)+sep).href;
  const body=s.replaceAll(prefix,target);assert.ok(!body.includes("../../supabase/proposals/"));
  const out=join(dir,name+".test.mjs");writeFileSync(out,body,{flag:"wx"});return out;
 });
 const r=spawnSync(process.execPath,["--test",...files],{stdio:"inherit",timeout:120000});
 assert.equal(r.status,0,"G42_PACKAGED_TRANSPORT_FAILED");
 console.log("R25_G42_TRANSPORT_PASS: all three original suites against staged bundles");
}finally{rmSync(dir,{recursive:true,force:true});}
