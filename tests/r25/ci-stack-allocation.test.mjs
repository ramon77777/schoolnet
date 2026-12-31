import assert from "node:assert/strict";
import test from "node:test";
import {spawnSync} from "node:child_process";
import {createStackAllocation} from "./ci-stack-allocation.mjs";

const env={...process.env,CI:"true",GITHUB_ACTIONS:"true"};
delete env.SCHOOLNET_R25_CI_PROJECT;
delete env.SCHOOLNET_R25_CI_PORTS;
const readKit=overrides=>spawnSync(process.execPath,["--input-type=module","-e",'import {PROJECT,API} from "./tests/r25/real-family-runtime-kit.mjs"; console.log(JSON.stringify({PROJECT,API}));'],{
 encoding:"utf8",env:{...env,...overrides}
});
test("four distinct ephemeral ports and unique project names",async()=>{
 const [a,b]=await Promise.all([createStackAllocation(),createStackAllocation()]);
 for(const c of [a,b]){
  assert.match(c.project,/^schoolnet_r25_family_runtime_ci_[a-f0-9]{12}$/);
  assert.equal(c.ports.length,4);
  assert.equal(new Set(c.ports).size,4);
  assert.ok(c.ports.every(p=>p>=1024&&p<=65535));
 }
 assert.notEqual(a.project,b.project);
 const actual=readKit({SCHOOLNET_R25_CI_PROJECT:a.project,SCHOOLNET_R25_CI_PORTS:a.ports.join(",")});
 assert.equal(actual.status,0,actual.stderr);
 assert.deepEqual(JSON.parse(actual.stdout),{PROJECT:a.project,API:"http://127.0.0.1:"+a.ports[0]});
});
test("legacy fixed G4 project is unchanged; reject invalid or non-CI override",()=>{
 const fixed=readKit({});
 assert.equal(fixed.status,0,fixed.stderr);
 assert.deepEqual(JSON.parse(fixed.stdout),{PROJECT:"schoolnet_r25_family_runtime_ci",API:"http://127.0.0.1:56621"});
 const valid={SCHOOLNET_R25_CI_PROJECT:"schoolnet_r25_family_runtime_ci_aabbccddeeff",SCHOOLNET_R25_CI_PORTS:"56621,56622,56623,56624"};
 for(const changes of [{CI:"false"},{GITHUB_ACTIONS:"false"},{SCHOOLNET_R25_CI_PROJECT:"production"},{SCHOOLNET_R25_CI_PORTS:"56621,56621,56623,56624"},{SCHOOLNET_R25_CI_PORTS:"1,2,3,4"},{SCHOOLNET_R25_CI_PORTS:"65536,56622,56623,56624"}]){
  assert.notEqual(readKit({...valid,...changes}).status,0);
 }
});
