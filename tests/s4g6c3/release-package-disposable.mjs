// CI-only: exact candidate + original pilot DDL and guard functions in fresh PostgreSQL.
// Auth sessions and school/Storage evidence are synthetic. No network or hosted credentials.
import assert from "node:assert/strict";
import {spawnSync} from "node:child_process";
import {readFileSync} from "node:fs";
import {buildPackage} from "../../scripts/schoolnet-v8-s4g6c-release-package.mjs";
import {buildRoster} from "../../scripts/schoolnet-v8-r2-actor-roster.mjs";
assert.equal(process.env.CI,"true");
const id=process.env.SCHOOLNET_LOCK_QA_CONTAINER;
assert.match(id??"",/^[a-f0-9]{64}$/);
const inspect=spawnSync("docker",["inspect","--format","{{.Config.Image}}",id],{encoding:"utf8",timeout:10000});
assert.equal(inspect.status,0);assert.equal(inspect.stdout.trim(),"postgres:17.6");
function exec(db,sql){
 const r=spawnSync("docker",["exec","-i",id,"psql","-X","-qAt","-U","postgres","-d",db,"-v","ON_ERROR_STOP=1","-v","VERBOSITY=verbose"],{input:sql,encoding:"utf8",timeout:60000,maxBuffer:8_000_000});
 assert.equal(r.status,0,r.stderr);return r.stdout;
}
const read=p=>readFileSync(p,"utf8");
const migration=p=>read("supabase/migrations/"+p);
const old=migration("20261201155247_schoolnet_v8_s4g6a_hosted_pedagogical_pilot.sql");
const pdf=migration("20261202081748_schoolnet_v8_s4g6b_hosted_private_pdf.sql");
const prof=migration("20261207075505_schoolnet_v8_s4g6b25_professional_pdf.sql");
const drafts=migration("20261201130823_schoolnet_v8_s4g4a_pedagogical_bulletin_drafts.sql");
const principal=migration("20261201121434_schoolnet_v8_s4g1_class_principal_mandate.sql");
function slice(s,a,b){const i=s.indexOf(a),j=s.indexOf(b,i+a.length);assert.ok(i>=0&&j>i,a);return s.slice(i,j);}
function fn(s,n){
 const i=s.indexOf("CREATE FUNCTION schoolnet_private."+n+"(");assert.ok(i>=0,n);
 const tail=s.slice(i),m=/\bAS\s+(\$[a-zA-Z_0-9]*\$)/i.exec(tail);assert.ok(m,n);
 const j=tail.indexOf(m[1]+";",m.index+m[0].length);assert.ok(j>0,n);return tail.slice(0,j+m[1].length+1)+"\n";
}
const locks=fn(prof,"s4g6b25_lock_sources");
const tables=locks.match(/LOCK TABLE ([\s\S]*?) IN SHARE MODE NOWAIT;/)[1].split(",").map(s=>s.trim());
assert.equal(tables.length,29);
assert.ok(tables.every(t=>/^(public|schoolnet_private)\.[a-z][a-z0-9_]*$/.test(t)));
const db="schoolnet_c_release_package_qa";
exec("postgres","CREATE DATABASE "+db+";");
exec(db,read("tests/s4g6c2/authorization-fixtures.sql"));
exec(db,slice(principal,"CREATE TABLE schoolnet_private.school_class_principal_mandates","-- Snapshot the membership")
 +slice(old,"CREATE TABLE schoolnet_private.school_bulletin_v2_policy_versions","CREATE FUNCTION schoolnet_private.s4g6a_scope")
 +slice(pdf,"CREATE TABLE schoolnet_private.school_bulletin_v2_pdf_artifacts","CREATE FUNCTION schoolnet_private.s4g6b_approved_source")
 +fn(drafts,"s4g4_student_current")+fn(principal,"s4g1_principal_effective")+fn(old,"s4g4b_has_grant")+fn(prof,"s4g6b25_session")+fn(pdf,"s4g6b_object_fingerprint")
 +tables.map(t=>"CREATE TABLE IF NOT EXISTS "+t+"(id uuid);").join("\n")+"\n"+locks);
