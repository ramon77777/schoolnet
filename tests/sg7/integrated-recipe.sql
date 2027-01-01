-- Continues the real SG-2/3 admission recipe in the same sandbox transaction.
CREATE TEMP TABLE sg7_checks(label text);
CREATE TEMP TABLE sg7_ids(k text PRIMARY KEY,id uuid);
GRANT SELECT,INSERT ON sg7_checks,sg7_ids TO authenticated;
CREATE FUNCTION pg_temp.sg7_id(key text) RETURNS uuid LANGUAGE sql AS $$ SELECT id FROM pg_temp.sg7_ids WHERE k=key $$;
CREATE FUNCTION pg_temp.sg7_ok(ok boolean,label text) RETURNS void LANGUAGE plpgsql AS $$ BEGIN IF ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'SG7 FAIL: %',label;END IF;INSERT INTO pg_temp.sg7_checks VALUES(label);END $$;
CREATE FUNCTION pg_temp.sg7_denied(q text,code text,label text) RETURNS void LANGUAGE plpgsql AS $$ BEGIN
 BEGIN EXECUTE q;EXCEPTION WHEN OTHERS THEN IF SQLSTATE<>code THEN RAISE;END IF;INSERT INTO pg_temp.sg7_checks VALUES(label);RETURN;END;
 RAISE EXCEPTION 'SG7 unexpected access: %',label;END $$;
DO $$ DECLARE co uuid;BEGIN
 INSERT INTO pg_temp.sg7_ids VALUES
 ('admin','b2320000-0000-4000-8000-000000000001'),('parent','b2320000-0000-4000-8000-000000000002'),
 ('student','b2320000-0000-4000-8000-000000000003'),('noemail','b2320000-0000-4000-8000-000000000004'),
 ('schoolstudent','b2320000-0000-4000-8000-000000000005'),('schooladmin','b2320000-0000-4000-8000-000000000006'),
 ('teacher','b7070000-0000-4000-8000-000000000001'),('foreignparent','b7070000-0000-4000-8000-000000000002'),
 ('inactivestudent','b7070000-0000-4000-8000-000000000003');
 INSERT INTO auth.users(id,aud,role,email,created_at,updated_at)
 SELECT id,'authenticated','authenticated','sg7-'||k||'@example.invalid',now(),now() FROM pg_temp.sg7_ids WHERE k IN('teacher','foreignparent','inactivestudent');
 INSERT INTO public.profiles(id,role,full_name) VALUES(pg_temp.sg7_id('teacher'),'teacher','SG7 enseignant'),(pg_temp.sg7_id('foreignparent'),'parent','SG7 parent étranger'),(pg_temp.sg7_id('inactivestudent'),'student','SG7 compte inactif');
 INSERT INTO pg_temp.sg7_ids SELECT 'class',class_id FROM public.student_enrollments WHERE student_id=pg_temp.sg7_id('student');
 INSERT INTO pg_temp.sg7_ids SELECT 'otherclass',class_id FROM public.student_enrollments WHERE student_id=pg_temp.sg7_id('noemail');
 PERFORM set_config('request.jwt.claim.sub',pg_temp.sg7_id('admin')::text,true);
 INSERT INTO public.academic_subjects(code,name,sort_order,is_active) VALUES('SG7-MATH','SG7 Mathématiques',999,true) RETURNING id INTO co;
 INSERT INTO pg_temp.sg7_ids VALUES('subject',co);
 INSERT INTO public.public_enrollment_requests(reference,student_full_name,student_gender,requested_level,guardian_full_name,guardian_relationship,guardian_phone,guardian_email,request_type,student_email,status)
 VALUES('SG7-INACTIVE','SG7 compte inactif','male','6e','SG23 Parent','mother','+2250700000000','sg23-parent@example.invalid','student_enrollment','sg7-inactivestudent@example.invalid','new') RETURNING id INTO co;
 INSERT INTO pg_temp.sg7_ids VALUES('inactive_request',co);
