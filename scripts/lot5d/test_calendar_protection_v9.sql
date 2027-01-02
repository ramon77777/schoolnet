-- Synthetic recipe only: every attempted write is rolled back.
BEGIN;
DO $$
BEGIN
 IF current_database() NOT IN ('schoolnet_lot5d_ci','schoolnet_lot5d_calendar_restore_ci') THEN RAISE EXCEPTION 'Disposable DB required'; END IF;
 IF (SELECT count(*) FROM pg_trigger WHERE tgrelid='public.school_years'::regclass
  AND tgname IN ('zz_schoolnet_calendar_guard_v9','zz_schoolnet_calendar_truncate_v9') AND tgenabled='A')<>2 THEN RAISE EXCEPTION 'Always triggers missing'; END IF;
 IF EXISTS(SELECT 1 FROM pg_proc p, LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
 WHERE p.oid IN ('public.admin_set_current_school_year(uuid)'::regprocedure,'schoolnet_private.guard_school_year_calendar_v9()'::regprocedure)
 AND a.grantee<>p.proowner) THEN RAISE EXCEPTION 'Unexpected RPC/trigger ACL'; END IF;
END $$;
-- Try actual admin RLS context; a nonadmin gets no write path either.
SELECT set_config('request.jwt.claim.sub','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',true);
SET LOCAL ROLE authenticated;
DO $$
BEGIN
 IF (SELECT count(*) FROM public.school_years WHERE is_current)<>1 THEN RAISE EXCEPTION 'Admin read broken'; END IF;
 BEGIN PERFORM public.admin_set_current_school_year('20262026-2026-4026-8026-202620262026'); RAISE EXCEPTION 'Legacy RPC accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN UPDATE public.school_years SET is_current=false WHERE is_current; RAISE EXCEPTION 'Deactivation accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN UPDATE public.school_years SET name='fake' WHERE NOT is_current; RAISE EXCEPTION 'Rename accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN UPDATE public.school_years SET starts_on=starts_on+1 WHERE is_current; RAISE EXCEPTION 'Redate accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN INSERT INTO public.school_years(id,name,starts_on,ends_on,is_current) VALUES(gen_random_uuid(),'activation CI','2031-09-01','2032-07-31',true); RAISE EXCEPTION 'Active insert accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN DELETE FROM public.school_years WHERE is_current; RAISE EXCEPTION 'Active delete accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN DELETE FROM public.school_years WHERE NOT is_current; RAISE EXCEPTION 'Inactive delete accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 INSERT INTO public.school_years(id,name,starts_on,ends_on,is_current) VALUES(gen_random_uuid(),'future CI','2031-09-01','2032-07-31',false);
 IF NOT EXISTS(SELECT 1 FROM public.school_years WHERE name='future CI' AND NOT is_current) THEN RAISE EXCEPTION 'Inactive creation/read broken'; END IF;
 BEGIN INSERT INTO public.school_years(id,name,starts_on,ends_on,is_current) VALUES(gen_random_uuid(),'overlap CI','2032-07-31','2033-07-31',false); RAISE EXCEPTION 'Overlapping inclusive dates accepted'; EXCEPTION WHEN exclusion_violation THEN NULL; END;
END $$;
RESET ROLE;
SELECT set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
SET LOCAL ROLE authenticated;
DO $$
BEGIN
 IF (SELECT count(*) FROM public.school_years WHERE is_current)<>1 THEN RAISE EXCEPTION 'Student read broken'; END IF;
 BEGIN INSERT INTO public.school_years(id,name,starts_on,ends_on,is_current) VALUES(gen_random_uuid(),'student CI','2034-09-01','2035-07-31',false); RAISE EXCEPTION 'Student insert accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
SET LOCAL ROLE service_role;
DO $$
BEGIN
 BEGIN UPDATE public.school_years SET is_current=false WHERE is_current; RAISE EXCEPTION 'Service bypass accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM public.admin_set_current_school_year('20262026-2026-4026-8026-202620262026'); RAISE EXCEPTION 'Service RPC accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
SET LOCAL session_replication_role='replica';
SELECT set_config('schoolnet.calendar_install_authorization','reviewed-calendar-lock-v1',true);
DO $$
BEGIN
 BEGIN UPDATE public.school_years SET is_current=false WHERE is_current; RAISE EXCEPTION 'Replica/GUC bypass accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM public.admin_set_current_school_year('20262026-2026-4026-8026-202620262026'); RAISE EXCEPTION 'Owner RPC accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN TRUNCATE public.school_years CASCADE; RAISE EXCEPTION 'Truncate accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
ROLLBACK;
\echo PASS CALENDAR 04 admin/service/owner and replica guards; reads, inactive insert and date exclusion verified
