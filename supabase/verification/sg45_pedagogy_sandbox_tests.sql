-- Execute only after the sandbox fixture and migration in ONE rollback transaction.
CREATE TEMP TABLE sg45_results(label text);
CREATE TEMP TABLE sg45_context(key text PRIMARY KEY,id uuid);
GRANT SELECT,INSERT ON sg45_results TO authenticated;
GRANT SELECT,INSERT,UPDATE ON sg45_context TO authenticated;
CREATE FUNCTION pg_temp.sg45_id(k text) RETURNS uuid LANGUAGE sql AS $$ SELECT id FROM pg_temp.sg45_context WHERE key=k $$;
CREATE FUNCTION pg_temp.sg45_check(ok boolean,label text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN IF ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'SG45 FAIL: %',label; END IF; INSERT INTO pg_temp.sg45_results VALUES(label); END $$;
CREATE FUNCTION pg_temp.sg45_denied(q text,code text,label text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
 BEGIN EXECUTE q; EXCEPTION WHEN OTHERS THEN
  IF SQLSTATE<>code THEN RAISE; END IF;
  INSERT INTO pg_temp.sg45_results VALUES(label); RETURN;
 END;
 RAISE EXCEPTION 'SG45 unexpected access: %',label;
END $$;
DO $$
DECLARE y uuid; yn text; lev bigint; cl uuid; sub uuid;
BEGIN
 INSERT INTO pg_temp.sg45_context VALUES
 ('admin','b5450000-0000-4000-8000-000000000001'),('teacher','b5450000-0000-4000-8000-000000000002'),
 ('otherteacher','b5450000-0000-4000-8000-000000000003'),('student','b5450000-0000-4000-8000-000000000004'),
 ('otherstudent','b5450000-0000-4000-8000-000000000005'),('parent','b5450000-0000-4000-8000-000000000006'),
 ('schooladmin','b5450000-0000-4000-8000-000000000007');
 INSERT INTO auth.users(id,aud,role,email,email_confirmed_at,created_at,updated_at)
 SELECT id,'authenticated','authenticated','sg45-'||key||'@example.invalid',now(),now(),now() FROM pg_temp.sg45_context;
 INSERT INTO public.profiles(id,role,full_name)
 SELECT id,(CASE key WHEN 'admin' THEN 'admin' WHEN 'parent' THEN 'parent' WHEN 'schooladmin' THEN 'school_admin' WHEN 'teacher' THEN 'teacher' WHEN 'otherteacher' THEN 'teacher' ELSE 'student' END)::public.user_role,'SG45 '||key FROM pg_temp.sg45_context;
 SELECT id,name INTO STRICT y,yn FROM public.school_years WHERE is_current;
 SELECT id INTO lev FROM public.levels ORDER BY order_index LIMIT 1;
 INSERT INTO public.classes(level_id,name,school_year,school_year_id,learning_context)
 VALUES(lev,'SG45 groupe A',yn,y,'free_group') RETURNING id INTO cl;
 INSERT INTO pg_temp.sg45_context VALUES('class',cl);
 INSERT INTO public.classes(level_id,name,school_year,school_year_id,learning_context)
 VALUES(lev,'SG45 groupe B',yn,y,'free_group') RETURNING id INTO cl;
 INSERT INTO pg_temp.sg45_context VALUES('otherclass',cl);
 INSERT INTO public.academic_subjects(code,name,is_active,sort_order) VALUES('SG45-MATH','SG45 Mathématiques',true,999) RETURNING id INTO sub;
 IF sub IS NULL THEN RAISE EXCEPTION 'Active global subject required in sandbox'; END IF;
 INSERT INTO pg_temp.sg45_context VALUES('subject',sub);
 INSERT INTO public.student_enrollments(enrollment_number,student_id,school_year_id,class_id,status)
 VALUES('SG45-1',pg_temp.sg45_id('student'),y,pg_temp.sg45_id('class'),'active'),('SG45-2',pg_temp.sg45_id('otherstudent'),y,pg_temp.sg45_id('otherclass'),'active');
 INSERT INTO public.class_students(class_id,student_id) VALUES(pg_temp.sg45_id('class'),pg_temp.sg45_id('student')),(pg_temp.sg45_id('otherclass'),pg_temp.sg45_id('otherstudent'));
 INSERT INTO public.parent_links(parent_id,student_id) VALUES(pg_temp.sg45_id('parent'),pg_temp.sg45_id('student'));
END $$;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub',pg_temp.sg45_id('admin')::text,true);
SELECT pg_temp.sg45_check(NOT has_function_privilege('anon','public.admin_sg_assign_course(uuid,uuid,uuid,text)','EXECUTE'),'anonymous assignment denied');
SELECT pg_temp.sg45_check(NOT has_table_privilege('authenticated','schoolnet_private.sg_pedagogy_events','INSERT'),'audit private');
SELECT pg_temp.sg45_check(jsonb_array_length(public.admin_sg_pedagogy_catalog()->'teachers')>=2,'real teacher catalog');
INSERT INTO pg_temp.sg45_context VALUES('course',public.admin_sg_assign_course(pg_temp.sg45_id('class'),pg_temp.sg45_id('teacher'),pg_temp.sg45_id('subject'),'SG45 Mathématiques'));
SELECT pg_temp.sg45_check(EXISTS(SELECT 1 FROM public.class_teachers WHERE class_id=pg_temp.sg45_id('class') AND teacher_id=pg_temp.sg45_id('teacher')),'class teacher assigned');
SELECT pg_temp.sg45_check(EXISTS(SELECT 1 FROM public.course_teachers WHERE course_id=pg_temp.sg45_id('course') AND teacher_id=pg_temp.sg45_id('teacher')),'course teacher assigned');
SELECT pg_temp.sg45_check(EXISTS(SELECT 1 FROM public.course_subjects WHERE course_id=pg_temp.sg45_id('course') AND subject_id=pg_temp.sg45_id('subject')),'existing subject link reused');
SELECT pg_temp.sg45_denied($q$SELECT public.admin_sg_assign_course(pg_temp.sg45_id('class'),pg_temp.sg45_id('teacher'),pg_temp.sg45_id('subject'),'duplicate')$q$,'23505','duplicate assignment rejected');
SELECT pg_temp.sg45_denied($q$SELECT public.admin_sg_assign_course(pg_temp.sg45_id('class'),pg_temp.sg45_id('student'),pg_temp.sg45_id('subject'),'invalid teacher')$q$,'22023','student cannot be teacher');
SELECT pg_temp.sg45_denied($q$SELECT public.admin_sg_assign_course(pg_temp.sg45_id('class'),pg_temp.sg45_id('teacher'),gen_random_uuid(),'invalid subject')$q$,'22023','unknown subject rejected');
SELECT set_config('request.jwt.claim.sub',pg_temp.sg45_id('teacher')::text,true);
SELECT pg_temp.sg45_check(public.is_teacher_of_course(pg_temp.sg45_id('course')),'assigned teacher access');
SELECT pg_temp.sg45_check(jsonb_array_length(public.schoolnet_teacher_course_roster(pg_temp.sg45_id('course')))=1,'teacher course roster includes verified class learner');
SELECT pg_temp.sg45_check(EXISTS(SELECT 1 FROM public.classes WHERE id=pg_temp.sg45_id('class')),'teacher class label readable');
SELECT pg_temp.sg45_check((SELECT count(*)=1 FROM public.class_students WHERE class_id=pg_temp.sg45_id('class')),'assigned teacher roster');
SELECT pg_temp.sg45_denied($q$SELECT public.admin_sg_pedagogy_catalog()$q$,'42501','teacher cannot list admin catalog');
SELECT pg_temp.sg45_denied($q$INSERT INTO public.courses(title,class_id,level_id,created_by) SELECT 'self assignment',id,level_id,auth.uid() FROM public.classes WHERE id=pg_temp.sg45_id('class')$q$,'42501','teacher cannot self assign new course');
SELECT pg_temp.sg45_denied($q$DELETE FROM public.course_teachers WHERE course_id=pg_temp.sg45_id('course')$q$,'42501','teacher cannot alter assignment');
UPDATE public.courses SET description='SG45 chapitre 1' WHERE id=pg_temp.sg45_id('course');
SELECT pg_temp.sg45_check((SELECT description='SG45 chapitre 1' FROM public.courses WHERE id=pg_temp.sg45_id('course')),'teacher edits assigned content');
INSERT INTO public.course_sections(course_id,title,order_index) VALUES(pg_temp.sg45_id('course'),'Chapitre SG45',1);
INSERT INTO public.resources(course_id,type,title,url,visibility,created_by) VALUES
 (pg_temp.sg45_id('course'),'link','Visible SG45','https://example.invalid/visible','public_to_course',auth.uid()),
 (pg_temp.sg45_id('course'),'link','Hidden SG45','https://example.invalid/hidden','hidden',auth.uid());
INSERT INTO public.assessments(course_id,type,title,status,created_by) VALUES(pg_temp.sg45_id('course'),'quiz','SG45 Quiz','published',auth.uid()),(pg_temp.sg45_id('course'),'assignment','SG45 Draft','draft',auth.uid()),(pg_temp.sg45_id('course'),'assignment','SG45 Devoir','published',auth.uid());
INSERT INTO pg_temp.sg45_context SELECT 'assessment',id FROM public.assessments WHERE title='SG45 Quiz';
INSERT INTO pg_temp.sg45_context SELECT 'homework',id FROM public.assessments WHERE title='SG45 Devoir';
SELECT pg_temp.sg45_check((SELECT count(*)=2 FROM public.resources WHERE course_id=pg_temp.sg45_id('course')),'teacher reads hidden resources');
INSERT INTO pg_temp.sg45_context VALUES('live',(schoolnet_private.live_create_session(pg_temp.sg45_id('course'),auth.uid(),now()+interval '1 hour',now()+interval '2 hour','SG45 direct',NULL)->>'session_id')::uuid);
SELECT pg_temp.sg45_check(pg_temp.sg45_id('live') IS NOT NULL,'existing live scheduler reused');
SELECT set_config('request.jwt.claim.sub',pg_temp.sg45_id('otherteacher')::text,true);
SELECT pg_temp.sg45_check(NOT public.can_manage_course(pg_temp.sg45_id('course')),'unassigned teacher denied');
SELECT pg_temp.sg45_denied($q$SELECT public.schoolnet_teacher_course_roster(pg_temp.sg45_id('course'))$q$,'42501','unassigned teacher roster denied');
SELECT pg_temp.sg45_check(NOT EXISTS(SELECT 1 FROM public.courses WHERE id=pg_temp.sg45_id('course')),'unassigned course hidden');
SELECT pg_temp.sg45_check(NOT EXISTS(SELECT 1 FROM public.classes WHERE id=pg_temp.sg45_id('class')),'unassigned free class hidden');
SELECT set_config('request.jwt.claim.sub',pg_temp.sg45_id('schooladmin')::text,true);
SELECT pg_temp.sg45_denied($q$SELECT public.admin_sg_assign_course(pg_temp.sg45_id('class'),pg_temp.sg45_id('teacher'),pg_temp.sg45_id('subject'),'forbidden')$q$,'42501','school admin cannot administer free classes');
SELECT pg_temp.sg45_check(NOT public.can_access_course(pg_temp.sg45_id('course')),'school admin free course denied');
SELECT set_config('request.jwt.claim.sub',pg_temp.sg45_id('student')::text,true);
SELECT pg_temp.sg45_check(jsonb_array_length(public.schoolnet_student_course_catalog())=1,'student gets class course without enrollment copy');
SELECT pg_temp.sg45_check(public.can_access_course(pg_temp.sg45_id('course')),'student course content authorized');
SELECT pg_temp.sg45_check((SELECT count(*)=1 FROM public.course_sections WHERE course_id=pg_temp.sg45_id('course')),'student reads chapters');
SELECT pg_temp.sg45_check((SELECT count(*)=1 FROM public.resources WHERE course_id=pg_temp.sg45_id('course')),'hidden resource not exposed');
SELECT pg_temp.sg45_check((SELECT count(*)=2 FROM public.assessments WHERE course_id=pg_temp.sg45_id('course')),'draft assessment not exposed');
INSERT INTO public.assessment_submissions(assessment_id,student_id) VALUES(pg_temp.sg45_id('assessment'),auth.uid());
SELECT pg_temp.sg45_check(EXISTS(SELECT 1 FROM public.assessment_submissions WHERE assessment_id=pg_temp.sg45_id('assessment')),'student starts quiz through existing submissions');
INSERT INTO public.homework_submissions(homework_id,student_id,note) VALUES(pg_temp.sg45_id('homework'),auth.uid(),'SG45 devoir');
SELECT pg_temp.sg45_check(EXISTS(SELECT 1 FROM public.homework_submissions WHERE homework_id=pg_temp.sg45_id('homework')),'student starts homework through existing submissions');
SELECT pg_temp.sg45_denied($q$SELECT public.admin_sg_set_course_active(pg_temp.sg45_id('course'),false)$q$,'42501','student cannot revoke teaching');
SELECT pg_temp.sg45_check(schoolnet_private.live_can_read(pg_temp.sg45_id('class'),pg_temp.sg45_id('teacher')),'student live session access');
SELECT set_config('request.jwt.claim.sub',pg_temp.sg45_id('otherstudent')::text,true);
SELECT pg_temp.sg45_check(jsonb_array_length(public.schoolnet_student_course_catalog())=0,'other class catalog isolated');
SELECT pg_temp.sg45_check(NOT public.can_access_course(pg_temp.sg45_id('course')),'other class content denied');
SELECT pg_temp.sg45_denied($q$INSERT INTO public.assessment_submissions(assessment_id,student_id) VALUES(pg_temp.sg45_id('assessment'),auth.uid())$q$,'42501','other class cannot submit quiz');
SELECT pg_temp.sg45_denied($q$INSERT INTO public.homework_submissions(homework_id,student_id) VALUES(pg_temp.sg45_id('homework'),auth.uid())$q$,'42501','other class cannot submit homework');
SELECT set_config('request.jwt.claim.sub',pg_temp.sg45_id('parent')::text,true);
SELECT pg_temp.sg45_check(public.can_access_course(pg_temp.sg45_id('course')),'linked parent read access');
SELECT pg_temp.sg45_check(NOT public.can_manage_course(pg_temp.sg45_id('course')),'parent cannot manage course');
SELECT set_config('request.jwt.claim.sub',pg_temp.sg45_id('admin')::text,true);
SELECT public.admin_sg_set_course_active(pg_temp.sg45_id('course'),false);
SELECT pg_temp.sg45_check(NOT EXISTS(SELECT 1 FROM public.class_teachers WHERE class_id=pg_temp.sg45_id('class') AND teacher_id=pg_temp.sg45_id('teacher')),'last class assignment removed');
SELECT set_config('request.jwt.claim.sub',pg_temp.sg45_id('teacher')::text,true);
SELECT pg_temp.sg45_check(NOT public.can_manage_course(pg_temp.sg45_id('course')),'former creator access revoked');
SELECT pg_temp.sg45_denied($q$SELECT public.set_assessment_publication(pg_temp.sg45_id('assessment'),true)$q$,'42501','former creator cannot publish via legacy RPC');
SELECT set_config('request.jwt.claim.sub',pg_temp.sg45_id('student')::text,true);
SELECT pg_temp.sg45_check(jsonb_array_length(public.schoolnet_student_course_catalog())=0,'disabled course removed from catalog');
SELECT pg_temp.sg45_check(NOT EXISTS(SELECT 1 FROM public.resources WHERE course_id=pg_temp.sg45_id('course')),'disabled resources hidden');
SELECT set_config('request.jwt.claim.sub',pg_temp.sg45_id('admin')::text,true);
SELECT public.admin_sg_set_course_active(pg_temp.sg45_id('course'),true);
SELECT set_config('request.jwt.claim.sub',pg_temp.sg45_id('teacher')::text,true);
SELECT pg_temp.sg45_check(public.can_manage_course(pg_temp.sg45_id('course')),'reactivation restores authorized teacher');
SELECT set_config('request.jwt.claim.sub',pg_temp.sg45_id('student')::text,true);
SELECT pg_temp.sg45_check(jsonb_array_length(public.schoolnet_student_course_catalog())=1,'reactivation restores student access');
RESET ROLE;
SELECT pg_temp.sg45_check((SELECT count(*)=0 FROM public.course_enrollments WHERE course_id=pg_temp.sg45_id('course')),'no course enrollment data written');
SELECT pg_temp.sg45_check((SELECT count(*)=3 FROM schoolnet_private.sg_pedagogy_events WHERE course_id=pg_temp.sg45_id('course')),'assignment changes audited');
INSERT INTO public.timetable_slots(school_year_id,class_id,course_id,teacher_id,day_of_week,starts_at,ends_at,created_by)
 SELECT school_year_id,id,pg_temp.sg45_id('course'),pg_temp.sg45_id('teacher'),1,'08:00','09:00',pg_temp.sg45_id('admin') FROM public.classes WHERE id=pg_temp.sg45_id('class');
SELECT pg_temp.sg45_check(EXISTS(SELECT 1 FROM public.timetable_slots WHERE course_id=pg_temp.sg45_id('course')),'existing timetable validator accepts free class course');
INSERT INTO public.classes(level_id,name,school_year,school_year_id,learning_context)
 SELECT level_id,'SG45 historique',school_year,school_year_id,'legacy_unclassified' FROM public.classes WHERE id=pg_temp.sg45_id('class');
INSERT INTO pg_temp.sg45_context SELECT 'legacyclass',id FROM public.classes WHERE name='SG45 historique';
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub',pg_temp.sg45_id('admin')::text,true);
SELECT pg_temp.sg45_denied($q$SELECT public.admin_sg_assign_course(pg_temp.sg45_id('legacyclass'),pg_temp.sg45_id('teacher'),pg_temp.sg45_id('subject'),'invalid context')$q$,'22023','historical class excluded from free teaching');
INSERT INTO public.courses(title,class_id,created_by) VALUES('SG45 legacy',pg_temp.sg45_id('legacyclass'),pg_temp.sg45_id('teacher'));
INSERT INTO pg_temp.sg45_context SELECT 'legacycourse',id FROM public.courses WHERE title='SG45 legacy';
RESET ROLE;
INSERT INTO public.course_enrollments(course_id,student_id) VALUES(pg_temp.sg45_id('legacycourse'),pg_temp.sg45_id('student'));
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub',pg_temp.sg45_id('student')::text,true);
SELECT pg_temp.sg45_check(public.can_access_course(pg_temp.sg45_id('legacycourse')),'legacy course membership preserved');
SELECT pg_temp.sg45_check(jsonb_array_length(public.schoolnet_student_course_catalog())=2,'catalog combines legacy and free without duplicates');
RESET ROLE;
SELECT jsonb_build_object('passed',count(*),'checks',jsonb_agg(label)) AS sg45_result FROM pg_temp.sg45_results;
