// Exact release-candidate files; no network, no real credentials.
import assert from "node:assert/strict";
import test from "node:test";
import {readFileSync,readdirSync} from "node:fs";
import {execFileSync} from "node:child_process";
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
   // The G7 archive stays byte-exact. V9 operational packages are pinned separately below.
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
  // Verify the historic core at the immutable qualification commit, not against later V9 changes.
  assert.equal(execFileSync("git",["rev-parse",source.qualifiedCommit+":"+p.path],{encoding:"utf8"}).trim(),p.gitBlobSha,p.path);
  if(p.path!=="supabase/config.toml")continue;
  const current=read(p.path);
  const suffixStart=current.indexOf(g7Suffix);
  assert.ok(suffixStart>=0 && current.indexOf(g7Suffix,suffixStart+1)===-1,"G7 registration retained exactly once");
  assert.equal(gitBlob(current.slice(0,suffixStart)),p.gitBlobSha,"G7 legacy config drift");
 }

 assert.equal(JSON.parse(read("vercel.json")).git.deploymentEnabled[source.branch],false);
 assert.match(read("src/features/official-documents/lib/r25PublicationRelease.ts"),/SCHOOLNET_R25_RELEASED:\s*boolean\s*=\s*false/);
 console.log("R25_G42_PACKAGE_PASS: 3 services, 11 exact files, 10 unique sources, 1 relocation, 3 verify_jwt=true");
 console.log("R25_G42_SHA256 "+JSON.stringify(hashes));
});
// V9 F.1: Supabase v5 and GitHub b3228c36 have these exact 17 deployed files.
const operationalPins={
 "supabase/functions/schoolnet-r25-family-download/index.ts": "b4e6a0c2bab7f206f084c1e33e68666c4e2ec7cb",
 "supabase/functions/schoolnet-r25-family-download/familyDownload.mjs": "1ed3976f917a08baa27b589842b9fe3098da14aa",
 "supabase/functions/schoolnet-r25-family-download/familyIO.mjs": "fe100a41dfa543228dd5b9e535e2ec74238029ef",
 "supabase/functions/schoolnet-r25-family-download/r25OperationalRelease.mjs": "7924529143e7c11ea9b9f6807864fe7f15b8e514",
 "supabase/functions/schoolnet-r25-family-download/publication.mjs": "9ed45538b4f62c423f7d2b613fb50951f601da36",
 "supabase/functions/schoolnet-r25-publication/index.ts": "74d8094172b6516111ee9492ed945cc379097ab6",
 "supabase/functions/schoolnet-r25-publication/publication.mjs": "9ed45538b4f62c423f7d2b613fb50951f601da36",
 "supabase/functions/schoolnet-r25-publication/publicationIO.mjs": "d8648133e33fbe663afb198d0d7f26e39c08b39a",
 "supabase/functions/schoolnet-r25-publication/r25OperationalRelease.mjs": "7924529143e7c11ea9b9f6807864fe7f15b8e514",
 "supabase/functions/schoolnet-r25-publication/schoolnetR25OperationalPdf.mjs": "3fdd0b6577e09b36beaea93e6c87bdb67a8a5044",
 "supabase/functions/schoolnet-r25-pdf-preparation/index.ts": "0fd629179ff03ed8bb55c242a7a29d01b8f32628",
 "supabase/functions/schoolnet-r25-pdf-preparation/pdfPreparation.mjs": "f4fa51d98bd9d52de33dbccd16089fadf8ee1170",
 "supabase/functions/schoolnet-r25-pdf-preparation/publication.mjs": "9ed45538b4f62c423f7d2b613fb50951f601da36",
 "supabase/functions/schoolnet-r25-pdf-preparation/pdfPreparationIO.mjs": "2b2c614ed3d30e32d81f24f493feb5a686a709ed",
 "supabase/functions/schoolnet-r25-pdf-preparation/schoolnetR25ProfessionalPdf.mjs": "29c1179b5990af95356b2c5abb14b64215492fb7",
 "supabase/functions/schoolnet-r25-pdf-preparation/operationalPreview.mjs": "34230fbfd20c3d854e3a2d1396872e8977a4317f",
 "supabase/functions/schoolnet-r25-pdf-preparation/schoolnetR25OperationalPdf.mjs": "3fdd0b6577e09b36beaea93e6c87bdb67a8a5044"
};
test("V9 operational files match the deployed v5 services, G7 legacy sources and JWT registrations",()=>{
 const actual=walk(officialRoot).filter(p=>p.startsWith(officialRoot+"/schoolnet-r25-")).sort();
 assert.deepEqual(actual,Object.keys(operationalPins).sort());
 for(const [path,sha] of Object.entries(operationalPins))pin(path,sha);
 const current=pin("supabase/config.toml","63304714b117f6f61eac3b229cb19fc2c091f0d9");
 for(const slug of ids){
  const section=current.split("[functions."+slug+"]").at(1)?.split("\n[")[0];
  assert.ok(section);
  assert.match(section,/^verify_jwt = true$/m);
  assert.match(section,/^enabled = true$/m);
  assert.ok(section.includes('entrypoint = "./functions/'+slug+'/index.ts"'));
 }
});
const id=n=>"a1000000-0000-4000-8000-"+String(n).padStart(12,"0");
const input=[
 {caseId:id(1),publicationId:id(2)},
 {schoolId:id(1),caseId:id(2),bindingId:id(3),action:"publish",configurationVersion:1,caseVersion:3,expectedEventId:null,sha256:"a".repeat(64),operationKey:id(9)},
 {schoolId:id(1),caseId:id(2),caseVersion:3,action:"status"}
];
const request=(i,options={})=>new Request("https://fixture.invalid/function",{method:options.method??"POST",headers:{Origin:options.origin??origin,Authorization:options.token??"Bearer fixture.jwt.signature","Content-Type":"application/json"},...((options.method??"POST")==="POST"?{body:JSON.stringify(input[i])}:{})});
let serial=0;
async function withEntry(i,overrides,exercise,entryRoot){
 const b=pack.bundles[i],env={SUPABASE_URL:project,SUPABASE_ANON_KEY:"fixture-anon",SUPABASE_SERVICE_ROLE_KEY:"fixture-service",[b.enabledFlag]:"false",...overrides};
 const calls=[];let handler=null;
 const oldDeno=globalThis.Deno,oldFetch=globalThis.fetch;
 try{
  globalThis.Deno={env:{get:k=>env[k]},serve:h=>{assert.equal(handler,null);handler=h;}};
  globalThis.fetch=async(url,options)=>{calls.push({url,options});throw Error("FIXTURE_NETWORK_BLOCKED");};
  const entry=pathToFileURL(resolve(entryRoot,b.slug,"index.ts"));
  entry.searchParams.set("fixture",String(++serial));
  await import(entry.href);
  assert.equal(typeof handler,"function");
  await exercise(handler,calls);
 }finally{
  globalThis.fetch=oldFetch;
  if(oldDeno===undefined)delete globalThis.Deno;else globalThis.Deno=oldDeno;
 }
}
for(const entryRoot of [root+"/supabase/functions",officialRoot])for(const [i,b] of pack.bundles.entries()){
 test(entryRoot+" "+b.slug+" exact entrypoint: absent/false/invalid flag, wrong target and keys deny before network",async()=>{
  for(const overrides of [{},{[b.enabledFlag]:undefined},{[b.enabledFlag]:"TRUE"},{[b.enabledFlag]:"true",SUPABASE_URL:"http://127.0.0.1:54321"},{[b.enabledFlag]:"true",SUPABASE_URL:project+".evil.invalid"},{[b.enabledFlag]:"true",SUPABASE_SERVICE_ROLE_KEY:undefined},{[b.enabledFlag]:"true",SUPABASE_ANON_KEY:"fixture-service"}]){
   await withEntry(i,overrides,async(h,calls)=>{
    const r=await h(request(i));assert.equal(r.status,403);assert.match(r.headers.get("cache-control"),/no-store/);
    assert.equal(calls.length,0);
   },entryRoot);
  }
 });
 test(entryRoot+" "+b.slug+" exact entrypoint: strict CORS, method, bearer and controlled Auth call",async()=>{
  await withEntry(i,{},async(h,calls)=>{
   assert.equal((await h(request(i,{origin:origin+".evil.invalid"}))).status,403);
   assert.equal((await h(request(i,{method:"GET"}))).status,405);
   assert.equal((await h(request(i,{token:""}))).status,401);
   assert.equal((await h(request(i,{method:"OPTIONS"}))).status,204);
   assert.equal(calls.length,0);
  },entryRoot);
  await withEntry(i,{[b.enabledFlag]:"true"},async(h,calls)=>{
   assert.equal((await h(request(i))).status,403);assert.equal(calls.length,1);
   assert.equal(calls[0].url,project+"/auth/v1/user");
   assert.equal(calls[0].options.headers.Authorization,"Bearer fixture.jwt.signature");
   assert.equal(calls[0].options.headers.apikey,"fixture-anon");
   assert.equal(calls[0].options.redirect,"error");
  },entryRoot);
 });
}
