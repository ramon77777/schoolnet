import test from "node:test";
import {renderProfessionalPilotBulletin} from "../supabase/functions/schoolnet-pilot-bulletin-pdf/schoolnetProfessionalPdf.mjs";
import assert from "node:assert/strict";
import {readFileSync,readdirSync} from "node:fs";
import {renderPrivateLabBulletin,assertApprovedLabSnapshot,renderHostedPilotBulletin} from "./lib/schoolnetPrivatePdf.mjs";

const read=path=>readFileSync(new URL("../"+path,import.meta.url),"utf8");
const id=x=>"00000000-0000-4000-8000-"+String(x).padStart(12,"0");
const source={
 caseId:id(11),schoolId:id(12),schoolYearId:id(13),classId:id(14),periodId:id(15),
 studentId:id(16),snapshotId:id(17),documentRevision:2,caseState:"approved",
 sourceDigest:"a".repeat(64),
 projection:{
  projection:"schoolnet_v2_report_card_provisional_v1",previewOnly:true,state:"ready",
  schoolId:id(12),schoolYearId:id(13),classId:id(14),periodId:id(15),studentId:id(16),
  studentName:"Élève démonstration (fictif)",expectedSubjects:2,readySubjects:2,
  averageOn20:13.88,
  subjects:[
   {subjectId:id(21),subjectName:"Français",coefficient:4,state:"ready",averageOn20:13.25},
   {subjectId:id(22),subjectName:"Mathématiques",coefficient:4,state:"ready",averageOn20:14.5},
  ],
 },
};
const copy=()=>structuredClone(source);
const invalid=value=>assert.throws(()=>renderPrivateLabBulletin(value));

test("S4-D.6: approved frozen snapshot produces a real deterministic A4 PDF",()=>{
 const a=renderPrivateLabBulletin(copy()),b=renderPrivateLabBulletin(copy());
 assert.deepEqual(a.bytes,b.bytes);
 assert.equal(a.sha256,b.sha256);
 assert.match(a.sha256,/^[0-9a-f]{64}$/);
 assert.ok(a.bytes.subarray(0,8).toString("latin1").startsWith("%PDF-1.4"));
 assert.match(a.bytes.toString("latin1"),/NE PAS PUBLIER/);
 assert.match(a.bytes.toString("latin1"),/NON SIGNE/);
 assert.match(a.bytes.toString("latin1"),/Revision du bulletin : 2/);
 assert.match(a.bytes.toString("latin1"),/13,88/);
 assert.match(a.bytes.toString("latin1"),/14,50/);
 assert.match(a.bytes.toString("latin1"),/\/MediaBox \[0 0 595 842\]/);
 assert.match(a.bytes.toString("latin1"),/trailer[\s\S]*startxref/);
 assert.equal(a.info.documentRevision,2);
});

test("S4-D.6: missing note, incorrect scope, invented average or draft is rejected",()=>{
 const a=copy();a.caseState="draft";invalid(a);
 const b=copy();b.projection.studentId=id(99);invalid(b);
 const c=copy();c.projection.subjects[0].averageOn20=null;invalid(c);
 const d=copy();d.projection.readySubjects=1;invalid(d);
 const e=copy();e.projection.averageOn20=19;invalid(e);
 const f=copy();f.documentRevision=0;invalid(f);
 const g=copy();g.projection.subjects[1].subjectId=g.projection.subjects[0].subjectId;invalid(g);
 const h=copy();h.sourceDigest="not-a-sha256";invalid(h);
 const i=copy();i.projection.studentName="";invalid(i);
});

test("S4-D.6: genuine published zero remains 0,00 instead of missing",()=>{
 const a=copy();a.projection.averageOn20=0;
 for(const row of a.projection.subjects)row.averageOn20=0;
 assert.equal(assertApprovedLabSnapshot(a).general,0);
 assert.match(renderPrivateLabBulletin(a).bytes.toString("latin1"),/0,00/);
});

test("S4-D.6: renderer paginates long curricula without dropping rows",()=>{
 const a=copy();a.projection.subjects=Array.from({length:42},(_,i)=>({
  subjectId:id(1000+i),
  subjectName:"Matière de simulation longue pour les vérifications de mise en page "+i,
  coefficient:1,state:"ready",averageOn20:12,
 }));
 a.projection.expectedSubjects=42;a.projection.readySubjects=42;a.projection.averageOn20=12;
 const pdf=renderPrivateLabBulletin(a).bytes.toString("latin1");
 assert.ok((pdf.match(/\/Type \/Page \/Parent/g)||[]).length>=3);
 assert.match(pdf,/Page 1/);assert.match(pdf,/Page 2/);
 assert.match(pdf,/42,00|12,00/);
});

