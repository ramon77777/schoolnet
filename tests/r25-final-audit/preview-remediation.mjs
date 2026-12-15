// Generate reviewable dependency proposals in RUNNER_TEMP, never the checkout.
// This is resolution/audit only: no npm audit fix, no lifecycle scripts,
// no force, no source change, no push, and no automatic adoption.
import assert from "node:assert/strict";
import {spawnSync,execFileSync} from "node:child_process";
import {createHash} from "node:crypto";
import {mkdir,mkdtemp,readFile,writeFile,copyFile} from "node:fs/promises";
import {join,resolve} from "node:path";
assert.equal(process.env.CI,"true");
const checkout=process.cwd(),temp=resolve(process.env.RUNNER_TEMP);
assert.ok(temp!==checkout&&!temp.startsWith(checkout+"/"));
const out=join(temp,"schoolnet-r25-remediation-preview");
await mkdir(out,{recursive:true});
const scratch=await mkdtemp(join(temp,"schoolnet-r25-lock-preview-"));
const files=["package.json","package-lock.json"],original=await Promise.all(files.map(f=>readFile(join(checkout,f))));
const baseline=JSON.parse(original[1]),manifest=JSON.parse(original[0]);
const commit=execFileSync("git",["rev-parse","HEAD"],{encoding:"utf8"}).trim();
const hash=b=>createHash("sha256").update(b).digest("hex");
// Proposals apply only to the original lock. A reviewed committed candidate
// is qualified by the actual dependency inventory and browser jobs.
if(hash(original[1])!=="fcc1e40a260c876fbcb367f4ef8589d17e0366f4c5444c581426754c0d67f7d7"){
 await writeFile(join(out,"not-applicable.json"),JSON.stringify({commit,lockSha256:hash(original[1]),reason:"Original lock no longer checked in; current dependency inventory remains mandatory"},null,2)+"\n");
 console.log("R25 REMEDIATION PREVIEW NOT APPLICABLE: changed lock");
 process.exit(0);
}
const common=["--package-lock-only","--ignore-scripts","--no-fund","--registry=https://registry.npmjs.org"];
const npm=(cwd,args,{audit=false}={})=>{
 const result=spawnSync("npm",args,{cwd,encoding:"utf8",timeout:240000,maxBuffer:25*1024*1024,env:{...process.env,npm_config_ignore_scripts:"true"}});
 if(result.error||result.signal||result.status===null)throw Error("npm resolution/audit did not complete: "+args[0]);
 if(audit){
  let data;try{data=JSON.parse(result.stdout);}catch{throw Error("Invalid audit JSON");}
  const counts=data.metadata?.vulnerabilities;
  assert.ok([0,1].includes(result.status)&&data.auditReportVersion===2&&data.vulnerabilities&&counts&&!data.error,"Incomplete audit response");
  assert.equal(Object.keys(data.vulnerabilities).length,counts.total);
  if(result.status===0)assert.equal(counts.total,0);
  return data;
 }
 if(result.status!==0){console.error(result.stderr.slice(-4000));throw Error("npm resolver failed: "+args[0]);}
 console.log("Resolver completed: "+args[0]);
};
const targets=["@tiptap/extension-placeholder","@tiptap/extension-text-align","@tiptap/react","@tiptap/starter-kit","@tiptap/core","prosemirror-view","react-router-dom","react-router","ws","cross-spawn","brace-expansion","browserslist","flatted","js-yaml","minimatch","nanoid","picomatch","postcss","rollup","source-map-js","vite","zod","@humanfs/node","ajv","baseline-browser-mapping","postcss-selector-parser","@babel/core"];
function changes(before,after){
 const keys=new Set([...Object.keys(before.packages),...Object.keys(after.packages)]);
 return [...keys].sort().filter(k=>k&&JSON.stringify(before.packages[k])!==JSON.stringify(after.packages[k])).map(path=>({
  path,from:before.packages[path]?.version??null,to:after.packages[path]?.version??null,dev:after.packages[path]?.dev===true,
  majorChanged:!!before.packages[path]?.version&&!!after.packages[path]?.version&&before.packages[path].version.split(".")[0]!==after.packages[path].version.split(".")[0]
 }));
}
async function auditCandidate(label,cwd){
 const dest=join(out,label);await mkdir(dest,{recursive:true});
 const buffers=await Promise.all(files.map(f=>readFile(join(cwd,f))));
 const locked=JSON.parse(buffers[1]),pkg=JSON.parse(buffers[0]);
 const all=npm(cwd,["audit","--json","--audit-level=low",...common],{audit:true});
 const prod=npm(cwd,["audit","--json","--audit-level=low","--omit=dev",...common],{audit:true});
 const diff=changes(baseline,locked);
 const summary={label,commit,baselineLockSha256:hash(original[1]),candidateLockSha256:hash(buffers[1]),manifestSha256:hash(buffers[0]),manifestChanged:!original[0].equals(buffers[0]),all:all.metadata.vulnerabilities,production:prod.metadata.vulnerabilities,changedEntries:diff,remaining:Object.entries(all.vulnerabilities).map(([name,v])=>({name,severity:v.severity,fixAvailable:v.fixAvailable,installed:v.nodes.map(p=>locked.packages[p]?.version??null),via:v.via.map(a=>typeof a==="string"?a:{id:a.source,range:a.range,url:a.url})})),directVersions:Object.fromEntries(Object.keys({...pkg.dependencies,...pkg.devDependencies}).map(name=>[name,locked.packages["node_modules/"+name]?.version??null]))};
 for(let i=0;i<files.length;i++)await writeFile(join(dest,files[i]),buffers[i]);
 await writeFile(join(dest,"npm-audit-all.json"),JSON.stringify(all,null,2)+"\n");
 await writeFile(join(dest,"npm-audit-production.json"),JSON.stringify(prod,null,2)+"\n");
 await writeFile(join(dest,"summary.json"),JSON.stringify(summary,null,2)+"\n");
 console.log("R25 REMEDIATION PREVIEW "+JSON.stringify({...summary,changedEntries:diff.length,majorChangedEntries:diff.filter(x=>x.majorChanged),remaining:summary.remaining}));
 return summary;
}
const compatible=join(scratch,"compatible");await mkdir(compatible);
for(const f of files)await copyFile(join(checkout,f),join(compatible,f));
// Named updates only, respecting the existing manifest's semver ranges.
npm(compatible,["update",...targets,...common,"--no-audit","--include=dev"]);
assert.ok((await readFile(join(compatible,"package.json"))).equals(original[0]),"Compatible preview must not change declared dependencies");
await auditCandidate("A-compatible",compatible);
// KaTeX is intentionally separated: npm's audit proposes 0.19.1,
// outside the current 0.16.x range. Generate an option, not an upgrade.
const katex=join(scratch,"katex-option");await mkdir(katex);
for(const f of files)await copyFile(join(compatible,f),join(katex,f));
npm(katex,["install","katex@0.19.1","--save-exact",...common,"--no-audit"]);
const after=JSON.parse(await readFile(join(katex,"package.json"),"utf8"));
assert.deepEqual(after,{...manifest,dependencies:{...manifest.dependencies,katex:"0.19.1"}},"KaTeX option must change only KaTeX's declared version");
await auditCandidate("B-katex-option",katex);
// C: align the four peer-linked Tiptap packages in the same resolution.
// Stay on Tiptap 3 and TypeScript ESLint 8, with strict peer validation.
const aligned=join(scratch,"aligned");await mkdir(aligned);
for(const f of files)await copyFile(join(katex,f),join(aligned,f));
const tiptap=["@tiptap/extension-placeholder","@tiptap/extension-text-align","@tiptap/react","@tiptap/starter-kit"];
const bLock=JSON.parse(await readFile(join(katex,"package-lock.json"),"utf8"));
const version=bLock.packages["node_modules/@tiptap/starter-kit"].version;
assert.match(version,/^3\.\d+\.\d+$/);
assert.ok(Number(version.split(".")[1])>=31,"Tiptap version must exceed audited affected range");
function view(spec,field){
 const result=spawnSync("npm",["view",spec,field,"--json","--registry=https://registry.npmjs.org"],{cwd:aligned,encoding:"utf8",timeout:60000,maxBuffer:4*1024*1024});
 assert.equal(result.status,0,"Registry metadata lookup failed: "+spec);
 return JSON.parse(result.stdout);
}
for(const name of tiptap)assert.equal(view(name+"@"+version,"version"),version);
const versions=view("typescript-eslint@8","version");
const stable=(Array.isArray(versions)?versions:[versions]).filter(v=>/^8\.\d+\.\d+$/.test(v)).sort((a,b)=>{
 const A=a.split(".").map(Number),B=b.split(".").map(Number);return B[1]-A[1]||B[2]-A[2];
});
assert.ok(stable.length,"No stable TypeScript ESLint 8 release");
const eslintVersion=stable[0];
console.log("R25 REMEDIATION ALIGNMENT "+JSON.stringify({tiptap:version,typescriptEslint:eslintVersion,peerDependencies:view("typescript-eslint@"+eslintVersion,"peerDependencies")}));
npm(aligned,["install",...tiptap.map(name=>name+"@"+version),"--save-exact",...common,"--no-audit","--strict-peer-deps"]);
npm(aligned,["install","typescript-eslint@"+eslintVersion,"--save-dev","--save-exact",...common,"--no-audit","--strict-peer-deps"]);
const selected=JSON.parse(await readFile(join(aligned,"package.json"),"utf8"));
const expected={...manifest,dependencies:{...manifest.dependencies,katex:"0.19.1",...Object.fromEntries(tiptap.map(name=>[name,version]))},devDependencies:{...manifest.devDependencies,"typescript-eslint":eslintVersion}};
assert.deepEqual(selected,expected,"Only reviewed direct dependency declarations may change");
const c=await auditCandidate("C-aligned",aligned);
const cLock=JSON.parse(await readFile(join(aligned,"package-lock.json"),"utf8"));
for(const name of tiptap)assert.equal(cLock.packages["node_modules/"+name].version,version);
assert.equal(cLock.packages["node_modules/typescript-eslint"].version,eslintVersion);
// Exercise the exact proposal on a clean export of the actual source.
// The copy contains neither .git credentials nor hosted configuration.
const verify=join(scratch,"verification");await mkdir(verify);
const archive=join(scratch,"candidate-source.tar");
execFileSync("git",["archive","--format=tar","--output="+archive,"HEAD"]);
execFileSync("tar",["-xf",archive,"-C",verify]);
for(const f of files)await copyFile(join(aligned,f),join(verify,f));
const qualification={commit,lockSha256:c.candidateLockSha256,manifestSha256:c.manifestSha256,all:c.all,production:c.production,steps:[]};
async function persist(){await writeFile(join(out,"C-aligned","qualification.json"),JSON.stringify(qualification,null,2)+"\n");}
function run(label,cmd,args){
 const result=spawnSync(cmd,args,{cwd:verify,stdio:"inherit",timeout:300000,env:{...process.env,VITE_SUPABASE_URL:"http://127.0.0.1:54321",VITE_SUPABASE_ANON_KEY:"fixture-only-no-hosted-key",npm_config_ignore_scripts:"true"}});
 qualification.steps.push({label,status:result.status,signal:result.signal,passed:result.status===0&&!result.error});
}
run("locked install","npm",["ci","--ignore-scripts","--no-audit","--no-fund"]);
await persist();
if(qualification.steps.at(-1).passed){
 for(const script of ["lint","build","qa:s4b3b1:richtext","qa:s4b3b2","qa:s4b3b3","qa:s4b3c1"]){
  if(script==="build")run("original prebuild guard",process.execPath,["scripts/check-family-readonly.mjs"]);
  run(script,"npm",["run",script]);await persist();
 }
 run("editor, formula and routing browser smoke",process.execPath,["tests/r25-final-audit/dependency-browser.mjs"]);await persist();
}
for(const f of files)assert.ok((await readFile(join(verify,f))).equals(await readFile(join(aligned,f))),"Verified proposal manifest changed");
console.log("R25 REMEDIATION QUALIFICATION "+JSON.stringify(qualification));
if(!qualification.steps.every(s=>s.passed))process.exitCode=1;
for(let i=0;i<files.length;i++)assert.ok((await readFile(join(checkout,files[i]))).equals(original[i]),"Checkout manifest changed");
console.log("PASS R25 F3-F REVIEW-ONLY dependency proposals generated; checked-in manifests unchanged. No release qualification implied.");
