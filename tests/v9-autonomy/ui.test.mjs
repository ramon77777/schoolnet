import {test} from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import ts from "typescript";
const root=new URL("../../src/",import.meta.url);
const src=p=>fs.readFileSync(new URL(p,root),"utf8");
const source=src("features/school-life/api/policyApi.ts");
const page=src("features/school-life/pages/DisciplinePolicyPage.tsx");
const mock={calls:[],rpc:async(name,args)=>{mock.calls.push([name,args]);return {error:{code:"42501"}};}};
globalThis.__autonomyMock=mock;
const code=ts.transpileModule(source,{compilerOptions:{module:ts.ModuleKind.ESNext,target:ts.ScriptTarget.ES2022}}).outputText
.replace(/import \{ supabase \} from "[^"]+";/,"const supabase=globalThis.__autonomyMock;")
.replace(/import \{ FOLLOWUP_RELEASED \} from "[^"]+";/,"const FOLLOWUP_RELEASED=true;");
const api=await import("data:text/javascript;base64,"+Buffer.from(code).toString("base64"));
test("Policy context exact school/year and no direct database writes",async()=>{
 mock.calls.length=0;
 await assert.rejects(api.policyContext("s","y"),e=>e.code==="42501");
 assert.deepEqual(mock.calls,[["schoolnet_s6c_policy_context",{p_school:"s",p_year:"y"}]]);
 assert.doesNotMatch(source,/\.from\(|\.storage\.|localStorage|sessionStorage/);
});
test("Every policy mutation passes exact scope, action, confirmation and explicit operation id",async()=>{
 for(const action of ["create","approve","revoke","revoke_delegation","grant_review","revoke_review","allow_family","revoke_family"]){
  mock.calls.length=0;
  await assert.rejects(api.policyCommand({school:"s",year:"y",policy:"p",operation:"op",action,reference:"official",confirmed:true}),e=>e.code==="42501");
  assert.equal(mock.calls.length,1);assert.equal(mock.calls[0][0],"schoolnet_s6c_policy_command");
  const a=mock.calls[0][1];assert.equal(a.p_school,"s");assert.equal(a.p_year,"y");assert.equal(a.p_policy,"p");assert.equal(a.p_operation,"op");assert.equal(a.p_action,action);assert.equal(a.p_confirmed,true);
 }
});
test("Discipline page only for school administrators, active year for controls and no default sanctions",()=>{
 assert.match(page,/user\.isDemo\|\|user\.role!=="school_admin"/);
 assert.match(page,/!!selectedYear\?\.is_current/);
 assert.match(page,/allow_self_decision:false,authorities:\[\],delegation_ref:""/);
 assert.match(page,/!cmd\.confirmed/);
 assert.match(page,/r\.authorities\.length>0/);
 assert.match(page,/!confirmed/);
 assert.doesNotMatch(page,/publishInformation\(|schoolnet_s6c_decision_command|schoolnet_s6d_publish/);
});
test("New route and navigation are local, existing family publication is separate",()=>{
 assert.match(src("routes/router.tsx"),/school\/disciplinary-policy.*DisciplinePolicyPage/);
 assert.match(src("layouts/DashboardLayout.tsx"),/\/app\/school\/disciplinary-policy/);
 assert.match(page,/Aucune notification automatique/);
 assert.match(src("features/school-life/components/FamilyInformationPanel.tsx"),/confirmed/);
});
