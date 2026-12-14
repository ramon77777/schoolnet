// Real HTTP checks on the same pedagogical/publication fixture as SQL CI.
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {parseDocuments,parseProof,sameProof} from "../../src/features/official-documents/lib/r25PublicationUiModel.ts";
import {installRevisionFamilyAccess,installFamilyAPI} from "./family-api-disposable.mjs";
import {installAdmin,grantFamilyThroughHttp} from "./admin-lifecycle-disposable.mjs";
import {once,ORIGIN} from "./real-family-runtime-kit.mjs";
const n="schoolnet_private.",g=n+"school_bulletin_r25_family_grants",z=n+"school_bulletin_r25_family_revocations";
const funcs=[n+"r25_family_api_list()",n+"r25_family_api_proof(uuid,uuid)","public.schoolnet_bulletin_r25_family_list()","public.schoolnet_bulletin_r25_family_download_proof(uuid,uuid)"];
const listName="schoolnet_bulletin_r25_family_list",proofName="schoolnet_bulletin_r25_family_download_proof";
function acl(exec,open){
 const prefix=open?"GRANT EXECUTE ON FUNCTION ":"REVOKE EXECUTE ON FUNCTION ",suffix=open?" TO authenticated;":" FROM authenticated;";
 exec("BEGIN; "+funcs.map(f=>prefix+f+suffix).join(" ")+" NOTIFY pgrst, 'reload schema'; COMMIT;");
 const expected=open?"4":"0";
 assert.equal(exec("SELECT count(*) FROM unnest(ARRAY["+funcs.map(f=>"'"+f+"'").join(",")+"]) f WHERE has_function_privilege('authenticated',to_regprocedure(f),'EXECUTE')"),expected);
 assert.equal(exec("SELECT count(*) FROM unnest(ARRAY['anon','service_role']) r CROSS JOIN unnest(ARRAY["+funcs.map(f=>"'"+f+"'").join(",")+"]) f WHERE has_function_privilege(r,to_regprocedure(f),'EXECUTE')"),"0");
}
const deny=r=>assert.ok([400,401,403,404,409,422].includes(r.status),"Unexpected HTTP denial status "+r.status);
async function pdfDenied(r){deny(r);assert.doesNotMatch(r.headers.get("content-type")??"",/application\/pdf/);}
async function list(x,who){
 const started=performance.now();const r=await x.qa.rpc(who,listName);const elapsed=Math.round(performance.now()-started);assert.equal(r.status,200,"Family list HTTP "+r.status+" "+String(r.data?.code??"")+" "+String(r.data?.message??""));parseDocuments(r.data);assert.ok(elapsed<7000,"Family list must complete below the API statement budget: "+elapsed+"ms");console.log("QA family list "+elapsed+"ms, "+r.data.length+" item(s)");return r.data;
}
async function withAPI(x,body){
 acl(x.exec,true);
 try{
  // PostgREST schema-cache reload is asynchronous; retry only stale schema.
  for(let i=0;i<30;i++){
   const started=performance.now();const r=await x.qa.rpc(5,listName);
   if(r.status===200){const elapsed=Math.round(performance.now()-started);assert.ok(elapsed<7000,"First family list exceeds API latency budget: "+elapsed+"ms");console.log("QA first family list "+elapsed+"ms, "+r.data.length+" item(s)");break;}
   assert.ok(r.data?.code==="PGRST202"||r.status===404,"Unexpected local API status "+r.status+" "+String(r.data?.message??""));
   assert.ok(i<29,"PostgREST schema reload did not complete");
   await new Promise(r=>setTimeout(r,500));
  }
  return await body();
 }finally{acl(x.exec,false);}
}
export async function familyBefore(x){
 const {exec,owner,q,lit,school,cid,bid,qa}=x;
 const fixture=readFileSync("tests/s4g6c3/family-download-fixtures.sql","utf8");
 exec(once(fixture,"ALTER TABLE auth.users ADD COLUMN raw_app_meta_data jsonb NOT NULL DEFAULT '{}'::jsonb;\n",""));
 exec(readFileSync("supabase/proposals/r25c3a_family_access_CANDIDATE_ONLY.sql","utf8"));
 installRevisionFamilyAccess(exec);
 installFamilyAPI(exec);
 assert.equal(exec("SELECT (ARRAY['join_collapse_limit=1','from_collapse_limit=1','jit=off']::text[] <@ proconfig) FROM pg_proc WHERE oid='schoolnet_private.r25_family_manifest(uuid,uuid)'::regprocedure;"),"t");
 exec("INSERT INTO public.profiles(id,role,full_name) VALUES("+q(62)+",'parent','QA unrelated parent'); INSERT INTO public.parent_links VALUES("+q(60)+","+q(9)+","+q(5)+");");
 installAdmin(exec,"family");
 const {pg,sg}=await grantFamilyThroughHttp({qa,exec,q,school,bid});
 const ctx={...x,pg,sg,caseId:cid.slice(1,-1)};
 deny(await qa.rpc(5,listName)); // Installed but dormant.
 await withAPI(ctx,async()=>{
  for(const who of [5,9,62])assert.deepEqual(await list(ctx,who),[]);
  for(const who of ["anon","service",7])deny(await qa.rpc(who,listName));
  const bad={caseId:ctx.caseId,publicationId:"a1000000-0000-4000-8000-000000000099"};
  await pdfDenied(await qa.callEdge(5,bad));
  await qa.assertPrivate(5,x.path);await qa.assertPrivate("anon",x.path);
 });
 console.log("PASS real PostgREST ACL/empty family list before publication, private Storage inaccessible directly");
 return ctx;
}
export async function familyPublished(x,published){
 const {qa,exec,owner,school,lit,pg}=x;
 assert.ok(qa.bytes instanceof Uint8Array,"First PDF reference required before family download");
 const input={caseId:x.caseId,publicationId:published.eventId};
 const body={p_case:input.caseId,p_publication:input.publicationId};
 await withAPI(x,async()=>{
  let proof;
  for(const who of [5,9]){
   const items=await list(x,who);assert.equal(items.length,1);assert.equal(items[0].publicationId,input.publicationId);assert.equal(items[0].revision,x.revision);
   for(const field of ["sha256","fingerprint","objectPath","schoolId","sourceDigest"])assert.equal(Object.hasOwn(items[0],field),false);
   const started=performance.now();const p=await qa.rpc(who,proofName,body);const elapsed=Math.round(performance.now()-started);assert.equal(p.status,200,"Family proof HTTP "+p.status+" "+String(p.data?.message??""));assert.ok(elapsed<7000,"Family proof exceeds API latency budget: "+elapsed+"ms");console.log("QA family proof "+elapsed+"ms");assert.equal(p.data.revision,x.revision);assert.equal(p.data.sha256,x.sha);assert.equal(p.data.bytes,qa.bytes.length);
   const parsed=parseProof(p.data,items[0]);if(proof)assert.equal(sameProof(parsed,proof),true);proof=parsed;
   const r=await qa.callEdge(who,input);
   assert.equal(r.status,200,"Actual local Edge download "+r.status);assert.match(r.headers.get("content-type")??"",/^application\/pdf/);
   assert.match(r.headers.get("cache-control")??"",/private, no-store/);assert.match(r.headers.get("content-disposition")??"",new RegExp('^attachment; filename="schoolnet-bulletin-specimen-R'+x.revision+'\\.pdf"$'));
   assert.equal(r.headers.get("x-content-type-options"),"nosniff");assert.deepEqual(new Uint8Array(await r.arrayBuffer()),qa.bytes);
   await qa.assertPrivate(who,x.path);
  }
  // After the first actual HTTP successes, record a server-side timing with
  // the same authenticated context; do not warm the plan before the HTTP test.
  const plan=exec("BEGIN; SET LOCAL ROLE authenticated; "+x.claims(5)+"EXPLAIN (ANALYZE,BUFFERS,SETTINGS) SELECT public.schoolnet_bulletin_r25_family_download_proof("+x.cid+","+x.lit(published.eventId)+"); ROLLBACK;");
  assert.match(plan,/^Execution Time: [0-9.]+ ms$/);
  console.log("QA family proof SQL "+plan);
  for(const who of [6,7,8,40,41,62]){
   deny(await qa.rpc(who,proofName,body));
   await pdfDenied(await qa.callEdge(who,input));
  }
  for(const who of ["anon","service"])deny(await qa.rpc(who,proofName,body));
  assert.deepEqual(await list(x,62),[]);
  await pdfDenied(await qa.callEdge(5,{...input,objectPath:x.path}));
  await pdfDenied(await qa.callEdge(5,{...input,revision:x.revision===1?2:1}));
  await pdfDenied(await qa.callEdge(5,{...input,publicationId:"a1000000-0000-4000-8000-000000000099"}));
  await pdfDenied(await qa.callEdge(5,input,{raw:true,origin:"http://localhost:5173"}));
  // Actual session expiry; keep token unchanged and restore the fixture only.
  const sess=qa.session(9),prior=exec("SELECT coalesce(not_after::text,'NULL') FROM auth.sessions WHERE id="+sess);
  exec("UPDATE auth.sessions SET not_after=clock_timestamp()-interval '1 minute' WHERE id="+sess);
  try{deny(await qa.rpc(9,proofName,body));await pdfDenied(await qa.callEdge(9,input));}
  finally{exec("UPDATE auth.sessions SET not_after="+(prior==="NULL"?"NULL":lit(prior)+"::timestamptz")+" WHERE id="+sess);}
  assert.equal((await qa.rpc(9,proofName,body)).status,200);
  const revoke="SELECT schoolnet_private.r25_family_revoke("+school+","+lit(pg)+",'QA during private file read')";
  await qa.duringRead(9,input,()=>assert.equal(JSON.parse(exec(owner(8,revoke))).revoked,true));
  assert.deepEqual(await list(x,9),[]);await pdfDenied(await qa.callEdge(9,input));assert.equal((await list(x,5)).length,1);
 });
 console.log("PASS real family JWT/RPC/Edge/Storage, exact bytes, private no-store, wrong actor/session, revocation between actual file read and second proof");
 return {...x,input,published};
}
export async function beforeWithdrawal(x,change){
 await withAPI(x,async()=>{
  assert.equal((await list(x,5)).length,1);
  await x.qa.duringRead(5,x.input,change);
  assert.deepEqual(await list(x,5),[]);await pdfDenied(await x.qa.callEdge(5,x.input));
 });
 console.log("PASS withdrawal during actual private file read prevents delivery");
}
export async function familyWithdrawn(x){
 const {qa,exec}=x;
 await withAPI(x,async()=>{
  for(const who of [5,9,62])assert.deepEqual(await list(x,who),[]);
  for(const who of [5,9])await pdfDenied(await qa.callEdge(who,x.input));
 });
 assert.equal(exec("SELECT count(*) FROM "+g),"2");assert.equal(exec("SELECT count(*) FROM "+z),"1");
 deny(await qa.rpc(5,listName));
 console.log("PASS real family HTTP after withdrawal; original history remains, all four APIs closed again");
}

