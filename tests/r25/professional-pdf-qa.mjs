// CI-only professional specimen rendered from the REAL approved SQL source.
// No fixture identity substitution and no live student data. Independent
// frozen-text digest, real PDF structure/text/raster checks and immutable bytes.
import assert from "node:assert/strict";
import {createHash} from "node:crypto";
import {spawnSync} from "node:child_process";
import {mkdirSync,writeFileSync,readdirSync,realpathSync} from "node:fs";
import {join} from "node:path";
import {renderR25ProfessionalBulletin} from "../../supabase/proposals/r25-professional-pdf/schoolnetR25ProfessionalPdf.mjs";
function tool(command,args){
 const result=spawnSync(command,args,{encoding:"utf8",timeout:30000,maxBuffer:8_000_000});
 assert.equal(result.status,0,command+" failed: "+String(result.stderr??"").slice(0,1200));
 return result.stdout;
}
export function renderQaBulletin({exec,owner,cid,ready,mode,verify,revision=1,correctedFrom=null}){
 assert.equal(process.env.CI,"true");
 assert.ok(["simplified","advanced"].includes(mode));
 const source=JSON.parse(exec(owner(7,verify)));
 const expected=JSON.parse(exec("SELECT jsonb_build_object('caseId',c.id,'schoolId',c.school_id,'schoolYearId',c.school_year_id,'classId',c.class_id,'periodId',c.period_id,'studentId',c.student_id,'snapshotId',c.snapshot_id,'sourceDigest',s.source_digest,'documentRevision',c.document_revision) FROM schoolnet_private.school_bulletin_v2_cases c JOIN schoolnet_private.school_bulletin_v2_snapshots s ON s.id=c.snapshot_id AND s.r25_scope_id=c.r25_scope_id WHERE c.id="+cid+" AND c.r25_scope_id IS NOT NULL AND c.state='approved'"));
 const frozen=Buffer.from(exec("SELECT encode(convert_to(s.source_projection::text,'UTF8'),'hex') FROM schoolnet_private.school_bulletin_v2_cases c JOIN schoolnet_private.school_bulletin_v2_snapshots s ON s.id=c.snapshot_id WHERE c.id="+cid),"hex").toString("utf8");
 assert.equal(createHash("sha256").update(frozen).digest("hex"),ready.digest);
 assert.equal(expected.sourceDigest,ready.digest);assert.equal(source.documentRevision,revision);
 assert.equal(source.projection.professional.identity.officialName,"QA ELEVE FICTIF");
 const rendered=renderR25ProfessionalBulletin(source,expected,frozen);
 const again=renderR25ProfessionalBulletin(source,expected,frozen);
 assert.deepEqual(again.bytes,rendered.bytes);assert.equal(again.sha256,rendered.sha256);
 assert.equal(rendered.sha256,createHash("sha256").update(rendered.bytes).digest("hex"));
 assert.equal(rendered.info.renderFormat,"SCHOOLNET_R25_PROFESSIONAL_A4_V1");
 assert.ok(rendered.pages>=1&&rendered.pages<=20);
 for(const [v,e,t] of [
  [{...source,documentRevision:revision===1?2:1},expected,frozen],
  [source,{...expected,schoolId:"a1000000-0000-4000-8000-000000000099"},frozen],
  [{...source,caseState:"submitted"},expected,frozen],
  [{...source,projection:{...source.projection,averageOn20:15}},expected,frozen],
  [source,expected,frozen+" "],
  [{...source,projection:{...source.projection,studentId:"a1000000-0000-4000-8000-000000000099"}},expected,frozen]
 ])assert.throws(()=>renderR25ProfessionalBulletin(v,e,t),/R25_PDF_/);
 const dir=join(realpathSync(process.env.RUNNER_TEMP),"schoolnet-r25-pdf-preview",mode,...(correctedFrom===null?[]:["republication-R"+revision]));
 mkdirSync(dir,{recursive:true});
 const pdf=join(dir,"SCHOOLNET-Specimen-R25-R"+revision+".pdf");
 writeFileSync(pdf,rendered.bytes,{flag:"wx"});
 const info=tool("pdfinfo",[pdf]);
 assert.match(info,/Page size:\s+595 x 842 pts \(A4\)/);
 assert.equal(Number(info.match(/^Pages:\s+(\d+)$/m)?.[1]),rendered.pages);
 assert.match(info,/Encrypted:\s+no/);
 const text=tool("pdftotext",["-layout","-enc","UTF-8",pdf,"-"]).replace(/\s+/g," ");
 for(const fragment of ["SPÉCIMEN NON OFFICIEL","QA ELEVE FICTIF","14,00","Visa administratif : consulter SCHOOLNET","Statut de publication : voir SCHOOLNET","NON SIGNÉ","Aucune séance : données indéterminées.","QA-PV"])assert.ok(text.includes(fragment),"Missing PDF text: "+fragment);
 assert.ok(text.includes("Révision "+revision));
 if(correctedFrom!==null){assert.equal(revision,correctedFrom+1);assert.ok(text.includes("QA correction HTTP après publication R"+correctedFrom));}
 else if(revision===2)assert.ok(text.includes("QA nouvelle synthèse révision"));
 assert.ok(!text.includes("NON PUBLIÉ"));assert.ok(!text.includes("distinct à enregistrer"));
 tool("pdftoppm",["-r","140","-png",pdf,join(dir,"page")]);
 assert.equal(readdirSync(dir).filter(n=>/^page-\d+\.png$/.test(n)).length,rendered.pages);
 // Corrupt one byte without changing the header or length. Never upload it.
 const bad=Buffer.from(rendered.bytes);bad[15]^=1;
 assert.notEqual(createHash("sha256").update(bad).digest("hex"),rendered.sha256);
 console.log("PASS R25 PROFESSIONAL PDF: "+mode+", exact approved scope, frozen JSONB SHA-256, deterministic real A4, neutral visa/publication mentions, extracted text and raster; "+rendered.pages+" page(s), "+rendered.bytes.length+" bytes");
 return {...rendered,wrong:bad};
}
