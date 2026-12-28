// Opt-in real-provider rehearsal, never part of ordinary CI. Requires a dedicated Daily QA domain.
// No production DB, no actual student, no account credentials or token logs.
import { readFileSync } from "node:fs";
import { createRequire } from "node:module";
import { randomUUID } from "node:crypto";
import { createServer } from "node:http";
import assert from "node:assert/strict";
import ts from "typescript";

const key=process.env.DAILY_QA_API_KEY,domain=process.env.DAILY_QA_DOMAIN;
if(!key || !domain || !/^[a-z0-9-]+\.daily\.co$/.test(domain) || domain==="schoolnet-live.daily.co"){
  throw new Error("Configure a separate Daily QA domain and its API key in the local secret environment; the production domain is refused.");
}
const { chromium }=await import("playwright");
const require=createRequire(import.meta.url);
const dailyBundle=require.resolve("@daily-co/daily-js");
const source=readFileSync("supabase/functions/schoolnet-live/index.ts","utf8")
 .replace("import { createClient } from 'npm:@supabase/supabase-js@2';","")
 .replace("const DAILY_DOMAIN = 'schoolnet-live.daily.co';",`const DAILY_DOMAIN = ${JSON.stringify(domain)};`);
const compiled=ts.transpileModule(source,{compilerOptions:{target:ts.ScriptTarget.ES2022,module:ts.ModuleKind.CommonJS}}).outputText;
const retire=new Function("Deno","createClient","fetch",compiled+"\nreturn retireOfficialRoom;")({env:{get:()=>undefined},serve:()=>{}},()=>{throw new Error("Unexpected DB call");},fetch);
const sessionId=randomUUID(),teacherId=randomUUID(),studentId=randomUUID();
const roomName=(generation)=>"sn-v2-"+sessionId.replaceAll("-","")+"-"+generation;
const rooms=[];
let browser,server;
const delay=(ms)=>new Promise(r=>setTimeout(r,ms));
async function until(check,label,ms=45000){
  const end=Date.now()+ms;
  do { if(await check())return; await delay(1500); } while(Date.now()<end);
  throw new Error("FAIL: "+label);
}
async function api(path,method="GET",body){
  const r=await fetch("https://api.daily.co/v1"+path,{method,headers:{Authorization:"Bearer "+key,"Content-Type":"application/json"},...(body?{body:JSON.stringify(body)}:{})});
  let data;try{data=await r.json();}catch{data=null;}return {status:r.status,ok:r.ok,data};
}
async function createRoom(generation){
  const name=roomName(generation);rooms.push(name);
  const result=await api("/rooms","POST",{name,privacy:"private",properties:{nbf:Math.floor(Date.now()/1000)-30,exp:Math.floor(Date.now()/1000)+600,eject_at_room_exp:true,enable_knocking:false}});
  assert.equal(result.ok,true,"QA room creation");assert.equal(result.data.name,name);
  assert.equal(new URL(result.data.url).hostname,domain);
  return result.data.url;
}
async function token(generation,userId,owner,seconds=240){
  const r=await api("/meeting-tokens","POST",{properties:{room_name:roomName(generation),user_id:userId,user_name:owner?"QA teacher":"QA learner",is_owner:owner,exp:Math.floor(Date.now()/1000)+seconds,eject_at_token_exp:true,start_audio_off:true,start_video_off:true}});
  assert.equal(r.ok,true,"QA meeting credential creation");assert.equal(typeof r.data.token,"string");return r.data.token;
}
async function newPage(){
  const context=await browser.newContext();const page=await context.newPage();await page.goto("http://127.0.0.1:"+server.address().port);
  await page.addScriptTag({path:dailyBundle});return page;
}
async function join(page,url,credential){
  await page.evaluate(async({url,credential})=>{
    const daily=window.DailyIframe||window.Daily;
    if(!daily?.createCallObject)throw new Error("Daily browser bundle unavailable");
    const call=daily.createCallObject({audioSource:false,videoSource:false});window.qaCall=call;window.qaJoined=false;
    call.on("joined-meeting",()=>{window.qaJoined=true;});
    // Test accounts never use real microphone/camera.
    await Promise.race([call.join({url,token:credential,startAudioOff:true,startVideoOff:true}),new Promise((_,reject)=>setTimeout(()=>reject(new Error("QA join timeout")),35000))]);
  },{url,credential});
}
async function isConnected(page){return page.evaluate(()=>window.qaCall?.meetingState()==="joined-meeting");}
try{
  server=createServer((_,res)=>{res.writeHead(200,{"Content-Type":"text/html"});res.end("<html><body>Isolated Daily qualification</body></html>");});
  await new Promise(resolve=>server.listen(0,"127.0.0.1",resolve));
  browser=await chromium.launch({headless:true,args:["--use-fake-ui-for-media-stream","--use-fake-device-for-media-stream"]});
  const url=await createRoom(1);const [a,b]=await Promise.all([token(1,teacherId,true),token(1,studentId,false)]);
  const [teacher,learner]=await Promise.all([newPage(),newPage()]);
  await Promise.all([join(teacher,url,a),join(learner,url,b)]);
  await until(async()=>await isConnected(teacher)&&await isConnected(learner),"both QA participants connected");
  await until(async()=>{const r=await api("/rooms/"+roomName(1)+"/presence");return r.ok&&r.data.total_count===2;},"real provider presence two");
  console.log("PASS: two test participants present");
  await until(()=>retire(key,{sessionId,generation:1,claimId:randomUUID(),userIds:[teacherId,studentId]}),"actual worker ejection and deletion");
  await until(async()=>!await isConnected(teacher)&&!await isConnected(learner),"both participant calls disconnected");
  assert.equal((await api("/rooms/"+roomName(1))).status,404);
  console.log("PASS: provider ejects both and retired room absent");
  const denied=await newPage();try{await join(denied,url,b);}catch{/* denial expected */}
  assert.equal(await denied.evaluate(()=>window.qaJoined===true),false,"unexpired retired credential must not join");
  console.log("PASS: old credential cannot rejoin");
  const second=await createRoom(2),fresh=await token(2,teacherId,true,60);
  const rejoin=await newPage();await join(rejoin,second,fresh);await until(()=>isConnected(rejoin),"new generation accepts fresh credential");
  console.log("PASS: valid participant resumes in new room");
  await until(async()=>!await isConnected(rejoin),"provider hard lease ejects without client-side polling",90000);
  assert.equal((await api("/rooms/"+roomName(2))).status,200,"room still exists when lease ejects");
  console.log("PASS: provider hard expiry ejects participant");
  console.log("S4E2_REAL_PROVIDER_PASS");
} finally {
  await browser?.close().catch(()=>{});
  if(server)await new Promise(r=>server.close(r));
  for(const room of rooms){const result=await api("/rooms/"+room,"DELETE");if(!result.ok&&result.status!==404)throw new Error("QA cleanup failed; remove only the generated QA room.");}
}