test("S4-D.6: private manifest cannot be directly mutated by authenticated users",()=>{
 const sql=read("tests/s4d3n/disposable-private-pdf-manifest.sql");
 assert.match(sql,/ENABLE ROW LEVEL SECURITY/);
 assert.match(sql,/REVOKE ALL ON TABLE schoolnet_private\.school_bulletin_v2_pdf_artifacts/);
 assert.match(sql,/s4d6_pdf_manifest_no_mutation/);
 assert.match(sql,/UNIQUE\(school_id,case_id,document_revision\)/);
 assert.match(sql,/pdf_sha256 text NOT NULL/);
 assert.match(sql,/status text NOT NULL DEFAULT 'prepared' CHECK\(status='prepared'\)/);
 assert.doesNotMatch(sql,/create policy.*to authenticated/is);
 assert.equal(readdirSync(new URL("../supabase/migrations/",import.meta.url))
   .filter(name=>/s4d6|s4d3n/i.test(name)).length,0);
});

test("S4-D.6: service role stays ONLY in trusted local worker, never browser",()=>{
 const worker=read("scripts/schoolnet-v8-s4d6-private-pdf.mjs");
 const setup=read("scripts/schoolnet-s4d3l-local-setup.mjs");
 const vercel=JSON.parse(read("vercel.json"));
 assert.match(worker,/const API="http:\/\/127\.0\.0\.1:55421"/);
 assert.match(worker,/const DATABASE="supabase_db_schoolnet_s4c3c35_full_auth_http_ci"/);
 assert.match(worker,/const BUCKET="schoolnet-v8-s4d6-private-lab"/);
 assert.match(worker,/status\.SERVICE_ROLE_KEY/);
 assert.match(worker,/public:false/);
 assert.match(worker,/upsert:false/);
 assert.match(worker,/sourceDigest/);
 assert.match(worker,/S4D6_APPROVED_SNAPSHOT_SOURCE_CHANGED/);
 assert.match(worker,/ALREADY_PREPARED/);
 assert.match(worker,/cacheControl:"0"/);
 assert.doesNotMatch(worker,/getPublicUrl|createSignedUrl|publication_executed|publish_admin_report_card/);
 assert.match(setup,/tests\/s4d3n\/disposable-private-pdf-manifest\.sql/);
 assert.equal(vercel.git.deploymentEnabled[
  "feature/schoolnet-v8-s4d6-private-pdf-20261130"],false);
});

test("S4-G.5-A: frozen pedagogical PDF includes complete attributed contributions and synthesis",()=>{
 const a=copy();
 Object.assign(a.projection,{projection:"schoolnet_v2_pedagogical_draft_v1",pedagogicalScoped:true,documentState:"provisional",principalMandateId:id(80),sourceEvidenceDigest:"b".repeat(64),
 comments:[{id:id(90),subjectId:id(21),authorName:"Enseignant A",body:"Très bon travail (à poursuivre).",createdAt:"2026-12-01T00:00:00Z"},
 {id:id(91),subjectId:id(22),authorName:"Enseignant B",body:("Effort régulier. ".repeat(50))+"\nFIN UNIQUE",createdAt:"2026-12-01T00:00:00Z"},
 {id:id(92),subjectId:null,authorName:"Professeur principal",body:"Très bonne année — cœur à l’ouvrage.",createdAt:"2026-12-01T00:00:00Z"}]});
 const result=renderPrivateLabBulletin(a),raw=result.bytes.toString("latin1");
 const decoded=Array.from(raw.matchAll(/<([0-9a-f]*)> Tj ET/g),m=>Buffer.from(m[1],"hex").toString("latin1")).join(" ");
 assert.match(decoded,/Très bon travail/);
 assert.match(decoded,/Enseignant B/);
 assert.match(decoded,/FIN UNIQUE/);
 assert.match(decoded,/Professeur principal/);
 assert.match(raw,/NE PAS PUBLIER/);
 assert.equal(result.sha256,renderPrivateLabBulletin(a).sha256);
 assert.ok((raw.match(/\/Type \/Page \/Parent/g)||[]).length>=2);
 const bad=structuredClone(a);bad.projection.comments.pop();invalid(bad);
 const foreign=structuredClone(a);foreign.projection.comments[0].subjectId=id(999);invalid(foreign);
 const unsupported=structuredClone(a);unsupported.projection.comments[0].body="Texte 😊";invalid(unsupported);
 const draft=structuredClone(a);draft.caseState="submitted";invalid(draft);
 const tooLong=structuredClone(a);tooLong.projection.comments[0].body="a".repeat(1001);invalid(tooLong);
});

