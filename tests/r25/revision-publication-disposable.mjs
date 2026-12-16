// R2 core publication: actual approved snapshot and actual rendered bytes.
// SQL jobs use isolated Storage metadata, real runtime jobs prepare/visa via
// Auth/PostgREST/Storage/Edge. Publication here remains an internal SQL test.
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {installFamilyAPI} from "./family-api-disposable.mjs";
export function testRevisedPublication({exec,owner,asRole,claims,q,lit,session,school,cid,registered,mode,sha,content,wrong,path,fp,ready,configurationId}){
 assert.equal(process.env.CI,"true");
 const n="schoolnet_private.",b=n+"school_bulletin_publication_bindings",p=n+"school_bulletin_publication_pending_events",e=n+"school_bulletin_publication_final_events",w=n+"school_bulletin_publication_windows",r=n+"school_bulletin_publication_receipts",g=n+"school_bulletin_r25_family_grants",a=n+"school_bulletin_v2_pdf_artifacts",v=n+"school_bulletin_v2_pilot_visas",x=n+"school_bulletin_v2_snapshots",c=n+"school_bulletin_v2_cases";
 const read=file=>readFileSync(file,"utf8"),proposal=name=>exec(read("supabase/proposals/"+name+"_CANDIDATE_ONLY.sql"));
 let fixture=read("tests/s4g6c3/family-download-fixtures.sql");
 if(exec("SELECT count(*) FROM information_schema.columns WHERE table_schema='auth' AND table_name='users' AND column_name='raw_app_meta_data'")==="1")fixture=fixture.replace("ALTER TABLE auth.users ADD COLUMN raw_app_meta_data jsonb NOT NULL DEFAULT '{}'::jsonb;\n","");
 exec(fixture);
 proposal("r25c3a_family_access");installFamilyAPI(exec);
 proposal("r25d2a_operator_command");proposal("r25f2c2c3a_revision_publication_controls");
 const previous=exec("SELECT source_projection::text FROM "+x+" WHERE r25_scope_id="+lit(registered)+" AND document_revision=1");
 const digest1=exec("SELECT source_digest FROM "+x+" WHERE r25_scope_id="+lit(registered)+" AND document_revision=1");
 assert.notEqual(digest1,ready.digest);
 const evidence=JSON.parse(exec("SELECT jsonb_build_object('artifactId',a.id,'visaId',v.id,'sha256',a.pdf_sha256,'sourceDigest',a.source_digest,'bytes',a.bytes,'fingerprint',a.object_fingerprint,'snapshotId',a.snapshot_id) FROM "+a+" a JOIN "+v+" v ON v.artifact_id=a.id WHERE a.case_id="+cid+" AND a.document_revision=2 AND a.prepared_case_version=6 AND v.case_version=6"));
 assert.equal(evidence.sha256,sha);assert.equal(evidence.sourceDigest,ready.digest);assert.equal(evidence.fingerprint,fp);
 assert.equal(exec("SELECT count(*) FROM "+a+" WHERE case_id="+cid),"1");
 const au=mode==="simplified"?7:40,pu=mode==="simplified"?7:41;
 const bind=(version=6,authorizer=au,publisher=pu,config=1)=>"SELECT "+n+"r25_bind_case("+[school,cid,version,config,q(authorizer),q(publisher),lit("QA révision R2")].join(",")+")";
 const scope="SELECT "+n+"r25_revision_publication_scope("+cid+","+lit(configurationId)+")";
 exec(owner(8,scope));exec(owner(8,"SELECT "+n+"r25_scope_for_case("+cid+","+lit(configurationId)+")"),/R25_REVISED_PUBLICATION_DISABLED/);
 exec(asRole(8,bind()),/42501/);
 exec(owner(7,bind()),/R25_CONFIG_DENIED/);
 exec(owner(8,bind(3)),/R25_BINDING_CASE/);
 exec(owner(8,bind(6,au,pu,2)),/R25_BINDING_CONFIG/);
 exec(owner(8,mode==="simplified"?bind(6,40,41):bind(6,7,7)),/R25_BINDING_SEPARATION/);
 exec("BEGIN; UPDATE storage.objects SET version='00000000-0000-4000-8000-000000000078' WHERE name="+lit(path)+"; "+claims(8)+bind()+"; ROLLBACK;",/R25_REV_PUBLICATION_EVIDENCE/);
 assert.equal(exec("SELECT count(*) FROM "+b),"0");
 const bid=exec(owner(8,bind()));assert.match(bid,/^[a-f0-9-]{36}$/);
 const bound=JSON.parse(exec("SELECT jsonb_build_object('revision',document_revision,'version',case_version,'snapshot',snapshot_id) FROM "+b+" WHERE id="+lit(bid)));
 assert.deepEqual(bound,{revision:2,version:6,snapshot:evidence.snapshotId});
 // Physical guard also refuses relabelling R2 as R1, even on an owner insert.
 const columns="school_id,case_id,configuration_id,document_revision,case_version,snapshot_id,requester_id,approver_id,authorizer_id,publisher_id,approver_membership_id,approver_assigned_at,authorizer_membership_id,authorizer_assigned_at,publisher_membership_id,publisher_assigned_at,created_by,decision_reference";
 const forged=columns.replace("document_revision,case_version,snapshot_id","1,3,(SELECT id FROM "+x+" WHERE r25_scope_id="+lit(registered)+" AND document_revision=1)");
 exec(owner(8,"INSERT INTO "+b+"("+columns+") SELECT "+forged+" FROM "+b+" WHERE id="+lit(bid)),/R25_BINDING_REVISION_MISMATCH/);
 assert.equal(exec("SELECT count(*) FROM "+b),"1");
 exec(owner(8,bind()),/R25_BINDING_EXISTS/);
 const window=days=>"SELECT "+n+"r25_open_publication_window("+[school,lit(bid),days,lit("QA fenêtre R2")].join(",")+")";
 exec(owner(8,window(8)),/R25_WINDOW_INVALID/);
 exec(owner(8,window(7)));
 assert.equal(exec("SELECT (w.valid_until<=s.valid_until) FROM "+w+" w JOIN "+b+" b ON b.id=w.binding_id JOIN "+n+"school_bulletin_r25_pedagogical_scopes s ON s.id="+lit(registered)+" AND s.configuration_id=b.configuration_id WHERE b.id="+lit(bid)),"t");
 exec(owner(8,window(7)),/R25_WINDOW_CLOSED_OR_EXISTS/);
 const grant="SELECT "+n+"r25_family_grant("+[school,lit(bid),q(5),"'student'","NULL",7,lit("QA accès encore bloqué")].join(",")+")";
 exec(owner(8,grant),/R25_REVISED_PUBLICATION_DISABLED/);
 const list="SELECT "+n+"r25_family_list()";
 for(const who of [5,9])assert.deepEqual(JSON.parse(exec(owner(who,list))),[]);
 const ctl="SELECT "+n+"r25_operator_controls("+[school,cid,lit(bid)].join(",")+")";
 exec(owner(7,ctl),/R25_OPERATOR_DENIED/);
 const trans=(action,prev,k,digest=sha,reason=null)=>"SELECT "+n+"r25_pending_transition("+[school,cid,lit(bid),lit(action),prev?lit(prev):"NULL",q(k),digest?lit(digest):"NULL",reason?lit(reason):"NULL"].join(",")+")";
 const simple=(body=content,key=70)=>"SELECT "+n+"r25_publish_simplified("+[school,cid,lit(bid),"NULL",lit(sha),q(key),body].join(",")+")";
 const count=()=>exec("SELECT count(*) FROM "+e);
 exec(owner(6,trans("authorize",null,50)),/R25_CONFIG_DENIED|R25_BINDING_ACTOR/);
 exec(owner(au,trans("authorize",null,50,digest1)),/R25_EVIDENCE_DENIED/);
 exec(owner(au,trans("request",null,51)),/R25_TRANSITION_ORDER|R25_BINDING_ACTOR/);
 let published;
 if(mode==="simplified"){
  exec(owner(7,simple(wrong)),/R25_FILE_MISMATCH/);
  exec("BEGIN; UPDATE public.assessment_submissions SET score=15; "+claims(7)+simple()+"; ROLLBACK;",/S4G6B_OBSOLETE_SOURCE/);
  assert.equal(count(),"0");assert.equal(exec("SELECT count(*) FROM "+p),"0");
  published=JSON.parse(exec(owner(7,simple())));assert.equal(published.action,"published");
  assert.equal(JSON.parse(exec(owner(7,simple()))).replayed,true);
  exec(owner(7,simple(content,71)),/R25_SIMPLE_REPLAY_CONFLICT/);
 }else{
  exec(owner(7,simple()),/R25_SIMPLE_MODE_DENIED/);
  const auth=JSON.parse(exec(owner(au,trans("authorize",null,50))));
  exec(owner(au,trans("request",auth.eventId,51)),/R25_BINDING_ACTOR/);
  const request=JSON.parse(exec(owner(pu,trans("request",auth.eventId,51))));
  const issue=(body=content,sess=7)=>"SELECT "+n+"r25_issue_receipt("+[school,lit(bid),lit(request.eventId),q(7),session(sess),"extract(epoch from clock_timestamp()+interval '30 minutes')::bigint",q(52),body].join(",")+")";
  const worker=sql=>"BEGIN; SELECT set_config('request.jwt.claims','{\"role\":\"service_role\"}',true); "+sql+"; COMMIT;";
  exec(owner(7,issue()),/R25_RECEIPT_DENIED/);exec(worker(issue(wrong)),/R25_FILE_MISMATCH/);exec(worker(issue(content,40)),/R25_RECEIPT_DENIED/);
  const receipt=exec(worker(issue()));
  const finalize=body=>"SELECT "+n+"r25_finalize("+[school,cid,lit(bid),lit(receipt),q(52),body].join(",")+")";
  exec(owner(40,finalize(content)),/R25_BINDING_ACTOR/);
  exec(owner(7,finalize(wrong)),/R25_FILE_MISMATCH/);
  exec("BEGIN; UPDATE public.assessment_submissions SET score=15; "+claims(7)+finalize(content)+"; ROLLBACK;",/S4G6B_OBSOLETE_SOURCE/);
  assert.equal(count(),"0");
  published=JSON.parse(exec(owner(7,finalize(content))));assert.equal(published.familyAccessEnabled,false);
 }
 assert.equal(published.action,"published");assert.equal(count(),"1");
 const actual=JSON.parse(exec("SELECT jsonb_build_object('artifactId',p.artifact_id,'visaId',p.visa_id,'sha256',p.pdf_sha256,'sourceDigest',p.source_digest,'bytes',p.bytes,'fingerprint',p.object_fingerprint,'snapshotId',b.snapshot_id) FROM "+e+" e JOIN "+p+" p ON p.id=e.request_id AND p.binding_id=e.binding_id JOIN "+b+" b ON b.id=e.binding_id WHERE e.id="+lit(published.eventId)));
 assert.deepEqual(actual,evidence);
 assert.equal(exec("SELECT count(*) FROM "+r),"1");
 assert.equal(exec("SELECT count(*) FROM "+p+" WHERE binding_id="+lit(bid)),"2");
 for(const who of [5,9]){assert.deepEqual(JSON.parse(exec(owner(who,list))),[]);exec(owner(who,"SELECT "+n+"r25_family_download_proof("+cid+","+lit(published.eventId)+")"),/R25_FAMILY_UNAVAILABLE/);}
 exec(owner(8,grant),/R25_REVISED_PUBLICATION_DISABLED/);
 assert.equal(exec("SELECT count(*) FROM "+g),"0");
 // No alternate family grant can accidentally make an R2 manifest visible.
 // This synthetic owner-only grant is rolled back, tests the explicit read fence.
 exec("BEGIN; INSERT INTO "+g+"(binding_id,recipient_id,recipient_role,actor_id,reason,valid_from,valid_until) VALUES("+lit(bid)+","+q(5)+",'student',"+q(8)+",'QA fence probe',clock_timestamp(),clock_timestamp()+interval '1 minute'); "+claims(5)+"SELECT "+n+"r25_family_download_proof("+cid+","+lit(published.eventId)+"); ROLLBACK;",/R25_FAMILY_UNAVAILABLE/);
 assert.equal(exec("SELECT count(*) FROM "+g),"0");
 const close="SELECT "+n+"r25_close_ped_scope("+school+","+lit(registered)+",'QA clôture R2')";
 exec(owner(8,close),/R25_SCOPE_ACTIVE_PUBLICATION/);
 const withdraw="SELECT "+n+"r25_withdraw("+[school,cid,lit(bid),lit(published.eventId),q(54),lit("QA retrait R2")].join(",")+")";
 exec(owner(mode==="advanced"?40:41,withdraw),/R25_WITHDRAW_DENIED/);
 assert.equal(JSON.parse(exec(owner(pu,withdraw))).action,"withdrawn");
 assert.equal(JSON.parse(exec(owner(pu,withdraw))).replayed,true);
 assert.equal(JSON.parse(exec(owner(8,close))).closed,true);
 assert.equal(exec("SELECT source_projection::text FROM "+x+" WHERE r25_scope_id="+lit(registered)+" AND document_revision=1"),previous);
 assert.equal(exec("SELECT count(*) FROM "+x+" WHERE r25_scope_id="+lit(registered)),"2");
 assert.equal(exec("SELECT row_version||':'||document_revision||':'||state FROM "+c+" WHERE id="+cid),"6:2:approved");
 assert.equal(exec("SELECT string_agg(action,',' ORDER BY created_at) FROM "+e),"published,withdrawn");
 for(const table of [a,v,b,p,e,r])exec("DELETE FROM "+table,/R25_CONFIG_IMMUTABLE|S4D3K_IMMUTABLE/);
 assert.equal(exec("SELECT count(*) FROM unnest(ARRAY['anon','authenticated','service_role']) r CROSS JOIN pg_proc f JOIN pg_namespace s ON s.oid=f.pronamespace WHERE s.nspname='schoolnet_private' AND f.proname LIKE 'r25_%' AND has_function_privilege(r,f.oid,'EXECUTE')"),"0");
 console.log("PASS R25 R2 PUBLICATION KERNEL: "+mode+", actual revised evidence, original nominated sessions, atomic or separated decisions, exact bytes and source, withdrawal/closure, R1 unchanged; family and operator transports remain closed");
}
