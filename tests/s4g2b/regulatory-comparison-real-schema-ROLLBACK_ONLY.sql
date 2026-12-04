DO $qa$
DECLARE a uuid;b uuid;c uuid;yr uuid;per uuid;lev bigint;admin_user uuid;u uuid;t uuid;outsider uuid;student uuid;math uuid;fr uuid;
 v uuid;wrong_v uuid;pr uuid;wrong_pr uuid;payload jsonb;denied boolean; before_values text;
BEGIN
 SELECT cl.school_id,cl.id,cl.school_year_id,cl.level_id INTO STRICT a,c,yr,lev FROM public.classes cl
 JOIN public.schoolnet_schools s ON s.id=cl.school_id JOIN public.school_years y ON y.id=cl.school_year_id
 WHERE s.code='SCH-000001' AND cl.name='6e A' AND cl.learning_context='school' AND y.name='2026-2027';
 SELECT id INTO STRICT b FROM public.schoolnet_schools WHERE id<>a LIMIT 1;
 SELECT id INTO STRICT admin_user FROM public.profiles WHERE role::text='admin' LIMIT 1;
 SELECT user_id INTO STRICT u FROM public.schoolnet_school_memberships WHERE school_id=a AND member_role='school_admin' AND status='active' AND revoked_at IS NULL;
 SELECT user_id INTO STRICT t FROM public.schoolnet_school_memberships WHERE school_id=a AND member_role='teacher' AND status='active' AND revoked_at IS NULL;
 SELECT id INTO STRICT outsider FROM public.profiles WHERE role::text='teacher' AND id<>t LIMIT 1;
 SELECT id INTO STRICT student FROM public.profiles WHERE role::text='student' LIMIT 1;
 SELECT id INTO STRICT per FROM schoolnet_private.school_grading_periods WHERE school_id=a AND school_year_id=yr AND code='T1' AND NOT is_locked;
 SELECT id INTO STRICT math FROM public.academic_subjects WHERE code='MATH' AND school_id IS NULL AND is_active;
 SELECT id INTO STRICT fr FROM public.academic_subjects WHERE code='MAT-00006' AND school_id IS NULL AND is_active;
 SELECT md5(jsonb_agg(to_jsonb(x) ORDER BY x.period_id,x.class_id,x.subject_id)::text) INTO before_values FROM schoolnet_private.school_period_subject_coefficients x;
 IF has_function_privilege('anon','public.schoolnet_regulatory_coefficient_comparison(uuid,uuid)','EXECUTE')
 OR has_table_privilege('authenticated','schoolnet_private.regulatory_coefficient_rules','SELECT')
 OR has_table_privilege('authenticated','schoolnet_private.regulatory_coefficient_versions','INSERT')
 OR has_table_privilege('authenticated','schoolnet_private.regulatory_coefficient_bindings','INSERT')
 THEN RAISE EXCEPTION 'QA_DIRECT_ACCESS'; END IF;
 PERFORM set_config('request.jwt.claim.sub',u::text,true); EXECUTE 'SET LOCAL ROLE authenticated';
 payload:=public.schoolnet_regulatory_coefficient_comparison(a,per);
 IF payload->'previewOnly' IS DISTINCT FROM 'true'::jsonb OR jsonb_array_length(payload->'rows')<>2
 OR EXISTS(SELECT 1 FROM jsonb_array_elements(payload->'rows') r WHERE r->>'status'<>'unbound' OR r->'referenceCoefficient'<>'null'::jsonb)
 THEN RAISE EXCEPTION 'QA_UNBOUND'; END IF;
 denied:=false;
 BEGIN PERFORM public.schoolnet_regulatory_coefficient_comparison(b,per); EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_OTHER_SCHOOL'; END IF;
 PERFORM set_config('request.jwt.claim.sub',student::text,true);
 denied:=false;
 BEGIN PERFORM public.schoolnet_regulatory_coefficient_comparison(a,per); EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_STUDENT'; END IF;
 PERFORM set_config('request.jwt.claim.sub',outsider::text,true);
 denied:=false;
 BEGIN PERFORM public.schoolnet_regulatory_coefficient_comparison(a,per); EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_OTHER_TEACHER'; END IF;
 EXECUTE 'RESET ROLE';
 -- Fictitious QA-only numbers and source, never a national reference. ROLLBACK at end.
 INSERT INTO schoolnet_private.regulatory_coefficient_versions(school_year_id,programme_code,version,source_reference,source_url,source_date,source_sha256)
 VALUES(yr,'QA_FICTITIOUS_ONLY',1,'Specimen fictif test SQL','https://example.invalid/specimen',DATE '2026-12-01',repeat('a',64)) RETURNING id INTO v;
 INSERT INTO schoolnet_private.regulatory_coefficient_profiles(version_id,cycle_code,level_id,series_code)
 VALUES(v,'SECONDARY_1',lev,'NONE') RETURNING id INTO pr;
 INSERT INTO schoolnet_private.regulatory_coefficient_rules VALUES(pr,math,3,'Fictitious test row');
 denied:=false;
 BEGIN INSERT INTO schoolnet_private.regulatory_coefficient_bindings(class_id,period_id,profile_id,bound_by,reason) VALUES(c,per,pr,admin_user,'QA draft denied');
 EXCEPTION WHEN check_violation THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_DRAFT_BOUND'; END IF;
 UPDATE schoolnet_private.regulatory_coefficient_versions SET state='validated',validated_by=admin_user,validated_at=now(),validation_note='Fictitious QA only' WHERE id=v;
 denied:=false;
 BEGIN UPDATE schoolnet_private.regulatory_coefficient_rules SET coefficient=4 WHERE profile_id=pr AND subject_id=math;
 EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_IMMUTABILITY'; END IF;
 -- A validated version from another school year cannot be selected.
 INSERT INTO schoolnet_private.regulatory_coefficient_versions(school_year_id,programme_code,version,source_reference,source_url,source_date,source_sha256)
 SELECT id,'QA_FICTITIOUS_ONLY',1,'Specimen fictif test SQL','https://example.invalid/specimen',DATE '2026-12-01',repeat('b',64)
 FROM public.school_years WHERE id<>yr LIMIT 1 RETURNING id INTO wrong_v;
 INSERT INTO schoolnet_private.regulatory_coefficient_profiles(version_id,cycle_code,level_id,series_code) VALUES(wrong_v,'SECONDARY_1',lev,'NONE') RETURNING id INTO wrong_pr;
 INSERT INTO schoolnet_private.regulatory_coefficient_rules VALUES(wrong_pr,math,4,'Fictitious wrong year');
 UPDATE schoolnet_private.regulatory_coefficient_versions SET state='validated',validated_by=admin_user,validated_at=now(),validation_note='Fictitious QA only' WHERE id=wrong_v;
 denied:=false;
 BEGIN INSERT INTO schoolnet_private.regulatory_coefficient_bindings(class_id,period_id,profile_id,bound_by,reason) VALUES(c,per,wrong_pr,admin_user,'QA wrong year');
 EXCEPTION WHEN check_violation THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_WRONG_YEAR'; END IF;
 INSERT INTO schoolnet_private.regulatory_coefficient_bindings(class_id,period_id,profile_id,bound_by,reason) VALUES(c,per,pr,admin_user,'Fictitious QA only');
 PERFORM set_config('request.jwt.claim.sub',t::text,true); EXECUTE 'SET LOCAL ROLE authenticated';
 payload:=public.schoolnet_regulatory_coefficient_comparison(a,per);
 IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(payload->'rows') r WHERE r->>'subjectId'=math::text
 AND r->>'status'='different' AND (r->>'referenceCoefficient')::numeric=3 AND (r->>'savedCoefficient')::numeric=2)
 OR NOT EXISTS(SELECT 1 FROM jsonb_array_elements(payload->'rows') r WHERE r->>'subjectId'=fr::text AND r->>'status'='missing_rule' AND r->'referenceCoefficient'='null'::jsonb)
 THEN RAISE EXCEPTION 'QA_COMPARISON'; END IF;
 EXECUTE 'RESET ROLE';
 UPDATE public.schoolnet_school_teacher_subject_assignments SET status='revoked',revoked_at=now() WHERE school_id=a AND class_id=c AND teacher_id=t AND subject_id=math AND status='active';
 EXECUTE 'SET LOCAL ROLE authenticated';
 payload:=public.schoolnet_regulatory_coefficient_comparison(a,per);
 IF jsonb_array_length(payload->'rows')<>1 OR payload->'rows'->0->>'subjectId'<>fr::text THEN RAISE EXCEPTION 'QA_SUBJECT_REVOCATION'; END IF;
 EXECUTE 'RESET ROLE';
 IF before_values IS DISTINCT FROM (SELECT md5(jsonb_agg(to_jsonb(x) ORDER BY x.period_id,x.class_id,x.subject_id)::text) FROM schoolnet_private.school_period_subject_coefficients x)
 THEN RAISE EXCEPTION 'QA_VALUES_CHANGED'; END IF;
END $qa$;
SELECT 'PASS' AS authorized_scope,'PASS' AS no_unverified_fallback,'PASS' AS validated_immutable,'PASS' AS wrong_year_rejected,'PASS' AS comparison_and_revocation,'PASS' AS existing_coefficients_unchanged;
ROLLBACK;
