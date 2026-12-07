// Strictly disposable GitHub Actions PostgreSQL service.
import assert from "node:assert/strict";
import {spawnSync} from "node:child_process";
import {readFileSync} from "node:fs";
assert.equal(process.env.CI,"true");
const id=process.env.SCHOOLNET_LOCK_QA_CONTAINER;
assert.match(id??"",/^[a-f0-9]{64}$/);
const inspect=spawnSync("docker",["inspect","--format","{{.Config.Image}}",id],{encoding:"utf8",timeout:10000});
assert.equal(inspect.status,0);assert.equal(inspect.stdout.trim(),"postgres:17.6");
const exec=(database,sql)=>{
 const r=spawnSync("docker",["exec","-i",id,"psql","-X","-qAt","-U","postgres","-d",database,"-v","ON_ERROR_STOP=1"],{input:sql,encoding:"utf8",timeout:30000});
 assert.equal(r.status,0,r.stderr);return r.stdout;
};
exec("postgres","CREATE DATABASE schoolnet_b26_qa;");
const files=["tests/s4g6b26/auto-reference-fixtures.sql","supabase/proposals/s4g6b26a_auto_references_CANDIDATE_ONLY.sql","tests/s4g6b26/auto-reference-qa.sql"];
const output=exec("schoolnet_b26_qa",files.map(path=>readFileSync(path,"utf8")).join("\n"));
assert.match(output,/B2.6-A SYNTHETIC AUTO REFERENCE WRAPPER QA PASS/);
console.log("B2.6-A disposable PostgreSQL wrapper checks passed");
