import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {parsePdfStatus,pdfPreparationActions,pdfPreparationCommand,parsePdfMutation,samePdfStatus,mayConfirmPdfVisa,pedPdfEntry} from "../../src/features/official-documents/lib/r25PublicationUiModel.ts";
import {parsePedDetail,parsePedRevision,attachPedRevision} from "../../src/features/official-documents/lib/r25PedagogicalModel.ts";
import {revisionFixture} from "./revision-ui-fixture.mjs";
const id=n=>"a1000000-0000-4000-8000-"+String(n).padStart(12,"0"),hash="a".repeat(64);
const entry={schoolId:id(1),caseId:id(2),caseVersion:3,revision:1,specimenOnly:true};
const initial={caseId:entry.caseId,caseVersion:3,artifactId:null,visaId:null,sha256:null,bytes:null,specimenOnly:true};
const reserved={...initial,sha256:hash,bytes:8354},prepared={...reserved,artifactId:id(3)},signed={...prepared,visaId:id(4)};
test("exact status contract, valid stages and rejection of leaked fields",()=>{
 for(const v of [initial,reserved,prepared,signed])assert.deepEqual(parsePdfStatus(v,entry),v);
 assert.deepEqual(pdfPreparationActions(initial),{prepare:true,preview:false,visa:false});
 assert.deepEqual(pdfPreparationActions(prepared),{prepare:false,preview:true,visa:true});
 assert.deepEqual(pdfPreparationActions(signed),{prepare:false,preview:true,visa:false});
 for(const v of [{...initial,caseId:id(99)},{...initial,caseVersion:4},{...initial,specimenOnly:false},{...initial,artifactId:id(3)},{...initial,visaId:id(4)},{...initial,sha256:hash},{...prepared,bytes:1048577},{...prepared,path:"secret"},{...prepared,source:{}}])assert.throws(()=>parsePdfStatus(v,entry));
 assert.throws(()=>parsePdfStatus(prepared,{...entry,revision:2}));
});
test("narrow command, no direct worker RPC, source, paths, actor or client bytes",()=>{
 const common={schoolId:entry.schoolId,caseId:entry.caseId,caseVersion:3};
 assert.deepEqual(pdfPreparationCommand(entry,"status"),{...common,action:"status"});
 assert.deepEqual(pdfPreparationCommand(entry,"prepare",initial),{...common,action:"prepare"});
 assert.deepEqual(pdfPreparationCommand(entry,"prepare",reserved),{...common,action:"prepare"});
 for(const action of ["preview","visa"])assert.deepEqual(pdfPreparationCommand(entry,action,prepared),{...common,action,artifactId:id(3),sha256:hash,bytes:8354});
 for(const [action,status] of [["visa",initial],["preview",reserved],["prepare",prepared],["visa",signed],["register",initial],["prepare",null]])assert.throws(()=>pdfPreparationCommand(entry,action,status));
});
test("mutation response must match exact reservation and artifact, no false success",()=>{
 const registration={...prepared,action:"register",replayed:false};
 assert.deepEqual(parsePdfMutation(registration,entry,initial,"prepare"),prepared);
 assert.deepEqual(parsePdfMutation({...registration,replayed:true},entry,reserved,"prepare"),prepared);
 assert.deepEqual(parsePdfMutation({...signed,action:"visa",replayed:false},entry,prepared,"visa"),signed);
 for(const v of [{...registration,artifactId:null},{...registration,caseId:id(99)},{...registration,sha256:"b".repeat(64)},{...registration,bytes:8355},{...registration,action:"visa"},{...registration,objectPath:"secret"}])assert.throws(()=>parsePdfMutation(v,entry,reserved,"prepare"));
 assert.throws(()=>parsePdfMutation({...signed,artifactId:id(99),action:"visa",replayed:false},entry,prepared,"visa"));
 assert.throws(()=>parsePdfMutation({...prepared,action:"visa",replayed:false},entry,prepared,"visa"));
});
test("manual visa attestation tied to exact freshly verified preview",()=>{
 assert.equal(samePdfStatus(prepared,{...prepared}),true);
 assert.equal(mayConfirmPdfVisa(prepared,prepared,true,true),true);
 for(const [current,preview,opened,reviewed] of [[prepared,null,true,true],[prepared,prepared,false,true],[prepared,prepared,true,false],[prepared,{...prepared,sha256:"b".repeat(64)},true,true],[signed,prepared,true,true],[reserved,reserved,true,true]])assert.equal(mayConfirmPdfVisa(current,preview,opened,reviewed),false);
});
test("shared operation lock, fresh controls, single mutation, temporary PDF only",()=>{
 const api=readFileSync("src/features/official-documents/lib/r25PublicationUiApi.ts","utf8"),panel=readFileSync("src/features/official-documents/components/R25OperatorPanel.tsx","utf8"),view=readFileSync("src/features/official-documents/components/R25PdfPreparationPanel.tsx","utf8"),release=readFileSync("src/features/official-documents/lib/r25PublicationRelease.ts","utf8");
 const execute=api.slice(api.indexOf("export async function executeR25PdfPreparation"),api.indexOf("export async function previewR25PreparedPdf"));
 const preview=api.slice(api.indexOf("export async function previewR25PreparedPdf"),api.indexOf("export function r25PdfPreparationError"));
 assert.match(execute,/if\(!samePdfStatus\(current,fresh\)\)/);assert.match(execute,/catch\{throw Error\("PDF_RESULT_UNCONFIRMED"\);\}/);
 assert.equal((execute.match(/await request\(/g)??[]).length,1);
 assert.match(preview,/crypto\.subtle\.digest\("SHA-256"/);assert.match(preview,/samePdfStatus\(fresh,after\)/);
 assert.doesNotMatch(execute+preview,/p_actor|p_session|p_content|SERVICE_ROLE|storage\.from|localStorage|sessionStorage/);
 assert.match(panel,/function beginPdf\(\)\{if\(entry\.revision!==1\|\|running\.current/);assert.match(panel,/entry\.revision===1&&action===null&&loaded\?\.controls/);assert.match(panel,/if\(reload\)setTick/);assert.match(panel,/disabled=\{busy\|\|!controls\}/);
 assert.match(view,/URL\.revokeObjectURL/);assert.match(view,/URL\.createObjectURL/);assert.match(view,/if\(!begin\(\)\)return/);assert.match(view,/mayConfirmPdfVisa\(current,preview\?\.status/);
 assert.doesNotMatch(view,/localStorage|sessionStorage|setInterval|worker_commit|\/storage\/v1/);
 assert.match(release,/SCHOOLNET_R25_RELEASED\s*(?::\s*boolean)?\s*=\s*false/);
});

test("PDF eligibility derives only from current approved exact pedagogical scope",()=>{
 const build=(role,state,revision,options={})=>{const f=revisionFixture(role,state,revision,options);return {e:f.entry,d:attachPedRevision(parsePedDetail(f.detail,f.entry),parsePedRevision(f.raw,f.entry,null))};};
 for(const revision of [1,2,50]){
  const {e,d}=build("approver","approved",revision),pdf=pedPdfEntry(e,d,null);
  assert.equal(pdf.revision,revision);assert.equal(pdf.caseVersion,3*revision);assert.equal(pdf.caseId,d.caseId);
  assert.equal(pedPdfEntry(e,d,1),null);
  assert.equal(pedPdfEntry({...e,schoolId:id(99)},d,null),null);
  assert.equal(pedPdfEntry({...e,scopeId:id(99)},d,null),null);
  assert.equal(pedPdfEntry(e,{...d,sourceMatches:false},null),null);
  assert.equal(pedPdfEntry(e,{...d,policyReady:false},null),null);
  assert.equal(pedPdfEntry(e,{...d,revision:{...d.revision,selectedRevision:0}},null),null);
  assert.equal(pedPdfEntry(e,{...d,revision:{...d.revision,caseVersion:2}},null),null);
  assert.equal(pedPdfEntry(e,{...d,revision:{...d.revision,selectedDigest:"f".repeat(64)}},null),null);
  const s={...initial,caseId:pdf.caseId,caseVersion:pdf.caseVersion};
  const file={...s,artifactId:id(3),sha256:hash,bytes:8354};
  assert.deepEqual(parsePdfStatus(s,pdf),s);
  assert.equal(pdfPreparationCommand(pdf,"prepare",s).caseVersion,3*revision);
  assert.deepEqual(parsePdfMutation({...file,action:"register",replayed:false},pdf,s,"prepare"),file);
  assert.throws(()=>parsePdfStatus(s,{...pdf,revision:51}));
  assert.throws(()=>pdfPreparationCommand({...pdf,caseVersion:pdf.caseVersion+1},"status"));
  assert.equal(mayConfirmPdfVisa(file,{...file,caseVersion:pdf.caseVersion+3},true,true),false);
 }
 for(const [role,state,changed] of [["teacher","approved",false],["approver","submitted",false],["approver","refused",false],["approver","correction_requested",false],["approver","approved",true]]){
  const {e,d}=build(role,state,2,{changed});assert.equal(pedPdfEntry(e,d,null),null);
 }
});
test("pedagogical PDF access rechecks exact dossier and original session, never publication binding",()=>{
 const api=readFileSync("src/features/official-documents/lib/r25PublicationUiApi.ts","utf8"),page=readFileSync("src/features/official-documents/pages/R25PedagogicalWorkspace.tsx","utf8"),view=readFileSync("src/features/official-documents/components/R25PdfPreparationPanel.tsx","utf8");
 const guard=api.slice(api.indexOf("async function verifyPdfContext"),api.indexOf("const readPdfStatus"));
 assert.match(guard,/if\(!context\)\{if\(entry\.revision!==1\)/);
 assert.match(guard,/await readPed\(token,context\.entry,signal\)/);
 assert.match(guard,/!samePedDetail\(context\.detail,fresh\)/);
 assert.match(guard,/await verify\(viewer,"school_admin",token,signal\)/);
 for(const fn of ["readR25PdfPreparation","executeR25PdfPreparation","previewR25PreparedPdf"]){
  const start=api.indexOf("export async function "+fn),end=api.indexOf("\n}",start);
  assert.ok((api.slice(start,end).match(/await verifyPdfContext\(/g)??[]).length>=2);
 }
 assert.match(page,/function beginPdf\(\)\{\s*if\(running\.current\|\|action\|\|!pdfEntry/);
 assert.match(page,/detail&&pdfEntry&&selectedRevision===null&&<R25PdfPreparationPanel/);
 assert.match(page,/pedagogical=\{\{entry,detail\}\}/);
 assert.match(page,/if\(reload\)setTick/);
 assert.doesNotMatch(page,/bindingId|publishThroughEdge|operatorCommand/);
 assert.match(view,/Les décisions de publication de cette révision restent soumises/);
 assert.match(view,/status\.caseVersion===entry\.caseVersion/);
});
