// CI only: exact original physical CHECKs, no UUID substitution. Actual candidate writers.
import assert from "node:assert/strict";
import {spawnSync} from "node:child_process";
import {readFileSync} from "node:fs";
import {testScopeAdmin} from "./admin-lifecycle-disposable.mjs";
import {openPedagogicalRecipe} from "./pedagogical-api-disposable.mjs";
import {testRevisionSubmission} from "./revision-submission-disposable.mjs";
assert.equal(process.env.CI,"true");
const id=process.env.SCHOOLNET_R25_PED_CONTAINER;
assert.match(id??"",/^[a-f0-9]{64}$/);
const inspect=spawnSync("docker",["inspect","--format","{{.Config.Image}}|{{.HostConfig.NetworkMode}}",id],{encoding:"utf8",timeout:10000});
assert.equal(inspect.status,0);assert.equal(inspect.stdout.trim(),"postgres:17.6|none");
function exec(sql,denial){const x=spawnSync("docker",["exec","-i",id,"psql","-X","-qAt","-U","postgres","-d","postgres","-v","ON_ERROR_STOP=1","-v","VERBOSITY=verbose"],{input:sql,encoding:"utf8",timeout:60000,maxBuffer:8_000_000});if(denial){assert.notEqual(x.status,0,sql);assert.match(x.stderr,denial);return;}assert.equal(x.status,0,x.stderr);return x.stdout.trim().split("\n").at(-1);}
const read=p=>readFileSync(p,"utf8"),mig=p=>read("supabase/migrations/"+p),lit=s=>"'"+String(s).replaceAll("'","''")+"'";
const u=n=>"a1000000-0000-4000-8000-"+String(n).padStart(12,"0"),q=n=>lit(u(n));
const school=q(1),yr=q(2),cl=q(3),period=q(4),student=q(5),teacher=q(6),approver=q(7),superadmin=q(8),parent=q(9),subject=q(10),otherSubject=q(11),tm=q(12),am=q(13),sm=q(14),assign=q(15),mandate=q(16),curriculum=q(17),course=q(18),courseLink=q(19),assessment=q(20),draft=q(21),policy=q(23),snap=q(24),dossier=q(25),otherSchool=q(26);
const session=n=>lit("a2000000-0000-4000-8000-"+String(n).padStart(12,"0"));
const claims=n=>"SELECT set_config('request.jwt.claims',jsonb_build_object('sub',"+q(n)+",'role','authenticated','session_id',"+session(n)+",'exp',extract(epoch from clock_timestamp()+interval '30 minutes')::bigint)::text,true);";
const owner=(n,sql)=>"BEGIN; "+claims(n)+sql+"; COMMIT;";
const asRole=(n,sql)=>"BEGIN; SET LOCAL ROLE authenticated; "+claims(n)+sql+"; COMMIT;";
function fn(s,name){const m=new RegExp("^CREATE (?:OR REPLACE )?FUNCTION "+name.replaceAll(".","\\.")+"\\(","m").exec(s);assert.ok(m,name);const tail=s.slice(m.index),d=/\bAS\s+(\$[a-zA-Z_0-9]*\$)/i.exec(tail);assert.ok(d);const e=tail.indexOf(d[1]+";",d.index+d[0].length);assert.ok(e>0);return tail.slice(0,e+d[1].length+1)+"\n";}
const cut=(s,a,b)=>{const i=s.indexOf(a),j=s.indexOf(b,i+a.length);assert.ok(i>=0&&j>i,a);return s.slice(i,j);};
const old=mig("20261201155247_schoolnet_v8_s4g6a_hosted_pedagogical_pilot.sql"),rank=mig("20261204141446_schoolnet_v8_s4g6b21_hosted_ranking_preview.sql"),visa=mig("20261204142814_schoolnet_v8_s4g6b22_subject_visa.sql"),council=mig("20261204143502_schoolnet_v8_s4g6b23_council_decisions.sql"),identity=mig("20261204154224_schoolnet_v8_s4g6b24_identity_attendance.sql"),professional=mig("20261207075505_schoolnet_v8_s4g6b25_professional_pdf.sql");
const principals=mig("20261201121434_schoolnet_v8_s4g1_class_principal_mandate.sql"),drafts=mig("20261201130823_schoolnet_v8_s4g4a_pedagogical_bulletin_drafts.sql");
function localDDL(s){return s;} // Exact legacy DDL
exec(`CREATE ROLE anon NOLOGIN; CREATE ROLE authenticated NOLOGIN; CREATE ROLE service_role NOLOGIN BYPASSRLS;
 CREATE SCHEMA auth; GRANT USAGE ON SCHEMA auth TO anon,authenticated,service_role;
 CREATE TABLE auth.users(id uuid PRIMARY KEY,deleted_at timestamptz,banned_until timestamptz,email_confirmed_at timestamptz,is_anonymous boolean DEFAULT false);
 CREATE TABLE auth.sessions(id uuid PRIMARY KEY,user_id uuid REFERENCES auth.users(id),not_after timestamptz);
 CREATE FUNCTION auth.jwt() RETURNS jsonb LANGUAGE sql STABLE AS $$SELECT coalesce(nullif(current_setting('request.jwt.claims',true),''),'{}')::jsonb$$;
 CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$SELECT nullif(auth.jwt()->>'sub','')::uuid$$;`);
