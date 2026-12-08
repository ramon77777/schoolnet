// All candidate SQL is applied to ONE new disposable database, never the hosted project.
import assert from "node:assert/strict";
import {spawnSync} from "node:child_process";
import {readFileSync} from "node:fs";
assert.equal(process.env.CI,"true");
const id=process.env.SCHOOLNET_LOCK_QA_CONTAINER;
assert.match(id??"",/^[a-f0-9]{64}$/);
const inspect=spawnSync("docker",["inspect","--format","{{.Config.Image}}",id],{encoding:"utf8",timeout:10000});
assert.equal(inspect.status,0);assert.equal(inspect.stdout.trim(),"postgres:17.6");
function exec(db,sql){const r=spawnSync("docker",["exec","-i",id,"psql","-X","-qAt","-U","postgres","-d",db,"-v","ON_ERROR_STOP=1"],{input:sql,encoding:"utf8",timeout:60000});assert.equal(r.status,0,r.stderr);return r.stdout;}
exec("postgres","CREATE DATABASE schoolnet_b26_integrated_qa;");
const files=["tests/s4g6b26/enrollment-bridge-fixtures.sql","tests/s4g6b26/integrated-fixtures.sql","supabase/proposals/s4g6b26a_auto_references_CANDIDATE_ONLY.sql","supabase/proposals/s4g6b26b_enrollment_bridge_CANDIDATE_ONLY.sql","supabase/proposals/s4g6b26d_suggestion_rules_CANDIDATE_ONLY.sql","tests/s4g6b26/integrated-qa.sql"];
assert.match(exec("schoolnet_b26_integrated_qa",files.map(p=>readFileSync(p,"utf8")).join("\n")),/B2.6 INTEGRATED THREE-STUDENT SQL QA PASS/);
console.log("B2.6-A/B/D combined SQL: three fictional pupils, actual candidates and enrollment triggers, simulated prior guards");
