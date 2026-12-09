// CI-only integration: real GoTrue/JWT, PostgREST, Storage and actual Deno
// handlers with an actual rendered professional specimen. Never link or call
// a hosted project. Only fixture identifiers and loopback origins are adapted.
import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync,writeFileSync,mkdirSync,mkdtempSync,rmSync} from "node:fs";
import {spawn,spawnSync} from "node:child_process";
import {tmpdir} from "node:os";
import {join,resolve} from "node:path";
import {pathToFileURL} from "node:url";
import {randomUUID,randomBytes,createHash} from "node:crypto";
import {createClient} from "@supabase/supabase-js";
import {verifyDownload} from "../../supabase/functions/schoolnet-pilot-family-download/familyDownload.mjs";
import {buildProductionEdgePackages,PRODUCTION_ORIGIN} from "../../scripts/schoolnet-v8-s4g6c-edge-package.mjs";

assert.equal(process.env.CI,"true");
const apiPort=process.env.SCHOOLNET_C3_LOCAL_API_PORT??"55421";assert.ok(["55421","56521"].includes(apiPort));
const API="http://127.0.0.1:"+apiPort,PUB="http://127.0.0.1:55826",DOWNLOAD="http://127.0.0.1:55827",ORIGIN=PRODUCTION_ORIGIN;
const BUCKET="schoolnet-v2-pilot-private-pdf";
const cwd=resolve("tests/s4c3c35-supabase-ci"),container="supabase_db_schoolnet_s4c3c35_full_auth_http_ci";
function run(cmd,args,opts={}){
 const r=spawnSync(cmd,args,{encoding:"utf8",timeout:60000,maxBuffer:8_000_000,...opts});
 assert.equal(r.status,0,"Disposable command failed: "+cmd+" "+String(r.stderr??"").slice(0,1800));return r.stdout.trim();
}
const env=Object.fromEntries(run("supabase",["status","-o","env"],{cwd}).split(/\r?\n/).map(l=>l.match(/^([A-Z_]+)="?([^"]*)"?$/)).filter(Boolean).map(m=>[m[1],m[2]]));
assert.equal(env.API_URL,API);assert.ok(env.ANON_KEY&&env.SERVICE_ROLE_KEY);
assert.ok(run("docker",["ps","--format","{{.Names}}"]).split(/\r?\n/).includes(container));
const db=sql=>run("docker",["exec","-i",container,"psql","-X","-qAt","-U","postgres","-d","postgres","-v","ON_ERROR_STOP=1"],{input:sql});
assert.equal(db("SELECT CASE WHEN to_regclass('public.profiles') IS NULL AND to_regnamespace('schoolnet_private') IS NULL AND (SELECT count(*) FROM auth.users)=0 THEN 'PRISTINE' ELSE 'NOT_PRISTINE' END;"),"PRISTINE");
const opts={auth:{persistSession:false,autoRefreshToken:false}};
const service=createClient(API,env.SERVICE_ROLE_KEY,opts),anon=createClient(API,env.ANON_KEY,opts);
async function user(){
 const email="qa-"+randomUUID()+"@example.test",password=randomBytes(24).toString("hex");
 const c=await service.auth.admin.createUser({email,password,email_confirm:true});assert.ok(!c.error&&c.data.user,"create fictitious account");
 const client=createClient(API,env.ANON_KEY,opts),login=await client.auth.signInWithPassword({email,password});
 assert.ok(!login.error&&login.data.session,"genuine GoTrue session");
 return {id:c.data.user.id,token:login.data.session.access_token,client};
}
const id=x=>"00000000-0000-4000-8000-"+String(x).padStart(12,"0");
const professionalScope={schoolId:"815e981c-b28a-4007-8f1a-7c5d53b7923e",schoolYearId:"9583e1c8-528e-42f8-ac43-197da5a988d0",classId:"87c9efab-0a3d-4926-b713-cea0e35c0e32",periodId:"1908827c-7349-442c-9ff8-8ff33835636e",studentId:"3610b265-040c-48b8-8a52-15da7d2185be"};
function professionalFixture(){
 const sha="a".repeat(64),subjects=[{subjectId:id(21),subjectName:"Français",coefficient:2,averageOn20:20,state:"ready"},{subjectId:id(22),subjectName:"Mathématiques",coefficient:4,averageOn20:20,state:"ready"}];
 const comments=subjects.map((r,n)=>({id:id(30+n),subjectId:r.subjectId,body:n?"Excellent travail, poursuivez vos efforts.":"Très bon travail. Participation régulière.",authorName:"Enseignant fictif",createdAt:"2026-12-04T10:00:00Z"})).concat([{id:id(32),subjectId:null,body:"Un trimestre très satisfaisant. Continuez sur cette lancée.",authorName:"Professeur fictif",createdAt:"2026-12-04T10:00:00Z"}]);
 const identity={officialName:"KOUADIO EXEMPLE (élève fictif)",schoolName:"Collège Test Code Auto",className:"6e A",schoolYearName:"2026-2027",periodName:"T1 - Premier trimestre",nationalMatricule:"SPECIMEN-001",birthDate:"2014-01-02",birthPlace:"Ville fictive",schoolGender:"male",repeatingStatus:"no",recordId:id(40),recordVersion:1,photoState:"not_provided",photoSha256:null,internalEnrollmentNumber:null};
 const ranking={...professionalScope,state:"ready",rule:"COMPETITION_ROUNDED_2_V1",studentCount:1,readyCount:1,rank:1,tied:false,classMin:20,classAverage:20,classMax:20,subjects:subjects.map(r=>({subjectId:r.subjectId,rank:1,tied:false}))};
 const attendance={state:"no_sessions",closedSessions:0,observedSessions:0,unfinishedSessions:0,cancelledSessions:0,unusableClosedSessions:0,unlinkedSessions:0,overlap:false,present:null,justifiedAbsences:null,unjustifiedAbsences:null,pendingAbsences:null,late:null,pendingLateJustifications:null,justifiedMinutes:null,unjustifiedMinutes:null,pendingMinutes:null,lateMinutes:null};
 return {...professionalScope,caseId:id(1),snapshotId:id(2),documentRevision:2,sourceDigest:sha,caseState:"approved",projection:{...professionalScope,projection:"schoolnet_v2_pedagogical_draft_v1",state:"ready",previewOnly:true,pedagogicalScoped:true,documentState:"provisional",principalMandateId:id(3),sourceEvidenceDigest:sha,expectedSubjects:2,readySubjects:2,averageOn20:20,subjects,comments,professional:{format:"SCHOOLNET_PROFESSIONAL_A4_V1",pilotOnly:true,identity,ranking,cohortDigest:sha,subjectVisas:subjects.map((r,n)=>({subjectId:r.subjectId,eventId:id(50+n),teacherName:"Enseignant fictif",teacherId:id(60),draftId:comments[n].id,sourceDigest:sha,visaAt:"2026-12-04T10:00:00Z"})),council:{eventId:id(70),sourceDigest:sha,decision:{councilDate:"2026-12-04",reference:"QA-PV-001",appreciation:"Excellent trimestre. Encouragements du conseil.",distinction:"honor_encouragement",workSanction:"none",attendanceSanction:"none"}},attendance,attendanceDigest:sha,attendancePolicy:"OBSERVED_ONLY_NOT_CERTIFIED",periodStartsOn:"2026-09-15",periodEndsOn:"2026-12-18",principalName:"Professeur fictif"}}};
}
const q=x=>"'"+String(x).replaceAll("'","''")+"'";
const uuid=x=>q(x)+"::uuid";
const read=p=>readFileSync(p,"utf8");
const migration=p=>read("supabase/migrations/"+p);
const old=migration("20261201155247_schoolnet_v8_s4g6a_hosted_pedagogical_pilot.sql");
const pdf=migration("20261202081748_schoolnet_v8_s4g6b_hosted_private_pdf.sql");
const prof=migration("20261207075505_schoolnet_v8_s4g6b25_professional_pdf.sql");
const drafts=migration("20261201130823_schoolnet_v8_s4g4a_pedagogical_bulletin_drafts.sql");
const principal=migration("20261201121434_schoolnet_v8_s4g1_class_principal_mandate.sql");
function slice(s,a,b){const i=s.indexOf(a),j=s.indexOf(b,i+a.length);assert.ok(i>=0&&j>i,a);return s.slice(i,j);}
function fn(s,n){
 const i=s.indexOf("CREATE FUNCTION schoolnet_private."+n+"(");assert.ok(i>=0,n);
 const tail=s.slice(i),m=/\bAS\s+(\$[a-zA-Z_0-9]*\$)/i.exec(tail);assert.ok(m,n);
 const j=tail.indexOf(m[1]+";",m.index+m[0].length);assert.ok(j>0,n);return tail.slice(0,j+m[1].length+1)+"\n";
}
const locks=fn(prof,"s4g6b25_lock_sources");
const tables=locks.match(/LOCK TABLE ([\s\S]*?) IN SHARE MODE NOWAIT;/)[1].split(",").map(s=>s.trim());
assert.equal(tables.length,29);
assert.ok(tables.every(t=>/^(public|schoolnet_private)\.[a-z][a-z0-9_]*$/.test(t)));

const candidates=[
 "s4g6c2a_publication_authorization","s4g6c2b_publication_final_check","s4g6c3a_specimen_publication","s4g6c3b_family_download","s4g6c3c_publication_api"
];
const prefix="schoolnet_bulletin_v2_pilot_";
async function rpc(u,name,body={}){
 const key=u===service?env.SERVICE_ROLE_KEY:env.ANON_KEY,token=u===service?env.SERVICE_ROLE_KEY:u?.token??env.ANON_KEY;
 const response=await fetch(API+"/rest/v1/rpc/"+prefix+name,{method:"POST",headers:{apikey:key,Authorization:"Bearer "+token,"Content-Type":"application/json"},body:JSON.stringify(body),signal:AbortSignal.timeout(25000)});
 return {status:response.status,data:await response.json().catch(()=>null)};
}
function ok(r,label="RPC"){assert.ok(r.status>=200&&r.status<300,label+" failed: "+r.status+" "+String(r.data?.code??"")+" "+String(r.data?.message??""));return r.data;}
function deny(r,label="RPC"){assert.ok([400,401,403,404,409,422].includes(r.status),label+" must be denied, got "+r.status);}
function callEdge(url,u,body,origin=ORIGIN){
 return fetch(url,{method:"POST",headers:{Origin:origin,"Content-Type":"application/json",...(u?{Authorization:"Bearer "+u.token}:{})},body:JSON.stringify(body),signal:AbortSignal.timeout(30000)});
}
async function rejected(url,u,body,label){const r=await callEdge(url,u,body);assert.ok([400,401,403,409].includes(r.status),label+" must be denied: "+r.status);assert.doesNotMatch(r.headers.get("content-type")??"",/application\/pdf/);}
async function untilReady(url,child,diagnostic){
 for(let i=0;i<150;i++){
  if(child.exitCode!==null)break;
  try{const r=await fetch(url,{method:"OPTIONS",headers:{Origin:ORIGIN},signal:AbortSignal.timeout(1000)});if(r.status===204)return;}catch{}
  await new Promise(r=>setTimeout(r,400));
 }
 throw Error("Local Deno handler not ready: "+diagnostic());
}
test("C3 integrated: genuine sessions, private rendered PDF, authorize/request/finalize, family list/download and withdrawal",async t=>{
 const temp=mkdtempSync(join(tmpdir(),"schoolnet-c3-http-"));const children=[];
 t.after(()=>{for(const c of children)if(c.exitCode===null)c.kill();rmSync(temp,{recursive:true,force:true});});
 const [teacher,admin,authorizer,publisher,student,parent,otherParent,otherStudent]=await Promise.all(Array.from({length:8},()=>user()));
 const sc=randomUUID(),yr=randomUUID(),cl=randomUUID(),pe=randomUUID(),tm=randomUUID(),am=randomUUID(),sm=randomUUID(),auMem=randomUUID(),puMem=randomUUID(),principalId=randomUUID(),subject=randomUUID(),assignment=randomUUID(),policyId=randomUUID(),caseId=randomUUID(),snapshot=randomUUID(),oldSnapshot=randomUUID(),art=randomUUID(),oldArt=randomUUID(),parentLink=randomUUID(),otherLink=randomUUID(),parentGrant=randomUUID(),studentGrant=randomUUID();
 const mapping=new Map([[professionalScope.schoolId,sc],[professionalScope.schoolYearId,yr],[professionalScope.classId,cl],[professionalScope.periodId,pe],[professionalScope.studentId,student.id],["d93e36b4-c161-4855-a825-8978ecd7b744",teacher.id],["616cd60a-5d06-4451-8e85-9fcc583f2774",admin.id],["f1e17723-8b9f-464a-8a62-7d16fb7e948c",tm],["09b47a6f-388b-4392-9f1c-6951f59a5f90",am]]);
 const local=s=>{for(const [a,b] of mapping)s=s.replaceAll(a,b);return s.replaceAll("Collège Test Code Auto","Collège QA isolé").replaceAll("SCH-000001","QA-LOCAL");};
 const grants=local(fn(old,"s4g4b_has_grant"));assert.ok(grants.includes(am)&&grants.includes(tm));
 // Retain real Supabase auth/storage schemas and native claims functions.
 // Only the academic evidence tables and upstream package are fixtures.
 const fixtureSql=read("tests/s4g6c2/authorization-fixtures.sql");
 const schema=fixtureSql.slice(fixtureSql.indexOf("CREATE TABLE public.schoolnet_schools"),fixtureSql.indexOf("CREATE TABLE storage.buckets"));
 assert.ok(schema.startsWith("CREATE TABLE public.schoolnet_schools")&&!schema.includes("CREATE TABLE auth."));
 db("CREATE SCHEMA schoolnet_private; CREATE SCHEMA schoolnet_pdf_worker_private; REVOKE ALL ON SCHEMA schoolnet_private FROM PUBLIC,anon,authenticated,service_role; GRANT USAGE ON SCHEMA schoolnet_private TO authenticated; REVOKE ALL ON SCHEMA schoolnet_pdf_worker_private FROM PUBLIC,anon,authenticated; GRANT USAGE ON SCHEMA schoolnet_pdf_worker_private TO service_role;\n"+schema);
 // Version-specific Storage columns: use exact hosted fingerprint when
 // supported; absent columns in the disposable Storage version mean null/false.
 const cols=new Set(db("SELECT column_name FROM information_schema.columns WHERE table_schema='storage' AND table_name='objects';").split(/\r?\n/));
 let fingerprint=fn(pdf,"s4g6b_object_fingerprint");
 if(!cols.has("archived_at"))fingerprint=fingerprint.replace("o.archived_at IS NULL","(to_jsonb(o)->>'archived_at') IS NULL");
 if(!cols.has("is_delete_marker"))fingerprint=fingerprint.replace("COALESCE(o.is_delete_marker,false)=false","COALESCE((to_jsonb(o)->>'is_delete_marker')::boolean,false)=false");
 db(local(slice(principal,"CREATE TABLE schoolnet_private.school_class_principal_mandates","-- Snapshot the membership")
 +slice(old,"CREATE TABLE schoolnet_private.school_bulletin_v2_policy_versions","CREATE FUNCTION schoolnet_private.s4g6a_scope")
 +slice(pdf,"CREATE TABLE schoolnet_private.school_bulletin_v2_pdf_artifacts","CREATE FUNCTION schoolnet_private.s4g6b_approved_source")
 +fn(drafts,"s4g4_student_current")+fn(principal,"s4g1_principal_effective")+fn(old,"s4g4b_has_grant")+fn(prof,"s4g6b25_session")+fingerprint
 +tables.map(t=>"CREATE TABLE IF NOT EXISTS "+t+"(id uuid);").join("\n")+"\n"+locks));
 const adminSql=read("supabase/proposals/s4c3c3_school_admin_official_general_averages_rpc.sql");
 db(local(read("tests/s4g6c2/final-check-fixtures.sql")+fn(principal,"s4g1_is_class_principal")+fn(adminSql,"c3c3_require_school_admin")
 +fn(drafts,"s4g4_read_scope")+fn(old,"s4g6a_scope")+fn(old,"s4g4b_current_snapshot")+fn(prof,"s4g6b25_approved_source")));
 db(read("tests/s4g6c3/family-download-fixtures.sql").replace("ALTER TABLE auth.users ADD COLUMN raw_app_meta_data jsonb NOT NULL DEFAULT '{}'::jsonb;",""));
 // No default public function/table permissions for the synthetic academic
 // schema. Only the candidate's explicit endpoint grants will be installed.
 db("REVOKE ALL ON ALL TABLES IN SCHEMA public,schoolnet_private FROM PUBLIC,anon,authenticated,service_role; REVOKE ALL ON ALL FUNCTIONS IN SCHEMA schoolnet_private FROM PUBLIC,anon,authenticated,service_role;");
 for(const n of candidates)db(local(read("supabase/proposals/"+n+"_CANDIDATE_ONLY.sql")));
 const roles=[[teacher,"teacher"],[admin,"school_admin"],[authorizer,"school_admin"],[publisher,"school_admin"],[student,"student"],[parent,"parent"],[otherParent,"parent"],[otherStudent,"student"]];
 db(`
 INSERT INTO public.schoolnet_schools VALUES(${q(sc)},'QA-LOCAL','Collège QA isolé','active');
 INSERT INTO public.school_years VALUES(${q(yr)});
 INSERT INTO public.classes VALUES(${q(cl)},${q(sc)},${q(yr)},'6e A','school');
 INSERT INTO schoolnet_private.school_grading_periods VALUES(${q(pe)},${q(sc)},${q(yr)},'T1');
 INSERT INTO public.profiles VALUES ${roles.map(([u,r])=>"("+q(u.id)+","+q(r)+")").join(",")};
 INSERT INTO public.schoolnet_school_memberships VALUES
 (${q(tm)},${q(sc)},${q(teacher.id)},'teacher','active','2026-11-20T08:29:51.891837+00:00',NULL),
 (${q(am)},${q(sc)},${q(admin.id)},'school_admin','active','2026-11-10T13:09:34.471885+00:00',NULL),
 (${q(sm)},${q(sc)},${q(student.id)},'student','active',now(),NULL),
 (${q(auMem)},${q(sc)},${q(authorizer.id)},'school_admin','active',now(),NULL),
 (${q(puMem)},${q(sc)},${q(publisher.id)},'school_admin','active',now(),NULL);
 INSERT INTO public.schoolnet_school_student_class_assignments VALUES(gen_random_uuid(),${q(sc)},${q(cl)},${q(yr)},${q(student.id)},'active',NULL);
 INSERT INTO public.academic_subjects VALUES(${q(subject)},${q(sc)},true);
 INSERT INTO public.schoolnet_school_teacher_subject_assignments VALUES(${q(assignment)},${q(sc)},${q(cl)},${q(yr)},${q(teacher.id)},${q(subject)},'active',now(),NULL);
 INSERT INTO schoolnet_private.school_class_principal_mandates(id,school_id,class_id,school_year_id,teacher_id,membership_id,membership_assigned_at,assignment_snapshot,granted_by,grant_reason)
 SELECT ${q(principalId)},${q(sc)},${q(cl)},${q(yr)},${q(teacher.id)},m.id,m.assigned_at,jsonb_build_object(a.id::text,to_jsonb(a.assigned_at)),${q(admin.id)},'QA fictif'
 FROM public.schoolnet_school_memberships m CROSS JOIN public.schoolnet_school_teacher_subject_assignments a WHERE m.id=${q(tm)} AND a.id=${q(assignment)};
 INSERT INTO schoolnet_private.school_bulletin_v2_grants(school_id,user_id,capability,valid_from,valid_until,mandate_verified)
 VALUES(${q(sc)},${q(teacher.id)},'submit',now()-interval '1 day',now()+interval '1 day',true),(${q(sc)},${q(admin.id)},'decide',now()-interval '1 day',now()+interval '1 day',true);
 INSERT INTO schoolnet_private.school_bulletin_v2_policy_versions(id,school_id,school_year_id,class_id,period_id,revision,required_fields,status,approved_at)
 VALUES(${q(policyId)},${q(sc)},${q(yr)},${q(cl)},${q(pe)},'QA','["subject_appreciations","general_appreciation"]','approved',now());
 INSERT INTO public.parent_links VALUES(${q(parentLink)},${q(parent.id)},${q(student.id)}),(${q(otherLink)},${q(otherParent.id)},${q(student.id)});
 `);
 const rendererPath=join(temp,"renderer.mjs");writeFileSync(rendererPath,local(read("supabase/functions/schoolnet-pilot-bulletin-pdf/schoolnetProfessionalPdf.mjs")));
 const {renderProfessionalPilotBulletin}=await import(pathToFileURL(rendererPath).href);
 function sample(revision,snap){
  const src=JSON.parse(local(JSON.stringify(professionalFixture())));
  src.caseId=caseId;src.snapshotId=snap;src.documentRevision=revision;src.projection.principalMandateId=principalId;
  src.projection.professional.identity.officialName="ELEVE FICTIF QA";
  src.projection.professional.identity.nationalMatricule=null;
  src.projection.professional.council.decision.reference="QA-PV-R"+revision;
  const projection=q(JSON.stringify(src.projection))+"::jsonb";
  src.sourceDigest=db("SELECT encode(sha256(convert_to(("+projection+")::text,'UTF8')),'hex');");
  assert.match(src.sourceDigest,/^[0-9a-f]{64}$/);
  const rendered=renderProfessionalPilotBulletin(src);
  assert.ok(rendered.bytes.length>500&&rendered.pages>=1);
  const path=[sc,yr,cl,pe,caseId,"revision-"+revision+"-"+src.sourceDigest+"-"+rendered.sha256+".pdf"].join("/");
  return {src,projection,rendered,path};
 }
 const current=sample(3,snapshot),historical=sample(2,oldSnapshot);
 const made=await service.storage.createBucket(BUCKET,{public:false,fileSizeLimit:1048576,allowedMimeTypes:["application/pdf"]});assert.ok(!made.error,"private test bucket");
 for(const obj of [current,historical]){
  const up=await service.storage.from(BUCKET).upload(obj.path,obj.rendered.bytes,{contentType:"application/pdf",upsert:false});assert.ok(!up.error,"upload rendered specimen");
  obj.fp=db("SELECT schoolnet_private.s4g6b_object_fingerprint("+q(obj.path)+","+obj.rendered.bytes.length+");");
  assert.match(obj.fp,/^[0-9a-f]{64}$/);
 }
 const snapValues=obj=>[obj.src.snapshotId,sc,yr,cl,pe,student.id,policyId].map(q).join(",")+","+obj.projection+","+q(obj.src.sourceDigest)+","+obj.src.documentRevision;
 const artValues=(obj,aid,version)=>[aid,sc,caseId,obj.src.snapshotId].map(q).join(",")+","+obj.src.documentRevision+","+[obj.path,obj.rendered.sha256,obj.src.sourceDigest].map(q).join(",")+","+obj.rendered.bytes.length+","+q(obj.fp)+","+q(admin.id)+","+version;
 db(`
 INSERT INTO schoolnet_private.school_bulletin_v2_snapshots(id,school_id,school_year_id,class_id,period_id,student_id,policy_id,source_projection,source_digest,document_revision)
 VALUES(${snapValues(historical)}),(${snapValues(current)});
 INSERT INTO schoolnet_private.school_bulletin_v2_cases(id,school_id,school_year_id,class_id,period_id,student_id,snapshot_id,state,requester_id,approver_id,row_version,open_key,document_revision)
 VALUES(${q(caseId)},${q(sc)},${q(yr)},${q(cl)},${q(pe)},${q(student.id)},${q(snapshot)},'approved',${q(teacher.id)},${q(admin.id)},11,'qa-approved-case',3);
 INSERT INTO schoolnet_private.school_bulletin_v2_events(school_id,case_id,actor_id,action,from_state,to_state,from_version,to_version,idempotency_key)
 VALUES(${q(sc)},${q(caseId)},${q(admin.id)},'approval_granted','submitted','approved',6,7,'qa-old-approval'),(${q(sc)},${q(caseId)},${q(admin.id)},'approval_granted','submitted','approved',10,11,'qa-new-approval');
 INSERT INTO schoolnet_private.qa_live_projection VALUES(${q(sc)},${q(pe)},${q(cl)},${q(student.id)},${current.projection});
 INSERT INTO schoolnet_private.school_bulletin_v2_pdf_artifacts(id,school_id,case_id,snapshot_id,document_revision,object_path,pdf_sha256,source_digest,bytes,object_fingerprint,prepared_by,prepared_case_version)
 VALUES(${artValues(historical,oldArt,7)}),(${artValues(current,art,11)});
 INSERT INTO schoolnet_private.school_bulletin_v2_pilot_visas(artifact_id,actor_id,case_version,pdf_sha256)
 VALUES(${q(oldArt)},${q(admin.id)},7,${q(historical.rendered.sha256)}),(${q(art)},${q(admin.id)},11,${q(current.rendered.sha256)});
 INSERT INTO schoolnet_private.school_bulletin_v2_publication_mandates(school_id,case_id,user_id,membership_id,membership_assigned_at,capability,decision_reference,valid_from,valid_until)
 SELECT ${q(sc)},${q(caseId)},m.user_id,m.id,m.assigned_at,c.cap,'QA decision fictive',now()-interval '1 minute',now()+interval '1 day'
 FROM public.schoolnet_school_memberships m CROSS JOIN (VALUES ('authorize_publication',${uuid(auMem)}),('execute_publication',${uuid(puMem)}),('withdraw',${uuid(puMem)})) c(cap,mid) WHERE m.id=c.mid;
 NOTIFY pgrst,'reload schema';
 `);
 const history=()=>db(["school_bulletin_v2_cases","school_bulletin_v2_snapshots","school_bulletin_v2_pdf_artifacts","school_bulletin_v2_pilot_visas","school_bulletin_v2_events"].map(n=>"SELECT md5(string_agg(to_jsonb(x)::text,'|' ORDER BY id)) FROM schoolnet_private."+n+" x;").join("\n"));
 const before=history();
 let ready=false;for(let i=0;i<60;i++){const r=await rpc(admin,"publication_controls");if(r.status!==404&&r.data?.code!=="PGRST202"){assert.equal(ok(r).available,true);ready=true;break;}await new Promise(r=>setTimeout(r,250));}assert.ok(ready,"PostgREST schema loaded");
 const secretValues=[env.ANON_KEY,env.SERVICE_ROLE_KEY,...roles.map(([u])=>u.token)];
 function launch(name,port){
  const dir=join(temp,name);mkdirSync(dir,{recursive:true});
  const bundle=buildProductionEdgePackages().find(b=>b.name===name);assert.ok(bundle&&bundle.verify_jwt);
  for(const {name:f,content} of bundle.files){
   let body=local(content);
   if(f==="index.ts")body=body.replace('https://anttmbhaphkhmkoqsofd.supabase.co',API).replace("Deno.serve(create",`Deno.serve({hostname:"127.0.0.1",port:${port}},create`);
   assert.ok(!body.includes("anttmbhaphkhmkoqsofd.supabase.co"));writeFileSync(join(dir,f),body);
  }
  const child=spawn("deno",["run","--no-check","--allow-net=127.0.0.1:"+apiPort+",127.0.0.1:"+port,"--allow-env","--allow-read="+temp,join(dir,"index.ts")],
   {cwd:temp,env:{PATH:process.env.PATH,HOME:process.env.HOME,DENO_DIR:join(temp,"cache"),SUPABASE_URL:API,SUPABASE_ANON_KEY:env.ANON_KEY,SUPABASE_SERVICE_ROLE_KEY:env.SERVICE_ROLE_KEY},stdio:["ignore","ignore","pipe"]});
  children.push(child);let diag="";child.stderr.on("data",b=>{diag=(diag+String(b)).slice(-2500);});
  const diagnostic=()=>secretValues.reduce((x,key)=>x.replaceAll(key,"[redacted]"),diag);
  return untilReady("http://127.0.0.1:"+port,child,diagnostic);
 }
 await launch("schoolnet-pilot-family-download",55827);
 await launch("schoolnet-pilot-publication",55826);
 const list=u=>rpc(u,"my_published_bulletins");
 const control=u=>rpc(u,"publication_controls");
 const sha=current.rendered.sha256;
 const authorizationBody={p_case:caseId,p_version:11,p_sha:sha,p_action:"authorize",p_expected:null,p_key:randomUUID(),p_reason:null};
 const downloadBody={caseId,publicationId:randomUUID()};
 await t.test("actual JWT roles, ACL and no access before publication",async()=>{
  deny(await control(null),"anonymous controls");deny(await list(null),"anonymous list");
  assert.deepEqual(ok(await control(otherParent)),{available:false});
  assert.equal(ok(await control(authorizer)).capabilities.authorize,true);
  assert.equal(ok(await control(publisher)).capabilities.request,true);
  assert.equal(ok(await control(admin)).capabilities.finalize,true);
  assert.deepEqual(ok(await list(parent)),[]);assert.deepEqual(ok(await list(student)),[]);
  deny(await rpc(admin,"publication_authorize",authorizationBody),"approver cannot authorize own approval");
  deny(await rpc(parent,"publication_authorize",authorizationBody),"parent cannot authorize");
  const direct=await anon.storage.from(BUCKET).download(current.path);assert.ok(direct.error);
  assert.ok((await parent.client.storage.from(BUCKET).download(current.path)).error);
  assert.ok((await student.client.storage.from(BUCKET).download(current.path)).error);
  assert.ok((await parent.client.from("parent_links").insert({id:randomUUID(),parent_id:parent.id,student_id:otherStudent.id})).error);
  await rejected(DOWNLOAD,parent,downloadBody,"unpublished bulletin");
 });
 let authorization,request,publication;
 const releaseInput=()=>({caseId,version:11,requestId:request,sha256:sha,previousEventId:null,idempotencyKey:releaseKey});
 const releaseKey=randomUUID();
 await t.test("actual authorization and publisher request, then verified server publication",async()=>{
  const a=ok(await rpc(authorizer,"publication_authorize",authorizationBody),"authorize");authorization=a.eventId;assert.equal(a.status,"authorized_pending_checks");
  assert.equal(ok(await rpc(authorizer,"publication_authorize",authorizationBody)).replayed,true);
  const b={p_case:caseId,p_version:11,p_event:authorization,p_sha:sha,p_previous:null,p_key:randomUUID()};
  deny(await rpc(authorizer,"publication_request",b),"authorizer cannot request");
  deny(await rpc(parent,"publication_request",b),"parent cannot request");
  request=ok(await rpc(publisher,"publication_request",b),"publisher request").requestId;
  assert.equal(ok(await rpc(publisher,"publication_request",b)).replayed,true);
  deny(await rpc(publisher,"publication_preflight",{p_case:caseId,p_version:11,p_request:request,p_sha:sha}),"publisher cannot finalize");
  deny(await rpc(admin,"publication_file_receipt",{p_actor:admin.id,p_session:randomUUID(),p_exp:Math.floor(Date.now()/1000)+60,p_case:caseId,p_version:11,p_request:request,p_sha:sha,p_expected:null,p_key:releaseKey,p_content:"\\x"+current.rendered.bytes.toString("hex")}),"user cannot issue receipt");
  deny(await rpc(service,"publication_finalize",{p_receipt:randomUUID(),p_content:"\\x"+current.rendered.bytes.toString("hex")}),"service cannot finalize");
  await rejected(PUB,publisher,releaseInput(),"publisher cannot finalize");
  await rejected(PUB,admin,{...releaseInput(),path:current.path},"client supplied path");
  await rejected(PUB,admin,{...releaseInput(),sha256:historical.rendered.sha256},"historical SHA");
  // Actual final-source comparator rejects changed upstream fixture, then restored.
  db("UPDATE schoolnet_private.qa_live_projection SET source=source||'{\"marker\":\"changed\"}'::jsonb;");
  await rejected(PUB,admin,releaseInput(),"changed academic source");
  db("UPDATE schoolnet_private.qa_live_projection SET source="+current.projection+";");
  assert.equal(db("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_publication_events;"),"0");
  const r=await callEdge(PUB,admin,releaseInput());assert.equal(r.status,200,"actual publication transport");const data=await r.json();publication=data.eventId;
  assert.equal(data.status,"published_specimen");assert.equal(data.revision,3);assert.equal(data.replayed,false);assert.equal(data.recipientAccessRequiresVerification,true);assert.ok(!("receiptId" in data));
  const repeated=await callEdge(PUB,admin,releaseInput());assert.equal(repeated.status,200);const same=await repeated.json();assert.equal(same.eventId,publication);assert.equal(same.replayed,true);
  assert.equal(db("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_publication_events; SELECT count(*) FROM schoolnet_private.school_bulletin_v2_publication_receipt_uses;"),"1\n2");
  assert.deepEqual(ok(await list(parent)),[]);await rejected(DOWNLOAD,parent,{caseId,publicationId:publication},"no explicit test recipient");
 });
 const input=()=>({caseId,publicationId:publication});
 async function exactDownload(u){
  const r=await callEdge(DOWNLOAD,u,input());assert.equal(r.status,200,"actual private download");
  assert.match(r.headers.get("content-type"),/application\/pdf/);assert.match(r.headers.get("cache-control"),/no-store/);
  const bytes=Buffer.from(await r.arrayBuffer());assert.deepEqual(bytes,Buffer.from(current.rendered.bytes));assert.equal(createHash("sha256").update(bytes).digest("hex"),sha);
 }
 await t.test("real parent/student access, original rendered bytes, link and session revocation",async()=>{
  // Owner-only local assignment of fictitious recipients. No API can self-grant.
  db(`INSERT INTO schoolnet_private.school_bulletin_v2_family_test_access(id,school_id,case_id,recipient_id,recipient_role,parent_link_id,decision_reference,valid_from,valid_until)
  VALUES(${q(parentGrant)},${q(sc)},${q(caseId)},${q(parent.id)},'parent',${q(parentLink)},'QA parent',now()-interval '1 minute',now()+interval '1 day'),
  (${q(studentGrant)},${q(sc)},${q(caseId)},${q(student.id)},'student',NULL,'QA élève',now()-interval '1 minute',now()+interval '1 day');`);
  for(const u of [parent,student]){
   const rows=ok(await list(u));assert.equal(rows.length,1);assert.equal(rows[0].caseId,caseId);assert.equal(rows[0].publicationId,publication);assert.equal(rows[0].specimen,true);assert.ok(!("sha256" in rows[0])&&!("objectPath" in rows[0]));
   await exactDownload(u);
  }
  for(const u of [otherParent,otherStudent]){assert.deepEqual(ok(await list(u)),[]);await rejected(DOWNLOAD,u,input(),"other family");}
  await rejected(DOWNLOAD,parent,{caseId:randomUUID(),publicationId:publication},"different case");
  await rejected(DOWNLOAD,parent,{caseId,publicationId:randomUUID()},"different publication");
  await rejected(DOWNLOAD,null,input(),"anonymous download");
  assert.ok((await parent.client.storage.from(BUCKET).download(current.path)).error,"no direct bucket access even after publication");
  const foreign=await callEdge(DOWNLOAD,parent,input(),"https://foreign.example");assert.equal(foreign.status,403);
  db("DELETE FROM public.parent_links WHERE id="+uuid(parentLink)+";");
  assert.deepEqual(ok(await list(parent)),[]);await rejected(DOWNLOAD,parent,input(),"deleted link");
  const newLink=randomUUID();db("INSERT INTO public.parent_links VALUES("+[newLink,parent.id,student.id].map(q).join(",")+");");
  await rejected(DOWNLOAD,parent,input(),"recreated link is not the old authorized link");
  db("UPDATE schoolnet_private.school_bulletin_v2_family_test_access SET revoked_at=clock_timestamp(),revoke_reason='QA lien changé' WHERE id="+uuid(parentGrant)+";"+
   "INSERT INTO schoolnet_private.school_bulletin_v2_family_test_access(school_id,case_id,recipient_id,recipient_role,parent_link_id,decision_reference,valid_from,valid_until) VALUES("+[sc,caseId,parent.id,"parent",newLink,"QA nouveau lien"].map(q).join(",")+",now()-interval '1 minute',now()+interval '1 day');");
  await exactDownload(parent);await exactDownload(student);
  const signout=await parent.client.auth.signOut({scope:"local"});assert.ok(!signout.error);
  await rejected(DOWNLOAD,parent,input(),"revoked genuine session");
  await exactDownload(student);
 });
 await t.test("real withdrawal closes the remaining access and preserves proofs",async()=>{
  const body={p_case:caseId,p_expected:publication,p_key:randomUUID(),p_reason:"QA retrait motivé"};
  deny(await rpc(authorizer,"publication_withdraw",body),"no withdraw mandate");
  // Exercise byte verification on a distinct actual Storage object so the
  // withdrawal test remains independent and the current file stays intact.
  const probe=[sc,yr,cl,pe,randomUUID(),"revision-3-"+current.src.sourceDigest+"-"+sha+".pdf"].join("/");
  const bad=Buffer.from(current.rendered.bytes);bad[bad.length-20]^=1;
  const modified=await service.storage.from(BUCKET).upload(probe,bad,{contentType:"application/pdf",upsert:false});assert.ok(!modified.error);
  const raw=await fetch(API+"/storage/v1/object/authenticated/"+BUCKET+"/"+probe,{headers:{apikey:env.SERVICE_ROLE_KEY,Authorization:"Bearer "+env.SERVICE_ROLE_KEY},redirect:"error",signal:AbortSignal.timeout(15000)});
  assert.equal(raw.status,200);
  await assert.rejects(()=>verifyDownload(raw,{bytes:current.rendered.bytes.length,sha256:sha}));
  assert.ok(!(await service.storage.from(BUCKET).remove([probe])).error);
  await exactDownload(student); // positive control immediately before withdrawal
  const withdrawn=ok(await rpc(publisher,"publication_withdraw",body),"withdraw");assert.equal(withdrawn.status,"withdrawn_specimen");
  assert.equal(ok(await rpc(publisher,"publication_withdraw",body)).replayed,true);
  assert.deepEqual(ok(await list(student)),[]);await rejected(DOWNLOAD,student,input(),"withdrawn bulletin");
  assert.equal(db("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_publication_events;"),"2");
  assert.equal(history(),before,"approved case, historical snapshots, manifests, visas and events unchanged");
  for(const obj of [historical,current]){
   const file=await service.storage.from(BUCKET).download(obj.path);assert.ok(!file.error);
   assert.deepEqual(Buffer.from(await file.data.arrayBuffer()),Buffer.from(obj.rendered.bytes));
  }
  assert.equal((await service.storage.getBucket(BUCKET)).data.public,false);
 });
 console.log("C3 integrated local GoTrue/PostgREST/Storage/Deno + rendered PDF PASS; independent packaged sources, original bounded guards with fictitious identifiers; synthetic upstream academic package.");
});
