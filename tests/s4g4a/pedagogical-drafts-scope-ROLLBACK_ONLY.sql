DO $qa$
DECLARE a uuid;b uuid;c uuid;yr uuid;per uuid;u uuid;t uuid;student uuid;other_student uuid;parent_user uuid;math uuid;v jsonb;denied boolean;
BEGIN
 SELECT cl.school_id,cl.id,cl.school_year_id INTO STRICT a,c,yr FROM public.classes cl JOIN public.schoolnet_schools s ON s.id=cl.school_id JOIN public.school_years y ON y.id=cl.school_year_id
 WHERE s.code='SCH-000001' AND s.name='Collège Test Code Auto' AND cl.name='6e A' AND cl.learning_context='school' AND y.name='2026-2027';
 SELECT id INTO STRICT b FROM public.schoolnet_schools WHERE id<>a LIMIT 1;
 SELECT id INTO STRICT per FROM schoolnet_private.school_grading_periods WHERE school_id=a AND school_year_id=yr AND code='T1';
 SELECT user_id INTO STRICT u FROM public.schoolnet_school_memberships WHERE school_id=a AND member_role='school_admin' AND status='active' AND revoked_at IS NULL;
 SELECT user_id INTO STRICT t FROM public.schoolnet_school_memberships WHERE school_id=a AND member_role='teacher' AND status='active' AND revoked_at IS NULL;
 SELECT student_id INTO STRICT student FROM public.schoolnet_school_student_class_assignments WHERE class_id=c AND status='active' AND revoked_at IS NULL;
 SELECT id INTO STRICT other_student FROM public.profiles WHERE role::text='student' AND id<>student LIMIT 1;
 SELECT id INTO STRICT parent_user FROM public.profiles WHERE role::text='parent' LIMIT 1;
 SELECT id INTO STRICT math FROM public.academic_subjects WHERE code='MATH' AND school_id IS NULL AND is_active;
 PERFORM set_config('request.jwt.claim.sub',u::text,true); EXECUTE 'SET LOCAL ROLE authenticated';
 v:=public.schoolnet_bulletin_coordination_roster(a,per,c);
 IF v->'canEditGeneral'<>'false'::jsonb OR jsonb_array_length(v->'students')<>1 THEN RAISE EXCEPTION 'QA_ADMIN_ROSTER'; END IF;
 v:=public.schoolnet_bulletin_coordination_preview(a,per,c,student);
 IF (v->>'averageOn20')::numeric IS DISTINCT FROM 20::numeric OR v->'comments'<>'[]'::jsonb THEN RAISE EXCEPTION 'QA_ADMIN_PREVIEW'; END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_coordination_preview(a,per,c,other_student);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_OUTSIDE_STUDENT';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_coordination_roster(b,per,c);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_OUTSIDE_SCHOOL';END IF;
 PERFORM set_config('request.jwt.claim.sub',t::text,true);
 v:=public.schoolnet_bulletin_draft_current(a,per,c,student,math);
 IF v->'draft'<>'null'::jsonb THEN RAISE EXCEPTION 'QA_TEACHER_DRAFT';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_save_draft(a,per,c,other_student,math,NULL,'QA forbidden');EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_FOREIGN_STUDENT_WRITE';END IF;
 PERFORM set_config('request.jwt.claim.sub',parent_user::text,true);
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_coordination_preview(a,per,c,student);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_PARENT_READ';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_draft_current(a,per,c,student,math);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_PARENT_DRAFT';END IF;
 EXECUTE 'RESET ROLE';
END $qa$;
SELECT 'PASS' AS cross_school_and_student,'PASS' AS family_private_drafts,'PASS' AS actual_empty_preview;
ROLLBACK;