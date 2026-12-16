import test from "node:test";
import assert from "node:assert/strict";
import {accounts,resetFamilyFixture,familyViewer,familyList,familyDownload,familyAudit,simulateFamilyExternal,pdfBytes} from "./family-state.mjs";
const signal=()=>new AbortController().signal;
const list=(actor="parent")=>familyList(accounts[actor],accounts[actor].role,signal());
const download=(actor,doc,s=signal())=>familyDownload(accounts[actor],accounts[actor].role,doc,s);
const revisions=docs=>docs.map(d=>[d.studentName,d.revision]);
const a=docs=>docs.find(d=>d.studentName.endsWith(" A"));
const expected=(key,revision)=>["Élève fictif "+key,revision];
const wait=async()=>{for(let i=0;i<100;i++){if(familyAudit().waiting)return;await new Promise(r=>setTimeout(r,5));}throw Error("Fixture did not enter hold");};
test("per-child role and publication authorization; exact bytes and unrelated account denied",async()=>{
 resetFamilyFixture("lifecycle");const parent=await list();
 assert.deepEqual(revisions(parent),[expected("A",1),expected("B",2)]);
 assert.deepEqual(revisions(await list("student")),[expected("A",1)]);
 assert.deepEqual(revisions(await list("sibling")),[expected("B",2)]);
 for(const who of ["unrelated","otherStudent"])assert.deepEqual(await list(who),[]);
 assert.equal(familyViewer(accounts.parent,"student"),false);assert.equal(familyViewer(accounts.demo,"parent"),false);
 assert.deepEqual(new Uint8Array(await (await download("parent",a(parent))).arrayBuffer()),pdfBytes("A",1));
 await assert.rejects(download("student",parent[1]));await assert.rejects(download("unrelated",a(parent)));
});
test("withdrawal and republication never carry over prior family grants",async()=>{
 resetFamilyFixture("lifecycle");const old=a(await list());
 simulateFamilyExternal("withdraw-R1");await assert.rejects(download("parent",old));
 simulateFamilyExternal("publish-R2");assert.deepEqual(revisions(await list()),[expected("B",2)]);assert.deepEqual(await list("student"),[]);
 simulateFamilyExternal("grant-parent-R2");assert.equal(a(await list()).revision,2);assert.deepEqual(await list("student"),[]);
 simulateFamilyExternal("grant-student-R2");assert.equal(a(await list("student")).revision,2);
 simulateFamilyExternal("revoke-parent-R2");assert.equal(a(await list()),undefined);assert.equal(a(await list("student")).revision,2);
 simulateFamilyExternal("withdraw-R2");simulateFamilyExternal("publish-R3");assert.deepEqual(await list("student"),[]);
 simulateFamilyExternal("grant-parent-R3");simulateFamilyExternal("grant-student-R3");assert.equal(a(await list()).revision,3);
 await assert.rejects(download("student",old));assert.deepEqual(new Uint8Array(await(await download("student",a(await list("student")))).arrayBuffer()),pdfBytes("A",3));
});
test("empty, expired, suspended, broken link and invalid list fail closed",async()=>{
 for(const scenario of ["empty","expired","suspended"]){resetFamilyFixture(scenario);assert.deepEqual(await list(),[]);assert.deepEqual(await list("student"),[]);}
 resetFamilyFixture("broken-link");assert.deepEqual(await list(),[]);assert.equal((await list("student")).length,1);
 resetFamilyFixture("invalid-list");await assert.rejects(list());
 resetFamilyFixture("limit");assert.deepEqual(revisions(await list()),[expected("A",50)]);assert.deepEqual(new Uint8Array(await(await download("parent",a(await list()))).arrayBuffer()),pdfBytes("A",50));
});
test("invalid bytes, changed proof, revocation and cancellation during read produce no delivery",async()=>{
 for(const scenario of ["corrupt","changed-proof"]){resetFamilyFixture(scenario);await assert.rejects(download("parent",a(await list())));assert.equal(familyAudit().delivered.length,0);}
 resetFamilyFixture("race");const race=download("parent",a(await list()));const denied=assert.rejects(race);await wait();simulateFamilyExternal("race-revoke");await denied;
 assert.equal(familyAudit().delivered.length,0);assert.equal(a(await list()),undefined);assert.equal(a(await list("student")).revision,1);
 resetFamilyFixture("session-switch");const c=new AbortController(),pending=download("parent",a(await list()),c.signal),aborted=assert.rejects(pending,/SESSION_CHANGED/);
 await wait();c.abort();await aborted;assert.equal(familyAudit().delivered.length,0);assert.equal(familyAudit().waiting,false);
});
