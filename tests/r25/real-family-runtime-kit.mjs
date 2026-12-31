// CI-only local Supabase/Edge fixture. No hosted URL or credentials can be used.
import assert from "node:assert/strict";
import {spawnSync} from "node:child_process";
import {readFileSync,writeFileSync,mkdirSync,realpathSync,existsSync} from "node:fs";
import {join,resolve} from "node:path";
import {pathToFileURL} from "node:url";
import {createHash,randomUUID,randomBytes} from "node:crypto";
const defaultProject="schoolnet_r25_family_runtime_ci";
const allocatedProject=process.env.SCHOOLNET_R25_CI_PROJECT;
const allocatedPorts=process.env.SCHOOLNET_R25_CI_PORTS;
let ports=[56621,56622,56623,56624];
if(allocatedProject!==undefined || allocatedPorts!==undefined){
 assert.equal(process.env.CI,"true");
 assert.equal(process.env.GITHUB_ACTIONS,"true");
 assert.match(allocatedProject??"",/^schoolnet_r25_family_runtime_ci_[a-f0-9]{12}$/);
 assert.match(allocatedPorts??"",/^\d{4,5}(,\d{4,5}){3}$/);
 ports=allocatedPorts.split(",").map(Number);
 assert.ok(ports.every(p=>Number.isInteger(p)&&p>=1024&&p<=65535));
 assert.equal(new Set(ports).size,4);
}
export const PROJECT=allocatedProject??defaultProject;
export const API="http://127.0.0.1:"+ports[0];
export const ORIGIN="https://schoolnet-snowy.vercel.app";
const BUCKET="schoolnet-v2-pilot-private-pdf";
const closed="schoolnet-r25-family-closed",local="schoolnet-r25-family-local-qa";
const sourceDir="supabase/proposals/r25-family-edge";
const workerDir="supabase/proposals/r25-publication-edge",workerClosed="schoolnet-r25-publication-closed",workerLocal="schoolnet-r25-publication-local-qa";
const prepClosed="schoolnet-r25-pdf-preparation-closed",prepLocal="schoolnet-r25-pdf-preparation-local-qa";
const pins={
 "supabase/proposals/r25f3a_republication_pdf_fence_CANDIDATE_ONLY.sql": "7a243f7d5775e03df1407902fccd02150a6a0b6a",
 "tests/r25/real-republication-runtime-checks.mjs": "f44252e9d2396200e6798c69541ed91b85387341",
 "supabase/proposals/r25f2c3c_reopening_api_CANDIDATE_ONLY.sql": "2e7bab45b227427cacc8ffd816230fb67af734e4",
 "tests/r25/real-reopening-runtime-checks.mjs": "51c0e0bcb9362b7db066977adb8a3f5e07ebecfc",
 "supabase/proposals/r25f2c3b_post_approval_resubmit_CANDIDATE_ONLY.sql": "71a705d3f0b18fba80b06fc296a14eaf779c1732",
 "tests/r25/post-approval-resubmit-disposable.mjs": "9fd813795cfc6094471040d9f1c9928aaba1878f",
 "supabase/proposals/r25f2c3a_post_approval_reopen_CANDIDATE_ONLY.sql": "e0b434112f8dd0d0332d5b624ecb83ce8f8aed74",
 "tests/r25/post-approval-reopen-disposable.mjs": "09bb6f2316058327842c74d0eab69ba3c4ee32d8",
 "src/features/official-documents/lib/r25PublicationUiModel.ts": "4d45d4c999ef7cf149fe3ffbcbe460016727c5eb",
 "supabase/proposals/r25f2c2c3b_revision_operator_controls_CANDIDATE_ONLY.sql": "9df0c934cf97eb5063344f32c5760b4353b4b68d",
 "supabase/proposals/r25f2c2c3b_revision_operator_api_CANDIDATE_ONLY.sql": "6b104a7900ea22ec422d1d93d62c16edc4516d56",
 "supabase/proposals/r25f2c2c3b_revision_admin_circuit_CANDIDATE_ONLY.sql": "9e51660a790cf42a22a45ee6176df1edabfed4e7",
 "supabase/proposals/r25f2c2c3b_revision_family_access_CANDIDATE_ONLY.sql": "91ed272abd44363a67cb6e45d84521b4a3549fad",
 "supabase/proposals/r25f2c2c3b_revision_family_discovery_CANDIDATE_ONLY.sql": "e30cdad4c0f0004db854305cfafe9aa1f38fe788",
 "supabase/proposals/r25f2c2c3a_revision_publication_kernel_CANDIDATE_ONLY.sql": "a07a1e8656240157f4aaf5323d5da1a044958093",
 "supabase/proposals/r25f2c2c3a_revision_publication_controls_CANDIDATE_ONLY.sql": "8383ae923bfb25adecde013e18902e73b4d12d0c",
 "tests/r25/revision-publication-disposable.mjs": "f68eaffbe8cd682676cf0fc4cd600a1fc0f868ca",
 "supabase/proposals/r25f2c2c2_revision_pdf_service_CANDIDATE_ONLY.sql": "ed7324d985d5fa1c8888364ff77349bbc421c2e5",
 "supabase/proposals/r25f2c2c1_revision_pdf_foundations_CANDIDATE_ONLY.sql": "e6ea44f2177c164aa0078c644e97dcb40242f15c",
 "tests/r25/revision-pdf-render-disposable.mjs": "1ac75c276dfac5feb9c3e4097c3384db8aad50e7",
 "supabase/proposals/r25f2c2b_revision_ui_CANDIDATE_ONLY.sql": "09ac8259660d48d517191a4679cd122e5bf87418",
 "supabase/proposals/r25f2c2a_revision_approval_CANDIDATE_ONLY.sql": "820c6ca03fd74cbac84bb9c8622075ecb7a61d63",
 "supabase/proposals/r25f2c2a_revision_publication_fence_CANDIDATE_ONLY.sql": "f60f9c561616ff9e07aa8d73f093594a03b8bfbd",
 "supabase/proposals/r25f2c1_revision_submission_CANDIDATE_ONLY.sql": "1dbb5e41415b09aef4d7b7d44d6e451204c5b16d",
 "tests/r25/revision-submission-disposable.mjs": "6db5e5c1c59104667706022cfd0681c988b64541",
 "supabase/proposals/r25f2b2_appreciations_CANDIDATE_ONLY.sql": "746bf675b5c274b91529d22b1bd59716fd5811d5",
 "src/features/official-documents/lib/r25PedagogicalModel.ts": "0ceec8dfdd13aec4093e5844f149195c1959b817",
 "tests/r25/pedagogical-api-disposable.mjs": "6d4e6b140820ec27f2c9ba05ed99d121b0339e30",
 "supabase/proposals/r25f2a_pedagogical_api_CANDIDATE_ONLY.sql": "dcf7c780ac58f98ece3320e787d51fe9f6ab536d",
 "supabase/proposals/r25f1b1_family_discovery_CANDIDATE_ONLY.sql": "27ae8de12a44fb9e7c728f5b0de1d5299a90904f",
 "supabase/proposals/r25f1b1_scope_discovery_CANDIDATE_ONLY.sql": "8d1c825628748fce58358597590e0c41dd274c64",
 "tests/r25/real-family-runtime-checks.mjs": "d5170349bd9f71b837991db46917ef9255f610e8",
 "tests/r25/admin-lifecycle-disposable.mjs": "78355da9b936e3072d29d863e2a52472b0463282",
 "supabase/proposals/r25f1a_family_admin_CANDIDATE_ONLY.sql": "de76e12da412eb513f4a48c03a92da077f45fb31",
 "supabase/proposals/r25f1a_circuit_admin_CANDIDATE_ONLY.sql": "97677da2dffc4b29a5680c4f41936a544a6e17fd",
 "supabase/proposals/r25f1a_scope_admin_CANDIDATE_ONLY.sql": "98fb3ee89432b0814a77384577355a1b349db29c",
 "supabase/proposals/r25-publication-edge/pdfPreparation.mjs": "f4fa51d98bd9d52de33dbccd16089fadf8ee1170",
 "supabase/proposals/r25-publication-edge/pdfPreparationIO.mjs": "2b2c614ed3d30e32d81f24f493feb5a686a709ed",
 "supabase/proposals/r25-publication-edge/pdfPreparationIndex.ts": "54ac430291a4a9b2a197e17380fb8acffb6bbb12",
 "tests/r25/real-pdf-preparation-checks.mjs": "1dcfc9c8a2cbd3c16f70a673cf6291675a612236",
 "tests/r25/real-pdf-worker-checks.mjs": "94c868a45d53db53764df08df95748c87bf436a2",
 "tests/r25/pdf-worker-disposable.mjs": "7f565782b62e4d92a16a8b2cf704bb1a35c4d7a4",
 "supabase/proposals/r25e2a_pdf_worker_CANDIDATE_ONLY.sql": "c448aeb4a39cea70c9528ff8021fd5390555e4e7",
 "tests/r25/family-access-disposable.mjs": "273746d21784263c11df2463f5ba9369bd858912",
 "tests/r25/professional-pdf-qa.mjs": "e1de595d53616d8dfddc33b7598712adfc8d118a",
 "supabase/proposals/r25-professional-pdf/schoolnetR25ProfessionalPdf.mjs": "29c1179b5990af95356b2c5abb14b64215492fb7",
 "supabase/proposals/r25-publication-edge/publication.mjs": "9ed45538b4f62c423f7d2b613fb50951f601da36",
 "supabase/proposals/r25-publication-edge/publicationIO.mjs": "d8648133e33fbe663afb198d0d7f26e39c08b39a",
 "supabase/proposals/r25-publication-edge/index.ts": "4e9e64756645be5ec81282ffe7db19410ba24fb3",
 "tests/r25/real-publication-runtime-checks.mjs": "9fe6d5cfb8f14d61ebd2f216b1aecb0bb77737c4",
 "supabase/proposals/r25d2b1_operator_api_CANDIDATE_ONLY.sql": "f51fcd2fc7ae9e8d3208c795f908e3285895f48f",
 "tests/r25/operator-api-disposable.mjs": "a1e47a477a137ee90a47557c07b6fef465ac69c8",
 "tests/r25/operator-command-disposable.mjs": "29e1355d8842b8a69371b3fcf19663bdc3b5bf1a",
 "supabase/proposals/r25d2a_operator_command_CANDIDATE_ONLY.sql": "26aae9f8bbe8081209a5f136a3408d2c7fd7d9dc",
 "tests/r25/pedagogical-writers-disposable.mjs": "6236af848a47e002330a3e015b3a900675f2ff4a",
 "tests/r25/scoped-publication-disposable.mjs": "60275f74c16c7680a173a6932dae22d5ad9015b7",
 "tests/r25/family-api-disposable.mjs": "bdd978bfe1ce77cc25a7faff85d52c7ee0e11f73",
 "supabase/proposals/r25-family-edge/familyDownload.mjs": "1ed3976f917a08baa27b589842b9fe3098da14aa",
 "supabase/proposals/r25-family-edge/familyIO.mjs": "fe100a41dfa543228dd5b9e535e2ec74238029ef",
 "supabase/proposals/r25-family-edge/index.ts": "f677847ee04e2eabe849b41e79a8160859709495",
 "supabase/proposals/r25c3a_family_access_CANDIDATE_ONLY.sql": "9ba187f980fed78ff31ea441d08c907a0758c221",
 "supabase/proposals/r25c3b1_family_api_CANDIDATE_ONLY.sql": "feecdba884d3529b8f1f65e528889201cb29e5f3"
};
export const lit=s=>"'"+String(s).replaceAll("'","''")+"'";
export function root(){
 assert.equal(process.env.CI,"true");
 const parent=realpathSync(process.env.RUNNER_TEMP);
 const path=join(parent,"schoolnet-r25-family-runtime-ci");
 assert.equal(resolve(path),path);
 return path;
}
export function pinned(path){
 assert.ok(Object.hasOwn(pins,path),"Unpinned input "+path);
 const raw=readFileSync(path);
 assert.equal(createHash("sha1").update("blob "+raw.length+"\0").update(raw).digest("hex"),pins[path],"Review changed source: "+path);
 return raw.toString("utf8");
}
export function once(s,from,to){
 assert.equal(s.split(from).length,2,"Unexpected QA adaptation: "+from.slice(0,100));
 return s.replace(from,()=>to);
}
function run(cmd,args,opts={}){
 const p=spawnSync(cmd,args,{encoding:"utf8",timeout:60000,maxBuffer:8_000_000,...opts});
 assert.equal(p.status,0,"Local command failed: "+cmd+" "+String(p.stderr??"").slice(0,1200));
 return p.stdout.trim();
}
function config(){
 return readFileSync("tests/s4c3c35-supabase-ci/supabase/config.toml","utf8")
 .replace('project_id = "schoolnet_s4c3c35_full_auth_http_ci"','project_id = "'+PROJECT+'"')
 .replace(/5542([1-4])/g,(_,i)=>String(ports[Number(i)-1]))+"\n"+[closed,local,workerClosed,workerLocal,prepClosed,prepLocal].map(name=>"[functions."+name+"]\nenabled = true\nverify_jwt = true\nentrypoint = \"./functions/"+name+"/index.ts\"\n").join("\n");
}
const hostLine='export const EXPECTED_PROJECT="https://anttmbhaphkhmkoqsofd.supabase.co";';
function bundles(){
 const core=pinned(sourceDir+"/familyDownload.mjs"),io=pinned(sourceDir+"/familyIO.mjs"),index=pinned(sourceDir+"/index.ts");
 // ONLY the target and explicit enable flag differ in the local QA copy.
 // Runtime URL must be local and the production-bound package remains exact.
 const runtimeTarget='const runtimeUrl=Deno.env.get("SUPABASE_URL")?.replace(/\\/$/,"")??"";\nif(!/^http:\\/\\/(?:kong|supabase_kong_schoolnet_r25_family_runtime_ci|127\\.0\\.0\\.1|localhost)(?::[0-9]+)?$/.test(runtimeUrl))throw Error("LOCAL_QA_ONLY");\nexport const EXPECTED_PROJECT=runtimeUrl;'.replace("supabase_kong_"+defaultProject,"supabase_kong_"+PROJECT);
 const localIO=once(io,hostLine,runtimeTarget),localIndex=once(index,'enabled:Deno.env.get("SCHOOLNET_R25_FAMILY_ENABLED")','enabled:"true"');
 const nodeIO=once(io,hostLine,"export const EXPECTED_PROJECT="+JSON.stringify(API)+";");
 const pc=pinned(workerDir+"/publication.mjs"),pi=pinned(workerDir+"/publicationIO.mjs"),px=pinned(workerDir+"/index.ts");
 const pli=once(pi,hostLine,runtimeTarget),plx=once(px,'enabled:Deno.env.get("SCHOOLNET_R25_PUBLICATION_ENABLED")','enabled:"true"');
 const prep=pinned(workerDir+"/pdfPreparation.mjs"),prepIO=pinned(workerDir+"/pdfPreparationIO.mjs");
 const prepIndex=once(pinned(workerDir+"/pdfPreparationIndex.ts"),"../r25-professional-pdf/schoolnetR25ProfessionalPdf.mjs","./schoolnetR25ProfessionalPdf.mjs");
 const pdfRenderer=pinned("supabase/proposals/r25-professional-pdf/schoolnetR25ProfessionalPdf.mjs");
 const localPrepIO=once(prepIO,hostLine,runtimeTarget),localPrepIndex=once(prepIndex,'enabled:Deno.env.get("SCHOOLNET_R25_PDF_PREPARATION_ENABLED")','enabled:"true"');
 return {[prepClosed]:{"publication.mjs":pc,"pdfPreparation.mjs":prep,"pdfPreparationIO.mjs":prepIO,"index.ts":prepIndex,"schoolnetR25ProfessionalPdf.mjs":pdfRenderer},[prepLocal]:{"publication.mjs":pc,"pdfPreparation.mjs":prep,"pdfPreparationIO.mjs":localPrepIO,"index.ts":localPrepIndex,"schoolnetR25ProfessionalPdf.mjs":pdfRenderer},[closed]:{"familyDownload.mjs":core,"familyIO.mjs":io,"index.ts":index},[local]:{"familyDownload.mjs":core,"familyIO.mjs":localIO,"index.ts":localIndex},"node-local-qa":{"familyDownload.mjs":core,"familyIO.mjs":nodeIO},[workerClosed]:{"publication.mjs":pc,"publicationIO.mjs":pi,"index.ts":px},[workerLocal]:{"publication.mjs":pc,"publicationIO.mjs":pli,"index.ts":plx}};
}
function bundleDir(name){return name==="node-local-qa"?join(root(),name):join(root(),"supabase","functions",name);}
export function stage(){
 assert.ok(!existsSync(root()),"Refuse reuse of an existing stack");
 mkdirSync(join(root(),"supabase"),{recursive:true});
 writeFileSync(join(root(),"supabase","config.toml"),config(),{flag:"wx"});
 for(const [name,files] of Object.entries(bundles())){
  mkdirSync(bundleDir(name),{recursive:true});
  for(const [file,body] of Object.entries(files))writeFileSync(join(bundleDir(name),file),body,{flag:"wx"});
  console.log(name+" bundle SHA-256 "+createHash("sha256").update(JSON.stringify(files)).digest("hex"));
 }
 console.log("PASS pinned exact candidate + explicit local-only variants, isolated temp project, verify_jwt=true");
}
function verifyStage(){
 for(const path of Object.keys(pins))pinned(path);
 assert.equal(readFileSync(join(root(),"supabase","config.toml"),"utf8"),config());
 for(const [name,files] of Object.entries(bundles()))for(const [file,body] of Object.entries(files))assert.equal(readFileSync(join(bundleDir(name),file),"utf8"),body);
}
export async function openLocalFixture(){
 verifyStage();
 const names=run("docker",["ps","--format","{{.Names}}"]).split(/\r?\n/);
 const db="supabase_db_"+PROJECT,edge="supabase_edge_runtime_"+PROJECT;
 for(const name of [db,edge,"supabase_auth_"+PROJECT,"supabase_rest_"+PROJECT,"supabase_storage_"+PROJECT])assert.ok(names.includes(name),"Missing dedicated local service "+name);
 const env=Object.fromEntries(run("supabase",["status","-o","env"],{cwd:root()}).split(/\r?\n/).map(l=>l.match(/^([A-Z_]+)="?([^"]*)"?$/)).filter(Boolean).map(m=>[m[1],m[2]]));
 assert.equal(env.API_URL,API);assert.ok(env.ANON_KEY&&env.SERVICE_ROLE_KEY&&env.ANON_KEY!==env.SERVICE_ROLE_KEY);
 const runtimeEnv=JSON.parse(run("docker",["inspect","--format","{{json .Config.Env}}",edge]));
 const runtimeUrl=runtimeEnv.find(s=>s.startsWith("SUPABASE_URL="))?.slice("SUPABASE_URL=".length);
 assert.match(runtimeUrl??"",new RegExp(/^http:\/\/(?:kong|supabase_kong_schoolnet_r25_family_runtime_ci|127\.0\.0\.1|localhost)(?::[0-9]+)?\/?$/.source.replace("supabase_kong_"+defaultProject,"supabase_kong_"+PROJECT)));
 const ips=Object.values(JSON.parse(run("docker",["inspect","--format","{{json .NetworkSettings.Networks}}",edge]))).map(n=>n.IPAddress).filter(Boolean);
 assert.equal(ips.length,1);assert.match(ips[0],/^(?:10\.\d{1,3}\.\d{1,3}\.\d{1,3}|172\.(?:1[6-9]|2[0-9]|3[01])\.\d{1,3}\.\d{1,3}|192\.168\.\d{1,3}\.\d{1,3})$/);
 const direct="http://"+ips[0]+":8081";
 function exec(sql,denial){
  const p=spawnSync("docker",["exec","-i",db,"psql","-X","-qAt","-U","postgres","-d","postgres","-v","ON_ERROR_STOP=1","-v","VERBOSITY=verbose"],{input:sql,encoding:"utf8",timeout:60000,maxBuffer:8_000_000});
  if(denial){assert.notEqual(p.status,0,"Expected SQL denial");assert.match(p.stderr,denial);return;}
  assert.equal(p.status,0,String(p.stderr??"").slice(0,2500));return p.stdout.trim().split("\n").at(-1);
 }
 assert.equal(exec("SELECT CASE WHEN to_regclass('public.profiles') IS NULL AND to_regnamespace('schoolnet_private') IS NULL AND (SELECT count(*) FROM auth.users)=0 THEN 'PRISTINE' ELSE 'NOT_PRISTINE' END;"),"PRISTINE");
 assert.equal(exec("SELECT count(*) FROM storage.objects;"),"0");
 console.log("QA local planner settings "+exec("SELECT jsonb_object_agg(name,setting) FROM pg_settings WHERE name IN ('jit','join_collapse_limit','from_collapse_limit','statement_timeout','geqo_threshold');"));
 console.log("QA local role timeouts "+exec("SELECT jsonb_object_agg(rolname,rolconfig) FROM pg_roles WHERE rolname IN ('anon','authenticated','authenticator');"));
 const authHeaders=(token,key=env.ANON_KEY)=>({apikey:key,Authorization:"Bearer "+token});
 const http=(path,opts={})=>fetch(API+path,{...opts,redirect:"error",signal:AbortSignal.timeout(30000)});
 const jsonBody=body=>({body:JSON.stringify(body),"Content-Type":"application/json"});
 const accounts=new Map();
 for(const n of [5,6,7,8,9,40,41,42,62]){
  const email="qa-"+randomUUID()+"@example.test",password=randomBytes(24).toString("hex");
  const admin=await http("/auth/v1/admin/users",{method:"POST",headers:{...authHeaders(env.SERVICE_ROLE_KEY,env.SERVICE_ROLE_KEY),"Content-Type":"application/json"},body:JSON.stringify({email,password,email_confirm:true})});
  assert.ok(admin.ok,"Local GoTrue account creation failed: "+admin.status);await admin.json();
  const login=await http("/auth/v1/token?grant_type=password",{method:"POST",headers:{apikey:env.ANON_KEY,"Content-Type":"application/json"},body:JSON.stringify({email,password})});
  assert.ok(login.ok,"Local GoTrue login failed: "+login.status);
  const data=await login.json(),token=data.access_token;
  assert.equal(typeof token,"string");assert.equal(token.split(".").length,3);
  const claims=JSON.parse(Buffer.from(token.split(".")[1],"base64url").toString("utf8"));
  assert.equal(claims.role,"authenticated");assert.equal(claims.sub,data.user.id);
  assert.match(claims.session_id??"",/^[a-f0-9-]{36}$/);
  assert.equal(exec("SELECT count(*) FROM auth.sessions WHERE id="+lit(claims.session_id)+" AND user_id="+lit(claims.sub)),"1");
  accounts.set(n,{token,claims});
 }
 const user=n=>{assert.ok(accounts.has(n));return accounts.get(n);};
 const q=n=>lit(accounts.get(n)?.claims.sub??("a1000000-0000-4000-8000-"+String(n).padStart(12,"0")));
 const session=n=>lit(user(n).claims.session_id);
 const claims=n=>"SELECT set_config('request.jwt.claims',"+lit(JSON.stringify(user(n).claims))+",true);";
 const bucket=await http("/storage/v1/bucket",{method:"POST",headers:{...authHeaders(env.SERVICE_ROLE_KEY,env.SERVICE_ROLE_KEY),"Content-Type":"application/json"},body:JSON.stringify({id:BUCKET,name:BUCKET,public:false,file_size_limit:1048576,allowed_mime_types:["application/pdf"]})});
 assert.ok(bucket.ok,"Local private bucket creation failed: "+bucket.status);
 assert.equal(exec("SELECT public FROM storage.buckets WHERE id="+lit(BUCKET)),"f");
 // File bytes are a bounded fixture, not a professional rendered bulletin.
 let bytes=null;
 async function upload(path,rendered){
  assert.equal(bytes,null,"Only one fixture upload");assert.ok(rendered instanceof Uint8Array&&rendered.length>=500&&rendered.length<=1048576);bytes=new Uint8Array(rendered);
  assert.match(path,/^r25\/[a-f0-9-]+\/[a-f0-9-]+\/[a-f0-9-]+\/[a-f0-9-]+\/[a-f0-9-]+\/revision-([1-9]|[1-4][0-9]|50)-[a-f0-9]{64}-[a-f0-9]{64}\.pdf$/);
  const url="/storage/v1/object/"+BUCKET+"/"+path;
  const res=await http(url,{method:"POST",headers:{...authHeaders(env.SERVICE_ROLE_KEY,env.SERVICE_ROLE_KEY),"Content-Type":"application/pdf","x-upsert":"false"},body:bytes});
  assert.ok(res.ok,"Actual Storage upload failed: "+res.status);await res.json();
  assert.equal(exec("SELECT count(*) FROM storage.objects WHERE bucket_id="+lit(BUCKET)+" AND name="+lit(path)+" AND metadata->>'size'="+lit(String(bytes.length))+" AND metadata->>'mimetype'='application/pdf'"),"1");
 }
 const rpc=async(n,name,body={})=>{
  const key=n==="service"?env.SERVICE_ROLE_KEY:env.ANON_KEY,token=n==="service"?key:n==="anon"?key:user(n).token;
  const res=await http("/rest/v1/rpc/"+name,{method:"POST",headers:{...authHeaders(token,key),"Content-Type":"application/json","Content-Profile":"public","Accept-Profile":"public"},body:JSON.stringify(body)});
  return {status:res.status,data:await res.json().catch(()=>null)};
 };
 const callEdge=(n,input,{name=local,origin=ORIGIN,raw=false,method="POST"}={})=>{
  const url=raw?direct+"/"+name:API+"/functions/v1/"+name;
  return fetch(url,{method,headers:{Origin:origin,apikey:env.ANON_KEY,...(n===null?{}:{Authorization:"Bearer "+(n==="bad"?"not-a-jwt":user(n).token)}),...(method==="POST"?{"Content-Type":"application/json"}:{})},...(method==="POST"?{body:JSON.stringify(input)}:{}),redirect:"error",signal:AbortSignal.timeout(90000)});
 };
 // Only the isolated fixture owner may inspect the bytes of both historical
 // objects. This helper is not bundled with the application or Edge code.
 async function readFixturePdf(path){
  assert.equal(process.env.CI,"true");
  assert.match(path,/^r25\/[a-f0-9-]+\/[a-f0-9-]+\/[a-f0-9-]+\/[a-f0-9-]+\/[a-f0-9-]+\/revision-([1-9]|[1-4][0-9]|50)-[a-f0-9]{64}-[a-f0-9]{64}\.pdf$/);
  const res=await http("/storage/v1/object/authenticated/"+BUCKET+"/"+path,{headers:authHeaders(env.SERVICE_ROLE_KEY,env.SERVICE_ROLE_KEY)});
  assert.equal(res.status,200);return Buffer.from(await res.arrayBuffer());
 }
 async function assertPrivate(n,path){
  for(const route of ["authenticated","public"]){
   const res=await http("/storage/v1/object/"+route+"/"+BUCKET+"/"+path,{headers:n==="anon"?authHeaders(env.ANON_KEY):authHeaders(user(n).token)});
   assert.ok([400,401,403,404].includes(res.status),"Direct private Storage access must be denied: "+res.status);
  }
 }
 const core=await import(pathToFileURL(join(bundleDir("node-local-qa"),"familyDownload.mjs")).href);
 const adapter=await import(pathToFileURL(join(bundleDir("node-local-qa"),"familyIO.mjs")).href);
 async function duringRead(n,input,change){
  let reads=0;
  const io=adapter.createFamilyIO({url:API,anon:env.ANON_KEY,service:env.SERVICE_ROLE_KEY,enabled:"true",fetchImpl:async(url,opts)=>{
   assert.ok(url.startsWith(API+"/"),"Nonlocal request");
   const res=await fetch(url,opts);
   if(url.includes("/storage/v1/object/authenticated/")){
    assert.equal(res.status,200);
    const body=await res.arrayBuffer();
    assert.equal(body.byteLength,bytes.length);assert.equal(++reads,1);
    // Commit actual revocation/withdrawal after reading the private bytes,
    // before the handler can perform its second user/proof validation.
    change();
    return new Response(body,{status:res.status,headers:res.headers});
   }
   return res;
  }});
  const response=await core.createFamilyDownloadHandler(io)(new Request(API+"/local-race",{method:"POST",headers:{Origin:ORIGIN,Authorization:"Bearer "+user(n).token,"Content-Type":"application/json"},body:JSON.stringify(input)}));
  assert.equal(reads,1);assert.equal(response.status,403);assert.doesNotMatch(response.headers.get("content-type")??"",/application\/pdf/);
  assert.deepEqual(await response.json(),{error:"BULLETIN_UNAVAILABLE"});
 }
 const probe={caseId:randomUUID(),publicationId:randomUUID()};
 const exact=await callEdge(5,probe,{name:closed});
 assert.equal(exact.status,403,"Exact production-bound candidate must fail closed locally");
 assert.deepEqual(await exact.json(),{error:"BULLETIN_UNAVAILABLE"});
 const preflight=await callEdge(5,probe,{raw:true,method:"OPTIONS"});
 assert.equal(preflight.status,204);assert.equal(preflight.headers.get("access-control-allow-origin"),ORIGIN);
 const denied=await callEdge(5,probe,{raw:true,origin:"https://untrusted.example"});
 assert.equal(denied.status,403);assert.equal(denied.headers.get("access-control-allow-origin"),null);
 for(const n of [null,"bad"])assert.equal((await callEdge(n,probe)).status,401);
 console.log("PASS genuine GoTrue accounts, local private Storage and real Edge Runtime; exact hosted bundle fails closed");
 function rememberPreparedBytes(rendered){assert.equal(bytes,null);assert.ok(rendered instanceof Uint8Array&&rendered.length>=500&&rendered.length<=1048576);bytes=new Uint8Array(rendered);}
 return {exec,q,session,claims,user,upload,rememberPreparedBytes,rpc,callEdge,assertPrivate,readFixturePdf,duringRead,get bytes(){return bytes;}};
}
