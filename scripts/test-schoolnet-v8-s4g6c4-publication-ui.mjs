import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {publicationPilotEnabled,allowedViewer,parseControls,parseDocuments,parseDownloadProof,publicationReadiness,planPublication,validateCommandResult,PILOT_SCOPE,PILOT_URL} from "../src/features/official-documents/lib/hostedPublicationModel.ts";
import {SCHOOLNET_PUBLICATION_RELEASED} from "../src/features/official-documents/lib/hostedPublicationRelease.ts";
const id=n=>"00000000-0000-4000-8000-"+String(n).padStart(12,"0");
const now=Date.parse("2026-12-07T12:00:00Z"),sha="a".repeat(64);
const labels={schoolName:"Collège Test Code Auto",schoolYear:"2026-2027",className:"6e A",periodName:"Premier trimestre",specimen:true};
const capabilities={authorize:false,request:false,finalize:false,withdraw:false};
const base={...labels,available:true,caseId:id(1),version:11,revision:3,state:"approved",capabilities,document:{sha256:sha,bytes:30901},authorization:null,request:null,publication:null};
const authorization={eventId:id(2),status:"authorized_pending_checks",version:11,revision:3,sha256:sha};
const request={requestId:id(3),expiresAt:"2026-12-07T13:00:00Z",current:true};
const publication={eventId:id(4),status:"published_specimen",version:11,revision:3,currentRevision:true};
const allow=(...actions)=>({...capabilities,...Object.fromEntries(actions.map(x=>[x,true]))});
const actions=c=>Object.entries(publicationReadiness(parseControls(c),now).actions).filter(([,yes])=>yes).map(([a])=>a);
test("only explicit development opt-in, exact hosted project, loopback port and real role",()=>{
 const e={dev:true,optIn:"1",origin:"http://localhost:5173",url:PILOT_URL};
 assert.equal(publicationPilotEnabled(e),true);assert.equal(publicationPilotEnabled({...e,origin:"http://127.0.0.1:5173",url:PILOT_URL+"/"}),true);
 for(const invalid of [{...e,dev:false},{...e,optIn:undefined},{...e,optIn:"true"},{...e,origin:"http://localhost:5174"},{...e,origin:"https://localhost:5173"},{...e,url:"http://127.0.0.1:54321"},{...e,url:PILOT_URL+".example.test"}])assert.equal(publicationPilotEnabled(invalid),false);
 assert.equal(allowedViewer({id:id(10),role:"parent",isDemo:false},"parent"),true);
 for(const u of [null,{id:"demo",role:"parent",isDemo:true},{id:id(10),role:"teacher"},{id:id(10),role:"school_admin"},{id:id(10),role:"parent",isDemo:true}])assert.equal(allowedViewer(u,"parent"),false);
});
test("R2.3-C.6 released production gate requires exact origin and rejects dormant, dev and preview",()=>{
 assert.equal(SCHOOLNET_PUBLICATION_RELEASED,true);
 const e={dev:false,prod:true,productionReleased:SCHOOLNET_PUBLICATION_RELEASED,optIn:undefined,origin:"https://schoolnet-snowy.vercel.app",url:PILOT_URL};
 assert.equal(publicationPilotEnabled(e),true);
 for(const invalid of [{...e,productionReleased:false,optIn:"1"},{...e,productionReleased:undefined,optIn:"1"},{...e,dev:true},{...e,prod:false},{...e,origin:"http://localhost:5173",dev:true,prod:false,optIn:"1"},{...e,origin:"http://schoolnet-snowy.vercel.app"},{...e,origin:"https://schoolnet-snowy.vercel.app.example.test"},{...e,origin:"https://schoolnet-preview.vercel.app"},{...e,origin:e.origin+":8443"},{...e,url:PILOT_URL+".example.test"},{...e,url:"https://other.supabase.co"}])assert.equal(publicationPilotEnabled(invalid),false);
 const api=readFileSync("src/features/official-documents/lib/hostedPublicationApi.ts","utf8");
 assert.match(api,/productionReleased:SCHOOLNET_PUBLICATION_RELEASED/);
 assert.match(api,/prod:import\.meta\.env\.PROD/);
 assert.doesNotMatch(readFileSync("src/features/official-documents/lib/hostedPublicationRelease.ts","utf8"),/import\.meta|window|localStorage|sessionStorage/);
});
test("controls validate the bounded current evidence, reject malformed and cross-scope results",()=>{
 assert.deepEqual(parseControls({available:false}),{available:false});
 assert.deepEqual(parseControls(base),base);
 for(const value of [null,{available:false,caseId:id(1)},{...base,caseId:"x"},{...base,schoolName:"Autre collège"},{...base,specimen:false},{...base,document:{...base.document,path:"secret"}},{...base,capabilities:{...capabilities,finalize:1}},{...base,state:"submitted"},{...base,request},{...base,authorization:{...authorization,version:12}},{...base,publication:{...publication,currentRevision:false}},{...base,publication:{...publication,revision:4}}])assert.throws(()=>parseControls(value));
});
test("separate authority, explicit request, expiry, stale revisions and withdrawal",()=>{
 assert.deepEqual(actions({...base,capabilities:allow("authorize")}),["authorize"]);
 assert.deepEqual(actions({...base,authorization,capabilities:allow("authorize")}),["cancel"]);
 assert.deepEqual(actions({...base,authorization,capabilities:allow("request")}),["request"]);
 assert.deepEqual(actions({...base,authorization,request,capabilities:allow("request")}),[]);
 assert.deepEqual(actions({...base,authorization,request,capabilities:allow("finalize")}),["finalize"]);
 assert.deepEqual(actions({...base,authorization,request:{...request,current:false},capabilities:allow("finalize")}),[]);
 assert.deepEqual(actions({...base,authorization,request:{...request,expiresAt:"2026-12-07T11:00:00Z"},capabilities:allow("request","finalize")}),["request"]);
 assert.deepEqual(actions({...base,authorization:{...authorization,sha256:"b".repeat(64)},request,capabilities:allow("finalize")}),[]);
 assert.deepEqual(actions({...base,authorization:{...authorization,status:"authorization_cancelled"},request,capabilities:allow("finalize")}),[]);
 assert.deepEqual(actions({...base,authorization,request,publication,capabilities:allow("authorize","request","finalize","withdraw")}),["withdraw"]);
 assert.deepEqual(actions({...base,authorization,request,publication:{...publication,status:"withdrawn_specimen"},capabilities:allow("finalize","request")}),[]);
 assert.deepEqual(actions({...base,version:12,revision:4,authorization,publication:{...publication,currentRevision:false,status:"withdrawn_specimen"},capabilities:allow("authorize")}),["authorize","cancel"]);
 // A withdrawal remains possible after correction even when current PDF absent.
 assert.deepEqual(actions({...base,state:"correction_requested",version:12,document:null,authorization,publication:{...publication,currentRevision:false},capabilities:allow("withdraw")}),["withdraw"]);
});
test("exact commands, confirmation target, prior event, required reason and no direct receipt or file input",()=>{
 const key=id(5),auth=planPublication(parseControls({...base,capabilities:allow("authorize")}),"authorize","",key,now);
 assert.deepEqual(auth.body,{p_case:id(1),p_version:11,p_sha:sha,p_action:"authorize",p_expected:null,p_key:key,p_reason:null});
 const req=planPublication(parseControls({...base,authorization,request:{...request,current:false},capabilities:allow("request")}),"request","",key,now);
 assert.equal(req.body.p_previous,id(3));assert.equal(req.body.p_event,id(2));
 const c=parseControls({...base,authorization,request,capabilities:allow("finalize")});
 const finalize=planPublication(c,"finalize","",key,now);
 assert.deepEqual(finalize.body,{caseId:id(1),version:11,requestId:id(3),sha256:sha,previousEventId:null,idempotencyKey:key});
 assert.equal(finalize.endpoint,"schoolnet-pilot-publication");assert.equal(finalize.kind,"edge");
 const next=planPublication({...c,request:{...request,requestId:id(6)}},"finalize","",key,now);
 assert.notDeepEqual(next,finalize);
 const withdr=parseControls({...base,publication,capabilities:allow("withdraw")});
 assert.throws(()=>planPublication(withdr,"withdraw","x",key,now));
 assert.throws(()=>planPublication(withdr,"authorize","",key,now));
 assert.deepEqual(planPublication(withdr,"withdraw","  QA retrait  ",key,now).body,{p_case:id(1),p_expected:id(4),p_key:key,p_reason:"QA retrait"});
 const cancel=parseControls({...base,state:"correction_requested",version:12,document:null,authorization,capabilities:allow("authorize")});
 assert.equal(planPublication(cancel,"cancel","QA annulation",key,now).body.p_version,11);
 const valid={caseId:id(1),eventId:id(4),revision:3,status:"published_specimen",replayed:false,recipientAccessRequiresVerification:true};
 assert.doesNotThrow(()=>validateCommandResult(valid,finalize));
 for(const invalid of [{...valid,caseId:id(7)},{...valid,revision:2},{...valid,receiptId:id(8)},{...valid,recipientAccessRequiresVerification:false},{...valid,status:"withdrawn_specimen"}])assert.throws(()=>validateCommandResult(invalid,finalize));
});
test("family catalogue and proof refuse other identity, unexpected paths and revision mismatch",()=>{
 const doc={...labels,caseId:id(1),publicationId:id(4),revision:3,bytes:30901};
 assert.deepEqual(parseDocuments([]),[]);assert.deepEqual(parseDocuments([doc]),[doc]);
 for(const x of [[doc,doc],[{...doc,studentId:id(8)}],[{...doc,sha256:sha}],[{...doc,objectPath:"private"}],[{...doc,bytes:1048577}],[{...doc,specimen:false}]])assert.throws(()=>parseDocuments(x));
 const proof={...PILOT_SCOPE,caseId:doc.caseId,publicationId:doc.publicationId,revision:3,bytes:30901,sha256:sha,sourceDigest:"b".repeat(64),fingerprint:"c".repeat(64)};
 assert.deepEqual(parseDownloadProof(proof,doc),proof);
 for(const x of [{...proof,schoolId:id(9)},{...proof,publicationId:id(5)},{...proof,bytes:1000},{...proof,revision:2},{...proof,path:"private"}])assert.throws(()=>parseDownloadProof(x,doc));
});
test("role-gated routes, existing V1 preserved, exact original JWT transport and no browser Storage privilege",()=>{
 const read=p=>readFileSync(p,"utf8");
 const router=read("src/routes/router.tsx"),nav=read("src/layouts/DashboardLayout.tsx"),gate=read("src/features/official-documents/pages/HostedPublicationPilotGate.tsx"),ui=read("src/features/official-documents/pages/HostedPublicationPilotPage.tsx"),api=read("src/features/official-documents/lib/hostedPublicationApi.ts");
 for(const [route,role] of [["school/bulletin-publication","school_admin"],["parent/published-bulletins","parent"],["student/published-bulletins","student"]]){
  assert.ok(router.includes('path: "'+route+'", element: <HostedPublicationPilotGate viewerRole="'+role+'"'));
  assert.ok(nav.includes('canOpenPublicationPilot(user,"'+role+'")&&<NavLink className={navItem} to="/app/'+route+'"'));
 }
 assert.match(gate,/!canOpenPublicationPilot\(user,viewerRole\)/);assert.match(gate,/Navigate replace/);
 assert.match(ui,/user.id\+"\|"\+viewerRole/);assert.match(ui,/Je confirme cette décision/);assert.match(ui,/Motif obligatoire/);
 assert.match(ui,/setTick\(n=>n\+1\)/);assert.match(ui,/URL.revokeObjectURL/);assert.match(ui,/controller.abort\(\)/);
 assert.match(api,/VITE_SCHOOLNET_PUBLICATION_PILOT/);assert.match(api,/getUser\(token\)/);assert.match(api,/getSession\(\)/);
 assert.match(api,/JSON.stringify\(fresh\)!==JSON.stringify\(planned\)/);assert.match(api,/crypto.subtle.digest\("SHA-256",buffer\)/);
 assert.match(api,/family_download_proof/);assert.match(api,/my_published_bulletins/);assert.match(api,/credentials:"omit",redirect:"error"/);
 assert.doesNotMatch(api,/service_role|SERVICE_ROLE|createSignedUrl|\.storage\.|localStorage|sessionStorage|setInterval/);
 assert.doesNotMatch(ui,/\.rpc\(|\.storage\.|schoolnet_bulletin_v2_pilot_publication_finalize|publication_file_receipt/);
 assert.match(router,/student\/report-cards/);assert.match(router,/parent\/report-cards/);
});
