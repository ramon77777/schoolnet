import assert from "node:assert/strict";
import test from "node:test";
import {readFileSync} from "node:fs";
import {execFileSync} from "node:child_process";
import {SCHOOLNET_R25_RELEASED} from "../../src/features/official-documents/lib/r25PublicationRelease.ts";
import {r25UiEnabled} from "../../src/features/official-documents/lib/r25PublicationUiModel.ts";
const main="5da98dd5c139f9bf31a7facd2e89b11705b0db65",branch="feature/schoolnet-v8-r25-config-20261209";
const read=p=>readFileSync(p,"utf8");
test("candidate remains dormant, no browser override or preview origin",()=>{
 assert.equal(SCHOOLNET_R25_RELEASED,false);
 // Ignore whole-line explanatory comments, but require the complete
 // executable source to remain a single, literal false declaration.
 const executable=read("src/features/official-documents/lib/r25PublicationRelease.ts").split(/\r?\n/).filter(line=>!line.trimStart().startsWith("//")).join("\n").trim();
 assert.equal(executable,"export const SCHOOLNET_R25_RELEASED: boolean = false;");
 for(const origin of ["http://127.0.0.1:5180","https://schoolnet-snowy.vercel.app","https://schoolnet-preview.vercel.app"])
  assert.equal(r25UiEnabled({released:SCHOOLNET_R25_RELEASED,prod:true,dev:false,origin,url:"https://anttmbhaphkhmkoqsofd.supabase.co"}),false);
 const vercel=JSON.parse(read("vercel.json"));assert.equal(vercel.git.deploymentEnabled[branch],false);
});
test("only exact installed G5 migration added to verified baseline, no tracked dotenv file",()=>{
 const migrations=execFileSync("git",["diff","--name-status",main,"HEAD","--","supabase/migrations"],{encoding:"utf8"}).trim();
 const installed="supabase/migrations/20261215152240_r25_dormant_release.sql";
 assert.equal(migrations,"A\t"+installed);
 assert.equal(execFileSync("git",["rev-parse","HEAD:"+installed],{encoding:"utf8"}).trim(),"b27ae6908afe24a57c4cf5df91b5848039e65e70");
 const paths=execFileSync("git",["ls-tree","-r","--name-only","HEAD"],{encoding:"utf8"}).trim().split("\n");
 assert.deepEqual(paths.filter(p=>/(^|\/)\.env(?:\.|$)/.test(p)),[]);
});
test("legacy report routes and candidate role-specific gates coexist",()=>{
 const router=read("src/routes/router.tsx"),nav=read("src/layouts/DashboardLayout.tsx");
 for(const path of ["school/bulletin-publication","parent/published-bulletins","student/published-bulletins","teacher/bulletin-preparation","school/rooms","school/timetable"])
  assert.ok(router.includes('path: "'+path+'"'),path);
 assert.match(router,/R25PublicationGate/);assert.match(nav,/canOpenR25Ui/);
 for(const role of ["admin","school_admin","parent","student","teacher"])assert.ok(router.includes('role="'+role+'"'),role);
});
