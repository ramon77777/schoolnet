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
if(process.argv[1]&&import.meta.url===pathToFileURL(process.argv[1]).href){
 const mode=process.argv[2];
 assert.ok(["manifest","publication","family"].includes(mode),"Select manifest/publication/family. Output only, no deployment.");
 const bundles=buildEdgePackages();
 const value=mode==="manifest"?bundles.map(({name,entrypoint_path,verify_jwt,files,sha256})=>({name,entrypoint_path,verify_jwt,files:files.map(f=>({name:f.name,sha256:sha("sha256",f.content)})),sha256})):bundles[mode==="publication"?0:1];
 process.stdout.write(JSON.stringify(value,null,2)+"\n");
}
