import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync, readdirSync} from "node:fs";
import {
  isS4D3LLocalLab, isS4D3LLabRequested, isLabSchoolAdmin,
  S4D3L_SUPABASE_LOCAL_URL,
} from "../src/features/official-documents/lib/schoolBulletinLocalLabGuard.ts";

const read = path => readFileSync(new URL("../"+path,import.meta.url),"utf8");
const config={dev:true,explicitLabOptIn:"1",locationHostname:"localhost",
  supabaseUrl:S4D3L_SUPABASE_LOCAL_URL};
const viewer={id:"00000000-0000-4000-8000-000000000011",role:"school_admin",isDemo:false};

test("S4-D.4: locally gated URL, explicit flag and dev only",()=>{
  assert.equal(isS4D3LLocalLab(config),true);
  for(const change of [
    {dev:false},{explicitLabOptIn:undefined},{explicitLabOptIn:"true"},
    {locationHostname:"schoolnet-snowy.vercel.app"},
    {locationHostname:"192.168.1.1"},
    {supabaseUrl:"https://example.supabase.co"},
    {supabaseUrl:"http://localhost:55421"},
    {supabaseUrl:"http://127.0.0.1:55422"},
  ]) assert.equal(isS4D3LLocalLab({...config,...change}),false);
  assert.equal(isS4D3LLabRequested(true,"?schoolnet_s4d3l_lab=1"),true);
  assert.equal(isS4D3LLabRequested(true,""),false);
  assert.equal(isS4D3LLabRequested(false,"?schoolnet_s4d3l_lab=1"),false);
});
test("S4-D.4: authenticated non-demo school administrator required",()=>{
  assert.equal(isLabSchoolAdmin(viewer),true);
  assert.equal(isLabSchoolAdmin({...viewer,isDemo:true}),false);
  assert.equal(isLabSchoolAdmin({...viewer,role:"admin"}),false);
  assert.equal(isLabSchoolAdmin({...viewer,role:"teacher"}),false);
  assert.equal(isLabSchoolAdmin({...viewer,id:"spoofed"}),false);
});
test("S4-D.4: router, lazy gate and conditional link all fail closed",()=>{
  const router=read("src/routes/router.tsx");
  const gate=read("src/features/schools/pages/LocalSchoolBulletinApprovalLab.tsx");
  const specimen=read("src/features/schools/pages/LocalSchoolOfficialReportSpecimen.tsx");
  assert.match(router,/element: <RoleGate allowed=\{\["school_admin"\]\} \/>/);
  assert.match(router,/path: "school\/approval-lab", element: <LocalSchoolBulletinApprovalLab \/>/);
  assert.match(gate,/isS4D3LLocalLab/);
  assert.match(gate,/isS4D3LLabRequested/);
  assert.match(gate,/lazy\(\(\) =>/);
  assert.match(gate,/if \(!permitted\) return <Navigate/);
  assert.match(specimen,/localApprovalLab && <Link/);
  assert.match(specimen,/approval-lab\?schoolnet_s4d3l_lab=1/);
});
test("S4-D.4: original PR73 SQL endpoints reused without duplicate production workflow",()=>{
  const api=read("src/features/official-documents/lib/schoolBulletinLocalLabApi.ts");
  const page=read("src/features/official-documents/pages/SchoolBulletinLocalLab.tsx");
  assert.match(api,/schoolnet_bulletin_v2_prototype_open_case/);
  assert.match(api,/schoolnet_bulletin_v2_prototype_transition/);
  assert.match(api,/schoolnet_bulletin_v2_prototype_case_for_student/);
  assert.match(api,/p_expected_version:current\.version/);
  assert.match(api,/requireLocalLab\(viewer,scope,studentId\)/);
  assert.match(page,/row\.requesterId!==viewer\?\.id/);
  assert.match(page,/readLabCase\(scope,selected\.studentId,viewer\)/);
  assert.doesNotMatch(api,/publication_executed|publish_admin_report_card|generate_report_card/);
});
test("S4-D.4: private SQL prevents double approval and final publication",()=>{
  const sql=read("tests/s4d3k/disposable-bulletin-workflow.sql");
  const reader=read("tests/s4d3l/disposable-case-read-and-login.sql");
  assert.match(sql,/v_case\.requester_id=v_actor/);
  assert.match(sql,/S4D3K_ACTION_NOT_IMPLEMENTED/);
  assert.match(sql,/row_version/);
  assert.match(sql,/FOR UPDATE/);
  assert.match(sql,/idempotency_key/);
  assert.match(sql,/ENABLE ROW LEVEL SECURITY/);
  assert.match(sql,/REVOKE ALL ON TABLE/);
  assert.match(reader,/m\.revoked_at IS NULL/);
  assert.match(reader,/g\.mandate_verified/);
  assert.match(reader,/g\.revoked_at IS NULL/);
  assert.doesNotMatch(reader,/GRANT SELECT ON schoolnet_private/);
});
test("S4-D.4: bootstrap is local-only and cannot overwrite or leak credentials",()=>{
  const setup=read("scripts/schoolnet-s4d3l-local-setup.mjs");
  const vercel=JSON.parse(read("vercel.json"));
  assert.match(setup,/const API="http:\/\/127\.0\.0\.1:55421"/);
  assert.match(setup,/NOT_PRISTINE/);
  assert.match(setup,/flag:"wx"/);
  assert.match(setup,/supabase_db_/);
  assert.match(setup,/\/app\/school\/approval-lab\?schoolnet_s4d3l_lab=1/);
  assert.doesNotMatch(setup,/supabase db push|supabase link|SUPABASE_ACCESS_TOKEN/);
  assert.equal(vercel.git.deploymentEnabled[
    "feature/schoolnet-v8-s4d4-approval-lab-reuse-20261130"],false);
  assert.match(read(".gitignore"),/\.env\*/);
  assert.match(read(".gitignore"),/\*\.local/);
  assert.equal(readdirSync(new URL("../supabase/migrations/",import.meta.url))
    .filter(x=>/s4d4|s4d3l|s4d3k/i.test(x)).length,0);
});
