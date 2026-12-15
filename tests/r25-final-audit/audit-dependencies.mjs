// Read-only npm advisory inventory. No audit fix, install, hosted service,
 // credentials, application activation or dependency mutation.
import assert from "node:assert/strict";
import {spawnSync,execFileSync} from "node:child_process";
import {createHash} from "node:crypto";
import {mkdir,readFile,writeFile} from "node:fs/promises";
import {join} from "node:path";
assert.equal(process.env.CI,"true");
const out=join(process.env.RUNNER_TEMP,"schoolnet-r25-final-audit");
await mkdir(out,{recursive:true});
const severity=["critical","high","moderate","low","info"];
const files=["package.json","package-lock.json"];
const source=await Promise.all(files.map(p=>readFile(p)));
const pkg=JSON.parse(source[0]),lock=JSON.parse(source[1]);
assert.ok(lock.packages&&lock.lockfileVersion>=2,"Lockfile required");
const lockSha=createHash("sha256").update(source[1]).digest("hex");
const commit=execFileSync("git",["rev-parse","HEAD"],{encoding:"utf8"}).trim();
const main="5da98dd5c139f9bf31a7facd2e89b11705b0db65";
function verifyAudit(report,label,status){
 assert.equal(report.auditReportVersion,2,label+" audit format");
 assert.ok(report.vulnerabilities&&report.metadata?.vulnerabilities,label+" audit incomplete");
 assert.ok(status===0||status===1,label+" audit exit invalid");
 const counts=report.metadata.vulnerabilities;
 for(const k of [...severity,"total"])assert.ok(Number.isInteger(counts[k])&&counts[k]>=0,label+" invalid count "+k);
 assert.equal(severity.reduce((n,k)=>n+counts[k],0),counts.total,label+" count mismatch");
 assert.equal(Object.keys(report.vulnerabilities).length,counts.total,label+" advisory package inventory incomplete");
 assert.ok(!report.error,label+" registry audit error");
 if(status===0)assert.equal(counts.total,0,label+" inconsistent clean exit");
 for(const [name,v] of Object.entries(report.vulnerabilities)){
  assert.equal(v.name,name);assert.ok(severity.includes(v.severity));assert.ok(Array.isArray(v.via)&&Array.isArray(v.nodes)&&Array.isArray(v.effects));
 }
}
async function audit(label,args){
 const result=spawnSync("npm",["audit","--json","--registry=https://registry.npmjs.org","--ignore-scripts","--no-fund","--audit-level=low",...args],{encoding:"utf8",timeout:120000,maxBuffer:25*1024*1024});
 if(result.error||result.signal||result.status===null)throw Error(label+" audit could not complete");
 let report;try{report=JSON.parse(result.stdout);}catch{throw Error(label+" registry did not return valid JSON");}
 verifyAudit(report,label,result.status);
 await writeFile(join(out,label+".json"),JSON.stringify(report,null,2)+"\n");
 return report;
}
const all=await audit("npm-audit-all",[]),prod=await audit("npm-audit-production",["--omit=dev"]);
const installedPaths=(v)=>v.nodes.map(path=>({path,version:lock.packages[path]?.version??null,dev:lock.packages[path]?.dev===true}));
const advisory=(v)=>v.via.map(x=>typeof x==="string"?{dependency:x}:{id:x.source??null,title:x.title??null,url:x.url??null,severity:x.severity??null,range:x.range??null});
function detail(name,v,scope){
 return {name,scope,severity:v.severity,direct:v.isDirect===true,declared:pkg.dependencies?.[name]??pkg.devDependencies?.[name]??null,range:v.range,installed:installedPaths(v),via:advisory(v),effects:v.effects,fixAvailable:v.fixAvailable};
}
const production=Object.entries(prod.vulnerabilities).map(([name,v])=>detail(name,v,"production-tree"));
const tooling=Object.entries(all.vulnerabilities).filter(([name])=>!Object.hasOwn(prod.vulnerabilities,name)).map(([name,v])=>detail(name,v,"not-reported-in-production-audit"));
for(const item of production)assert.ok(Object.hasOwn(all.vulnerabilities,item.name),"Production finding absent from full inventory");
const bySeverity=(a,b)=>severity.indexOf(a.severity)-severity.indexOf(b.severity)||a.name.localeCompare(b.name);
production.sort(bySeverity);tooling.sort(bySeverity);
const baseLock=execFileSync("git",["show",main+":package-lock.json"],{maxBuffer:30*1024*1024});
const baseManifest=execFileSync("git",["show",main+":package.json"],{maxBuffer:1024*1024});
const blocking=production.filter(x=>["critical","high"].includes(x.severity));
const criticalTooling=tooling.filter(x=>x.severity==="critical");
const summary={commit,baseline:main,lockSha256:lockSha,lockIdenticalToBaseline:baseLock.equals(source[1]),manifestIdenticalToBaseline:baseManifest.equals(source[0]),all:all.metadata.vulnerabilities,production:prod.metadata.vulnerabilities,toolingOnlyPackageCount:tooling.length,productionFindings:production,toolingFindings:tooling,decision:blocking.length||criticalTooling.length?"BLOCKED_HIGH_OR_CRITICAL":all.metadata.vulnerabilities.total?"REVIEW_REQUIRED":"NO_NPM_FINDINGS",productionHighOrCritical:blocking.map(x=>x.name),toolingCritical:criticalTooling.map(x=>x.name)};
for(let i=0;i<files.length;i++)assert.ok((await readFile(files[i])).equals(source[i]),files[i]+" unexpectedly changed");
await writeFile(join(out,"audit-summary.json"),JSON.stringify(summary,null,2)+"\n");
console.log("R25 F3-F AUDIT COUNTS "+JSON.stringify({commit,lockSha256:lockSha,lockIdenticalToBaseline:summary.lockIdenticalToBaseline,all:summary.all,production:summary.production,toolingOnlyPackageCount:tooling.length,decision:summary.decision}));
for(const item of [...production,...tooling]){
 const fix=item.fixAvailable===true?"compatible candidate reported (not yet verified)":item.fixAvailable===false?"no npm automatic fix":JSON.stringify(item.fixAvailable);
 console.log("R25 F3-F AUDIT PACKAGE "+JSON.stringify({scope:item.scope,name:item.name,severity:item.severity,direct:item.direct,declared:item.declared,installed:item.installed.map(x=>x.version),fix,advisories:item.via}));
}
console.log("PASS F3-F dependency inventory collected and source manifests unchanged; release decision "+summary.decision);
