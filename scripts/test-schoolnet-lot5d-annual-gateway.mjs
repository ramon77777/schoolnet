import {test} from "node:test";
import assert from "node:assert/strict";
import {createServer} from "node:http";
import {readFileSync} from "node:fs";
import {validAnnualRequest,annualHandler,guardAnnualEnvironment} from "../release-candidates/lot5d-annual-decisions/gateway.mjs";
const id="11111111-1111-4111-8111-111111111111", target="20262026-2026-4026-8026-202620262026";
const session="22222222-2222-4222-8222-222222222222",expiry=Math.floor(Date.now()/1000)+60;
const body=(action="propose",args={})=>({name:"annual_rollover_action_v9",args:{p_enrollment:id,p_target:target,p_action:action,p_version:0,p_decision:"leave",p_class:null,p_note:null,...args}});
test("strict request schema and no actor from browser",()=>{
 assert.equal(validAnnualRequest(body()),true);
 for(const b of [body("finalize"),body("propose",{actor:id}),body("propose",{p_version:-1}),body("approve"),body("verify",{p_decision:null,p_note:"x"}),{name:"annual_bootstrap_v9",args:{role:"admin"}},{name:"annual_rollover_list_v9",args:{p_target:target,p_after:null,p_limit:101}}])assert.equal(validAnnualRequest(b),false);
 assert.equal(validAnnualRequest(body("verify",{p_decision:null,p_note:"Vérification fictive"})),true);
 assert.equal(validAnnualRequest({name:"annual_bootstrap_v9",args:{}}),true);
});
test("guard forbids hosted settings and arbitrary database",()=>{
 const fixture={CI:"true",SCHOOLNET_ANNUAL_RECIPE:"disposable-ci",PGHOST:"127.0.0.1",PGPORT:"5432",PGDATABASE:"schoolnet_lot5d_ci"};
 assert.doesNotThrow(()=>guardAnnualEnvironment(fixture));
 for(const bad of [{PGHOST:"db.example.test"},{PGDATABASE:"postgres"},{SUPABASE_DB_URL:"postgres"},{VITE_SUPABASE_URL:"https://example.test"},{CI:"false"}])assert.throws(()=>guardAnnualEnvironment({...fixture,...bad}));
});
test("HTTP parameterized dispatch, errors fail closed",async t=>{
 let calls=[],failure=null;
 const server=createServer(annualHandler({identity:async token=>token==="a.b.c"?{actor:id,session,expiry}:{status:401},query:async(q,args)=>{calls.push([q,args]);if(failure)throw Object.assign(Error(),{code:failure});return {rows:[{result:{can_write_enrollments:false}}]};}}));
 await new Promise(r=>server.listen(0,"127.0.0.1",r));t.after(()=>new Promise(r=>server.close(r)));
 const endpoint="http://127.0.0.1:"+server.address().port+"/api/lot5d/annual";
 const req=async(b,headers={},method="POST")=>fetch(endpoint,{method,headers:{origin:"http://127.0.0.1:5173","content-type":"application/json",authorization:"Bearer a.b.c",...headers},...(method==="POST"?{body:JSON.stringify(b)}:{})});
 let res=await req(body());assert.equal(res.status,200);assert.equal(res.headers.get("cache-control"),"no-store");assert.deepEqual(calls[0][1],[id,session,expiry,body().name,JSON.stringify(body().args)]);
 for(const [b,h,m,status] of [[body(),{origin:"https://example.test"},"POST",403],[body(),{authorization:"Bearer bad.bad.bad"},"POST",401],[body("finalize"),{},"POST",422],[body(),{},"GET",405],[body(),{"content-type":"text/plain"},"POST",415],[{...body(),extra:"x".repeat(5000)},{},"POST",413]])assert.equal((await req(b,h,m)).status,status);
 assert.equal(calls.length,1);
 for(const [code,status] of [["P0401",401],["42501",403],["40001",409],["22023",422],["XX000",503]]){failure=code;assert.equal((await req(body())).status,status);}
});
test("isolated bridge does not expose direct SQL or production routes",()=>{
 const sql=readFileSync(new URL("../scripts/lot5d/annual_session_gateway_v9.sql",import.meta.url),"utf8");
 const config=readFileSync(new URL("../release-candidates/lot5d-annual-decisions/vite.config.ts",import.meta.url),"utf8");
 assert.match(sql,/auth\.sessions[\s\S]*FOR SHARE/);
 assert.match(sql,/REVOKE ALL ON FUNCTION/);assert.match(sql,/REVOKE USAGE ON SCHEMA public FROM PUBLIC/);
 assert.doesNotMatch(sql,/CREATE FUNCTION public\.|(?:INSERT INTO|UPDATE|DELETE FROM) public\.(student_enrollments|school_years|class_students)/i);
 assert.match(config,/127\.0\.0\.1/);assert.match(config,/SCHOOLNET_ANNUAL_RECIPE/);
});