// Second publication: the earlier PDF remains denied throughout. Even a
// successfully published new revision is invisible until new grants exist.
export async function verifyRepublicationFamily(x,{oldInput,newInput,revision,sha256,bytes,path,granted}){
 const {qa}=x;
 await withAPI(x,async()=>{
  for(const who of [5,9]){
   const docs=await list(x,who),oldBody={p_case:oldInput.caseId,p_publication:oldInput.publicationId};
   deny(await qa.rpc(who,proofName,oldBody));await pdfDenied(await qa.callEdge(who,oldInput));
   const newBody={p_case:newInput.caseId,p_publication:newInput.publicationId};
   if(!granted){assert.deepEqual(docs,[]);deny(await qa.rpc(who,proofName,newBody));await pdfDenied(await qa.callEdge(who,newInput));continue;}
   assert.equal(docs.length,1);assert.equal(docs[0].caseId,newInput.caseId);assert.equal(docs[0].publicationId,newInput.publicationId);assert.equal(docs[0].revision,revision);
   const proof=await qa.rpc(who,proofName,newBody);assert.equal(proof.status,200);parseProof(proof.data,docs[0]);assert.equal(proof.data.sha256,sha256);assert.equal(proof.data.bytes,bytes.length);assert.equal(proof.data.revision,revision);
   const pdf=await qa.callEdge(who,newInput);assert.equal(pdf.status,200);assert.match(pdf.headers.get("content-type")??"",/^application\/pdf/);assert.match(pdf.headers.get("cache-control")??"",/private, no-store/);assert.match(pdf.headers.get("content-disposition")??"",new RegExp("R"+revision+"\\.pdf"));assert.deepEqual(Buffer.from(await pdf.arrayBuffer()),Buffer.from(bytes));
   await qa.assertPrivate(who,path);
  }
  assert.deepEqual(await list(x,62),[]);await pdfDenied(await qa.callEdge(62,newInput));
 });
}
