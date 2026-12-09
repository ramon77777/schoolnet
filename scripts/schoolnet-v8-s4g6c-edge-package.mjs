// CANDIDATE ONLY: export two independently deployable file lists; no API calls.
// Pinned reviewed sources. Only the two exact relative imports are relocated.
import assert from "node:assert/strict";
import {createHash} from "node:crypto";
import {readFileSync} from "node:fs";
import {pathToFileURL} from "node:url";
export const PUBLICATION="schoolnet-pilot-publication";
export const FAMILY="schoolnet-pilot-family-download";
export const sources=[
 [PUBLICATION+"/index.ts","203dba14f7423997798280095b163a71817612fb"],
 [PUBLICATION+"/publicationTransport.mjs","31273a5846b6bfeb8a00d1e5870bafdfc4808c4d"],
 [FAMILY+"/index.ts","00f960ec095a47d0e076ea7b1fdd403070d614b9"],
 [FAMILY+"/familyDownload.mjs","a6e9656870803a4843e5115db2f54b7bf2455640"]
];
const oldPath="../"+FAMILY+"/familyDownload.mjs",newPath="./familyDownload.mjs";
const sha=(algorithm,body)=>createHash(algorithm).update(body).digest("hex");
function relocate(content){
 assert.equal(content.split(oldPath).length,2,"Expected one reviewed shared import");
 return content.replace(oldPath,newPath);
}
export function buildEdgePackages(read=p=>readFileSync(p,"utf8")){
 const files=new Map(sources.map(([path,expected])=>{
  const content=read("supabase/functions/"+path).replace(/\r\n/g,"\n");
  const b=Buffer.from(content,"utf8");
  assert.equal(sha("sha1",Buffer.concat([Buffer.from("blob "+b.length+"\0"),b])),expected,"Unreviewed Edge source: "+path);
  return [path,content];
 }));
 const shared=files.get(FAMILY+"/familyDownload.mjs");
 const file=(name,content)=>({name,content});
 const bundle=(name,files)=>{
  assert.ok(files.every(f=>/^[a-zA-Z][a-zA-Z0-9.]*$/.test(f.name)));
  for(const f of files){
   const imports=[...f.content.matchAll(/^\s*import\s+.*?\sfrom\s+"([^"]+)";/gm)].map(m=>m[1]);
   for(const spec of imports){
    if(spec.startsWith("."))assert.ok(spec.startsWith("./")&&files.some(s=>s.name===spec.slice(2)),"Unresolved local import");
    else assert.ok(["npm:@supabase/supabase-js@2.90.1","node:buffer"].includes(spec),"Unreviewed external dependency");
   }
  }
  return {name,entrypoint_path:"index.ts",verify_jwt:true,files,sha256:sha("sha256",JSON.stringify(files))};
 };
 return [
  bundle(PUBLICATION,[file("index.ts",relocate(files.get(PUBLICATION+"/index.ts"))),file("publicationTransport.mjs",relocate(files.get(PUBLICATION+"/publicationTransport.mjs"))),file("familyDownload.mjs",shared)]),
  bundle(FAMILY,[file("index.ts",files.get(FAMILY+"/index.ts")),file("familyDownload.mjs",shared)])
 ];
}
// Production packaging: the only additional reviewed transformation is replacing
// the exact legacy loopback allowlist in each transport by the official origin.
// No changes to authentication, receipts, Storage, SQL, source scope or bytes.
export const PRODUCTION_ORIGIN="https://schoolnet-snowy.vercel.app";
export function buildProductionEdgePackages(read){
 const original='const ORIGINS=new Set(["http://localhost:5173","http://127.0.0.1:5173"]);';
 const replacement='const ORIGINS=new Set(["'+PRODUCTION_ORIGIN+'"]);';
 return buildEdgePackages(read).map(bundle=>{
  let changed=0;
  const files=bundle.files.map(f=>{
   if(!["publicationTransport.mjs","familyDownload.mjs"].includes(f.name))return f;
   assert.equal(f.content.split(original).length,2,"Unexpected CORS source");
   const content=f.content.replace(original,replacement);
   assert.ok(!content.includes("http://localhost:5173")&&!content.includes("http://127.0.0.1:5173"));
   changed++;
   return {...f,content};
  });
  assert.equal(changed,bundle.name===PUBLICATION?2:1);
  return {...bundle,files,sha256:sha("sha256",JSON.stringify(files))};
 });
}
if(process.argv[1]&&import.meta.url===pathToFileURL(process.argv[1]).href){
 const requested=process.argv[2];
 assert.ok(["manifest","publication","family","production-manifest","production-publication","production-family"].includes(requested),"Select explicit bundle mode. Output only, no deployment.");
 const production=requested.startsWith("production-"),mode=production?requested.slice(11):requested;
 const bundles=production?buildProductionEdgePackages():buildEdgePackages();
 const value=mode==="manifest"?bundles.map(({name,entrypoint_path,verify_jwt,files,sha256})=>({name,entrypoint_path,verify_jwt,files:files.map(f=>({name:f.name,sha256:sha("sha256",f.content)})),sha256})):bundles[mode==="publication"?0:1];
 process.stdout.write(JSON.stringify(value,null,2)+"\n");
}
