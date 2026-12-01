import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import {
  isOfficialSubjectCatalog, officialClassesForYear, officialSubjectOptions,
} from "../src/features/schools/lib/schoolOfficialSubjectCatalogModel.ts";

const read=(path)=>readFileSync(new URL("../"+path,import.meta.url),"utf8").replace(/\r\n?/g,"\n");
const page=read("src/features/schools/pages/LocalSchoolOfficialGeneralAverages.tsx");
const api=read("src/features/schools/lib/schoolOfficialSubjectCatalogApi.ts");
const admin=read("src/features/admin/pages/AdminAcademicSubjects.tsx");
const localApi=read("src/features/schools/lib/schoolLocalAcademicSubjectsApi.ts");
const router=read("src/routes/router.tsx");
const nav=read("src/layouts/DashboardLayout.tsx");
const school="11111111-1111-4111-8111-111111111111";
const foreign="22222222-2222-4222-8222-222222222222";
const year="33333333-3333-4333-8333-333333333333";
const otherYear="44444444-4444-4444-8444-444444444444";
const classOne="55555555-5555-4555-8555-555555555555";
const classTwo="66666666-6666-4666-8666-666666666666";
const mat="77777777-7777-4777-8777-777777777777";
const fr="88888888-8888-4888-8888-888888888888";
const svt="99999999-9999-4999-8999-999999999999";
const cat={
 schoolId:school,
 classes:[{id:classOne,name:"6e A",schoolYearId:year},
          {id:classTwo,name:"5e A",schoolYearId:otherYear}],
 subjects:[{id:mat,code:"MATH",name:"Mathématiques"},
           {id:fr,code:"FR",name:"Français"},
           {id:svt,code:"SVT",name:"SVT"}],
};

test("V8 C3C-CAT: scoped academic catalogue shape accepts classes without any teacher",()=>{
 assert.equal(isOfficialSubjectCatalog(cat,school),true);
 assert.deepEqual(officialClassesForYear(cat,year).map(x=>x.name),["6e A"]);
 assert.deepEqual(officialClassesForYear(cat,otherYear).map(x=>x.name),["5e A"]);
});

test("V8 C3C-CAT: all three academic subjects appear with NO teacher assignment",()=>{
 const result=officialSubjectOptions(cat,classOne,[]);
 assert.equal(result.length,3);
 assert.deepEqual(result.map(x=>x.teacherAssigned),[false,false,false]);
});

test("V8 C3C-CAT: assignment is merely informative, never the required subject list",()=>{
 const options=officialSubjectOptions(cat,classOne,[{classId:classOne,subjectId:mat}]);
 assert.equal(options.length,3);
 assert.deepEqual(options.map(x=>x.teacherAssigned),[true,false,false]);
 assert.equal(options[1].subjectName,"Français");
});

test("V8 C3C-CAT: a foreign or unknown class is never mapped to a catalogue",()=>{
 assert.deepEqual(officialSubjectOptions(cat,foreign,[{classId:foreign,subjectId:mat}]),[]);
 assert.deepEqual(officialClassesForYear(cat,foreign),[]);
});

test("V8 C3C-CAT: foreign school mismatch and forged school denied",()=>{
 assert.equal(isOfficialSubjectCatalog(cat,foreign),false);
 assert.equal(isOfficialSubjectCatalog({...cat,schoolId:foreign},school),false);
});

test("V8 C3C-CAT: malformed classes/subjects and duplicate identifiers are refused",()=>{
 assert.equal(isOfficialSubjectCatalog({...cat,classes:[cat.classes[0],cat.classes[0]]},school),false);
 assert.equal(isOfficialSubjectCatalog({...cat,subjects:[cat.subjects[0],cat.subjects[0]]},school),false);
 assert.equal(isOfficialSubjectCatalog({...cat,subjects:[cat.subjects[0],{...cat.subjects[1],code:"MATH"}]},school),false);
 assert.equal(isOfficialSubjectCatalog({...cat,classes:[{...cat.classes[0],schoolYearId:"bad"}]},school),false);
 assert.equal(isOfficialSubjectCatalog({...cat,subjects:[{...cat.subjects[0],name:""}]},school),false);
});

test("V8 C3C-CAT: valid empty subject catalogue does not invent required subjects",()=>{
 assert.equal(isOfficialSubjectCatalog({...cat,subjects:[]},school),true);
 assert.deepEqual(officialSubjectOptions({...cat,subjects:[]},classOne,[]),[]);
});

