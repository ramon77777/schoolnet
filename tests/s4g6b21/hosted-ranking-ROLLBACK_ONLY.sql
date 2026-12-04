-- ROLLBACK ONLY. No new pupils/grades inserted in hosted database.
DO $qa$
DECLARE rows jsonb; r jsonb; i integer; uid uuid; denied boolean;
 a uuid:='815e981c-b28a-4007-8f1a-7c5d53b7923e';p uuid:='1908827c-7349-442c-9ff8-8ff33835636e';c uuid:='87c9efab-0a3d-4926-b713-cea0e35c0e32';st uuid:='3610b265-040c-48b8-8a52-15da7d2185be';
 u uuid:='616cd60a-5d06-4451-8e85-9fcc583f2774';t uuid:='d93e36b4-c161-4855-a825-8978ecd7b744';parent_user uuid;
BEGIN
 SELECT jsonb_agg(jsonb_build_object('studentId',('00000000-0000-4000-8000-'||lpad(v.i::text,12,'0'))::uuid,
 'state','ready','averageOn20',v.g,'subjects',jsonb_build_array(
 jsonb_build_object('subjectId','00000000-0000-4000-8000-000000000101','state','ready','averageOn20',v.s1),
 jsonb_build_object('subjectId','00000000-0000-4000-8000-000000000102','state','ready','averageOn20',v.s2))) ORDER BY v.i)
 INTO rows FROM (VALUES(1,17.50,19,16),(2,16.254,14,18),(3,16.251,14,18),(4,15.80,15,16.6),(5,0,0,0)) v(i,g,s1,s2);
 FOR i IN 1..5 LOOP
  uid:=('00000000-0000-4000-8000-'||lpad(i::text,12,'0'))::uuid;
  r:=schoolnet_private.s4g6b21_rank(rows,uid);
  IF (r->>'rank')::int<>(ARRAY[1,2,2,4,5])[i] OR (r->>'tied')::boolean<>(i IN (2,3))
  OR (r->>'classAverage')::numeric<>13.16 OR (r->>'classMin')::numeric<>0 OR (r->>'classMax')::numeric<>17.50
  OR (r->'subjects'->0->>'rank')::int<>(ARRAY[1,3,3,2,5])[i]
  OR (r->'subjects'->1->>'rank')::int<>(ARRAY[4,1,1,3,5])[i]
  THEN RAISE EXCEPTION 'QA_RANK % %',i,r;END IF;
 END LOOP;
 r:=schoolnet_private.s4g6b21_rank(jsonb_set(rows,'{4,state}','"incomplete"'),(rows->0->>'studentId')::uuid);
 IF r->>'state'<>'incomplete' OR r->'rank'<>'null'::jsonb OR r->'classAverage'<>'null'::jsonb OR r->'subjects'<>'[]'::jsonb OR (r->>'readyCount')::int<>4 THEN RAISE EXCEPTION 'QA_INCOMPLETE';END IF;
 denied:=false;BEGIN PERFORM schoolnet_private.s4g6b21_rank(rows||jsonb_build_array(rows->0),(rows->0->>'studentId')::uuid);EXCEPTION WHEN invalid_parameter_value THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_DUPLICATE';END IF;
 denied:=false;BEGIN PERFORM schoolnet_private.s4g6b21_rank(jsonb_set(rows,'{0,subjects,0,averageOn20}','21'),(rows->0->>'studentId')::uuid);EXCEPTION WHEN invalid_parameter_value THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_INVALID_SCORE';END IF;
 IF has_function_privilege('authenticated','schoolnet_private.s4g6b21_rank(jsonb,uuid)','EXECUTE')
 OR has_function_privilege('anon','public.schoolnet_bulletin_v2_pilot_ranking(uuid,uuid,uuid,uuid)','EXECUTE')
 OR has_function_privilege('service_role','public.schoolnet_bulletin_v2_pilot_ranking(uuid,uuid,uuid,uuid)','EXECUTE')
 THEN RAISE EXCEPTION 'QA_PRIVILEGES';END IF;
 SELECT id INTO STRICT parent_user FROM public.profiles WHERE role::text='parent' LIMIT 1;
 PERFORM set_config('request.jwt.claim.sub',u::text,true);EXECUTE 'SET LOCAL ROLE authenticated';
 r:=public.schoolnet_bulletin_v2_pilot_ranking(a,p,c,st);
 IF r->>'state'<>'ready' OR (r->>'rank')::int<>1 OR (r->>'studentCount')::int<>1
 OR (r->>'classAverage')::numeric<>20 OR jsonb_array_length(r->'subjects')<>2
 OR EXISTS(SELECT 1 FROM jsonb_array_elements(r->'subjects') s WHERE (s->>'rank')::int<>1)
 OR r ? 'rows' OR r ? 'students' OR r ? 'cohort' THEN RAISE EXCEPTION 'QA_REAL_PILOT %',r;END IF;
 PERFORM set_config('request.jwt.claim.sub',t::text,true);
 IF public.schoolnet_bulletin_v2_pilot_ranking(a,p,c,st) IS DISTINCT FROM r THEN RAISE EXCEPTION 'QA_PRINCIPAL';END IF;
 PERFORM set_config('request.jwt.claim.sub',parent_user::text,true);
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_ranking(a,p,c,st);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_PARENT';END IF;
 PERFORM set_config('request.jwt.claim.sub',u::text,true);
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_ranking(a,'d8eb5e25-7fa8-4ab3-a76d-90409963c6fa',c,st);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_OUTSIDE_PERIOD';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_ranking(a,p,c,gen_random_uuid());EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_OUTSIDE_STUDENT';END IF;
 EXECUTE 'RESET ROLE';
 IF to_regclass('schoolnet_private.school_bulletin_v2_publications') IS NOT NULL THEN RAISE EXCEPTION 'QA_PUBLICATION';END IF;
END $qa$;
SELECT 'PASS' AS ranks_ties_zero,'PASS' AS incomplete_and_invalid,'PASS' AS real_pilot_ranks,'PASS' AS scope_and_permissions;
ROLLBACK;
