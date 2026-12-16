// R2.5-F.3-A: extend the exact committed HTTP reopening/resubmission
// fixture into a SECOND genuine publication; no hosted data or privileges.
import assert from "node:assert/strict";
import {randomUUID} from "node:crypto";
import {renderQaBulletin} from "./professional-pdf-qa.mjs";
import {prepareThroughEdge} from "./real-pdf-preparation-checks.mjs";
import {publishThroughEdge} from "./real-publication-runtime-checks.mjs";
import {withAdminHttp,openCircuitThroughHttp,grantFamilyThroughHttp} from "./admin-lifecycle-disposable.mjs";
import {verifyRepublicationFamily} from "./real-family-runtime-checks.mjs";
const n="schoolnet_private.";
export async function testRepublicationHttp(x){
 assert.equal(process.env.CI,"true");
 const {qa,exec,owner,lit,q,school,cid,registered,mode,revision,bid,oldPath,oldPdf,oldManifest,oldVisa,oldFamily,verify}=x;
 const next=revision+1,version=3*next;
 assert.ok([1,2].includes(revision));assert.ok(["simplified","advanced"].includes(mode));
 assert.equal(exec("SELECT document_revision||':'||row_version||':'||state FROM "+n+"school_bulletin_v2_cases WHERE id="+cid),next+":"+version+":approved");
 const tables=[
  ["school_bulletin_v2_snapshots","r25_scope_id="+lit(registered)+" AND document_revision<="+revision,"document_revision"],
  ["school_bulletin_v2_events","case_id="+cid+" AND to_version<="+3*revision,"to_version"],
  ["school_bulletin_r25_approval_reopenings","case_id="+cid+" AND document_revision<="+revision,"document_revision"],
  ["school_bulletin_r25_pdf_reservations","case_id="+cid+" AND document_revision="+revision,"document_revision"],
  ["school_bulletin_v2_pdf_artifacts","id="+lit(oldManifest.artifactId),"id"],
  ["school_bulletin_v2_pilot_visas","id="+lit(oldVisa.visaId),"id"],
  ["school_bulletin_publication_bindings","id="+lit(bid),"id"],
  ["school_bulletin_publication_windows","binding_id="+lit(bid),"binding_id"],
  ["school_bulletin_publication_pending_events","binding_id="+lit(bid),"sequence_no"],
  ["school_bulletin_publication_final_events","binding_id="+lit(bid),"created_at,id"],
  ["school_bulletin_publication_receipts","binding_id="+lit(bid),"id"],
  ["school_bulletin_r25_simplified_commands","binding_id="+lit(bid),"binding_id"],
  ["school_bulletin_r25_family_grants","binding_id="+lit(bid),"id"],
  ["school_bulletin_r25_family_revocations","grant_id IN(SELECT id FROM "+n+"school_bulletin_r25_family_grants WHERE binding_id="+lit(bid)+")","grant_id"]
 ];
 const freeze=()=>[...tables.map(([t,w,o])=>exec("SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY "+o+"),'[]'::jsonb)::text FROM "+n+t+" t WHERE "+w)),exec("SELECT jsonb_build_object('id',id,'version',version,'updated_at',updated_at,'metadata',metadata)::text FROM storage.objects WHERE bucket_id='schoolnet-v2-pilot-private-pdf' AND name="+lit(oldPath))];
 const historical=freeze();
 const historicalBytes=Buffer.from(oldPdf.bytes);assert.deepEqual(await qa.readFixturePdf(oldPath),historicalBytes);
 assert.equal(exec("SELECT count(*) FROM "+n+"school_bulletin_r25_family_grants WHERE binding_id="+lit(bid)),"2");
 // In advanced mode the original publisher was explicitly revoked during
 // the previous test. Do not re-enable that membership. Nominate a fresh
 // local GoTrue actor for the next circuit, preserving the old roster.
 const publisher=mode==="advanced"?42:7;
 if(mode==="advanced"){
  assert.equal(exec("SELECT (revoked_at IS NOT NULL) FROM public.schoolnet_school_memberships WHERE school_id="+school+" AND user_id="+q(41)),"t");
  exec("INSERT INTO public.profiles(id,role,full_name) VALUES("+q(42)+",'school_admin','QA second publisher'); INSERT INTO public.schoolnet_school_memberships(id,school_id,user_id,member_role,status) VALUES(gen_random_uuid(),"+school+","+q(42)+",'school_admin','active');");
 }
 const core={p_school:school.slice(1,-1),p_scope:registered},args={...core,p_case:cid.slice(1,-1),p_case_version:version,p_configuration_version:1,p_authorizer:q(mode==="advanced"?40:7).slice(1,-1),p_publisher:q(publisher).slice(1,-1),p_days:7,p_reason:"QA next revision roster"};
 const denyOpening=async()=>withAdminHttp(qa,exec,"circuit",async(call,reject)=>{
  const row=await call("circuit_read",core);assert.equal(row.bindingId,null);assert.equal(row.caseVersion,version);
  await reject(8,"bind_open",args);assert.equal((await call("circuit_read",core)).bindingId,null);
 },{name:"circuit_read",args:core});
 await denyOpening(); // cannot create a revised circuit without PDF + visa.
 const digest=exec("SELECT s.source_digest FROM "+n+"school_bulletin_v2_cases c JOIN "+n+"school_bulletin_v2_snapshots s ON s.id=c.snapshot_id WHERE c.id="+cid);
 assert.match(digest,/^[a-f0-9]{64}$/);
 const rendered=renderQaBulletin({exec,owner,cid,ready:{digest},mode,verify,revision:next,correctedFrom:revision});
 assert.notEqual(rendered.sha256,oldPdf.sha256);
 const path=exec("SELECT "+n+"r25_pdf_path(c,"+lit(digest)+","+lit(rendered.sha256)+") FROM "+n+"school_bulletin_v2_cases c WHERE c.id="+cid);
 assert.notEqual(path,oldPath);assert.ok(path.includes("/revision-"+next+"-"));
 const {manifest,visa}=await prepareThroughEdge({qa,exec,lit,school,cid,rendered,path,revision:next,prior:oldManifest,onPrepared:denyOpening});
 assert.notEqual(manifest.artifactId,oldManifest.artifactId);assert.notEqual(visa.visaId,oldVisa.visaId);
 assert.equal(exec("SELECT count(*) FROM storage.objects WHERE bucket_id='schoolnet-v2-pilot-private-pdf'"),"2");
 assert.deepEqual(await qa.readFixturePdf(path),Buffer.from(rendered.bytes));
 const circuit=await openCircuitThroughHttp({qa,exec,q,school,cid,registered,mode,revision:next,publisher});
 assert.notEqual(circuit.bindingId,bid);
 const {published}=await publishThroughEdge({qa,exec,owner,lit,school,cid,bid:circuit.bindingId,mode,sha:rendered.sha256,revision:next,publisher,previous:{bindingId:bid,sha256:oldPdf.sha256}});
 assert.notEqual(published.eventId,oldFamily.published.eventId);
 const family={oldInput:oldFamily.input,newInput:{caseId:cid.slice(1,-1),publicationId:published.eventId},revision:next,sha256:rendered.sha256,bytes:rendered.bytes,path};
 assert.equal(exec("SELECT count(*) FROM "+n+"school_bulletin_r25_family_grants WHERE binding_id="+lit(circuit.bindingId)),"0");
 await verifyRepublicationFamily(x,{...family,granted:false});
 const {pg,sg}=await grantFamilyThroughHttp({qa,exec,q,school,bid:circuit.bindingId});
 assert.equal(new Set([pg,sg,oldFamily.pg,oldFamily.sg]).size,4);
 await verifyRepublicationFamily(x,{...family,granted:true});
 assert.deepEqual(freeze(),historical);assert.deepEqual(await qa.readFixturePdf(oldPath),historicalBytes);
 // The new live publication must prevent closure until explicitly withdrawn.
 // Emergency withdrawal goes through the real Super Admin RPC.
 await withAdminHttp(qa,exec,"circuit",async(call,reject)=>{
  await reject(8,"close_scope",{...core,p_reason:"QA second publication still active"});
  const withdraw={p_school:core.p_school,p_case:args.p_case,p_binding:circuit.bindingId,p_expected:published.eventId,p_key:randomUUID(),p_reason:"QA retrait de la seconde publication"};
  await reject(7,"emergency_withdraw",withdraw);await reject(8,"emergency_withdraw",{...withdraw,p_expected:oldFamily.published.eventId});
  const first=await call("emergency_withdraw",withdraw);assert.equal(first.action,"withdrawn");assert.equal(first.replayed,false);
  const repeat=await call("emergency_withdraw",withdraw);assert.equal(repeat.replayed,true);assert.equal(first.eventId,repeat.eventId);
  const state=await call("circuit_read",core);assert.equal(state.latestFinalAction,"withdrawn");assert.equal(state.bindingId,circuit.bindingId);
 },{name:"circuit_read",args:core});
 await verifyRepublicationFamily(x,{...family,granted:false});
 assert.deepEqual(freeze(),historical);
 assert.deepEqual(await qa.readFixturePdf(oldPath),historicalBytes);assert.deepEqual(await qa.readFixturePdf(path),Buffer.from(rendered.bytes));
 if(mode==="advanced")assert.equal(exec("SELECT (revoked_at IS NOT NULL) FROM public.schoolnet_school_memberships WHERE school_id="+school+" AND user_id="+q(41)),"t");
 assert.equal(exec("SELECT count(*) FROM "+n+"school_bulletin_r25_family_grants"),"4");
 console.log("PASS R25 F3-A REAL REPUBLICATION "+mode+": R"+revision+" -> R"+next+", new immutable PDF/reservation/visa/roster/receipt/publication, no access before fresh grants, exact parent/student bytes, old rights denied, second withdrawal, 14 historical sets + old object unchanged");
}
