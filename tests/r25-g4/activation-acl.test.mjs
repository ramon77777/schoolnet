// Exact proposed function pair list. No credentials and no database connection.
import assert from "node:assert/strict";
import test from "node:test";
import {readFileSync} from "node:fs";
import {buildPackage,normalize} from "../../scripts/schoolnet-v8-r25-g4-sql-package.mjs";
export const proposal=JSON.parse(readFileSync("release-candidates/r25-g4-acl/manifest.json","utf8"));
export function validate(){
 const p=buildPackage();
 assert.equal(p.plan.installSha256,proposal.sqlPackageSha256);
 assert.equal(proposal.activationAuthorized,false);
 assert.equal(proposal.grantTableAccess,false);
 const expected=new Map();
 for(const s of p.plan.steps){
  const source=normalize(readFileSync(s.path,"utf8"));
  const re=/^CREATE FUNCTION (public\.[a-z_0-9]+)\(([^)]*)\)\nRETURNS [^\n]*LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS \$f\$\n SELECT (schoolnet_private\.[a-z_0-9]+)\(([^)]*)\);/gm;
  for(const m of source.matchAll(re)){
   const args=m[2]?m[2].split(",").map(x=>x.trim().split(/\s+/)):[],types=args.map(x=>x[1]).join(",");
   assert.ok(args.every(x=>x.length===2));
   assert.equal(m[4],args.map(x=>x[0]).join(","));
   const pub=m[1]+"("+types+")",priv=m[3]+"("+types+")";
   assert.ok(!expected.has(pub));expected.set(pub,priv);
  }
 }
 assert.equal(expected.size,41);
 assert.equal(proposal.pairs.length,41);
 assert.equal(new Set(proposal.pairs.map(x=>x.public)).size,41);
 assert.equal(new Set(proposal.pairs.map(x=>x.private)).size,41);
 for(const g of proposal.pairs){
  assert.equal(expected.get(g.public),g.private);
  assert.ok(p.plan.newFunctions.includes(g.public.split("(")[0]));
  assert.ok(p.plan.newFunctions.includes(g.private.split("(")[0]));
  const worker=/^public\.schoolnet_bulletin_r25_(pdf_worker|operator_worker_commit)\(/.test(g.public);
  assert.equal(g.role,worker?"service_role":"authenticated");
 }
 assert.deepEqual(p.plan.newFunctions.filter(n=>n.startsWith("public.")).sort(),proposal.pairs.map(g=>g.public.split("(")[0]).sort());
 assert.equal(proposal.pairs.filter(g=>g.role==="service_role").length,2);
 return p;
}
test("proposed least-privilege map matches all 41 exact wrappers and private counterparts",()=>{
 const p=validate();
 console.log("R25_G43_ACL_MAP_PASS: 39 authenticated pairs + 2 service-only pairs; "+(p.plan.newFunctions.length-82)+" internal functions remain closed");
});
