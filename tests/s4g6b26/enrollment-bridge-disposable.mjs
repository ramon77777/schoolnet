// Exact bridge and enrollment trigger definitions, synthetic data and prior guards.
import assert from "node:assert/strict";
import {spawnSync} from "node:child_process";
import {readFileSync} from "node:fs";
assert.equal(process.env.CI,"true");
const id=process.env.SCHOOLNET_LOCK_QA_CONTAINER;
assert.match(id??"",/^[a-f0-9]{64}$/);
const inspect=spawnSync("docker",["inspect","--format","{{.Config.Image}}",id],{encoding:"utf8",timeout:10000});
assert.equal(inspect.status,0);assert.equal(inspect.stdout.trim(),"postgres:17.6");
function exec(db,sql){const r=spawnSync("docker",["exec","-i",id,"psql","-X","-qAt","-U","postgres","-d",db,"-v","ON_ERROR_STOP=1"],{input:sql,encoding:"utf8",timeout:30000});assert.equal(r.status,0,r.stderr);return r.stdout;}
exec("postgres","CREATE DATABASE schoolnet_b26b_qa;");
const files=["tests/s4g6b26/enrollment-bridge-fixtures.sql","supabase/proposals/s4g6b26b_enrollment_bridge_CANDIDATE_ONLY.sql","tests/s4g6b26/enrollment-bridge-qa.sql"];
assert.match(exec("schoolnet_b26b_qa",files.map(p=>readFileSync(p,"utf8")).join("\n")),/B2.6-B CANONICAL ENROLLMENT BRIDGE QA PASS/);
console.log("B2.6-B enrollment guards and real numbering trigger passed");
