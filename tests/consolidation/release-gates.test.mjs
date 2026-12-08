import assert from "node:assert/strict";
import test from "node:test";
import {readFileSync} from "node:fs";
import {execFileSync} from "node:child_process";
import {SCHOOL_TIMETABLE_RELEASED,SCHOOL_TIMETABLE_LEGACY_RPC_READY} from "../../src/features/timetable/lib/schoolTimetableRelease.ts";
const read=p=>readFileSync(p,"utf8");
const main="e2824230e12dcc044f8db6aae3ce2feb2f7a59d6";
const path="src/features/timetable/lib/adminTimetableApi.ts";
const names=["createAdminTimetableSlot","updateAdminTimetableSlot","setAdminTimetableSlotActive","deleteAdminTimetableSlot"];
test("R1: both timetable switches closed and no environment switch",()=>{
 assert.equal(SCHOOL_TIMETABLE_LEGACY_RPC_READY,false);
 assert.equal(SCHOOL_TIMETABLE_RELEASED,false);
 assert.doesNotMatch(read("src/features/timetable/lib/schoolTimetableRelease.ts"),/import\.meta|window|localStorage/);
});
test("R1: pre-cutover V1 operations exactly preserved, no error fallback",()=>{
 const old=execFileSync("git",["show",main+":"+path],{encoding:"utf8"});
 const adapter=read(path);
 const stop="/* ============================================================\n   CREATION D'UNE SALLE";
 let oldOps=old.slice(old.indexOf("export async function createAdminTimetableSlot("),old.indexOf(stop,old.indexOf("export async function createAdminTimetableSlot(")));
 for(const n of names)oldOps=oldOps.replace("export async function "+n+"(","async function "+n+"BeforeCutover(");
 assert.ok(adapter.includes(oldOps));
 for(const n of names){
  const start=adapter.indexOf("export async function "+n+"(");
  const body=adapter.slice(start,adapter.indexOf("\n}",start)+2);
  assert.ok(body.includes("return SCHOOL_TIMETABLE_LEGACY_RPC_READY"));
  assert.ok(body.includes("? "+n+"ViaRpc(")&&body.includes(": "+n+"BeforeCutover("));
  assert.doesNotMatch(body,/catch|try|\.rpc|\.from/);
 }
});
test("both branch route and navigation sets present, laboratory gates unchanged",()=>{
 const router=read("src/routes/router.tsx"),nav=read("src/layouts/DashboardLayout.tsx");
 for(const route of ["school/rooms","school/timetable","school/attendance","school/official-general-averages","school/bulletin-publication","parent/published-bulletins","student/published-bulletins"])
  assert.ok(router.includes('path: "'+route+'"'),route);
 assert.match(nav,/SCHOOL_TIMETABLE_RELEASED &&/);
 assert.match(nav,/canOpenPublicationPilot/);
 assert.match(read("src/features/official-documents/lib/hostedPublicationApi.ts"),/dev:import\.meta\.env\.DEV/);
 assert.match(read("src/features/official-documents/lib/pedagogicalBulletinPilotApi.ts"),/import\.meta\.env\.DEV/);
 const cfg=JSON.parse(read("vercel.json"));
 assert.equal(cfg.git.deploymentEnabled["release/schoolnet-v8-consolidation-20261208"],false);
});
test("no additional official migrations from timetable/publication candidates",()=>{
 const names=execFileSync("git",["ls-tree","-r","--name-only","HEAD","supabase/migrations"],{encoding:"utf8"}).trim().split("\n");
 assert.ok(!names.some(n=>/s4e1_|s4g6c[23]/i.test(n)));
});
