import { readFileSync } from "node:fs";
import assert from "node:assert/strict";
import ts from "typescript";

const source = readFileSync("supabase/functions/schoolnet-live/index.ts", "utf8");
const code = ts.transpileModule(source.replace("import { createClient } from 'npm:@supabase/supabase-js@2';", ""), {
  compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS }, reportDiagnostics: true,
});
assert.equal(code.diagnostics.filter((d) => d.category === ts.DiagnosticCategory.Error).length, 0);
const id = "12345678-1234-4234-8234-123456789012";
const userId = "22345678-1234-4234-8234-123456789012";
const schoolRoom = "sn-v2-" + id.replaceAll("-", "") + "-1";
const providerId = "32345678-1234-4234-8234-123456789012";
const leaseExpiry = new Date(Math.floor(Date.now()/1000)*1000+300000).toISOString();
const legacyRoom = "sn-" + id.replaceAll("-", "");
const start = new Date(Date.now() - 60000).toISOString();
const end = new Date(Date.now() + 3600000).toISOString();
const nbf = Math.floor((Date.parse(start) - 15 * 60000) / 1000);
const exp = Math.floor(Date.parse(end) / 1000);
const origin = "https://schoolnet-snowy.vercel.app";
const env = { SUPABASE_URL: "https://mock.local", SUPABASE_PUBLISHABLE_KEY: "public", SUPABASE_SECRET_KEY: "secret", DAILY_API_KEY: "fake-provider-key", SCHOOLNET_ALLOWED_ORIGINS: origin };