test("S4-G.5-A: multiline subject names and long contributions stay inside page geometry",()=>{
 const a=copy();
 Object.assign(a.projection,{projection:"schoolnet_v2_pedagogical_draft_v1",pedagogicalScoped:true,documentState:"provisional",principalMandateId:id(80),sourceEvidenceDigest:"b".repeat(64),
 comments:[{id:id(90),subjectId:id(21),authorName:"Auteur ".repeat(65),body:"Ligne\n".repeat(160)+"FIN",createdAt:"2026-12-01T00:00:00Z"},
 {id:id(91),subjectId:id(22),authorName:"Auteur",body:"Bon travail",createdAt:"2026-12-01T00:00:00Z"},
 {id:id(92),subjectId:null,authorName:"Principal",body:"Synthèse complète",createdAt:"2026-12-01T00:00:00Z"}]});
 a.projection.subjects[0].subjectName="Math\n".repeat(30);
 const {bytes}=renderPrivateLabBulletin(a);
 const content=bytes.toString("latin1");
 assert.ok((content.match(/\/Type \/Page \/Parent/g)||[]).length>=5);
 for(const m of content.matchAll(/Tf 1 0 0 1 (\d+(?:\.\d+)?) (-?\d+(?:\.\d+)?) Tm/g)){
   assert.ok(Number(m[1])>=42&&Number(m[1])<=553);
   assert.ok(Number(m[2])>=47&&Number(m[2])<=842);
 }
 assert.match(content,/<46494e> Tj ET/);
});

test("S4-G.6-B hosted specimen retains exact scope, contributions and nonpublication watermark",()=>{
 const v=copy();
 Object.assign(v,{schoolId:"815e981c-b28a-4007-8f1a-7c5d53b7923e",schoolYearId:"9583e1c8-528e-42f8-ac43-197da5a988d0",classId:"87c9efab-0a3d-4926-b713-cea0e35c0e32",periodId:"1908827c-7349-442c-9ff8-8ff33835636e",studentId:"3610b265-040c-48b8-8a52-15da7d2185be"});
 Object.assign(v.projection,{schoolId:v.schoolId,schoolYearId:v.schoolYearId,classId:v.classId,periodId:v.periodId,studentId:v.studentId,projection:"schoolnet_v2_pedagogical_draft_v1",pedagogicalScoped:true,documentState:"provisional",principalMandateId:id(80),sourceEvidenceDigest:"b".repeat(64),
 comments:[{id:id(90),subjectId:id(21),authorName:"Enseignant fictif",body:"Très bon travail.",createdAt:"2026-12-02T00:00:00Z"},
 {id:id(91),subjectId:id(22),authorName:"Enseignant fictif",body:"Excellent travail.",createdAt:"2026-12-02T00:00:00Z"},
 {id:id(92),subjectId:null,authorName:"Professeur principal",body:"Bonne synthèse.",createdAt:"2026-12-02T00:00:00Z"}]});
 const result=renderHostedPilotBulletin(v);assert.equal(result.sha256,renderHostedPilotBulletin(v).sha256);
 const raw=result.bytes.toString("latin1");assert.match(raw,/PILOTE DE TEST/);assert.match(raw,/College Test Code Auto/);assert.match(raw,/NE PAS PUBLIER/);assert.match(raw,/NON SIGNE/);
 assert.throws(()=>renderHostedPilotBulletin({...v,studentId:id(999),projection:{...v.projection,studentId:id(999)}}));
});

