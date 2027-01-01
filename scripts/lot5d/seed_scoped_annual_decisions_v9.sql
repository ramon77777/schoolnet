-- Shared synthetic EXT-B/EXT-D seed. Caller owns the transaction.
SELECT set_config('request.jwt.claim.sub','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',true);
DO $$
DECLARE sa uuid:='99999999-9999-4999-8999-999999999999'; sb uuid:='88888888-8888-4888-8888-888888888888';
 sy uuid:='20252025-2025-4025-8025-202520252025'; ty uuid:='20262026-2026-4026-8026-202620262026';
 sa_agent uuid:='a0010000-0000-4000-8000-000000000001'; sb_agent uuid:='a0010000-0000-4000-8000-000000000002';
 parent_a uuid:='a0020000-0000-4000-8000-000000000001'; parent_b uuid:='a0020000-0000-4000-8000-000000000002';
 parent_fake uuid:='a0020000-0000-4000-8000-000000000003';
 stu uuid:='33333333-3333-4333-8333-333333333333'; stu_b uuid:='66666666-6666-4666-8666-666666666666';
 fr uuid:='44444444-4444-4444-8444-444444444444'; fr2 uuid:='55555555-5555-4555-8555-555555555555';
 s1 uuid:='a1000000-0000-4000-8000-000000000001'; s2 uuid:='a1000000-0000-4000-8000-000000000002';
 s3 uuid:='a1000000-0000-4000-8000-000000000003'; s4 uuid:='a1000000-0000-4000-8000-000000000004';
 f1 uuid:='a2000000-0000-4000-8000-000000000001'; f2 uuid:='a2000000-0000-4000-8000-000000000002';
 ea uuid:='b1000000-0000-4000-8000-000000000001'; eb uuid:='b1000000-0000-4000-8000-000000000002';
 ef uuid:='b1000000-0000-4000-8000-000000000003'; ef2 uuid:='b1000000-0000-4000-8000-000000000004';
 admin uuid:='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'; legacy_en uuid;
BEGIN
 INSERT INTO public.profiles(id,role,full_name,class_name,child_ids) VALUES
 (sa_agent,'school_admin','Responsable fictif A',NULL,'{}'),(sb_agent,'school_admin','Responsable fictif B',NULL,'{}'),
 (parent_a,'parent','Parent fictif A',NULL,ARRAY[fr]),(parent_b,'parent','Parent fictif B',NULL,ARRAY[fr2]),(parent_fake,'parent','Parent sans preuve',NULL,ARRAY[fr]),
 (stu,'student','Élève fictif A','6e A','{}'),(stu_b,'student','Élève fictif B','6e B','{}'),
 (fr,'student','Élève fictif SG A','6e libre','{}'),(fr2,'student','Élève fictif SG B','6e libre','{}');
 INSERT INTO auth.users(id,email_confirmed_at,last_sign_in_at,banned_until) SELECT id,now(),now(),NULL FROM public.profiles;
 INSERT INTO public.schoolnet_schools VALUES(sa,'active'),(sb,'active');
 INSERT INTO public.schoolnet_school_memberships VALUES(sa,sa_agent,'school_admin','active',NULL),(sb,sb_agent,'school_admin','active',NULL),
 (sa,stu,'student','active',NULL),(sb,stu_b,'student','active',NULL);
 INSERT INTO public.classes(id,level_id,name,school_year,school_year_id,learning_context,school_id,max_students) VALUES
 (s1,6,'6e A','2025-2026',sy,'school',sa,NULL),(s2,7,'5e A','2026-2027',ty,'school',sa,NULL),
 (s3,6,'6e B','2025-2026',sy,'school',sb,NULL),(s4,7,'5e B','2026-2027',ty,'school',sb,NULL),
 (f1,6,'6e libre','2025-2026',sy,'free_group',NULL,15),(f2,7,'5e libre','2026-2027',ty,'free_group',NULL,1);
 INSERT INTO public.student_enrollments(id,student_id,school_year_id,class_id,status) VALUES(ea,stu,sy,s1,'active'),(eb,stu_b,sy,s3,'active');
 INSERT INTO public.schoolnet_school_student_class_assignments(school_id,class_id,school_year_id,student_id) VALUES(sa,s1,sy,stu),(sb,s3,sy,stu_b);
 -- Admission initiale fictive uniquement ; aucune nouvelle demande pour la réinscription.
 INSERT INTO schoolnet_private.sg_admission_intents VALUES(txid_current(),gen_random_uuid(),fr,f1);
 INSERT INTO public.student_enrollments(id,student_id,school_year_id,class_id,status) VALUES(ef,fr,sy,f1,'active');
 DELETE FROM schoolnet_private.sg_admission_intents WHERE transaction_id=txid_current();
 INSERT INTO schoolnet_private.sg_admission_intents VALUES(txid_current(),gen_random_uuid(),fr2,f1);
 INSERT INTO public.student_enrollments(id,student_id,school_year_id,class_id,status) VALUES(ef2,fr2,sy,f1,'active');
 INSERT INTO public.class_students(class_id,student_id) VALUES(f1,fr),(f1,fr2);
 DELETE FROM schoolnet_private.sg_admission_intents WHERE transaction_id=txid_current();
 INSERT INTO public.parent_links VALUES(parent_a,fr,'parent'),(parent_b,fr2,'parent'),(parent_fake,fr,'parent');
 INSERT INTO public.public_enrollment_request_resolutions VALUES
 (gen_random_uuid(),'student_enrollment',parent_a,fr,ef,'Vérification fictive initiale',admin,now()),
 (gen_random_uuid(),'student_enrollment',parent_b,fr2,ef2,'Vérification fictive initiale',admin,now());
 SELECT id INTO STRICT legacy_en FROM public.student_enrollments WHERE student_id='11111111-1111-4111-8111-111111111111';
 PERFORM set_config('fixture.legacy_en',legacy_en::text,true);
END $$;
