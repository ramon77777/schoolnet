import assert from "node:assert/strict";
import test from "node:test";
import {createHash} from "node:crypto";
import {readFileSync} from "node:fs";
import {buildEdgePackages,buildProductionEdgePackages,PUBLICATION,FAMILY,PRODUCTION_ORIGIN} from "../../scripts/schoolnet-v8-s4g6c-edge-package.mjs";
test("R2.2 exact production packages modify only pinned CORS lines",()=>{
 const old=buildEdgePackages(),next=buildProductionEdgePackages();
 assert.deepEqual(next.map(b=>[b.name,b.files.length,b.verify_jwt]),[[PUBLICATION,3,true],[FAMILY,2,true]]);
 for(let i=0;i<old.length;i++){
  assert.notEqual(next[i].sha256,old[i].sha256);
  for(let j=0;j<old[i].files.length;j++){
   const a=old[i].files[j],b=next[i].files[j];assert.equal(a.name,b.name);
   const expected=a.content.replace('const ORIGINS=new Set(["http://localhost:5173","http://127.0.0.1:5173"]);','const ORIGINS=new Set(["'+PRODUCTION_ORIGIN+'"]);');
   assert.equal(b.content,expected);
  }
  assert.equal(next[i].sha256,createHash("sha256").update(JSON.stringify(next[i].files)).digest("hex"));
  console.log("R2_PRODUCTION_BUNDLE "+next[i].name+" SHA256="+next[i].sha256);
 }
 assert.throws(()=>buildProductionEdgePackages(p=>readFileSync(p,"utf8")+"\n// tampered"),/Unreviewed Edge source/);
});
