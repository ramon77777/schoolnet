\set ON_ERROR_STOP on
-- Isolated fixtures, using real S4-E.1 authority helpers. No real account or video room.
UPDATE public.school_years SET starts_on=current_date-1,ends_on=current_date+30 WHERE is_current;
SELECT public.qa_assert(NOT has_table_privilege('authenticated','schoolnet_private.s4e2_live_sessions','SELECT') AND NOT has_table_privilege('authenticated','schoolnet_private.s4e2_live_sessions','INSERT'),'direct storage closed');
SELECT public.qa_assert(NOT has_table_privilege('authenticated','schoolnet_private.s4e2_live_current_sources','SELECT'),'source view closed');
SELECT public.qa_assert(NOT has_function_privilege('anon','public.schoolnet_school_my_live(uuid,uuid,integer)','EXECUTE') AND NOT has_function_privilege('service_role','public.schoolnet_school_live_schedule(uuid,uuid,uuid,text,timestamptz,timestamptz)','EXECUTE'),'anon and service role closed');
SELECT public.qa_claim(4);
SET ROLE authenticated;
SELECT public.schoolnet_school_live_schedule(public.qa_id(101),public.qa_id(201),public.qa_id(901),'Cours A',now()+interval '1 day',now()+interval '1 day 1 hour') AS a \gset
SELECT set_config('qa.e2a',:'a',false);
SELECT public.schoolnet_school_live_schedule(public.qa_id(101),public.qa_id(201),public.qa_id(904),'Autre classe A',now()+interval '1 day 2 hours',now()+interval '1 day 3 hours') AS c \gset
SELECT public.qa_denied($q$SELECT public.schoolnet_school_live_schedule(public.qa_id(102),public.qa_id(201),public.qa_id(902),'Autre enseignant',now()+interval '2 days',now()+interval '2 days 1 hour')$q$,'42501');
SELECT public.qa_denied($q$SELECT public.schoolnet_school_live_schedule(public.qa_id(101),public.qa_id(201),public.qa_id(901),'Conflit',now()+interval '1 day',now()+interval '1 day 1 hour')$q$,'23P01');
SELECT public.qa_denied($q$SELECT public.schoolnet_school_live_schedule(public.qa_id(101),public.qa_id(201),public.qa_id(901),'Passé',now()-interval '1 day',now())$q$,'22023');
SELECT public.qa_assert(jsonb_array_length(public.schoolnet_school_my_live()->'items')=2,'teacher sees own sessions');
SELECT public.schoolnet_school_my_live(NULL,NULL,1) AS page \gset
SELECT public.qa_assert(jsonb_array_length(:'page'::jsonb->'items')=1 AND jsonb_array_length(public.schoolnet_school_my_live(NULL,(:'page'::jsonb->>'nextCursor')::uuid,100)->'items')=1,'bounded pagination');
RESET ROLE;
SELECT public.qa_claim(7);
SET ROLE authenticated;
SELECT public.schoolnet_school_live_schedule(public.qa_id(102),public.qa_id(201),public.qa_id(902),'Cours B',now()+interval '1 day',now()+interval '1 day 1 hour') AS b \gset
SELECT public.qa_denied($q$SELECT public.schoolnet_school_live_cancel(current_setting('qa.e2a')::uuid)$q$,'42501');
RESET ROLE;
SELECT public.qa_claim(5);
SET ROLE authenticated;
SELECT public.qa_assert(jsonb_array_length(public.schoolnet_school_my_live()->'items')=1 AND public.schoolnet_school_my_live()->'items'->0->>'id'=current_setting('qa.e2a'),'student current official class only');
SELECT public.qa_denied($q$SELECT public.schoolnet_school_live_cancel(current_setting('qa.e2a')::uuid)$q$,'42501');
SELECT public.qa_denied($q$SELECT public.schoolnet_school_my_live(public.qa_id(8))$q$,'42501');
RESET ROLE;
SELECT public.qa_claim(6);
SET ROLE authenticated;
SELECT public.qa_assert(jsonb_array_length(public.schoolnet_school_my_live(public.qa_id(8))->'items')=1,'parent authorized child only');
SELECT public.qa_assert(jsonb_array_length(public.schoolnet_school_my_live(public.qa_id(10))->'items')=0,'unactivated no-email child excluded');
SELECT public.qa_assert(jsonb_array_length(public.schoolnet_school_my_live(public.qa_id(5))->'items')=1,'existing parent link respected');
RESET ROLE;
SELECT public.qa_claim(9);
SET ROLE authenticated;
SELECT public.qa_denied($q$SELECT public.schoolnet_school_my_live(public.qa_id(5))$q$,'42501');
RESET ROLE;
DELETE FROM public.parent_links WHERE parent_id=public.qa_id(9) AND student_id=public.qa_id(8);
SELECT public.qa_claim(9);
SET ROLE authenticated;
SELECT public.qa_denied($q$SELECT public.schoolnet_school_my_live(public.qa_id(8))$q$,'42501');
RESET ROLE;
SELECT public.qa_claim(4);
SET ROLE authenticated;
SELECT public.qa_assert(public.schoolnet_school_live_cancel(current_setting('qa.e2a')::uuid)=current_setting('qa.e2a')::uuid,'teacher cancels own session');
SELECT public.qa_assert(public.schoolnet_school_live_cancel(current_setting('qa.e2a')::uuid)=current_setting('qa.e2a')::uuid,'idempotent cancel');
RESET ROLE;
SELECT public.qa_claim(5);
SET ROLE authenticated;
SELECT public.qa_assert(public.schoolnet_school_my_live()->'items'->0->>'status'='cancelled','student sees cancellation');
RESET ROLE;
UPDATE public.schoolnet_school_teacher_subject_assignments SET status='revoked',revoked_at=now() WHERE id=public.qa_id(801);
SELECT public.qa_claim(5);
SET ROLE authenticated;
SELECT public.qa_assert(jsonb_array_length(public.schoolnet_school_my_live()->'items')=0,'revoked teacher assignment removes access immediately');
RESET ROLE;
UPDATE public.schoolnet_school_teacher_subject_assignments SET status='active',revoked_at=NULL WHERE id=public.qa_id(801);
UPDATE public.schoolnet_school_student_class_assignments SET status='revoked',revoked_at=now() WHERE student_id=public.qa_id(5);
SELECT public.qa_claim(5);
SET ROLE authenticated;
SELECT public.qa_assert(jsonb_array_length(public.schoolnet_school_my_live()->'items')=0,'revoked student placement removes access immediately');
RESET ROLE;
SELECT public.qa_claim(4,19);
SET ROLE authenticated;
SELECT public.qa_denied($q$SELECT public.schoolnet_school_my_live()$q$,'42501');
RESET ROLE;
SELECT 'S4E2_LIVE_FOUNDATION_PASS';