END $$;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub',pg_temp.sg7_id('admin')::text,true);
SELECT pg_temp.sg7_ok(NOT (public.admin_sg_admission_preview(pg_temp.sg7_id('inactive_request'))->>'ready')::boolean,'unactivated account remains ineligible');
INSERT INTO pg_temp.sg7_ids VALUES('course',public.admin_sg_assign_course(pg_temp.sg7_id('class'),pg_temp.sg7_id('teacher'),pg_temp.sg7_id('subject'),'SG7 Mathématiques A'));
INSERT INTO pg_temp.sg7_ids VALUES('othercourse',public.admin_sg_assign_course(pg_temp.sg7_id('otherclass'),pg_temp.sg7_id('teacher'),pg_temp.sg7_id('subject'),'SG7 Mathématiques B'));
SELECT set_config('request.jwt.claim.sub',pg_temp.sg7_id('teacher')::text,true);
SELECT pg_temp.sg7_ok(jsonb_array_length(public.schoolnet_course_memberships(NULL,ARRAY[pg_temp.sg7_id('course'),pg_temp.sg7_id('othercourse')]))=3,'teacher dashboard counts all three admitted learners');
SELECT pg_temp.sg7_ok(jsonb_array_length(public.schoolnet_teacher_course_roster(pg_temp.sg7_id('course')))=1,'course roster uses admission just finalized');
INSERT INTO public.course_sections(course_id,title,order_index) VALUES(pg_temp.sg7_id('course'),'Chapitre intégré',1);
INSERT INTO public.resources(course_id,type,title,url,visibility,created_by) VALUES
 (pg_temp.sg7_id('course'),'link','SG7 cours visible','https://example.invalid/sg7','public_to_course',auth.uid()),
 (pg_temp.sg7_id('course'),'link','SG7 préparation privée','https://example.invalid/private','hidden',auth.uid());
INSERT INTO public.assessments(course_id,type,title,status,max_score,created_by,submission_mode) VALUES
 (pg_temp.sg7_id('course'),'quiz','SG7 quiz','published',20,auth.uid(),'online'),
 (pg_temp.sg7_id('course'),'assignment','SG7 devoir','published',20,auth.uid(),'file_upload'),
 (pg_temp.sg7_id('course'),'exam','SG7 brouillon','draft',20,auth.uid(),'online');
