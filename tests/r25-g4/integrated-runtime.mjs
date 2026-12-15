// G4.3-A: real Supabase local integration of the EXACT dormant SQL and Edge packages.
// No hosted calls, credentials, link or deploy. Only a disposable GitHub Actions stack.
// Reuse the previously qualified fixture and local transport guards, not its active QA bundles.
import assert from "node:assert/strict";
import {readFileSync,writeFileSync,unlinkSync} from "node:fs";
import {resolve,dirname,join} from "node:path";
import {pathToFileURL,fileURLToPath} from "node:url";
import {gitBlob,normalize,buildPackage} from "../../scripts/schoolnet-v8-r25-g4-sql-package.mjs";
assert.equal(process.env.CI,"true");
assert.equal(process.env.GITHUB_ACTIONS,"true");
assert.ok(!process.env.SUPABASE_ACCESS_TOKEN&&!process.env.SUPABASE_DB_PASSWORD,"No hosted credentials");
const pinned=(path,sha)=>{const s=normalize(readFileSync(path,"utf8"));assert.equal(gitBlob(s),sha,path);return s;};
const edgeRoot="release-candidates/r25-g4-edge";
const edgeManifest=JSON.parse(pinned(edgeRoot+"/manifest.json","0dbc19d91abef44575e6486859872ed5cadd4a9c"));
const exact={};
for(const b of edgeManifest.bundles){
 assert.equal(b.verifyJwt,true);assert.equal(b.initialFlag,"false");
 exact[b.slug]={};
 for(const f of b.files)exact[b.slug][f.packagePath.split("/").at(-1)]=pinned(edgeRoot+"/"+f.packagePath,f.packageBlob);
}
assert.deepEqual(Object.keys(exact),["schoolnet-r25-family-download","schoolnet-r25-publication","schoolnet-r25-pdf-preparation"]);
assert.equal(Object.values(exact).flatMap(Object.keys).length,11);
pinned("tests/s4c3c35-supabase-ci/supabase/config.toml","35fc9f0c3544999e3c61253a38efd02e398d1a33");
const oldKit=pinned("tests/r25/real-family-runtime-kit.mjs","002a886b8d0b38b7f3c100c6c114f4ed4194ec04");
const once=(s,from,to)=>{assert.equal(s.split(from).length,2,from);return s.replace(from,()=>to);};
const cut=(s,a,b)=>{const i=s.indexOf(a),j=s.indexOf(b,i+a.length);assert.ok(i>=0&&j>i,a);return s.slice(i,j);};
let kit=once(oldKit,"[closed,local,workerClosed,workerLocal,prepClosed,prepLocal]",JSON.stringify(Object.keys(exact)));
const bundleCode=cut(kit,"function bundles(){","function bundleDir(");
kit=once(kit,bundleCode,"function bundles(){return "+JSON.stringify(exact)+";}\n");
const tail=kit.indexOf(' const core=await import(pathToFileURL(join(bundleDir("node-local-qa")');
assert.ok(tail>0);
kit=kit.slice(0,tail)+" return {exec,q,session,claims,user,rpc,callEdge,assertPrivate,http,authHeaders,env,BUCKET};\n}\n";
const folder=resolve(dirname(fileURLToPath(import.meta.url)),"../r25");
const kitFile=join(folder,".r25-g43-kit-generated.mjs");
const runnerFile=join(folder,".r25-g43-run-generated.mjs");
const created=[];
try{
 writeFileSync(kitFile,kit,{flag:"wx"});created.push(kitFile);
 const qaKit=await import(pathToFileURL(kitFile).href);
 if(process.argv[2]==="stage"){
  qaKit.stage();
  console.log("R25_G43_STAGE: exact 3 packaged slugs, no local-enabled variants");
 }else if(process.argv[2]==="run"){
  const a=pinned("tests/r25/pedagogical-writers-disposable.mjs","6236af848a47e002330a3e015b3a900675f2ff4a");
  const b=pinned("tests/r25/scoped-publication-disposable.mjs","60275f74c16c7680a173a6932dae22d5ad9015b7");
  pinned("tests/s4g6c3/family-download-fixtures.sql","a3c191cacadad1da96c68eda621333a503acd6c7");
  let base=a.slice(0,a.indexOf('exec(read("supabase/proposals/r25b_publication_configuration_CANDIDATE_ONLY.sql"));'));
  assert.ok(base.length>5000);
  base=once(base,cut(base,"const id=process.env.SCHOOLNET_R25_PED_CONTAINER;","const school=q(1)"),
   'import {openLocalFixture} from "./.r25-g43-kit-generated.mjs";\nconst qa=await openLocalFixture();\nconst {exec,q,session,claims}=qa;\nconst read=p=>readFileSync(p,"utf8"),mig=p=>read("supabase/migrations/"+p),lit=s=>"\\'"+String(s).replaceAll("\\'","\\'\\'")+"\\'";\n'.replaceAll("\\'","'"));
  base=once(base,cut(base,"const session=n=>","const owner="),"");
  base=once(base,cut(base,"exec(\x60CREATE ROLE anon NOLOGIN;","const schema=read("),"");
  let pdf=cut(b,' const pdf=mig("20261202081748_schoolnet_v8_s4g6b_hosted_private_pdf.sql");',' for(const name of ["r25c1_publication_binding"');
  pdf=once(pdf,cut(pdf,' exec("CREATE SCHEMA storage;',' exec(cut(pdf,'),"");
  let seed=cut(a,'exec("INSERT INTO public.schoolnet_schools','const mode=process.env.SCHOOLNET_R25_PED_MODE;');
  const fake='INSERT INTO auth.users(id,email_confirmed_at) VALUES("+q(n)+",now()); INSERT INTO auth.sessions VALUES("+session(n)+","+q(n)+",now()+interval \'1 hour\'); ';
  seed=once(seed,fake,"");
  const family='const ff=read("tests/s4g6c3/family-download-fixtures.sql");\nexec(ff.replace("ALTER TABLE auth.users ADD COLUMN raw_app_meta_data jsonb NOT NULL DEFAULT \\'{}\\'::jsonb;\\n",""));\n'.replaceAll("\\'","'");
  const checks=String.raw`
import {buildPackage} from "../../scripts/schoolnet-v8-r25-g4-sql-package.mjs";
import {exercise} from "../r25-g4/integrated-checks.mjs";
const packageSql=buildPackage();
assert.equal(packageSql.plan.installSha256,"b475b14f47a6e9ace1da89285294e630b4c7a8e5baaeb2b968db4270e2c0d665");
await exercise({qa,exec,q,lit,school,period,cl,student,teacher,approver,parent,draft,packageSql});
`;
  const body=base+"\n"+pdf+"\n"+family+"\n"+seed+"\n"+checks;
  writeFileSync(runnerFile,body,{flag:"wx"});created.push(runnerFile);
  await import(pathToFileURL(runnerFile).href);
 }else throw Error("Use stage or run");
}finally{for(const file of created.reverse())unlinkSync(file);}
