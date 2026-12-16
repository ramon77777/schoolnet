import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {R25_PROJECT,R25_ORIGIN,r25UiEnabled,allowedR25Viewer,parseSchools,allowedSchools,parseConfig,parseHistory,configurationCommand,validateConfigurationWrite,sameConfig,parseDocuments,parseProof,sameProof,sameDocument,filterDocuments} from "../../src/features/official-documents/lib/r25PublicationUiModel.ts";
import {SCHOOLNET_R25_RELEASED} from "../../src/features/official-documents/lib/r25PublicationRelease.ts";
const id=n=>"a1000000-0000-4000-8000-"+String(n).padStart(12,"0"),date="2026-12-09T12:00:00+00:00",hash="a".repeat(64);
const base={schoolId:id(1),configured:false,configurationId:null,version:0,mode:null,configuredAt:null,canConfigure:true};
const current={...base,configured:true,configurationId:id(2),version:1,mode:"simplified",configuredAt:date};
const row={configurationId:id(2),version:1,mode:"simplified",actorId:id(3),reason:"Décision de test",createdAt:date};
const doc={caseId:id(4),publicationId:id(5),revision:1,bytes:1000,schoolName:"École fictive",schoolYearName:"2026-2027",className:"6e A",periodName:"Premier trimestre",studentName:"Élève fictif",publishedAt:date,specimenOnly:true};
const proof={caseId:doc.caseId,publicationId:doc.publicationId,revision:1,bytes:doc.bytes,schoolId:id(1),schoolYearId:id(6),classId:id(7),periodId:id(8),sha256:hash,sourceDigest:"b".repeat(64),fingerprint:"c".repeat(64),specimenOnly:true};
test("release off, no demo/dev/preview/foreign role or project",()=>{
 assert.equal(SCHOOLNET_R25_RELEASED,false);
 const env={released:true,prod:true,dev:false,origin:R25_ORIGIN,url:R25_PROJECT};
 assert.equal(r25UiEnabled(env),true);
 for(const v of [{...env,released:false},{...env,dev:true},{...env,prod:false},{...env,url:"http://127.0.0.1:54321"},{...env,url:R25_PROJECT+".example"},{...env,origin:"http://localhost:5173"},{...env,origin:R25_ORIGIN+".example"}])assert.equal(r25UiEnabled(v),false);
 for(const role of ["admin","school_admin","parent","student"]){assert.equal(allowedR25Viewer({id:id(1),role},role),true);assert.equal(allowedR25Viewer({id:id(1),role,isDemo:true},role),false);assert.equal(allowedR25Viewer({id:id(1),role:"teacher"},role),false);}
});
test("existing active school catalog and exact local affiliation",()=>{
 const schools=[{id:id(1),code:"SCH-000001",name:"QA",status:"active"},{id:id(2),code:"SCH-000002",name:"Autre",status:"active"}],m={school_id:id(2),user_id:id(9),member_role:"school_admin",status:"active",revoked_at:null};
 assert.deepEqual(parseSchools(schools),schools);assert.deepEqual(allowedSchools(schools,[m],id(9)),[schools[1]]);
 for(const value of [[{...schools[0],status:"suspended"}],[schools[0],schools[0]],[{...schools[0],secret:1}]])assert.throws(()=>parseSchools(value));
 for(const value of [{...m,user_id:id(10)},{...m,revoked_at:date},{...m,member_role:"teacher"}])assert.throws(()=>allowedSchools(schools,[value],id(9)));
});
test("configuration never inferred or defaulted; strict role, scope and version",()=>{
 assert.deepEqual(parseConfig(base,id(1),"admin"),base);assert.deepEqual(parseConfig(current,id(1),"admin"),current);
 const readOnly={...current,canConfigure:false};assert.deepEqual(parseConfig(readOnly,id(1),"school_admin"),readOnly);
 for(const value of [{...base,mode:"simplified"},{...base,version:1},{...current,schoolId:id(2)},{...current,configuredAt:null},{...current,mode:"auto"},{...current,version:0},{...current,extra:true}])assert.throws(()=>parseConfig(value,id(1),"admin"));
 assert.throws(()=>parseConfig(current,id(1),"school_admin"));assert.throws(()=>configurationCommand(readOnly,"advanced","QA valid"));
 assert.deepEqual(configurationCommand(base,"simplified","  Motif valide  "),{p_school:id(1),p_expected_version:0,p_mode:"simplified",p_reason:"Motif valide"});
 assert.deepEqual(configurationCommand(current,"advanced","Motif valide"),{p_school:id(1),p_expected_version:1,p_mode:"advanced",p_reason:"Motif valide"});
 for(const [mode,why] of [["simplified","Motif valide"],["advanced","   x   "],["advanced","x".repeat(501)],["auto","Motif valide"]])assert.throws(()=>configurationCommand(current,mode,why));
 const next={...current,configurationId:id(11),version:2,mode:"advanced"};
 assert.deepEqual(validateConfigurationWrite(next,current,"advanced"),next);
 for(const invalid of [{...next,version:3},{...next,configurationId:current.configurationId},{...next,mode:"simplified"}])assert.throws(()=>validateConfigurationWrite(invalid,current,"advanced"));
 assert.equal(sameConfig(current,{...current}),true);assert.equal(sameConfig(current,next),false);
});
test("history must match the latest read and contain ordered contiguous versions",()=>{
 assert.deepEqual(parseHistory([],base),[]);assert.deepEqual(parseHistory([row],current),[row]);
 for(const value of [[],[{...row,version:2}],[{...row,configurationId:id(22)}],[{...row,reason:""}],[row,row]])assert.throws(()=>parseHistory(value,current));
 assert.throws(()=>parseHistory([row],{...current,canConfigure:false}));
});
test("family responses are actual R25 contracts, no storage path/extra fields or old specimen",()=>{
 assert.deepEqual(parseDocuments([doc]),[doc]);assert.deepEqual(parseDocuments([]),[]);
 for(const v of [[{...doc,revision:51}],[{...doc,revision:0}],[{...doc,revision:"2"}],[{...doc,revision:2.5}],[{...doc,specimenOnly:false}],[{...doc,bytes:1048577}],[{...doc,studentName:""}],[{...doc,objectPath:"private"}],[doc,doc]])assert.throws(()=>parseDocuments(v));
 assert.deepEqual(parseProof(proof,doc),proof);
 for(const v of [{...proof,caseId:id(99)},{...proof,publicationId:id(99)},{...proof,bytes:999},{...proof,sha256:"bad"},{...proof,specimenOnly:false},{...proof,path:"private"}])assert.throws(()=>parseProof(v,doc));
 assert.equal(sameProof(proof,{...proof}),true);assert.equal(sameProof(proof,{...proof,fingerprint:hash}),false);
 assert.deepEqual(filterDocuments([doc],"ecole eleve trimestre"),[doc]);assert.deepEqual(filterDocuments([doc],"autre"),[]);
});
test("routes and sidebar are separately gated; old pilot untouched; no client service key",()=>{
 const read=p=>readFileSync(p,"utf8"),router=read("src/routes/router.tsx"),layout=read("src/layouts/DashboardLayout.tsx"),api=read("src/features/official-documents/lib/r25PublicationUiApi.ts"),gate=read("src/features/official-documents/pages/R25PublicationGate.tsx");
 for(const [role,path] of [["admin","admin/r25-publication-settings"],["school_admin","school/r25-publication-settings"],["parent","parent/r25-bulletins"],["student","student/r25-bulletins"]]){
  assert.ok(router.includes('path: "'+path+'", element: <R25PublicationGate role="'+role+'"'));
  assert.ok(layout.includes('canOpenR25Ui(user,"'+role+'")&&<NavLink className={navItem} to="/app/'+path+'"'));
 }
 for(const role of ["school_admin","parent","student"])assert.ok(layout.includes('canOpenPublicationPilot(user,"'+role+'")'));
 assert.match(gate,/!canOpenR25Ui\(user,role\)/);assert.match(gate,/key=user\.id\+"\|"\+role/);
 assert.match(api,/released:SCHOOLNET_R25_RELEASED/);assert.match(api,/current\.data\.session\?\.access_token!==token/);
 assert.match(api,/p_school:schoolId,p_before_version:null,p_limit:20/);
 assert.match(api,/if\(!sameConfig\(current,fresh\)\)/);assert.match(api,/if\(!sameProof\(before,after\)\)/);
 assert.match(api,/crypto\.subtle\.digest\("SHA-256",raw\)/);assert.match(api,/total>1048576/);
 assert.doesNotMatch(api,/SERVICE_ROLE|createSignedUrl|storage\.from|localStorage|sessionStorage|console\./);
 const config=read("src/features/official-documents/pages/R25PublicationConfiguration.tsx");assert.match(config,/role==="admin"&&current\?\.canConfigure===true/);assert.match(config,/Confirmer la décision/);
 const family=read("src/features/official-documents/pages/R25FamilyBulletins.tsx");assert.match(family,/URL\.revokeObjectURL/);assert.match(family,/controller|c\.abort\(\)/);
 assert.equal(JSON.parse(read("vercel.json")).git.deploymentEnabled["feature/schoolnet-v8-r25-config-20261209"],false);
});

test("R2/R50 family contracts keep exact publication and revision, no historical duplicates",()=>{
 for(const revision of [2,50]){
  const d={...doc,revision},p={...proof,revision};
  assert.deepEqual(parseDocuments([d]),[d]);assert.deepEqual(parseProof(p,d),p);
  assert.equal(sameDocument(d,{...d}),true);assert.equal(sameDocument(d,doc),false);
  assert.equal(sameDocument(d,{...d,publicationId:id(99)}),false);
  assert.equal(sameProof(p,proof),false);
  assert.throws(()=>parseProof(proof,d));assert.throws(()=>parseProof({...p,publicationId:id(99)},d));
  assert.throws(()=>parseDocuments([d,{...doc,publicationId:id(99)}]));
  assert.deepEqual(filterDocuments([d],"révision "+revision),[d]);
  assert.deepEqual(filterDocuments([d],"R"+revision),[d]);
 }
});
