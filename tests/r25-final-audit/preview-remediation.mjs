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
 const summary={label,commit,baselineLockSha256:hash(original[1]),candidateLockSha256:hash(buffers[1]),manifestSha256:hash(buffers[0]),manifestChanged:!original[0].equals(buffers[0]),all:all.metadata.vulnerabilities,production:prod.metadata.vulnerabilities,changedEntries:diff,remaining:Object.entries(all.vulnerabilities).map(([name,v])=>({name,severity:v.severity,fixAvailable:v.fixAvailable})),directVersions:Object.fromEntries(Object.keys({...pkg.dependencies,...pkg.devDependencies}).map(name=>[name,locked.packages["node_modules/"+name]?.version??null]))};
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
for(let i=0;i<files.length;i++)assert.ok((await readFile(join(checkout,files[i]))).equals(original[i]),"Checkout manifest changed");
console.log("PASS R25 F3-F REVIEW-ONLY dependency proposals generated; checked-in manifests unchanged. No release qualification implied.");
