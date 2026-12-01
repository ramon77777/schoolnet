DO $qa$
DECLARE a uuid;b uuid;u uuid;t uuid;other_teacher uuid;student uuid;p uuid;c uuid;yr uuid;e uuid;
 old schoolnet_private.school_official_assessment_coefficients%ROWTYPE;
 v jsonb;before_scores text;after_scores text;events_before bigint;n bigint;denied boolean;
BEGIN
 SELECT cl.school_id,cl.id,cl.school_year_id INTO STRICT a,c,yr FROM public.classes cl
 JOIN public.schoolnet_schools s ON s.id=cl.school_id JOIN public.school_years y ON y.id=cl.school_year_id
 WHERE s.code='SCH-000001' AND s.name='Collège Test Code Auto' AND cl.name='6e A' AND cl.learning_context='school' AND y.name='2026-2027';
 SELECT id INTO STRICT b FROM public.schoolnet_schools WHERE id<>a LIMIT 1;
 SELECT m.user_id INTO STRICT u FROM public.schoolnet_school_memberships m JOIN public.profiles p ON p.id=m.user_id
 WHERE m.school_id=a AND m.member_role='school_admin' AND m.status='active' AND m.revoked_at IS NULL AND p.role::text='school_admin';
 SELECT gp.id INTO STRICT p FROM schoolnet_private.school_grading_periods gp WHERE gp.school_id=a AND gp.school_year_id=yr AND gp.code='T1' AND NOT gp.is_locked;
 SELECT l.teacher_id,al.assessment_id INTO STRICT t,e FROM schoolnet_private.school_course_links l
 JOIN schoolnet_private.school_assessment_links al ON al.school_course_link_id=l.id
 JOIN public.academic_subjects s ON s.id=l.subject_id
 WHERE l.class_id=c AND l.school_id=a AND l.status='active' AND l.revoked_at IS NULL AND al.status='active' AND al.revoked_at IS NULL AND s.code='MATH';
 SELECT id INTO STRICT other_teacher FROM public.profiles WHERE role::text='teacher' AND id<>t LIMIT 1;
 SELECT student_id INTO STRICT student FROM public.schoolnet_school_student_class_assignments WHERE class_id=c AND school_id=a AND status='active' AND revoked_at IS NULL;
 SELECT * INTO STRICT old FROM schoolnet_private.school_official_assessment_coefficients WHERE assessment_id=e AND period_id=p;
 SELECT md5(COALESCE(jsonb_agg(to_jsonb(s) ORDER BY s.id)::text,'[]')) INTO before_scores FROM public.assessment_submissions s;
 SELECT count(*) INTO events_before FROM schoolnet_private.school_teacher_coefficient_events;
 IF has_function_privilege('authenticated','public.schoolnet_school_set_assessment_coefficient(uuid,uuid,uuid,numeric,boolean)','EXECUTE')
 OR has_function_privilege('authenticated','schoolnet_private.school_set_assessment_coefficient(uuid,uuid,uuid,numeric,boolean)','EXECUTE')
 OR has_function_privilege('anon','public.schoolnet_teacher_set_assessment_coefficient(uuid,uuid,uuid,numeric,boolean)','EXECUTE')
 THEN RAISE EXCEPTION 'QA_GRANTS'; END IF;
 PERFORM set_config('request.headers','{"origin":"https://schoolnet-snowy.vercel.app"}',true);
 PERFORM set_config('request.jwt.claim.sub',u::text,true);
 EXECUTE 'SET LOCAL ROLE authenticated';
 v:=public.schoolnet_school_grading_configuration(a);
 IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(v->'assessments') x WHERE x->>'assessmentId'=e::text AND (x->>'coefficient')::numeric=old.coefficient) THEN RAISE EXCEPTION 'QA_ADMIN_READ'; END IF;
 denied:=false;
 BEGIN PERFORM public.schoolnet_school_set_assessment_coefficient(a,p,e,2,false); EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_ADMIN_WRITE'; END IF;
 denied:=false;
 BEGIN PERFORM schoolnet_private.school_set_assessment_coefficient(a,p,e,2,false); EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_PRIVATE_WRITE'; END IF;
 denied:=false;
 BEGIN PERFORM public.schoolnet_teacher_set_assessment_coefficient(a,p,e,2,false); EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_ADMIN_TEACHER_RPC'; END IF;
 PERFORM set_config('request.jwt.claim.sub',other_teacher::text,true);
 denied:=false;
 BEGIN PERFORM public.schoolnet_teacher_set_assessment_coefficient(a,p,e,2,false); EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_OTHER_TEACHER'; END IF;
 PERFORM set_config('request.jwt.claim.sub',student::text,true);
 denied:=false;
 BEGIN PERFORM public.schoolnet_teacher_set_assessment_coefficient(a,p,e,2,false); EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_STUDENT'; END IF;
 PERFORM set_config('request.jwt.claim.sub',t::text,true);
 PERFORM set_config('request.headers','{"origin":"http://localhost:5173"}',true);
 v:=public.schoolnet_teacher_coefficient_settings(a);
 IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(v->'assessments') x WHERE x->>'assessmentId'=e::text) THEN RAISE EXCEPTION 'QA_OWNER_READ'; END IF;
 denied:=false;
 BEGIN PERFORM public.schoolnet_teacher_set_assessment_coefficient(b,p,e,2,false); EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_FOREIGN_SCHOOL'; END IF;
 IF NOT public.schoolnet_teacher_set_assessment_coefficient(a,p,e,2,NOT old.include_in_average) THEN RAISE EXCEPTION 'QA_OWNER_WRITE'; END IF;
 EXECUTE 'RESET ROLE';
 IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_official_assessment_coefficients WHERE assessment_id=e AND period_id=p AND coefficient=2 AND include_in_average<>old.include_in_average AND updated_by=t)
 THEN RAISE EXCEPTION 'QA_VALUE'; END IF;
 SELECT count(*) INTO n FROM schoolnet_private.school_teacher_coefficient_events WHERE assessment_id=e AND actor_id=t AND action='teacher_assessment_coefficient' AND previous_value->>'coefficient'=old.coefficient::text AND current_value->>'coefficient'='2';
 IF n=0 OR (SELECT count(*) FROM schoolnet_private.school_teacher_coefficient_events)<>events_before+1 THEN RAISE EXCEPTION 'QA_AUDIT'; END IF;
 PERFORM set_config('request.jwt.claim.sub',u::text,true);
 EXECUTE 'SET LOCAL ROLE authenticated';
 v:=public.schoolnet_school_grading_configuration(a);
 IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(v->'assessments') x WHERE x->>'assessmentId'=e::text AND (x->>'coefficient')::numeric=2 AND (x->>'includeInAverage')::boolean<>old.include_in_average) THEN RAISE EXCEPTION 'QA_ADMIN_UPDATED_READ'; END IF;
 EXECUTE 'RESET ROLE';
 UPDATE schoolnet_private.school_grading_periods SET is_locked=true,locked_at=now(),locked_by=u WHERE id=p;
 PERFORM set_config('request.jwt.claim.sub',t::text,true);
 EXECUTE 'SET LOCAL ROLE authenticated';
 denied:=false;
 BEGIN PERFORM public.schoolnet_teacher_set_assessment_coefficient(a,p,e,3,true); EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_LOCK'; END IF;
 EXECUTE 'RESET ROLE';
 UPDATE schoolnet_private.school_grading_periods SET is_locked=false,locked_at=NULL,locked_by=NULL WHERE id=p;
 UPDATE public.schoolnet_school_memberships SET status='revoked',revoked_at=now() WHERE school_id=a AND user_id=t AND member_role='teacher' AND status='active' AND revoked_at IS NULL;
 EXECUTE 'SET LOCAL ROLE authenticated';
 denied:=false;
 BEGIN PERFORM public.schoolnet_teacher_set_assessment_coefficient(a,p,e,3,true); EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_REVOCATION'; END IF;
 EXECUTE 'RESET ROLE';
 SELECT md5(COALESCE(jsonb_agg(to_jsonb(s) ORDER BY s.id)::text,'[]')) INTO after_scores FROM public.assessment_submissions s;
 IF after_scores<>before_scores THEN RAISE EXCEPTION 'QA_NOTES_CHANGED'; END IF;
END $qa$;
SELECT 'PASS' AS owner_write_and_audit,'PASS' AS admin_read_only,'PASS' AS foreign_and_non_owner_denied,'PASS' AS lock_and_revocation,'PASS' AS original_scores_preserved;
ROLLBACK;
