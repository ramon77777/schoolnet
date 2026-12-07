// CI-only. Fresh local Supabase Edge Runtime. Never link/deploy or use hosted credentials.
// Exact production-bound package must fail closed on the wrong project.
import assert from "node:assert/strict";
import {mkdirSync,readFileSync,writeFileSync,existsSync,realpathSync} from "node:fs";
import {join,resolve,relative,isAbsolute} from "node:path";
import {spawnSync} from "node:child_process";
import {randomUUID,randomBytes} from "node:crypto";
import {buildEdgePackages,PUBLICATION,FAMILY} from "../../scripts/schoolnet-v8-s4g6c-edge-package.mjs";
assert.equal(process.env.CI,"true");
const root=resolve(process.argv[3]??"");
const parent=realpathSync(process.env.RUNNER_TEMP);
const rel=relative(parent,root);
assert.equal(rel,"schoolnet-c3-edge-bundle-ci","Only the dedicated temp project is allowed");
assert.ok(!isAbsolute(rel));
const API="http://127.0.0.1:55421",ORIGIN="http://localhost:5173";
const project="schoolnet_c3_edge_bundle_ci";
const bundles=buildEdgePackages();
assert.throws(()=>buildEdgePackages(p=>readFileSync(p,"utf8")+"\n// tamper"),/Unreviewed Edge source/);
assert.deepEqual(bundles.map(b=>[b.name,b.files.length,b.verify_jwt]),[[PUBLICATION,3,true],[FAMILY,2,true]]);
const config=readFileSync("tests/s4c3c35-supabase-ci/supabase/config.toml","utf8").replace('project_id = "schoolnet_s4c3c35_full_auth_http_ci"','project_id = "'+project+'"')+
 "\n"+bundles.map(b=>"[functions."+b.name+"]\nenabled = true\nverify_jwt = true\nentrypoint = \"./functions/"+b.name+"/index.ts\"\n").join("\n");
