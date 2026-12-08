import test from "node:test";
import assert from "node:assert/strict";
import {mkdtemp,readFile,readdir,rm} from "node:fs/promises";
import {tmpdir} from "node:os";
import {join} from "node:path";
import {createHash} from "node:crypto";
import {inventory,copySnapshot} from "../../scripts/private-backups/Schoolnet-V8-Backup-Storage.mjs";
const sha=b=>createHash("sha256").update(b).digest("hex");
const pdf=Buffer.from("%PDF-1.4\nSPECIMEN FICTIF");
const file=Buffer.from("FICTIF");
const pilot="schoolnet-v2-pilot-private-pdf";
const pdfName="revision-1-fixture-"+sha(pdf)+".pdf";
const expected={buckets:2,objects:2,bytes:pdf.length+file.length,pilot:1};
const obj=(id,name,bytes)=>({id,name,updated_at:"2026-12-08T00:00:00Z",metadata:{size:bytes,mimetype:"application/octet-stream"}});
function fake({drift=false,wrongSize=false,badPdf=false,unsafePath=false}={}){
 let calls=0;
 return {listBuckets:async()=>{calls++;return {data:[{id:"public-test",public:true},{id:pilot,public:false}]}},
 from(bucket){return {
  list:async(prefix,{offset})=>{
   if(offset)return {data:[]};
   if(bucket===pilot)return {data:prefix?[]:[obj("p",pdfName,pdf.length)]};
   if(!prefix)return {data:[{id:null,name:unsafePath?"../escape":"nested"}]};
   return {data:[obj("f",drift&&calls>1?"changed":"file.txt",file.length)]};
  },
  download:async path=>({data:new Blob([bucket===pilot?(badPdf?Buffer.alloc(pdf.length):pdf):wrongSize?Buffer.from("bad"):file])})
 }}};
}
async function local(fn){const dir=await mkdtemp(join(tmpdir(),"schoolnet-storage-fixture-"));try{return await fn(dir)}finally{await rm(dir,{recursive:true,force:true})}}
test("recursive inventory, private and public",async()=>{const a=await inventory(fake());assert.equal(a.files.length,2);assert.equal(a.totalBytes,expected.bytes);assert.equal(a.buckets.length,2);assert.ok(a.files.some(f=>f.path==="nested/file.txt"))});
test("copy and verify exact bytes, private PDF hash and manifest",()=>local(async dir=>{
 const result=await copySnapshot(fake(),dir,expected);assert.deepEqual(result,{objects:2,bytes:expected.bytes,pilot:1});
 const raw=await readFile(join(dir,"manifest.json")),manifest=JSON.parse(raw);
 assert.ok((await readFile(join(dir,"manifest.sha256"),"utf8")).startsWith(sha(raw)));
 for(const r of manifest.files){assert.equal(sha(await readFile(join(dir,r.file))),r.sha256)}
}));
test("inventory changed before or during copy fails closed",()=>local(async dir=>{
 await assert.rejects(copySnapshot(fake(),dir,{...expected,objects:3}),/INVENTORY_CHANGED/);
 assert.deepEqual(await readdir(dir),[]);
 await assert.rejects(copySnapshot(fake({drift:true}),dir,expected),/CHANGED_DURING_COPY/);
 assert.ok(!(await readdir(dir)).includes("manifest.json"));
}));
test("size and PDF hash mismatch, no manifest",async()=>{
 for(const options of [{wrongSize:true},{badPdf:true}])await local(async dir=>{await assert.rejects(copySnapshot(fake(options),dir,expected),/MISMATCH/);assert.ok(!(await readdir(dir)).includes("manifest.json"))})
});
test("unsafe paths refused",async()=>{await assert.rejects(inventory(fake({unsafePath:true})),/PATH_UNSUPPORTED/)});
