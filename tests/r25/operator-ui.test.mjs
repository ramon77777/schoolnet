import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {parseOperatorPage,parseOperatorControls,operatorActions,operatorCommand,sameOperatorControls,parseOperatorResult,filterOperatorEntries,R25_ACTIONS} from "../../src/features/official-documents/lib/r25PublicationUiModel.ts";
const id=n=>"a1000000-0000-4000-8000-"+String(n).padStart(12,"0"),date="2026-12-10T12:00:00+00:00",hash="a".repeat(64);
const row={schoolId:id(1),caseId:id(2),bindingId:id(3),mode:"simplified",configurationVersion:1,caseVersion:3,revision:1,studentName:"Élève fictif",className:"6e A",schoolYearName:"2026-2027",periodName:"Premier trimestre",specimenOnly:true};
const caps=(...actions)=>Object.fromEntries(R25_ACTIONS.map(a=>[a,actions.includes(a)]));
const ctl={schoolId:row.schoolId,caseId:row.caseId,bindingId:row.bindingId,configurationId:id(4),configurationVersion:1,caseVersion:3,revision:1,mode:"simplified",status:"ready",latestPendingId:null,publicationId:null,windowUntil:date,pendingUntil:null,sha256:hash,bytes:1000,specimenOnly:true,capabilities:caps("publish")};
const advanced={...row,mode:"advanced"},ac={...ctl,mode:"advanced",capabilities:caps("authorize")};
const requested={...ac,status:"requested",latestPendingId:id(5),pendingUntil:date,capabilities:caps("finalize")};
const published={...ctl,status:"published",latestPendingId:id(5),publicationId:id(6),pendingUntil:date,sha256:null,bytes:null,capabilities:caps("withdraw")};
test("exact roster rows, scoped school, cursor order, duplicate and field rejection",()=>{
 assert.deepEqual(parseOperatorPage([row],row.schoolId,null),[row]);assert.deepEqual(parseOperatorPage([],row.schoolId,row.bindingId),[]);
 for(const rows of [[{...row,schoolId:id(9)}],[{...row,revision:2}],[{...row,revision:51,caseVersion:153}],[{...row,revision:0,caseVersion:0}],[{...row,revision:"2",caseVersion:6}],[{...row,studentName:""}],[{...row,path:"secret"}],[row,row],[{...row,bindingId:id(4)},row]])assert.throws(()=>parseOperatorPage(rows,row.schoolId,null));
 assert.throws(()=>parseOperatorPage([row],row.schoolId,row.bindingId));
 assert.deepEqual(filterOperatorEntries([row],"eleve trimestre"),[row]);assert.deepEqual(filterOperatorEntries([row],"autre"),[]);
});
test("only server capabilities; exact mode, version, evidence and event shape",()=>{
 assert.deepEqual(operatorActions(parseOperatorControls(ctl,row)),["publish"]);
 assert.deepEqual(operatorActions(parseOperatorControls(ac,advanced)),["authorize"]);
 assert.deepEqual(operatorActions(parseOperatorControls(requested,advanced)),["finalize"]);
 assert.deepEqual(operatorActions(parseOperatorControls(published,row)),["withdraw"]);
 assert.deepEqual(operatorActions(parseOperatorControls({...ctl,capabilities:caps(),sha256:null,bytes:null,windowUntil:null},row)),[]);
 for(const c of [{...ctl,caseVersion:4},{...ctl,bindingId:id(99)},{...ctl,status:"published"},{...ctl,capabilities:caps("finalize")},{...ctl,sha256:null,bytes:null},{...ctl,capabilities:{...ctl.capabilities,extra:true}},{...ctl,publicationId:id(8)},{...ctl,objectPath:"secret"}])assert.throws(()=>parseOperatorControls(c,row));
 assert.throws(()=>parseOperatorControls({...ac,capabilities:caps("publish")},advanced));
 assert.throws(()=>parseOperatorControls({...requested,capabilities:caps("cancel","finalize")},advanced));
 assert.throws(()=>parseOperatorControls({...published,capabilities:caps("publish")},row));
 assert.equal(sameOperatorControls(ctl,{...ctl,capabilities:caps("publish")}),true);
 assert.equal(sameOperatorControls(ctl,{...ctl,sha256:"b".repeat(64)}),false);
 assert.equal(sameOperatorControls(ctl,{...ctl,capabilities:caps()}),false);
});
test("one edge command for simplified and advanced finalization, only narrow RPC fields for ordinary transitions",()=>{
 const cmd=operatorCommand(row,ctl,"publish",id(7),"");
 assert.deepEqual(cmd,{kind:"edge",body:{schoolId:row.schoolId,caseId:row.caseId,bindingId:row.bindingId,action:"publish",configurationVersion:1,caseVersion:3,expectedEventId:null,operationKey:id(7),sha256:hash}});
 const fin=operatorCommand(advanced,requested,"finalize",id(7),"");assert.equal(fin.kind,"edge");assert.equal(fin.body.expectedEventId,id(5));
 const auth=operatorCommand(advanced,ac,"authorize",id(7),"");assert.deepEqual(auth,{kind:"rpc",body:{p_school:row.schoolId,p_case:row.caseId,p_binding:row.bindingId,p_action:"authorize",p_configuration_version:1,p_case_version:3,p_expected:null,p_sha:hash,p_key:id(7),p_reason:null}});
 const withdraw=operatorCommand(row,published,"withdraw",id(7),"  Motif valable  ");assert.equal(withdraw.body.p_expected,id(6));assert.equal(withdraw.body.p_sha,null);assert.equal(withdraw.body.p_reason,"Motif valable");
 for(const [entry,control,action,reason] of [[row,ctl,"authorize",""],[advanced,ac,"publish",""],[row,published,"withdraw","x"],[row,published,"withdraw","x".repeat(501)],[row,ctl,"publish","unexpected"]])assert.throws(()=>operatorCommand(entry,control,action,id(7),reason));
 assert.throws(()=>operatorCommand(row,ctl,"publish","bad-key",""));
});
test("result must match exact dossier and action, uncertain is never success",()=>{
 const result={bindingId:row.bindingId,caseId:row.caseId,eventId:id(8),action:"published",replayed:false};
 assert.deepEqual(parseOperatorResult(result,row,"publish"),result);
 assert.deepEqual(parseOperatorResult({...result,replayed:true},row,"publish"),{...result,replayed:true});
 assert.throws(()=>parseOperatorResult({...result,replayed:true},advanced,"finalize"));
 for(const v of [{...result,action:"authorize"},{...result,caseId:id(99)},{...result,eventId:"wrong"},{...result,extra:"secret"},{error:"PUBLICATION_UNCONFIRMED"}])assert.throws(()=>parseOperatorResult(v,row,"publish"));
 assert.equal(parseOperatorResult({...result,action:"withdrawn"},row,"withdraw").action,"withdrawn");
});
test("dormant route, one mutation, fresh controls, no browser file or credential, no automatic retry",()=>{
 const read=p=>readFileSync(p,"utf8"),api=read("src/features/official-documents/lib/r25PublicationUiApi.ts"),gate=read("src/features/official-documents/pages/R25PublicationGate.tsx"),panel=read("src/features/official-documents/components/R25OperatorPanel.tsx"),layout=read("src/layouts/DashboardLayout.tsx"),router=read("src/routes/router.tsx");
 assert.match(router,/path: "school\/r25-publication", element: <R25PublicationGate role="school_admin" operator/);
 assert.match(layout,/canOpenR25Ui\(user,"school_admin"\)&&<NavLink className=\{navItem\} to="\/app\/school\/r25-publication"/);
 assert.match(gate,/operator&&role!=="school_admin"/);
 const fn=api.slice(api.indexOf("export async function executeR25OperatorAction"),api.indexOf("export function r25OperatorError"));
 assert.match(fn,/if\(!sameOperatorControls\(current,fresh\)\)/);
 assert.match(fn,/plan.kind==="edge"\?await request\(token,"\/functions\/v1\/schoolnet-r25-publication",plan.body/);
 assert.match(fn,/catch\{throw Error\("PUBLICATION_UNCONFIRMED"\);\}/);
 assert.doesNotMatch(fn,/p_actor|p_session|p_content|SERVICE_ROLE|storage\.from|localStorage|sessionStorage|retry|setInterval/);
 assert.match(panel,/running\.current=true/);assert.match(panel,/crypto\.randomUUID\(\)/);
 assert.match(panel,/Confirmer la décision/);assert.match(panel,/setTick\(v=>v\+1\)/);
});

test("revised operator controls and commands require matching approved case version",()=>{
 for(const revision of [2,50]){
  const e={...row,revision,caseVersion:3*revision},c={...ctl,revision,caseVersion:3*revision};
  assert.deepEqual(parseOperatorPage([e],e.schoolId,null),[e]);assert.deepEqual(parseOperatorControls(c,e),c);
  assert.equal(operatorCommand(e,c,"publish",id(7),"").body.caseVersion,3*revision);
  assert.deepEqual(filterOperatorEntries([e],"R"+revision),[e]);
  assert.throws(()=>parseOperatorControls(ctl,e));
  assert.throws(()=>parseOperatorControls({...c,caseVersion:3*revision+1},e));
  assert.throws(()=>operatorCommand({...e,caseVersion:3}, {...c,caseVersion:3},"publish",id(7),""));
  assert.deepEqual(parseOperatorPage([e,{...e,bindingId:id(99),revision:1,caseVersion:3}],e.schoolId,null),[e,{...e,bindingId:id(99),revision:1,caseVersion:3}]);
  assert.throws(()=>parseOperatorPage([e,{...e,bindingId:id(99)}],e.schoolId,null));
  const advanced={...e,mode:"advanced"},ac={...c,mode:"advanced",capabilities:caps("authorize")};
  assert.equal(operatorCommand(advanced,ac,"authorize",id(7),"").body.p_case_version,3*revision);
  const done={...c,status:"published",latestPendingId:id(8),publicationId:id(9),sha256:null,bytes:null,capabilities:caps("withdraw")};
  assert.equal(operatorCommand(e,done,"withdraw",id(7),"Motif vérifié").body.p_expected,id(9));
 }
});