const schema=read("tests/s4c3c35-supabase-ci/fixtures/official-averages-auth-schema.sql");
assert.equal(schema.split("('school_admin','teacher','parent','student')").length,2);
exec(schema.replace("('school_admin','teacher','parent','student')","('admin','school_admin','teacher','parent','student')"));
exec(read("tests/s4g4b/disposable-fixture-extension.sql")+read("tests/r25/pedagogical-fixture.sql"));
exec(read("supabase/proposals/s4c3c3_official_curriculum_and_general_average_kernel.sql"));
exec(cut(principals,"CREATE TABLE schoolnet_private.school_class_principal_mandates","CREATE FUNCTION schoolnet_private.s4g1_class_principal_status"));
exec(cut(drafts,"CREATE TABLE schoolnet_private.school_bulletin_pedagogical_draft_events","CREATE FUNCTION schoolnet_private.s4g4_read_scope"));
const shared=["s4g4_read_scope","s4g4_student_projection","s4g4_student_current","s4g4_draft_authority","s4g4_roster","s4g4_coordination_preview","s4g4_save_draft"];
exec(fn(read("supabase/proposals/s4c3c3_school_admin_official_general_averages_rpc.sql"),"schoolnet_private.c3c3_require_school_admin")+shared.map(n=>fn(drafts,"schoolnet_private."+n)).join("\n"));
exec(fn(drafts,"public.schoolnet_bulletin_save_draft")+"REVOKE ALL ON FUNCTION schoolnet_private.s4g4_save_draft(uuid,uuid,uuid,uuid,uuid,uuid,text),public.schoolnet_bulletin_save_draft(uuid,uuid,uuid,uuid,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role; GRANT EXECUTE ON FUNCTION schoolnet_private.s4g4_save_draft(uuid,uuid,uuid,uuid,uuid,uuid,text),public.schoolnet_bulletin_save_draft(uuid,uuid,uuid,uuid,uuid,uuid,text) TO authenticated;");
const legacyDraftDef=exec("SELECT md5(pg_get_functiondef('schoolnet_private.s4g4_save_draft(uuid,uuid,uuid,uuid,uuid,uuid,text)'::regprocedure));");
exec(localDDL(cut(old,"CREATE TABLE schoolnet_private.school_bulletin_v2_policy_versions","CREATE FUNCTION schoolnet_private.s4g6a_scope")));
exec(fn(old,"schoolnet_private.s4g6a_scope")+fn(old,"schoolnet_private.s4g4b_evidence_digest")+fn(rank,"schoolnet_private.s4g6b21_rank"));
exec(localDDL(cut(visa,"CREATE TABLE schoolnet_private.school_bulletin_v2_subject_visa_events","CREATE FUNCTION schoolnet_private.s4g6b22_source")));
exec(localDDL(cut(council,"CREATE TABLE schoolnet_private.school_bulletin_v2_council_events","CREATE FUNCTION schoolnet_private.s4g6b23_source")));
exec(localDDL(cut(identity,"CREATE TABLE schoolnet_private.school_student_identity_events","CREATE FUNCTION schoolnet_private." + "s4g6b24_read")));
exec(fn(professional,"schoolnet_private.s4g6b25_session")+fn(professional,"schoolnet_private.s4g6b25_attendance_evidence")+fn(professional,"schoolnet_private.s4g6b25_lock_sources"));
exec(read("supabase/proposals/r25b_publication_configuration_CANDIDATE_ONLY.sql"));
const priorDef=exec("SELECT md5(pg_get_functiondef('schoolnet_private.s4g6a_scope(uuid,uuid,uuid,uuid)'::regprocedure));");
const priorConstraints=exec("SELECT md5(string_agg(pg_get_constraintdef(oid),',' ORDER BY conname)) FROM pg_constraint WHERE conrelid IN ('schoolnet_private.school_bulletin_v2_cases'::regclass,'schoolnet_private.school_bulletin_v2_subject_visa_events'::regclass,'schoolnet_private.school_bulletin_v2_council_events'::regclass,'schoolnet_private.school_student_identity_events'::regclass);");
exec(read("supabase/proposals/r25c2b2a_pedagogical_source_CANDIDATE_ONLY.sql"));
exec(read("supabase/proposals/r25c2b2b_pedagogical_writers_CANDIDATE_ONLY.sql"));
assert.equal(exec("SELECT count(*) FROM unnest(ARRAY['anon','authenticated','service_role']) r CROSS JOIN pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='schoolnet_private' AND p.proname LIKE 'r25_%' AND has_function_privilege(r,p.oid,'EXECUTE');"),"0");
assert.equal(exec("SELECT relrowsecurity FROM pg_class WHERE oid='schoolnet_private.school_bulletin_r25_pedagogical_scopes'::regclass;"),"t");
assert.equal(exec("SELECT count(*) FROM unnest(ARRAY['anon','authenticated','service_role']) r WHERE has_table_privilege(r,'schoolnet_private.school_bulletin_r25_pedagogical_scopes','SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') OR has_any_column_privilege(r,'schoolnet_private.school_bulletin_r25_pedagogical_scopes','SELECT,INSERT,UPDATE,REFERENCES');"),"0");
exec("INSERT INTO public.schoolnet_schools(id,status,name,code) VALUES("+school+",'active','QA R25 école fictive','QA-R25'),("+otherSchool+",'active','QA étrangère','QA-OTHER');");
for(const [n,role] of [[5,"student"],[6,"teacher"],[7,"school_admin"],[8,"admin"],[9,"parent"]])exec("INSERT INTO auth.users(id,email_confirmed_at) VALUES("+q(n)+",now()); INSERT INTO auth.sessions VALUES("+session(n)+","+q(n)+",now()+interval '1 hour'); INSERT INTO public.profiles(id,role,full_name) VALUES("+q(n)+","+lit(role)+","+lit("QA "+role)+");");
exec(`INSERT INTO public.school_years(id,name,starts_on,ends_on) VALUES(${yr},'QA année',current_date-90,current_date+90);
 INSERT INTO public.classes(id,school_id,school_year_id,learning_context,name,school_year) VALUES(${cl},${school},${yr},'school','QA 6e','QA année');
 INSERT INTO schoolnet_private.school_grading_periods(id,school_id,school_year_id,name,code,starts_on,ends_on) VALUES(${period},${school},${yr},'QA trimestre','T1',current_date-30,current_date+30);
 INSERT INTO public.schoolnet_school_memberships(id,school_id,user_id,member_role,status) VALUES(${tm},${school},${teacher},'teacher','active'),(${am},${school},${approver},'school_admin','active'),(${sm},${school},${student},'student','active');
 INSERT INTO public.schoolnet_school_student_class_assignments(school_id,school_year_id,class_id,student_id,status) VALUES(${school},${yr},${cl},${student},'active');
 INSERT INTO public.academic_subjects(id,is_active,name,school_id) VALUES(${subject},true,'Mathématiques',${school}),(${otherSubject},true,'Autre matière',${school});
 INSERT INTO public.schoolnet_school_teacher_subject_assignments(id,school_id,school_year_id,class_id,subject_id,teacher_id,status) VALUES(${assign},${school},${yr},${cl},${subject},${teacher},'active');
 INSERT INTO schoolnet_private.school_class_principal_mandates(id,school_id,class_id,school_year_id,teacher_id,membership_id,membership_assigned_at,assignment_snapshot,granted_by,grant_reason)
 SELECT ${mandate},${school},${cl},${yr},${teacher},m.id,m.assigned_at,jsonb_build_object(a.id::text,to_jsonb(a.assigned_at)),${approver},'QA mandat fictif' FROM public.schoolnet_school_memberships m CROSS JOIN public.schoolnet_school_teacher_subject_assignments a WHERE m.id=${tm} AND a.id=${assign};
 INSERT INTO schoolnet_private.school_official_curricula(id,school_id,school_year_id,class_id,period_id,status) VALUES(${curriculum},${school},${yr},${cl},${period},'draft');
 INSERT INTO schoolnet_private.school_official_curriculum_subjects(curriculum_id,subject_id) VALUES(${curriculum},${subject});
 UPDATE schoolnet_private.school_official_curricula SET status='approved',approved_at=now(),approved_by=${approver} WHERE id=${curriculum};
 INSERT INTO schoolnet_private.school_period_subject_coefficients(period_id,class_id,subject_id,coefficient) VALUES(${period},${cl},${subject},2);
 INSERT INTO public.courses(id,created_by,status) VALUES(${course},${teacher},'active');
 INSERT INTO schoolnet_private.school_course_links(id,course_id,school_id,school_year_id,class_id,subject_id,teacher_assignment_id,teacher_id,status) VALUES(${courseLink},${course},${school},${yr},${cl},${subject},${assign},${teacher},'active');
 INSERT INTO public.assessments(id,course_id,created_by,status,max_score) VALUES(${assessment},${course},${teacher},'published',20);
 INSERT INTO schoolnet_private.school_assessment_links(assessment_id,school_course_link_id,status) VALUES(${assessment},${courseLink},'active');
 INSERT INTO schoolnet_private.school_official_assessment_coefficients(assessment_id,period_id,coefficient,include_in_average) VALUES(${assessment},${period},1,true);
 INSERT INTO public.assessment_submissions(assessment_id,student_id,status,score,published_at) VALUES(${assessment},${student},'published',14,now());
 INSERT INTO public.student_enrollments(student_id,school_year_id,class_id,status,enrollment_number) VALUES(${student},${yr},${cl},'active','QA-001');
 INSERT INTO schoolnet_private.school_bulletin_pedagogical_draft_events(id,school_id,school_year_id,class_id,period_id,student_id,subject_id,actor_id,teacher_assignment_id,authority_stamp,body)
 SELECT ${draft},${school},${yr},${cl},${period},${student},${subject},${teacher},a.id,md5(a.id::text||':'||extract(epoch FROM a.assigned_at)::text||':'||m.id::text||':'||extract(epoch FROM m.assigned_at)::text),'QA bon travail' FROM public.schoolnet_school_teacher_subject_assignments a CROSS JOIN public.schoolnet_school_memberships m WHERE a.id=${assign} AND m.id=${tm};
 `);
