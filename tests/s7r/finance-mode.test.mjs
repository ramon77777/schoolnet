import {test} from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import ts from "typescript";
const root=new URL("../../src/features/school-finance/",import.meta.url);
const src=p=>fs.readFileSync(new URL(p,root),"utf8");
const compiled=s=>ts.transpileModule(s,{compilerOptions:{module:ts.ModuleKind.ESNext,target:ts.ScriptTarget.ES2022}}).outputText;
const mod=async s=>import("data:text/javascript;base64,"+Buffer.from(s).toString("base64"));
const models=await mod(compiled(src("lib/financeMode.ts")).replace("import.meta.env?.VITE_SUPABASE_URL",'"https://anttmbhaphkhmkoqsofd.supabase.co"'));
const receipt=await mod(compiled(src("lib/receiptPdfModel.ts")));
const corrections=await mod(compiled(src("lib/correctionsModel.ts")));
const production="https://anttmbhaphkhmkoqsofd.supabase.co";
test("Real release has exact project allowlist and independent TEST flags",()=>{
 assert.equal(models.realFinanceTarget(production),true);
 assert.equal(models.realFinanceTarget(production+".example.invalid"),false);
 assert.equal(models.financeReleased("REAL",false),true);
 assert.equal(models.financeReleased("TEST",false),false);
 assert.equal(models.financeReleased(undefined,true),true);
 assert.equal(models.financeReleased("wrong",true),false);
});
test("No demo code, label or payment reference in real mode",()=>{
 assert.ok(models.testFeeCode.test("TEST_SCOLARITE"));
 assert.ok(models.testFeeLabel.test("Scolarité TEST"));
 assert.ok(!models.testFeeLabel.test("Scolarité"));
 assert.equal(models.validFinancialReference("REC-TEST-0000000001","REAL"),false);
 assert.equal(models.validFinancialReference("SBX-123","REAL"),false);
 assert.equal(models.validFinancialReference("MM123","REAL"),true);
 assert.equal(models.validFinancialReference("MM123","TEST"),false);
 assert.equal(models.validFinancialReference("TEST-123","TEST"),true);
});
const id="7a090000-0000-4000-8000-000000000001",pid="7a090000-0000-4000-8000-000000000002";
const m={id,payment_id:pid,receipt_number:"REC-REAL-0000000001",issued_at:"2026-12-30T00:00:00Z",renderer_version:"S7R_PDF_REAL_V1",size_bytes:4000,sha256:"a".repeat(64)};
test("Real PDF metadata cannot cross into TEST or vice versa",()=>{
 assert.ok(receipt.isReceiptMeta(m,pid,"REAL"));
 assert.ok(!receipt.isReceiptMeta(m,pid));
 assert.ok(!receipt.isReceiptMeta({...m,renderer_version:"S7I_PDF_TEST_V1",receipt_number:"REC-TEST-0000000001"},pid,"REAL"));
 assert.ok(!receipt.isReceiptMeta({...m,receipt_number:"REC-TEST-0000000001"},pid,"REAL"));
 assert.ok(receipt.isReceiptMeta({...m,renderer_version:"S7I_PDF_TEST_V1",receipt_number:"REC-TEST-0000000001"},pid));
});
test("Correction metadata checks receipt register",()=>{
 const r={payment_id:pid,amount:25000,reason:"Correction vérifiée",reversed_by:id,reversed_at:m.issued_at,receipt_number:m.receipt_number};
 assert.ok(corrections.isReversal(r,pid,25000,"REAL"));
 assert.ok(!corrections.isReversal(r,pid,25000));
 assert.ok(!corrections.isReversal({...r,receipt_number:"REC-TEST-0000000001"},pid,25000,"REAL"));
});
const mock={calls:[],error:new Error("Server scope locked"),rpc:async(name,args)=>{mock.calls.push([name,args]);return {error:mock.error}}};
globalThis.__s7rTest={mock,models};
async function api(filename){
 const s=compiled(src("api/"+filename+".ts")).replace(/^import \{([^}]+)\} from ["']([^"']+)["'];$/gm,(_,names,from)=>{
  return names.split(",").map(x=>x.trim()).map(name=>{
   if(name==="supabase")return "const supabase=globalThis.__s7rTest.mock;";
   if(["financeRpc","financeReleased"].includes(name))return "const "+name+"=globalThis.__s7rTest.models."+name+";";
   if(/_RELEASED$/.test(name))return "const "+name+"=true;";
   if(name==="PAGE_SIZE")return "const PAGE_SIZE=30;";
   return "const "+name+"=()=>{throw Error('unexpected validator call');};";
  }).join("\n");
 });
 return mod(s);
}
const t=await api("tariffsApi"),c=await api("claimsApi"),p=await api("paymentsApi"),r=await api("receiptsApi"),d=await api("financialControlApi");
const actions=[
 ["a_context",(s)=>t.tariffContext(s.mode)],["a_list",s=>t.tariffList(s)],["a_get",s=>t.tariffGet(id,s.mode)],["a_command",s=>t.tariffCommand(s,id,id,"create",0,[],"reason")],
 ["b_list",s=>c.claimList(s,"eligible")],["b_preview",s=>c.claimPreview(s,id)],["b_get",s=>c.claimGet(s,id)],["b_issue",s=>c.claimIssue(s,{enrollment:{enrollment_id:id},tariff:{id}},id,"reason")],
 ["c_get",s=>p.paymentAccount(s,id)],["c_record",s=>p.paymentRecord(s,id,{amount:1,method:"cash",reference:"",received_on:"2026-12-31",expected_paid:0,operation:id})],
 ["d_get",s=>r.receiptGet(s)],["d_issue",s=>r.receiptIssue(s)],["d_download",s=>r.receiptDownload(s,m)],
 ["e_dashboard",s=>d.financialDashboard(s,{status:"all",search:"",offset:0})],
 ["f_reverse",s=>p.paymentReverse(s,id,{id:pid},{operation:id,reason:"Correction vérifiée",expected_paid:0})],
 ["f_replace",s=>p.paymentReplace(s,id,{id:pid},{operation:id,amount:1,received_on:"2026-12-31",expected_paid:0})],
];
for(const [name,action] of actions)for(const mode of ["REAL","TEST"]){
 test("RPC "+name+" "+mode+" without fallback",async()=>{
  mock.calls.length=0;
  await assert.rejects(action({school:id,year:id,level:"1",claim:id,payment:pid,mode}),e=>e===mock.error);
  assert.equal(mock.calls.length,1);
  assert.equal(mock.calls[0][0],"schoolnet_"+(mode==="REAL"?"real_":"")+"s7"+name);
  assert.ok(!Object.hasOwn(mock.calls[0][1],"mode"));
 });
}
test("Real routes have independent mount keys, exact role gate and no demo",()=>{
 const router=fs.readFileSync(new URL("../../src/routes/router.tsx",import.meta.url),"utf8");
 for(const path of ["tariffs","claims","payments","control"])assert.ok(router.includes('school/finance-real/'+path)&&router.includes('key="real-'+path+'" mode="REAL"'));
 for(const page of ["SchoolTariffsPage","SchoolClaimsPage","SchoolPaymentsPage","SchoolFinancialControlPage"]){
  const s=src("pages/"+page+".tsx");
  assert.match(s,/!user\.isDemo&&user\.role==="school_admin"/);
  assert.match(s,/tariffContext\(mode\)/);
  if(page==="SchoolTariffsPage")assert.match(s,/tariffPreparationContext\(\)/);
  else assert.match(s,/realScopeClosed/);
 }
});

