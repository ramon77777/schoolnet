// Integrated SQL family regression. Real publication chain; fixture-only
// Auth and Storage, no actual HTTP response or PDF rendering.
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {installRevisionFamilyAccess,installFamilyAPI,apiBefore,apiPublished,apiRevoked,apiWithdrawn} from "./family-api-disposable.mjs";
import {testFamilyAdmin} from "./admin-lifecycle-disposable.mjs";
export function familyBefore({exec,owner,asRole,claims,q,lit,session,school,cid,registered,bid,mode,content,wrong,sha,fp,revision=1}){
 const n="schoolnet_private.",g=n+"school_bulletin_r25_family_grants",z=n+"school_bulletin_r25_family_revocations";
 exec(readFileSync("tests/s4g6c3/family-download-fixtures.sql","utf8"));
 exec(readFileSync("supabase/proposals/r25c3a_family_access_CANDIDATE_ONLY.sql","utf8"));
 installRevisionFamilyAccess(exec);
 installFamilyAPI(exec);
 // Scoped planner settings must be present; no security or timeout settings
 // changed. The list must materialize the proof once per eligible record.
 assert.equal(exec("SELECT (ARRAY['join_collapse_limit=1','from_collapse_limit=1','jit=off']::text[] <@ proconfig) FROM pg_proc WHERE oid='schoolnet_private.r25_family_manifest(uuid,uuid)'::regprocedure;"),"t");
 assert.equal(exec("SELECT position('WITH manifests AS MATERIALIZED' in pg_get_functiondef('schoolnet_private.r25_family_list()'::regprocedure))>0;"),"t");
 for(const t of [g,z]){assert.equal(exec("SELECT relrowsecurity FROM pg_class WHERE oid='"+t+"'::regclass;"),"t");assert.equal(exec("SELECT count(*) FROM unnest(ARRAY['anon','authenticated','service_role']) r WHERE has_table_privilege(r,'"+t+"','SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') OR has_any_column_privilege(r,'"+t+"','SELECT,INSERT,UPDATE,REFERENCES');"),"0");}
 assert.equal(exec("SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace CROSS JOIN unnest(ARRAY['anon','authenticated','service_role']) r WHERE n.nspname='schoolnet_private' AND p.proname LIKE 'r25_family_%' AND has_function_privilege(r,p.oid,'EXECUTE');"),"0");
 const link=q(60),otherLink=q(61),parent=q(9),student=q(5),other=q(62),grant=(person,role,l="NULL",days=7)=>"SELECT schoolnet_private.r25_family_grant("+[school,lit(bid),person,lit(role),l,days,"'QA family pilot access'"].join(",")+")";
 exec("INSERT INTO auth.users(id,email_confirmed_at) VALUES("+other+",now()); INSERT INTO auth.sessions VALUES("+session(62)+","+other+",now()+interval '1 hour'); INSERT INTO public.profiles(id,role,full_name) VALUES("+other+",'parent','QA unrelated parent'); INSERT INTO public.parent_links VALUES("+link+","+parent+","+student+");");
 exec(owner(7,grant(parent,"parent",link)),/R25_CONFIG_DENIED/);
 exec(asRole(8,grant(parent,"parent",link)),/42501/);
 exec(owner(8,grant(parent,"parent",otherLink)),/R25_FAMILY_UNAVAILABLE/);
 exec(owner(8,grant(other,"parent",link)),/R25_FAMILY_UNAVAILABLE/);
 exec(owner(8,grant(parent,"student")),/R25_FAMILY_UNAVAILABLE/);
 exec(owner(8,grant(student,"student","NULL",8)),/R25_FAMILY_GRANT_INVALID/);
 testFamilyAdmin({exec,claims,q,lit,school,bid});
 const pg=exec(owner(8,grant(parent,"parent",link))),sg=exec(owner(8,grant(student,"student")));
 assert.match(pg,/^[a-f0-9-]{36}$/);assert.match(sg,/^[a-f0-9-]{36}$/);
 exec(owner(8,grant(parent,"parent",link)),/R25_FAMILY_GRANT_EXISTS/);
 const list="SELECT schoolnet_private.r25_family_list()";
 const get=n=>JSON.parse(exec(owner(n,list)));
 assert.deepEqual(get(5),[]);assert.deepEqual(get(9),[]);assert.deepEqual(get(62),[]);
 exec(owner(7,list),/R25_FAMILY_UNAVAILABLE/);exec(asRole(5,list),/42501/);
 const proof=pub=>"SELECT schoolnet_private.r25_family_download_proof("+cid+","+lit(pub)+")";
 exec(owner(5,proof("a1000000-0000-4000-8000-000000000099")),/R25_FAMILY_UNAVAILABLE/);
 const ctx={exec,owner,asRole,claims,q,lit,session,school,cid,registered,bid,mode,content,wrong,sha,fp,revision,pg,sg,link,parent,student,other,grant,get,proof,g,z};
 apiBefore(ctx);
 return ctx;
}
export function familyPublished(x,published){
 const {exec,owner,claims,q,lit,session,school,cid,content,wrong,sha,fp,pg,sg,link,parent,student,other,grant,get,proof,g,z}=x;
 const byteLength=Number(exec("SELECT octet_length("+content+")"));
 const query=proof(published.eventId);
 const pp=JSON.parse(exec(owner(9,query))),sp=JSON.parse(exec(owner(5,query)));
 assert.deepEqual(pp,sp);assert.equal(pp.revision,x.revision);assert.equal(pp.sha256,sha);assert.equal(pp.fingerprint,fp);assert.equal(pp.bytes,byteLength);assert.equal(pp.specimenOnly,true);
 assert.equal(Object.hasOwn(pp,"objectPath"),false);assert.equal(Object.hasOwn(pp,"studentName"),false);
 for(const n of [5,9]){const items=get(n);assert.equal(items.length,1);assert.equal(items[0].publicationId,published.eventId);assert.equal(items[0].revision,x.revision);assert.equal(items[0].bytes,byteLength);assert.ok(items[0].studentName);for(const k of ["sha256","sourceDigest","fingerprint","objectPath","schoolId"])assert.equal(Object.hasOwn(items[0],k),false);}
 for(const n of [6,7,8,40,41,62])exec(owner(n,query),/R25_FAMILY_UNAVAILABLE/);
 assert.deepEqual(get(62),[]);
 apiPublished(x,published,pp);
 const check=(before=pp,body=content)=>"SELECT schoolnet_private.r25_family_verify_bytes("+cid+","+lit(published.eventId)+","+lit(JSON.stringify(before))+"::jsonb,"+body+")";
 assert.deepEqual(JSON.parse(exec(owner(9,check()))),pp);
 exec(owner(9,check(pp,wrong)),/R25_FAMILY_UNAVAILABLE/);
 exec(owner(9,check({...pp,bytes:byteLength-1})),/R25_FAMILY_UNAVAILABLE/);
 exec(owner(9,check({...pp,revision:x.revision===1?2:1})),/R25_FAMILY_UNAVAILABLE/);
 exec("BEGIN; DELETE FROM public.parent_links WHERE id="+link+"; "+claims(9)+check()+"; ROLLBACK;",/R25_FAMILY_UNAVAILABLE/);
 exec("BEGIN; DELETE FROM public.parent_links WHERE id="+link+"; INSERT INTO public.parent_links VALUES("+q(63)+","+parent+","+student+"); "+claims(9)+query+"; ROLLBACK;",/R25_FAMILY_UNAVAILABLE/);
 exec("BEGIN; UPDATE public.schoolnet_schools SET status='suspended' WHERE id="+school+"; "+claims(5)+check()+"; ROLLBACK;",/R25_FAMILY_UNAVAILABLE/);
 exec("BEGIN; UPDATE public.schoolnet_school_student_class_assignments SET status='revoked',revoked_at=clock_timestamp() WHERE student_id="+student+"; "+claims(9)+query+"; ROLLBACK;",/R25_FAMILY_UNAVAILABLE/);
 exec("BEGIN; UPDATE auth.users SET banned_until=clock_timestamp()+interval '1 hour' WHERE id="+student+"; "+claims(9)+query+"; ROLLBACK;",/R25_FAMILY_UNAVAILABLE/);
 exec("BEGIN; DELETE FROM auth.sessions WHERE id="+session(9)+"; "+claims(9)+query+"; ROLLBACK;",/S4G6B25_SESSION_DENIED/);
 exec("BEGIN; UPDATE auth.users SET is_anonymous=true WHERE id="+parent+"; "+claims(9)+query+"; ROLLBACK;",/R25_FAMILY_UNAVAILABLE/);
 exec("BEGIN; UPDATE auth.users SET raw_app_meta_data='{\"schoolnet_no_email_student\":true}' WHERE id="+student+"; "+claims(9)+query+"; ROLLBACK;",/R25_FAMILY_UNAVAILABLE/);
 // The enabled no-email account is allowed, but suspended/disabled is not.
 exec("BEGIN; UPDATE auth.users SET raw_app_meta_data='{\"schoolnet_no_email_student\":true}' WHERE id="+student+"; INSERT INTO public.schoolnet_student_no_email_requests VALUES("+student+",'enabled',now()); "+claims(9)+query+"; ROLLBACK;");
 exec("BEGIN; UPDATE auth.users SET raw_app_meta_data='{\"schoolnet_no_email_student\":true}' WHERE id="+student+"; INSERT INTO public.schoolnet_student_no_email_requests VALUES("+student+",'revoked',now()); "+claims(9)+query+"; ROLLBACK;",/R25_FAMILY_UNAVAILABLE/);
 exec("BEGIN; UPDATE storage.objects SET version='tampered'; "+claims(5)+check()+"; ROLLBACK;",/R25_FAMILY_UNAVAILABLE/);
 exec("BEGIN; UPDATE storage.buckets SET public=true; "+claims(9)+query+"; ROLLBACK;",/R25_FAMILY_UNAVAILABLE/);
 const revoke="SELECT schoolnet_private.r25_family_revoke("+school+","+lit(pg)+",'QA family revocation')";
 exec(owner(9,revoke),/R25_FAMILY_UNAVAILABLE/);
 const revoked=JSON.parse(exec(owner(8,revoke)));assert.equal(revoked.revoked,true);assert.equal(revoked.replayed,false);
 assert.equal(JSON.parse(exec(owner(8,revoke))).replayed,true);
 exec(owner(9,check()),/R25_FAMILY_UNAVAILABLE/);assert.deepEqual(get(9),[]);
 exec(owner(8,grant(parent,"parent",link)),/R25_FAMILY_GRANT_EXISTS/);
 assert.equal(get(5).length,1);
 apiRevoked(x,published);
 // Keep the student's pre-I/O proof for the after-withdrawal negative test.
 return {...x,published,sp,check};
}
export function familyWithdrawn(x){
 const {exec,owner,get,proof,published,sp,check,g,z,pg,sg,mode}=x;
 for(const n of [5,9,62])assert.deepEqual(get(n),[]);
 exec(owner(5,proof(published.eventId)),/R25_FAMILY_UNAVAILABLE/);
 exec(owner(5,check(sp)),/R25_FAMILY_UNAVAILABLE/);
 apiWithdrawn(x);
 assert.equal(exec("SELECT count(*) FROM "+g),"2");assert.equal(exec("SELECT count(*) FROM "+z),"1");
 for(const t of [g,z])exec("DELETE FROM "+t,/R25_CONFIG_IMMUTABLE/);
 console.log("PASS R25 FAMILY ACCESS: "+mode+", pre-publication absence, parent/student exact rights, unrelated denial, link replacement, session/account/enrollment/no-email checks, private Storage, byte mismatch, revocation, stale proof after withdrawal, immutable grants, dormant ACLs.");
}
