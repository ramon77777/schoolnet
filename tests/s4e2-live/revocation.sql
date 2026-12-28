\set ON_ERROR_STOP on
SELECT public.qa_assert(NOT has_table_privilege('authenticated','schoolnet_private.s4e2_live_admissions','SELECT')
 AND NOT has_table_privilege('service_role','schoolnet_private.s4e2_live_retired_rooms','UPDATE'),'ledger and retirement storage closed');
SELECT public.qa_assert(NOT has_function_privilege('authenticated','public.schoolnet_school_live_reconcile_claim(integer)','EXECUTE')
 AND NOT has_function_privilege('anon','public.schoolnet_school_live_admit(uuid,integer,timestamptz)','EXECUTE'),'worker exclusively service role');
SELECT public.qa_claim(4);
SET ROLE authenticated;
SELECT public.schoolnet_school_live_schedule(public.qa_id(101),public.qa_id(201),public.qa_id(901),'Recette C',now()+interval '5 minutes',now()+interval '1 hour') AS sess \gset
SELECT set_config('qa.e2c',:'sess',false);
SELECT public.qa_denied($q$SELECT public.schoolnet_school_live_admit(current_setting('qa.e2c')::uuid)$q$,'P0001');
RESET ROLE;
SELECT public.qa_assert((SELECT count(*)=2 FROM public.notifications WHERE related_id=current_setting('qa.e2c')::uuid AND event_key='schoolnet_v2_live:scheduled'),'two eligible recipients only');
SELECT public.qa_assert((SELECT count(*)=2 FROM public.notifications WHERE related_id=current_setting('qa.e2c')::uuid AND user_id IN(public.qa_id(5),public.qa_id(6)) AND action_url LIKE '%context=school'),'student and linked parent only');
SET ROLE service_role;
SELECT public.qa_assert(public.schoolnet_school_live_reconcile_claim(10)='[]'::jsonb,'initial worker no work');
SELECT public.qa_assert(public.schoolnet_school_live_reconcile_heartbeat(true),'healthy worker enables admissions');
RESET ROLE;
SELECT public.qa_claim(4);
SET ROLE authenticated;
SELECT public.schoolnet_school_live_admit(current_setting('qa.e2c')::uuid) AS teacher \gset
SELECT public.qa_assert(:'teacher'::jsonb->>'providerUserId'=public.qa_id(14)::text AND (:'teacher'::jsonb->>'generation')::int=1
 AND (:'teacher'::jsonb->>'expiresAt')::timestamptz<=clock_timestamp()+interval '10 minutes','teacher gets session-bound finite lease');
SELECT public.qa_assert(public.schoolnet_school_live_admit(current_setting('qa.e2c')::uuid,1,(:'teacher'::jsonb->>'expiresAt')::timestamptz)->>'status'='live','teacher confirms only after reservation');
RESET ROLE;
SELECT public.qa_claim(5);
SET ROLE authenticated;
SELECT public.schoolnet_school_live_admit(current_setting('qa.e2c')::uuid) AS pupil \gset
SELECT public.qa_assert(:'pupil'::jsonb->>'providerUserId'=public.qa_id(15)::text,'distinct provider identity');
SELECT public.qa_assert(public.schoolnet_school_live_check(current_setting('qa.e2c')::uuid,1),'official active access check');
RESET ROLE;
SELECT public.qa_claim(6);
SET ROLE authenticated;
SELECT public.qa_denied($q$SELECT public.schoolnet_school_live_admit(current_setting('qa.e2c')::uuid)$q$,'42501');
RESET ROLE;
UPDATE public.schoolnet_school_student_class_assignments SET status='revoked',revoked_at=now() WHERE student_id=public.qa_id(5);
SET ROLE service_role;
SELECT public.schoolnet_school_live_reconcile_claim(10) AS jobs \gset
SELECT public.qa_assert(jsonb_array_length(:'jobs'::jsonb)=1 AND (:'jobs'::jsonb->0->>'generation')::int=1
 AND jsonb_array_length(:'jobs'::jsonb->0->'userIds')=2,'revocation retires shared old room and both credentials');
