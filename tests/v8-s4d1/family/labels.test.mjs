import { test } from 'node:test';
import assert from 'node:assert/strict';
import { loadFamilyLabels, attendanceRowLabel } from '../../../src/features/attendance/lib/familyAttendanceLabels.ts';
import { buildParentChildCards } from '../../../src/features/parent/lib/parentChildViews.ts';

const current = { studentId: 'a', className: '6e A' };
const history = { recordId: 'one', className: 'Ancienne', courseTitle: 'Français' };
const ok = (records = [], classes = [current]) => ({data: {classes, records}, error: null});

test('current class still loads for a pupil with no sessions', async () => {
  const calls = [];
  const data = await loadFamilyLabels([], async ids => { calls.push(ids); return ok(); });
  assert.deepEqual(calls, [[]]);
  assert.equal(data.classes.get('a'), '6e A');
  assert.equal(data.records.size, 0);
  assert.equal(data.unavailable, false);
});

test('history uses the correct record even when results arrive in reverse order', async () => {
  const data = await loadFamilyLabels(['one','two','one'], async ids => {
    assert.deepEqual(ids, ['one','two']);
    return ok([{ recordId:'two', className:'5e B', courseTitle:'Anglais' }, history]);
  });
  assert.deepEqual(attendanceRowLabel(data,'one','X','Y'), {className:'Ancienne',courseTitle:'Français'});
  assert.equal(attendanceRowLabel(data,'two').courseTitle, 'Anglais');
  assert.equal(data.classes.get('a'), '6e A');
});

test('a revoked official course cannot be replaced by a legacy title', async () => {
  const data = await loadFamilyLabels(['one'], async () => ok([{...history,courseTitle:null}]));
  assert.equal(attendanceRowLabel(data,'one','x','interdit').courseTitle, null);
  assert.equal(attendanceRowLabel(data,'legacy','V1','Histoire').courseTitle, 'Histoire');
  assert.deepEqual(attendanceRowLabel(data,'missing'), {className:'Classe',courseTitle:null});
});

test('deduplicates and splits requests without losing a partial final page', async () => {
  const ids = Array.from({length:401}, (_,i)=>String(i));
  const sizes = [];
  const data = await loadFamilyLabels([...ids, ...ids], async batch => {
    sizes.push(batch.length);
    return ok(batch.map(recordId=>({...history, recordId})));
  });
  assert.deepEqual(sizes,[200,200,1]);
  assert.equal(data.records.size,401);
});

test('unknown rows, duplicates, invalid fields and permission errors fail closed', async () => {
  for (const result of [ok([{...history,recordId:'not-in-batch'}]), ok([history,history]),
    ok([{...history,courseTitle:123}]), ok([],[null]), {data:null,error:null},
    {...ok([history]),error:{code:'42501'}}]) {
    const data = await loadFamilyLabels(['one'],async()=>result);
    assert.equal(data.unavailable,true);
    assert.equal(data.records.size + data.classes.size,0);
  }
  const outage = await loadFamilyLabels([],async()=>{throw Error('offline');});
  assert.equal(outage.unavailable,true);
  assert.equal(attendanceRowLabel(outage,'legacy','V1').className, 'V1');
});

test('no stale results when access changes mid-load or the last batch fails', async () => {
  for (const last of [ok([],[]), {data:null,error:'denied'}]) {
    const labels = await loadFamilyLabels(Array.from({length:201},(_,i)=>String(i)),
      async ids=>ids.length===1?last:ok([{...history,recordId:'0'}]));
    assert.equal(labels.unavailable,true);
    assert.equal(labels.classes.size + labels.records.size,0);
  }
});

test('sibling and legacy classes remain distinct and an unlinked profile is never shown',async()=>{
  const labels = await loadFamilyLabels([],async()=>ok([], [current, current, {studentId:'x',className:'Secret'}]));
  const input = {
    links:[{student_id:'a'},{student_id:'b'}],parentChildIds:['a','b','x'],
    profiles:['a','b','x'].map(id=>({id,role:'student',full_name:id})),
    classStudents:['a','b'].map(student_id=>({student_id,class_id:'old',created_at:'2025-10-01'})),
    classes:[{id:'old',name:'V1'}], officialClasses:labels.classes,classLookupUnavailable:false,
  };
  const {children} = buildParentChildCards(input);
  assert.deepEqual(children.map(c=>[c.id,c.classLabel,c.classState]),[['a','6e A','assigned'],['b','V1','assigned']]);
  assert.equal(buildParentChildCards({...input,classLookupUnavailable:true}).children[0].classLabel,'6e A');
  const fallback = buildParentChildCards({...input,classStudents:[],officialLookupUnavailable:true});
  assert.equal(fallback.children[1].classState,'unavailable');
});
