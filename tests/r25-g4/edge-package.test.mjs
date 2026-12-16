// Exact release-candidate files; no network, no real credentials.
import assert from "node:assert/strict";
import test from "node:test";
import {readFileSync,readdirSync} from "node:fs";
import {resolve,join} from "node:path";
import {pathToFileURL} from "node:url";
import {createHash} from "node:crypto";
import {gitBlob,normalize,manifestPath,manifestBlob} from "../../scripts/schoolnet-v8-r25-g4-sql-package.mjs";

const root="release-candidates/r25-g4-edge";
const officialRoot="supabase/functions";
const read=p=>normalize(readFileSync(p,"utf8"));
const pack=JSON.parse(read(root+"/manifest.json"));
const source=JSON.parse(read(manifestPath));
const ids=["schoolnet-r25-family-download","schoolnet-r25-publication","schoolnet-r25-pdf-preparation"];
const origin="https://schoolnet-snowy.vercel.app",project="https://anttmbhaphkhmkoqsofd.supabase.co";
const pin=(p,sha)=>{const s=read(p);assert.equal(gitBlob(s),sha,p);return s;};
function walk(p){return readdirSync(p,{withFileTypes:true}).flatMap(e=>e.isDirectory()?walk(join(p,e.name)):[join(p,e.name)]).map(x=>x.replaceAll("\\","/"));}
test("three exact bundles, 11 packaged files, one approved relocation, locked config",()=>{
 assert.equal(gitBlob(read(manifestPath)),manifestBlob);
 assert.equal(pack.sourceManifestBlob,manifestBlob);
 assert.equal(pack.sourceCommit,source.qualifiedCommit);
 assert.equal(pack.baseMain,source.baselineMain);
 assert.equal(pack.packageRoot,root);
 assert.equal(pack.status,"CANDIDATE_ONLY_NO_HOSTED_GO");
 assert.equal(pack.activationAuthorized,false);assert.equal(pack.deployAuthorized,false);
 assert.deepEqual(pack.bundles.map(b=>b.slug),ids);
 assert.equal(pack.productionOrigin,origin);assert.equal(pack.expectedProject,project);
 const expected=[],hashes=[];let relocations=0;
 for(const [i,b] of pack.bundles.entries()){
  const spec=source.edgeBundles[i];assert.equal(b.slug,spec.slug);
  assert.equal(b.enabledFlag,spec.enabledFlag);assert.equal(b.initialFlag,"false");assert.equal(b.verifyJwt,true);
  assert.equal(b.files.length,spec.files.length);
  for(const [j,f] of b.files.entries()){
   const src=spec.files[j];assert.equal(f.sourcePath,src.path);assert.equal(f.sourceBlob,src.gitBlobSha);
   assert.equal(f.packagePath,"supabase/functions/"+b.slug+"/"+src.packagePath);
   const original=pin(f.sourcePath,f.sourceBlob),actual=pin(root+"/"+f.packagePath,f.packageBlob);
   let expectedBody=original;
   if(b.slug===ids[2]&&src.packagePath==="index.ts"){
    assert.deepEqual(f.relocation,{from:spec.allowedPackagingChange.from,to:spec.allowedPackagingChange.to});
    assert.equal(original.split(f.relocation.from).length,2);
    expectedBody=original.replace(f.relocation.from,f.relocation.to);relocations++;
   }else{assert.equal(f.relocation,null);assert.equal(f.packageBlob,f.sourceBlob);}
   assert.equal(actual,expectedBody,f.packagePath);
   assert.equal(pin(f.packagePath,f.packageBlob),actual,"G7 official drift "+f.packagePath);
   assert.doesNotMatch(actual,/LOCAL_QA_ONLY|local-qa|enabled:\s*["']true["']/);
   expected.push(root+"/"+f.packagePath);
   hashes.push({path:f.packagePath,sha256:createHash("sha256").update(actual).digest("hex")});
  }
  const entry=read(root+"/supabase/functions/"+b.slug+"/index.ts");
  assert.match(entry,/Deno\.serve\(/);
  assert.ok(entry.includes('enabled:Deno.env.get("'+b.enabledFlag+'")'));
 }
 assert.equal(relocations,1);assert.equal(expected.length,11);
 assert.equal(new Set(pack.bundles.flatMap(b=>b.files.map(f=>f.sourcePath))).size,10);
 assert.deepEqual(walk(root+"/supabase/functions").sort(),expected.sort());
 const config='# CANDIDATE ONLY. Not linked to any hosted project. No deploy authorization.\nproject_id = "schoolnet-r25-edge-release-candidate"\n\n'+pack.bundles.map(b=>'[functions.'+b.slug+']\nenabled = true\nverify_jwt = true\nentrypoint = "./functions/'+b.slug+'/index.ts"\n').join("\n");
 assert.equal(read(root+"/supabase/config.toml"),config);
 const core=source.unchangedCorePins;
 const g7Suffix='\n# R2.5 G7 - exact hosted Edge registration; business activation remains disabled.\n'+pack.bundles.map(b=>'[functions.'+b.slug+']\nenabled = true\nverify_jwt = true\nentrypoint = "./functions/'+b.slug+'/index.ts"\n').join("\n");
 for(const p of core){
  if(p.path!=="supabase/config.toml"){pin(p.path,p.gitBlobSha);continue;}
  const current=read(p.path);
  assert.ok(current.endsWith(g7Suffix),"G7 config suffix");
  assert.equal(gitBlob(current.slice(0,-g7Suffix.length)),p.gitBlobSha,"G7 legacy config drift");
 }
 const official=walk(officialRoot).filter(p=>p.startsWith(officialRoot+"/schoolnet-r25-")).sort();
 assert.deepEqual(official,expected.map(p=>p.slice(root.length+1)).sort());
 assert.equal(JSON.parse(read("vercel.json")).git.deploymentEnabled[source.branch],false);
 assert.match(read("src/features/official-documents/lib/r25PublicationRelease.ts"),/SCHOOLNET_R25_RELEASED:\s*boolean\s*=\s*false/);
 console.log("R25_G42_PACKAGE_PASS: 3 services, 11 exact files, 10 unique sources, 1 relocation, 3 verify_jwt=true");
 console.log("R25_G42_SHA256 "+JSON.stringify(hashes));
});
const id=n=>"a1000000-0000-4000-8000-"+String(n).padStart(12,"0");
const input=[
 {caseId:id(1),publicationId:id(2)},
 {schoolId:id(1),caseId:id(2),bindingId:id(3),action:"publish",configurationVersion:1,caseVersion:3,expectedEventId:null,sha256:"a".repeat(64),operationKey:id(9)},
 {schoolId:id(1),caseId:id(2),caseVersion:3,action:"status"}
];
const request=(i,options={})=>new Request("https://fixture.invalid/function",{method:options.method??"POST",headers:{Origin:options.origin??origin,Authorization:options.token??"Bearer fixture.jwt.signature","Content-Type":"application/json"},...((options.method??"POST")==="POST"?{body:JSON.stringify(input[i])}:{})});
let serial=0;
async function withEntry(i,overrides,exercise){
 const b=pack.bundles[i],env={SUPABASE_URL:project,SUPABASE_ANON_KEY:"fixture-anon",SUPABASE_SERVICE_ROLE_KEY:"fixture-service",[b.enabledFlag]:"false",...overrides};
 const calls=[];let handler=null;
 const oldDeno=globalThis.Deno,oldFetch=globalThis.fetch;
 try{
  globalThis.Deno={env:{get:k=>env[k]},serve:h=>{assert.equal(handler,null);handler=h;}};
  globalThis.fetch=async(url,options)=>{calls.push({url,options});throw Error("FIXTURE_NETWORK_BLOCKED");};
  const entry=pathToFileURL(resolve(officialRoot,b.slug,"index.ts"));
  entry.searchParams.set("fixture",String(++serial));
  await import(entry.href);
  assert.equal(typeof handler,"function");
  await exercise(handler,calls);
 }finally{
  globalThis.fetch=oldFetch;
  if(oldDeno===undefined)delete globalThis.Deno;else globalThis.Deno=oldDeno;
 }
}
for(const [i,b] of pack.bundles.entries()){
 test(b.slug+" exact entrypoint: absent/false/invalid flag, wrong target and keys deny before network",async()=>{
  for(const overrides of [{},{[b.enabledFlag]:undefined},{[b.enabledFlag]:"TRUE"},{[b.enabledFlag]:"true",SUPABASE_URL:"http://127.0.0.1:54321"},{[b.enabledFlag]:"true",SUPABASE_URL:project+".evil.invalid"},{[b.enabledFlag]:"true",SUPABASE_SERVICE_ROLE_KEY:undefined},{[b.enabledFlag]:"true",SUPABASE_ANON_KEY:"fixture-service"}]){
   await withEntry(i,overrides,async(h,calls)=>{
    const r=await h(request(i));assert.equal(r.status,403);assert.match(r.headers.get("cache-control"),/no-store/);
    assert.equal(calls.length,0);
   });
  }
 });
 test(b.slug+" exact entrypoint: strict CORS, method, bearer and controlled Auth call",async()=>{
  await withEntry(i,{},async(h,calls)=>{
   assert.equal((await h(request(i,{origin:origin+".evil.invalid"}))).status,403);
   assert.equal((await h(request(i,{method:"GET"}))).status,405);
   assert.equal((await h(request(i,{token:""}))).status,401);
   assert.equal((await h(request(i,{method:"OPTIONS"}))).status,204);
   assert.equal(calls.length,0);
  });
  await withEntry(i,{[b.enabledFlag]:"true"},async(h,calls)=>{
   assert.equal((await h(request(i))).status,403);assert.equal(calls.length,1);
   assert.equal(calls[0].url,project+"/auth/v1/user");
   assert.equal(calls[0].options.headers.Authorization,"Bearer fixture.jwt.signature");
   assert.equal(calls[0].options.headers.apikey,"fixture-anon");
   assert.equal(calls[0].options.redirect,"error");
  });
 });
}
