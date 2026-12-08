import {readFileSync} from "node:fs";
import {test} from "node:test";
import assert from "node:assert/strict";
const read=p=>readFileSync(p,"utf8");
const api=read("src/features/attendance/lib/attendanceApi.ts");
const page=read("src/features/teacher/pages/TeacherAttendance.tsx");
const sql=read("supabase/proposals/s4d1_teacher_official_attendance_CANDIDATE_ONLY.sql");

test("official catalogue uses server-scoped RPC, V1 class links remain separate",()=>{
 assert.match(api,/rpc\("schoolnet_teacher_attendance_catalog"/);
 assert.match(api,/classRow\.learning_context === "school"/);
 assert.match(api,/if \(official\) return \(await readOfficialAttendanceCatalog\(classId\)\)\.students/);
 assert.match(api,/if \(official\) return \(await readOfficialAttendanceCatalog\(classId\)\)\.courses/);
 assert.match(api,/\.from\("class_students"\)/);
});
test("official call requires explicit marks and a linked course",()=>{
 assert.match(page,/isOfficial && \(!sessionCourseId \|\| !sessionStart \|\| !sessionEnd\)/);
 assert.match(page,/isOfficial && students\.some\(student => !confirmedStudentIds\.includes\(student\.id\)\)/);
 assert.match(page,/confirmed && draft\.status ===/);
 assert.match(page,/schoolnet|Classe officielle/i);
});
test("database requires official scope, closure completeness and private authorization",()=>{
 assert.match(sql,/AS RESTRICTIVE FOR UPDATE TO authenticated/);
 assert.match(sql,/S4D1_OFFICIAL_ROLL_CALL_INCOMPLETE/);
 assert.match(sql,/FOR UPDATE;/);
 assert.match(sql,/a\.revoked_at IS NULL/);
 assert.match(sql,/schoolnet_private\.school_course_links/);
 assert.match(sql,/SECURITY INVOKER/);
 assert.match(sql,/parent_links/);
});
