// SQL integration only: exact historical PDF/publication DDL; real scope,
 // source and real rendered bytes. Disconnected Storage metadata is synthetic;
 // real Storage/Edge jobs use the exact rendered PDF through the same contract.
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {familyBefore,familyPublished,familyWithdrawn} from "./family-access-disposable.mjs";
import {testOperatorCommand} from "./operator-command-disposable.mjs";
import {renderQaBulletin} from "./professional-pdf-qa.mjs";
import {installPdfWorker,testPdfWorker} from "./pdf-worker-disposable.mjs";
import {testCircuitAdmin} from "./admin-lifecycle-disposable.mjs";
import {reopenProbe} from "./post-approval-reopen-disposable.mjs";
import {testPostApprovalResubmit} from "./post-approval-resubmit-disposable.mjs";
export function testPublication({exec,owner,asRole,claims,q,lit,session,school,cid,registered,approver,teacher,ready,mode,cfg,verify,fn,cut,mig}){
 const read=p=>readFileSync(p,"utf8"),n="schoolnet_private.",a=n+"school_bulletin_v2_pdf_artifacts",v=n+"school_bulletin_v2_pilot_visas",b=n+"school_bulletin_publication_bindings",e=n+"school_bulletin_publication_final_events",w=n+"school_bulletin_publication_windows",p=n+"school_bulletin_publication_pending_events",rr=n+"school_bulletin_publication_receipts",z=n+"school_bulletin_r25_scope_closures";
 const pdf=mig("20261202081748_schoolnet_v8_s4g6b_hosted_private_pdf.sql");
 exec("CREATE SCHEMA storage; CREATE TABLE storage.buckets(id text PRIMARY KEY,public boolean NOT NULL); CREATE TABLE storage.objects(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),bucket_id text REFERENCES storage.buckets(id),name text,version text,updated_at timestamptz,metadata jsonb,archived_at timestamptz,is_delete_marker boolean,UNIQUE(bucket_id,name)); INSERT INTO storage.buckets VALUES('schoolnet-v2-pilot-private-pdf',false);");
 exec(cut(pdf,"CREATE TABLE schoolnet_private.school_bulletin_v2_pdf_artifacts","CREATE FUNCTION schoolnet_private.s4g6b_approved_source"));
 exec(fn(pdf,"schoolnet_private.s4g6b_object_fingerprint"));
 const oldNames=["s4g6c2a_publication_authorization","s4g6c2b_publication_final_check","s4g6c3a_specimen_publication","s4g6c3b_family_download","s4g6c3c_publication_api"];
 for(const name of oldNames){const old=read("supabase/proposals/"+name+"_CANDIDATE_ONLY.sql"); const tables=old.match(/^CREATE TABLE [\s\S]*?;(?=\n)/gm)??[];assert.ok(tables.length);exec(tables.join("\n"));for(const t of tables){const table=t.match(/^CREATE TABLE ([a-z0-9_.]+)/)[1];exec("ALTER TABLE "+table+" ENABLE ROW LEVEL SECURITY; REVOKE ALL ON TABLE "+table+" FROM PUBLIC,anon,authenticated,service_role;");}if(name==="s4g6c3a_specimen_publication")exec(fn(old,"schoolnet_private.s4g6c_verify_pdf_bytes"));}
 for(const name of ["r25c1_publication_binding","r25c2a_pending_publication","r25c2b1_final_publication","r25c2b2c_scoped_pdf_publication"])exec(read("supabase/proposals/"+name+"_CANDIDATE_ONLY.sql"));
 exec(read("supabase/proposals/r25f2c2a_revision_publication_fence_CANDIDATE_ONLY.sql"));
 assert.equal(exec("SELECT count(*) FROM pg_trigger WHERE tgname='r25_revision_binding_fence' AND NOT tgisinternal"),"1");
 const revision=Number(exec("SELECT document_revision FROM schoolnet_private.school_bulletin_v2_cases WHERE id="+cid)),caseVersion=3*revision;
 assert.ok([1,2].includes(revision));
 const configurationId=exec("SELECT configuration_id FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes WHERE id="+lit(registered));
 if(revision===1){
 // Synthetic owner-only denial fixture for original R1 non-regression.
 const r2Fence="BEGIN; SET CONSTRAINTS ALL IMMEDIATE; ALTER TABLE schoolnet_private.school_bulletin_v2_cases DISABLE TRIGGER r25_ped_physical_guard; UPDATE schoolnet_private.school_bulletin_v2_cases SET document_revision=2 WHERE id="+cid+"; ALTER TABLE schoolnet_private.school_bulletin_v2_cases ENABLE TRIGGER r25_ped_physical_guard; "+claims(7)+"SELECT schoolnet_private.r25_scope_for_case("+cid+","+lit(configurationId)+"); ROLLBACK;";
 exec(r2Fence,/R25_REVISED_PUBLICATION_DISABLED/);
 assert.equal(exec("SELECT document_revision FROM schoolnet_private.school_bulletin_v2_cases WHERE id="+cid),"1");
 }else{exec(owner(7,"SELECT schoolnet_private.r25_scope_for_case("+cid+","+lit(configurationId)+")"),/R25_REVISED_PUBLICATION_DISABLED/);}
 assert.equal(exec("SELECT count(*) FROM pg_proc f JOIN pg_namespace s ON s.oid=f.pronamespace CROSS JOIN unnest(ARRAY['anon','authenticated','service_role']) r WHERE s.nspname='schoolnet_private' AND f.proname LIKE 'r25_%' AND has_function_privilege(r,f.oid,'EXECUTE');"),"0");
 for(const t of [a,v,b,e,w,p,rr,z]){assert.equal(exec("SELECT relrowsecurity FROM pg_class WHERE oid='"+t+"'::regclass;"),"t");assert.equal(exec("SELECT count(*) FROM unnest(ARRAY['anon','authenticated','service_role']) r WHERE has_table_privilege(r,'"+t+"','SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') OR has_any_column_privilege(r,'"+t+"','SELECT,INSERT,UPDATE,REFERENCES');"),"0");}
 installPdfWorker(exec);
 exec(read("supabase/proposals/r25f2c2c3a_revision_publication_kernel_CANDIDATE_ONLY.sql"));
 exec(read("supabase/proposals/r25f2c3a_post_approval_reopen_CANDIDATE_ONLY.sql"));
 exec(read("supabase/proposals/r25f2c3b_post_approval_resubmit_CANDIDATE_ONLY.sql"));
 exec(read("supabase/proposals/r25f2c3c_reopening_api_CANDIDATE_ONLY.sql"));
 exec(read("supabase/proposals/r25f3a_republication_pdf_fence_CANDIDATE_ONLY.sql"));
 assert.equal(exec("SELECT count(*) FROM unnest(ARRAY['anon','authenticated','service_role']) r WHERE has_function_privilege(r,'schoolnet_private.r25_revision_publication_scope(uuid,uuid)','EXECUTE')"),"0");
 const reopen=reopenProbe({exec,claims,q,lit,school,cid,registered,ready,revision,configurationId,mode});
 reopen.unbound();
 const rendered=renderQaBulletin({exec,owner,cid,ready,mode,verify,revision}),byteLength=rendered.bytes.length;
 const content="decode('"+rendered.bytes.toString("hex")+"','hex')",wrong="decode('"+rendered.wrong.toString("hex")+"','hex')";
 const sha=exec("SELECT encode(sha256("+content+"),'hex')");assert.equal(sha,rendered.sha256);
 const path=exec("SELECT schoolnet_private.r25_pdf_path(c,"+lit(ready.digest)+","+lit(sha)+") FROM schoolnet_private.school_bulletin_v2_cases c WHERE c.id="+cid);
 assert.match(path,/^r25\//);assert.equal(exec("SELECT octet_length("+content+")"),String(byteLength));
 const authz=mode==="simplified"?7:40,publisher=mode==="simplified"?7:41;
 for(const n of [40,41]){exec("INSERT INTO auth.users(id,email_confirmed_at) VALUES("+q(n)+",now()); INSERT INTO auth.sessions VALUES("+session(n)+","+q(n)+",now()+interval '1 hour'); INSERT INTO public.profiles(id,role,full_name) VALUES("+q(n)+",'school_admin','QA actor'); INSERT INTO public.schoolnet_school_memberships(id,school_id,user_id,member_role,status) VALUES(gen_random_uuid(),"+school+","+q(n)+",'school_admin','active');");}
 if(revision===2)exec(owner(8,"SELECT schoolnet_private.r25_revision_publication_scope("+cid+","+lit(configurationId)+")"),/R25_REV_PUBLICATION_EVIDENCE/);
 const fakefp="a".repeat(64);
 const write=(action,fp=fakefp,body=content)=>"SELECT schoolnet_private.r25_pdf_write("+cid+","+caseVersion+","+lit(action)+","+lit(sha)+","+lit(fp)+","+body+")";
 exec(owner(6,write("register")),/R25_PED_WRITE_DENIED/);
 exec(asRole(7,write("register")),/42501/);
 exec(owner(7,write("register",fakefp,wrong)),/R25_PDF_INVALID/);
 exec(owner(7,write("register")),revision===1?/R25_PDF_PRIVATE_OBJECT/:/R25_PDF_RESERVATION_REVISION/);
 exec("INSERT INTO storage.objects(bucket_id,name,version,updated_at,metadata,is_delete_marker) VALUES('schoolnet-v2-pilot-private-pdf',"+lit(path)+",'qa-v1',clock_timestamp(),'{\"size\":"+byteLength+",\"mimetype\":\"application/pdf\"}',false);");
 const fp=exec("SELECT schoolnet_private.s4g6b_object_fingerprint("+lit(path)+","+byteLength+")");
 if(revision===2)exec(owner(8,"SELECT schoolnet_private.r25_revision_publication_scope("+cid+","+lit(configurationId)+")"),/R25_REV_PUBLICATION_EVIDENCE/);
 if(revision===1){
  exec(owner(7,write("register")),/R25_PDF_OBJECT_CHANGED/);
  exec(owner(7,write("visa",fp)),/R25_PDF_MANIFEST_REQUIRED/);
 }else{
  exec(owner(7,write("register",fp)),/R25_PDF_RESERVATION_REVISION/);
 }
 testPdfWorker({exec,claims,q,lit,session,school,cid,rendered,content,wrong,path,fp,revision,retain:revision===2});
 // R2 retains exact worker evidence only inside the disposable fixture.
 const manifest=JSON.parse(exec(owner(7,write("register",fp))));assert.equal(manifest.replayed,revision===2);assert.equal(manifest.visaId,null);
 assert.equal(JSON.parse(exec(owner(7,write("register",fp)))).replayed,true);
 exec("BEGIN; UPDATE storage.objects SET version='changed'; "+claims(7)+write("visa",fp)+"; ROLLBACK;",/R25_PDF_OBJECT_CHANGED/);
 const visa=JSON.parse(exec(owner(7,write("visa",fp))));assert.ok(visa.visaId);assert.equal(visa.artifactId,manifest.artifactId);
 assert.equal(JSON.parse(exec(owner(7,write("visa",fp)))).replayed,true);
 // Never permit a legacy artifact/visa with a missing marker for a marked case.
 exec(owner(7,"INSERT INTO "+v+"(artifact_id,actor_id,case_version,pdf_sha256) VALUES("+lit(manifest.artifactId)+","+approver+","+caseVersion+","+lit(sha)+")"),/R25_PDF_MARKER/);
 assert.equal(exec("SELECT count(*) FROM "+a+" WHERE r25_scope_id="+lit(registered)),"1");
 assert.equal(exec("SELECT count(*) FROM "+v+" WHERE r25_scope_id="+lit(registered)),"1");

 const bind=(au,pu,version=caseVersion)=>"SELECT schoolnet_private.r25_bind_case("+[school,cid,version,1,q(au),q(pu),"'QA scope roster'"].join(",")+")";
 exec(owner(7,bind(authz,publisher)),/R25_CONFIG_DENIED/);
 exec(owner(8,mode==="simplified"?bind(40,41):bind(7,7)),/R25_BINDING_SEPARATION/);
 const historical=revision===2?exec("SELECT source_projection::text FROM schoolnet_private.school_bulletin_v2_snapshots WHERE r25_scope_id="+lit(registered)+" AND document_revision=1"):null;
 if(revision===2){
  exec(owner(8,bind(authz,publisher,3)),/R25_BINDING_CASE/);
  exec(owner(8,"SELECT schoolnet_private.r25_scope_for_case("+cid+","+lit(configurationId)+")"),/R25_REVISED_PUBLICATION_DISABLED/);
  exec("BEGIN; UPDATE storage.objects SET version='00000000-0000-4000-8000-000000000078' WHERE name="+lit(path)+"; "+claims(8)+bind(authz,publisher)+"; ROLLBACK;",/R25_REV_PUBLICATION_EVIDENCE/);
 }
 testCircuitAdmin({exec,claims,q,lit,school,cid,registered,mode,revision});
 const bid=exec(owner(8,bind(authz,publisher)));assert.match(bid,/^[a-f0-9-]{36}$/);
 assert.equal(exec("SELECT document_revision||':'||case_version FROM "+b+" WHERE id="+lit(bid)),revision+":"+caseVersion);
 if(revision===2){
  const columns="school_id,case_id,configuration_id,document_revision,case_version,snapshot_id,requester_id,approver_id,authorizer_id,publisher_id,approver_membership_id,approver_assigned_at,authorizer_membership_id,authorizer_assigned_at,publisher_membership_id,publisher_assigned_at,created_by,decision_reference";
  const forged=columns.replace("document_revision,case_version,snapshot_id","1,3,(SELECT id FROM schoolnet_private.school_bulletin_v2_snapshots WHERE r25_scope_id="+lit(registered)+" AND document_revision=1)");
  exec(owner(8,"INSERT INTO "+b+"("+columns+") SELECT "+forged+" FROM "+b+" WHERE id="+lit(bid)),/R25_BINDING_REVISION_MISMATCH/);
 }
 const window="SELECT schoolnet_private.r25_open_publication_window("+[school,lit(bid),7,"'QA limited window'"].join(",")+")";
 exec(owner(8,window));
 assert.equal(exec("SELECT (w.valid_until<=s.valid_until) FROM "+w+" w JOIN "+b+" b ON b.id=w.binding_id JOIN schoolnet_private.school_bulletin_r25_pedagogical_scopes s ON s.configuration_id=b.configuration_id WHERE b.id="+lit(bid)),"t");
 const op=(action,prev,k,d=null,why=null)=>"SELECT schoolnet_private.r25_pending_transition("+[school,cid,lit(bid),lit(action),prev===null?"NULL":lit(prev),q(k),d===null?"NULL":lit(d),why===null?"NULL":lit(why)].join(",")+")";
 exec(owner(6,op("authorize",null,50,sha)),/R25_CONFIG_DENIED|R25_BINDING_ACTOR/);
 exec(owner(authz,op("request",null,51,sha)),/R25_TRANSITION_ORDER|R25_BINDING_ACTOR/);
 if(revision===2){
  const oldDigest=exec("SELECT source_digest FROM schoolnet_private.school_bulletin_v2_snapshots WHERE r25_scope_id="+lit(registered)+" AND document_revision=1");
  assert.notEqual(oldDigest,ready.digest);exec(owner(authz,op("authorize",null,50,oldDigest)),/R25_EVIDENCE_DENIED/);
 }
 reopen.pending(bid);
 const family=familyBefore({exec,owner,asRole,claims,q,lit,session,school,cid,registered,bid,mode,content,wrong,sha,fp,revision});
 const operator=testOperatorCommand({exec,owner,asRole,claims,q,lit,school,cid,bid,mode,sha,content,wrong,revision});
 const authorized=JSON.parse(exec(owner(authz,op("authorize",null,50,sha))));
 assert.equal(operator.control(authz).status,"authorized");
 if(mode==="advanced"){assert.deepEqual(operator.active(operator.control(publisher)),["request"]);assert.deepEqual(operator.active(operator.control(authz)),["cancel"]);}
 if(mode==="advanced")exec(owner(authz,op("request",authorized.eventId,51,sha)),/R25_BINDING_ACTOR/);
 const requested=JSON.parse(exec(owner(publisher,op("request",authorized.eventId,51,sha))));
 assert.equal(requested.sequence,2);
 if(mode==="advanced")assert.deepEqual(operator.active(operator.control(7)),["finalize"]);
 const close="SELECT schoolnet_private.r25_close_ped_scope("+school+","+lit(registered)+",'QA terminal closure')";
 exec(owner(8,close),/R25_SCOPE_ACTIVE_PUBLICATION/);
 const issue=(body=content,sess=7)=>"SELECT schoolnet_private.r25_issue_receipt("+[school,lit(bid),lit(requested.eventId),approver,session(sess),"extract(epoch from clock_timestamp()+interval '30 minutes')::bigint",q(52),body].join(",")+")";
 const worker=s=>"BEGIN; SELECT set_config('request.jwt.claims','{\"role\":\"service_role\"}',true); "+s+"; COMMIT;";
 exec(owner(7,issue()),/R25_RECEIPT_DENIED/);exec(worker(issue(wrong)),/R25_FILE_MISMATCH/);exec(worker(issue(content,40)),/R25_RECEIPT_DENIED/);
 const rid=exec(worker(issue()));
 const finalize=(body=content)=>"SELECT schoolnet_private.r25_finalize("+[school,cid,lit(bid),lit(rid),q(52),body].join(",")+")";
 exec(owner(40,finalize()),/R25_BINDING_ACTOR/);
 exec(owner(7,finalize(wrong)),/R25_FILE_MISMATCH/);
 // This is real recomputation, no simulated approved_source substitution.
 exec("BEGIN; UPDATE public.assessment_submissions SET score=15; "+claims(7)+finalize()+"; ROLLBACK;",/S4G6B_OBSOLETE_SOURCE/);
 assert.equal(exec("SELECT count(*) FROM "+e),"0");
 const published=JSON.parse(exec(owner(7,finalize())));assert.equal(published.action,"published");assert.equal(published.familyAccessEnabled,false);
 const familyAfter=familyPublished(family,published);
 reopen.published(bid,published.eventId);
 exec(owner(7,finalize()),/R25_RECEIPT_DENIED|R25_FINAL_TERMINAL/);
 exec(owner(publisher,op("request",authorized.eventId,51,sha)),/R25_FINAL_TERMINAL/);
 exec(owner(8,op("abandon",requested.eventId,53,null,"QA invalid abandon")),/R25_FINAL_TERMINAL/);
 exec(owner(8,close),/R25_SCOPE_ACTIVE_PUBLICATION/);
 const withdraw="SELECT schoolnet_private.r25_withdraw("+[school,cid,lit(bid),lit(published.eventId),q(54),"'QA end of specimen'"].join(",")+")";
 if(mode==="advanced"){
  exec(owner(authz,withdraw),/R25_WITHDRAW_DENIED/);
  exec("UPDATE public.schoolnet_school_memberships SET revoked_at=clock_timestamp() WHERE school_id="+school+" AND user_id="+q(publisher));
  exec(owner(publisher,withdraw),/42501: R25_BINDING_MEMBERSHIP/);
 }else exec(owner(40,withdraw),/R25_WITHDRAW_DENIED/);
 const who=mode==="advanced"?8:publisher;
 assert.equal(JSON.parse(exec(owner(who,withdraw))).action,"withdrawn");
 assert.equal(JSON.parse(exec(owner(who,withdraw))).replayed,true);
 familyWithdrawn(familyAfter);
 reopen.withdrawn(bid);
 testPostApprovalResubmit({exec,owner,claims,q,lit,school,cid,registered,ready,revision,bid,published,mode});
 exec(owner(7,close),/R25_CONFIG_DENIED/);
 assert.equal(JSON.parse(exec(owner(8,close))).closed,true);
 assert.equal(JSON.parse(exec(owner(8,close))).replayed,true);
 reopen.closed();
 exec(owner(7,verify),/R25_PED_SCOPE_DENIED/);
 assert.equal(JSON.parse(exec(owner(8,cfg(1,mode==="advanced"?"simplified":"advanced")))).version,2);
 assert.equal(exec("SELECT string_agg(action,',' ORDER BY created_at) FROM "+e),"published,withdrawn");
 assert.equal(exec("SELECT count(*) FROM "+rr),"1");assert.equal(exec("SELECT count(*) FROM "+z),"1");
 assert.equal(exec("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_publication_events"),"0");
 if(revision===2){assert.equal(exec("SELECT source_projection::text FROM schoolnet_private.school_bulletin_v2_snapshots WHERE r25_scope_id="+lit(registered)+" AND document_revision=1"),historical);assert.equal(exec("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_snapshots WHERE r25_scope_id="+lit(registered)),"2");}
 assert.equal(exec("SELECT count(*) FROM "+b),"1");
 for(const t of [a,v,e,rr,z])exec("DELETE FROM "+t,/S4D3K_IMMUTABLE|R25_CONFIG_IMMUTABLE/);
 console.log("PASS R25 REAL SQL PUBLICATION: "+mode+", real approved pedagogical source, private PDF manifest and visa writers, exact roster, bounded request and receipt, stale note denied, publish/withdraw, audited close, mode change, family proof checks, no API access. Real rendered bytes; disconnected metadata fixture.");
}
