// Executed by the generated isolated runner only. No connection parameters.
import assert from "node:assert/strict";
import {createHash} from "node:crypto";
assert.equal(process.env.GITHUB_ACTIONS,"true");
const oid=n=>"a1000000-0000-4000-8000-"+String(n).padStart(12,"0");
const allowed="https://schoolnet-snowy.vercel.app";
const denied=r=>assert.ok([400,401,403,404,409,422].includes(r.status),"Expected denial, got "+r.status);
const digest=b=>createHash("sha256").update(b).digest("hex");
const pause=ms=>new Promise(r=>setTimeout(r,ms));
export async function exercise({qa,exec,q,lit,school,period,cl,student,teacher,approver,parent,draft,packageSql:p}){
 const legacy="schoolnet_private.school_bulletin_pedagogical_draft_events";
 const originalColumns=exec("SELECT string_agg(quote_ident(attname),', ' ORDER BY attnum) FROM pg_attribute WHERE attrelid='"+legacy+"'::regclass AND attnum>0 AND NOT attisdropped");
 const legacyDigest=()=>exec("SELECT md5(coalesce(string_agg(to_jsonb(x)::text,'|' ORDER BY to_jsonb(x)::text),'')) FROM (SELECT "+originalColumns+" FROM "+legacy+") x");
 assert.equal(exec("SELECT count(*) FROM "+legacy),"1");
 const old=legacyDigest();
 const originalFunctions=exec("SELECT md5(string_agg(n.nspname||'.'||p.proname||pg_get_function_identity_arguments(p.oid)||pg_get_functiondef(p.oid)||coalesce(p.proacl::text,''),'|' ORDER BY n.nspname,p.proname,p.oid)) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname IN ('schoolnet_private','public') AND p.prokind='f'");
 const marker="SET schoolnet.r25_g4_fixture='disconnected-qualification';\n";
 // A genuine private file unrelated to R25, stored BEFORE installation.
 const historicalPath="qa-legacy/fixture.pdf",bytes=Buffer.from("%PDF-1.4\n"+ "A".repeat(1024)+"\n%%EOF\n");
 const url="/storage/v1/object/"+qa.BUCKET+"/"+historicalPath;
 const readUrl="/storage/v1/object/authenticated/"+qa.BUCKET+"/"+historicalPath;
 const serviceHeaders=qa.authHeaders(qa.env.SERVICE_ROLE_KEY,qa.env.SERVICE_ROLE_KEY);
 const upload=await qa.http(url,{method:"POST",headers:{...serviceHeaders,"Content-Type":"application/pdf","x-upsert":"false"},body:bytes});
 assert.ok(upload.ok,"Legacy fixture upload failed: "+upload.status);
 const preserved=async()=>{
  const r=await qa.http(readUrl,{headers:serviceHeaders});
  assert.equal(r.status,200);
  assert.equal(digest(Buffer.from(await r.arrayBuffer())),digest(bytes));
  assert.equal(exec("SELECT count(*) FROM storage.objects"),"1");
  assert.equal(legacyDigest(),old);
 };
 await preserved();
 // The same fixture has real Auth accounts and private Storage, not fake auth tables.
 const invalid=p.install.replace("-- G4 FINAL CHECKPOINT: all assertions passed, one commit follows.","DO $g43$ BEGIN RAISE EXCEPTION 'R25_G43_INJECTED_FAILURE'; END $g43$;");
 assert.notEqual(invalid,p.install);
 exec(marker+invalid,/R25_G43_INJECTED_FAILURE/);
 assert.equal(exec("SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='schoolnet_private' AND p.proname LIKE 'r25_%'"),"0");
 assert.equal(exec("SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname LIKE 'schoolnet_bulletin_r25_%'"),"0");
 assert.equal(exec("SELECT md5(string_agg(n.nspname||'.'||p.proname||pg_get_function_identity_arguments(p.oid)||pg_get_functiondef(p.oid)||coalesce(p.proacl::text,''),'|' ORDER BY n.nspname,p.proname,p.oid)) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname IN ('schoolnet_private','public') AND p.prokind='f'"),originalFunctions);
 await preserved();
 exec(marker+p.install);exec(p.verifyDormant);
 await preserved();
 // All three exact packaged endpoints are installed under their real slugs.
 const probes=[
  {name:"schoolnet-r25-family-download",who:5,input:{caseId:oid(25),publicationId:oid(28)},error:"BULLETIN_UNAVAILABLE"},
  {name:"schoolnet-r25-publication",who:7,input:{schoolId:oid(1),caseId:oid(25),bindingId:oid(28),action:"publish",configurationVersion:1,caseVersion:3,expectedEventId:null,sha256:"a".repeat(64),operationKey:oid(29)},error:"PUBLICATION_UNAVAILABLE"},
  {name:"schoolnet-r25-pdf-preparation",who:7,input:{schoolId:oid(1),caseId:oid(25),caseVersion:3,action:"status"},error:"PDF_UNAVAILABLE"}
 ];
 for(const b of probes){
  const opts={name:b.name};
  const valid=await qa.callEdge(b.who,b.input,opts);assert.equal(valid.status,403,b.name+" must remain dormant");
  assert.deepEqual(await valid.json(),{error:b.error});
  const pre=await qa.callEdge(b.who,b.input,{...opts,raw:true,method:"OPTIONS"});
  assert.equal(pre.status,204);assert.equal(pre.headers.get("access-control-allow-origin"),allowed);
  const foreign=await qa.callEdge(b.who,b.input,{...opts,raw:true,origin:"https://untrusted.example"});
  assert.equal(foreign.status,403);assert.equal(foreign.headers.get("access-control-allow-origin"),null);
  for(const who of [null,"bad"]){const r=await qa.callEdge(who,b.input,opts);assert.equal(r.status,401,b.name+" gateway JWT");}
  assert.equal((await qa.callEdge(b.who,b.input,{...opts,raw:true,method:"GET"})).status,405);
 }
 // PostgREST schema cache: explicitly wait for the existing historical RPC.
 // A successful old RPC is a positive control (not simply a broken API).
 exec("NOTIFY pgrst, 'reload schema';");
 for(let i=0;i<30;i++){
  const r=await qa.rpc(6,"get_my_role",{});
  if(r.status===200){assert.equal(r.data,"teacher");break;}
  assert.ok(i<29,"Legacy RPC not reachable: "+r.status);await pause(500);
 }
 // Actual API probes complement the effective ACL checks for all 160 routines.
 const fargs={p_case:oid(25),p_publication:oid(28)};
 const args={p_school:oid(1),p_case:oid(25),p_binding:oid(28),p_action:"publish",p_configuration_version:1,p_case_version:3,p_expected:null,p_sha:"a".repeat(64),p_key:oid(29)};
 const wargs={p_school:oid(1),p_case:oid(25),p_version:3,p_action:"source",p_actor:qa.user(7).claims.sub,p_session:qa.user(7).claims.session_id,p_exp:qa.user(7).claims.exp,p_sha:null,p_bytes:null,p_fingerprint:null,p_content:null};
 for(const who of ["anon",5,7,"service"]){
  for(const [name,body] of [
   ["schoolnet_bulletin_r25_family_list",{}],["schoolnet_bulletin_r25_family_download_proof",fargs],
   ["schoolnet_bulletin_r25_operator_file_proof",args],["schoolnet_bulletin_r25_pdf_worker",wargs],
   ["schoolnet_bulletin_publication_configuration",{p_school:oid(1)}]
  ]){
   const r=await qa.rpc(who,name,body);denied(r);
  }
 }
 // Non-exposed schema at real PostgREST; check the explicit response, not just ACL.
 const badSchema=await qa.http("/rest/v1/school_bulletin_r25_pedagogical_scopes?select=id",{headers:{...qa.authHeaders(qa.user(5).token),"Accept-Profile":"schoolnet_private"}});
 assert.equal(badSchema.status,406);assert.equal((await badSchema.json()).code,"PGRST106");
 for(const who of ["anon",5,9])await qa.assertPrivate(who,historicalPath);
 exec(p.verifyDormant);
 await preserved();
 assert.equal(exec("SELECT md5(string_agg(n.nspname||'.'||p.proname||pg_get_function_identity_arguments(p.oid)||pg_get_functiondef(p.oid)||coalesce(p.proacl::text,''),'|' ORDER BY n.nspname,p.proname,p.oid)) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname IN ('schoolnet_private','public') AND p.prokind='f' AND n.nspname||'.'||p.proname<>ALL(ARRAY["+p.plan.newFunctions.map(lit).join(",")+"]::text[])"),originalFunctions);
 console.log("R25_G43_INTEGRATED_PASS: exact atomic SQL + 3 exact Edge services, real Auth/JWT/PostgREST/Storage, 20 denied RPC probes, preserved legacy row and PDF bytes, injected rollback, no activation");
}
