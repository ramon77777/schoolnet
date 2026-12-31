import assert from "node:assert/strict";
import test from "node:test";
import {readFileSync} from "node:fs";
import {execFileSync} from "node:child_process";
import {SCHOOLNET_R25_RELEASED} from "../../src/features/official-documents/lib/r25PublicationRelease.ts";
import {r25UiEnabled} from "../../src/features/official-documents/lib/r25PublicationUiModel.ts";
const main="5da98dd5c139f9bf31a7facd2e89b11705b0db65",branch="feature/schoolnet-v8-r25-config-20261209";
const read=p=>readFileSync(p,"utf8");
const v9Baseline="b3228c3635286f949fc6989c3b59676fb0c8e279";
const git=(...args)=>execFileSync("git",args,{encoding:"utf8"}).trim();
function assertAdditiveMigrations(diff,after){
 for(const line of diff.split("\n").filter(Boolean)){
  const match=/^A\tsupabase\/migrations\/(\d{14})_[a-zA-Z0-9_]+\.sql$/.exec(line);
  assert.ok(match && match[1]>after,"Historical migration modified or invalid addition: "+line);
 }
}
test("historical migration fence rejects modification, deletion, rename and malformed additions",()=>{
 assert.doesNotThrow(()=>assertAdditiveMigrations("A\tsupabase/migrations/20270101000000_new.sql","20261231053257"));
 for(const change of ["M\tsupabase/migrations/20270101000000_new.sql","D\tsupabase/migrations/20270101000000_new.sql","R100\tsupabase/migrations/a.sql\tsupabase/migrations/b.sql","A\tsupabase/migrations/20261231053257_duplicate.sql","A\tsupabase/migrations/not-a-migration.sql","A\tsupabase/migrations/nested/20270101000000_new.sql"]){
  assert.throws(()=>assertAdditiveMigrations(change,"20261231053257"));
 }
});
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
test("G5 and V9 historical migrations remain exact; new migrations are additive only; no tracked dotenv",()=>{
 const installed="supabase/migrations/20261215152240_r25_dormant_release.sql";
 for(const baseline of [main,v9Baseline])git("merge-base","--is-ancestor",baseline,"HEAD");
 const historic=git("diff","--no-renames","--name-status",main,"HEAD","--","supabase/migrations");
 assert.ok(historic.split("\n").includes("A\t"+installed));
 assertAdditiveMigrations(historic,"20261215152239");
 assert.equal(git("rev-parse","HEAD:"+installed),"b27ae6908afe24a57c4cf5df91b5848039e65e70");
 const later=git("diff","--no-renames","--name-status",v9Baseline,"HEAD","--","supabase/migrations");
 assertAdditiveMigrations(later,"20261231053257");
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
