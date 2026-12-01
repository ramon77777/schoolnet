import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import {
 isSchoolAttendanceOverview,schoolAttendanceTotals,
} from "../src/features/schools/lib/schoolAttendanceOverviewModel.ts";

const schoolA="00000000-0000-4000-8000-000000000001";
const schoolB="00000000-0000-4000-8000-000000000002";
const classId="00000000-0000-4000-8000-000000000003";
const yearId="00000000-0000-4000-8000-000000000004";
const sample={
 schoolId:schoolA,
 classes:[{classId,className:"6e A",schoolYearId:yearId,
 closedSessions:2,unfinishedSessions:1,cancelledSessions:0,
 presentMarks:3,absentMarks:1,lateMarks:2,lastClosedOn:"2026-11-30"}],
};
const cloned=()=>structuredClone(sample);
const source=path=>readFileSync(new URL("../"+path,import.meta.url),"utf8");

test("S4-D.1: class attendance totals accept real zero and aggregate only closed marks",()=>{
 assert.equal(isSchoolAttendanceOverview(sample,schoolA),true);
 assert.deepEqual(schoolAttendanceTotals(sample),{
  closedSessions:2,unfinishedSessions:1,cancelledSessions:0,
  presentMarks:3,absentMarks:1,lateMarks:2,
 });
 const empty={schoolId:schoolA,classes:[{...sample.classes[0],
  closedSessions:0,unfinishedSessions:2,presentMarks:0,absentMarks:0,
  lateMarks:0,lastClosedOn:null}]};
 assert.equal(isSchoolAttendanceOverview(empty,schoolA),true);
});
test("S4-D.1: foreign school response refused, even when shaped correctly",()=>{
 assert.equal(isSchoolAttendanceOverview(sample,schoolB),false);
 assert.equal(isSchoolAttendanceOverview({...sample,schoolId:schoolB},schoolA),false);
});
test("S4-D.1: duplicate or malformed records refused, no invented absences",()=>{
 assert.equal(isSchoolAttendanceOverview({...sample,classes:[...sample.classes,...sample.classes]},schoolA),false);
 const missing=cloned();delete missing.classes[0].absentMarks;
 assert.equal(isSchoolAttendanceOverview(missing,schoolA),false);
 const leaked=cloned();leaked.classes[0].studentName="PRIVATE";
 assert.equal(isSchoolAttendanceOverview(leaked,schoolA),false);
 const wrong=cloned();wrong.classes[0].absentMarks=-1;
 assert.equal(isSchoolAttendanceOverview(wrong,schoolA),false);
 const nan=cloned();nan.classes[0].closedSessions=NaN;
 assert.equal(isSchoolAttendanceOverview(nan,schoolA),false);
 const noClose=cloned();noClose.classes[0].closedSessions=0;
 assert.equal(isSchoolAttendanceOverview(noClose,schoolA),false);
});
test("S4-D.1: only aggregate RPC, no raw attendance tables from school_admin",()=>{
 const api=source("src/features/schools/lib/schoolAttendanceOverviewApi.ts");
 const page=source("src/features/schools/pages/LocalSchoolAttendanceOverview.tsx");
 assert.match(api,/supabase\.rpc\("schoolnet_school_attendance_overview"/);
 assert.doesNotMatch(api,/\.from\("attendance_records"\)|\.from\("attendance_sessions"\)/);
 assert.doesNotMatch(page,/\.from\("attendance_records"\)|\.from\("attendance_sessions"\)/);
 assert.match(page,/filterSchoolsForLocalAdmin/);
 assert.match(page,/user\.role==="school_admin" && !user\.isDemo/);
 assert.match(page,/attendanceFor===requestKey/);
 assert.match(page,/schoolOverview/);
 assert.match(page,/aucun chiffre de présence n'est inventé/);
 assert.doesNotMatch(api+page,/insert\(|upsert\(|\.update\(|publish/gi);
});
test("S4-D.1: school role gate and menu are isolated from V1 pages",()=>{
 const router=source("src/routes/router.tsx");
 const layout=source("src/layouts/DashboardLayout.tsx");
 assert.match(router,/element: <RoleGate allowed=\{\["school_admin"\]\} \/>/);
 assert.match(router,/path: "school\/attendance", element: <LocalSchoolAttendanceOverview \/>/);
 assert.match(layout,/to="\/app\/school\/attendance"/);
});
test("S4-D.1: SQL candidate is read-only, scoped, no impersonation or publication",()=>{
 const sql=source("supabase/proposals/s4d1_school_attendance_overview_SECURE_CANDIDATE_ONLY.sql");
 assert.match(sql,/CANDIDATE ONLY/);
 assert.match(sql,/SECURITY DEFINER SET search_path=pg_catalog/);
 assert.match(sql,/auth\.uid\(\) IS NULL/);
 assert.match(sql,/is_school_admin_for\(p_school_id\)/);
 assert.match(sql,/c\.school_id=p_school_id AND c\.learning_context='school'/);
 assert.match(sql,/s\.status::text='closed' AND r\.status::text='absent'/);
 assert.match(sql,/REVOKE ALL ON FUNCTION/);
 assert.match(sql,/GRANT EXECUTE ON FUNCTION/);
 assert.doesNotMatch(sql,/\bUPDATE\s+public\.|\bINSERT INTO\s+public\.|\bDELETE FROM\s+public\.|DROP TABLE|DROP POLICY|CREATE POLICY/i);
});

test("S4-D.1: private privileged aggregate, public invoker, explicit revocation and catalogue preserved",()=>{
 const sql=source("supabase/proposals/s4d1_school_attendance_overview_SECURE_CANDIDATE_ONLY.sql");
 assert.match(sql,/CREATE FUNCTION schoolnet_private\.s4d1_school_attendance_overview/);
 assert.match(sql,/CREATE FUNCTION public\.schoolnet_school_attendance_overview[\s\S]*?SECURITY INVOKER/);
 assert.match(sql,/m\.revoked_at IS NULL/);
 const config=JSON.parse(source("vercel.json"));
 assert.equal(config.git.deploymentEnabled["feature/schoolnet-v8-s4d1-attendance-overview-20261130"],false);
 assert.match(source("src/layouts/DashboardLayout.tsx"),/to="\/app\/school\/academic-subjects"/);
 assert.doesNotMatch(source("src/layouts/DashboardLayout.tsx"),/to="\/app\/admin\/academic-subjects"/);
});