if(process.argv[2]==="stage"){
 assert.ok(!existsSync(root),"Refuse existing project");
 mkdirSync(join(root,"supabase"),{recursive:true});
 writeFileSync(join(root,"supabase/config.toml"),config);
 for(const b of bundles){
  const dir=join(root,"supabase/functions",b.name);mkdirSync(dir,{recursive:true});
  for(const f of b.files)writeFileSync(join(dir,f.name),f.content);
  console.log(b.name+" exact candidate package SHA256 "+b.sha256);
 }
 console.log("PASS: pinned source graph and two independent bundles, explicit JWT=true.");
}else if(process.argv[2]==="smoke"){
 assert.equal(readFileSync(join(root,"supabase/config.toml"),"utf8"),config);
 for(const b of bundles)for(const f of b.files)assert.equal(readFileSync(join(root,"supabase/functions",b.name,f.name),"utf8"),f.content);
 function run(cmd,args){
  const r=spawnSync(cmd,args,{cwd:root,encoding:"utf8",timeout:60000});
  assert.equal(r.status,0,"Local command failed: "+cmd);return r.stdout.trim();
 }
 const env=Object.fromEntries(run("supabase",["status","-o","env"]).split(/\r?\n/).map(l=>l.match(/^([A-Z_]+)="?([^"]*)"?$/)).filter(Boolean).map(m=>[m[1],m[2]]));
 assert.equal(env.API_URL,API);
 assert.ok(env.ANON_KEY&&env.SERVICE_ROLE_KEY);
 const names=run("docker",["ps","--format","{{.Names}}"]).split(/\r?\n/);
 const edge="supabase_edge_runtime_"+project;
 assert.ok(names.includes(edge),"Missing local Supabase Edge Runtime");
 const runtimeEnv=JSON.parse(run("docker",["inspect","--format","{{json .Config.Env}}",edge]));
 const runtimeUrl=runtimeEnv.find(s=>s.startsWith("SUPABASE_URL="))?.slice("SUPABASE_URL=".length);
 // No hosted project URL can be used by this worker.
 assert.ok(runtimeUrl&&/^http:\/\/(?:kong|supabase_kong_[a-z0-9_]+|127\.0\.0\.1|localhost)(?::[0-9]+)?\/?$/.test(runtimeUrl),"Unrecognized non-local worker URL");
 const email="qa-"+randomUUID()+"@example.test",password=randomBytes(24).toString("hex");
 const signup=await fetch(API+"/auth/v1/signup",{method:"POST",headers:{apikey:env.ANON_KEY,"Content-Type":"application/json"},body:JSON.stringify({email,password}),signal:AbortSignal.timeout(15000)});
 assert.ok(signup.ok,"Could not create local test account");
 const auth=await fetch(API+"/auth/v1/token?grant_type=password",{method:"POST",headers:{apikey:env.ANON_KEY,"Content-Type":"application/json"},body:JSON.stringify({email,password}),signal:AbortSignal.timeout(15000)});
 assert.ok(auth.ok,"Could not obtain genuine local JWT");
 const session=await auth.json();
 const jwt=session.access_token;
 assert.equal(typeof jwt,"string");assert.equal(jwt.split(".").length,3);
 const claims=JSON.parse(Buffer.from(jwt.split(".")[1],"base64url").toString("utf8"));
 assert.equal(claims.role,"authenticated");assert.ok(claims.session_id);
 const id=()=>randomUUID();
 const input={ [PUBLICATION]:{caseId:id(),requestId:id(),version:11,sha256:"a".repeat(64),previousEventId:null,idempotencyKey:id()}, [FAMILY]:{caseId:id(),publicationId:id()} };
 for(const b of bundles){
  const endpoint=API+"/functions/v1/"+b.name;
  const req=(method,origin,token,body)=>fetch(endpoint,{method,headers:{Origin:origin,apikey:env.ANON_KEY,...(token?{Authorization:"Bearer "+token}:{}),...(body===undefined?{}:{"Content-Type":"application/json"})},...(body===undefined?{}:{body:JSON.stringify(body)}),signal:AbortSignal.timeout(90000)});
  let preflight;
  for(let attempt=0;attempt<3;attempt++){
   preflight=await req("OPTIONS",ORIGIN,jwt);
   if(preflight.status===204)break;
   if(![502,503,504].includes(preflight.status))break;
   await new Promise(r=>setTimeout(r,1000));
  }
  assert.equal(preflight.status,204,b.name+" runtime/OPTIONS");
  assert.equal(preflight.headers.get("access-control-allow-origin"),ORIGIN);
  assert.match(preflight.headers.get("cache-control")??"",/no-store/);
  const wrongOrigin=await req("POST","https://foreign.example",jwt,input[b.name]);assert.equal(wrongOrigin.status,403);
  assert.equal(wrongOrigin.headers.get("access-control-allow-origin"),null);
  const wrongMethod=await req("GET",ORIGIN,jwt);assert.equal(wrongMethod.status,405);
  const badBody=await req("POST",ORIGIN,jwt,{...input[b.name],objectPath:"not allowed"});assert.equal(badBody.status,400);
  const noToken=await req("POST",ORIGIN,null,input[b.name]);assert.equal(noToken.status,401,b.name+" missing JWT gateway");
  const badToken=await req("POST",ORIGIN,"not-a-jwt",input[b.name]);assert.equal(badToken.status,401,b.name+" invalid JWT gateway");
  const wrongProject=await req("POST",ORIGIN,jwt,input[b.name]);assert.equal(wrongProject.status,b.name===PUBLICATION?409:403,b.name+" project guard");
  assert.deepEqual(await wrongProject.json(),{error:b.name===PUBLICATION?"PUBLICATION_UNAVAILABLE":"BULLETIN_UNAVAILABLE"});
  assert.match(wrongProject.headers.get("cache-control")??"",/no-store/);
  console.log("PASS: "+b.name+" actual local gateway and worker, CORS, JWT, method, input and fail-closed target.");
 }
 console.log("PASS: exact candidate files executed through local Supabase Edge Runtime; no hosted calls.");
}else throw Error("Select stage or smoke");
