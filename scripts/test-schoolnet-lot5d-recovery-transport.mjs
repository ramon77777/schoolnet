import {test} from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {allowLocalRecovery,receiptMatches,createRecoverySubmit} from "../src/features/enrollments/lib/schoolYearRecoveryTransport.ts";
import {validRequest,startRecoveryGateway} from "../release-candidates/lot5d-year-recovery/gateway/server.mjs";
const url="http://127.0.0.1:54321",origin="http://127.0.0.1:5173",flag="isolated-ci";
const id="11111111-1111-4111-8111-111111111111",other="22222222-2222-4222-8222-222222222222";
const p={operation:id,source:id,student:id,sourceYear:id,sourceClass:id,targetYear:other,decision:"re_enroll",targetClass:other,effectiveOn:"2026-12-17"};
const receipt={operation:id,source:id,target_year:other,decision:"re_enroll",target_enrollment:other,closed:1,new_registrations:1};
for(const [name,args,want] of [
 ["Recette dédiée",[true,origin,url,flag],true],["Build production",[false,origin,url,flag],false],
 ["Vercel",[true,"https://schoolnet-snowy.vercel.app",url,flag],false],
 ["Supabase hébergé",[true,origin,"https://anttmbhaphkhmkoqsofd.supabase.co",flag],false],
 ["Flag absent",[true,origin,url,undefined],false],["Port différent",[true,"http://127.0.0.1:3000",url,flag],false],
])test(name,()=>assert.equal(allowLocalRecovery(...args),want));
test("Contrat exact de demande",()=>{
 assert.equal(validRequest(p),true);
 for(const input of [{...p,actor:id},{...p,role:"admin"},{...p,student:"' OR 1=1"},{...p,decision:"pending"},
  {...p,effectiveOn:"2026-02-30"},{...p,targetClass:null},{...p,decision:"leave"},null,[]])
  assert.equal(validRequest(input),false);
 assert.equal(validRequest({...p,decision:"leave",targetClass:null,effectiveOn:null}),true);
});
test("Reçu vérifié pour la demande exacte",()=>{
 assert.equal(receiptMatches(receipt,p),true);
 for(const r of [null,{}, {...receipt,operation:other},{...receipt,source:other},{...receipt,target_year:id},
  {...receipt,closed:0},{...receipt,new_registrations:0},{...receipt,target_enrollment:null}])
  assert.equal(receiptMatches(r,p),false);
});
test("Transport n'envoie ni identité déclarative, ni clés de service, ni cookie",async()=>{
 const submit=createRecoverySubmit(async()=>"test-token",()=>true,async(path,init)=>{
  assert.equal(path,"/api/lot5d/recovery");assert.equal(init.credentials,"omit");
  assert.deepEqual(JSON.parse(init.body),p);assert.equal(init.headers.authorization,"Bearer test-token");
  return Response.json(receipt);
 });
 assert.deepEqual(await submit(p),receipt);
});
test("Refus local avant lecture session ou réseau",async()=>{
 const submit=createRecoverySubmit(async()=>assert.fail("auth"),()=>false,async()=>assert.fail("network"));
 await assert.rejects(submit(p),/désactivée/);
});
test("Session absente sans appel réseau",async()=>{
 await assert.rejects(createRecoverySubmit(async()=>undefined,()=>true,async()=>assert.fail("network"))(p),/Session absente/);
});
for(const status of [401,403,409,422,503])test("Échec HTTP "+status+" jamais présenté comme un succès",async()=>{
 const submit=createRecoverySubmit(async()=>"token",()=>true,async()=>Response.json({error:"test"},{status}));
 await assert.rejects(submit(p));
});
test("Réponse positive malformée non confirmée",async()=>{
 await assert.rejects(createRecoverySubmit(async()=>"token",()=>true,async()=>Response.json({}))(p),/Reçu non confirmé/);
});
test("Perte de connexion signalée sans confirmation fictive",async()=>{
 await assert.rejects(createRecoverySubmit(async()=>"token",()=>true,async()=>{throw Error("network")})(p),/Résultat non confirmé/);
});
test("Le serveur refuse tout démarrage hors CI et base dédiée",async()=>{
 const saved=process.env.SCHOOLNET_RECOVERY_GATEWAY;delete process.env.SCHOOLNET_RECOVERY_GATEWAY;
 try{await assert.rejects(startRecoveryGateway(),/refused/);}finally{if(saved!==undefined)process.env.SCHOOLNET_RECOVERY_GATEWAY=saved;}
});
test("Montage sur la page admin et confirmation explicite d'un seul dossier",()=>{
 const read=path=>readFileSync(new URL("../src/features/"+path,import.meta.url),"utf8");
 const page=read("admin/pages/AdminYearRollover.tsx"),panel=read("enrollments/components/YearRecoveryPanel.tsx"),
  confirm=read("enrollments/components/YearRecoveryConfirmation.tsx"),local=read("enrollments/lib/schoolYearRecoveryLocal.ts");
 assert.match(page,/user\.role !== "admin" \|\| user\.isDemo/);assert.match(page,/submit=\{localRecoverySubmit\(\)\}/);
 assert.match(panel,/review\.sources\.length === 1/);assert.match(panel,/disabled=\{locked\}/);
 assert.match(confirm,/attempt \?\?/);assert.match(confirm,/inFlight\.current/);assert.match(confirm,/!confirmed \|\| !acceptable/);
 assert.match(local,/import\.meta\.env\.DEV/);assert.match(local,/supabase\.auth\.getSession/);
});
