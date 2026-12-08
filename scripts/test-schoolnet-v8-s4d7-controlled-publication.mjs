import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync,readdirSync} from "node:fs";
const read=path=>readFileSync(new URL("../"+path,import.meta.url),"utf8");

test("S4-D.7: isolated SQL is not a production migration or V1 mutation",()=>{
 const sql=read("tests/s4d3o/disposable-controlled-publication.sql");
 assert.match(sql,/S4D7_DISPOSABLE_STORAGE_LAB_REQUIRED/);
 assert.match(sql,/to_regclass\('storage\.objects'\)/);
 assert.match(sql,/to_regclass\('public\.parent_links'\) IS NOT NULL/);
 assert.doesNotMatch(sql,/UPDATE public\.report_cards|INSERT INTO public\.report_cards|DELETE FROM public\.report_cards/);
 assert.equal(readdirSync(new URL("../supabase/migrations/",import.meta.url))
  .filter(x=>/s4d7|s4d3o/i.test(x)).length,0);
});
test("S4-D.7: live issuer must have distinct explicit execution / withdrawal grants",()=>{
 const sql=read("tests/s4d3o/disposable-controlled-publication.sql");
 assert.match(sql,/v_actor uuid := auth\.uid\(\)/);
 assert.match(sql,/SECURITY DEFINER/);
 assert.match(sql,/SET search_path=pg_catalog/);
 assert.match(sql,/g\.capability=v_capability AND g\.mandate_verified/);
 assert.match(sql,/g\.revoked_at IS NULL/);
 assert.match(sql,/v_case\.requester_id=v_case\.approver_id/);
 assert.match(sql,/v_case\.publication_authorizer_id IS NULL/);
 assert.match(sql,/g\.capability='decide'/);
 assert.match(sql,/g\.capability='authorize_publication'/);
 assert.match(sql,/S4D7_PREVIOUS_AUTHORITY_REVOKED/);
 assert.match(sql,/FOR UPDATE/);
 assert.match(sql,/p_expected_version/);
 assert.match(sql,/S4D7_IDEMPOTENCY_CONFLICT/);
 assert.match(sql,/S4D7_STALE_VERSION/);
 assert.ok(sql.indexOf("g.capability=v_capability")<sql.indexOf("SELECT * INTO v_prior"));
});
test("S4-D.7: immutable private artifact verified before publishing",()=>{
 const sql=read("tests/s4d3o/disposable-controlled-publication.sql");
 assert.match(sql,/schoolnet_private\.school_report_card_preview/);
 assert.match(sql,/S4D7_SOURCE_OBSOLETE/);
 assert.match(sql,/v_snapshot\.source_digest/);
 assert.match(sql,/v_pdf\.pdf_sha256/);
 assert.match(sql,/JOIN storage\.objects o ON o\.bucket_id=b\.id/);
 assert.match(sql,/b\.public=false/);
 assert.match(sql,/S4D7_PRIVATE_PDF_MISSING/);
 assert.match(sql,/INSERT INTO schoolnet_private\.school_bulletin_v2_publications/);
 assert.match(sql,/UPDATE schoolnet_private\.school_bulletin_v2_publications/);
 assert.match(sql,/S4D7_WITHDRAW_REASON_OR_STATE/);
 assert.match(sql,/s4d7_publication_guard/);
 assert.match(sql,/publication_revoked/);
 assert.match(sql,/schoolnet_private\.school_bulletin_v2_events/);
});
test("S4-D.7: parent_links is sole family relation, checked for every read",()=>{
 const sql=read("tests/s4d3o/disposable-controlled-publication.sql");
 assert.match(sql,/public\.parent_links link ON link\.parent_id=parent\.id/);
 assert.match(sql,/link\.student_id=v_case\.student_id/);
 assert.doesNotMatch(sql,/ANY\(.*child_ids|child_ids\s*\)|child_ids\s*=/);
});
test("S4-D.7: active school pupil and state are mandatory; RPC leaks no Storage path",()=>{
 const sql=read("tests/s4d3o/disposable-controlled-publication.sql");
 assert.match(sql,/c\.state='published'/);
 assert.match(sql,/p\.withdrawn_at IS NULL/);
 assert.match(sql,/m\.member_role='student'/);
 assert.match(sql,/assignment\.school_year_id=v_case\.school_year_id/);
 assert.match(sql,/assignment\.status='active' AND assignment\.revoked_at IS NULL/);
 assert.match(sql,/parent\.role::text='parent'/);
 assert.match(sql,/own\.role::text='student'/);
 assert.match(sql,/S4D7_DOCUMENT_ACCESS_DENIED/);
 assert.doesNotMatch(sql,/RETURN jsonb_build_object\('objectPath'/);
 assert.doesNotMatch(sql,/createSignedUrl|signed_url|publicUrl/);
});
test("S4-D.7: download gateway rechecks JWT+RPC and avoids Storage signatures",()=>{
 const src=read("scripts/schoolnet-v8-s4d7-private-gateway.mjs");
 assert.match(src,/const API="http:\/\/127\.0\.0\.1:55421"/);
 assert.match(src,/127\.0\.0\.1",\(\)=>/);
 assert.match(src,/\/auth\/v1\/user/);
 assert.match(src,/schoolnet_v8_s4d7_read_document/);
 assert.match(src,/const allowed=await liveRead\(jwt,caseId\)/);
 assert.match(src,/const again=await liveRead\(jwt,caseId\)/);
 assert.match(src,/Cache-Control/);
 assert.match(src,/no-store/);
 assert.match(src,/createHash\("sha256"\)/);
 assert.match(src,/Content-Disposition/);
 assert.match(src,/X-Content-Type-Options/);
 assert.doesNotMatch(src,/getPublicUrl|createSignedUrl|setCookie|localStorage/);
});
test("S4-D.7: synthetic relationship and capabilities are in local setup only",()=>{
 const seed=read("tests/s4d3o/disposable-family-publication-seed.sql");
 const setup=read("scripts/schoolnet-s4d3l-local-setup.mjs");
 const ci=read(".github/workflows/schoolnet-v8-s4d7-controlled-publication-ci.yml");
 const vercel=JSON.parse(read("vercel.json"));
 assert.match(seed,/INSERT INTO public\.parent_links/);
 assert.match(seed,/'execute_publication'/);
 assert.match(seed,/'withdraw'/);
 assert.match(setup,/disposable-controlled-publication\.sql/);
 assert.match(setup,/disposable-family-publication-seed\.sql/);
 assert.match(setup,/studentA3:/);
 assert.match(setup,/parent:/);
 assert.match(ci,/tests\/s4d3o\/real-controlled-publication-http\.mjs/);
 assert.match(ci,/tests\/s4d3m\/real-revision-http\.mjs/);
 assert.match(ci,/scripts\/schoolnet-v8-s4d7-private-gateway\.mjs|real-controlled-publication-http/);
 assert.equal(vercel.git.deploymentEnabled[
  "feature/schoolnet-v8-s4d7-controlled-publication-20261130"],false);
});