const mode=process.env.SCHOOLNET_R25_PED_MODE;assert.ok(["simplified","advanced"].includes(mode));
const args=[school,period,cl,student].join(","),pkg="SELECT schoolnet_private.r25_ped_package("+args+")";
const get=n=>JSON.parse(exec(owner(n,pkg)));
const register="SELECT schoolnet_private.r25_register_ped_scope("+[school,period,cl,student,mandate,approver,1,7,"'QA explicit specimen'"].join(",")+")";
const cfg=(v,m)=>"SELECT schoolnet_private.r25_config_set("+school+","+v+","+lit(m)+",'QA config')";
exec(owner(7,pkg),/R25_PED_SCOPE_DENIED/);exec(owner(8,cfg(0,mode)));exec(owner(7,register),/R25_CONFIG_DENIED/);
testScopeAdmin({exec,claims,q,lit,school,period,cl,student,mandate,approver});
const registered=exec(owner(8,register));assert.match(registered,/^[a-f0-9-]{36}$/);
exec(owner(7,"SELECT schoolnet_private.s4g6a_scope("+args+")"),/S4G6A_PILOT_ONLY/);
exec(owner(9,pkg),/R25_PED_SCOPE_DENIED/);exec(asRole(7,pkg),/42501/);
exec(owner(8,cfg(1,mode==="advanced"?"simplified":"advanced")),/R25_PED_ACTIVE_SCOPE/);
const activate="SELECT schoolnet_private.r25_ped_activate_policy("+school+","+lit(registered)+")";
exec(owner(7,activate),/R25_CONFIG_DENIED/);exec(asRole(8,activate),/42501/);
const pol=exec(owner(8,activate));assert.match(pol,/^[a-f0-9-]{36}$/);
exec(owner(8,activate),/R25_PED_POLICY_EXISTS/);
exec("INSERT INTO schoolnet_private.school_bulletin_v2_policy_versions(school_id,school_year_id,class_id,period_id,revision,required_fields,status,approved_at) VALUES("+[school,yr,cl,period,"'legacy bypass'","'[\"subject_appreciations\",\"general_appreciation\"]'","'approved'","now()"].join(",")+");",/23514.*s4g6a_policy_pilot/);
const ped=await openPedagogicalRecipe({exec,claims,lit,q,school,registered});
const {call:pedCall,reject:pedReject,core}=ped,readPed=who=>pedCall(who,"read",core),cmd=(who,name,params)=>pedCall(who,name,{...core,...params}),denyPed=(who,name,params)=>pedReject(who,name,{...core,...params});
let ready,cid;
const revisedPdf=process.env.SCHOOLNET_R25_QA_REVISION==="2";
assert.ok(["1","2"].includes(process.env.SCHOOLNET_R25_QA_REVISION??"1"));
try{
const firstTeacher=await readPed(6),firstApprover=await readPed(7);
assert.equal(firstTeacher.actorRole,"teacher");assert.equal(firstTeacher.identity.identity.canEdit,false);assert.equal(firstApprover.identity.identity.canEdit,true);assert.equal(firstApprover.canApprove,false);assert.equal(firstTeacher.canSubmit,false);
assert.equal(firstTeacher.subjects.length,1);assert.equal(firstTeacher.subjects[0].canSign,true);assert.equal(firstApprover.subjects[0].expectedDigest,null);

// The actual old RPC remains unchanged and callable for non-R25 tuples,
// but cannot append an unmarked event for the registered tuple.
const legacy=(p,sub,expected,body)=>"SELECT public.schoolnet_bulletin_save_draft("+[school,p,cl,student,sub,expected,lit(body)].join(",")+")";
exec(asRole(6,legacy(period,subject,draft,"QA blocked legacy")),/R25_APPRECIATION_LEGACY_BLOCKED/);
exec(asRole(6,legacy(period,"NULL","NULL","QA blocked legacy")),/R25_APPRECIATION_LEGACY_BLOCKED/);
const otherPeriod=q(80),otherCurriculum=q(81);
exec("BEGIN; INSERT INTO schoolnet_private.school_grading_periods(id,school_id,school_year_id,name,code,starts_on,ends_on) VALUES("+[otherPeriod,school,yr,"'QA other period'","'T2'","current_date+31","current_date+60"].join(",")+"); INSERT INTO schoolnet_private.school_official_curricula(id,school_id,school_year_id,class_id,period_id,status) VALUES("+[otherCurriculum,school,yr,cl,otherPeriod,"'draft'"].join(",")+"); INSERT INTO schoolnet_private.school_official_curriculum_subjects(curriculum_id,subject_id) VALUES("+otherCurriculum+","+subject+"); UPDATE schoolnet_private.school_official_curricula SET status='approved',approved_at=now(),approved_by="+approver+" WHERE id="+otherCurriculum+"; SET LOCAL ROLE authenticated; "+claims(6)+legacy(otherPeriod,subject,"NULL","QA unrelated legacy draft")+"; ROLLBACK;");
const subId=subject.slice(1,-1),genRead={p_subject:null,p_before:null},subRead={p_subject:subId,p_before:null};
const initialGeneral=await cmd(6,"appreciation_read",genRead),initialSubject=await cmd(6,"appreciation_read",subRead);
assert.equal(initialGeneral.current,null);assert.equal(initialSubject.current.eventId,draft.slice(1,-1));assert.equal(initialGeneral.canWrite,true);assert.equal(initialSubject.canWrite,true);
assert.equal(initialGeneral.history.length,0);assert.equal(initialGeneral.nextBefore,null);assert.equal(initialGeneral.subjectId,null);assert.equal(initialSubject.subjectId,subId);
assert.deepEqual((await cmd(6,"appreciation_read",{...subRead,p_before:initialSubject.current.eventId})).history,[]);
await denyPed(6,"appreciation_read",{...genRead,p_before:initialSubject.current.eventId});
await denyPed(6,"appreciation_read",{...subRead,p_subject:otherSubject.slice(1,-1)});
await denyPed(7,"appreciation_read",genRead);
await pedReject(6,"appreciation_read",{...core,...genRead,p_school:otherSchool.slice(1,-1)});
const generalWrite={p_subject:null,p_expected:null,p_body:"QA synthèse actualisée"};
await denyPed(7,"appreciation_write",generalWrite);
await denyPed(6,"appreciation_write",{...generalWrite,p_subject:otherSubject.slice(1,-1)});
await denyPed(6,"appreciation_write",{...generalWrite,p_expected:initialSubject.current.eventId});
for(const bad of ["","   ","\n\t","a".repeat(1001)])await denyPed(6,"appreciation_write",{...generalWrite,p_body:bad});
const generalSaved=await cmd(6,"appreciation_write",generalWrite);
assert.equal(generalSaved.scopeId,registered);assert.equal(generalSaved.subjectId,null);assert.equal(generalSaved.specimenOnly,true);
await denyPed(6,"appreciation_write",generalWrite);
const newGeneral=await cmd(6,"appreciation_read",genRead);
assert.equal(newGeneral.current.eventId,generalSaved.eventId);assert.equal(newGeneral.current.previousId,null);assert.equal(newGeneral.current.body,generalWrite.p_body);
await denyPed(6,"appreciation_write",{...generalWrite,p_expected:generalSaved.eventId});
assert.deepEqual(newGeneral.history.map(x=>x.eventId),[generalSaved.eventId]);
assert.equal(exec("SELECT count(*) FROM schoolnet_private.school_bulletin_pedagogical_draft_events WHERE id="+lit(generalSaved.eventId)+" AND r25_scope_id="+lit(registered)+" AND previous_id IS NULL"),"1");
exec("UPDATE schoolnet_private.school_bulletin_pedagogical_draft_events SET body='QA tamper' WHERE id="+lit(generalSaved.eventId),/S4G4_HISTORY_IMMUTABLE/);
exec("DELETE FROM schoolnet_private.school_bulletin_pedagogical_draft_events WHERE id="+lit(generalSaved.eventId),/S4G4_HISTORY_IMMUTABLE/);
assert.equal(exec("SELECT count(*) FROM schoolnet_private.school_bulletin_pedagogical_draft_events WHERE id="+draft+" AND r25_scope_id IS NULL"),"1");
// Exercise the 20-item cursor and the exact 1000-character limit in an
// isolated transaction; rollback leaves the fixture's live source unchanged.
exec("BEGIN; SET LOCAL ROLE authenticated; "+claims(6)+"DO $qa$ DECLARE h uuid:="+lit(generalSaved.eventId)+"::uuid; j jsonb; page jsonb; i integer; BEGIN FOR i IN 1..20 LOOP j:=public.schoolnet_bulletin_r25_pedagogical_appreciation_write("+school+","+lit(registered)+",NULL,h,CASE WHEN i=20 THEN repeat('a',1000) ELSE 'QA page '||i END); h:=(j->>'eventId')::uuid; END LOOP; page:=public.schoolnet_bulletin_r25_pedagogical_appreciation_read("+school+","+lit(registered)+",NULL,NULL); IF jsonb_array_length(page->'history')<>20 OR page->>'nextBefore' IS NULL OR char_length(page->'current'->>'body')<>1000 THEN RAISE EXCEPTION 'QA_APPRECIATION_PAGE'; END IF; page:=public.schoolnet_bulletin_r25_pedagogical_appreciation_read("+school+","+lit(registered)+",NULL,(page->>'nextBefore')::uuid); IF jsonb_array_length(page->'history')<>1 OR page->'history'->0->>'eventId' IS DISTINCT FROM "+lit(generalSaved.eventId)+" OR page->>'nextBefore' IS NOT NULL THEN RAISE EXCEPTION 'QA_APPRECIATION_CURSOR'; END IF; END $qa$; ROLLBACK;");
assert.equal((await cmd(6,"appreciation_read",genRead)).current.eventId,generalSaved.eventId);
console.log("PASS R25 APPRECIATION API: creation, exact general and subject history, 20-item pagination, legacy write fence, unchanged old RPC outside scope, immutable events, role/tuple/cursor/text/version denials");
const idData={officialName:"QA ELEVE FICTIF",nationalMatricule:"QA-001",birthDate:"2014-01-02",birthPlace:"QA",schoolGender:"male",repeatingStatus:"no",sourceReference:"QA REGISTRE",correctionReason:null};
const identityWrite="SELECT schoolnet_private.r25_ped_identity_write("+args+",NULL,"+lit(JSON.stringify(idData))+"::jsonb,'keep',NULL)";
exec(owner(6,identityWrite),/R25_PED_WRITE_DENIED/);
const identityParams={p_expected:null,p_data:idData,p_photo_action:"keep",p_photo_base64:null};
await denyPed(6,"identity_write",identityParams);await denyPed(7,"identity_write",{...identityParams,p_expected:q(99).slice(1,-1)});
const ident=await cmd(7,"identity_write",identityParams);assert.equal(ident.version,1);assert.equal(ident.scopeId,registered);assert.equal(ident.specimenOnly,true);assert.equal((await readPed(7)).identity.identity.recordId,ident.eventId);
assert.equal(get(7).state,"subject_visas_pending");
const ss=JSON.parse(exec(owner(6,"SELECT schoolnet_private.r25_ped_subject_source("+args+","+subject+")")));
assert.equal(ss.averageOn20,14);assert.equal(ss.state,"ready");
const sign=d=>"SELECT schoolnet_private.r25_ped_subject_write("+args+","+subject+",'signed',"+lit(d)+",NULL)";
exec(owner(7,sign(ss.digest)),/R25_PED_WRITE_DENIED/);exec(owner(6,sign("a".repeat(64))),/S4G6B22_SOURCE_CHANGED/);
const own=(await readPed(6)).subjects[0];
assert.equal(own.expectedDigest,ss.digest);assert.equal(own.canSign,true);assert.equal(own.lastEventId,null);
const signParams={p_subject:subject.slice(1,-1),p_action:"signed",p_digest:own.expectedDigest,p_previous:own.lastEventId};
await denyPed(7,"subject_write",signParams);await denyPed(6,"subject_write",{...signParams,p_subject:otherSubject.slice(1,-1)});await denyPed(6,"subject_write",{...signParams,p_digest:"a".repeat(64)});
const signed=await cmd(6,"subject_write",signParams);assert.equal(signed.action,"signed");assert.equal(signed.scopeId,registered);exec(owner(6,sign(ss.digest)),/S4G6B22_EVENT_CHANGED/);
await denyPed(6,"subject_write",signParams);
const subjectAfter=(await readPed(6)).subjects[0];assert.equal(subjectAfter.lastEventId,signed.eventId);assert.equal(subjectAfter.visaState,"valid");assert.equal(subjectAfter.canSign,false);assert.equal(subjectAfter.canRevoke,true);
// Editing a signed subject changes the digest, not the historical visa.
const subjectSaved=await cmd(6,"appreciation_write",{p_subject:subId,p_expected:initialSubject.current.eventId,p_body:"QA travail actualisé"});
const changedSubject=(await readPed(6)).subjects[0];assert.equal(changedSubject.visaState,"stale");assert.equal(changedSubject.canSign,true);assert.equal(changedSubject.lastEventId,signed.eventId);assert.notEqual(changedSubject.expectedDigest,ss.digest);
await denyPed(6,"subject_write",{...signParams,p_previous:signed.eventId});
const signedAgain=await cmd(6,"subject_write",{...signParams,p_digest:changedSubject.expectedDigest,p_previous:signed.eventId});assert.notEqual(signedAgain.eventId,signed.eventId);
const subjectHistory=await cmd(6,"appreciation_read",subRead);assert.equal(subjectHistory.current.eventId,subjectSaved.eventId);assert.deepEqual(subjectHistory.history.map(x=>x.eventId),[subjectSaved.eventId,initialSubject.current.eventId]);
assert.equal(get(7).state,"council_pending");
const cs=JSON.parse(exec(owner(6,"SELECT schoolnet_private.r25_ped_council_source("+args+")")));
const decision="jsonb_build_object('councilDate',current_date::text,'reference','QA-PV','appreciation','QA bon travail','distinction','none','workSanction','none','attendanceSanction','none')";
const propose="SELECT schoolnet_private.r25_ped_council_write("+args+",'proposed',NULL,"+lit(cs.digest)+","+decision+",NULL)";
exec(owner(7,propose),/R25_PED_WRITE_DENIED/);
const councilControls=(await readPed(6)).council;assert.equal(councilControls.canPropose,true);assert.equal(councilControls.expectedDigest,cs.digest);
const decisionData=JSON.parse(exec("SELECT "+decision));
const proposal={p_action:"proposed",p_expected_event:null,p_expected_digest:cs.digest,p_decision:decisionData,p_reason:null};
await denyPed(7,"council_write",proposal);
const proposed=await cmd(6,"council_write",proposal);assert.equal(proposed.action,"proposed");
const confirm="SELECT schoolnet_private.r25_ped_council_write("+args+",'confirmed',"+lit(proposed.eventId)+","+lit(cs.digest)+",NULL,NULL)";
exec(owner(6,confirm),/R25_PED_WRITE_DENIED/);
const confirmation=(await readPed(7)).council;assert.equal(confirmation.canConfirm,true);assert.equal(confirmation.eventId,proposed.eventId);
const confirmationParams={p_action:"confirmed",p_expected_event:proposed.eventId,p_expected_digest:confirmation.expectedDigest,p_decision:null,p_reason:null};
await denyPed(6,"council_write",confirmationParams);await denyPed(7,"council_write",{...confirmationParams,p_expected_event:q(99).slice(1,-1)});
assert.equal((await cmd(7,"council_write",confirmationParams)).action,"confirmed");
// A general appreciation change makes the confirmed council stale.
// Require a fresh explicit return, proposal and confirmation.
const generalAgain=await cmd(6,"appreciation_write",{...generalWrite,p_expected:generalSaved.eventId,p_body:"QA synthèse finale"});
const staleCouncil=(await readPed(7)).council;assert.equal(staleCouncil.state,"stale");assert.equal(staleCouncil.canReturn,true);assert.equal((await readPed(6)).canSubmit,false);
await denyPed(6,"submit",{p_key:"qa-stale-council",p_expected_digest:"a".repeat(64),p_ack_unknown:true});
const returned=await cmd(7,"council_write",{p_action:"returned",p_expected_event:staleCouncil.eventId,p_expected_digest:null,p_decision:null,p_reason:"QA appréciation modifiée"});
const newCouncil=(await readPed(6)).council;assert.equal(newCouncil.state,"returned");assert.equal(newCouncil.canPropose,true);assert.notEqual(newCouncil.expectedDigest,cs.digest);
const reproposed=await cmd(6,"council_write",{...proposal,p_expected_event:returned.eventId,p_expected_digest:newCouncil.expectedDigest});
assert.equal((await cmd(7,"council_write",{...confirmationParams,p_expected_event:reproposed.eventId,p_expected_digest:newCouncil.expectedDigest})).action,"confirmed");
ready=get(7);assert.equal(ready.state,"ready");assert.equal(ready.source.averageOn20,14);assert.equal(ready.source.professional.ranking.rank,1);assert.equal(ready.source.professional.attendance.state,"no_sessions");
const submit=(ack=true,d=ready.digest)=>"SELECT schoolnet_private.r25_ped_submit("+args+",'qa-open-key',"+lit(d)+","+ack+")";
exec(owner(7,submit()),/R25_PED_WRITE_DENIED/);exec(owner(6,submit(false)),/R25_PED_ATTENDANCE_ACK/);exec(owner(6,submit(true,"a".repeat(64))),/R25_PED_SOURCE_CHANGED/);
const submissionControls=await readPed(6);
assert.equal(submissionControls.canSubmit,true);assert.equal(submissionControls.liveDigest,ready.digest);assert.equal(submissionControls.requiresAttendanceAck,true);
assert.deepEqual(submissionControls.preview,ready.source);assert.equal(submissionControls.caseId,null);assert.equal((await readPed(7)).canSubmit,false);
const submitParams={p_key:"qa-open-key",p_expected_digest:submissionControls.liveDigest,p_ack_unknown:true};
await denyPed(7,"submit",submitParams);await denyPed(6,"submit",{...submitParams,p_ack_unknown:false});await denyPed(6,"submit",{...submitParams,p_expected_digest:"a".repeat(64)});
const submitted=await cmd(6,"submit",submitParams);assert.equal(submitted.version,2);assert.equal(submitted.state,"submitted");assert.equal(submitted.scopeId,registered);assert.equal((await cmd(6,"submit",submitParams)).replayed,true);
cid=lit(submitted.caseId);
const submittedRead=await readPed(7),submittedTeacher=await readPed(6);
assert.equal(submittedRead.canApprove,true);assert.equal(submittedRead.submittedDigest,ready.digest);assert.equal(submittedRead.sourceMatches,true);assert.deepEqual(submittedRead.preview,ready.source);assert.equal(submittedRead.identity.identity.canEdit,false);assert.equal(submittedRead.council.canReturn,false);assert.equal(submittedTeacher.subjects[0].canRevoke,false);assert.equal(submittedTeacher.canSubmit,false);assert.equal(submittedTeacher.canApprove,false);
await denyPed(7,"identity_write",identityParams);await denyPed(6,"subject_write",signParams);
assert.equal((await cmd(6,"appreciation_read",genRead)).canWrite,false);assert.equal((await cmd(6,"appreciation_read",subRead)).canWrite,false);
await denyPed(6,"appreciation_write",{...generalWrite,p_expected:generalAgain.eventId,p_body:"QA forbidden after submit"});
await denyPed(6,"appreciation_write",{p_subject:subId,p_expected:subjectSaved.eventId,p_body:"QA forbidden after submit"});
exec(asRole(6,legacy(period,subject,lit(subjectSaved.eventId),"QA blocked after submit")),/R25_APPRECIATION_LEGACY_BLOCKED/);
exec(asRole(6,legacy(period,"NULL",lit(generalAgain.eventId),"QA blocked after submit")),/R25_APPRECIATION_LEGACY_BLOCKED/);
assert.equal((await readPed(7)).sourceMatches,true);
assert.deepEqual(submittedRead.preview.comments.map(x=>x.body).sort(),["QA synthèse finale","QA travail actualisé"].sort());
const approvedProcedure=await testRevisionSubmission({exec,claims,lit,q,school,registered,cid,ready,cmd,denyPed,pedReject,core});
if(revisedPdf){
 const originalDigest=ready.digest;
 exec("BEGIN; SET LOCAL ROLE authenticated; "+approvedProcedure+" SET CONSTRAINTS ALL IMMEDIATE; RESET ROLE; COMMIT;");
 ready=get(7);assert.equal(ready.state,"ready");assert.notEqual(ready.digest,originalDigest);
 assert.equal((await pedCall(7,"list",ped.list))[0].caseVersion,6);
 const actual=await cmd(7,"revision_read",{p_revision:null});assert.equal(actual.documentRevision,2);assert.equal(actual.caseState,"approved");assert.equal(actual.submittedDigest,ready.digest);
 assert.equal((await cmd(7,"revision_read",{p_revision:1})).selectedDigest,originalDigest);
 console.log("PASS actual approved R2 committed only in the disposable fixture");
}else{
const approve="SELECT schoolnet_private.r25_ped_approve("+cid+",2,'qa-approve-key',"+lit(ready.digest)+")";
exec(owner(6,approve),/R25_PED_WRITE_DENIED/);exec(owner(9,approve),/R25_PED_WRITE_DENIED/);exec(owner(7,identityWrite),/R25_PED_CASE_ALREADY_SUBMITTED/);
exec("BEGIN; UPDATE public.assessment_submissions SET score=15; "+claims(7)+approve+"; ROLLBACK;",/R25_PED_SOURCE_CHANGED/);
const approveParams={p_case:submitted.caseId,p_version:2,p_key:"qa-approve-key",p_expected_digest:submittedRead.submittedDigest};
await denyPed(6,"approve",approveParams);await denyPed(9,"approve",approveParams);await denyPed(7,"approve",{...approveParams,p_case:q(99).slice(1,-1)});await denyPed(7,"approve",{...approveParams,p_expected_digest:"a".repeat(64)});
const accepted=await cmd(7,"approve",approveParams);assert.equal(accepted.state,"approved");assert.equal(accepted.version,3);assert.equal(accepted.scopeId,registered);assert.equal((await cmd(7,"approve",approveParams)).replayed,true);
const approvedRead=await readPed(7);assert.equal(approvedRead.caseId,submitted.caseId);assert.equal(approvedRead.caseVersion,3);assert.equal(approvedRead.canApprove,false);assert.equal(approvedRead.canSubmit,false);assert.equal(approvedRead.sourceMatches,true);assert.deepEqual(approvedRead.preview,ready.source);
assert.equal((await pedCall(7,"list",ped.list))[0].caseState,"approved");
console.log("PASS R25 PEDAGOGICAL API LIFECYCLE: identity, exact subject visa, council proposal/confirmation, frozen submit and approve through nominated original-session RPCs, no preparation after submit");
}
}finally{ped.close();}
const verify="SELECT schoolnet_private.r25_verify_approved_source("+cid+")";
const verified=JSON.parse(exec(owner(7,verify)));assert.equal(verified.documentRevision,revisedPdf?2:1);assert.equal(verified.sourceDigest,ready.digest);
exec(owner(6,verify),/R25_PED_SCOPE_DENIED/);
exec("BEGIN; UPDATE public.assessment_submissions SET score=15; "+claims(7)+verify+"; ROLLBACK;",/S4G6B_OBSOLETE_SOURCE/);
exec("BEGIN; UPDATE public.schoolnet_school_memberships SET revoked_at=clock_timestamp() WHERE id="+tm+"; "+claims(7)+verify+"; ROLLBACK;",/R25_PED_SCOPE_DENIED/);
exec(owner(7,"UPDATE schoolnet_private.school_bulletin_v2_cases SET r25_scope_id=NULL WHERE id="+cid),/R25_PED_MARKER_IMMUTABLE/);
assert.equal(exec("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_cases WHERE r25_scope_id="+lit(registered)),"1");
assert.equal(exec("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_snapshots WHERE r25_scope_id="+lit(registered)+" AND source_digest=encode(sha256(convert_to(source_projection::text,'UTF8')),'hex')"),revisedPdf?"2":"1");
if(!revisedPdf){
assert.equal(exec("SELECT string_agg(action,',' ORDER BY to_version) FROM schoolnet_private.school_bulletin_v2_events WHERE case_id="+cid),"case_opened,review_submitted,approval_granted");
assert.equal(exec("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_subject_visa_events WHERE r25_scope_id="+lit(registered)),"2");
assert.equal(exec("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_council_events WHERE r25_scope_id="+lit(registered)),"5");
assert.equal(exec("SELECT count(*) FROM schoolnet_private.school_bulletin_pedagogical_draft_events WHERE r25_scope_id="+lit(registered)),"3");
}else{assert.equal(exec("SELECT string_agg(action,',' ORDER BY to_version) FROM schoolnet_private.school_bulletin_v2_events WHERE case_id="+cid),"case_opened,review_submitted,correction_requested,revision_started,review_submitted,approval_granted");}
assert.equal(exec("SELECT md5(pg_get_functiondef('schoolnet_private.s4g4_save_draft(uuid,uuid,uuid,uuid,uuid,uuid,text)'::regprocedure));"),legacyDraftDef);
assert.equal(exec("SELECT count(*) FROM schoolnet_private.school_student_identity_events WHERE r25_scope_id="+lit(registered)),"1");
assert.equal(exec("SELECT md5(pg_get_functiondef('schoolnet_private.s4g6a_scope(uuid,uuid,uuid,uuid)'::regprocedure));"),priorDef);
assert.equal(exec("SELECT count(*) FROM unnest(ARRAY['anon','authenticated','service_role']) r CROSS JOIN pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='schoolnet_private' AND p.proname LIKE 'r25_%' AND has_function_privilege(r,p.oid,'EXECUTE');"),"0");
assert.equal(exec("SELECT count(*) FROM unnest(ARRAY['anon','authenticated','service_role']) r CROSS JOIN unnest(ARRAY['schoolnet_private.school_bulletin_v2_policy_versions','schoolnet_private.school_bulletin_v2_snapshots','schoolnet_private.school_bulletin_v2_cases','schoolnet_private.school_bulletin_v2_events','schoolnet_private.school_bulletin_v2_subject_visa_events','schoolnet_private.school_bulletin_v2_council_events','schoolnet_private.school_student_identity_events']) t WHERE has_table_privilege(r,t,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') OR has_any_column_privilege(r,t,'SELECT,INSERT,UPDATE,REFERENCES');"),"0");
console.log("PASS R25 PHYSICAL WRITERS: "+mode+", exact original DDL, scoped policy/identity/subject/council, actual submission, immutable JSONB and approval, stale source denied, API dormant");

// Opt-in integrated SQL recipe; the original writer assertions above stay unchanged.
if(process.env.SCHOOLNET_R25_FULL_CIRCUIT==='true'){
 const {testPublication}=await import('./scoped-publication-disposable.mjs');
 testPublication({exec,owner,asRole,claims,q,lit,session,school,cid,registered,approver,teacher,ready,mode,cfg,verify,fn,cut,mig});
 if(!revisedPdf){
 // Closing the R25 scope must not restore the legacy edit path.
 const latest=exec("SELECT id FROM schoolnet_private.school_bulletin_pedagogical_draft_events WHERE r25_scope_id="+lit(registered)+" AND subject_id="+subject+" ORDER BY created_at DESC,id DESC LIMIT 1");
 exec(asRole(6,"SELECT public.schoolnet_bulletin_save_draft("+[school,period,cl,student,subject,lit(latest),"'QA blocked after closure'"].join(",")+")"),/R25_APPRECIATION_LEGACY_BLOCKED/);
 console.log("PASS R25 APPRECIATION LEGACY FENCE AFTER CLOSURE");
 }
}