SELECT set_config('qa.claim',:'jobs'::jsonb->0->>'claimId',false);
SELECT public.qa_assert(NOT public.schoolnet_school_live_reconcile_heartbeat(true),'pending unverified room blocks worker heartbeat');
SELECT public.qa_assert(NOT public.schoolnet_school_live_reconcile_result(current_setting('qa.e2c')::uuid,1,gen_random_uuid(),true),'stale claim cannot acknowledge');
SELECT public.qa_assert(public.schoolnet_school_live_reconcile_result(current_setting('qa.e2c')::uuid,1,current_setting('qa.claim')::uuid,false),'provider failure recorded without closure');
RESET ROLE;
SELECT public.qa_assert((SELECT room_generation=2 AND started_at IS NULL FROM schoolnet_private.s4e2_live_sessions WHERE id=current_setting('qa.e2c')::uuid),'room generation rotated and waits for teacher');
SELECT public.qa_assert((SELECT closed_at IS NULL AND provider_absent_at IS NULL FROM schoolnet_private.s4e2_live_retired_rooms WHERE session_id=current_setting('qa.e2c')::uuid AND generation=1),'failure never reported as closed');
SELECT public.qa_claim(4);
SET ROLE authenticated;
SELECT public.qa_denied($q$SELECT public.schoolnet_school_live_admit(current_setting('qa.e2c')::uuid)$q$,'P0001');
RESET ROLE;
UPDATE schoolnet_private.s4e2_live_retired_rooms SET next_attempt_at=now()-interval '1 second' WHERE session_id=current_setting('qa.e2c')::uuid;
SET ROLE service_role;
SELECT public.schoolnet_school_live_reconcile_claim(10) AS retry \gset
SELECT public.qa_assert(public.schoolnet_school_live_reconcile_result(current_setting('qa.e2c')::uuid,1,(:'retry'::jsonb->0->>'claimId')::uuid,true),'first provider absence observed');
RESET ROLE;
SELECT public.qa_assert((SELECT closed_at IS NULL AND provider_absent_at IS NOT NULL FROM schoolnet_private.s4e2_live_retired_rooms WHERE session_id=current_setting('qa.e2c')::uuid AND generation=1),'second absence is mandatory');
UPDATE schoolnet_private.s4e2_live_retired_rooms SET next_attempt_at=now()-interval '1 second',retired_at=now()-interval '2 minutes' WHERE session_id=current_setting('qa.e2c')::uuid;
SET ROLE service_role;
SELECT public.schoolnet_school_live_reconcile_claim(10) AS retry2 \gset
SELECT public.qa_assert(public.schoolnet_school_live_reconcile_result(current_setting('qa.e2c')::uuid,1,(:'retry2'::jsonb->0->>'claimId')::uuid,true),'second provider absence accepted');
SELECT public.qa_assert(public.schoolnet_school_live_reconcile_heartbeat(true),'worker healthy again');
RESET ROLE;
SELECT public.qa_assert((SELECT closed_at IS NOT NULL FROM schoolnet_private.s4e2_live_retired_rooms WHERE session_id=current_setting('qa.e2c')::uuid AND generation=1),'verified room retired permanently');
SELECT public.qa_claim(4);
SET ROLE authenticated;
SELECT public.schoolnet_school_live_admit(current_setting('qa.e2c')::uuid) AS second \gset
SELECT public.qa_assert((:'second'::jsonb->>'generation')::int=2,'new never-reused room generation');
SELECT public.qa_denied($q$SELECT public.schoolnet_school_live_admit(current_setting('qa.e2c')::uuid,1,now()+interval '1 minute')$q$,'P0001');
SELECT public.qa_assert(public.schoolnet_school_live_admit(current_setting('qa.e2c')::uuid,2,(:'second'::jsonb->>'expiresAt')::timestamptz)->>'status'='live','authorized teacher reopens same lesson');
SELECT public.qa_assert(NOT public.schoolnet_school_live_check(current_setting('qa.e2c')::uuid,1),'old generation revalidation denied');
RESET ROLE;
SELECT public.qa_claim(5);
SET ROLE authenticated;
SELECT public.qa_denied($q$SELECT public.schoolnet_school_live_admit(current_setting('qa.e2c')::uuid)$q$,'42501');
RESET ROLE;
UPDATE public.schoolnet_school_student_class_assignments SET status='active',revoked_at=NULL WHERE student_id=public.qa_id(5);
SELECT public.qa_claim(4);
SET ROLE authenticated;
SELECT public.schoolnet_school_live_cancel(current_setting('qa.e2c')::uuid);
SELECT public.schoolnet_school_live_cancel(current_setting('qa.e2c')::uuid);
RESET ROLE;
SELECT public.qa_assert((SELECT count(*)=2 FROM public.notifications WHERE related_id=current_setting('qa.e2c')::uuid AND event_key='schoolnet_v2_live:cancelled'),'cancellation notices deduplicated and scoped');
SET ROLE service_role;
SELECT public.schoolnet_school_live_reconcile_claim(10) AS cancelled \gset
SELECT public.qa_assert(jsonb_array_length(:'cancelled'::jsonb)=1 AND (:'cancelled'::jsonb->0->>'generation')::int=2,'cancelled active room automatically queued');
RESET ROLE;
SELECT 'S4E2_LIVE_REVOCATION_PASS';
