import assert from "node:assert/strict";
import {createHash} from "node:crypto";
import {test,after} from "node:test";
import {writeFileSync,mkdtempSync,rmSync} from "node:fs";
import {tmpdir} from "node:os";
import {join} from "node:path";
import {spawnSync} from "node:child_process";
import {renderR25OperationalBulletin} from "../../supabase/functions/schoolnet-r25-pdf-preparation/schoolnetR25OperationalPdf.mjs";
const output=mkdtempSync(join(tmpdir(),"schoolnet-r25-real-qa-"));
after(()=>rmSync(output,{recursive:true,force:true}));
const id=n=>"a1000000-0000-4000-8000-"+String(n).padStart(12,"0");
const sha=v=>createHash("sha256").update(v).digest("hex");
const scope={schoolId:id(1),schoolYearId:id(2),classId:id(3),periodId:id(4),studentId:id(5)};
const demo={caseState:"approved",caseId:id(6),snapshotId:id(7),documentKind:"OPERATIONAL_UNSIGNED",documentRevision:1,...scope};
const names=["Français","Mathématiques","Histoire-Géographie","Sciences de la vie","Physique-Chimie","Anglais","Allemand","Éducation musicale","Arts plastiques","Éducation physique","Informatique","Éducation civique"];
function fixture(n){
 const subjects=Array.from({length:n},(_,i)=>({subjectId:id(100+i),subjectName:names[i]??"Matière "+(i+1),state:"ready",coefficient:2,averageOn20:14}));
 const comments=subjects.map((s,i)=>({id:id(200+i),subjectId:s.subjectId,body:i%3===0?"Travail sérieux et régulier. Continuer les efforts et approfondir les acquis.":"Bon travail.",authorName:"Enseignant "+(i+1)}));
 comments.push({id:id(250),subjectId:null,authorName:"Professeur principal",body:"Ensemble satisfaisant ; poursuivre les efforts."});
 const visas=subjects.map((s,i)=>({subjectId:s.subjectId,eventId:id(300+i),teacherId:id(400+i),teacherName:"Enseignant "+(i+1),draftId:comments[i].id,sourceDigest:"b".repeat(64),visaAt:"2026-12-30T10:00:00Z"}));
 const attendance={state:"no_sessions",overlap:false,closedSessions:0,observedSessions:0,unfinishedSessions:0,cancelledSessions:0,unusableClosedSessions:0,unlinkedSessions:0};
 for(const k of ["present","justifiedAbsences","unjustifiedAbsences","pendingAbsences","late","pendingLateJustifications","justifiedMinutes","unjustifiedMinutes","pendingMinutes","lateMinutes"])attendance[k]=null;
 const projection={...scope,projection:"schoolnet_v2_pedagogical_draft_v1",state:"ready",previewOnly:false,pedagogicalScoped:true,documentState:"administratively_validated",sourceEvidenceDigest:"a".repeat(64),principalMandateId:id(8),subjects,expectedSubjects:n,readySubjects:n,comments,averageOn20:14,professional:{format:"SCHOOLNET_PROFESSIONAL_A4_V1",pilotOnly:false,attendancePolicy:"OBSERVED_ONLY_NOT_CERTIFIED",cohortDigest:"c".repeat(64),attendanceDigest:"d".repeat(64),principalName:"Professeur principal",identity:{recordId:id(9),recordVersion:1,schoolGender:null,repeatingStatus:null,photoState:"not_provided",photoSha256:null,birthDate:null,officialName:"RECETTE INTERNE — IDENTITÉ SYNTHÉTIQUE",schoolName:"ÉTABLISSEMENT SYNTHÉTIQUE",className:"6e A",schoolYearName:"2026-2027",periodName:"T2",nationalMatricule:null,birthPlace:null,internalEnrollmentNumber:null},ranking:{...scope,state:"ready",rule:"COMPETITION_ROUNDED_2_V1",studentCount:20,readyCount:20,rank:5,tied:false,classMin:9,classAverage:12,classMax:17,subjects:subjects.map(s=>({subjectId:s.subjectId,rank:5,tied:false}))},subjectVisas:visas,attendance,council:{eventId:id(10),sourceDigest:"e".repeat(64),decision:{councilDate:"2026-12-30",distinction:"none",workSanction:"none",attendanceSanction:"none",reference:"QA-INTERNE-NE-PAS-DIFFUSER",appreciation:"Résultats satisfaisants."}}}};
 return pack(projection);
}
function pack(projection,head=demo){
 const frozen=JSON.stringify(projection), sourceDigest=sha(frozen),data={...head,sourceDigest,projection,photoBase64:null};
 const {caseState,...expectedHead}=head;
 return {data,expected:{...expectedHead,sourceDigest},frozen};
}
function pdf(result,name){
 const path=join(output,name+".pdf");
 writeFileSync(path,result.bytes);
 const out=spawnSync("pdftotext",["-raw","-enc","UTF-8",path,"-"],{encoding:"utf8"});
 assert.equal(out.status,0,out.stderr);
 const info=spawnSync("pdfinfo",[path],{encoding:"utf8"});assert.equal(info.status,0,info.stderr);
 assert.match(info.stdout,/Page size:\s+595 x 842 pts \(A4\)/);
 const text=out.stdout.replace(/\s+/g," ");
 assert.match(text,/NON SIGNÉ/);
 assert.match(text,/Signature et cachet requis/);
 assert.doesNotMatch(text,/SPÉCIMEN NON OFFICIEL/);
 assert.match(text,/M\*Coeff/);
 return text;
}
for(const n of [1,2,12,32,80])test(n+" matières : pagination, signatures humaines, rendu déterministe",()=>{
 const a=fixture(n),r=renderR25OperationalBulletin(a.data,a.expected,a.frozen);
 assert.equal(r.sha256,sha(r.bytes));assert.deepEqual(renderR25OperationalBulletin(a.data,a.expected,a.frozen).bytes,r.bytes);
 assert.equal(r.info.signed,false);assert.equal(r.info.specimenOnly,false);
 const text=pdf(r,"s8-r25-qa-"+n);
 for(const s of a.data.projection.subjects)assert.ok(text.replace(/\s/g,"").includes(s.subjectName.replace(/\s/g,"")),s.subjectName+" absent");
 assert.ok(text.includes("Enseignant "+n));
 if(n>=12)assert.ok(r.pages>=2);assert.ok(r.pages<=32);
});
test("une source spécimen, un brouillon ou un digest incohérent sont refusés",()=>{
 const a=fixture(2);
 assert.throws(()=>renderR25OperationalBulletin({...a.data,caseState:"submitted"},a.expected,a.frozen),/R25_PDF_/);
 assert.throws(()=>renderR25OperationalBulletin(a.data,a.expected,a.frozen+" "),/R25_PDF_/);
 const p=structuredClone(a.data.projection);p.previewOnly=true;p.documentState="provisional";p.professional.pilotOnly=true;
 const b=pack(p);assert.throws(()=>renderR25OperationalBulletin(b.data,b.expected,b.frozen),/R25_PDF_/);
 assert.throws(()=>renderR25OperationalBulletin(a.data,{...a.expected,documentKind:"SPECIMEN"},a.frozen),/R25_PDF_/);
});
test("une matière sans visa correspondant ou un catalogue trop grand ne produit aucun bulletin",()=>{
 const a=fixture(12);const p=structuredClone(a.data.projection);p.professional.subjectVisas.pop();
 const b=pack(p);assert.throws(()=>renderR25OperationalBulletin(b.data,b.expected,b.frozen),/R25_PDF_/);
 const c=fixture(81);assert.throws(()=>renderR25OperationalBulletin(c.data,c.expected,c.frozen),/R25_PDF_/);
});
