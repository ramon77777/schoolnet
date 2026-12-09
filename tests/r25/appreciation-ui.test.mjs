import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {parsePedDetail,parsePedAppreciationPage,sameAppreciationHead,appreciationAction,validAppreciationText,pedCommand,parsePedMutation} from "../../src/features/official-documents/lib/r25PedagogicalModel.ts";
import {id,date,entry,rawDetail} from "./pedagogical-ui-fixture.mjs";
const sub=id(9),base={schoolId:id(1),scopeId:id(6),subjectId:sub,specimenOnly:true,canWrite:true};
const event=(n,previous,body="Appréciation fictive")=>({eventId:id(n),previousId:previous===null?null:id(previous),body,createdAt:date});
const original=event(10,null),current=event(11,10,"Nouvelle version fictive");
const raw={...base,current,history:[current,original],nextBefore:null};
const parse=(r=raw,before=null)=>parsePedAppreciationPage(r,base.schoolId,base.scopeId,sub,before);
const detail=(role="teacher",options={})=>parsePedDetail(rawDetail(role,options),entry(role,options.state??null));
test("exact school, scope, subject and append-only history",()=>{
 assert.deepEqual(parse(),raw);
 for(const altered of [{...raw,schoolId:id(99)},{...raw,scopeId:id(99)},{...raw,subjectId:null},{...raw,specimenOnly:false},{...raw,privateEvidence:"forbidden"},{...raw,history:[original,current]},{...raw,history:[current,current]},{...raw,history:[current]},{...raw,current:null},{...raw,nextBefore:current.eventId}])assert.throws(()=>parse(altered));
 assert.deepEqual(parse({...base,current:null,history:[],nextBefore:null}).history,[]);
 assert.equal(sameAppreciationHead(parse(),parse({...raw,canWrite:false})),false);
});
test("bounded pagination, stable current head, wrong cursor rejected",()=>{
 const history=Array.from({length:21},(_,i)=>event(50-i,i===20?null:49-i,"Version "+i)),head=history[0],first={...base,current:head,history:history.slice(0,20),nextBefore:history[19].eventId};
 const a=parse(first),b=parse({...base,current:head,history:history.slice(20),nextBefore:null},a.nextBefore);
 assert.equal(a.history.length,20);assert.equal(b.history.length,1);assert.equal(a.history[19].previousId,b.history[0].eventId);assert.ok(sameAppreciationHead(a,b));
 assert.throws(()=>parse({...first,history}));assert.throws(()=>parse({...first,nextBefore:history[0].eventId}));
 assert.throws(()=>parse({...base,current:head,history:[head],nextBefore:null},head.eventId));
 assert.throws(()=>parse({...base,current:head,history:history.slice(20),nextBefore:history[20].eventId},a.nextBefore));
});
test("text limit is Unicode-aware, not a UTF16 limit; blank and unchanged denied",()=>{
 assert.ok(validAppreciationText("a".repeat(1000)));assert.ok(validAppreciationText("🎓".repeat(1000)));
 for(const v of [""," \t\n","a".repeat(1001),"🎓".repeat(1001),String.fromCharCode(0),String.fromCharCode(0xd800)])assert.equal(validAppreciationText(v),false);
 assert.throws(()=>appreciationAction(parse(),current.body));assert.throws(()=>appreciationAction(parse({...raw,canWrite:false}),"Différent"));
 const a=appreciationAction(parse(),"  Texte révisé  ");assert.equal(a.body,"Texte révisé");assert.equal(a.previousBody,current.body);assert.equal(a.expected,current.eventId);
 const long=rawDetail("teacher",{ready:true});long.subjects[0].appreciation="🎓".repeat(1000);long.preview.comments[0].body=long.subjects[0].appreciation;assert.equal(parsePedDetail(long,entry()).preview.comments[0].body,long.subjects[0].appreciation);
});
test("commands use exact subject and expected head; frozen and wrong role rejected",()=>{
 const a=appreciationAction(parse(),"Version suivante");
 const d=detail();
 assert.deepEqual(pedCommand(d,a,id(99)),{endpoint:"appreciation_write",body:{p_school:base.schoolId,p_scope:base.scopeId,p_subject:sub,p_expected:current.eventId,p_body:a.body}});
 assert.throws(()=>pedCommand(d,{...a,subjectId:id(99)},id(99)));assert.throws(()=>pedCommand(detail("approver"),a,id(99)));assert.throws(()=>pedCommand(detail("teacher",{state:"submitted"}),a,id(99)));
 assert.throws(()=>pedCommand(d,{...a,expected:null},id(99)));
 const general=parsePedAppreciationPage({...base,subjectId:null,current:null,history:[],nextBefore:null},base.schoolId,base.scopeId,null,null);
 const create=appreciationAction(general,"Synthèse générale");assert.equal(pedCommand(d,create,id(99)).body.p_subject,null);assert.equal(pedCommand(d,create,id(99)).body.p_expected,null);
 const result={scopeId:base.scopeId,subjectId:sub,eventId:id(12),specimenOnly:true};
 assert.doesNotThrow(()=>parsePedMutation(result,d,a));assert.throws(()=>parsePedMutation({...result,subjectId:null},d,a));assert.throws(()=>parsePedMutation({...result,eventId:current.eventId},d,a));
});
test("no legacy write path, exact fresh read, original session and explicit confirmation",()=>{
 const read=p=>readFileSync(p,"utf8"),api=read("src/features/official-documents/lib/r25PublicationUiApi.ts"),page=read("src/features/official-documents/pages/R25PedagogicalWorkspace.tsx"),views=read("src/features/official-documents/components/R25PedagogicalViews.tsx"),editor=read("src/features/official-documents/components/R25AppreciationEditor.tsx");
 assert.match(api,/if\(!samePedDetail\(current,fresh\)\)/);assert.match(api,/head\.current\?\.eventId\?\?null\)!==action\.expected/);assert.match(api,/head\.current\?\.body\?\?null\)!==action\.previousBody/);assert.doesNotMatch(api,/schoolnet_bulletin_save_draft/);
 assert.match(page,/disabled=\{disabled\|\|!confirmed\}/);assert.match(page,/Nouvelle version/);
 assert.match(views,/\{!frozen&&<>/);assert.match(views,/d\.actorRole==="teacher"&&renderAppreciation/);
 assert.match(editor,/active\.current\?\.abort\(\)/);assert.match(editor,/sameAppreciationHead/);assert.doesNotMatch(editor,/localStorage|sessionStorage|service_role/);
});
