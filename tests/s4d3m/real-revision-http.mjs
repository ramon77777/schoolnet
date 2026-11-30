import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {spawnSync} from "node:child_process";
import {randomUUID} from "node:crypto";

/**
 * Runs AFTER tests/s4d3l/real-ui-lab-http.mjs on the SAME disposable
 * Supabase. That existing test leaves A3 in draft and revokes the A approver.
 * No hosted database, token logging, raw scores or real student identities.
 */
const raw=readFileSync(new URL("../s4d3l/.lab-credentials.local",import.meta.url),"utf8");
const creds=JSON.parse(raw);
const env=readFileSync(new URL("../../.env.s4d3l.local",import.meta.url),"utf8");
const API=env.match(/^VITE_SUPABASE_URL=(.+)$/m)?.[1];
const ANON=env.match(/^VITE_SUPABASE_ANON_KEY=(.+)$/m)?.[1];
assert.equal(API,"http://127.0.0.1:55421");
assert.ok(ANON);
const DB="supabase_db_schoolnet_s4c3c35_full_auth_http_ci";
const SCHOOL="00000000-0000-4000-8000-000000000010";
const CLS="00000000-0000-4000-8000-000000000030";
const PERIOD="00000000-0000-4000-8000-000000000040";
const EVAL="00000000-0000-4000-8000-0000000000b0";

function db(sql,expectFailure=false) {
 const r=spawnSync("docker",[
  "exec","-i",DB,"psql","-At","-X","-U","postgres","-d","postgres",
  "-v","ON_ERROR_STOP=1","-c",sql,
 ],{encoding:"utf8",timeout:20_000});
 if(expectFailure){assert.notEqual(r.status,0,"Immutability trigger must reject SQL write");return;}
 assert.equal(r.status,0,"Isolated Docker SQL assertion failed");
 return r.stdout.trim();
}
async function http(token,name,body) {
 const response=await fetch(API+"/rest/v1/rpc/"+name,{
  method:"POST",
  headers:{apikey:ANON,Authorization:"Bearer "+token,
    "Content-Type":"application/json"},
  body:JSON.stringify(body),signal:AbortSignal.timeout(20_000),
 });
 return {status:response.status,data:await response.json().catch(()=>null)};
}
async function login({email,password}) {
 const r=await fetch(API+"/auth/v1/token?grant_type=password",{
  method:"POST",headers:{apikey:ANON,"Content-Type":"application/json"},
  body:JSON.stringify({email,password}),signal:AbortSignal.timeout(20_000),
 });
 const data=await r.json();
 assert.equal(r.status,200,"Isolated GoTrue login failed");
 return {jwt:data.access_token,id:data.user.id};
}
function ok(r) {
 assert.ok(r.status>=200 && r.status<300,
  "Expected local 2xx; got HTTP "+r.status+" / "+String(r.data?.code??""));
 return r.data;
}
function denied(r) {
 assert.ok([400,401,403,404,409,422].includes(r.status),
  "Expected 4xx but got "+r.status);
}
const readGeneral=token=>http(token,"schoolnet_school_official_general_averages",{
 p_school_id:SCHOOL,p_class_id:CLS,p_period_id:PERIOD,
});
const readCase=(token,id)=>http(token,"schoolnet_bulletin_v2_prototype_case_for_student",{
 p_school_id:SCHOOL,p_class_id:CLS,p_period_id:PERIOD,p_student_id:id,
});
const transition=(token,id,action,version,reason=null)=>
 http(token,"schoolnet_bulletin_v2_prototype_transition",{
  p_case_id:id,p_action:action,p_expected_version:version,
  p_idempotency_key:randomUUID(),p_reason:reason,
 });
const restart=(token,id,version,key)=>http(token,
 "schoolnet_bulletin_v2_prototype_restart_revision",{
  p_case_id:id,p_expected_version:version,p_idempotency_key:key,
 });