const admin=read("supabase/proposals/s4c3c3_school_admin_official_general_averages_rpc.sql");
exec(db,read("tests/s4g6c2/final-check-fixtures.sql")
 +fn(principal,"s4g1_is_class_principal")+fn(admin,"c3c3_require_school_admin")
 +fn(drafts,"s4g4_read_scope")+fn(old,"s4g6a_scope")+fn(old,"s4g4b_current_snapshot")
 +fn(prof,"s4g6b25_approved_source"));

exec(db,read("tests/s4g6c3/family-download-fixtures.sql"));
exec(db,"CREATE SCHEMA schoolnet_pdf_worker_private; REVOKE ALL ON SCHEMA schoolnet_pdf_worker_private FROM PUBLIC,anon,authenticated; GRANT USAGE ON SCHEMA schoolnet_pdf_worker_private TO service_role;");
const pack=buildPackage();
assert.throws(()=>buildPackage(p=>read(p)+"\n-- changed"),/Unreviewed SQL/);
const installed=()=>Number(exec(db,"SELECT count(*) FROM pg_class WHERE oid IN ("+pack.tables.map(t=>"to_regclass('"+t+"')").join(",")+");").trim());
function denied(sql,expected) {
 const r=spawnSync("docker",["exec","-i",id,"psql","-X","-qAt","-U","postgres","-d",db,"-v","ON_ERROR_STOP=1","-v","VERBOSITY=verbose"],{input:sql,encoding:"utf8",timeout:60000,maxBuffer:8_000_000});
 assert.notEqual(r.status,0,"unexpected success");assert.match(r.stderr,expected);
}
assert.equal(installed(),0);
// Fixture extraction omits source migration ACLs. First prove the package
// refuses that exact mismatch, then mirror the inspected hosted ACLs.
denied(pack.install,/S4G6C_HELPER_MISMATCH/);
assert.equal(installed(),0);
exec(db,"REVOKE ALL ON FUNCTION schoolnet_private.s4d3k_immutable(),schoolnet_private.s4g1_principal_effective(uuid),schoolnet_private.s4g4_student_current(uuid,uuid,uuid,uuid),schoolnet_private.s4g4b_has_grant(uuid,uuid,text),schoolnet_private.s4g6a_scope(uuid,uuid,uuid,uuid),schoolnet_private.s4g6b_object_fingerprint(text,integer),schoolnet_private.s4g6b25_approved_source(uuid),schoolnet_private.s4g6b25_lock_sources(),schoolnet_private.s4g6b25_session(boolean) FROM PUBLIC,anon,authenticated,service_role;");
denied(pack.install.replace(/\nCOMMIT;\s*$/,"\nDO $failure$ BEGIN RAISE EXCEPTION 'QA_ATOMIC_ABORT'; END $failure$;\nCOMMIT;"),/QA_ATOMIC_ABORT/);
assert.equal(installed(),0);
// Exact preinstall and physical removal drill before any actor receives rights.
exec(db,pack.verifyPreinstall);
const baseline=()=>exec(db,[
 "SELECT n.nspname,p.proname,pg_get_function_identity_arguments(p.oid),md5(pg_get_functiondef(p.oid)),coalesce(p.proacl::text,'') FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname IN ('public','schoolnet_private','schoolnet_pdf_worker_private') ORDER BY 1,2,3",
 "SELECT n.nspname,c.relname,c.relkind,c.relrowsecurity,coalesce(c.relacl::text,'') FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname IN ('public','schoolnet_private','schoolnet_pdf_worker_private') ORDER BY 1,2",
 "SELECT n.nspname,c.relname,k.conname,pg_get_constraintdef(k.oid) FROM pg_constraint k JOIN pg_class c ON c.oid=k.conrelid JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname IN ('public','schoolnet_private','schoolnet_pdf_worker_private') ORDER BY 1,2,3",
 "SELECT 'old_case',count(*),md5(coalesce(string_agg(to_jsonb(x)::text,'|' ORDER BY to_jsonb(x)::text),'')) FROM schoolnet_private.school_bulletin_v2_cases x",
 "SELECT 'old_pdf',count(*),md5(coalesce(string_agg(to_jsonb(x)::text,'|' ORDER BY to_jsonb(x)::text),'')) FROM schoolnet_private.school_bulletin_v2_pdf_artifacts x",
 "SELECT 'old_visa',count(*),md5(coalesce(string_agg(to_jsonb(x)::text,'|' ORDER BY to_jsonb(x)::text),'')) FROM schoolnet_private.school_bulletin_v2_pilot_visas x"
].join(";\n")+";\n");
const originalCatalog=baseline();
exec(db,pack.install);assert.equal(installed(),7);
exec(db,pack.verifyDormant);
denied(pack.verifyPreinstall,/S4G6C_RELATION_COLLISION/);
// An external view is a deliberate dependency: RESTRICT must refuse removal.
exec(db,"CREATE VIEW public.qa_r2_dependency AS SELECT count(*) FROM "+pack.tables[0]+";");
denied(pack.uninstallEmpty,/2BP01/);
assert.equal(installed(),7);exec(db,pack.verifyDormant);
exec(db,"DROP VIEW public.qa_r2_dependency;");
exec(db,pack.uninstallEmpty);assert.equal(installed(),0);
exec(db,pack.verifyPreinstall);assert.equal(baseline(),originalCatalog);
console.log("PASS: R2_EMPTY_UNINSTALL_RESTRICT_AND_BASELINE");
exec(db,pack.install);assert.equal(installed(),7);
exec(db,pack.verifyDormant);
denied("SET ROLE authenticated; SELECT public.schoolnet_bulletin_v2_pilot_my_published_bulletins();",/42501/);
denied(pack.install,/S4G6C_RELATION_COLLISION/);
assert.equal(installed(),7);
// New roster drill only, before original lifecycle. All fixture changes rollback.
const aa="00000000-0000-4000-8000-000000000101", pp="00000000-0000-4000-8000-000000000102", pr="00000000-0000-4000-8000-000000000103";
const cfg={authorizer:aa,publisher:pp,parent:pr,decisionReference:"QA fixture decision",days:7};
assert.throws(()=>buildRoster({...cfg,publisher:aa}),/Distinct/);
assert.throws(()=>buildRoster({...cfg,days:8}),/seven days/);
assert.throws(()=>buildRoster({...cfg,parent:"bad"}),/UUID/);
assert.throws(()=>buildRoster({...cfg,decisionReference:"QA $roster$"}),/reference/);
let seed=read("tests/s4g6c2/authorization-qa.sql");
const cut=seed.indexOf(" INSERT INTO schoolnet_private.school_bulletin_v2_publication_mandates(");
assert.ok(cut>0);
seed=seed.slice(0,cut).replace("authorizer uuid:=gen_random_uuid();publisher uuid:=gen_random_uuid();","authorizer uuid:='"+aa+"';publisher uuid:='"+pp+"';");
assert.ok(seed.includes("authorizer uuid:='"+aa+"'"));
seed+="\n INSERT INTO schoolnet_private.school_bulletin_v2_pilot_visas(id,artifact_id,actor_id,case_version,pdf_sha256) VALUES(visa,art,approver,11,sha);\n INSERT INTO public.profiles VALUES('"+pr+"','parent');\n INSERT INTO auth.users(id) VALUES('"+pr+"'),(stu);\n INSERT INTO public.parent_links VALUES(gen_random_uuid(),'"+pr+"',stu);\n END $qa$;\n";
const inner=x=>x.replace(/^BEGIN;\n/,"").replace(/COMMIT;\n$/,"");
const roster=inner(buildRoster(cfg)), wrongParent=inner(buildRoster({...cfg,parent:"00000000-0000-4000-8000-000000000104"}));
const begin="BEGIN;\nALTER TABLE auth.users ADD COLUMN email_confirmed_at timestamptz, ADD COLUMN is_anonymous boolean DEFAULT false;\n"+seed+"\nUPDATE auth.users SET email_confirmed_at=clock_timestamp();\n";
denied(begin+wrongParent+"\nROLLBACK;",/P0002/);
denied(begin+"UPDATE auth.users SET banned_until=clock_timestamp()+interval '1 day' WHERE id='"+aa+"';\n"+roster+"\nROLLBACK;",/R2_ROSTER_ADMIN_ACCOUNT/);
denied(begin+"INSERT INTO public.schoolnet_school_memberships VALUES(gen_random_uuid(),gen_random_uuid(),'"+aa+"','school_admin','active',clock_timestamp(),NULL);\n"+roster+"\nROLLBACK;",/R2_ROSTER_CROSS_SCHOOL/);
denied(begin+"DELETE FROM schoolnet_private.school_bulletin_v2_pilot_visas WHERE case_version=11;\n"+roster+"\nROLLBACK;",/R2_ROSTER_PDF_VISA/);
const out=exec(db,begin+roster+"\nSELECT count(*)||':'||(SELECT count(*) FROM schoolnet_private.school_bulletin_v2_family_test_access) FROM schoolnet_private.school_bulletin_v2_publication_mandates;\nROLLBACK;");
assert.match(out,/3:2/);assert.equal(exec(db,"SELECT count(*) FROM schoolnet_private.school_bulletin_v2_publication_mandates;").trim(),"0");
denied(begin+roster+roster+"\nROLLBACK;",/R2_ROSTER_NOT_EMPTY/);
exec(db,pack.verifyDormant);
console.log("PASS: R2_ROSTER_3_MANDATES_2_FAMILY_DORMANT_AND_DENIALS");
exec(db,pack.activate);exec(db,pack.verifyActive);
denied(pack.uninstallEmpty,/S4G6C_FUNCTION_ACL/);
exec(db,pack.verifyActive);
denied(pack.activate,/S4G6C_FUNCTION_ACL/);
console.log("PASS: source pin, atomic failure, installation dormant, role denial, collision and explicit activation.");
// Deliberate synthetic binary sample, exactly 1000 bytes; not a valid rendered
// bulletin. Replace only the fictitious R3 digest so SHA is derived from bytes.
const baseQA=read("tests/s4g6c2/authorization-qa.sql").replace("sha text:=repeat('a',64);","sha text:=encode(sha256(convert_to('%PDF-1.4'||repeat('X',987)||'%%EOF','UTF8')),'hex');").replace(" INSERT INTO storage.objects VALUES", " path:=sc::text||'/'||yr::text||'/'||cl::text||'/'||pe::text||'/'||case_id_value::text||'/revision-3-'||digest||'-'||sha||'.pdf';\n INSERT INTO storage.objects VALUES");
const anchor=" -- Correction/changed Storage invalidates the old authorization replay but does not block cancellation.";
const endAnchor=" SELECT md5(string_agg(to_jsonb(x)::text,'|' ORDER BY x.id)) INTO after_proofs";
assert.equal(baseQA.split(anchor).length,2);assert.equal(baseQA.split(endAnchor).length,2);
// Reuse the unchanged C2A scenario and exercise C2B before and after its cancellation.
const endC2B="  -- Restore original C2A actor for its independent cancellation checks.";
const c2b=read("tests/s4g6c2/final-check-qa.sql");
assert.equal(c2b.split(endC2B).length,2);
const familyQA=read("tests/s4g6c3/family-download-qa.sql")
 .replace("THEN RAISE EXCEPTION 'C3B_MANIFEST';END IF;", "THEN RAISE EXCEPTION 'C3B_MANIFEST';END IF;\n"+read("tests/s4g6c3/family-list-qa.sql"))
 .replace("PERFORM pg_temp.qa_session(parent2,parent2_session,exp);PERFORM pg_temp.qa_expect(cmd,'42501');","PERFORM pg_temp.qa_session(parent2,parent2_session,exp);PERFORM pg_temp.qa_expect(cmd,'42501');\n IF public.schoolnet_bulletin_v2_pilot_my_published_bulletins() IS DISTINCT FROM '[]'::jsonb THEN RAISE EXCEPTION 'C3C_OTHER_PARENT_LIST';END IF;")
 .replace("THEN RAISE EXCEPTION 'C3B_STUDENT';END IF;","THEN RAISE EXCEPTION 'C3B_STUDENT';END IF;\n IF jsonb_array_length(public.schoolnet_bulletin_v2_pilot_my_published_bulletins())<>1 THEN RAISE EXCEPTION 'C3C_STUDENT_LIST';END IF;")
 .replace("DELETE FROM public.parent_links WHERE id=link;PERFORM pg_temp.qa_expect(cmd,'42501');","DELETE FROM public.parent_links WHERE id=link;PERFORM pg_temp.qa_expect(cmd,'42501');\n IF public.schoolnet_bulletin_v2_pilot_my_published_bulletins() IS DISTINCT FROM '[]'::jsonb THEN RAISE EXCEPTION 'C3C_REMOVED_LINK_LIST';END IF;")
 .replaceAll("schoolnet_private.s4g6c_withdraw_specimen(","public.schoolnet_bulletin_v2_pilot_publication_withdraw(");
