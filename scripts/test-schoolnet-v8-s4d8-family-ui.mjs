import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync,readdirSync} from "node:fs";
const read=path=>readFileSync(new URL("../"+path,import.meta.url),"utf8");

test("S4-D.8: no migration, hosted SQL or real pupils are changed",()=>{
 const sql=read("tests/s4d3p/disposable-ui-read-models.sql");
 assert.match(sql,/S4D8_FRESH_DISPOSABLE_PUBLICATION_LAB_REQUIRED/);
 assert.match(sql,/to_regclass\('public\.parent_links'\)/);
 assert.match(sql,/to_regprocedure\('public\.schoolnet_v8_s4d7_read_document\(uuid\)'\)/);
 assert.doesNotMatch(sql,/ALTER TABLE public\.report_cards|UPDATE public\.report_cards/);
 assert.equal(readdirSync(new URL("../supabase/migrations/",import.meta.url))
  .filter(x=>/s4d8|s4d3p/i.test(x)).length,0);
});

test("S4-D.8: student/parent listing is scoped to published, active school and live parent_links",()=>{
 const sql=read("tests/s4d3p/disposable-ui-read-models.sql");
 assert.match(sql,/schoolnet_v8_s4d8_my_documents\(\)/);
 assert.match(sql,/v_actor uuid:=auth\.uid\(\)/);
 assert.match(sql,/v_role NOT IN \('student','parent'\)/);
 assert.match(sql,/pub\.withdrawn_at IS NULL/);
 assert.match(sql,/c\.state='published'/);
 assert.match(sql,/m\.status='active' AND m\.revoked_at IS NULL/);
 assert.match(sql,/assignment\.status='active' AND assignment\.revoked_at IS NULL/);
 assert.match(sql,/public\.parent_links family/);
 assert.match(sql,/family\.parent_id=v_actor AND family\.student_id=c\.student_id/);
 assert.match(sql,/artifact\.pdf_sha256=pub\.artifact_digest/);
 assert.doesNotMatch(sql,/ANY\(.*child_ids|child_ids\s*\)/);
 assert.doesNotMatch(sql,/signedUrl|createSignedUrl|objectPath/);
});

test("S4-D.8: admin controls show only server-authorized capabilities; write RPC unchanged",()=>{
 const sql=read("tests/s4d3p/disposable-ui-read-models.sql");
 assert.match(sql,/schoolnet_v8_s4d8_admin_controls\(p_case_id uuid\)/);
 assert.match(sql,/p\.role::text='school_admin'/);
 assert.match(sql,/g\.capability='execute_publication'/);
 assert.match(sql,/g\.capability='withdraw'/);
 assert.match(sql,/g\.mandate_verified AND g\.revoked_at IS NULL/);
 assert.match(sql,/canPrepare/);assert.match(sql,/canPublish/);
 assert.match(sql,/canWithdraw/);assert.match(sql,/pdfPrepared/);
 assert.doesNotMatch(sql,/INSERT INTO schoolnet_private\.school_bulletin_v2_publications/);
 assert.doesNotMatch(sql,/UPDATE schoolnet_private\.school_bulletin_v2_cases/);
 assert.match(sql,/REVOKE ALL ON FUNCTION public\.schoolnet_v8_s4d8_my_documents/);
 assert.match(sql,/REVOKE ALL ON FUNCTION public\.schoolnet_v8_s4d8_admin_controls/);
});

test("S4-D.8: student/parent routes require RoleGate plus strict localhost Supabase guard",()=>{
 const router=read("src/routes/router.tsx");
 const gate=read("src/features/official-documents/pages/SchoolnetV2FamilyLabGate.tsx");
 const student=read("src/features/student/pages/StudentReportCards.tsx");
 const parent=read("src/features/parent/pages/ParentReportCards.tsx");
 assert.match(router,/RoleGate allowed=\{\["student"\]\}/);
 assert.match(router,/RoleGate allowed=\{\["parent"\]\}/);
 assert.match(router,/student\/bulletins-v2-lab.*viewerRole="student"/);
 assert.match(router,/parent\/bulletins-v2-lab.*viewerRole="parent"/);
 assert.match(gate,/isS4D3LLocalLab/);
 assert.match(gate,/isS4D3LLabRequested/);
 assert.match(gate,/!permitted.*Navigate/);
 assert.match(student,/\/app\/student\/bulletins-v2-lab\?schoolnet_s4d3l_lab=1/);
 assert.match(parent,/\/app\/parent\/bulletins-v2-lab\?schoolnet_s4d3l_lab=1/);
 for(const code of [student,parent])assert.match(code,/isS4D3LLocalLab/);
});

