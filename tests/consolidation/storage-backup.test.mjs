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

// V9: preserve the historical guard, add the separately reviewed current inventory.
import {selectReviewedInventory,V9_REVIEW,verifySnapshot} from "../../scripts/private-backups/Schoolnet-V8-Backup-Storage.mjs";
import {writeFile} from "node:fs/promises";

const v9Mini={buckets:3,objects:2,bytes:pdf.length,pilot:1,placeholderCount:1,bucketRows:[
 ["schoolnet-incident-evidence",false,1,0],
 [pilot,false,1,pdf.length],
 ["student-enrollment-documents",false,0,0],
]};
function v9Fake({publicIncident=false,wrongMarker=false,missingBucket=false}={}){
 return {
  listBuckets:async()=>({data:[
   {id:"schoolnet-incident-evidence",public:publicIncident},
   {id:pilot,public:false},
   ...(!missingBucket?[{id:"student-enrollment-documents",public:false}]:[]),
  ]}),
  from(bucket){return {
   list:async(prefix,{offset})=>({data:prefix||offset?[]:
    bucket===pilot?[obj("p",pdfName,pdf.length)]:
    bucket==="schoolnet-incident-evidence"?[obj("zero",wrongMarker?"unexpected.empty":".emptyFolderPlaceholder",0)]:[]}),
   download:async()=>({data:new Blob([bucket===pilot?pdf:Buffer.alloc(0)])}),
  }}
 };
}
test("V9 reviewed figures reconcile with exact bucket inventory; historical default unchanged",()=>{
 assert.deepEqual(selectReviewedInventory([]),{buckets:8,objects:27,bytes:87688081,pilot:3});
 assert.equal(selectReviewedInventory(["--v9-reviewed-20270102"]),V9_REVIEW);
 assert.throws(()=>selectReviewedInventory(["--v9-reviewed-20270102","secret"]),/NO_COMMAND_LINE_CREDENTIALS/);
 assert.equal(V9_REVIEW.bucketRows.length,V9_REVIEW.buckets);
 assert.equal(V9_REVIEW.bucketRows.reduce((n,b)=>n+b[2],0),V9_REVIEW.objects);
 assert.equal(V9_REVIEW.bucketRows.reduce((n,b)=>n+b[3],0),V9_REVIEW.bytes);
 assert.equal(V9_REVIEW.bucketRows.filter(b=>!b[1]).length,7);
});
test("V9 zero-byte placeholder and empty private bucket survive backup and offline verification",()=>local(async dir=>{
 const result=await copySnapshot(v9Fake(),dir,v9Mini);
 assert.deepEqual(result,await verifySnapshot(dir,v9Mini));
 const manifest=JSON.parse(await readFile(join(dir,"manifest.json"),"utf8"));
 const marker=manifest.files.find(f=>f.bytes===0);
 assert.equal((await readFile(join(dir,marker.file))).length,0);
 assert.equal(marker.sha256,sha(Buffer.alloc(0)));
 assert.equal(manifest.buckets.find(b=>b.bucket==="student-enrollment-documents").objects,0);
}));
test("V9 fails closed on bucket policy, missing empty bucket, or unexpected zero-byte object",async()=>{
 for(const options of [{publicIncident:true},{wrongMarker:true},{missingBucket:true}])await local(async dir=>{
  await assert.rejects(copySnapshot(v9Fake(options),dir,v9Mini),/STORAGE_.*REVIEW_CHANGED|STORAGE_INVENTORY_CHANGED/);
  assert.deepEqual(await readdir(dir),[]);
 });
});
test("offline verifier rejects tampered object bytes even when length is unchanged",()=>local(async dir=>{
 await copySnapshot(v9Fake(),dir,v9Mini);
 const manifest=JSON.parse(await readFile(join(dir,"manifest.json"),"utf8"));
 const file=manifest.files.find(f=>f.bucket===pilot);
 await writeFile(join(dir,file.file),Buffer.alloc(pdf.length));
 await assert.rejects(verifySnapshot(dir,v9Mini),/STORAGE_ARCHIVE_OBJECT_HASH_MISMATCH/);
}));
test("offline verifier rejects altered manifest hash and additional unmanifested files",async()=>{
 await local(async dir=>{
  await copySnapshot(v9Fake(),dir,v9Mini);
  await writeFile(join(dir,"manifest.sha256"),"0".repeat(64)+"  manifest.json\n");
  await assert.rejects(verifySnapshot(dir,v9Mini),/STORAGE_MANIFEST_HASH_MISMATCH/);
 });
 await local(async dir=>{
  await copySnapshot(v9Fake(),dir,v9Mini);
  await writeFile(join(dir,"objects","unmanifested.bin"),"extra");
  await assert.rejects(verifySnapshot(dir,v9Mini),/STORAGE_MANIFEST_TOTAL_MISMATCH/);
 });
});
