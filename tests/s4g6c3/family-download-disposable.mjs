// CI-only: exact candidate + original pilot DDL and guard functions in fresh PostgreSQL.
// Auth sessions and school/Storage evidence are synthetic. No network or hosted credentials.
import assert from "node:assert/strict";
import {spawnSync} from "node:child_process";
import {readFileSync} from "node:fs";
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
const db="schoolnet_c3b_family_qa";
exec("postgres","CREATE DATABASE "+db+";");
exec(db,read("tests/s4g6c2/authorization-fixtures.sql"));
exec(db,slice(principal,"CREATE TABLE schoolnet_private.school_class_principal_mandates","-- Snapshot the membership")
 +slice(old,"CREATE TABLE schoolnet_private.school_bulletin_v2_policy_versions","CREATE FUNCTION schoolnet_private.s4g6a_scope")
 +slice(pdf,"CREATE TABLE schoolnet_private.school_bulletin_v2_pdf_artifacts","CREATE FUNCTION schoolnet_private.s4g6b_approved_source")
 +fn(drafts,"s4g4_student_current")+fn(principal,"s4g1_principal_effective")+fn(old,"s4g4b_has_grant")+fn(prof,"s4g6b25_session")+fn(pdf,"s4g6b_object_fingerprint")
 +tables.map(t=>"CREATE TABLE IF NOT EXISTS "+t+"(id uuid);").join("\n")+"\n"+locks);
const candidate=read("supabase/proposals/s4g6c2a_publication_authorization_CANDIDATE_ONLY.sql");
assert.match(candidate,/^-- S4-G.6-C2A CANDIDATE ONLY/);
assert.doesNotMatch(candidate,/CREATE FUNCTION public\.|GRANT EXECUTE|UPDATE schoolnet_private\.school_bulletin_v2_cases|INSERT INTO schoolnet_private\.school_bulletin_v2_publications/i);
exec(db,candidate);
// Retain the actual old authorization guard and approved-source verifier.
const admin=read("supabase/proposals/s4c3c3_school_admin_official_general_averages_rpc.sql");
exec(db,read("tests/s4g6c2/final-check-fixtures.sql")
 +fn(principal,"s4g1_is_class_principal")+fn(admin,"c3c3_require_school_admin")
 +fn(drafts,"s4g4_read_scope")+fn(old,"s4g6a_scope")+fn(old,"s4g4b_current_snapshot")
 +fn(prof,"s4g6b25_approved_source"));
const next=read("supabase/proposals/s4g6c2b_publication_final_check_CANDIDATE_ONLY.sql");
assert.doesNotMatch(next,/CREATE FUNCTION public\.|GRANT EXECUTE|set_config\(|UPDATE schoolnet_private\.school_bulletin_v2_cases|INSERT INTO schoolnet_private\.school_bulletin_v2_publications/i);
exec(db,next);
const release=read("supabase/proposals/s4g6c3a_specimen_publication_CANDIDATE_ONLY.sql");
assert.doesNotMatch(release,/CREATE FUNCTION public\.|GRANT EXECUTE|set_config\(|UPDATE schoolnet_private\.school_bulletin_v2_cases/i);
exec(db,release);
exec(db,read("tests/s4g6c3/family-download-fixtures.sql"));
exec(db,read("supabase/proposals/s4g6c3b_family_download_CANDIDATE_ONLY.sql"));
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
const combined=baseQA.replace(anchor,()=>c2b.replace(endC2B,()=>read("tests/s4g6c3/publication-qa.sql")+"\n"+read("tests/s4g6c3/family-download-qa.sql")+"\n"+endC2B)+"\n"+anchor)
 .replace(endAnchor,()=>read("tests/s4g6c2/final-check-after-cancel-qa.sql")+"\n"+read("tests/s4g6c3/withdrawal-qa.sql")+"\n"+read("tests/s4g6c3/family-download-after-withdrawal-qa.sql")+"\n"+endAnchor);
const result=exec(db,combined+"\nSELECT 'C3B FAMILY DOWNLOAD AUTHORIZATION PASS';");assert.match(result,/C3B FAMILY DOWNLOAD AUTHORIZATION PASS/);
assert.match(result,/S4-G6-C2A AUTHORIZATION CONTRACT PASS/);
console.log("C3B: exact candidates, original guards, parent links and test access with synthetic sessions and Storage metadata; no hosted calls.");
