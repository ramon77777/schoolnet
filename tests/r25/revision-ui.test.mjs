import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {parsePedPage,parsePedDetail,parsePedRevision,attachPedRevision,canPreparePed,pedCommand,parsePedMutation,validRevisionReason} from "../../src/features/official-documents/lib/r25PedagogicalModel.ts";
import {revisionFixture} from "./revision-ui-fixture.mjs";
import {id} from "./pedagogical-ui-fixture.mjs";
const load=(...args)=>{const f=revisionFixture(...args);return attachPedRevision(parsePedDetail(f.detail,f.entry),parsePedRevision(f.raw,f.entry,null));};
test("exact revision, state chain, history and frozen preview",()=>{
 const f=revisionFixture("approver","submitted",2),r=parsePedRevision(f.raw,f.entry,null);
 assert.equal(r.caseVersion,5);assert.equal(r.documentRevision,2);assert.equal(r.canApprove,true);assert.equal(r.events.length,5);assert.equal(parsePedPage([f.entry],f.entry.schoolId,"approver",null)[0].caseVersion,5);
 const bad=[{...f.raw,schoolId:id(99)},{...f.raw,caseVersion:2},{...f.raw,selectedRevision:1},{...f.raw,events:f.raw.events.slice(1)},{...f.raw,revisions:[...f.raw.revisions].reverse()},{...f.raw,canPrepare:true},{...f.raw,canApprove:false}];
 for(const row of bad)assert.throws(()=>parsePedRevision(row,f.entry,null));
 const altered=structuredClone(f.raw);altered.events[2].reason="";assert.throws(()=>parsePedRevision(altered,f.entry,null));
 const old=revisionFixture("approver","submitted",2,{selected:1});assert.equal(parsePedRevision(old.raw,old.entry,1).canApprove,false);assert.throws(()=>attachPedRevision(parsePedDetail(old.detail,old.entry),parsePedRevision(old.raw,old.entry,1)));
 assert.equal(load("teacher","refused",1).revision.caseState,"refused");
});
test("preparation only after return/refusal; exact source and decision controls",()=>{
 const teacher=load("teacher","correction_requested",1,{changed:true}),approver=load("approver","submitted",2),key=id(99),action={kind:"revision_submit",ack:true};
 assert.equal(canPreparePed(teacher),true);assert.equal(canPreparePed(approver),false);
 assert.deepEqual(pedCommand(teacher,action,key),{endpoint:"revision_submit",body:{p_school:teacher.schoolId,p_scope:teacher.scopeId,p_case:teacher.caseId,p_version:3,p_key:key,p_previous_digest:teacher.submittedDigest,p_live_digest:teacher.liveDigest,p_ack_unknown:true}});
 assert.throws(()=>pedCommand(teacher,{...action,ack:false},key));assert.throws(()=>pedCommand(load("teacher","refused",1),action,key));
 assert.throws(()=>pedCommand(load("teacher","refused",50,{changed:true}),action,key));
 assert.throws(()=>pedCommand(teacher,{kind:"submit",ack:true},key));assert.throws(()=>pedCommand(approver,action,key));
 assert.equal(pedCommand(approver,{kind:"revision_approve"},key).body.p_revision,2);assert.throws(()=>pedCommand(approver,{kind:"approve"},key));
 assert.throws(()=>pedCommand(load("approver","submitted",2,{changed:true}),{kind:"revision_approve"},key));
 const decision={kind:"revision_decide",decision:"approval_refused",reason:"QA motif du refus"};
 assert.equal(pedCommand(approver,decision,key).body.p_action,"approval_refused");assert.throws(()=>pedCommand(teacher,decision,key));assert.throws(()=>pedCommand(approver,{...decision,reason:" x "},key));assert.equal(validRevisionReason("🎓".repeat(2000)),true);assert.equal(validRevisionReason("a".repeat(2001)),false);
 const response={caseId:teacher.caseId,scopeId:teacher.scopeId,state:"submitted",version:5,documentRevision:2,replayed:false,specimenOnly:true};assert.doesNotThrow(()=>parsePedMutation(response,teacher,action));assert.throws(()=>parsePedMutation({...response,documentRevision:1},teacher,action));
});
test("history is explicitly read-only, reread before decisions and release locked",()=>{
 const read=p=>readFileSync(p,"utf8"),api=read("src/features/official-documents/lib/r25PublicationUiApi.ts"),page=read("src/features/official-documents/pages/R25PedagogicalWorkspace.tsx");
 assert.match(api,/attachPedRevision\(parsePedDetail\(raw,entry,r\),r\)/);assert.match(api,/revision_reopen_read/);assert.match(api,/if\(!samePedDetail\(current,fresh\)\)/);assert.match(page,/detail&&selectedRevision===null&&<R25PedagogicalView/);assert.match(page,/selectedRevision!==null\|\|action/);
 assert.match(read("src/features/official-documents/lib/r25PublicationRelease.ts"),/SCHOOLNET_R25_RELEASED: boolean = false/);
});
