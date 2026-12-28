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
const schoolRoom = "sn-v2-" + id.replaceAll("-", "");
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
        assert.equal(name, "schoolnet_school_live_authorize");
        rpcCalls.push(args);
        assert.equal(args.p_id, id);
        if (options.deny || (options.denySecond && rpcCalls.length > 1)) return { error: { code: "42501", message: "E2_LIVE_UNAVAILABLE" }, data: null };
        if (!teacher && !started) return { error: { code: "22023", message: "E2_LIVE_WAIT_TEACHER" }, data: null };
        if (args.p_start) { assert.equal(teacher, true); started = true; }
        return { error: null, data: { id, startsAt: start, endsAt: end, isTeacher: teacher, name: "Test", status: started ? "live" : "scheduled" } };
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
assert.equal(success.rpcCalls[1].p_start, true);
assert.equal(success.v1Tables.length, 0);
const token = success.requests.find((r) => r.path.endsWith("meeting-tokens")).body.properties;
assert.equal(token.is_owner, true);
assert.equal(token.user_id, userId);
assert.ok(token.exp - Math.floor(Date.now()/1000) <= 120);
assert.equal(token.room_name, schoolRoom);
assert.equal(token.eject_at_token_exp, false);
console.log("PASS: teacher private room, short scoped token, final user-JWT start");
const student = await scenario({ teacher: false, started: true });
assert.equal(student.status, 200);
assert.equal(student.data.is_teacher, false);
assert.equal(student.requests.find((r) => r.path.endsWith("meeting-tokens")).body.properties.is_owner, false);
assert.equal(student.rpcCalls[1].p_start, false);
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

// Exercise actual browser API client code with a mocked Supabase transport.
const browserSource = readFileSync("src/features/live/lib/liveApi.ts","utf8");
const browserCode = ts.transpileModule(browserSource, {compilerOptions:{target:ts.ScriptTarget.ES2022,module:ts.ModuleKind.CommonJS}}).outputText;
const calls = []; let resultRoom = legacyRoom; let resultContext;
const supabase = { auth:{getSession:async()=>({data:{session:{access_token:"caller-token"}},error:null})}, functions:{invoke:async(name,options)=>{
  calls.push({name,...options}); return {data:{session_id:id,room_url:"https://schoolnet-live.daily.co/"+resultRoom,meeting_token:"mock",is_teacher:false,context:resultContext},error:null};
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
console.log("S4E2_VIDEO_MOCK_PASS");
