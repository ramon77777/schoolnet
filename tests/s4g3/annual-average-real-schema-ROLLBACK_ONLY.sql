DO $qa$
DECLARE a uuid;b uuid;c uuid;y uuid;u uuid;t uuid;student uuid;v jsonb;denied boolean;
BEGIN
 IF schoolnet_private.s4g3_annual_weighted_average(10,12,16) IS DISTINCT FROM 13.20::numeric
 OR schoolnet_private.s4g3_annual_weighted_average(0,20,10) IS DISTINCT FROM 12::numeric
 OR schoolnet_private.s4g3_annual_weighted_average(10.11,12.22,14.34) IS DISTINCT FROM 12.65::numeric
 OR schoolnet_private.s4g3_annual_weighted_average(20,NULL,20) IS NOT NULL
 OR schoolnet_private.s4g3_annual_weighted_average(20,21,20) IS NOT NULL
 OR schoolnet_private.s4g3_annual_weighted_average(20,20,20) IS DISTINCT FROM 20::numeric
 OR schoolnet_private.s4g3_annual_weighted_average(0,0,0) IS DISTINCT FROM 0::numeric
 THEN RAISE EXCEPTION 'QA_ANNUAL_MATH'; END IF;
 IF has_function_privilege('anon','public.schoolnet_school_annual_general_preview(uuid,uuid,uuid)','EXECUTE')
 THEN RAISE EXCEPTION 'QA_ANON'; END IF;
 SELECT cl.school_id,cl.id,cl.school_year_id INTO STRICT a,c,y FROM public.classes cl
 JOIN public.schoolnet_schools s ON s.id=cl.school_id JOIN public.school_years yr ON yr.id=cl.school_year_id
 WHERE s.code='SCH-000001' AND cl.name='6e A' AND cl.learning_context='school' AND yr.name='2026-2027';
 SELECT id INTO STRICT b FROM public.schoolnet_schools WHERE id<>a LIMIT 1;
 SELECT user_id INTO STRICT u FROM public.schoolnet_school_memberships WHERE school_id=a AND member_role='school_admin' AND status='active' AND revoked_at IS NULL;
 SELECT user_id INTO STRICT t FROM public.schoolnet_school_memberships WHERE school_id=a AND member_role='teacher' AND status='active' AND revoked_at IS NULL;
 SELECT student_id INTO STRICT student FROM public.schoolnet_school_student_class_assignments WHERE class_id=c AND status='active' AND revoked_at IS NULL;
 PERFORM set_config('request.jwt.claim.sub',u::text,true); EXECUTE 'SET LOCAL ROLE authenticated';
 v:=public.schoolnet_school_annual_general_preview(a,y,c);
 IF v->>'state' IS DISTINCT FROM 'preview' OR jsonb_array_length(v->'periods')<>3
 OR v->'periods'->0->>'state' IS DISTINCT FROM 'preview'
 OR v->'periods'->1->>'state' IS DISTINCT FROM 'not_configured'
 OR v->'periods'->2->>'state' IS DISTINCT FROM 'missing'
 OR jsonb_array_length(v->'students')<>1
 OR v->'students'->0->>'studentId' IS DISTINCT FROM student::text
 OR (v->'students'->0->>'t1')::numeric IS DISTINCT FROM 20::numeric
 OR v->'students'->0->'t2' IS DISTINCT FROM 'null'::jsonb
 OR v->'students'->0->'t3' IS DISTINCT FROM 'null'::jsonb
 OR v->'students'->0->'averageOn20' IS DISTINCT FROM 'null'::jsonb
 OR v->'students'->0->>'state' IS DISTINCT FROM 'incomplete'
 THEN RAISE EXCEPTION 'QA_ACTUAL_PREVIEW: %', v - 'students'; END IF;
 denied:=false;
 BEGIN PERFORM public.schoolnet_school_annual_general_preview(b,y,c); EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_FOREIGN_SCHOOL'; END IF;
 denied:=false;
 BEGIN PERFORM public.schoolnet_school_annual_general_preview(a,gen_random_uuid(),c); EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_WRONG_YEAR'; END IF;
 PERFORM set_config('request.jwt.claim.sub',t::text,true);
 denied:=false;
 BEGIN PERFORM public.schoolnet_school_annual_general_preview(a,y,c); EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_TEACHER'; END IF;
 PERFORM set_config('request.jwt.claim.sub',student::text,true);
 denied:=false;
 BEGIN PERFORM public.schoolnet_school_annual_general_preview(a,y,c); EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_STUDENT'; END IF;
 EXECUTE 'RESET ROLE';
END $qa$;
SELECT 'PASS' AS weighted_formula_and_rounding,'PASS' AS real_incomplete_terms,'PASS' AS school_and_year_scope,'PASS' AS role_denials;
ROLLBACK;
