// CI-only. Fresh local Supabase Edge Runtime. Never link/deploy or use hosted credentials.
// Exact production-bound package must fail closed on the wrong project.
import assert from "node:assert/strict";
import {mkdirSync,readFileSync,writeFileSync,existsSync,realpathSync} from "node:fs";
import {join,resolve,relative,isAbsolute} from "node:path";
import {spawnSync} from "node:child_process";
import {randomUUID,randomBytes} from "node:crypto";
import {buildEdgePackages,buildProductionEdgePackages,PRODUCTION_ORIGIN,PUBLICATION,FAMILY} from "../../scripts/schoolnet-v8-s4g6c-edge-package.mjs";
assert.equal(process.env.CI,"true");
const root=resolve(process.argv[3]??"");
const parent=realpathSync(process.env.RUNNER_TEMP);
const rel=relative(parent,root);
assert.equal(rel,"schoolnet-c3-edge-bundle-ci","Only the dedicated temp project is allowed");
assert.ok(!isAbsolute(rel));
const API="http://127.0.0.1:56421",ORIGIN=PRODUCTION_ORIGIN;
const project="schoolnet_c3_edge_bundle_ci";
const bundles=buildProductionEdgePackages();
assert.throws(()=>buildEdgePackages(p=>readFileSync(p,"utf8")+"\n// tamper"),/Unreviewed Edge source/);
assert.deepEqual(bundles.map(b=>[b.name,b.files.length,b.verify_jwt]),[[PUBLICATION,3,true],[FAMILY,2,true]]);
const config=readFileSync("tests/s4c3c35-supabase-ci/supabase/config.toml","utf8").replace('project_id = "schoolnet_s4c3c35_full_auth_http_ci"','project_id = "'+project+'"').replace(/5542([1-4])/g,'5642$1')+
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
 const networks=JSON.parse(run("docker",["inspect","--format","{{json .NetworkSettings.Networks}}",edge]));
 const ips=Object.values(networks).map(n=>n.IPAddress).filter(Boolean);
 assert.equal(ips.length,1,"Expected one isolated Docker network");
 assert.match(ips[0],/^(?:10\.\d{1,3}\.\d{1,3}\.\d{1,3}|172\.(?:1[6-9]|2[0-9]|3[01])\.\d{1,3}\.\d{1,3}|192\.168\.\d{1,3}\.\d{1,3})$/);
 // Supabase CLI v2.122.1 routes Kong functions-v1 to EdgeRuntimeId:8081.
 // See apps/cli/src/commands/start/templates/kong.yml.ts at that exact tag.
 // Do not infer the worker listener from the generic Edge Runtime default.
 const direct="http://"+ips[0]+":8081";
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
  const request=(base,method,origin,token,body)=>fetch(base,{method,headers:{Origin:origin,apikey:env.ANON_KEY,...(token?{Authorization:"Bearer "+token}:{}),...(body===undefined?{}:{"Content-Type":"application/json"}),...(method==="OPTIONS"?{"Access-Control-Request-Method":"POST","Access-Control-Request-Headers":"authorization,apikey,content-type"}:{})},...(body===undefined?{}:{body:JSON.stringify(body)}),signal:AbortSignal.timeout(90000)});
  const gateway=API+"/functions/v1/"+b.name,worker=direct+"/"+b.name;
  const req=(...args)=>request(gateway,...args);
  const raw=(...args)=>request(worker,...args);
  // Kong's local CORS plugin can answer OPTIONS without invoking our handler.
  // Assert the actual handler contract directly on the private Docker network.
  const preflight=await req("OPTIONS",ORIGIN,null);
  assert.ok([200,204].includes(preflight.status),b.name+" gateway OPTIONS");
  assert.ok([ORIGIN,"*"].includes(preflight.headers.get("access-control-allow-origin")));
  const workerPreflight=await raw("OPTIONS",ORIGIN,jwt);
  assert.equal(workerPreflight.status,204,b.name+" worker OPTIONS");
  assert.equal(workerPreflight.headers.get("access-control-allow-origin"),ORIGIN);
  assert.match(workerPreflight.headers.get("cache-control")??"",/no-store/);
  for(const origin of ["https://foreign.example","http://localhost:5173","http://127.0.0.1:5173","https://schoolnet-snowy.vercel.app.example.test","https://schoolnet-preview.vercel.app"]){
   const foreign=await raw("OPTIONS",origin,jwt);
   assert.equal(foreign.status,403);assert.equal(foreign.headers.get("access-control-allow-origin"),null);
   const blocked=await raw("POST",origin,jwt,input[b.name]);assert.equal(blocked.status,403);assert.equal(await blocked.text(),"Access denied");
  }
  for(const invoke of [req,raw]){
   const wrongOrigin=await invoke("POST","https://foreign.example",jwt,input[b.name]);
   assert.equal(wrongOrigin.status,403);
   assert.equal(await wrongOrigin.text(),"Access denied");
   const wrongMethod=await invoke("GET",ORIGIN,jwt);assert.equal(wrongMethod.status,405);
   const badBody=await invoke("POST",ORIGIN,jwt,{...input[b.name],objectPath:"not allowed"});assert.equal(badBody.status,400);
   const noToken=await invoke("POST",ORIGIN,null,input[b.name]);assert.equal(noToken.status,401,b.name+" missing JWT");
   const badToken=await invoke("POST",ORIGIN,"not-a-jwt",input[b.name]);assert.equal(badToken.status,401,b.name+" invalid JWT");
   const wrongProject=await invoke("POST",ORIGIN,jwt,input[b.name]);assert.equal(wrongProject.status,b.name===PUBLICATION?409:403,b.name+" project guard");
   assert.deepEqual(await wrongProject.json(),{error:b.name===PUBLICATION?"PUBLICATION_UNAVAILABLE":"BULLETIN_UNAVAILABLE"});
   assert.match(wrongProject.headers.get("cache-control")??"",/no-store/);
  }
  console.log("PASS: "+b.name+" actual local gateway and worker, CORS, JWT, method, input and fail-closed target.");
 }
 console.log("PASS: exact candidate files executed through local Supabase Edge Runtime; no hosted calls.");
}else throw Error("Select stage or smoke");
