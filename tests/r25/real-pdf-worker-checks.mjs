// Real PostgREST service-only RPC in the disposable Supabase runtime.
// The fixture already uploaded the locally rendered PDF; this tests the
// reservation and worker commit boundary, not the future preparation Edge.
import assert from "node:assert/strict";
import {renderR25ProfessionalBulletin} from "../../supabase/proposals/r25-professional-pdf/schoolnetR25ProfessionalPdf.mjs";
import {pdfWorkerName,pdfWorkerFunctions,pdfWorkerTable,grantPdfWorker,revokePdfWorker,assertPdfWorkerClosed} from "./pdf-worker-disposable.mjs";
const denial=r=>assert.ok([400,401,403,404,409,422].includes(r.status),"Unexpected HTTP "+r.status+" "+String(r.data?.code??""));
export async function openPdfWorkerRecipe({qa,exec,school,cid,rendered,path,fp}){
 const claim=qa.user(7).claims;
 const common={p_school:school.slice(1,-1),p_case:cid.slice(1,-1),p_version:3,p_actor:claim.sub,p_session:claim.session_id,p_exp:claim.exp,p_sha:null,p_bytes:null,p_fingerprint:null,p_content:null};
 const body=(action,overrides={})=>({...common,p_action:action,...(action==="source"?{}:{p_sha:rendered.sha256,p_bytes:rendered.bytes.length}),...(["register","visa"].includes(action)?{p_fingerprint:fp,p_content:"\\x"+rendered.bytes.toString("hex")} : {}),...overrides});
 const call=(action,patch={})=>qa.rpc("service",pdfWorkerName,body(action,patch));
 const checked=async(action,patch={})=>{const r=await call(action,patch);assert.equal(r.status,200,"PDF worker "+action+" HTTP "+r.status+" "+String(r.data?.code??""));return r.data;};
 const close=()=>{exec("BEGIN; "+revokePdfWorker+" NOTIFY pgrst,'reload schema'; COMMIT;");assertPdfWorkerClosed(exec);};
 denial(await call("source"));
 exec("BEGIN; GRANT USAGE ON SCHEMA schoolnet_private TO service_role; "+grantPdfWorker+" NOTIFY pgrst,'reload schema'; COMMIT;");
 try{
  assert.equal(exec("SELECT count(*) FROM unnest(ARRAY["+pdfWorkerFunctions.map(f=>"'"+f+"'").join(",")+"]) f WHERE has_function_privilege('service_role',to_regprocedure(f),'EXECUTE')"),"2");
  for(let i=0;i<30;i++){const r=await call("source");if(r.status===200)break;assert.ok(r.status===404||r.data?.code==="PGRST202","Unexpected source HTTP "+r.status+" "+String(r.data?.code??""));assert.ok(i<29);await new Promise(r=>setTimeout(r,500));}
  for(const who of [7,6,5,"anon"])denial(await qa.rpc(who,pdfWorkerName,body("source")));
  denial(await call("source",{p_actor:qa.user(6).claims.sub,p_session:qa.user(6).claims.session_id}));
  denial(await call("source",{p_session:qa.user(6).claims.session_id}));
  denial(await call("source",{p_version:4}));
  const source=await checked("source");
  const actual=renderR25ProfessionalBulletin(source.source,source.expected,source.sourceText);
  assert.deepEqual(actual.bytes,rendered.bytes);
  assert.equal(source.artifactId,null);assert.equal(source.visaId,null);
  const reservation=await checked("reserve");assert.equal(reservation.path,path);assert.equal(reservation.sha256,rendered.sha256);
  denial(await call("reserve",{p_sha:"a".repeat(64)}));
  const inspected=await checked("inspect");assert.equal(inspected.fingerprint,fp);assert.equal(inspected.artifactId,null);
  denial(await call("visa"));
  denial(await call("register",{p_content:"\\x"+rendered.wrong.toString("hex")}));
  const manifest=await checked("register");assert.equal(manifest.replayed,false);assert.equal(manifest.visaId,null);
  const replay=await checked("register");assert.equal(replay.replayed,true);assert.equal(replay.artifactId,manifest.artifactId);
  const preVisa=await checked("source");assert.equal(preVisa.artifactId,manifest.artifactId);assert.equal(preVisa.visaId,null);
  const visa=await checked("visa");assert.ok(visa.visaId);assert.equal(visa.artifactId,manifest.artifactId);
  assert.equal((await checked("visa")).replayed,true);
  const after=await checked("inspect");assert.equal(after.fingerprint,fp);assert.equal(after.visaId,visa.visaId);
  assert.equal(exec("SELECT count(*) FROM "+pdfWorkerTable),"1");
  await qa.assertPrivate(7,path);
  console.log("PASS R25 REAL PDF WORKER RPC: actual PostgREST service-only source/reservation/manifest/visa, exact approved PDF bytes and closed direct Storage");
  return {manifest,visa};
 }finally{close();}
}
