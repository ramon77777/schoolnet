// Disposable CI only. Real PDF verifier + fingerprint; pedagogical adapter
// is synthetic only after proving the real fixed-scope guard denies new cases.
import assert from "node:assert/strict";
import {spawnSync} from "node:child_process";
import {readFileSync} from "node:fs";
assert.equal(process.env.CI,"true");const id=process.env.SCHOOLNET_R25_QA_CONTAINER;assert.match(id??"",/^[a-f0-9]{64}$/);
assert.equal(spawnSync("docker",["inspect","--format","{{.Config.Image}}|{{.HostConfig.NetworkMode}}",id],{encoding:"utf8"}).stdout.trim(),"postgres:17.6|none");
function exec(sql,denial){const x=spawnSync("docker",["exec","-i",id,"psql","-X","-qAt","-U","postgres","-d","postgres","-v","ON_ERROR_STOP=1","-v","VERBOSITY=verbose"],{input:sql,encoding:"utf8",timeout:45000,maxBuffer:2000000});if(denial){assert.notEqual(x.status,0,sql);assert.match(x.stderr,denial);return;}assert.equal(x.status,0,x.stderr);return x.stdout.trim().split("\n").at(-1);}
const read=p=>readFileSync(p,"utf8"),uid=(p,n)=>"'"+p+"0000000-0000-4000-8000-"+String(n).padStart(12,"0")+"'",school=n=>uid(1,n),person=n=>uid(2,n),session=n=>uid(3,n),dossier=n=>uid(6,n),key=n=>uid(7,n);
const lit=v=>v===null?"NULL":"'"+v+"'",claims=(n,s=n)=>"SELECT set_config('request.jwt.claims',jsonb_build_object('sub',"+person(n)+",'role','authenticated','session_id',"+session(s)+",'exp',extract(epoch from clock_timestamp()+interval '30 minutes')::bigint)::text,true);",owner=(n,q,s=n)=>"BEGIN; "+claims(n,s)+q+"; COMMIT;",worker=q=>"BEGIN; SELECT set_config('request.jwt.claims','{\"role\":\"service_role\"}',true); "+q+"; COMMIT;";
const cfg=(s,v,m)=>"SELECT schoolnet_private.r25_config_set("+school(s)+","+v+",'"+m+"','QA decision')";
const bind=(s,c,a,p)=>"SELECT schoolnet_private.r25_bind_case("+[school(s),dossier(c),11,1,person(a),person(p),"'QA roster'"].join(",")+")";
const window=(s,b)=>"SELECT schoolnet_private.r25_open_publication_window("+[school(s),lit(b),7,"'QA window'"].join(",")+")";
const bytes="convert_to('%PDF-'||repeat('x',995),'UTF8')",bad="convert_to('%PDF-'||repeat('y',995),'UTF8')";
const receipts="schoolnet_private.school_bulletin_publication_receipts",events="schoolnet_private.school_bulletin_publication_final_events",old="schoolnet_private.school_bulletin_v2_publication_events";
const baseline=exec("SELECT md5(string_agg(case_id::text||action,',' ORDER BY action)) FROM "+old);
exec(read("tests/r25/final-fixture.sql"));
function extract(path,signature){const s=read(path),i=s.indexOf("CREATE FUNCTION "+signature),j=s.indexOf("REVOKE ALL ON FUNCTION ",i),end=s.indexOf(";",j);assert.ok(i>=0&&j>i&&end>j);exec(s.slice(i,end+1));}
extract("supabase/proposals/s4g6c3a_specimen_publication_CANDIDATE_ONLY.sql","schoolnet_private.s4g6c_verify_pdf_bytes");
extract("supabase/migrations/20261207075505_schoolnet_v8_s4g6b25_professional_pdf.sql","schoolnet_private.s4g6b25_approved_source");
const sha=exec("SELECT encode(sha256("+bytes+"),'hex')");
exec("INSERT INTO schoolnet_private.school_bulletin_v2_pdf_artifacts SELECT gen_random_uuid(),c.school_id,c.id,c.snapshot_id,c.document_revision,'schoolnet-v2-pilot-private-pdf','qa-c2b/'||c.id::text,'"+sha+"',s.source_digest,1000,schoolnet_private.s4g6b_object_fingerprint('qa-c2b/'||c.id::text,1000),c.approver_id,c.row_version,'prepared' FROM schoolnet_private.school_bulletin_v2_cases c JOIN schoolnet_private.school_bulletin_v2_snapshots s ON s.id=c.snapshot_id WHERE c.id IN ("+dossier(7)+","+dossier(8)+"); INSERT INTO schoolnet_private.school_bulletin_v2_pilot_visas SELECT gen_random_uuid(),id,prepared_by,prepared_case_version,pdf_sha256 FROM schoolnet_private.school_bulletin_v2_pdf_artifacts WHERE case_id IN ("+dossier(7)+","+dossier(8)+");");
exec(read("supabase/proposals/r25c2b1_final_publication_CANDIDATE_ONLY.sql"));
const fns=["r25_pending_final_fence()","r25_config_binding_fence()","r25_final_request(uuid,uuid)","r25_issue_receipt(uuid,uuid,uuid,uuid,uuid,bigint,uuid,bytea)","r25_live_source_check(uuid,uuid)","r25_finalize(uuid,uuid,uuid,uuid,uuid,bytea)","r25_withdraw(uuid,uuid,uuid,uuid,uuid,text)"].map(f=>"schoolnet_private."+f);
assert.equal(exec("SELECT count(*) FROM unnest(ARRAY['anon','authenticated','service_role']) r CROSS JOIN unnest(ARRAY["+fns.map(f=>lit(f)).join(",")+"]) f WHERE has_function_privilege(r,to_regprocedure(f),'EXECUTE')"),"0");
assert.equal(exec("SELECT count(*) FROM pg_class WHERE oid IN ('"+events+"'::regclass,'"+receipts+"'::regclass) AND relrowsecurity"),"2");
assert.equal(exec("SELECT count(*) FROM unnest(ARRAY['anon','authenticated','service_role']) r CROSS JOIN unnest(ARRAY['"+events+"','"+receipts+"']) t WHERE has_table_privilege(r,t,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') OR has_any_column_privilege(r,t,'SELECT,INSERT,UPDATE,REFERENCES')"),"0");
const op=(s,c,b,a,prev,k,digest=null,why=null)=>"SELECT schoolnet_private.r25_pending_transition("+[school(s),dossier(c),lit(b),lit(a),lit(prev),key(k),lit(digest),lit(why)].join(",")+")";
const run=(n,...a)=>JSON.parse(exec(owner(n,op(...a))));
const issue=(s,b,p,k,content=bytes,who=2,sess=2,exp="extract(epoch from clock_timestamp()+interval '30 minutes')::bigint")=>"SELECT schoolnet_private.r25_issue_receipt("+[school(s),lit(b),lit(p),person(who),session(sess),exp,key(k),content].join(",")+")";
const finalize=(s,c,b,r,k,content=bytes)=>"SELECT schoolnet_private.r25_finalize("+[school(s),dossier(c),lit(b),lit(r),key(k),content].join(",")+")";
const withdraw=(s,c,b,e,k)=>"SELECT schoolnet_private.r25_withdraw("+[school(s),dossier(c),lit(b),lit(e),key(k),"'QA withdrawal'"].join(",")+")";
exec(owner(1,cfg(6,0,"simplified")));exec(owner(1,cfg(7,0,"advanced")));
const simple=exec(owner(1,bind(6,7,2,2))),adv=exec(owner(1,bind(7,8,9,10)));
exec(owner(1,window(6,simple)));exec(owner(1,window(7,adv)));
const a=run(2,6,7,simple,"authorize",null,21,sha),p=run(2,6,7,simple,"request",a.eventId,22,sha);
const aa=run(9,7,8,adv,"authorize",null,23,sha),pp=run(10,7,8,adv,"request",aa.eventId,24,sha);
exec(owner(2,issue(6,simple,p.eventId,25)),/R25_RECEIPT_DENIED/);
exec(worker(issue(6,simple,p.eventId,25,bytes,2,9)),/R25_RECEIPT_DENIED/);
exec(worker(issue(6,simple,p.eventId,25,bad)),/R25_FILE_MISMATCH/);
const receipt=exec(worker(issue(6,simple,p.eventId,25)));
exec(owner(2,finalize(6,7,simple,receipt,26)),/R25_RECEIPT_DENIED/);
exec(owner(2,finalize(6,7,simple,receipt,25,bad)),/R25_FILE_MISMATCH/);
// Real fixed-scope source guard must deny synthetic approver before stub.
exec(owner(2,finalize(6,7,simple,receipt,25)),/S4G6B_APPROVAL_REQUIRED/);
assert.equal(exec("SELECT count(*) FROM "+events),"0");
// Explicitly switch the disposable fixture to a synthetic live source. This
// proves the lifecycle kernel, NOT the production pedagogical recomputation.
exec(`CREATE OR REPLACE FUNCTION schoolnet_private.s4g6b25_approved_source(p_case uuid) RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT jsonb_build_object('caseId',c.id,'schoolId',c.school_id,'schoolYearId',c.school_year_id,'classId',c.class_id,'periodId',c.period_id,'studentId',c.student_id,'snapshotId',c.snapshot_id,'documentRevision',c.document_revision,'caseState',c.state,'sourceDigest',encode(sha256(convert_to(l.projection::text,'UTF8')),'hex'),'projection',l.projection) FROM schoolnet_private.school_bulletin_v2_cases c JOIN schoolnet_private.qa_r25_live_source l ON l.case_id=c.id WHERE c.id=p_case AND c.approver_id=auth.uid();
 $f$;`);