async function scenario(options = {}) {
  let handler, rpcCalls = [], requests = [], v1Tables = [], started = options.started ?? false;
  const teacher = options.teacher ?? true;
  const room = (name) => ({ name, url: "https://schoolnet-live.daily.co/" + name, privacy: "private", config: { nbf, exp, eject_at_room_exp: true, enable_knocking: false } });
  const admin = {
    from(table) {
      v1Tables.push(table);
      const rows = {
        profiles: { id: userId, role: "teacher", full_name: "Test" },
        classes: { learning_context: options.free ? "free_group" : "legacy_unclassified" },
        live_sessions: { id, course_id: id, class_id: id, teacher_id: userId, status: "live", starts_at: start, ends_at: end },
        class_teachers: { class_id: id }, course_teachers: { course_id: id },
        courses: { id, class_id: id, created_by: userId, status: "active" },
        live_session_rooms: { daily_room_name: legacyRoom, daily_room_url: room(legacyRoom).url, expires_at: new Date(Date.parse(end)+600000).toISOString() },
      };
      return { select() { return this; }, eq() { return this; }, async maybeSingle() { return { data: rows[table] ?? null, error: null }; } };
    },
  };
  function createClient(_url, key, config) {
    if (key === "secret") return admin;
    return {
      auth: { async getUser(jwt) { assert.equal(jwt, "caller-token"); return { data: { user: { id: userId } }, error: null }; } },
      async rpc(name, args) {
        assert.equal(config.global.headers.Authorization, "Bearer caller-token");
        if (name === "can_access_course") {
          assert.equal(options.free, true);
          assert.equal(args.course_uuid, id);
          rpcCalls.push(args);
          return { data: !options.freeDenied, error: options.freeError ? {message:"unavailable"} : null };
        }
        assert.equal(name, "schoolnet_school_live_admit");
        rpcCalls.push(args);
        assert.equal(args.p_id, id);
        if (options.deny || (options.denySecond && rpcCalls.length > 1)) return { error: { code: "42501", message: "E2_LIVE_UNAVAILABLE" }, data: null };
        if (!teacher && !started) return { error: { code: "22023", message: "E2_LIVE_WAIT_TEACHER" }, data: null };
        if (args.p_generation !== null && teacher) { assert.equal(args.p_expires_at, leaseExpiry); started = true; }
        return { error: null, data: { id, startsAt: start, endsAt: end, isTeacher: teacher, name: "Test", status: started ? "live" : "scheduled", providerUserId:providerId,generation:1,expiresAt:leaseExpiry,reservedAt:new Date().toISOString() } };
      },
    };
  }
  let created = false;
  async function fetchMock(url, init) {
    const path = new URL(url).pathname, body = init.body ? JSON.parse(init.body) : null;
    requests.push({ path, method: init.method, body });
    const json = (value, status = 200) => new Response(JSON.stringify(value), { status });
    if (path === "/v1/rooms/" + schoolRoom) {
      if (options.noRoom && !created) return json({}, 404);
      const value = room(schoolRoom);
      if (options.insecure) value.config.enable_knocking = true;
      if (options.wrongDomain) value.url = "https://other.example/" + schoolRoom;
      return json(value);
    }
    if (path === "/v1/rooms" && init.method === "POST") {
      assert.equal(body.name, schoolRoom);
      assert.equal(body.privacy, "private");
      assert.equal(body.properties.enable_knocking, false);
      assert.equal(body.properties.eject_at_room_exp, true);
      created = true;
      return json(room(schoolRoom));
    }
    if (path === "/v1/meeting-tokens") return options.tokenFailure ? json({}, 502) : json({ token: "mock-meeting-token" });
    throw new Error("Unexpected provider request: " + path);
  }
  new Function("Deno", "createClient", "fetch", code.outputText)({ env: { get: (key) => env[key] }, serve: (fn) => { handler = fn; } }, createClient, fetchMock);
  const body = { session_id: id, ...(options.legacy ? {} : { context: options.context ?? "school" }) };
  const response = await handler(new Request("https://mock.local/live", { method: "POST", headers: { Authorization: "Bearer caller-token", Origin: options.origin ?? origin }, body: JSON.stringify(body) }));
  return { status: response.status, data: await response.json(), rpcCalls, requests, v1Tables, started };
}
const success = await scenario({ noRoom: true });
assert.equal(success.status, 200);
assert.equal(success.data.context, "school");
assert.equal(success.data.room_url, "https://schoolnet-live.daily.co/" + schoolRoom);
assert.equal(success.data.is_teacher, true);
assert.equal(success.rpcCalls.length, 2);
assert.equal(success.rpcCalls[1].p_generation, 1);
assert.equal(success.v1Tables.length, 0);
const token = success.requests.find((r) => r.path.endsWith("meeting-tokens")).body.properties;
assert.equal(token.is_owner, true);
assert.equal(token.user_id, providerId);
assert.ok(token.exp - Math.floor(Date.now()/1000) <= 600);
assert.equal(token.room_name, schoolRoom);
assert.equal(token.eject_at_token_exp, true);
console.log("PASS: teacher private room, hard-expiry scoped token, final user-JWT start");
const student = await scenario({ teacher: false, started: true });
assert.equal(student.status, 200);
assert.equal(student.data.is_teacher, false);
assert.equal(student.requests.find((r) => r.path.endsWith("meeting-tokens")).body.properties.is_owner, false);
assert.equal(student.rpcCalls[1].p_generation, 1);
assert.equal(student.requests.some((r) => r.path === "/v1/rooms"), false);
console.log("PASS: student joins without owner rights or room creation");
for (const options of [{deny:true}, {teacher:false,started:false}, {teacher:false,started:true,noRoom:true}, {denySecond:true}, {insecure:true}, {wrongDomain:true}, {tokenFailure:true}, {context:"legacy"}, {origin:"https://unknown.example"}]) {
  const result = await scenario(options);
  assert.notEqual(result.status, 200, JSON.stringify(options));
  assert.equal(result.data.meeting_token, undefined);
  if (options.deny || options.context || options.origin || options.teacher === false && !options.started) assert.equal(result.requests.length, 0);
  if (options.tokenFailure) assert.equal(result.started, false);
  console.log("PASS: rejected", JSON.stringify(options));
}
const legacy = await scenario({ legacy: true });
assert.equal(legacy.status, 200);
assert.equal(legacy.data.context, undefined);
assert.equal(legacy.data.room_url, "https://schoolnet-live.daily.co/" + legacyRoom);
assert.equal(legacy.rpcCalls.length, 0);
assert.equal(legacy.requests.at(-1).body.properties.eject_at_token_exp, true);
console.log("PASS: historical request unchanged");
const free = await scenario({ legacy: true, free: true });
assert.equal(free.status, 200);
assert.equal(free.rpcCalls.length, 1);
console.log("PASS: free course authorization checked with caller JWT");
for (const options of [{freeDenied:true},{freeError:true}]) {
  const denied = await scenario({legacy:true,free:true,...options});
  assert.equal(denied.status, options.freeError ? 503 : 403);
  assert.equal(denied.requests.length,0);
  assert.equal(denied.data.meeting_token,undefined);
  console.log("PASS: free course rejection before provider access",JSON.stringify(options));
}

// Exercise actual browser API client code with a mocked Supabase transport.
const browserSource = readFileSync("src/features/live/lib/liveApi.ts","utf8");
const browserCode = ts.transpileModule(browserSource, {compilerOptions:{target:ts.ScriptTarget.ES2022,module:ts.ModuleKind.CommonJS}}).outputText;
const calls = []; let resultRoom = legacyRoom; let resultContext;
const supabase = { auth:{getSession:async()=>({data:{session:{access_token:"caller-token"}},error:null})}, functions:{invoke:async(name,options)=>{
  calls.push({name,...options}); return {data:{session_id:id,room_url:"https://schoolnet-live.daily.co/"+resultRoom,meeting_token:"mock",is_teacher:false,context:resultContext,room_generation:resultContext==="school"?1:undefined},error:null};
}} };
const exports = {};
new Function("require","exports",browserCode)((name)=>{assert.equal(name,"@/lib/supabaseClient");return {supabase};},exports);
await exports.getLiveAccess(id);
assert.deepEqual(calls[0].body,{session_id:id});
resultRoom=schoolRoom;resultContext="school";
await exports.getLiveAccess(id,"school");
assert.deepEqual(calls[1].body,{session_id:id,context:"school"});
resultRoom=legacyRoom;
await assert.rejects(exports.getLiveAccess(id,"school"));
console.log("PASS: browser uses explicit V2 context and refuses historical room substitution");


