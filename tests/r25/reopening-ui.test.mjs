import test from "node:test";
import assert from "node:assert/strict";
import {revisionFixture} from "./revision-ui-fixture.mjs";
import {id} from "./pedagogical-ui-fixture.mjs";
import {parsePedRevision,parsePedDetail,attachPedRevision,pedCommand,parsePedMutation,canPreparePed} from "../../src/features/official-documents/lib/r25PedagogicalModel.ts";
import {pedPdfEntry} from "../../src/features/official-documents/lib/r25PublicationUiModel.ts";
function load(role,state,options={}){
 const f=revisionFixture(role,"approved",2,{...options,reopeningState:state}),r=parsePedRevision(f.raw,f.entry,null);
 return {f,d:attachPedRevision(parsePedDetail(f.detail,f.entry,r),r)};
}
test("only nominated approver can authorize exact eligible revision; terminal proof and reason required",()=>{
 for(const state of ["unbound","abandoned","withdrawn"]){
  const {d}=load("approver",state),a={kind:"approval_reopen",reason:"QA correction bulletin"},command=pedCommand(d,a,id(300));
  assert.equal(command.endpoint,"approval_reopen");assert.equal(command.body.p_version,6);assert.equal(command.body.p_digest,d.submittedDigest);
  assert.equal(command.body.p_binding,d.revision.reopening.bindingId);assert.equal(command.body.p_abandoned,d.revision.reopening.abandonedEventId);assert.equal(command.body.p_withdrawn,d.revision.reopening.withdrawnEventId);
  assert.throws(()=>pedCommand(d,{...a,reason:"x"},id(300)));
  assert.throws(()=>pedCommand(load("teacher",state).d,a,id(300)));
  const result={scopeId:d.scopeId,caseId:d.caseId,documentRevision:2,caseVersion:6,authorizationId:id(301),publicationState:state,replayed:false,specimenOnly:true};
  assert.doesNotThrow(()=>parsePedMutation(result,d,a));assert.throws(()=>parsePedMutation({...result,caseVersion:3},d,a));
 }
 for(const state of ["withdraw_required","abandon_required","blocked","authorized"])assert.throws(()=>pedCommand(load("approver",state).d,{kind:"approval_reopen",reason:"QA correction bulletin"},id(300)));
});
test("authorized approved revision requires exact historical proof; no PDF and no duplicate reopening",()=>{
 const {f,d}=load("approver","authorized");
 assert.equal(canPreparePed(d),true);assert.equal(pedPdfEntry(f.entry,d,null),null);
 const teacher=load("teacher","authorized",{changed:true}).d;
 assert.equal(pedCommand(teacher,{kind:"revision_submit",ack:true},id(300)).body.p_version,6);
 assert.throws(()=>parsePedDetail(f.detail,f.entry));
 for(const change of [x=>{x.reopening.history=[]},x=>{x.reopening.history[0].digest="f".repeat(64)},x=>{x.reopening.canReopen=true},x=>{x.reopening.withdrawnEventId=null}]){
  const x=structuredClone(f.raw);change(x);assert.throws(()=>parsePedRevision(x,f.entry,null));
 }
 const old=revisionFixture("approver","approved",2,{selected:1,reopeningState:"withdrawn"});assert.equal(parsePedRevision(old.raw,old.entry,1).reopening.canReopen,false);
 const last=revisionFixture("approver","approved",50,{reopeningState:"limit"});assert.equal(parsePedRevision(last.raw,last.entry,null).reopening.canReopen,false);
});
test("approved to draft needs matching immutable authorization in the chain",()=>{
 const f=revisionFixture("teacher","submitted",2);
 f.raw.events[2]={...f.raw.events[2],action:"approval_granted",toState:"approved",reason:null};
 f.raw.events[3].fromState="approved";
 const proof={authorizationId:id(210),revision:1,caseVersion:3,digest:f.raw.revisions[0].digest,reason:"QA correction autorisée",actorName:"Acteur fictif",createdAt:f.raw.events[2].createdAt,publicationState:"withdrawn"};
 f.raw.reopening={state:"not_approved",bindingId:null,abandonedEventId:null,withdrawnEventId:null,canReopen:false,history:[proof]};
 assert.equal(parsePedRevision(f.raw,f.entry,null).events[3].fromState,"approved");
 f.raw.reopening.history=[];assert.throws(()=>parsePedRevision(f.raw,f.entry,null));
});
