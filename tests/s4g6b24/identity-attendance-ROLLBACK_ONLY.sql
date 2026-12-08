-- ROLLBACK ONLY: after candidate installed in an authorized rollback transaction or isolated schema.
DO $qa$
DECLARE a uuid:='815e981c-b28a-4007-8f1a-7c5d53b7923e';p uuid:='1908827c-7349-442c-9ff8-8ff33835636e';c uuid:='87c9efab-0a3d-4926-b713-cea0e35c0e32';st uuid:='3610b265-040c-48b8-8a52-15da7d2185be';
 principal uuid:='d93e36b4-c161-4855-a825-8978ecd7b744';admin_actor uuid:='616cd60a-5d06-4451-8e85-9fcc583f2774'; actor uuid; sess uuid; claims jsonb; r jsonb; denied boolean;
BEGIN
 IF has_function_privilege('anon','public.schoolnet_bulletin_v2_pilot_identity_attendance(uuid,uuid,uuid,uuid)','EXECUTE') OR has_function_privilege('service_role','schoolnet_private.s4g6b24_read(uuid,uuid,uuid,uuid)','EXECUTE') THEN RAISE EXCEPTION 'QA_PRIVILEGES';END IF;
 FOREACH actor IN ARRAY ARRAY[principal,admin_actor] LOOP
  SELECT id INTO STRICT sess FROM auth.sessions WHERE user_id=actor AND (not_after IS NULL OR not_after>now()) ORDER BY created_at DESC LIMIT 1;
  claims:=jsonb_build_object('sub',actor,'role','authenticated','session_id',sess,'exp',floor(extract(epoch FROM now()+interval '15 min'))::bigint);
  PERFORM set_config('request.jwt.claim.sub',actor::text,true);PERFORM set_config('request.jwt.claims',claims::text,true);EXECUTE 'SET LOCAL ROLE authenticated';
  r:=public.schoolnet_bulletin_v2_pilot_identity_attendance(a,p,c,st);
  IF r->>'studentId' IS DISTINCT FROM st::text OR r->'previewOnly' IS DISTINCT FROM 'true'::jsonb OR r->'attendance'->>'state' IS DISTINCT FROM 'no_sessions'
  OR r->'attendance'->'late' IS DISTINCT FROM 'null'::jsonb OR r->'identity'->'nationalMatricule' IS DISTINCT FROM 'null'::jsonb OR r->'identity' ? 'avatarUrl' THEN RAISE EXCEPTION 'QA_RESULT';END IF;
  denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_identity_attendance(a,p,c,gen_random_uuid());EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
  IF NOT denied THEN RAISE EXCEPTION 'QA_OTHER_STUDENT';END IF;
  PERFORM set_config('request.jwt.claims',(claims||jsonb_build_object('session_id',gen_random_uuid()))::text,true);
  denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_identity_attendance(a,p,c,st);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
  IF NOT denied THEN RAISE EXCEPTION 'QA_SESSION';END IF;
  EXECUTE 'RESET ROLE';
 END LOOP;
 SELECT id INTO STRICT actor FROM public.profiles WHERE role::text='parent' LIMIT 1;
 PERFORM set_config('request.jwt.claim.sub',actor::text,true);PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated')::text,true);EXECUTE 'SET LOCAL ROLE authenticated';
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_identity_attendance(a,p,c,st);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_PARENT';END IF;
 EXECUTE 'RESET ROLE';
 RAISE NOTICE 'B2.4 pilot role/session/absence-data QA PASS';
END $qa$;