test("V8 C3C-CAT: read API gets official classes by school + RLS, not by teacher assignment",()=>{
 assert.match(api,/supabase\.from\("classes"\)/);
 assert.match(api,/\.eq\("school_id", schoolId\)/);
 assert.match(api,/\.eq\("learning_context", "school"\)/);
 assert.match(api,/row\.school_id !== schoolId/);
 assert.doesNotMatch(api,/schoolnet_school_teacher_subject_assignments|teacher_assignment_catalog/);
});

test("V8 C3C-CAT: academic options come from authenticated academic_subjects, never site public",()=>{
 assert.match(api,/loadSchoolAcademicCatalog\(schoolId\)/);
 assert.match(api,/row\.selected && row\.isActive/);
 assert.match(localApi,/supabase\.from\("academic_subjects"\)/);
 assert.doesNotMatch(api,/\.from\("public_subjects"\)|mock|DEMO_SCHOOLS/);
});

test("V8 C3C-CAT: page loads grade config + independent academic catalog atomically",()=>{
 assert.match(page,/Promise\.all\(\[/);
 assert.match(page,/getSchoolGradeConfiguration\(schoolIdToLoad\)/);
 assert.match(page,/readOfficialSubjectCatalog\(schoolIdToLoad\)/);
 assert.match(page,/setConfig\(null\); setAcademicCatalog\(null\)/);
 assert.match(page,/user\.role === "school_admin"/);
 assert.match(page,/!user\.isDemo/);
});

test("V8 C3C-CAT: classes and subject choices NEVER derive from teacher assignments",()=>{
 assert.match(page,/officialClassesForYear\(currentAcademicCatalog, activeYearId\)/);
 assert.match(page,/officialSubjectOptions\(currentAcademicCatalog, activeClassId, yearSubjects\)/);
 assert.doesNotMatch(page,/new Map\(yearSubjects\.map/);
 assert.doesNotMatch(page,/availableSubjects = yearSubjects\.filter/);
});

test("V8 C3C-CAT: unassigned subject is visible, but coefficient and results still blocked",()=>{
 assert.match(page,/Enseignant non affecté/);
 assert.match(page,/sans moyenne calculable/);
 assert.match(page,/Coef\. manquant/);
 assert.match(page,/Calcul non disponible/);
 assert.match(page,/currentCurriculum\.status === "approved"/);
});

test("V8 C3C-CAT: no public taxonomy automatic migration and no auto approval",()=>{
 assert.doesNotMatch(api,/\.from\("public_subjects"\)/);
 assert.doesNotMatch(admin,/\.from\("public_subjects"\)/);
 assert.match(admin,/aucun programme officiel|aucun programme officiel/i);
 assert.match(page,/window\.confirm\("Approuver les matières/);
 assert.match(page,/!programmeVerified \|\| missingAvailable/);
 assert.match(page,/toutes les matières attendues/);
});

test("V8 C3C-CAT: platform academic management is admin-only in existing role gate",()=>{
 assert.match(admin,/user\.role === "admin" && !user\.isDemo/);
 assert.match(router,/path: "admin\/academic-subjects", element: <AdminAcademicSubjects/);
 assert.match(router,/element: <RoleGate allowed=\{\["admin"\]\} \/>/);
 assert.match(nav,/to="\/app\/admin\/academic-subjects"/);
});

test("V8 C3C-CAT: only central admin UI inserts subject after explicit confirmation",()=>{
 assert.match(admin,/supabase\.from\("academic_subjects"\)\.insert/);
 assert.match(admin,/window\.confirm/);
 assert.match(admin,/name: cleanName, sort_order:/);
 assert.doesNotMatch(admin,/code: cleanCode|setCode\(/);
 assert.match(admin,/created_by: user\.id/);
 assert.doesNotMatch(page,/\.insert\(|\.upsert\(|\.update\(/);
 assert.doesNotMatch(api,/\.insert\(|\.upsert\(|\.update\(/);
});

test("V8 C3C-CAT: official class selection remains tenant scoped in the original school UI",()=>{
 assert.match(page,/filterSchoolsForLocalAdmin/);
 assert.match(page,/selectedSchoolId/);
 assert.match(page,/ownerKey, selectedSchoolId, revision/);
 assert.match(page,/missingAvailable/);
 assert.doesNotMatch(page,/schoolnet_c3c4_demo/);
});

test("V8 C3C-CAT: production deploy remains disabled, no new SQL or V1 publishing",()=>{
 const config=JSON.parse(read("vercel.json"));
 assert.equal(config.git.deploymentEnabled["feature/schoolnet-v8-s4c3c-release-candidate-20261130"],false);
 assert.doesNotMatch(api,/report_cards|assessment_submissions|db push|service_role/);
 assert.doesNotMatch(admin,/report_cards|assessment_submissions|service_role/);
});
