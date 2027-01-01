// Emits ONE rollback-only transaction; execute only on the auth sandbox.
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
const read=p=>readFileSync(new URL('../../'+p,import.meta.url),'utf8');
const migration=p=>read('supabase/migrations/'+p).replace(/^BEGIN;$/m,'').replace(/^COMMIT;$/m,'');
let pedagogy=read('supabase/verification/sg45_pedagogy_sandbox_fixture.sql');
assert.ok(pedagogy.includes('ALTER TABLE public.class_students ADD PRIMARY KEY(class_id,student_id);'));
pedagogy=pedagogy.replace('ALTER TABLE public.class_students ADD PRIMARY KEY(class_id,student_id);','');
// SG-2/3 creates this policy itself. All table and role definitions are kept.
assert.match(pedagogy,/CREATE POLICY sg_free_class_own_family[\s\S]*?;/);
pedagogy=pedagogy.replace(/CREATE POLICY sg_free_class_own_family[\s\S]*?;/,'');
console.log([
 'BEGIN;',
 read('supabase/verification/sg23_admission_sandbox_fixture.sql'),pedagogy,
 read('supabase/verification/sg6_pricing_sandbox_fixture.sql'),
 migration('20270101081624_schoolnet_sg2_sg3_free_admissions.sql'),
 migration('20270101091257_schoolnet_sg4_sg5_free_pedagogy.sql'),
 migration('20270101093551_schoolnet_sg6_offers_subscriptions.sql'),
 read('tests/sg7/production-grading-fixture.sql'),
 migration('20270101130416_schoolnet_sg7_family_course_catalog.sql'),
 read('supabase/verification/sg23_admission_sandbox_tests.sql'),
 read('tests/sg7/integrated-recipe.sql'),
 'ROLLBACK;',
].join('\n'));
