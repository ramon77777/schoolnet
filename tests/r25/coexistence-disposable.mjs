// CI-only coexistence test. Reuse the exact qualified R2 regression driver
// with one explicit installation hook in a temporary file, never edit R2 tests.
import assert from "node:assert/strict";
import {spawnSync} from "node:child_process";
import {readFileSync,writeFileSync,unlinkSync} from "node:fs";
import {createHash} from "node:crypto";
import {buildPackage} from "../../scripts/schoolnet-v8-s4g6c-release-package.mjs";
assert.equal(process.env.CI,"true");
const id=process.env.SCHOOLNET_R25_COMPAT_CONTAINER;
assert.match(id??"",/^[a-f0-9]{64}$/);
const inspect=spawnSync("docker",["inspect","--format","{{.Config.Image}}|{{.HostConfig.NetworkMode}}",id],{encoding:"utf8",timeout:10000});
assert.equal(inspect.status,0);assert.equal(inspect.stdout.trim(),"postgres:17.6|none");
const path="tests/s4g6c3/release-package-disposable.mjs";
const original=readFileSync(path,"utf8").replace(/\r\n/g,"\n");
const raw=Buffer.from(original,"utf8");
assert.equal(createHash("sha1").update("blob "+raw.length+"\0").update(raw).digest("hex"),"7793ff731f4839e9cc294cd711ec578f97fd893d","R2 QA driver changed; review required");
const db="schoolnet_c_release_package_qa";
const exec=(sql,denial,database=db)=>{
 const p=spawnSync("docker",["exec","-i",id,"psql","-X","-qAt","-U","postgres","-d",database,"-v","ON_ERROR_STOP=1","-v","VERBOSITY=verbose"],{input:sql,encoding:"utf8",timeout:60000,maxBuffer:8_000_000});
 if(denial){assert.notEqual(p.status,0);assert.match(p.stderr,denial);return;}
 assert.equal(p.status,0,p.stderr);return p.stdout.trim();
};
const pack=buildPackage();
const paths=["r25b_publication_configuration","r25c1_publication_binding","r25c2a_pending_publication","r25c2b1_final_publication"].map(n=>"supabase/proposals/"+n+"_CANDIDATE_ONLY.sql");
const tableNames=["config_versions","bindings","windows","pending_events","receipts","final_events"].map(n=>"schoolnet_private.school_bulletin_publication_"+n);
const oldTables=["schoolnet_private.school_bulletin_v2_cases","schoolnet_private.school_bulletin_v2_snapshots","schoolnet_private.school_bulletin_v2_pdf_artifacts","schoolnet_private.school_bulletin_v2_pilot_visas",...pack.tables];
// Explicitly hash original constraint definitions and ACLs of original objects.
// Trigger additions are expected and separately counted.
const catalog=()=>exec("SELECT c.relname,con.conname,pg_get_constraintdef(con.oid) FROM pg_constraint con JOIN pg_class c ON c.oid=con.conrelid JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='schoolnet_private' AND c.relname LIKE 'school_bulletin_v2_%' ORDER BY 1,2; SELECT n.nspname,p.proname,pg_get_function_identity_arguments(p.oid),md5(pg_get_functiondef(p.oid)),coalesce(p.proacl::text,'') FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname IN ('public','schoolnet_private','schoolnet_pdf_worker_private') AND p.proname !~ '^r25_' AND p.proname NOT IN ('schoolnet_bulletin_publication_configuration','schoolnet_bulletin_publication_configure','schoolnet_bulletin_publication_config_history') ORDER BY 1,2,3;");
const digest=()=>exec(oldTables.map(t=>"SELECT '"+t+"',count(*),md5(coalesce(string_agg(to_jsonb(x)::text,'|' ORDER BY to_jsonb(x)::text),'')) FROM "+t+" x;").join("\n"));
const validate=()=>{
 assert.equal(exec("SELECT count(*) FROM pg_class c WHERE c.oid IN ("+tableNames.map(t=>"'"+t+"'::regclass").join(",")+") AND c.relrowsecurity;"),"6");
 assert.equal(exec("SELECT count(*) FROM unnest(ARRAY['anon','authenticated','service_role']) r CROSS JOIN unnest(ARRAY["+tableNames.map(t=>"'"+t+"'").join(",")+"]) t WHERE has_table_privilege(r,t,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') OR has_any_column_privilege(r,t,'SELECT,INSERT,UPDATE,REFERENCES');"),"0");
 assert.equal(exec("SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace CROSS JOIN unnest(ARRAY['anon','authenticated','service_role']) r WHERE ((n.nspname='schoolnet_private' AND p.proname LIKE 'r25_%') OR (n.nspname='public' AND p.proname IN ('schoolnet_bulletin_publication_configuration','schoolnet_bulletin_publication_configure','schoolnet_bulletin_publication_config_history'))) AND has_function_privilege(r,p.oid,'EXECUTE');"),"0");
 assert.equal(exec("SELECT count(*) FROM pg_trigger WHERE tgname='r25_legacy_insert_fence' AND NOT tgisinternal;"),"7");
 assert.equal(exec(tableNames.map(t=>"SELECT count(*) FROM "+t+";").join("\n")),"0\n0\n0\n0\n0\n0");
};
function driver(file){
 const p=spawnSync(process.execPath,[file],{encoding:"utf8",timeout:240000,maxBuffer:8_000_000,env:{...process.env,SCHOOLNET_LOCK_QA_CONTAINER:id}});
 process.stdout.write(p.stdout??"");if(p.status!==0)process.stderr.write(p.stderr??"");
 assert.equal(p.status,0,p.stderr);
}
function install(){
 const before=digest(),schema=catalog();
 for(const file of paths)exec(readFileSync(file,"utf8"));
 assert.equal(digest(),before);assert.equal(catalog(),schema);validate();
}
function assertLegacyDenied(){
 const caseId=exec("SELECT id FROM schoolnet_private.school_bulletin_v2_cases LIMIT 1;");
 assert.match(caseId,/^[a-f0-9-]{36}$/);
 exec("SELECT schoolnet_private.r25_binding_no_legacy('"+caseId+"');",/R25_BINDING_LEGACY_CASE/);
 // The original physical fence is still effective, even against owner SQL.
 exec("UPDATE schoolnet_private.school_bulletin_v2_cases SET school_id=gen_random_uuid() WHERE id='"+caseId+"';",/23514:.*s4g6a_case_pilot/);
}
driver(path);
assert.ok(Number(exec("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_publication_events;"))>0);
install();exec(pack.verifyDormant);assertLegacyDenied();
console.log("PASS coexistence after existing R2 history: 6 dormant tables, original data/functions/constraints intact");
exec("ALTER DATABASE "+db+" RENAME TO schoolnet_c_release_package_qa_history;",undefined,"postgres");
// Run the same legacy tests again with R2.5 installed before the R2 lifecycle.
// Only a single exact hook is added. No legacy assertion or guard is replaced.
const anchor="exec(db,pack.activate);exec(db,pack.verifyActive);";
assert.equal(original.split(anchor).length,2);
const injected=anchor+"\n"+paths.map(p=>"exec(db,read("+JSON.stringify(p)+"));").join("\n")+"\nexec(db,pack.verifyActive);\n";
const temporary="tests/s4g6c3/.r25-coexistence-generated.mjs";
try{
 writeFileSync(temporary,original.replace(anchor,()=>injected),{flag:"wx"});
 driver(temporary);
}finally{unlinkSync(temporary);}
validate();exec(pack.verifyDormant);assertLegacyDenied();
assert.ok(Number(exec("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_publication_events;"))>0);
console.log("PASS coexistence before R2 lifecycle: original authorization, final check, PDF receipt, family reader, withdrawal and suspension regression ran with R2.5 present");