exec("BEGIN; UPDATE schoolnet_private.qa_r25_live_source SET projection='{\"tampered\":true}' WHERE case_id="+dossier(7)+"; "+claims(2)+finalize(6,7,simple,receipt,25)+"; ROLLBACK;",/R25_LIVE_SOURCE_CHANGED/);
const published=JSON.parse(exec(owner(2,finalize(6,7,simple,receipt,25))));assert.equal(published.action,"published");assert.equal(published.familyAccessEnabled,false);
exec(owner(2,finalize(6,7,simple,receipt,25)),/R25_RECEIPT_DENIED/);
exec(worker(issue(6,simple,p.eventId,26)),/R25_FINAL_TERMINAL/);
exec(owner(1,op(6,7,simple,"abandon",p.eventId,27,null,"QA forbidden")),/R25_FINAL_TERMINAL/);
exec(owner(1,cfg(6,1,"advanced")),/R25_CONFIG_BOUND_CIRCUIT/);
const w=JSON.parse(exec(owner(2,withdraw(6,7,simple,published.eventId,28))));assert.equal(w.action,"withdrawn");
assert.equal(JSON.parse(exec(owner(2,withdraw(6,7,simple,published.eventId,28)))).replayed,true);
assert.equal(JSON.parse(exec(owner(1,cfg(6,1,"advanced")))).version,2);
const rr=exec(worker(issue(7,adv,pp.eventId,29)));
exec(owner(10,finalize(7,8,adv,rr,29)),/R25_BINDING_ACTOR/);
const pub2=JSON.parse(exec(owner(2,finalize(7,8,adv,rr,29))));
exec(owner(9,withdraw(7,8,adv,pub2.eventId,30)),/R25_WITHDRAW_DENIED/);
exec("UPDATE public.schoolnet_school_memberships SET revoked_at=clock_timestamp() WHERE school_id="+school(7)+" AND user_id="+person(10)+"; UPDATE public.schoolnet_schools SET status='inactive' WHERE id="+school(7)+";");
exec(owner(10,withdraw(7,8,adv,pub2.eventId,30)),/R25_WITHDRAW_DENIED/);
assert.equal(JSON.parse(exec(owner(1,withdraw(7,8,adv,pub2.eventId,30)))).action,"withdrawn");
for(const t of [events,receipts])exec("DELETE FROM "+t,/R25_CONFIG_IMMUTABLE/);
// FK RESTRICT fires before the BEFORE TRUNCATE trigger on receipts alone.
exec("TRUNCATE "+receipts,/0A000: cannot truncate a table referenced in a foreign key constraint/);
exec("TRUNCATE "+events,/R25_CONFIG_IMMUTABLE/);
// Even truncating the complete referencing set must be rejected by the trigger.
exec("TRUNCATE "+events+","+receipts,/R25_CONFIG_IMMUTABLE/);
assert.equal(exec("SELECT count(*) FROM "+events),"4");
assert.equal(exec("SELECT count(*) FROM "+receipts),"2");
assert.equal(exec("SELECT md5(string_agg(case_id::text||action,',' ORDER BY action)) FROM "+old),baseline);
console.log("PASS C.2-B.1: real PDF byte verifier, worker/session-bound receipt, real fixed-scope denial, synthetic live source mismatch, consume once, both modes, emergency withdrawal, immutable history, no API grants");