test("S4-D.5: REAL disposable JWT revision, source correction, full reapproval, immutable audit",async t=>{
 const requester=await login(creds.requester);
 const decider=await login(creds.decisionMaker);
 // The baseline S4-D.3l test intentionally revoked the decider at the end.
 await t.test("live revocation blocks restart and no one can restart a draft",async()=>{
  const roster=ok(await readGeneral(requester.jwt));
  assert.ok(roster.students.some(s=>s.studentName.includes("A3") && s.averageOn20===0));
  const a3=roster.students.find(s=>s.studentName.includes("A3"));
  const caseRow=ok(await readCase(requester.jwt,a3.studentId)).case;
  assert.equal(caseRow.state,"draft");
  assert.equal(caseRow.version,1);
  denied(await restart(requester.jwt,caseRow.caseId,1,randomUUID()));
  denied(await restart(decider.jwt,caseRow.caseId,1,randomUUID()));
 });
 db("UPDATE public.schoolnet_school_memberships SET status='active',revoked_at=NULL"+
  " WHERE school_id='"+SCHOOL+"' AND user_id='"+decider.id+"'"+
  " AND member_role='school_admin'");
 const row=ok(await readGeneral(requester.jwt)).students.find(s=>s.studentName.includes("A3"));
 assert.ok(row);
 const studentId=row.studentId;
 const caseId=ok(await readCase(requester.jwt,studentId)).case.caseId;
 await t.test("maker submits, independent checker requests a documented correction",async()=>{
  const submitted=ok(await transition(requester.jwt,caseId,"review_submitted",1));
  assert.equal(submitted.state,"submitted");assert.equal(submitted.version,2);
  denied(await transition(requester.jwt,caseId,"approval_granted",2));
  const correction=ok(await transition(decider.jwt,caseId,"correction_requested",2,
   "Revoir le contrôle fictif de cette période"));
  assert.equal(correction.state,"correction_requested");
  assert.equal(correction.version,3);
  const state=ok(await readCase(requester.jwt,studentId)).case;
  assert.equal(state.audit.length,3);
  assert.equal(state.audit[2].action,"correction_requested");
  assert.match(state.audit[2].reason,/Revoir le contrôle/);
 });
 await t.test("unchanged source cannot invent a new document revision",async()=>{
  const noChange=await restart(requester.jwt,caseId,3,randomUUID());
  denied(noChange);
  assert.equal(noChange.status,422);
  assert.equal(db("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_snapshots"+
   " WHERE student_id='"+studentId+"'"),"1");
  assert.equal(db("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_events"+
   " WHERE case_id='"+caseId+"'"),"3");
 });
 await t.test("only local published FICTIONAL score changes the fresh server projection",async()=>{
  const changed=db("WITH changed AS (UPDATE public.assessment_submissions"+
   " SET score=12 WHERE student_id='"+studentId+"'"+
   " AND assessment_id='"+EVAL+"' AND status='published' AND score=0"+
   " RETURNING 1) SELECT count(*) FROM changed");
  assert.equal(changed,"1");
  const roster=ok(await readGeneral(requester.jwt));
  const current=roster.students.find(s=>s.studentId===studentId);
  assert.equal(current.state,"ready");
  assert.ok(current.averageOn20>0);
 });
 const key=randomUUID();
 await t.test("server creates a NEW snapshot and draft without carrying prior decisions",async()=>{
  const result=ok(await restart(requester.jwt,caseId,3,key));
  assert.equal(result.replayed,false);
  assert.equal(result.version,4);
  assert.equal(result.state,"draft");
  assert.equal(result.documentRevision,2);
  const caseRead=ok(await readCase(requester.jwt,studentId)).case;
  assert.equal(caseRead.state,"draft");
  assert.equal(caseRead.version,4);
  assert.equal(caseRead.requesterId,null);
  assert.equal(caseRead.approverId,null);
  assert.equal(caseRead.publicationAuthorizerId,null);
  assert.deepEqual(caseRead.audit.map(e=>e.action),[
   "case_opened","review_submitted","correction_requested","revision_started"]);
  assert.equal(db("SELECT document_revision FROM schoolnet_private.school_bulletin_v2_cases"+
   " WHERE id='"+caseId+"'"),"2");
  const snapshots=db("SELECT document_revision::text||':'||source_digest"+
   " FROM schoolnet_private.school_bulletin_v2_snapshots"+
   " WHERE student_id='"+studentId+"' ORDER BY document_revision").split("\n");
  assert.equal(snapshots.length,2);
  assert.match(snapshots[0],/^1:[0-9a-f]{64}$/);
  assert.match(snapshots[1],/^2:[0-9a-f]{64}$/);
  assert.notEqual(snapshots[0].slice(2),snapshots[1].slice(2));
 });
 await t.test("idempotency, stale version and immutable historical snapshot",async()=>{
  const replay=ok(await restart(requester.jwt,caseId,3,key));
  assert.equal(replay.replayed,true);
  assert.equal(replay.version,4);
  assert.equal(replay.documentRevision,2);
  denied(await restart(decider.jwt,caseId,3,key));
  const stale=await restart(requester.jwt,caseId,3,randomUUID());
  denied(stale);assert.equal(stale.status,409);
  denied(await restart(requester.jwt,caseId,4,randomUUID()));
  db("UPDATE schoolnet_private.school_bulletin_v2_snapshots"+
   " SET source_projection='{}'::jsonb"+
   " WHERE student_id='"+studentId+"' AND document_revision=1",true);
  assert.equal(db("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_snapshots"+
   " WHERE student_id='"+studentId+"'"),"2");
 });
 await t.test("new version needs a FRESH submission and another actor approval",async()=>{
  const submitted=ok(await transition(requester.jwt,caseId,"review_submitted",4));
  assert.equal(submitted.version,5);
  denied(await transition(requester.jwt,caseId,"approval_granted",5));
  const approved=ok(await transition(decider.jwt,caseId,"approval_granted",5));
  assert.equal(approved.version,6);
  assert.equal(approved.state,"approved");
  const authorized=ok(await transition(decider.jwt,caseId,"publication_authorized",6));
  assert.equal(authorized.version,7);
  assert.equal(authorized.state,"authorized_for_publication");
  denied(await restart(requester.jwt,caseId,7,randomUUID()));
  const fromDb=ok(await readCase(requester.jwt,studentId)).case;
  assert.equal(fromDb.audit.length,7);
  assert.equal(fromDb.audit[4].action,"review_submitted");
  assert.equal(fromDb.audit[5].action,"approval_granted");
  assert.equal(fromDb.audit[6].action,"publication_authorized");
  assert.equal(db("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_publications"),"0");
  assert.equal(db("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_cases"+
   " WHERE state='published'"),"0");
 });
 await t.test("revoking submit mandate even blocks old idempotency replay",async()=>{
  db("UPDATE schoolnet_private.school_bulletin_v2_grants SET revoked_at=now()"+
   " WHERE school_id='"+SCHOOL+"' AND user_id='"+requester.id+"'"+
   " AND capability='submit'");
  denied(await restart(requester.jwt,caseId,3,key));
  assert.equal(db("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_events"+
   " WHERE case_id='"+caseId+"'"),"7");
 });
});
