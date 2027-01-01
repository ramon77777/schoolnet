-- SCHOOLNET V9 — lecture seule. Compare the same query before and after a release.
-- No personal data returned; count + fingerprints only. No migration, no operation.
SELECT
(SELECT count(*) FROM public.student_enrollments) AS enrollments,
(SELECT md5(string_agg(to_jsonb(e)::text,'|' ORDER BY id)) FROM public.student_enrollments e) AS enrollment_fp,
(SELECT count(*) FROM public.student_enrollment_events) AS events,
(SELECT md5(string_agg(to_jsonb(e)::text,'|' ORDER BY id)) FROM public.student_enrollment_events e) AS event_fp,
(SELECT count(*) FROM public.class_students) AS assignments,
(SELECT md5(string_agg(to_jsonb(e)::text,'|' ORDER BY class_id,student_id)) FROM public.class_students e) AS assignment_fp,
(SELECT name FROM public.school_years WHERE is_current) AS active_year,
(SELECT md5(string_agg(to_jsonb(x)::text,'|' ORDER BY to_jsonb(x)::text)) FROM schoolnet_private.r25_operational_years x) AS r25_fp,
(SELECT md5(string_agg(p.oid::regprocedure::text||':'||coalesce(p.proacl::text,'default'),'|' ORDER BY p.oid::regprocedure::text)) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname in ('public','schoolnet_private','schoolnet_student_private') AND p.proname ILIKE '%r25%') AS r25_acl_fp,
to_regprocedure('schoolnet_private.recover_lot5d_release(uuid,uuid,bigint,uuid,uuid,uuid,uuid,uuid,uuid,text,uuid,date)') IS NOT NULL AS recovery_rpc_installed,
to_regclass('public.school_year_rollover_decisions') IS NOT NULL AS rollover_installed;
