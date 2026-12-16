import test from "node:test";
import assert from "node:assert/strict";
import {id,councilDecision} from "../r25/pedagogical-ui-fixture.mjs";
import {appreciationAction,canPreparePed,pedCommand} from "../../src/features/official-documents/lib/r25PedagogicalModel.ts";
import {school,otherSchool,scenarios,resetTeacherFixture,teacherAudit,teacherPage,teacherDetail,teacherRevision,teacherAppreciation,teacherAction,simulateTeacherExternal} from "./teacher-state.mjs";
const row=()=>teacherPage(school.id,null)[0],key=()=>id(9999),sub=id(9);
const detail=()=>teacherDetail(row());
const execute=a=>teacherAction(row(),detail(),a,key());
const appreciation=(k,body)=>execute(appreciationAction(teacherAppreciation(row(),detail(),k,null),body));
const sign=()=>execute({kind:"visa",subjectId:sub,action:"signed"});
const propose=()=>execute({kind:"council",action:"proposed",decision:councilDecision,reason:null});
test("all scenarios pass exact real application parsers and preserve nominated scope",()=>{
 for(const scenario of scenarios){
  resetTeacherFixture(scenario);
  assert.deepEqual(teacherPage(otherSchool.id,null),[]);
  if(scenario==="expired"){assert.deepEqual(teacherPage(school.id,null),[]);continue;}
  const e=row(),d=detail();
  assert.equal(d.actorRole,"teacher");assert.equal(d.identity.canEdit,false);assert.equal(d.canApprove,false);
  if(d.revision?.documentRevision>1)assert.equal(teacherRevision(e,d,1).selectedRevision,1);
  if(["published","limit"].includes(scenario)){assert.equal(canPreparePed(d),false);assert.throws(()=>teacherAppreciation(e,d,null,null));}
  else{
   const page=teacherAppreciation(e,d,sub,null);assert.equal(page.history.length,20);
   const old=teacherAppreciation(e,d,sub,page.nextBefore);assert.equal(old.history.length,1);assert.equal(page.history.at(-1).previousId,old.history[0].eventId);
  }
 }
});
test("draft lifecycle: distinct approvals, zero score, invalidated controls and frozen original",()=>{
 resetTeacherFixture("draft");const e=row();
 assert.equal(detail().subjects[0].averageOn20,0);
 const stale=detail(),a=appreciationAction(teacherAppreciation(e,stale,sub,null),"QA version corrigée");
 teacherAction(e,stale,a,key());assert.throws(()=>teacherAction(e,stale,a,key()));
 sign();execute({kind:"visa",subjectId:sub,action:"revoked"});sign();propose();simulateTeacherExternal("confirm");
 assert.equal(detail().canSubmit,true);appreciation(sub,"QA appréciation à revalider");
 assert.equal(detail().subjects[0].visaState,"stale");assert.equal(detail().council.state,"stale");assert.equal(detail().canSubmit,false);
 sign();simulateTeacherExternal("return");propose();simulateTeacherExternal("confirm");
 assert.equal(detail().requiresAttendanceAck,true);
 assert.throws(()=>pedCommand(detail(),{kind:"submit",ack:false},key()));
 execute({kind:"submit",ack:true});const d=teacherDetail(e);assert.equal(d.caseVersion,2);assert.equal(d.caseState,"submitted");assert.equal(canPreparePed(d),false);
 assert.equal(d.preview.averageOn20,0);assert.equal(d.preview.comments[0].body,"QA appréciation à revalider");
 assert.throws(()=>execute({kind:"approve"}));
});
test("correction, refusal and reopening require a real change and preserve prior snapshots",()=>{
 for(const scenario of ["correction","refusal","reopened"]){
  resetTeacherFixture(scenario);const old=teacherAudit().case;
  assert.equal(detail().revision.canResubmit,false);
  assert.throws(()=>execute({kind:"revision_submit",ack:true}));
  appreciation(null,"QA correction de la synthèse");assert.equal(detail().council.state,"stale");assert.equal(detail().revision.canResubmit,false);
  simulateTeacherExternal("return");propose();simulateTeacherExternal("confirm");
  assert.equal(detail().revision.canResubmit,true);
  execute({kind:"revision_submit",ack:true});const d=detail(),c=teacherAudit().case;
  assert.equal(d.revision.documentRevision,old.revision+1);assert.equal(d.caseState,"submitted");assert.equal(canPreparePed(d),false);
  assert.deepEqual(c.snapshots.slice(0,old.revision),old.snapshots);assert.deepEqual(c.events.slice(0,old.events.length),old.events);
  assert.deepEqual(c.reopening.history,old.reopening.history);
  assert.equal(teacherRevision(row(),d,old.revision).frozenPreview.comments[1].body,old.snapshots.at(-1).comments[1].body);
 }
});
test("concurrent appreciation cannot be silently overwritten",()=>{
 resetTeacherFixture("stale");const e=row(),d=detail(),a=appreciationAction(teacherAppreciation(e,d,sub,null),"QA saisie obsolète");
 simulateTeacherExternal("concurrent");assert.throws(()=>teacherAction(e,d,a,key()));assert.deepEqual(teacherAudit().writes,[]);
 assert.equal(teacherAppreciation(e,detail(),sub,null).current.body,"Modification concurrente fictive");
});