test("S4-G.6-B downloads verified PDF from the owning panel with a stable filename",()=>{
 const panel=read("src/features/official-documents/components/HostedBulletinPdfPanel.tsx");
 const api=read("src/features/official-documents/lib/hostedBulletinPdfApi.ts");
 assert.match(panel,/\{preview&&controls\.canPreview&&!busy&&<div/);
 assert.ok(panel.includes('href={preview} download={"SCHOOLNET-bulletin-6eA-T1-revision-"+row.documentRevision+".pdf"}'));
 assert.match(panel,/if\(blob\)\{setPreview\(URL\.createObjectURL\(blob\)\)/);
 assert.match(panel,/if\(preview\)URL\.revokeObjectURL\(preview\)/);
 assert.match(api,/crypto\.subtle\.digest\("SHA-256",bytes\)/);
 assert.doesNotMatch(panel,/createSignedUrl|getPublicUrl|service_role/);
});

// All values are fictitious. The pilot identifiers only exercise the strict scope gate.
const professionalScope={schoolId:"815e981c-b28a-4007-8f1a-7c5d53b7923e",schoolYearId:"9583e1c8-528e-42f8-ac43-197da5a988d0",classId:"87c9efab-0a3d-4926-b713-cea0e35c0e32",periodId:"1908827c-7349-442c-9ff8-8ff33835636e",studentId:"3610b265-040c-48b8-8a52-15da7d2185be"};
function professionalFixture(){
 const sha="a".repeat(64),subjects=[{subjectId:id(21),subjectName:"Français",coefficient:2,averageOn20:20,state:"ready"},{subjectId:id(22),subjectName:"Mathématiques",coefficient:4,averageOn20:20,state:"ready"}];
 const comments=subjects.map((r,n)=>({id:id(30+n),subjectId:r.subjectId,body:n?"Excellent travail, poursuivez vos efforts.":"Très bon travail. Participation régulière.",authorName:"Enseignant fictif",createdAt:"2026-12-04T10:00:00Z"})).concat([{id:id(32),subjectId:null,body:"Un trimestre très satisfaisant. Continuez sur cette lancée.",authorName:"Professeur fictif",createdAt:"2026-12-04T10:00:00Z"}]);
 const identity={officialName:"KOUADIO EXEMPLE (élève fictif)",schoolName:"Collège Test Code Auto",className:"6e A",schoolYearName:"2026-2027",periodName:"T1 - Premier trimestre",nationalMatricule:"SPECIMEN-001",birthDate:"2014-01-02",birthPlace:"Ville fictive",schoolGender:"male",repeatingStatus:"no",recordId:id(40),recordVersion:1,photoState:"not_provided",photoSha256:null,internalEnrollmentNumber:null};
 const ranking={...professionalScope,state:"ready",rule:"COMPETITION_ROUNDED_2_V1",studentCount:1,readyCount:1,rank:1,tied:false,classMin:20,classAverage:20,classMax:20,subjects:subjects.map(r=>({subjectId:r.subjectId,rank:1,tied:false}))};
 const attendance={state:"no_sessions",closedSessions:0,observedSessions:0,unfinishedSessions:0,cancelledSessions:0,unusableClosedSessions:0,unlinkedSessions:0,overlap:false,present:null,justifiedAbsences:null,unjustifiedAbsences:null,pendingAbsences:null,late:null,pendingLateJustifications:null,justifiedMinutes:null,unjustifiedMinutes:null,pendingMinutes:null,lateMinutes:null};
 return {...professionalScope,caseId:id(1),snapshotId:id(2),documentRevision:2,sourceDigest:sha,caseState:"approved",projection:{...professionalScope,projection:"schoolnet_v2_pedagogical_draft_v1",state:"ready",previewOnly:true,pedagogicalScoped:true,documentState:"provisional",principalMandateId:id(3),sourceEvidenceDigest:sha,expectedSubjects:2,readySubjects:2,averageOn20:20,subjects,comments,professional:{format:"SCHOOLNET_PROFESSIONAL_A4_V1",pilotOnly:true,identity,ranking,cohortDigest:sha,subjectVisas:subjects.map((r,n)=>({subjectId:r.subjectId,eventId:id(50+n),teacherName:"Enseignant fictif",teacherId:id(60),draftId:comments[n].id,sourceDigest:sha,visaAt:"2026-12-04T10:00:00Z"})),council:{eventId:id(70),sourceDigest:sha,decision:{councilDate:"2026-12-04",reference:"QA-PV-001",appreciation:"Excellent trimestre. Encouragements du conseil.",distinction:"honor_encouragement",workSanction:"none",attendanceSanction:"none"}},attendance,attendanceDigest:sha,attendancePolicy:"OBSERVED_ONLY_NOT_CERTIFIED",periodStartsOn:"2026-09-15",periodEndsOn:"2026-12-18",principalName:"Professeur fictif"}}};
}
const professionalText=bytes=>Array.from(bytes.toString("latin1").matchAll(/<([0-9a-f]*)> Tj ET/g),m=>Buffer.from(m[1],"hex").toString("latin1")).join(" ");
test("B2.5 A4 renderer: deterministic single-page specimen with exact columns and unknown attendance",()=>{
 const v=professionalFixture(),a=renderProfessionalPilotBulletin(v);
 assert.equal(a.pages,1);
 assert.equal(a.sha256,renderProfessionalPilotBulletin(v).sha256);
 assert.equal(a.sha256,"0a09ebdb79496bb782fc29fda43741cc61821fd1c592075f66e1a0297f9d01ac");
 const t=professionalText(a.bytes);
 for(const s of ["M*Coeff","20,00","1er","NON PUBLI","QA-PV-001","Matricule : SPECIMEN-001","Validé"])assert.ok(t.includes(s),s);
 assert.match(a.bytes.toString("latin1"),/\/MediaBox \[0 0 595 842\]/);
 const observed=professionalFixture();Object.assign(observed.projection.professional.attendance,{state:"observed",closedSessions:5,observedSessions:5,present:2,justifiedAbsences:1,unjustifiedAbsences:1,pendingAbsences:0,late:1,pendingLateJustifications:0,justifiedMinutes:60,unjustifiedMinutes:90,pendingMinutes:0,lateMinutes:12});
 assert.match(professionalText(renderProfessionalPilotBulletin(observed).bytes),/1 h 30 min/);
});
test("B2.5 A4 renderer: appendices preserve long comments and reject incomplete or inconsistent sources",()=>{
 const v=professionalFixture();v.projection.comments[0].body="Appréciation longue. ".repeat(40)+"FIN UNIQUE";
 const a=renderProfessionalPilotBulletin(v);assert.equal(a.pages,2);assert.ok(professionalText(a.bytes).includes("FIN UNIQUE"));
 for(const mutate of [x=>x.caseState="submitted",x=>x.projection.professional.subjectVisas.pop(),x=>x.projection.professional.attendance.late=0,x=>x.projection.comments[0].body="unsupported \u{1f642}",x=>x.projection.professional.ranking.studentId=id(999),x=>{x.projection.professional.identity.photoState="recorded";x.projection.professional.identity.photoSha256="a".repeat(64);x.photoBase64="YWJj";}]){
  const x=professionalFixture();mutate(x);assert.throws(()=>renderProfessionalPilotBulletin(x));
 }
 const tie=professionalFixture();Object.assign(tie.projection.professional.ranking,{studentCount:250,readyCount:250,rank:250,tied:true});tie.projection.professional.ranking.subjects.forEach(r=>{r.rank=250;r.tied=true});
 assert.equal(renderProfessionalPilotBulletin(tie).pages,1);
});

test("B2.5 renderer uses the installed council sanction codes, including explicit blâme",()=>{
 const v=professionalFixture();v.projection.professional.council.decision.workSanction="reprimand";v.projection.professional.council.decision.attendanceSanction="warning";
 const t=professionalText(renderProfessionalPilotBulletin(v).bytes);assert.ok(t.includes("Blâme"));assert.ok(t.includes("Avertissement"));
 v.projection.professional.council.decision.workSanction="blame";assert.throws(()=>renderProfessionalPilotBulletin(v));
});
test("B2.5 Edge version contract reserves before immutable upload; legacy route retained",()=>{
 const edge=read("supabase/functions/schoolnet-pilot-bulletin-pdf/index.ts"),api=read("src/features/official-documents/lib/hostedBulletinPdfApi.ts");
 assert.ok(edge.includes('professional?"schoolnet_bulletin_v2_pilot_professional_pdf_worker":"schoolnet_bulletin_v2_pilot_pdf_worker"'));
 assert.ok(edge.indexOf('await worker("reserve"')<edge.indexOf('.upload(path'));
 assert.ok(edge.includes("upsert:false"));assert.ok(edge.includes("service.auth.getUser(token)"));assert.ok(api.includes('row.documentRevision>=2?{format:"SCHOOLNET_PROFESSIONAL_A4_V1"}'));
 assert.doesNotMatch(edge,/getPublicUrl|createSignedUrl|\.remove\(/);
});