INSERT INTO pg_temp.sg7_ids SELECT 'assessment',id FROM public.assessments WHERE title='SG7 quiz';
INSERT INTO pg_temp.sg7_ids SELECT 'homework',id FROM public.assessments WHERE title='SG7 devoir';
INSERT INTO pg_temp.sg7_ids VALUES('live',(schoolnet_private.live_create_session(pg_temp.sg7_id('course'),auth.uid(),now()+interval '1 hour',now()+interval '2 hours','SG7 direct',NULL)->>'session_id')::uuid);
SELECT pg_temp.sg7_ok(pg_temp.sg7_id('live') IS NOT NULL,'live schedule uses admitted free class');
SELECT set_config('request.jwt.claim.sub',pg_temp.sg7_id('student')::text,true);
SELECT pg_temp.sg7_ok(jsonb_array_length(public.schoolnet_student_course_catalog())=1,'email learner sees assigned course after admission');
SELECT pg_temp.sg7_ok((SELECT count(*)=1 FROM public.resources WHERE course_id=pg_temp.sg7_id('course')),'learner sees published resource only');
SELECT pg_temp.sg7_ok((SELECT count(*)=2 FROM public.assessments WHERE course_id=pg_temp.sg7_id('course')),'learner sees quiz and homework, not draft');
INSERT INTO public.assessment_submissions(assessment_id,student_id,status,submitted_at) VALUES(pg_temp.sg7_id('assessment'),auth.uid(),'submitted',now()) RETURNING id;
INSERT INTO pg_temp.sg7_ids SELECT 'submission',id FROM public.assessment_submissions WHERE assessment_id=pg_temp.sg7_id('assessment');
INSERT INTO public.homework_submissions(homework_id,student_id,status,submitted_at,note) VALUES(pg_temp.sg7_id('homework'),auth.uid(),'submitted',now(),'Réponse de recette');
INSERT INTO pg_temp.sg7_ids SELECT 'homework_submission',id FROM public.homework_submissions WHERE homework_id=pg_temp.sg7_id('homework');
SELECT pg_temp.sg7_denied($q$UPDATE public.assessment_submissions SET status='published',score=20 WHERE id=pg_temp.sg7_id('submission')$q$,'42501','learner cannot award own grade');
SELECT set_config('request.jwt.claim.sub',pg_temp.sg7_id('noemail')::text,true);
SELECT pg_temp.sg7_ok(jsonb_array_length(public.schoolnet_student_course_catalog())=1,'activated no-email learner gets own class course');
SELECT pg_temp.sg7_ok(NOT public.can_access_course(pg_temp.sg7_id('course')),'other free class cannot access first course');
SELECT pg_temp.sg7_denied($q$INSERT INTO public.homework_submissions(homework_id,student_id,status) VALUES(pg_temp.sg7_id('homework'),auth.uid(),'submitted')$q$,'42501','other class cannot submit this homework');
SELECT set_config('request.jwt.claim.sub',pg_temp.sg7_id('schoolstudent')::text,true);
SELECT pg_temp.sg7_ok(NOT public.can_access_course(pg_temp.sg7_id('course')),'school learner remains isolated');
SELECT set_config('request.jwt.claim.sub',pg_temp.sg7_id('parent')::text,true);
SELECT pg_temp.sg7_ok(jsonb_array_length(public.schoolnet_course_memberships(ARRAY[pg_temp.sg7_id('student')],NULL))=1,'parent home and deadlines discover free class course');
SELECT pg_temp.sg7_ok(jsonb_array_length(public.schoolnet_course_memberships(ARRAY[pg_temp.sg7_id('student'),pg_temp.sg7_id('noemail')],NULL))=2,'parent results collect both children without mixing classes');
SELECT pg_temp.sg7_ok((SELECT count(*)=0 FROM jsonb_array_elements(public.schoolnet_course_memberships(ARRAY[pg_temp.sg7_id('student')],NULL)) r WHERE (r->>'student_id')::uuid<>pg_temp.sg7_id('student')),'child selection cannot return siblings data');
SELECT pg_temp.sg7_ok((SELECT count(*)=1 FROM public.get_parent_child_assessment_submissions(pg_temp.sg7_id('student')) WHERE score IS NULL),'ungraded attempt appears without score');
SELECT pg_temp.sg7_denied($q$SELECT public.admin_sg_subscriptions()$q$,'42501','parent cannot inspect administrative subscriptions');
SELECT set_config('request.jwt.claim.sub',pg_temp.sg7_id('foreignparent')::text,true);
SELECT pg_temp.sg7_denied($q$SELECT public.schoolnet_course_memberships(ARRAY[pg_temp.sg7_id('student')],NULL)$q$,'42501','unlinked parent course lookup refused');
SELECT pg_temp.sg7_ok((SELECT count(*)=0 FROM public.get_parent_child_assessment_submissions(pg_temp.sg7_id('student'))),'unlinked parent grades hidden');
SELECT set_config('request.jwt.claim.sub',pg_temp.sg7_id('teacher')::text,true);
-- Actual legacy grading RPCs consume the fixture question total and preserve
-- their production authorization/score computation; no grading stub is used.
RESET ROLE;
INSERT INTO public.submission_question_grades(submission_id,points_awarded) VALUES(pg_temp.sg7_id('submission'),8);
SET LOCAL ROLE authenticated;
SELECT public.mark_submission_as_graded_v2(pg_temp.sg7_id('submission'),'Correction intégrée',NULL,NULL);
SELECT public.mark_homework_submission_as_graded(pg_temp.sg7_id('homework_submission'),15::numeric,'Devoir corrigé','Détail de correction');
SELECT set_config('request.jwt.claim.sub',pg_temp.sg7_id('parent')::text,true);
SELECT pg_temp.sg7_ok((SELECT score IS NULL AND status='graded' FROM public.get_parent_child_assessment_submissions(pg_temp.sg7_id('student')) WHERE assessment_id=pg_temp.sg7_id('assessment')),'graded quiz remains masked until publication');
SELECT pg_temp.sg7_ok((SELECT score IS NULL AND status='graded' FROM public.get_parent_child_homework_submissions(pg_temp.sg7_id('student')) WHERE homework_id=pg_temp.sg7_id('homework')),'graded homework remains masked until publication');
SELECT set_config('request.jwt.claim.sub',pg_temp.sg7_id('teacher')::text,true);
SELECT public.publish_assessment_submission(pg_temp.sg7_id('submission'));
SELECT set_config('request.jwt.claim.sub',pg_temp.sg7_id('parent')::text,true);
SELECT pg_temp.sg7_ok((SELECT score=8 AND status='published' FROM public.get_parent_child_assessment_submissions(pg_temp.sg7_id('student')) WHERE assessment_id=pg_temp.sg7_id('assessment')),'published grade reaches linked parent');
SELECT set_config('request.jwt.claim.sub',pg_temp.sg7_id('admin')::text,true);
INSERT INTO public.public_pricing_plans(name,slug,price_amount,audience,max_learners,billing_months,is_visible) VALUES('SG7 famille','sg7-family',25000,'family',3,1,true);
INSERT INTO pg_temp.sg7_ids SELECT 'subscription',public.admin_sg_subscription_create(gen_random_uuid(),id,updated_at,pg_temp.sg7_id('parent'),ARRAY[pg_temp.sg7_id('student'),pg_temp.sg7_id('noemail')],current_date,'Période familiale de recette') FROM public.public_pricing_plans WHERE slug='sg7-family';
SELECT pg_temp.sg7_ok((public.admin_sg_subscriptions()->>'total')::int=1,'family subscription uses both verified admissions');
SELECT pg_temp.sg7_ok(public.admin_sg_subscription_state(pg_temp.sg7_id('subscription'),1,'active','Accord administratif vérifié')=2,'agreed family period activated administratively');
UPDATE public.public_pricing_plans SET price_amount=30000 WHERE slug='sg7-family';
SELECT pg_temp.sg7_ok((public.admin_sg_subscriptions()->'rows'->0->'plan_snapshot'->>'price_amount')::numeric=25000,'new catalogue price does not change current family period');
SELECT public.admin_sg_subscription_state(pg_temp.sg7_id('subscription'),2,'paused','Pause administrative de recette');
SELECT set_config('request.jwt.claim.sub',pg_temp.sg7_id('student')::text,true);
SELECT pg_temp.sg7_ok(public.can_access_course(pg_temp.sg7_id('course')),'administrative pause does not silently revoke school access');
SELECT set_config('request.jwt.claim.sub',pg_temp.sg7_id('admin')::text,true);
SELECT public.admin_sg_set_course_active(pg_temp.sg7_id('course'),false);
SELECT set_config('request.jwt.claim.sub',pg_temp.sg7_id('teacher')::text,true);
SELECT pg_temp.sg7_denied($q$SELECT public.mark_submission_as_graded_v2(pg_temp.sg7_id('submission'),'forbidden',NULL,NULL)$q$,'42501','revoked author cannot grade through definer RPC');
SELECT pg_temp.sg7_denied($q$SELECT public.publish_homework_submission(pg_temp.sg7_id('homework_submission'))$q$,'42501','revoked author cannot publish homework');
SELECT pg_temp.sg7_denied($q$SELECT public.schoolnet_course_memberships(NULL,ARRAY[pg_temp.sg7_id('course')])$q$,'42501','revoked teacher membership request refused');
SELECT set_config('request.jwt.claim.sub',pg_temp.sg7_id('parent')::text,true);
SELECT pg_temp.sg7_ok(jsonb_array_length(public.schoolnet_course_memberships(ARRAY[pg_temp.sg7_id('student')],NULL))=0,'disabled course removed from family views');
SELECT set_config('request.jwt.claim.sub',pg_temp.sg7_id('admin')::text,true);
SELECT public.admin_sg_set_course_active(pg_temp.sg7_id('course'),true);
SELECT set_config('request.jwt.claim.sub',pg_temp.sg7_id('teacher')::text,true);
SELECT public.publish_homework_submission(pg_temp.sg7_id('homework_submission'));
SELECT set_config('request.jwt.claim.sub',pg_temp.sg7_id('parent')::text,true);
SELECT pg_temp.sg7_ok((SELECT score=15 AND status='published' FROM public.get_parent_child_homework_submissions(pg_temp.sg7_id('student')) WHERE homework_id=pg_temp.sg7_id('homework')),'reactivated teacher can publish homework to linked parent');
RESET ROLE;
SELECT pg_temp.sg7_ok(NOT EXISTS(SELECT 1 FROM public.course_enrollments WHERE course_id IN(pg_temp.sg7_id('course'),pg_temp.sg7_id('othercourse'))),'entire chain uses no duplicate course enrollment');
INSERT INTO public.timetable_slots(school_year_id,class_id,course_id,teacher_id,day_of_week,starts_at,ends_at,created_by)
 SELECT school_year_id,id,pg_temp.sg7_id('course'),pg_temp.sg7_id('teacher'),1,'08:00','09:00',pg_temp.sg7_id('admin') FROM public.classes WHERE id=pg_temp.sg7_id('class');