const combined=baseQA.replace(anchor,()=>c2b.replace(endC2B,()=>read("tests/s4g6c3/publication-api-qa.sql")+"\n"+read("tests/s4g6c3/publication-qa.sql")+"\n"+familyQA+"\n"+endC2B)+"\n"+anchor)
 .replace(endAnchor,()=>read("tests/s4g6c2/final-check-after-cancel-qa.sql")+"\n"+read("tests/s4g6c3/withdrawal-qa.sql")+"\n"+read("tests/s4g6c3/family-download-after-withdrawal-qa.sql").replaceAll("PERFORM pg_temp.qa_expect(cmd,'42501');","PERFORM pg_temp.qa_expect(cmd,'42501'); IF public.schoolnet_bulletin_v2_pilot_my_published_bulletins() IS DISTINCT FROM '[]'::jsonb THEN RAISE EXCEPTION 'C3C_WITHDRAWN_LIST';END IF;")+"\n"+endAnchor);
const result=exec(db,combined+"\nSELECT 'C3C PUBLICATION API AND ONE-USE RECEIPT PASS';");assert.match(result,/C3C PUBLICATION API AND ONE-USE RECEIPT PASS/);
assert.match(result,/S4-G6-C2A AUTHORIZATION CONTRACT PASS/);
console.log("C3C activated candidate works with the existing disposable contract.");

