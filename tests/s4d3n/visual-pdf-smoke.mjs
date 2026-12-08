import {mkdtempSync,writeFileSync,readFileSync,rmSync,readdirSync} from "node:fs";
import {tmpdir} from "node:os";
import {join} from "node:path";
import {spawnSync} from "node:child_process";
import assert from "node:assert/strict";
import {renderPrivateLabBulletin} from "../../scripts/lib/schoolnetPrivatePdf.mjs";

// Render a fictitious multi-page PDF through poppler, inspect A4 geometry,
// and verify real text extraction. No real pupil or hosted data.
const id=x=>"00000000-0000-4000-8000-"+String(x).padStart(12,"0");
const projection={
 projection:"schoolnet_v2_report_card_provisional_v1",previewOnly:true,state:"ready",
 schoolId:id(11),schoolYearId:id(12),classId:id(13),periodId:id(14),studentId:id(15),
 studentName:"Élève fictif - maquette d'impression",expectedSubjects:25,
 readySubjects:25,averageOn20:12.5,
 subjects:Array.from({length:25},(_,i)=>({
  subjectId:id(200+i),subjectName:"Matière fictive pour l'essai d'impression "+(i+1),
  state:"ready",coefficient:2,averageOn20:12.5,
 })),
};
const value={
 caseId:id(10),snapshotId:id(16),schoolId:projection.schoolId,
 schoolYearId:projection.schoolYearId,classId:projection.classId,
 periodId:projection.periodId,studentId:projection.studentId,
 caseState:"approved",documentRevision:2,sourceDigest:"a".repeat(64),projection,
};
const tmp=mkdtempSync(join(tmpdir(),"schoolnet-private-pdf-"));
function run(binary,args){
 const p=spawnSync(binary,args,{encoding:"utf8",timeout:45_000});
 assert.equal(p.status,0,"PDF render or inspection failed: "+binary);
 return p.stdout||"";
}
try{
 const {bytes}=renderPrivateLabBulletin(value),file=join(tmp,"fictional.pdf");
 writeFileSync(file,bytes,{mode:0o600,flag:"wx"});
 const info=run("pdfinfo",[file]);
 assert.match(info,/Pages:\s+[2-9]/);
 assert.match(info,/Page size:\s+595 x 842 pts/);
 const extracted=run("pdftotext",["-layout",file,"-"]);
 assert.match(extracted,/SPECIMEN/);
 assert.match(extracted,/NE PAS PUBLIER/);
 assert.match(extracted,/MOYENNE GENERALE/);
 assert.match(extracted,/12,50/);
 run("pdftoppm",["-f","1","-l","2","-r","110","-png",file,join(tmp,"page")]);
 const imgs=readdirSync(tmp).filter(x=>x.endsWith(".png"));
 assert.equal(imgs.length,2);
 for(const name of imgs){
  const png=readFileSync(join(tmp,name));
  assert.equal(png.subarray(1,4).toString("latin1"),"PNG");
  const w=png.readUInt32BE(16),h=png.readUInt32BE(20);
  assert.ok(w>=850&&w<=1000 && h>=1150&&h<=1370,"Unexpected page ratio");
 }
 console.log("S4D6_PRIVATE_PDF_A4_RENDER_OK page_count=2+ text_verified=true");
}finally{
 rmSync(tmp,{force:true,recursive:true});
}
