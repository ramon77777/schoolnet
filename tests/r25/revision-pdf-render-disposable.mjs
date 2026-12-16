// Real R2 snapshot rendered from the alternate original-session SQL recipe.
 // The enclosing transaction is rolled back; no PDF is uploaded or published.
import assert from "node:assert/strict";
import {createHash} from "node:crypto";
import {spawnSync} from "node:child_process";
import {mkdirSync,writeFileSync,readdirSync,realpathSync} from "node:fs";
import {join} from "node:path";
import {renderR25ProfessionalBulletin} from "../../supabase/proposals/r25-professional-pdf/schoolnetR25ProfessionalPdf.mjs";
function tool(command,args){
 const result=spawnSync(command,args,{encoding:"utf8",timeout:30000,maxBuffer:8_000_000});
 assert.equal(result.status,0,command+" failed: "+String(result.stderr??"").slice(0,1200));return result.stdout;
}
export function testRevisionPdfRender({source,expected,sourceText},oldDigest){
 assert.equal(process.env.CI,"true");
 assert.equal(source.caseState,"approved");assert.equal(source.documentRevision,2);assert.equal(expected.documentRevision,2);
 assert.notEqual(expected.sourceDigest,oldDigest);
 assert.equal(createHash("sha256").update(sourceText).digest("hex"),expected.sourceDigest);
 const rendered=renderR25ProfessionalBulletin(source,expected,sourceText);
 const replay=renderR25ProfessionalBulletin(source,expected,sourceText);
 assert.equal(rendered.sha256,createHash("sha256").update(rendered.bytes).digest("hex"));assert.deepEqual(replay.bytes,rendered.bytes);
 for(const [v,e] of [[source,{...expected,documentRevision:1}],[{...source,documentRevision:1},expected],[{...source,sourceDigest:oldDigest},{...expected,sourceDigest:oldDigest}],[{...source,caseState:"submitted"},expected],[{...source,documentRevision:51},{...expected,documentRevision:51}]])assert.throws(()=>renderR25ProfessionalBulletin(v,e,sourceText),/R25_PDF_/);
 // Test actual R2 contents and pagination in the same Poppler-enabled CI jobs.
 if(process.env.SCHOOLNET_R25_FULL_CIRCUIT==="true"){
  const mode=process.env.SCHOOLNET_R25_PED_MODE;assert.ok(["simplified","advanced"].includes(mode));
  const dir=join(realpathSync(process.env.RUNNER_TEMP),"schoolnet-r25-pdf-preview",mode,"revision-2");mkdirSync(dir,{recursive:true});
  const pdf=join(dir,"SCHOOLNET-Specimen-R25-R2.pdf");writeFileSync(pdf,rendered.bytes,{flag:"wx"});
  const info=tool("pdfinfo",[pdf]);assert.match(info,/Page size:\s+595 x 842 pts \(A4\)/);assert.equal(Number(info.match(/^Pages:\s+(\d+)$/m)?.[1]),rendered.pages);
  const text=tool("pdftotext",["-layout","-enc","UTF-8",pdf,"-"]).replace(/\s+/g," ");
  for(const fragment of ["SPÉCIMEN NON OFFICIEL","Révision 2","QA ELEVE FICTIF","QA nouvelle synthèse révision","NON SIGNÉ"])assert.ok(text.includes(fragment),"Missing R2 PDF text: "+fragment);
  assert.ok(!text.includes("QA synthèse finale"));
  tool("pdftoppm",["-r","140","-png",pdf,join(dir,"page")]);assert.equal(readdirSync(dir).filter(n=>/^page-\d+\.png$/.test(n)).length,rendered.pages);
 }
 console.log("PASS R25 REVISION PDF: actual approved R2 source, R1 digest rejection, deterministic bytes, visible revision and corrected content; no publication");
}
