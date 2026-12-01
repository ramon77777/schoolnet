import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {randomUUID} from "node:crypto";
const credentials=JSON.parse(readFileSync(new URL("../s4d3l/.lab-credentials.local",import.meta.url),"utf8"));
const env=readFileSync(new URL("../../.env.s4d3l.local",import.meta.url),"utf8");
const api=env.match(/^VITE_SUPABASE_URL=(.+)$/m)?.[1],anon=env.match(/^VITE_SUPABASE_ANON_KEY=(.+)$/m)?.[1];
assert.equal(api,"http://127.0.0.1:55421");assert.ok(anon);assert.match(env,/^VITE_SCHOOLNET_S4G4B_LAB=1$/m);
const scope={p_school_id:"00000000-0000-4000-8000-000000000010",p_class_id:"00000000-0000-4000-8000-000000000030",p_period_id:"00000000-0000-4000-8000-000000000040"};
const math="00000000-0000-4000-8000-000000000050",fr="00000000-0000-4000-8000-000000000051";
async function http(path,token,body){
 const r=await fetch(api+path,{method:"POST",headers:{apikey:anon,Authorization:"Bearer "+token,"Content-Type":"application/json",Origin:"http://localhost:5174"},body:JSON.stringify(body),signal:AbortSignal.timeout(20000)});
 return {status:r.status,data:await r.json().catch(()=>null)};
}
function ok(r){assert.ok(r.status>=200&&r.status<300,"Expected 2xx, got "+r.status+" "+String(r.data?.code??"")+" "+String(r.data?.message??""));return r.data;}
function deny(r){assert.ok([400,401,403,404,409,422].includes(r.status),"Expected denial, got "+r.status);}
async function login(name){const d=ok(await http("/auth/v1/token?grant_type=password",anon,credentials[name]));assert.ok(d.access_token&&d.user?.id);return {id:d.user.id,jwt:d.access_token};}
const rpc=(u,n,b)=>http("/rest/v1/rpc/"+n,u.jwt,b);
test("S4-G.4-B: genuine local JWT submission, correction, resubmission and separated approval",async t=>{
 const [teacher,admin,decider,parent,student,other]=await Promise.all(["teacher","requester","decisionMaker","parent","studentA1","teacherB"].map(login));
 const args={...scope,p_student_id:student.id};
 const read=u=>rpc(u,"schoolnet_bulletin_v2_prototype_pedagogical_case",args);
 const submit=(u,key=randomUUID())=>rpc(u,"schoolnet_bulletin_v2_prototype_principal_submit",{...args,p_idempotency_key:key});
 const save=(u,subject,expected,body)=>rpc(u,"schoolnet_bulletin_save_draft",{...args,p_subject_id:subject,p_expected_id:expected,p_body:body});
 let cid,firstMath,firstSnapshot;
 const decide=(u,action,version,reason=null)=>rpc(u,"schoolnet_bulletin_v2_prototype_pedagogical_decide",{p_case_id:cid,p_action:action,p_expected_version:version,p_idempotency_key:randomUUID(),p_reason:reason});
 const resubmit=(u,version)=>rpc(u,"schoolnet_bulletin_v2_prototype_principal_resubmit",{p_case_id:cid,p_expected_version:version,p_idempotency_key:randomUUID()});
 await t.test("live role and class authorization",async()=>{
  const a=ok(await read(admin));assert.equal(a.case,null);assert.equal(a.canSubmit,false);assert.equal(a.canDecide,false);
  const p=ok(await read(teacher));assert.equal(p.canSubmit,true);assert.equal(p.canDecide,false);
  deny(await read(parent));deny(await read(student));deny(await read(other));deny(await submit(admin));deny(await submit(teacher));
 });
 await t.test("teacher saves own complete contributions",async()=>{
  firstMath=ok(await save(teacher,math,null,"Excellent travail fictif")).id;
  ok(await save(teacher,fr,null,"Bon travail fictif"));ok(await save(teacher,null,null,"Synthèse initiale fictive"));
  deny(await save(admin,math,firstMath,"Interdit"));
 });
 await t.test("principal submits exactly one immutable revision",async()=>{
  const key=randomUUID(),r=ok(await submit(teacher,key));cid=r.caseId;assert.equal(r.version,2);
  assert.equal(ok(await submit(teacher,key)).replayed,true);
  const v=ok(await read(decider));assert.equal(v.case.documentRevision,1);assert.equal(v.case.state,"submitted");assert.equal(v.canDecide,true);
  firstSnapshot=v.case.snapshot;
  assert.equal(firstSnapshot.comments.length,3);assert.equal("sourceEvidenceDigest" in firstSnapshot,false);
  deny(await decide(teacher,"approval_granted",2));deny(await decide(admin,"approval_granted",2));deny(await decide(decider,"correction_requested",2,null));
 });
 await t.test("separate reviewer requests a motivated correction",async()=>{
  const r=ok(await decide(decider,"correction_requested",2,"Préciser l'appréciation fictive"));assert.equal(r.version,3);
  const readback=ok(await read(teacher));assert.equal(readback.case.state,"correction_requested");
  assert.deepEqual(readback.case.snapshot,firstSnapshot);assert.equal(readback.case.history.at(-1).reason,"Préciser l'appréciation fictive");
  assert.equal((await resubmit(teacher,3)).status,422);
 });
 await t.test("new appreciation becomes a new submitted revision",async()=>{
  ok(await save(teacher,math,firstMath,"Excellent travail fictif, précision ajoutée"));
  assert.deepEqual(ok(await read(admin)).case.snapshot,firstSnapshot);
  deny(await resubmit(admin,3));
  const r=ok(await resubmit(teacher,3));assert.equal(r.caseId,cid);assert.equal(r.version,5);
  const v=ok(await read(decider));assert.equal(v.case.documentRevision,2);assert.equal(v.case.history.length,5);
  assert.ok(v.case.snapshot.comments.some(c=>c.body==="Excellent travail fictif, précision ajoutée"));
  deny(await decide(decider,"approval_granted",2));
 });
 await t.test("approval is separate and cannot activate publication",async()=>{
  const r=ok(await decide(decider,"approval_granted",5));assert.equal(r.state,"approved");assert.equal(r.version,6);
  const v=ok(await read(admin));assert.equal(v.case.documentRevision,2);assert.equal(v.case.state,"approved");assert.equal(v.case.history.length,6);
  deny(await decide(decider,"publication_authorized",6));deny(await read(parent));deny(await read(student));
  deny(await rpc(decider,"schoolnet_bulletin_v2_prototype_transition",{p_case_id:cid,p_action:"publication_authorized",p_expected_version:6,p_idempotency_key:randomUUID(),p_reason:null}));
 });
});
