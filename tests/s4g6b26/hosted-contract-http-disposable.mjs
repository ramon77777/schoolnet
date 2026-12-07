// CI-only compatibility QA with genuine local GoTrue sessions and actual prior migrations.
// No hosted URL, keys, user records, or claim simulation. The real bounded pilot
// guards retain their semantics with new fictitious identifiers in the disposable DB.
import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {spawnSync} from "node:child_process";
import {randomUUID,randomBytes} from "node:crypto";
import {resolve} from "node:path";
import {createClient} from "@supabase/supabase-js";

assert.equal(process.env.CI,"true");
const API="http://127.0.0.1:55421",container="supabase_db_schoolnet_s4c3c35_full_auth_http_ci";
const cwd=resolve("tests/s4c3c35-supabase-ci");
function run(cmd,args,opts={}){
 const r=spawnSync(cmd,args,{encoding:"utf8",timeout:60000,maxBuffer:8_000_000,...opts});
 assert.equal(r.status,0,"Disposable command failed: "+cmd+" "+String(r.stderr??"").slice(0,1600));
 return r.stdout.trim();
}
const status=Object.fromEntries(run("supabase",["status","-o","env"],{cwd}).split(/\r?\n/).map(l=>l.match(/^([A-Z_]+)="?([^"]*)"?$/)).filter(Boolean).map(m=>[m[1],m[2]]));
assert.equal(status.API_URL,API);assert.ok(status.ANON_KEY&&status.SERVICE_ROLE_KEY);
assert.ok(run("docker",["ps","--format","{{.Names}}"]).split(/\r?\n/).includes(container));
const db=sql=>run("docker",["exec","-i",container,"psql","-X","-qAt","-U","postgres","-d","postgres","-v","ON_ERROR_STOP=1"],{input:sql});
assert.equal(db("SELECT CASE WHEN to_regclass('public.profiles') IS NULL AND to_regnamespace('schoolnet_private') IS NULL AND (SELECT count(*) FROM auth.users)=0 THEN 'PRISTINE' ELSE 'NOT_PRISTINE' END;"),"PRISTINE");
const service=createClient(API,status.SERVICE_ROLE_KEY,{auth:{persistSession:false,autoRefreshToken:false}});
async function user(){
 const email="qa-"+randomUUID()+"@example.test",password=randomBytes(24).toString("hex");
 const created=await service.auth.admin.createUser({email,password,email_confirm:true});
 assert.ok(!created.error&&created.data.user,"create disposable user");
 const client=createClient(API,status.ANON_KEY,{auth:{persistSession:false,autoRefreshToken:false}});
 const login=await client.auth.signInWithPassword({email,password});
 assert.ok(!login.error&&login.data.session,"genuine local login");
 return {id:created.data.user.id,token:login.data.session.access_token,client};
}
const read=p=>readFileSync(p,"utf8");
const migration=p=>read("supabase/migrations/"+p);
const slice=(s,a,b)=>{const i=s.indexOf(a),j=s.indexOf(b,i+a.length);assert.ok(i>=0&&j>i,"Missing fixture source boundary: "+a);return s.slice(i,j);};
function fn(s,name){
 const match=new RegExp("CREATE (?:OR REPLACE )?FUNCTION "+name.replaceAll(".","\\.")+"\\(").exec(s);
 assert.ok(match,name);
 const tail=s.slice(match.index),m=/\bAS\s+(\$[a-zA-Z_0-9]*\$)/i.exec(tail);
 assert.ok(m,name+" body");
 const end=tail.indexOf(m[1]+";",m.index+m[0].length);assert.ok(end>0,name+" end");
 return tail.slice(0,end+m[1].length+1)+"\n";
}
const q=s=>"'"+String(s).replaceAll("'","''")+"'";
const candidate=name=>read("supabase/proposals/"+name+"_CANDIDATE_ONLY.sql");
const old=migration("20261201155247_schoolnet_v8_s4g6a_hosted_pedagogical_pilot.sql");
const drafts=migration("20261201130823_schoolnet_v8_s4g4a_pedagogical_bulletin_drafts.sql");
const principals=migration("20261201121434_schoolnet_v8_s4g1_class_principal_mandate.sql");
const visas=migration("20261204142814_schoolnet_v8_s4g6b22_subject_visa.sql");
const council=migration("20261204143502_schoolnet_v8_s4g6b23_council_decisions.sql");
const identity=migration("20261204154224_schoolnet_v8_s4g6b24_identity_attendance.sql");
const professional=migration("20261207075505_schoolnet_v8_s4g6b25_professional_pdf.sql");
const core=read("supabase/proposals/s4c3c3_official_curriculum_and_general_average_kernel.sql");
const enrollment=read("tests/s4g6b26/enrollment-bridge-fixtures.sql");
const rpcNames={rules:"schoolnet_bulletin_v2_pilot_suggestion_rules",enrollment:"schoolnet_bulletin_v2_pilot_enrollment",identity:"schoolnet_bulletin_v2_pilot_identity_attendance",save:"schoolnet_bulletin_v2_pilot_identity_save_auto",council:"schoolnet_bulletin_v2_pilot_council",act:"schoolnet_bulletin_v2_pilot_council_action_auto"};
async function rpc(u,n,body){
 const r=await fetch(API+"/rest/v1/rpc/"+n,{method:"POST",headers:{apikey:status.ANON_KEY,Authorization:"Bearer "+(u?.token??status.ANON_KEY),"Content-Type":"application/json"},body:JSON.stringify(body),signal:AbortSignal.timeout(15000)});
 return {status:r.status,data:await r.json().catch(()=>null)};
}
function ok(r){assert.ok(r.status>=200&&r.status<300,"RPC failed: "+r.status+" "+String(r.data?.code??"")+" "+String(r.data?.message??""));return r.data;}
function deny(r,code){assert.ok([400,401,403,404,409,422].includes(r.status),"Expected refusal, got "+r.status);if(code)assert.equal(r.data?.code,code);}
const policy={bands:[{min:0,text:"A"},{min:8,text:"B"},{min:10,text:"C"},{min:12,text:"D"},{min:14,text:"E"},{min:16,text:"F"}],distinctions:{enabled:false,honorRoll:12,encouragement:14,congratulations:16}};

test("B2.6 hosted-contract HTTP on real local Auth, prior identity and council SQL, synthetic school evidence",async t=>{
 const [admin,teacher,student,other]=await Promise.all([user(),user(),user(),user()]);
 const school=randomUUID(),year=randomUUID(),period=randomUUID(),klass=randomUUID(),oldYear=randomUUID(),oldClass=randomUUID(),adminMember=randomUUID(),teacherMember=randomUUID(),studentMember=randomUUID(),subject=randomUUID(),assignment=randomUUID(),mandate=randomUUID(),curriculum=randomUUID(),policyId=randomUUID(),snap=randomUUID(),caseId=randomUUID(),draft=randomUUID();
 const replace=new Map([
 ["815e981c-b28a-4007-8f1a-7c5d53b7923e",school],["9583e1c8-528e-42f8-ac43-197da5a988d0",year],["1908827c-7349-442c-9ff8-8ff33835636e",period],["87c9efab-0a3d-4926-b713-cea0e35c0e32",klass],["3610b265-040c-48b8-8a52-15da7d2185be",student.id],["616cd60a-5d06-4451-8e85-9fcc583f2774",admin.id],["d93e36b4-c161-4855-a825-8978ecd7b744",teacher.id],[fn(old,"schoolnet_private.s4g4b_has_grant").match(/p_cap='decide' AND m\.id='([^']+)'::uuid/)[1],adminMember],[fn(old,"schoolnet_private.s4g4b_has_grant").match(/p_cap='submit' AND m\.id='([^']+)'::uuid/)[1],teacherMember],["b1b1bf50-7a05-4d24-b0f6-296d603703f8",subject],["4fd42dc1-7cfd-4a80-b20c-4b673a2dcf7d",randomUUID()]
 ]);
 // Adapt literals only in prior bounded SQL, not in the three candidates.
 const local=s=>{for(const [a,b] of replace)s=s.replaceAll(a,b);return s.replaceAll("Collège Test Code Auto","Collège QA isolé").replaceAll("SCH-000001","QA-LOCAL");};
 const localGrant=local(fn(old,"schoolnet_private.s4g4b_has_grant"));
 assert.ok(localGrant.includes("m.id="+q(adminMember)+"::uuid")&&localGrant.includes("m.id="+q(teacherMember)+"::uuid"),"Fixture grant references must match the adapted original guard");
 db(read("tests/s4c3c35-supabase-ci/fixtures/official-averages-auth-schema.sql"));
 db(read("tests/s4g4b/disposable-fixture-extension.sql")+`
 ALTER TABLE public.schoolnet_schools ADD COLUMN code text;
 ALTER TABLE public.school_years ADD COLUMN starts_on date,ADD COLUMN ends_on date,ADD COLUMN is_current boolean NOT NULL DEFAULT false;
 ALTER TABLE public.classes ADD COLUMN school_year text;
 ALTER TABLE public.profiles ADD COLUMN gender text,ADD COLUMN avatar_url text;
 ALTER TABLE public.schoolnet_school_student_class_assignments ADD COLUMN assigned_at timestamptz NOT NULL DEFAULT now();
 ALTER TABLE schoolnet_private.school_course_links ADD COLUMN linked_at timestamptz NOT NULL DEFAULT now();
 ALTER TABLE schoolnet_private.school_grading_periods ADD COLUMN name text,ADD COLUMN code text,ADD COLUMN starts_on date,ADD COLUMN ends_on date;
 CREATE TABLE public.class_students(class_id uuid,student_id uuid,PRIMARY KEY(class_id,student_id));
 CREATE TABLE public.attendance_sessions(id uuid PRIMARY KEY,class_id uuid,course_id uuid,teacher_id uuid,session_date date,starts_at time,ends_at time,status text,created_at timestamptz);
 CREATE TABLE public.attendance_records(id uuid PRIMARY KEY,session_id uuid,student_id uuid,status text,minutes_late integer);
 CREATE TABLE public.attendance_justifications(id uuid PRIMARY KEY,attendance_record_id uuid,status text);
 `+slice(enrollment,"CREATE TYPE public.student_enrollment_status","INSERT INTO public.school_years VALUES")+slice(enrollment,"CREATE OR REPLACE FUNCTION public.log_student_enrollment_event()","INSERT INTO public.student_enrollments(student_id"));
 db(local(slice(principals,"CREATE TABLE schoolnet_private.school_class_principal_mandates","CREATE FUNCTION schoolnet_private.s4g1_class_principal_status")
 +slice(core,"CREATE TABLE schoolnet_private.school_official_curricula","CREATE FUNCTION schoolnet_private.c3c3_check_curriculum_context")
 +slice(drafts,"CREATE TABLE schoolnet_private.school_bulletin_pedagogical_draft_events","-- Same numeric kernel")
 +fn(drafts,"schoolnet_private.s4g4_student_current")+fn(drafts,"schoolnet_private.s4g4_draft_authority")
 +fn(read("supabase/proposals/s4c3c3_school_admin_official_general_averages_rpc.sql"),"schoolnet_private.c3c3_require_school_admin")
 +slice(old,"CREATE TABLE schoolnet_private.school_bulletin_v2_policy_versions","CREATE FUNCTION schoolnet_private.s4g6a_scope")
 +fn(old,"schoolnet_private.s4g6a_scope")+fn(old,"schoolnet_private.s4g4b_has_grant")+fn(old,"schoolnet_private.s4g4b_current_snapshot")+fn(professional,"schoolnet_private.s4g4b_case_read")
 +slice(visas,"CREATE TABLE schoolnet_private.school_bulletin_v2_subject_visa_events","-- Internal single-subject projection")));
 // Only upstream computed projections are stand-ins: council source, event
 // validation, identity/attendance, scope, case read and grant logic are actual SQL.
 db(`
 CREATE FUNCTION schoolnet_private.s4g4b_live_source(uuid,uuid,uuid,uuid) RETURNS jsonb LANGUAGE sql STABLE AS $f$
 SELECT jsonb_build_object('principalMandateId',${q(mandate)},'subjects',jsonb_build_array(jsonb_build_object('subjectId',${q(subject)},'averageOn20',14)))
 $f$;
 CREATE FUNCTION schoolnet_private.s4g6b21_ranking_preview(uuid,uuid,uuid,uuid) RETURNS jsonb LANGUAGE sql STABLE AS $f$ SELECT '{"state":"ready","rank":1}'::jsonb $f$;
 CREATE FUNCTION schoolnet_private.s4g6b22_read(uuid,uuid,uuid,uuid,uuid) RETURNS jsonb LANGUAGE sql STABLE AS $f$ SELECT jsonb_build_object('subjects',jsonb_build_array(jsonb_build_object('subjectId',${q(subject)},'visaState','valid'))) $f$;
 REVOKE ALL ON ALL FUNCTIONS IN SCHEMA schoolnet_private FROM PUBLIC,anon,authenticated,service_role;
 INSERT INTO public.schoolnet_schools(id,status,name,code) VALUES(${q(school)},'active','Collège QA isolé','QA-LOCAL');
 INSERT INTO public.school_years(id,name,starts_on,ends_on,is_current) VALUES(${q(year)},'2026-2027',current_date-90,current_date+90,false),(${q(oldYear)},'2025-2026',current_date-365,current_date-91,true);
 INSERT INTO public.classes(id,school_id,school_year_id,learning_context,name,school_year) VALUES(${q(klass)},${q(school)},${q(year)},'school','6e A','2026-2027'),(${q(oldClass)},${q(school)},${q(oldYear)},'school','QA ancienne','2025-2026');
 INSERT INTO public.profiles(id,role,full_name) VALUES(${q(admin.id)},'school_admin','Responsable fictif'),(${q(teacher.id)},'teacher','Enseignant fictif'),(${q(student.id)},'student','Élève fictif'),(${q(other.id)},'parent','Parent fictif');
 INSERT INTO schoolnet_private.school_grading_periods(id,school_id,school_year_id,name,code,starts_on,ends_on) VALUES(${q(period)},${q(school)},${q(year)},'T1 fictif','T1',current_date-30,current_date+30);
 INSERT INTO public.schoolnet_school_memberships(id,school_id,user_id,member_role,status,assigned_at) VALUES
 (${q(adminMember)},${q(school)},${q(admin.id)},'school_admin','active','2026-11-10T13:09:34.471885+00:00'),
 (${q(teacherMember)},${q(school)},${q(teacher.id)},'teacher','active','2026-11-20T08:29:51.891837+00:00'),
 (${q(studentMember)},${q(school)},${q(student.id)},'student','active',now());
 INSERT INTO public.schoolnet_school_student_class_assignments(school_id,school_year_id,class_id,student_id,status) VALUES(${q(school)},${q(year)},${q(klass)},${q(student.id)},'active');
 INSERT INTO public.academic_subjects(id,is_active,name,school_id) VALUES(${q(subject)},true,'Mathématiques',${q(school)});
 INSERT INTO public.schoolnet_school_teacher_subject_assignments(id,school_id,school_year_id,class_id,subject_id,teacher_id,status) VALUES(${q(assignment)},${q(school)},${q(year)},${q(klass)},${q(subject)},${q(teacher.id)},'active');
 INSERT INTO schoolnet_private.school_class_principal_mandates(id,school_id,class_id,school_year_id,teacher_id,membership_id,membership_assigned_at,assignment_snapshot,granted_by,grant_reason)
 SELECT ${q(mandate)},${q(school)},${q(klass)},${q(year)},${q(teacher.id)},m.id,m.assigned_at,jsonb_build_object(a.id::text,to_jsonb(a.assigned_at)),${q(admin.id)},'QA mandat fictif' FROM public.schoolnet_school_memberships m CROSS JOIN public.schoolnet_school_teacher_subject_assignments a WHERE m.id=${q(teacherMember)} AND a.id=${q(assignment)};
 INSERT INTO schoolnet_private.school_official_curricula(id,school_id,school_year_id,class_id,period_id,status,approved_at,approved_by) VALUES(${q(curriculum)},${q(school)},${q(year)},${q(klass)},${q(period)},'approved',now(),${q(admin.id)});
 INSERT INTO schoolnet_private.school_official_curriculum_subjects(curriculum_id,subject_id) VALUES(${q(curriculum)},${q(subject)});
 INSERT INTO schoolnet_private.school_bulletin_v2_policy_versions(id,school_id,school_year_id,class_id,period_id,revision,required_fields,status,approved_at) VALUES(${q(policyId)},${q(school)},${q(year)},${q(klass)},${q(period)},'QA','["subject_appreciations","general_appreciation"]','approved',now());
 INSERT INTO schoolnet_private.school_bulletin_v2_grants(school_id,user_id,capability,valid_from,valid_until,mandate_verified) VALUES(${q(school)},${q(teacher.id)},'submit',now()-interval '1 day',now()+interval '1 day',true),(${q(school)},${q(admin.id)},'decide',now()-interval '1 day',now()+interval '1 day',true);
 INSERT INTO schoolnet_private.school_bulletin_v2_snapshots(id,school_id,school_year_id,class_id,period_id,student_id,policy_id,source_projection,source_digest)
 SELECT ${q(snap)},${q(school)},${q(year)},${q(klass)},${q(period)},${q(student.id)},${q(policyId)},p,encode(sha256(convert_to(p::text,'UTF8')),'hex') FROM (SELECT '{"projection":"schoolnet_v2_pedagogical_draft_v1","marker":"QA historical"}'::jsonb p) x;
 INSERT INTO schoolnet_private.school_bulletin_v2_cases(id,school_id,school_year_id,class_id,period_id,student_id,snapshot_id,state,requester_id,approver_id,row_version,open_key) VALUES(${q(caseId)},${q(school)},${q(year)},${q(klass)},${q(period)},${q(student.id)},${q(snap)},'approved',${q(teacher.id)},${q(admin.id)},3,'qa-history-001');
 INSERT INTO schoolnet_private.school_bulletin_pedagogical_draft_events(id,school_id,school_year_id,class_id,period_id,student_id,subject_id,actor_id,teacher_assignment_id,authority_stamp,body) VALUES(${q(draft)},${q(school)},${q(year)},${q(klass)},${q(period)},${q(student.id)},${q(subject)},${q(teacher.id)},${q(assignment)},repeat('a',32),'QA appreciation');
 INSERT INTO schoolnet_private.school_bulletin_v2_subject_visa_events(school_id,school_year_id,class_id,period_id,student_id,subject_id,teacher_id,teacher_assignment_id,draft_id,authority_stamp,source_digest,teacher_name,sequence_no,action) VALUES(${q(school)},${q(year)},${q(klass)},${q(period)},${q(student.id)},${q(subject)},${q(teacher.id)},${q(assignment)},${q(draft)},repeat('a',32),repeat('b',64),'QA enseignant',1,'signed');
 INSERT INTO public.student_enrollments(student_id,school_year_id,class_id,status,enrolled_on,admission_type) VALUES(${q(student.id)},${q(oldYear)},${q(oldClass)},'active',current_date-180,'continuing');
 `);
 db(local(council));db(local(identity));
 for(const name of ["s4g6b26a_auto_references","s4g6b26b_enrollment_bridge","s4g6b26d_suggestion_rules"])db(candidate(name));
 const args={p_school_id:school,p_period_id:period,p_class_id:klass,p_student_id:student.id};
 const rules=(u,action="read",version=null,body=null)=>rpc(u,rpcNames.rules,{...args,p_action:action,p_expected_version:version,p_policy:body});
 const enroll=(u,action="read",day=null,type=null)=>rpc(u,rpcNames.enrollment,{...args,p_action:action,p_enrolled_on:day,p_admission_type:type});
 const readId=u=>rpc(u,rpcNames.identity,args);
 const save=(u,expected,body)=>rpc(u,rpcNames.save,{...args,p_expected_event_id:expected,p_identity:body,p_photo_action:"keep",p_photo_base64:null});
 const readCouncil=u=>rpc(u,rpcNames.council,args);
 const act=(u,action,expected,digest,decision=null,reason=null)=>rpc(u,rpcNames.act,{...args,p_action:action,p_expected_event_id:expected,p_expected_digest:digest,p_decision:decision,p_reason:reason});
 // PostgREST caches schema asynchronously. Wait only for the new RPC, not a successful write.
 let ready=false;for(let i=0;i<40;i++){const r=await rules(admin);if(r.status!==404&&r.data?.code!=="PGRST202"){ok(r);ready=true;break;}await new Promise(r=>setTimeout(r,250));}assert.ok(ready,"New RPC schema cache");
 const historical=()=>db("SELECT md5(string_agg(to_jsonb(x)::text,'|' ORDER BY id)) FROM schoolnet_private.school_bulletin_v2_snapshots x; SELECT md5(string_agg(to_jsonb(x)::text,'|' ORDER BY id)) FROM schoolnet_private.school_bulletin_v2_cases x; SELECT md5(string_agg(to_jsonb(x)::text,'|' ORDER BY id)) FROM public.student_enrollments x; SELECT last_value FROM public.student_enrollment_number_seq;");
 const before=historical();
 await t.test("ACL, scope and year guard via ordinary JWTs",async()=>{
  deny(await rules(null));deny(await rules(student));deny(await rules(other));
  deny(await rpc(admin,rpcNames.rules,{...args,p_student_id:other.id,p_action:"read",p_expected_version:null,p_policy:null}),"42501");
  const e=ok(await enroll(admin));assert.equal(e.state,"blocked");assert.equal(e.blocker,"year_alignment_required");assert.equal(e.canCreate,false);
  deny(await enroll(admin,"create",new Date().toISOString().slice(0,10),"new"),"PT409");deny(await enroll(teacher),"42501");
  assert.equal(db("SELECT has_table_privilege('authenticated','schoolnet_private.school_bulletin_v2_suggestion_versions','SELECT')::text;"),"false");
 });
 await t.test("versioned rules, real role boundaries and stale expected version",async()=>{
  const start=ok(await rules(admin));assert.equal(start.version,0);assert.equal(start.canEdit,true);
  assert.equal(ok(await rules(admin,"save",0,policy)).version,1);
  const teacherRead=ok(await rules(teacher));assert.deepEqual(teacherRead.policy,policy);assert.equal(teacherRead.canEdit,false);
  deny(await rules(teacher,"save",1,policy),"42501");deny(await rules(admin,"save",0,policy),"PT409");
 });
 let first;
 await t.test("actual identity write, auto reference, preserved existing reference, no national matricule",async()=>{
  const data={officialName:"Élève fictif",nationalMatricule:null,birthDate:"2014-01-02",birthPlace:"Ville fictive",schoolGender:"female",repeatingStatus:"no",sourceReference:"AUTO",correctionReason:null};
  assert.equal(ok(await readId(admin)).identity.recordId,null);
  deny(await save(teacher,null,data),"42501");
  first=ok(await save(admin,null,data)).eventId;
  const saved=ok(await readId(admin));const ref="SN-DOS-"+[school,year,student.id].map(x=>x.replaceAll("-","")).join("-");
  assert.equal(saved.identity.sourceReference,ref);assert.equal(saved.identity.nationalMatricule,null);
  assert.equal(saved.attendance.state,"no_sessions");
  const v=ok(await save(admin,first,{...data,correctionReason:"QA conservation"}));
  assert.equal(v.version,2);assert.equal(ok(await readId(admin)).identity.sourceReference,ref);
  deny(await save(admin,first,{...data,correctionReason:"QA obsolete"}),"PT409");
 });
 await t.test("actual council decision, generated reference and separate confirmation",async()=>{
  const init=ok(await readCouncil(teacher));assert.equal(init.canPropose,true);
  const day=new Date().toISOString().slice(0,10);
  const d={councilDate:day,reference:"AUTO",appreciation:"QA conseil",distinction:"none",workSanction:"none",attendanceSanction:"none"};
  const p=ok(await act(teacher,"proposed",null,init.expectedDigest,d));
  const proposed=ok(await readCouncil(admin));
  const ref="SN-PV-"+[klass,period,day].map(x=>x.replaceAll("-","")).join("-");
  assert.deepEqual(proposed.decision,{...d,reference:ref});
  deny(await act(teacher,"confirmed",p.eventId,proposed.expectedDigest),"42501");
  ok(await act(admin,"confirmed",p.eventId,proposed.expectedDigest));
  const confirmed=ok(await readCouncil(admin));assert.equal(confirmed.state,"confirmed");assert.deepEqual(confirmed.decision,proposed.decision);
 });
 await t.test("revoked authorization is rejected by the same HTTP endpoint",async()=>{
  // Only change the local fictitious grant, not the Auth schema or JWT claims.
  db("UPDATE schoolnet_private.school_bulletin_v2_grants SET revoked_at=clock_timestamp() WHERE capability='submit';");
  deny(await rules(teacher),"42501");
  deny(await readId(teacher),"42501");
 });
 assert.equal(historical(),before,"No historical case, snapshot, enrollment or sequence change");
 assert.equal(db("SELECT count(*) FROM schoolnet_private.school_student_identity_events; SELECT count(*) FROM schoolnet_private.school_bulletin_v2_council_events; SELECT count(*) FROM schoolnet_private.school_bulletin_v2_suggestion_versions;"),"2\n2\n1");
 assert.equal(db("SELECT to_regclass('schoolnet_private.school_bulletin_v2_publications') IS NULL;"),"t");
 console.log("B2.6 genuine local JWT + prior SQL compatibility PASS; synthetic upstream academic evidence, single bounded pilot");
});