const workerKey="qa-worker-secret-only-for-disconnected-tests-12345";
const claimId="42345678-1234-4234-8234-123456789012";
async function workerScenario({valid=true,providerFailure=false,lingering=false,initialMissing=false,stale=false,originHeader=false}={}) {
  let handler,deleted=initialMissing,ejected=false,records=[],requests=[],rpc=[];
  const job={sessionId:id,generation:1,claimId,userIds:[providerId]};
  const createClient=(_url,key)=>{
    assert.equal(key,"secret");
    return {rpc:async(name,args)=>{
      rpc.push(name);
      if(name==="schoolnet_school_live_reconcile_claim")return {data:[job],error:null};
      if(name==="schoolnet_school_live_reconcile_result"){records.push(args);return {data:!stale,error:null};}
      if(name==="schoolnet_school_live_reconcile_heartbeat")return {data:args.p_ok,error:null};
      throw new Error(name);
    }};
  };
  const fetchMock=async(url,init)=>{
    const path=new URL(url).pathname, json=(data,status=200)=>new Response(JSON.stringify(data),{status});
    requests.push({path,method:init.method,body:init.body?JSON.parse(init.body):null});
    assert.ok(path.startsWith("/v1/rooms/"+schoolRoom),"worker cannot use V1 room");
    if(path.endsWith("/presence"))return deleted?json({},404):json({total_count:ejected&&!lingering?0:1,data:ejected&&!lingering?[]:[{id:"present-session",userId:providerId}]});
    if(path.endsWith("/eject")){
      assert.deepEqual(JSON.parse(init.body),{ids:["present-session"],user_ids:[providerId],ban:true});
      if(providerFailure)return json({},502);
      ejected=true;return json({ejectedIds:["present-session"]});
    }
    if(init.method==="DELETE"){assert.equal(ejected,true);deleted=true;return json({deleted:true,name:schoolRoom});}
    if(init.method==="GET")return deleted?json({},404):json({name:schoolRoom,url:"https://schoolnet-live.daily.co/"+schoolRoom,privacy:"private"});
    throw new Error(path);
  };
  new Function("Deno","createClient","fetch",code.outputText)({env:{get:(key)=>key==="SCHOOLNET_LIVE_WORKER_SECRET"?workerKey:env[key]},serve:(fn)=>{handler=fn;}},createClient,fetchMock);
  const response=await handler(new Request("https://mock.local/live",{method:"POST",headers:{Authorization:"Bearer legacy-anon-jwt","x-schoolnet-live-worker":valid?workerKey:"wrong",...(originHeader?{Origin:origin}:{})},body:JSON.stringify({context:"school",action:"reconcile"})}));
  return {status:response.status,data:await response.json(),records,requests,rpc,deleted,ejected};
}
const retirement = await workerScenario();
assert.equal(retirement.status,200);assert.equal(retirement.ejected,true);assert.equal(retirement.deleted,true);
assert.equal(retirement.records[0].p_absent,true);
assert.equal(retirement.requests.at(-1).method,"GET");
console.log("PASS: worker ejects, bans, verifies zero presence, deletes and confirms room missing");
for(const opts of [{providerFailure:true},{lingering:true},{stale:true}]){
  const result=await workerScenario(opts);
  assert.equal(result.status,503);
  if(!opts.stale){assert.equal(result.records[0].p_absent,false);assert.equal(result.deleted,false);}
  console.log("PASS: no false closure",JSON.stringify(opts));
}
const absent=await workerScenario({initialMissing:true});
assert.equal(absent.status,200);assert.equal(absent.records[0].p_absent,true);assert.equal(absent.ejected,false);
console.log("PASS: missing room double-checked against presence");
for(const opts of [{valid:false},{originHeader:true}]){
  const result=await workerScenario(opts);assert.equal(result.status,403);assert.equal(result.rpc.length,0);assert.equal(result.requests.length,0);
  console.log("PASS: public/browser worker invocation rejected",JSON.stringify(opts));
}
console.log("S4E2_VIDEO_MOCK_PASS");
console.log("S4E2_PROVIDER_REVOCATION_MOCK_PASS");
