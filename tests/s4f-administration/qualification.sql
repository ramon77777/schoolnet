-- Reuse canonical production migrations in a local container. Tests only.
BEGIN;
CREATE FUNCTION public.s4f_assert(ok boolean,label text) RETURNS void LANGUAGE plpgsql AS $$ BEGIN IF ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'S4F_FAIL: %',label; END IF; RAISE NOTICE 'S4F_PASS: %',label; END $$;
INSERT INTO public.profiles VALUES
 ('10000000-0000-0000-0000-000000000000','admin'),
 ('10000000-0000-0000-0000-000000000001','school_admin'),
 ('10000000-0000-0000-0000-000000000002','school_admin'),
 ('10000000-0000-0000-0000-000000000003','teacher');
INSERT INTO public.schoolnet_schools(id,code,name,contact_email,created_by) VALUES
 ('20000000-0000-0000-0000-000000000001','SCH-A','École A',null,'10000000-0000-0000-0000-000000000000'),
 ('20000000-0000-0000-0000-000000000002','SCH-B','École B','b@example.invalid','10000000-0000-0000-0000-000000000000');
INSERT INTO public.schoolnet_school_memberships(school_id,user_id,member_role,assigned_by) VALUES
 ('20000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001','school_admin','10000000-0000-0000-0000-000000000000'),
 ('20000000-0000-0000-0000-000000000002','10000000-0000-0000-0000-000000000002','school_admin','10000000-0000-0000-0000-000000000000'),
 ('20000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000003','teacher','10000000-0000-0000-0000-000000000000');
INSERT INTO public.schoolnet_school_audit(school_id,action,actor_id) VALUES
 ('20000000-0000-0000-0000-000000000001','school_created','10000000-0000-0000-0000-000000000000'),
 ('20000000-0000-0000-0000-000000000002','school_admin_assigned','10000000-0000-0000-0000-000000000000');
INSERT INTO public.classes(level_id,name,school_year,school_year_id,learning_context,school_id) VALUES
 (1,'6e A','2026-2027','90000000-0000-0000-0000-000000000001','school','20000000-0000-0000-0000-000000000001'),
 (1,'6e A','2026-2027','90000000-0000-0000-0000-000000000001','school','20000000-0000-0000-0000-000000000002');
SELECT public.s4f_assert(NOT has_table_privilege('anon','public.schoolnet_school_audit','SELECT'),'anonymous audit denied');
SELECT public.s4f_assert(NOT has_function_privilege('anon','public.schoolnet_school_class_catalog(uuid)','EXECUTE'),'anonymous catalog denied');
SELECT public.s4f_assert(NOT has_table_privilege('authenticated','public.schoolnet_school_audit','INSERT,UPDATE,DELETE'),'no direct audit writes');
SELECT public.s4f_assert(NOT has_table_privilege('authenticated','public.schoolnet_school_memberships','INSERT,UPDATE,DELETE'),'no direct membership writes');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000001',true);
SELECT public.s4f_assert((SELECT count(*)=1 AND min(code)='SCH-A' FROM public.schoolnet_schools),'A school row only');
SELECT public.s4f_assert((SELECT count(*)=1 FROM public.schoolnet_school_memberships WHERE member_role='school_admin' AND status='active'),'A admin count only');
SELECT public.s4f_assert((SELECT count(*)=1 AND min(action)='school_created' FROM public.schoolnet_school_audit),'A audit only');
SELECT public.s4f_assert((SELECT count(*)=1 FROM public.classes WHERE learning_context='school'),'A class isolation');
SELECT public.s4f_assert((SELECT count(*)=0 FROM public.classes WHERE learning_context='legacy_unclassified'),'local admin cannot open V1 classes');
SELECT public.s4f_assert((SELECT count(*)=0 FROM public.school_years),'local admin has no direct years fallback');
SELECT public.s4f_assert(jsonb_array_length(public.schoolnet_school_class_catalog('20000000-0000-0000-0000-000000000001')->'levels')=2,'A permitted level catalog');
SELECT public.s4f_assert(jsonb_array_length(public.schoolnet_school_class_catalog('20000000-0000-0000-0000-000000000001')->'school_years')=1,'A permitted year catalog');
DO $$ BEGIN
 PERFORM public.schoolnet_school_class_catalog('20000000-0000-0000-0000-000000000002');
 RAISE EXCEPTION 'A accessed B catalog';
 EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE 'S4F_PASS: A foreign catalog denied'; END $$;
SELECT set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000002',true);
SELECT public.s4f_assert((SELECT count(*)=1 AND min(code)='SCH-B' FROM public.schoolnet_schools),'B school row only');
SELECT public.s4f_assert((SELECT count(*)=1 AND min(action)='school_admin_assigned' FROM public.schoolnet_school_audit),'B audit only');
DO $$ BEGIN
 PERFORM public.schoolnet_school_class_catalog('20000000-0000-0000-0000-000000000001');
 RAISE EXCEPTION 'B accessed A catalog';
 EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE 'S4F_PASS: B foreign catalog denied'; END $$;
SELECT set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000003',true);
SELECT public.s4f_assert((SELECT count(*)=0 FROM public.schoolnet_school_audit),'teacher no administrative audit');
DO $$ BEGIN
 PERFORM public.schoolnet_school_class_catalog('20000000-0000-0000-0000-000000000001');
 RAISE EXCEPTION 'teacher accessed admin catalog';
 EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE 'S4F_PASS: teacher admin catalog denied'; END $$;
RESET ROLE;
UPDATE public.schoolnet_school_memberships SET status='revoked',revoked_at=now() WHERE user_id='10000000-0000-0000-0000-000000000001';
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000001',true);
SELECT public.s4f_assert((SELECT count(*)=0 FROM public.schoolnet_schools),'revoked school hidden');
SELECT public.s4f_assert((SELECT count(*)=0 FROM public.schoolnet_school_audit),'revoked audit hidden');
DO $$ BEGIN PERFORM public.schoolnet_school_class_catalog('20000000-0000-0000-0000-000000000001'); RAISE EXCEPTION 'revoked catalog accessible';
 EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE 'S4F_PASS: revoked catalog denied'; END $$;
RESET ROLE;
UPDATE public.schoolnet_schools SET status='suspended' WHERE code='SCH-B';
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000002',true);
SELECT public.s4f_assert((SELECT count(*)=0 FROM public.schoolnet_schools),'suspended school hidden');
SELECT public.s4f_assert((SELECT count(*)=0 FROM public.schoolnet_school_audit),'suspended audit hidden');
DO $$ BEGIN PERFORM public.schoolnet_school_class_catalog('20000000-0000-0000-0000-000000000002'); RAISE EXCEPTION 'suspended catalog accessible';
 EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE 'S4F_PASS: suspended catalog denied'; END $$;
RESET ROLE;
SELECT public.s4f_assert((SELECT count(*)=2 FROM public.schoolnet_school_audit),'historical audit unchanged');
SELECT public.s4f_assert((SELECT count(*)=1 FROM public.classes WHERE learning_context='legacy_unclassified'),'legacy class preserved');
SELECT 'S4F_ADMINISTRATION_AB_PASS';
ROLLBACK;
