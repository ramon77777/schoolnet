// CI-only transport test: actual Edge handler + GoTrue + Storage + extracted worker.
// Synthetic SQL projection and tables, never a hosted database or production credentials.
import test from "node:test";
import assert from "node:assert/strict";
import {spawn,spawnSync} from "node:child_process";
import {readFileSync,writeFileSync,mkdtempSync,rmSync,copyFileSync} from "node:fs";
import {tmpdir} from "node:os";
import {join,resolve} from "node:path";
import {randomUUID,randomBytes,createHash} from "node:crypto";
import {createClient} from "@supabase/supabase-js";
import {renderProfessionalPilotBulletin} from "../../supabase/functions/schoolnet-pilot-bulletin-pdf/schoolnetProfessionalPdf.mjs";
assert.equal(process.env.CI,"true");
const API="http://127.0.0.1:55421", EDGE="http://127.0.0.1:55825", origin="http://localhost:5173", bucket="schoolnet-v2-pilot-private-pdf";
const container="supabase_db_schoolnet_s4c3c35_full_auth_http_ci";
const fixtureDir=resolve("tests/s4c3c35-supabase-ci");
const run=(cmd,args,opts={})=>{const r=spawnSync(cmd,args,{encoding:"utf8",timeout:25000,...opts});assert.equal(r.status,0,"Local disposable command failed: "+cmd);return r.stdout.trim();};
const status=Object.fromEntries(run("supabase",["status","-o","env"],{cwd:fixtureDir}).split(/\r?\n/).map(l=>l.match(/^([A-Z_]+)="?([^"]*)"?$/)).filter(Boolean).map(m=>[m[1],m[2]]));
assert.equal(status.API_URL,API);assert.ok(status.ANON_KEY&&status.SERVICE_ROLE_KEY);
assert.ok(run("docker",["ps","--format","{{.Names}}"]).split(/\r?\n/).includes(container));
const service=createClient(API,status.SERVICE_ROLE_KEY,{auth:{persistSession:false,autoRefreshToken:false}});
const anon=createClient(API,status.ANON_KEY,{auth:{persistSession:false,autoRefreshToken:false}});
const db=sql=>{const r=spawnSync("docker",["exec","-i",container,"psql","-X","-qAt","-U","postgres","-d","postgres","-v","ON_ERROR_STOP=1"],{input:sql,encoding:"utf8",timeout:25000});assert.equal(r.status,0,"Synthetic SQL failed: "+r.stderr.slice(0,1600));return r.stdout.trim();};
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

const q=s=>"'"+String(s).replaceAll("'","''")+"'";
const candidate=readFileSync("supabase/proposals/s4g6b25b_integrated_professional_pdf_CANDIDATE_ONLY.sql","utf8");
function extract(s,name){
 const i=s.indexOf("CREATE FUNCTION "+name+"(");assert.ok(i>=0,name);
 const j=s.indexOf("\nREVOKE ALL ON FUNCTION "+name+"(",i);assert.ok(j>i,name);
 const end=s.indexOf(";",j);assert.ok(end>j);return s.slice(i,end+1);
}
function grant(s,name){const m=s.match(new RegExp("GRANT EXECUTE ON FUNCTION "+name.replaceAll(".","\\.")+"\\([^\\n]*\\) TO service_role;"));assert.ok(m,name);return m[0];}
const helper=extract(candidate,"schoolnet_private.s4g6b25_lock_sources");
const sources=helper.match(/LOCK TABLE ([\s\S]*?) IN SHARE MODE NOWAIT;/)[1].split(",").map(x=>x.trim());
assert.equal(sources.length,29);
const oldSql=readFileSync("supabase/migrations/20261202081748_schoolnet_v8_s4g6b_hosted_private_pdf.sql","utf8");
const edgeDir=resolve("supabase/functions/schoolnet-pilot-bulletin-pdf");
const format="SCHOOLNET_PROFESSIONAL_A4_V1";
async function user(){
 const email="qa-"+randomUUID()+"@example.test",password=randomBytes(24).toString("hex");
 const created=await service.auth.admin.createUser({email,password,email_confirm:true});assert.ok(!created.error&&created.data.user,"local createUser");
 const c=createClient(API,status.ANON_KEY,{auth:{persistSession:false,autoRefreshToken:false}});
 const signed=await c.auth.signInWithPassword({email,password});assert.ok(!signed.error&&signed.data.session,"local GoTrue login");
 return {id:created.data.user.id,jwt:signed.data.session.access_token,client:c};
}
async function untilReady(){
 for(let i=0;i<120;i++){try{const r=await fetch(EDGE,{method:"OPTIONS",headers:{Origin:origin},signal:AbortSignal.timeout(1000)});if(r.status===204)return;}catch{}await new Promise(r=>setTimeout(r,500));}
 throw Error("Disposable Edge handler not ready");
}
test("B2.5 professional handler transport: genuine JWT, private Storage, exact worker reserve/register/preview/visa",async t=>{
 const temp=mkdtempSync(join(tmpdir(),"schoolnet-edge-qa-"));let child;let exited=false;let diagnostic="";
 t.after(()=>{if(child&&!exited)child.kill();rmSync(temp,{recursive:true,force:true});});
 const [admin,other]=await Promise.all([user(),user()]);
 const source=professionalFixture(),rendered=renderProfessionalPilotBulletin(source);
 const caseId=source.caseId,version=7,path=[source.schoolId,source.schoolYearId,source.classId,source.periodId,caseId,"revision-2-"+source.sourceDigest+"-"+rendered.sha256+".pdf"].join("/");
 const tableDefs=new Map([
 ["public.classes","id uuid PRIMARY KEY"],
 ["public.profiles","id uuid PRIMARY KEY"],
 ["schoolnet_private.school_student_identity_events","id uuid PRIMARY KEY,school_id uuid,school_year_id uuid,student_id uuid,photo_bytes bytea"],
 ["schoolnet_private.school_bulletin_v2_cases","id uuid PRIMARY KEY,school_id uuid NOT NULL,school_year_id uuid,class_id uuid,period_id uuid,student_id uuid,snapshot_id uuid,document_revision int,row_version int,state text,UNIQUE(school_id,id)"],
 ["schoolnet_private.school_bulletin_v2_snapshots","id uuid PRIMARY KEY,school_id uuid NOT NULL,UNIQUE(school_id,id)"],
 ["schoolnet_private.school_bulletin_v2_pdf_artifacts","id uuid PRIMARY KEY DEFAULT gen_random_uuid(),school_id uuid,case_id uuid,snapshot_id uuid,document_revision int,bucket_id text,object_path text,pdf_sha256 text,source_digest text,bytes int,object_fingerprint text,prepared_by uuid,prepared_case_version int,UNIQUE(case_id,document_revision)"],
 ["schoolnet_private.school_bulletin_v2_pilot_visas","artifact_id uuid PRIMARY KEY,actor_id uuid,case_version int,pdf_sha256 text,created_at timestamptz DEFAULT clock_timestamp()"]
 ]);
 for(const name of sources)if(!tableDefs.has(name))tableDefs.set(name,"id uuid PRIMARY KEY");
 // Use the actual private worker, reservation DDL, source barrier, and old object fingerprint.
 // Only the projection/authorization helper and source tables are a synthetic fixture.
 const workerName="schoolnet_pdf_worker_private.s4g6b25_worker";
 const wrapperName="public.schoolnet_bulletin_v2_pilot_professional_pdf_worker";
 const originalAdmin="616cd60a-5d06-4451-8e85-9fcc583f2774";
 const worker=extract(candidate,workerName).replaceAll(originalAdmin,admin.id);
 assert.ok(worker.includes(admin.id)&&!worker.includes(originalAdmin));
 const intent=candidate.slice(candidate.indexOf("CREATE TABLE schoolnet_private.school_bulletin_v2_pdf_intents("),candidate.indexOf("CREATE FUNCTION schoolnet_private.s4g6b25_approved_source("));
 assert.ok(intent.includes("CREATE TRIGGER")&&intent.includes("ENABLE ROW LEVEL SECURITY"));
 // Do not alter the Storage-managed table: local Supabase postgres need not own it.
 // Use the unmodified fingerprint if both hosted columns are present; otherwise
 // adapt only the read predicate in this disposable fixture (absent = NULL/false).
 const cols=new Set(db("SELECT column_name FROM information_schema.columns WHERE table_schema='storage' AND table_name='objects';").split(/\r?\n/));
 let fingerprint=extract(oldSql,"schoolnet_private.s4g6b_object_fingerprint");
 if(!cols.has("archived_at"))fingerprint=fingerprint.replace("o.archived_at IS NULL","(to_jsonb(o)->>'archived_at') IS NULL");
 if(!cols.has("is_delete_marker"))fingerprint=fingerprint.replace("COALESCE(o.is_delete_marker,false)=false","COALESCE((to_jsonb(o)->>'is_delete_marker')::boolean,false)=false");
 const sql=[
 "CREATE SCHEMA schoolnet_private; CREATE SCHEMA schoolnet_pdf_worker_private;",
 "REVOKE ALL ON SCHEMA schoolnet_private FROM PUBLIC,anon,authenticated,service_role; GRANT USAGE ON SCHEMA schoolnet_pdf_worker_private TO service_role;",
 ...Array.from(tableDefs,([n,cols])=>"CREATE TABLE "+n+" ("+cols+");"),
 "INSERT INTO public.classes VALUES("+q(source.classId)+"); INSERT INTO public.profiles VALUES("+q(admin.id)+");",
 "INSERT INTO schoolnet_private.school_bulletin_v2_snapshots VALUES("+q(source.snapshotId)+","+q(source.schoolId)+");",
 "INSERT INTO schoolnet_private.school_bulletin_v2_cases VALUES("+[caseId,source.schoolId,source.schoolYearId,source.classId,source.periodId,source.studentId,source.snapshotId].map(q).join(",")+",2,7,'approved');",
 "CREATE FUNCTION schoolnet_private.s4d3k_immutable() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'IMMUTABLE'; END $$;",
 "CREATE FUNCTION schoolnet_private.s4g6a_scope(uuid,uuid,uuid,uuid) RETURNS void LANGUAGE plpgsql AS $$ BEGIN IF auth.uid() IS DISTINCT FROM "+q(admin.id)+"::uuid THEN RAISE EXCEPTION 'DENIED' USING ERRCODE='42501'; END IF; END $$;",
 "CREATE FUNCTION schoolnet_private.s4g6b25_approved_source(uuid) RETURNS jsonb LANGUAGE plpgsql STABLE AS $$ BEGIN IF auth.uid() IS DISTINCT FROM "+q(admin.id)+"::uuid OR $1 IS DISTINCT FROM "+q(caseId)+"::uuid THEN RAISE EXCEPTION 'DENIED' USING ERRCODE='42501'; END IF; RETURN "+q(JSON.stringify(source))+"::jsonb; END $$;",
 helper,intent,fingerprint,
 worker,grant(candidate,workerName),extract(candidate,wrapperName),grant(candidate,wrapperName),
 "NOTIFY pgrst,'reload schema';"
 ].join("\n");
 db(sql);
 const src=readFileSync(join(edgeDir,"index.ts"),"utf8")
  .replace('const PROJECT="https://anttmbhaphkhmkoqsofd.supabase.co";','const PROJECT="'+API+'";')
  .replace('const ADMIN="'+originalAdmin+'";','const ADMIN="'+admin.id+'";')
  .replace("Deno.serve(async(req:Request)=>{",'Deno.serve({hostname:"127.0.0.1",port:55825},async(req:Request)=>{');
 assert.ok(src.includes('const PROJECT="'+API+'"')&&src.includes('const ADMIN="'+admin.id+'"')&&src.includes("port:55825"));
 assert.ok(!src.includes("anttmbhaphkhmkoqsofd.supabase.co"));
 writeFileSync(join(temp,"index.ts"),src);
 for(const file of ["schoolnetPrivatePdf.mjs","schoolnetProfessionalPdf.mjs"])copyFileSync(join(edgeDir,file),join(temp,file));
 child=spawn("deno",["run","--no-check","--allow-net=127.0.0.1:55421,127.0.0.1:55825","--allow-env","--allow-read="+temp,join(temp,"index.ts")],{cwd:temp,env:{PATH:process.env.PATH,HOME:process.env.HOME,DENO_DIR:join(temp,"cache"),SUPABASE_URL:API,SUPABASE_SERVICE_ROLE_KEY:status.SERVICE_ROLE_KEY},stdio:["ignore","ignore","pipe"]});
 child.once("exit",()=>{exited=true;});
 child.stderr.on("data",b=>{diagnostic=(diagnostic+String(b)).slice(-3000);});
 try{await untilReady();}catch{throw Error("Disposable Edge startup failed: "+diagnostic.replaceAll(status.ANON_KEY,"[redacted]").replaceAll(status.SERVICE_ROLE_KEY,"[redacted]").replaceAll(admin.jwt,"[redacted]").replaceAll(other.jwt,"[redacted]"));}
 const req=(action,u,extra={},o=origin)=>fetch(EDGE,{method:"POST",headers:{Origin:o,"Content-Type":"application/json",...(u?{Authorization:"Bearer "+u.jwt}:{})},body:JSON.stringify({action,caseId,version,format,...extra}),signal:AbortSignal.timeout(25000)});
 const check=async(r,expected,step)=>{assert.equal(r.status,expected,"Edge response status: "+(step??"negative access test"));return r.json();};
 const pdfArgs={sha256:rendered.sha256,bytes:rendered.bytes.length};
 await check(await req("prepare",null),401);
 await check(await req("prepare",other),403);
 assert.equal((await req("prepare",admin,{},"https://example.test")).status,403);
 await check(await req("prepare",admin,{format:"INVALID"}),400);
 await check(await req("visa",admin,pdfArgs),403);
 const before=await service.storage.getBucket(bucket);assert.ok(before.error,"fixture starts without bucket");
 const prepared=await check(await req("prepare",admin),200,"prepare");assert.equal(prepared.pdfPrepared,true);
 const b=await service.storage.getBucket(bucket);assert.ok(!b.error&&!b.data.public);assert.equal(Number(b.data.file_size_limit),1048576);
 const direct=await anon.storage.from(bucket).download(path);assert.ok(direct.error,"anonymous Storage download must be denied");
 const directOther=await other.client.storage.from(bucket).download(path);assert.ok(directOther.error,"authenticated outsider Storage download must be denied");
 const bridge=await other.client.rpc(wrapperName.split(".").at(-1),{p_actor:admin.id,p_session:randomUUID(),p_exp:Math.floor(Date.now()/1000)+60,p_case_id:caseId,p_expected_version:7,p_action:"source",p_pdf_sha256:null,p_bytes:null,p_fingerprint:null,p_format:format});assert.ok(bridge.error);
 const preview=await req("preview",admin,pdfArgs);assert.equal(preview.status,200);assert.match(preview.headers.get("content-type"),/application\/pdf/);assert.match(preview.headers.get("cache-control"),/no-store/);
 const bytes=Buffer.from(await preview.arrayBuffer());assert.equal(createHash("sha256").update(bytes).digest("hex"),rendered.sha256);assert.deepEqual(bytes,rendered.bytes);
 await check(await req("preview",other,pdfArgs),403);
 await check(await req("preview",admin,{...pdfArgs,sha256:"b".repeat(64)}),403);
 const visa=await check(await req("visa",admin,pdfArgs),200,"visa");assert.ok(Number.isFinite(Date.parse(visa.visaAt)));
 const repeat=await check(await req("visa",admin,pdfArgs),200,"visa replay");assert.equal(repeat.visaAt,visa.visaAt);
 await check(await req("prepare",admin),409);
 assert.equal(db("SELECT (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_pdf_intents)||':'||(SELECT count(*) FROM schoolnet_private.school_bulletin_v2_pdf_artifacts)||':'||(SELECT count(*) FROM schoolnet_private.school_bulletin_v2_pilot_visas);"),"1:1:1");
 // Tampering in the disposable bucket must not be accepted. No production object is touched.
 const altered=await service.storage.from(bucket).upload(path,Buffer.alloc(rendered.bytes.length,65),{contentType:"application/pdf",upsert:true});assert.ok(!altered.error);
 const refused=await req("preview",admin,pdfArgs);assert.ok([403,409].includes(refused.status));
});
