import {createHash} from "node:crypto";

// SERVER-ONLY, LAB-ONLY. No DOM, no browser export or service key in this module.
const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
function clean(value,max=180){
  return String(value??"").normalize("NFC")
   .replace(/[–—−]/g,"-").replace(/[‘’]/g,"'").replace(/[“”]/g,'"')
   .replace(/[^\x20-\xFF]/g,"?").slice(0,max);
}
const esc=value=>clean(value).replace(/\\/g,"\\\\").replace(/\(/g,"\\(").replace(/\)/g,"\\)");
function fmt(value){
  const n=Number(value);
  if(!Number.isFinite(n)||n<0||n>99999)throw Error("S4D6_INVALID_NUMBER");
  return n.toFixed(2).replace(".",",");
}
function id(value){if(typeof value!=="string"||!UUID.test(value))throw Error("S4D6_INVALID_UUID");return value;}
function wrap(value,max=50){
  const words=clean(value,400).split(/\s+/),out=[];let line="";
  for(const word of words){
    if(word.length>max){
      if(line){out.push(line);line="";}
      for(let i=0;i<word.length;i+=max)out.push(word.slice(i,i+max));
    }else if(line&&line.length+word.length+1>max){out.push(line);line=word;}
    else line=line?line+" "+word:word;
  }
  if(line)out.push(line);
  return out.length?out:["-"];
}
export function assertApprovedLabSnapshot(v){
  if(!v||typeof v!=="object")throw Error("S4D6_INVALID_SNAPSHOT");
  const {caseId,schoolId,schoolYearId,classId,periodId,studentId,snapshotId,
    documentRevision,sourceDigest,projection,caseState}=v;
  [caseId,schoolId,schoolYearId,classId,periodId,studentId,snapshotId].forEach(id);
  if(!Number.isSafeInteger(documentRevision)||documentRevision<1||documentRevision>50 ||
     !/^[0-9a-f]{64}$/.test(sourceDigest||"")||
     !["approved","authorized_for_publication"].includes(caseState)||
     !projection||typeof projection!=="object"||Array.isArray(projection))
    throw Error("S4D6_NOT_APPROVED_OR_INVALID");
  if(projection.projection!=="schoolnet_v2_report_card_provisional_v1"||
     projection.previewOnly!==true||projection.state!=="ready"||
     projection.schoolId!==schoolId||projection.schoolYearId!==schoolYearId||
     projection.classId!==classId||projection.periodId!==periodId||
     projection.studentId!==studentId||
     !Number.isInteger(projection.expectedSubjects)||projection.expectedSubjects<1||
     projection.readySubjects!==projection.expectedSubjects||
     !Array.isArray(projection.subjects)||
     projection.subjects.length!==projection.expectedSubjects)
     throw Error("S4D6_INCOMPLETE_OR_SCOPE");
  if(typeof projection.studentName!=="string"||
     !projection.studentName.trim()||projection.studentName.length>180)
     throw Error("S4D6_INVALID_STUDENT");
  const seen=new Set();let weighted=0,totalCoef=0;
  const rows=projection.subjects.map(row=>{
    if(!row||typeof row!=="object"||typeof row.subjectName!=="string"||
       !row.subjectName.trim()||row.subjectName.length>180||
       !UUID.test(row.subjectId||"")||seen.has(row.subjectId)||row.state!=="ready")
      throw Error("S4D6_SUBJECT_INVALID");
    seen.add(row.subjectId);
    const coefficient=Number(row.coefficient),average=Number(row.averageOn20);
    if(row.coefficient===null||row.averageOn20===null||
       !Number.isFinite(coefficient)||coefficient<0.25||coefficient>20||
       !Number.isFinite(average)||average<0||average>20)
      throw Error("S4D6_MISSING_AVERAGE");
    weighted+=average*coefficient;totalCoef+=coefficient;
    return {name:row.subjectName,coefficient,average};
  });
  const general=Number(projection.averageOn20);
  if(projection.averageOn20===null||!Number.isFinite(general)||
    general<0||general>20||totalCoef<=0||
    Math.abs(weighted/totalCoef-general)>0.021)
    throw Error("S4D6_AVERAGE_MISMATCH");
  return {caseId,schoolId,schoolYearId,classId,periodId,studentId,snapshotId,
    documentRevision,sourceDigest,studentName:projection.studentName,
    general,rows,weighted,totalCoef};
}
function pdfPageOps(info){
  const navy=[0.07,0.14,0.31],blue=[0.1,0.31,0.78],muted=[0.92,0.95,0.99];
  const rgb=c=>c.join(" "),pages=[];
  function addPage(){
    const ops=[];pages.push(ops);
    const rect=(x,y,w,h,c)=>ops.push(rgb(c)+" rg "+x+" "+y+" "+w+" "+h+" re f");
    const line=(x,y,x2,y2)=>ops.push(rgb(muted)+" RG 0.7 w "+x+" "+y+" m "+x2+" "+y2+" l S");
    const text=(x,y,value,size=10,color=navy,bold=false)=>
      ops.push(rgb(color)+" rg BT /"+(bold?"FB":"FR")+" "+size+" Tf 1 0 0 1 "+x+" "+y+
       " Tm ("+esc(value)+") Tj ET");
    rect(0,752,595,90,navy);
    text(42,802,"SCHOOLNET | LABORATOIRE ISOLE",12,[1,1,1],true);
    text(42,782,"BULLETIN TRIMESTRIEL - DOCUMENT FICTIF",13,[1,1,1],true);
    text(42,764,"SPECIMEN - NE PAS PUBLIER - AUCUNE VALEUR ADMINISTRATIVE",8,[1,0.75,0.75],true);
    text(42,731,"Revision du bulletin : "+info.documentRevision+"  |  Source SHA-256 : "+info.sourceDigest.slice(0,18),8,blue);
    line(42,719,553,719);
    text(42,700,"ELEVE (fictif) : "+clean(info.studentName,55),11,navy,true);
    text(42,682,"Etablissement : "+info.schoolId.slice(0,8)+"  |  Classe : "+info.classId.slice(0,8)+
      "  |  Periode : "+info.periodId.slice(0,8),9);
    text(42,665,"Annee : "+info.schoolYearId.slice(0,8)+"  |  Dossier : "+info.caseId.slice(0,8),8);
    text(42,641,"RESULTATS PAR MATIERE (situation fictive)",11,navy,true);
    rect(42,606,511,23,navy);
    text(51,614,"Matiere",9,[1,1,1],true);
    text(343,614,"Coef.",9,[1,1,1],true);
    text(407,614,"Moy./20",9,[1,1,1],true);
    text(489,614,"Points",9,[1,1,1],true);
    text(42,47,"SPECIMEN - NON SIGNE - NON PUBLIE",8,[0.62,0.18,0.22],true);
    text(492,47,"Page "+pages.length,8);
    return {ops,text,line,rect};
  }
  let ctx=addPage(),y=592;
  for(let i=0;i<info.rows.length;i++){
    const row=info.rows[i],lines=wrap(row.name,46);
    const height=Math.max(28,lines.length*13+9);
    if(y-height<140){ctx=addPage();y=592;}
    ctx.rect(42,y-height,511,height,i%2===0?muted:[1,1,1]);
    for(let k=0;k<lines.length;k++)ctx.text(51,y-17-k*13,lines[k],9);
    ctx.text(348,y-17,fmt(row.coefficient),9);
    ctx.text(412,y-17,fmt(row.average),9);
    ctx.text(490,y-17,fmt(row.average*row.coefficient),9);
    ctx.line(42,y-height,553,y-height);y-=height;
  }
  if(y<185){ctx=addPage();y=592;}
  ctx.rect(42,y-59,511,54,muted);
  ctx.text(51,y-25,"MOYENNE GENERALE DU SNAPSHOT APPROUVE",9,blue,true);
  ctx.text(51,y-45,fmt(info.general)+" / 20",15,navy,true);
  ctx.text(42,y-91,"Aucun rang, decision, visa, signature ou cachet n'est genere.",9);
  ctx.text(42,y-109,"Document conserve en acces prive, jamais publie aux familles.",8);
  return pages;
}
function toPdf(pages){
  const objects=[null],add=v=>(objects.push(v),objects.length-1);
  const f1=add("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>");
  const f2=add("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>");
  const rootPages=add(""),ids=[];
  for(const ops of pages){
    const data=Buffer.from(ops.join("\n")+"\n","latin1");
    const stream=add(Buffer.concat([
      Buffer.from("<< /Length "+data.length+" >>\nstream\n","latin1"),
      data,Buffer.from("endstream","latin1")
    ]));
    ids.push(add("<< /Type /Page /Parent "+rootPages+" 0 R /MediaBox [0 0 595 842] "+
      "/Resources << /Font << /FR "+f1+" 0 R /FB "+f2+" 0 R >> >> /Contents "+stream+" 0 R >>"));
  }
  objects[rootPages]="<< /Type /Pages /Count "+ids.length+" /Kids ["+
    ids.map(n=>n+" 0 R").join(" ")+"] >>";
  const catalog=add("<< /Type /Catalog /Pages "+rootPages+" 0 R >>");
  const chunks=[Buffer.from("%PDF-1.4\n%\xE2\xE3\xCF\xD3\n","latin1")];
  const offsets=[0];let position=chunks[0].length;
  for(let i=1;i<objects.length;i++){
    offsets.push(position);
    const data=Buffer.concat([Buffer.from(i+" 0 obj\n","latin1"),
      Buffer.isBuffer(objects[i])?objects[i]:Buffer.from(objects[i],"latin1"),
      Buffer.from("\nendobj\n","latin1")]);
    chunks.push(data);position+=data.length;
  }
  const xref=position;let tail="xref\n0 "+objects.length+"\n0000000000 65535 f \n";
  for(let i=1;i<objects.length;i++)tail+=String(offsets[i]).padStart(10,"0")+" 00000 n \n";
  tail+="trailer\n<< /Size "+objects.length+" /Root "+catalog+" 0 R >>\nstartxref\n"+xref+"\n%%EOF\n";
  return Buffer.concat([...chunks,Buffer.from(tail,"latin1")]);
}
export function renderPrivateLabBulletin(value){
  const info=assertApprovedLabSnapshot(value),bytes=toPdf(pdfPageOps(info));
  if(bytes.length<500||bytes.length>1_048_576||
     !bytes.subarray(0,8).toString("latin1").startsWith("%PDF-1.4"))
    throw Error("S4D6_PDF_REJECTED");
  return {bytes,sha256:createHash("sha256").update(bytes).digest("hex"),info};
}
