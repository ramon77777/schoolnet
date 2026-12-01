import {readFileSync} from "node:fs";
import {test} from "node:test";
import assert from "node:assert/strict";
import {isAnnualPreview,formatAnnualScore} from "../src/features/schools/lib/schoolOfficialAnnualAverageModel.ts";
const uid=n=>"00000000-0000-4000-8000-"+String(n).padStart(12,"0");
const scope={schoolId:uid(1),schoolYearId:uid(2),classId:uid(3)};
const full={...scope,previewOnly:true,formula:"CI_SECONDARY_TRIMESTER_1_2_2",state:"preview",
 periods:[1,2,3].map(n=>({code:"T"+n,weight:n===1?1:2,periodId:uid(10+n),locked:false,state:"preview"})),
 students:[{studentId:uid(4),studentName:"Élève fictif",t1:10,t2:12,t3:16,averageOn20:13.2,state:"ready"}]};
const incomplete=structuredClone(full);
incomplete.periods[2]={code:"T3",weight:2,periodId:null,locked:null,state:"missing"};
Object.assign(incomplete.students[0],{t3:null,averageOn20:null,state:"incomplete"});
test("complete and incomplete preview contract",()=>{
 assert.equal(isAnnualPreview(full,scope),true);
 assert.equal(isAnnualPreview(incomplete,scope),true);
 assert.equal(formatAnnualScore(null),"—");
 assert.equal(formatAnnualScore(0),"0,00");
});
test("reject wrong scope, invalid values, duplicate IDs and missing term with annual score",()=>{
 assert.equal(isAnnualPreview(full,{...scope,classId:uid(8)}),false);
 const a=structuredClone(incomplete);a.students[0].averageOn20=10;assert.equal(isAnnualPreview(a,scope),false);
 const b=structuredClone(full);b.students[0].t1=21;assert.equal(isAnnualPreview(b,scope),false);
 const c=structuredClone(full);c.students.push(c.students[0]);assert.equal(isAnnualPreview(c,scope),false);
 const d=structuredClone(full);d.periods[1].weight=1;assert.equal(isAnnualPreview(d,scope),false);
});
test("unsupported calendars, transfer review and valid zero",()=>{
 assert.equal(isAnnualPreview({...full,state:"unsupported_schedule",periods:[],students:[]},scope),true);
 const a=structuredClone(full);Object.assign(a.students[0],{t1:0,t2:0,t3:0,averageOn20:0});assert.equal(isAnnualPreview(a,scope),true);
 Object.assign(a.students[0],{state:"transfer_review",averageOn20:null});assert.equal(isAnnualPreview(a,scope),true);
 a.students[0].averageOn20=0;assert.equal(isAnnualPreview(a,scope),false);
});
test("server uses approved term previews, exact weighting, scope and no grade mutation",()=>{
 const sql=readFileSync("supabase/proposals/s4g3_annual_average_preview_CANDIDATE_ONLY.sql","utf8");
 assert.match(sql,/round\(\(t1\+2\*t2\+2\*t3\)\/5,2\)/);
 assert.match(sql,/IMMUTABLE STRICT SECURITY INVOKER/);
 assert.match(sql,/c3c3_require_school_admin\(p_school\)/);
 assert.match(sql,/school_official_general_averages\(p_school,v_period.id,p_class\)/);
 assert.match(sql,/p.code NOT IN \('T1','T2','T3'\)/);
 assert.match(sql,/transfer_review/);
 assert.doesNotMatch(sql,/(INSERT INTO|UPDATE|DELETE FROM)\s+(public\.|schoolnet_private\.)/i);
 const page=readFileSync("src/features/schools/pages/LocalSchoolOfficialGeneralAverages.tsx","utf8");
 assert.match(page,/<OfficialAnnualAveragePanel/);
});
