import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {parsePdfStatus,pdfPreparationActions,pdfPreparationCommand,parsePdfMutation,samePdfStatus,mayConfirmPdfVisa} from "../../src/features/official-documents/lib/r25PublicationUiModel.ts";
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
 assert.match(panel,/function beginPdf\(\)\{if\(running\.current/);assert.match(panel,/if\(reload\)setTick/);assert.match(panel,/disabled=\{busy\|\|!controls\}/);
 assert.match(view,/URL\.revokeObjectURL/);assert.match(view,/URL\.createObjectURL/);assert.match(view,/if\(!begin\(\)\)return/);assert.match(view,/mayConfirmPdfVisa\(current,preview\?\.status/);
 assert.doesNotMatch(view,/localStorage|sessionStorage|setInterval|worker_commit|\/storage\/v1/);
 assert.match(release,/SCHOOLNET_R25_RELEASED\s*(?::\s*boolean)?\s*=\s*false/);
});
