// Each GitHub Actions job uses a local-only project and ephemeral free TCP ports.
import {createServer} from "node:net";
import {randomBytes} from "node:crypto";
import {pathToFileURL} from "node:url";
import assert from "node:assert/strict";

export async function createStackAllocation(){
 const servers=[];
 try{
  for(let i=0;i<4;i++){
   const server=createServer();
   servers.push(server);
   await new Promise((resolve,reject)=>{
    server.once("error",reject);
    server.listen({port:0,host:"0.0.0.0",exclusive:true},resolve);
   });
  }
  const ports=servers.map(s=>s.address().port);
  assert.equal(new Set(ports).size,4);
  return {project:"schoolnet_r25_family_runtime_ci_"+randomBytes(6).toString("hex"),ports};
 }finally{
  await Promise.all(servers.filter(s=>s.listening).map(s=>new Promise(resolve=>s.close(resolve))));
 }
}

if(process.argv[1] && import.meta.url===pathToFileURL(process.argv[1]).href){
 assert.equal(process.env.CI,"true");
 assert.equal(process.env.GITHUB_ACTIONS,"true");
 const {project,ports}=await createStackAllocation();
 console.log("SCHOOLNET_R25_CI_PROJECT="+project);
 console.log("SCHOOLNET_R25_CI_PORTS="+ports.join(","));
}
