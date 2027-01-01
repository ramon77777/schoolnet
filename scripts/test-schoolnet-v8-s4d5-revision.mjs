import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync,readdirSync} from "node:fs";
const read = path => readFileSync(new URL("../"+path,import.meta.url),"utf8");

test("S4-D.5: revision exists as a disposable SQL extension, NEVER a migration",()=>{
 const sql=read("tests/s4d3m/disposable-revision-restart.sql");
 assert.match(sql,/S4D5_REQUIRES_FRESH_DISPOSABLE_S4D3L_LAB/);
 assert.match(sql,/schoolnet_bulletin_v2_prototype_restart_revision/);
 assert.match(sql,/to_regprocedure\('auth\.uid\(\)'\)/);
 assert.match(sql,/v_actor uuid := auth\.uid\(\)/);
 assert.match(sql,/SECURITY DEFINER/);
 assert.match(sql,/SET search_path=pg_catalog/);
 assert.match(sql,/REVOKE ALL ON FUNCTION/);
 assert.match(sql,/GRANT EXECUTE ON FUNCTION/);
 assert.doesNotMatch(sql,/public\.report_cards|publish_admin_report_card|generate_report_card/);
 assert.equal(readdirSync(new URL("../supabase/migrations/",import.meta.url))
  .filter(x=>/s4d5|s4d3m/i.test(x)).length,0);
});

test("S4-D.5: maker membership and capability checked live, also on idempotent retry",()=>{
 const sql=read("tests/s4d3m/disposable-revision-restart.sql");
 assert.match(sql,/m\.status='active'/);
 assert.match(sql,/m\.revoked_at IS NULL/);
 assert.match(sql,/g\.capability='submit'/);
 assert.match(sql,/g\.mandate_verified/);
 assert.match(sql,/g\.revoked_at IS NULL/);
 assert.match(sql,/v_old\.actor_id<>v_actor/);
 assert.match(sql,/v_old\.action<>'revision_started'/);
 assert.ok(sql.indexOf("g.capability='submit'") <
  sql.indexOf("SELECT * INTO v_old"),"Permission must precede replay");
 assert.match(sql,/FOR UPDATE/);
 assert.match(sql,/S4D5_STALE_VERSION/);
});

test("S4-D.5: new snapshot immutable, document revision separate from row version",()=>{
 const sql=read("tests/s4d3m/disposable-revision-restart.sql");
 const original=read("tests/s4d3k/disposable-bulletin-workflow.sql");
 assert.match(sql,/document_revision integer NOT NULL DEFAULT 1/);
 assert.match(sql,/CREATE UNIQUE INDEX s4d5_one_snapshot_per_revision/);
 assert.match(sql,/v_case\.document_revision\+1/);
 assert.match(sql,/v_digest=v_original\.source_digest/);
 assert.match(sql,/S4D5_NO_NEW_SCHOOL_RESULTS/);
 assert.match(sql,/state='draft'/);
 assert.match(sql,/requester_id=NULL/);
 assert.match(sql,/approver_id=NULL/);
 assert.match(sql,/publication_authorizer_id=NULL/);
 assert.match(sql,/'revision_started'/);
 assert.match(original,/s4d3k_snapshot_no_mutation/);
 assert.match(original,/s4d3k_events_no_mutation/);
 assert.doesNotMatch(sql,/DELETE FROM .*snapshots|DELETE FROM .*events/);
});

test("S4-D.5: incomplete grading never fabricates an average; final PDF blocked",()=>{
 const sql=read("tests/s4d3m/disposable-revision-restart.sql");
 const base=read("tests/s4d3k/disposable-bulletin-workflow.sql");
 assert.match(sql,/v_projection->>'state'<>'ready'/);
 assert.match(sql,/v_projection->'averageOn20'='null'::jsonb/);
 assert.match(sql,/v_projection->>'expectedSubjects'/);
 assert.match(sql,/schoolnet_private\.school_report_card_preview/);
 assert.match(base,/S4D3K_ACTION_NOT_IMPLEMENTED/);
 assert.match(sql,/v_case\.state NOT IN \('correction_requested','refused'\)/);
});

test("S4-D.5: UI reuses existing school_admin lab and never modifies scores",()=>{
 const ui=read("src/features/official-documents/pages/SchoolBulletinLocalLab.tsx");
 const api=read("src/features/official-documents/lib/schoolBulletinLocalLabApi.ts");
 const router=read("src/features/schools/pages/LocalSchoolBulletinApprovalLab.tsx");
 assert.match(ui,/Reprendre avec de nouveaux résultats/);
 assert.match(ui,/Révision du bulletin/);
 assert.match(ui,/revision_started/);
 assert.match(ui,/canRestart/);
 assert.match(ui,/else if\(action==="restart"\)/);
 assert.match(ui,/Aucune note ne peut être corrigée depuis cet écran/);
 assert.match(api,/requireLocalLab\(viewer,scope,studentId\)/);
 assert.match(api,/schoolnet_bulletin_v2_prototype_restart_revision/);
 assert.match(api,/PT422/);
 assert.match(router,/isS4D3LLocalLab/);
 assert.match(router,/isS4D3LLabRequested/);
 assert.doesNotMatch(ui,/\.update\(|\.insert\(|\.upsert\(|\.delete\(/);
 // Later S4-D.7/D.8 added guarded publication controls to this same local lab.
 // Audit labels are allowed; the revision page must still never write grades
 // or invoke the administrative publisher directly.
 assert.match(ui,/<SchoolBulletinLabPublicationControls/);
 assert.match(ui,/const ready=localOK&&!loading&&Boolean\(viewer\)/);
 assert.match(ui,/\{ready&&viewer&&<>/);
 const publicationControls=read("src/features/official-documents/components/SchoolBulletinLabPublicationControls.tsx");
 assert.match(publicationControls,/const valid=isS4D8LocalLabEnabled\(\)&&viewer\.role==="school_admin"&&\s*viewer\.isDemo===false/);
 assert.match(publicationControls,/if\(!valid\)return null/);
 assert.doesNotMatch(ui,/publish_admin_report_card|transitionS4D8Publication/);
});

test("S4-D.5: bootstrap uses fresh local instance and CI tests real JWT",()=>{
 const setup=read("scripts/schoolnet-s4d3l-local-setup.mjs");
 const workflow=read(".github/workflows/schoolnet-v8-s4d5-bulletin-revision-ci.yml");
 const vercel=JSON.parse(read("vercel.json"));
 assert.match(setup,/const API="http:\/\/127\.0\.0\.1:55421"/);
 assert.match(setup,/NOT_PRISTINE/);
 assert.match(setup,/callSql\(read\("tests\/s4d3m\/disposable-revision-restart.sql"\)\)/);
 assert.doesNotMatch(setup,/supabase link|supabase db push|SUPABASE_ACCESS_TOKEN/);
 assert.match(workflow,/tests\/s4d3l\/real-ui-lab-http\.mjs/);
 assert.match(workflow,/tests\/s4d3m\/real-revision-http\.mjs/);
 assert.match(workflow,/npm run build/);
 assert.equal(vercel.git.deploymentEnabled[
  "feature/schoolnet-v8-s4d5-bulletin-revisions-20261130"],false);
});