test("S4-D.8: no browser Storage access, service key, signed URLs or V1 publication writes",()=>{
 const api=read("src/features/official-documents/lib/schoolBulletinFamilyLabApi.ts");
 assert.match(api,/supabase\.rpc\("schoolnet_v8_s4d8_my_documents"\)/);
 assert.match(api,/supabase\.rpc\("schoolnet_v8_s4d7_read_document"/);
 assert.match(api,/supabase\.auth\.getUser\(\)/);
 assert.match(api,/supabase\.auth\.getSession\(\)/);
 assert.match(api,/crypto\.subtle\.digest\("SHA-256"/);
 assert.match(api,/response\.headers\.get\("content-type"\)/);
 assert.match(api,/schoolnet_v8_s4d7_publication_transition/);
 assert.match(api,/crypto\.randomUUID\(\)/);
 assert.doesNotMatch(api,/SERVICE_ROLE_KEY|getPublicUrl|createSignedUrl|\.storage\.from/);
 assert.doesNotMatch(api,/\.from\("storage\.objects"\)|\.storage\.from/);
 assert.doesNotMatch(api,/public\.report_cards|updateReportCardsV1/);
});

test("S4-D.8: secure local server permits exact CORS origins and server-side PDF prep",()=>{
 const gateway=read("scripts/schoolnet-v8-s4d7-private-gateway.mjs");
 assert.match(gateway,/http:\/\/localhost:5174/);
 assert.match(gateway,/http:\/\/127\.0\.0\.1:5174/);
 assert.match(gateway,/LAB_ORIGINS\.has\(origin\)/);
 assert.match(gateway,/const PREPARE=/);
 assert.match(gateway,/liveAdminPrepare\(jwt,caseId\)/);
 assert.match(gateway,/data\.canPrepare!==true/);
 assert.match(gateway,/schoolnet-v8-s4d6-private-pdf\.mjs/);
 assert.match(gateway,/const again=await liveRead\(jwt,caseId\)/);
 assert.match(gateway,/Cache-Control/);
 assert.match(gateway,/no-store/);
 assert.doesNotMatch(gateway,/createSignedUrl|getPublicUrl/);
});

test("S4-D.8: admin UI requires explicit confirmation and reason before withdrawal",()=>{
 const page=read("src/features/official-documents/pages/SchoolBulletinLocalLab.tsx");
 const ui=read("src/features/official-documents/components/SchoolBulletinLabPublicationControls.tsx");
 assert.match(page,/SchoolBulletinLabPublicationControls/);
 assert.match(page,/publication_executed/);
 assert.match(page,/publication_revoked/);
 assert.match(ui,/readS4D8AdminControls/);
 assert.match(ui,/prepareS4D8LabPdf/);
 assert.match(ui,/transitionS4D8Publication/);
 assert.match(ui,/confirmPublish/);
 assert.match(ui,/confirmWithdraw/);
 assert.match(ui,/reason\.trim\(\)\.length>=5/);
 assert.match(ui,/disabled=\{Boolean\(busy\)\|\|!canWithdraw\}/);
 assert.match(ui,/onChanged\(\)/);
});

test("S4-D.8: family cards display only live metadata and verified PDF bytes",()=>{
 const ui=read("src/features/official-documents/pages/SchoolnetV2FamilyLab.tsx");
 assert.match(ui,/readS4D8FamilyDocuments/);
 assert.match(ui,/downloadS4D8LabPdf/);
 assert.match(ui,/Documents publiés/);
 assert.match(ui,/Aucun bulletin V2 disponible/);
 assert.match(ui,/URL\.createObjectURL/);
 assert.match(ui,/URL\.revokeObjectURL/);
 assert.match(ui,/R[ée]vision/);
 assert.match(ui,/Spécimen · non officiel/);
 assert.doesNotMatch(ui,/getPublicUrl|createSignedUrl|service_role/);
});

test("S4-D.8: CI uses fresh disposable Supabase, JWT and Vite build",()=>{
 const boot=read("scripts/schoolnet-s4d3l-local-setup.mjs");
 const ci=read(".github/workflows/schoolnet-v8-s4d8-family-ui-ci.yml");
 const vercel=JSON.parse(read("vercel.json"));
 assert.match(boot,/tests\/s4d3p\/disposable-ui-read-models\.sql/);
 assert.match(boot,/const API="http:\/\/127\.0\.0\.1:55421"/);
 assert.match(boot,/NOT_PRISTINE/);
 assert.match(ci,/tests\/s4d3o\/real-controlled-publication-http\.mjs/);
 assert.match(ci,/tests\/s4d3p\/real-ui-http\.mjs/);
 assert.match(ci,/npm run build/);
 assert.equal(vercel.git.deploymentEnabled[
  "feature/schoolnet-v8-s4d8-family-ui-lab-20261130"],false);
});
