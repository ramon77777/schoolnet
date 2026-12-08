-- New accounts/links are entirely synthetic. Execute after E.1.4.
INSERT INTO auth.users(id) VALUES(public.qa_id(8));
INSERT INTO public.profiles VALUES(public.qa_id(8),'school_admin','Second admin A');
INSERT INTO auth.sessions VALUES(public.qa_id(18),public.qa_id(8),NULL);
INSERT INTO public.schoolnet_school_memberships(school_id,user_id,member_role,status)
VALUES(public.qa_id(101),public.qa_id(8),'school_admin','active'),(public.qa_id(101),public.qa_id(7),'teacher','active');
INSERT INTO public.classes(id,school_id,school_year_id,learning_context) VALUES(public.qa_id(305),public.qa_id(101),public.qa_id(201),'school');
INSERT INTO public.courses(id,class_id,status) VALUES(public.qa_id(406),NULL,'active'),(public.qa_id(407),NULL,'active');
INSERT INTO public.schoolnet_school_teacher_subject_assignments VALUES
 (public.qa_id(805),public.qa_id(101),public.qa_id(201),public.qa_id(305),public.qa_id(7),public.qa_id(701),'active',NULL),
 (public.qa_id(806),public.qa_id(101),public.qa_id(201),public.qa_id(302),public.qa_id(7),public.qa_id(701),'active',NULL);
INSERT INTO schoolnet_private.school_course_links(id,course_id,school_id,class_id,school_year_id,teacher_assignment_id,teacher_id,subject_id) VALUES
 (public.qa_id(905),public.qa_id(406),public.qa_id(101),public.qa_id(305),public.qa_id(201),public.qa_id(805),public.qa_id(7),public.qa_id(701)),
 (public.qa_id(906),public.qa_id(407),public.qa_id(101),public.qa_id(302),public.qa_id(201),public.qa_id(806),public.qa_id(7),public.qa_id(701));
CREATE FUNCTION public.qa_claim(n integer) RETURNS text LANGUAGE sql AS $f$
 SELECT set_config('request.jwt.claims',jsonb_build_object('sub',public.qa_id(n),'role','authenticated','session_id',public.qa_id(n+10))::text,false)
$f$;
