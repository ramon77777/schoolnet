import {test} from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {loadEnrollmentClassLabels} from "../../src/features/enrollments/lib/enrollmentClassLabels.ts";
const id=n=>`f3000000-0000-4000-8000-${String(n).padStart(12,"0")}`;
const read=p=>readFileSync(new URL("../../"+p,import.meta.url),"utf8");
test("Labels resolve by exact annual enrollment, including different historical classes",async()=>{
 const {labels,unavailable}=await loadEnrollmentClassLabels([id(1),id(2),id(1)],async ids=>{
   assert.deepEqual(ids,[id(1),id(2)]);
   return {data:[{enrollment_id:id(2),class_name:"5e B"},{enrollment_id:id(1),class_name:"6e A"}],error:null};
 });
 assert.equal(labels.get(id(1)),"6e A");assert.equal(labels.get(id(2)),"5e B");assert.equal(unavailable,false);
});
test("Empty requests do not call the API",async()=>{
 const result=await loadEnrollmentClassLabels([],async()=>{assert.fail("RPC should not be called")});
 assert.equal(result.labels.size,0);assert.equal(result.unavailable,false);
});
test("Requests are bounded to 200, with no fabricated values for omitted records",async()=>{
 const ids=Array.from({length:401},(_,i)=>id(i+1)),batches=[];
 const result=await loadEnrollmentClassLabels(ids,async batch=>{batches.push(batch.length);return {data:batch.filter(x=>x!==ids[400]).map(enrollment_id=>({enrollment_id,class_name:"6e A"})),error:null}});
 assert.deepEqual(batches,[200,200,1]);assert.equal(result.labels.size,400);assert.equal(result.unavailable,true);
});
test("Foreign, duplicate, invalid or failed responses fail closed",async()=>{
 for(const response of [
  {data:[{enrollment_id:id(2),class_name:"other"}],error:null},
  {data:[{enrollment_id:id(1),class_name:"6e A"},{enrollment_id:id(1),class_name:"5e A"}],error:null},
  {data:[{enrollment_id:id(1),class_name:" "}],error:null},
  {data:null,error:{code:"42501"}},
 ]){
  const result=await loadEnrollmentClassLabels([id(1)],async()=>response);
  assert.equal(result.labels.size,0);assert.equal(result.unavailable,true);
 }
});
test("Enrollment view keeps known classes and resolves only missing, by enrollment id",()=>{
 const s=read("src/features/enrollments/pages/EnrollmentRecordsPage.tsx");
 assert.match(s,/enrollments\.filter\(record => !classes\.get\(record\.class_id\)/);
 assert.match(s,/missing\.map\(record => record\.id\)/);
 assert.match(s,/schoolnet_family_enrollment_class_labels/);
 assert.match(s,/classes\.get\(record\.class_id\).*\|\| labels\.get\(record\.id\.toLowerCase\(\)\)/);
 assert.doesNotMatch(s,/\.insert\(|\.update\(|\.delete\(|\.upsert\(/);
});
test("Teacher workspace uses real authenticated class catalog and scoped detail, no fake students or writes",()=>{
 const page=read("src/features/teacher/pages/TeacherClasses.tsx"),api=read("src/features/attendance/lib/attendanceApi.ts");
 assert.match(page,/user\.isDemo \|\| user\.role !== "teacher"/);
 assert.match(page,/getTeacherAttendanceClasses\(teacherId\)/);
 assert.match(page,/getTeacherClassOverview\(teacherId, item\)/);
 assert.match(page,/ClassWorkspace key=\{user\.id\}/);
 assert.match(page,/if \(active\) setDetails\(result\)/);
 assert.doesNotMatch(page,/24 élèves|28 élèves|Aïcha K\.|Nouvelle classe|Ajouter élève|\.insert\(|\.update\(/);
 const overview=api.slice(api.indexOf("export async function getTeacherClassOverview"),api.indexOf("export async function getTeacherAttendanceClasses"));
 assert.match(overview,/readOfficialAttendanceCatalog\(item\.id\)/);
 assert.match(overview,/getAttendanceStudentsForClass\(item\.id\)/);
 assert.match(overview,/getTeacherAttendanceCourses\(teacherId, item\.id\)/);
});
test("Production menu uses operational bulletins; previous routes and explicit specimen archives retained",()=>{
 const nav=read("src/layouts/DashboardLayout.tsx"),router=read("src/routes/router.tsx");
 for(const role of ["student","parent","school_admin"]){
  assert.ok(nav.includes('!operationalR25Enabled()&&canOpenPublicationPilot(user,"'+role+'")'));
  assert.ok(nav.includes('!operationalR25Enabled()&&canOpenR25Ui(user,"'+role+'")'));
 }
 for(const route of ["student/published-bulletins","parent/published-bulletins","school/bulletin-publication","school/report-readiness","school/bulletin-consultation"])assert.ok(router.includes('path: "'+route+'"'),route);
 assert.match(nav,/operationalR25Enabled\(\) \? "Bulletins"/);
 assert.match(read("src/features/official-documents/components/R25OperationalFamilyPanel.tsx"),/Archives des spécimens/);
 assert.doesNotMatch(read("src/features/teacher/pages/TeacherBulletinPreparation.tsx"),/La mise à disposition aux familles n’est pas encore activée/);
});