const preserved=()=>exec(db,["schoolnet_private.school_bulletin_v2_cases","schoolnet_private.school_bulletin_v2_snapshots","schoolnet_private.school_bulletin_v2_pdf_artifacts","schoolnet_private.school_bulletin_v2_pilot_visas",...pack.tables].map(t=>"SELECT '"+t+"',count(*),md5(coalesce(string_agg(to_jsonb(x)::text,'|' ORDER BY to_jsonb(x)::text),'')) FROM "+t+" x;").join("\n"));
const before=preserved();
assert.ok(Number(exec(db,"SELECT count(*) FROM schoolnet_private.school_bulletin_v2_publication_events;").trim())>0);
exec(db,pack.suspend);exec(db,pack.verifyDormant);assert.equal(preserved(),before);
denied(pack.uninstallEmpty,/S4G6C_NONEMPTY_NO_UNINSTALL/);
assert.equal(installed(),7);assert.equal(preserved(),before);
console.log("PASS: R2_NONEMPTY_HISTORY_PROTECTED");
denied("SET ROLE authenticated; SELECT schoolnet_private.s4g6c_api_family_list();",/42501/);
denied("SET ROLE authenticated; SELECT public.schoolnet_bulletin_v2_pilot_my_published_bulletins();",/42501/);
exec(db,pack.suspend);assert.equal(preserved(),before);
console.log("PASS: suspension closes public AND private RPC entry points, preserves all history; idempotent.");