SELECT pg_temp.sg7_ok(EXISTS(SELECT 1 FROM public.timetable_slots WHERE course_id=pg_temp.sg7_id('course')),'weekly timetable validates same admitted class');
SELECT set_config('request.jwt.claim.sub',pg_temp.sg7_id('admin')::text,true);
UPDATE public.student_enrollments SET status='withdrawn' WHERE student_id=pg_temp.sg7_id('student');
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub',pg_temp.sg7_id('student')::text,true);
SELECT pg_temp.sg7_ok(NOT public.can_access_course(pg_temp.sg7_id('course')),'withdrawn registration loses active course access');
SELECT set_config('request.jwt.claim.sub',pg_temp.sg7_id('parent')::text,true);
SELECT pg_temp.sg7_ok(jsonb_array_length(public.schoolnet_course_memberships(ARRAY[pg_temp.sg7_id('student')],NULL))=0,'withdrawn child no longer listed as active course member');
RESET ROLE;
DELETE FROM public.parent_links WHERE parent_id=pg_temp.sg7_id('parent') AND student_id=pg_temp.sg7_id('student');
SET LOCAL ROLE authenticated;
SELECT pg_temp.sg7_denied($q$SELECT public.schoolnet_course_memberships(ARRAY[pg_temp.sg7_id('student')],NULL)$q$,'42501','family revocation immediately blocks course lookup');
SELECT pg_temp.sg7_ok((SELECT count(*)=0 FROM public.get_parent_child_assessment_submissions(pg_temp.sg7_id('student'))),'family revocation removes grade access');
RESET ROLE;
SELECT jsonb_build_object('admission_checks',(SELECT count(*) FROM pg_temp.sg_results),'integrated_checks',count(*),'checks',jsonb_agg(label)) result FROM pg_temp.sg7_checks;