const preparation=await mod(compiled(src("lib/financePreparationModel.ts")));
test("Preparation catalog filters levels by exact school and year, and prefers current year",()=>{
 const catalog={school_id:"school-a",school_years:[{id:"old",is_current:false},{id:"current",is_current:true}],levels:[{id:1,name:"6e"},{id:2,name:"5e"},{id:3,name:"4e"}]};
 const classes=[{school_id:"school-a",school_year_id:"current",level_id:1},{school_id:"school-a",school_year_id:"old",level_id:2},{school_id:"school-b",school_year_id:"current",level_id:3}];
 assert.equal(preparation.preparationYear(catalog,""),"current");
 assert.equal(preparation.preparationYear(catalog,"old"),"old");
 assert.equal(preparation.preparationYear(catalog,"foreign-year"),"current");
 assert.deepEqual(preparation.preparationLevels(catalog,classes,"current").map(l=>l.id),[1]);
 assert.deepEqual(preparation.preparationLevels(catalog,classes,"old").map(l=>l.id),[2]);
 assert.deepEqual(preparation.preparationLevels(catalog,classes,"foreign-year"),[]);
});
test("Closed real scopes render the shared school-only preparation; no real or TEST financial API calls",()=>{
 const p=src("components/RealFinancePreparation.tsx");
 assert.match(p,/getAdminSchools\(\)/);
 assert.match(p,/getLocalSchoolClassCatalog\(school\)/);
 assert.match(p,/getLocalSchoolClasses\(school\)/);
 assert.match(p,/s\.status==="active"/);
 assert.doesNotMatch(p,/tariffContext|tariffCommand|claimIssue|paymentRecord|receiptIssue|from\s*["']\.\.\/api\//);
 for(const page of ["SchoolClaimsPage","SchoolPaymentsPage","SchoolFinancialControlPage"]){
  assert.match(src("pages/"+page+".tsx"),/real&&ctx&&!ctx\.schools\.length\?<RealFinancePreparation/);
 }
});

test("Real tariff-only context RPC does not fall back to TEST or change other financial contexts",async()=>{
 mock.calls.length=0;
 await assert.rejects(t.tariffPreparationContext(),e=>e===mock.error);
 assert.equal(mock.calls.length,1);
 assert.equal(mock.calls[0][0],"schoolnet_real_s7a_tariff_context");
 for(const page of ["SchoolClaimsPage","SchoolPaymentsPage","SchoolFinancialControlPage"])assert.doesNotMatch(src("pages/"+page+".tsx"),/tariffPreparationContext/);
});
test("Local validation rights are exact school-year-level pairs, separate from registry activation",()=>{
 const c={schools:[{id:"a"},{id:"b"}],years:[{id:"y",is_current:true},{id:"old",is_current:false}],levels:[{id:1},{id:2}],scopes:[{school:"a",year:"y",level:1,open:false},{school:"b",year:"y",level:2,open:true},{school:"a",year:"old",level:2,open:true}]};
 const s=preparation.tariffPreparationSelection(c,{school:"a",year:"y",level:"2"});
 assert.deepEqual(s,{school:"a",year:"y",level:"1",mode:"REAL"});
 assert.deepEqual(preparation.tariffPreparationRights(c,s),{canEdit:true,canPublish:true,scopeOpen:false,suspended:false});
 assert.deepEqual(preparation.tariffPreparationRights({...c,scopes:c.scopes.map(p=>({...p,suspended:p.school==="a"&&p.year==="y"}))},s),{canEdit:true,canPublish:false,scopeOpen:false,suspended:true});
 assert.deepEqual(preparation.tariffPreparationRights(c,{...s,level:"2"}),{canEdit:false,canPublish:false,scopeOpen:false,suspended:false});
 assert.deepEqual(preparation.tariffPreparationRights(c,{school:"b",year:"y",level:"2"}),{canEdit:true,canPublish:true,scopeOpen:true,suspended:false});
 assert.deepEqual(preparation.tariffPreparationRights(c,{school:"a",year:"old",level:"2"}),{canEdit:false,canPublish:false,scopeOpen:true,suspended:false});
 assert.deepEqual(preparation.tariffPreparationSelection(c,{school:"b",year:"old",level:"1"}),{school:"b",year:"old",level:"",mode:"REAL"});
});
test("Tariff editor routes local official approval through the dedicated RPC and requires the exact current pair",()=>{
 const page=src("pages/SchoolTariffsPage.tsx");
 assert.match(page,/real\?await tariffPreparationContext\(\):await tariffContext\(mode\)/);
 assert.match(page,/action==="publish"&&!canPublish/);
 assert.match(page,/real&&action==="publish"\?await tariffLocalPublish/);
 assert.match(page,/!officialConfirmed/);
 assert.match(page,/disabled=\{busy\|\|!canPublish\}/);
 assert.match(page,/disabled=\{!canEdit\|\|hasDraft\|\|busy\|\|!!editor\}/);
});

test("Local tariff approval calls only real scope-opening RPC and passes explicit confirmation",async()=>{
 mock.calls.length=0;
 const args={school:id,year:id,level:"1",mode:"REAL"};
 await assert.rejects(t.tariffLocalPublish(args,id,pid,1,"Référence officielle","Responsable",true),e=>e===mock.error);
 assert.equal(mock.calls.length,1);
 assert.equal(mock.calls[0][0],"schoolnet_real_s7a_local_publish");
 assert.equal(mock.calls[0][1].p_confirmed,true);
 assert.equal(mock.calls[0][1].p_expected_revision,1);
 mock.calls.length=0;
 await assert.rejects(t.tariffLocalPublish({...args,mode:"TEST"},id,pid,1,"Référence","Responsable",true));
 assert.equal(mock.calls.length,0);
});

test("Demonstration finance navigation is confined to the exact sandbox",()=>{
 const sandbox="https://onqlsvphmrqhelislpry.supabase.co";
 assert.equal(models.testFinanceUiTarget(sandbox),true);
 assert.equal(models.testFinanceUiTarget(sandbox+"/"),true);
 for(const url of [production,production+"/",sandbox+".example.invalid", "http://localhost:54321",""])assert.equal(models.testFinanceUiTarget(url),false);
 assert.equal(models.TEST_FINANCE_UI_AVAILABLE,false);
 assert.equal(models.REAL_FINANCE_AVAILABLE,true);
 const sidebar=fs.readFileSync(new URL("../../src/layouts/DashboardLayout.tsx",import.meta.url),"utf8");
 assert.match(sidebar,/financeActor = TEST_FINANCE_UI_AVAILABLE && TARIFFS_RELEASED/);
 assert.match(sidebar,/financeNavigationAllowed = financeActor !== null && financeNavFor === financeActor/);
 assert.match(sidebar,/to=\{realFinancePaths.tariffs\}>💳 Finances<\/NavLink>/);
 assert.doesNotMatch(sidebar,/Finances réelles/);
 const testLinks=sidebar.split("\n").filter(line=>line.includes("(TEST)")&&line.includes("/app/school/"));
 assert.equal(testLinks.length,4);
 for(const line of testLinks)assert.ok(line.includes("financeNavigationAllowed"));
 const nav=src("components/RealFinanceNavigation.tsx");
 assert.match(nav,/aria-label="Finances"/);
 for(const label of ["Barèmes","Créances","Encaissements","Suivi financier"])assert.ok(nav.includes(label));
});
test("Legacy links redirect to the corresponding operational tab outside sandbox",()=>{
 const router=fs.readFileSync(new URL("../../src/routes/router.tsx",import.meta.url),"utf8");
 for(const [route,key,page] of [["fee-tariffs","tariffs","SchoolTariffsPage"],["fee-claims","claims","SchoolClaimsPage"],["fee-payments","payments","SchoolPaymentsPage"],["financial-control","control","SchoolFinancialControlPage"]]){
  assert.ok(router.includes('path: "school/'+route+'", element: TEST_FINANCE_UI_AVAILABLE ? <'+page+' key="test-'+key+'" /> : <Navigate to={realFinancePaths.'+key+'} replace />'));
 }
});
