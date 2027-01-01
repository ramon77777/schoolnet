import {test} from "node:test";
import assert from "node:assert/strict";
import {readFileSync,readdirSync} from "node:fs";
const read=p=>readFileSync(new URL(".."+p,import.meta.url),"utf8");
const sql=read("/supabase/proposals/20270101_schoolnet_lot5d_scoped_annual_execution_SANDBOX_ONLY.sql");
const gateway=read("/release-candidates/lot5d-annual-decisions/gateway.mjs");
const workflow=read("/.github/workflows/schoolnet-v9-lot5d-isolated.yml");
test("EXT-D installed and callable only in isolated database; no frontend endpoint",()=>{
 assert.match(sql,/current_database\(\)<>'schoolnet_lot5d_ci'/);
 assert.match(sql,/VOLATILE SECURITY INVOKER SET search_path=pg_catalog/);
 assert.match(sql,/REVOKE ALL ON FUNCTION[\s\S]*finalize_lot5d_scoped_annual_v9[\s\S]*FROM PUBLIC,anon,authenticated,service_role/);
 assert.doesNotMatch(gateway,/finalize_lot5d_scoped_annual_v9|annual_execution_plan_v9/);
 assert.ok(!readdirSync(new URL("../supabase/migrations/",import.meta.url)).some(x=>x.includes("scoped_annual_execution")));
});
test("SG annual proof is independent of initial admission and cannot disable guards",()=>{
 assert.match(sql,/annual_sg_permits_v9[\s\S]*decision_version/);
 assert.match(sql,/p\.transaction_id=txid_current\(\) AND p\.target_enrollment_id=p_new\.id/);
 assert.match(sql,/d\.state='approved'[\s\S]*annual_family_v9/);
 assert.doesNotMatch(sql,/INSERT INTO schoolnet_private\.sg_admission_intents|DISABLE TRIGGER|session_replication_role/i);
});
test("execution revalidates under lock, with immutable receipt and exact fingerprint",()=>{
 assert.ok(sql.indexOf("LOCK TABLE")<sql.indexOf("plan:=schoolnet_private.annual_execution_plan_v9"));
 assert.match(sql,/sha256\(convert_to/);
 assert.match(sql,/plan->>'plan_digest' IS DISTINCT FROM p_digest/);
 assert.match(sql,/trg_annual_execution_receipt_immutable/);
 assert.match(sql,/current_setting\('transaction_isolation'\)<>'read committed'/);
});
test("S3-C and SG projections remain separated; no destructive history rewrite",()=>{
 assert.match(sql,/IF d\.learning_context='school' THEN[\s\S]*INSERT INTO public\.schoolnet_school_student_class_assignments[\s\S]*schoolnet_school_assignment_events[\s\S]*ELSE[\s\S]*INSERT INTO public\.class_students/);
 assert.doesNotMatch(sql,/DELETE FROM public\.|UPDATE public\.schoolnet_school_student_class_assignments|INSERT INTO public\.public_enrollment_request_resolutions/i);
 assert.match(sql,/UPDATE public\.student_enrollments SET status='completed'/);
});
test("CI runs separate rollback, concurrency and physical restore with explicit exact branch guard",()=>{
 assert.match(workflow,/EXT-D - bascule transactionnelle isolee et restauration[\s\S]*if: github.ref == 'refs\/heads\/feature\/schoolnet-v9-lot5d-ext-b-20270101'/);
 assert.match(workflow,/test_annual_execution_v9\.sql/);
 const restore=read("/scripts/lot5d/annual_execution_concurrency_postgresql17.sh");
 assert.match(restore,/pg_dump[\s\S]*pg_restore/);
 assert.match(restore,/cmp "\$work\/ar" "\$work\/br"/);
 assert.match(restore,/schoolnet_lot5d_restore_ci/);
});
