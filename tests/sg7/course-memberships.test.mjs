import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import ts from 'typescript';
const a='b7070000-0000-4000-8000-000000000001',b='b7070000-0000-4000-8000-000000000002';
function api(result){
 const calls=[];const exports={};
 const code=ts.transpileModule(readFileSync('src/lib/courseMemberships.ts','utf8'),{compilerOptions:{target:ts.ScriptTarget.ES2022,module:ts.ModuleKind.CommonJS}}).outputText;
 new Function('require','exports',code)(()=>({supabase:{rpc:async(name,args)=>{calls.push({name,args});return result;}}}),exports);
 return {...exports,calls};
}
test('Empty family scope performs no server call',async()=>{const m=api();assert.deepEqual(await m.readCourseMemberships({students:[]}),{data:[],error:null});assert.equal(m.calls.length,0);});
test('Family request deduplicates linked child IDs and supplies no actor identity',async()=>{
 const m=api({data:[{course_id:b,student_id:a}],error:null});
 assert.equal((await m.readCourseMemberships({students:[a,a]})).data.length,1);
 assert.deepEqual(m.calls,[{name:'schoolnet_course_memberships',args:{p_students:[a],p_courses:null}}]);
});
test('Teacher request is limited to explicitly selected courses',async()=>{
 const m=api({data:[{course_id:b,student_id:a}],error:null});await m.readCourseMemberships({courses:[b]});
 assert.deepEqual(m.calls[0].args,{p_students:null,p_courses:[b]});
});
test('Malformed and excessive scope never calls the server',async()=>{
 const m=api();await assert.rejects(m.readCourseMemberships({students:['not-an-id']}));
 const ids=Array.from({length:51},(_,i)=>'b7070000-0000-4000-8000-'+String(i).padStart(12,'0'));
 await assert.rejects(m.readCourseMemberships({students:ids}));assert.equal(m.calls.length,0);
});
test('Foreign child or course and malformed responses fail closed',async()=>{
 for(const data of [null,{},[null],[{course_id:b,student_id:b}],[{course_id:'invalid',student_id:a}]]){
  await assert.rejects(api({data,error:null}).readCourseMemberships({students:[a]}));
 }
 await assert.rejects(api({data:[{course_id:a,student_id:a}],error:null}).readCourseMemberships({courses:[b]}));
});
test('Authorization errors are returned without a direct-table fallback',async()=>{
 const error={code:'42501',message:'Denied'};const m=api({data:null,error});
 assert.deepEqual(await m.readCourseMemberships({students:[a]}),{data:null,error});assert.equal(m.calls.length,1);
});
