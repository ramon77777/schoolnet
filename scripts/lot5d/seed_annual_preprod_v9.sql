-- Synthetic volume fixture; called within the disposable operator transaction.
DO $$
DECLARE
 sy constant uuid:='20252025-2025-4025-8025-202520252025';
 ty constant uuid:='20262026-2026-4026-8026-202620262026';
 admin uuid:=auth.uid(); sc uuid; tc uuid; rc uuid; school uuid; agent uuid;
 stu uuid; par uuid; en uuid; req uuid; decision text; ctx text; target uuid;
 i int; j int; g int; nm text; cap int; teacher uuid; subject uuid;
BEGIN
 IF current_database()<>'schoolnet_lot5d_ci' OR NOT schoolnet_private.annual_central_v9(admin)
 THEN RAISE EXCEPTION 'Recette authentifiée jetable uniquement'; END IF;
 FOR g IN 1..10 LOOP
  ctx:=CASE WHEN g<=5 THEN 'school' WHEN g<=8 THEN 'free_group' ELSE 'legacy_unclassified' END;
  school:=NULL; agent:=admin; cap:=CASE WHEN ctx='free_group' THEN 100 ELSE NULL END;
  IF ctx='school' THEN
   school:=gen_random_uuid(); agent:=gen_random_uuid();
   INSERT INTO auth.users(id,email,email_confirmed_at,last_sign_in_at) VALUES(agent,agent||'@example.test',now(),now());
   INSERT INTO public.profiles(id,role,full_name) VALUES(agent,'school_admin','Responsable fictif '||g);
   INSERT INTO public.schoolnet_schools(id,status,code,name,created_by) VALUES(school,'active','QA-'||g,'École fictive '||g,admin);
   INSERT INTO public.schoolnet_school_memberships(school_id,user_id,member_role,status,assigned_by) VALUES(school,agent,'school_admin','active',admin);
  END IF;
  sc:=gen_random_uuid(); tc:=gen_random_uuid(); rc:=gen_random_uuid(); nm:='6e QA-'||g;
  INSERT INTO public.classes(id,level_id,name,school_year,school_year_id,learning_context,school_id,max_students) VALUES
  (sc,6,nm,'2025-2026',sy,ctx,school,cap),(tc,7,'5e QA-'||g,'2026-2027',ty,ctx,school,cap),(rc,6,nm,'2026-2027',ty,ctx,school,cap);
  IF g=1 THEN
   teacher:=gen_random_uuid();subject:=gen_random_uuid();
   INSERT INTO auth.users(id,email,email_confirmed_at,last_sign_in_at) VALUES(teacher,teacher||'@example.test',now(),now());
   INSERT INTO public.profiles(id,role,full_name) VALUES(teacher,'teacher','Enseignant fictif');
   INSERT INTO public.schoolnet_school_memberships(school_id,user_id,member_role,status,assigned_by) VALUES(school,teacher,'teacher','active',admin);
   INSERT INTO public.academic_subjects(id,is_active,school_id) VALUES(subject,true,school);
   INSERT INTO public.schoolnet_school_teacher_subject_assignments(school_id,class_id,school_year_id,teacher_id,subject_id,status,assigned_by)
    VALUES(school,sc,sy,teacher,subject,'active',agent);
  END IF;
  FOR j IN 1..(CASE WHEN g=10 THEN 99 ELSE 100 END) LOOP
   i:=(g-1)*100+j; stu:=gen_random_uuid(); en:=gen_random_uuid();
   INSERT INTO auth.users(id,email,email_confirmed_at,last_sign_in_at) VALUES(stu,stu||'@example.test',now(),now());
   INSERT INTO public.profiles(id,role,full_name,class_name) VALUES(stu,'student','Apprenant fictif '||i,nm);
   IF ctx='school' THEN
    INSERT INTO public.schoolnet_school_memberships(school_id,user_id,member_role,status,assigned_by) VALUES(school,stu,'student','active',admin);
   ELSIF ctx='free_group' THEN
    INSERT INTO schoolnet_private.sg_admission_intents VALUES(txid_current(),gen_random_uuid(),stu,sc);
   END IF;
   INSERT INTO public.student_enrollments(id,student_id,school_year_id,class_id,status) VALUES(en,stu,sy,sc,'active');
   IF ctx='school' THEN
    INSERT INTO public.schoolnet_school_student_class_assignments(school_id,class_id,school_year_id,student_id,assigned_by) VALUES(school,sc,sy,stu,agent);
   ELSE
    INSERT INTO public.class_students(class_id,student_id) VALUES(sc,stu);
   END IF;
   IF ctx='free_group' THEN
    DELETE FROM schoolnet_private.sg_admission_intents WHERE transaction_id=txid_current();
    par:=gen_random_uuid(); req:=gen_random_uuid();
    INSERT INTO auth.users(id,email,email_confirmed_at,last_sign_in_at) VALUES(par,par||'@example.test',now(),now());
    INSERT INTO public.profiles(id,role,full_name,child_ids) VALUES(par,'parent','Parent fictif '||i,ARRAY[stu]);
    INSERT INTO public.parent_links(parent_id,student_id,relation_type) VALUES(par,stu,'parent');
    INSERT INTO public.public_enrollment_requests(id) VALUES(req);
    INSERT INTO public.public_enrollment_request_resolutions(request_id,request_type,parent_id,student_id,enrollment_id,verification_note,verified_by,verified_at)
     VALUES(req,'student_enrollment',par,stu,en,'Preuve fictive vérifiée',admin,now());
   END IF;
   decision:=CASE WHEN i%10=0 THEN 'leave' WHEN i%10=1 THEN 'repeat' ELSE 're_enroll' END;
   target:=CASE decision WHEN 'leave' THEN NULL WHEN 'repeat' THEN rc ELSE tc END;
   PERFORM set_config('request.jwt.claim.sub',agent::text,true);
   PERFORM schoolnet_private.annual_rollover_action_v9(en,ty,'propose',0,decision,target);
   IF ctx='free_group' THEN
    PERFORM set_config('request.jwt.claim.sub',par::text,true);
    PERFORM schoolnet_private.annual_rollover_action_v9(en,ty,'confirm',1);
    PERFORM set_config('request.jwt.claim.sub',admin::text,true);
    PERFORM schoolnet_private.annual_rollover_action_v9(en,ty,'verify',2,NULL,NULL,'Confirmation fictive vérifiée');
   ELSE
    PERFORM schoolnet_private.annual_rollover_action_v9(en,ty,'approve',1);
   END IF;
   PERFORM set_config('request.jwt.claim.sub',admin::text,true);
  END LOOP;
 END LOOP;
 SELECT id INTO STRICT en FROM public.student_enrollments WHERE student_id='11111111-1111-4111-8111-111111111111';
 PERFORM schoolnet_private.annual_rollover_action_v9(en,ty,'propose',0,'leave');
 PERFORM schoolnet_private.annual_rollover_action_v9(en,ty,'approve',1);
END $$;
