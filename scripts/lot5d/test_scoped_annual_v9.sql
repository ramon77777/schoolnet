\set ON_ERROR_STOP on
BEGIN;
SELECT set_config('request.jwt.claim.sub','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',true);
DO $$
DECLARE
 actor uuid:='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
 sy uuid:='20252025-2025-4025-8025-202520252025'; ty uuid:='20262026-2026-4026-8026-202620262026';
 sa uuid:='99999999-9999-4999-8999-999999999999'; sb uuid:='88888888-8888-4888-8888-888888888888';
 stu uuid:='33333333-3333-4333-8333-333333333333'; fr uuid:='44444444-4444-4444-8444-444444444444'; fr2 uuid:='55555555-5555-4555-8555-555555555555';
 s1 uuid:='a1000000-0000-4000-8000-000000000001'; s2 uuid:='a1000000-0000-4000-8000-000000000002'; s3 uuid:='a1000000-0000-4000-8000-000000000003';
 f1 uuid:='a2000000-0000-4000-8000-000000000001'; f2 uuid:='a2000000-0000-4000-8000-000000000002';
 legacy_en uuid; school_en uuid; sg_en uuid; sg2_en uuid;
 choices jsonb; bad jsonb; result jsonb; before_data jsonb; after_data jsonb;
BEGIN
 IF current_database()<>'schoolnet_lot5d_ci' THEN RAISE EXCEPTION 'Recette jetable uniquement'; END IF;
 INSERT INTO public.profiles(id,role,full_name,class_name) VALUES(stu,'student','Élève fictif établissement','6e A'),(fr,'student','Élève fictif SG','6e libre'),(fr2,'student','Deuxième fictif SG','6e libre');
 INSERT INTO public.schoolnet_schools VALUES(sa,'active'),(sb,'active');
 INSERT INTO public.schoolnet_school_memberships VALUES(sa,stu,'student','active',NULL);
 INSERT INTO public.classes(id,level_id,name,school_year,school_year_id,learning_context,school_id,max_students) VALUES
 (s1,6,'6e A','2025-2026',sy,'school',sa,NULL),(s2,7,'5e A','2026-2027',ty,'school',sa,NULL),
 (s3,7,'5e A','2026-2027',ty,'school',sb,NULL),(f1,6,'6e libre','2025-2026',sy,'free_group',NULL,15),
 (f2,7,'5e libre','2026-2027',ty,'free_group',NULL,1);
 INSERT INTO public.student_enrollments(student_id,school_year_id,class_id,status) VALUES(stu,sy,s1,'active') RETURNING id INTO school_en;
 INSERT INTO public.schoolnet_school_student_class_assignments(school_id,class_id,school_year_id,student_id) VALUES(sa,s1,sy,stu);
 -- Reuse actual SG intent/trigger for fictitious source admission only.
 INSERT INTO schoolnet_private.sg_admission_intents VALUES(txid_current(),gen_random_uuid(),fr,f1);
 INSERT INTO public.student_enrollments(student_id,school_year_id,class_id,status) VALUES(fr,sy,f1,'active') RETURNING id INTO sg_en;
 INSERT INTO public.class_students(class_id,student_id) VALUES(f1,fr);
 DELETE FROM schoolnet_private.sg_admission_intents WHERE transaction_id=txid_current();
 SELECT id INTO STRICT legacy_en FROM public.student_enrollments WHERE student_id='11111111-1111-4111-8111-111111111111';
 choices:=jsonb_build_array(jsonb_build_object('source_enrollment_id',legacy_en,'decision','leave','target_class_id',NULL),
   jsonb_build_object('source_enrollment_id',school_en,'decision','re_enroll','target_class_id',s2),
   jsonb_build_object('source_enrollment_id',sg_en,'decision','re_enroll','target_class_id',f2));
 SELECT jsonb_build_array((SELECT jsonb_agg(to_jsonb(e) ORDER BY id) FROM public.student_enrollments e),(SELECT jsonb_agg(to_jsonb(y) ORDER BY id) FROM public.school_years y),
 (SELECT jsonb_agg(to_jsonb(a) ORDER BY id) FROM public.schoolnet_school_student_class_assignments a),(SELECT jsonb_agg(to_jsonb(r) ORDER BY class_id,student_id) FROM public.class_students r),
 (SELECT jsonb_agg(to_jsonb(v) ORDER BY id) FROM public.student_enrollment_events v)) INTO before_data;
 result:=schoolnet_private.review_lot5d_scoped_annual(sy,ty,choices,actor);
 IF result IS DISTINCT FROM '{"structurally_valid":true,"can_write":false,"source_count":3,"re_enroll":2,"repeat":0,"leave":1}'::jsonb THEN RAISE EXCEPTION 'Plan inattendu %',result; END IF;
 RAISE NOTICE 'PASS EXT-01 trois périmètres, plan structurel sans droit d écriture';
 BEGIN PERFORM schoolnet_private.review_lot5d_scoped_annual(sy,ty,choices,stu); RAISE EXCEPTION 'acteur usurpé accepté';
 EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
 IF has_function_privilege('authenticated','schoolnet_private.review_lot5d_scoped_annual(uuid,uuid,jsonb,uuid)','EXECUTE') OR has_function_privilege('anon','schoolnet_private.review_lot5d_scoped_annual(uuid,uuid,jsonb,uuid)','EXECUTE') THEN RAISE EXCEPTION 'API privée exposée'; END IF;
 RAISE NOTICE 'PASS EXT-02 acteurs et droits API fermés';
 bad:=jsonb_set(choices,'{1,target_class_id}',to_jsonb(s3));
 BEGIN PERFORM schoolnet_private.review_lot5d_scoped_annual(sy,ty,bad,actor); RAISE EXCEPTION 'autre établissement accepté';
 EXCEPTION WHEN SQLSTATE '22023' THEN IF SQLERRM NOT LIKE '%Destination hors périmètre%' THEN RAISE; END IF; END;
 bad:=jsonb_set(choices,'{2,target_class_id}',to_jsonb(s2));
 BEGIN PERFORM schoolnet_private.review_lot5d_scoped_annual(sy,ty,bad,actor); RAISE EXCEPTION 'SG vers établissement accepté';
 EXCEPTION WHEN SQLSTATE '22023' THEN IF SQLERRM NOT LIKE '%Destination hors périmètre%' THEN RAISE; END IF; END;
 RAISE NOTICE 'PASS EXT-03/04 cloisonnement école/SG';
 BEGIN PERFORM schoolnet_private.review_lot5d_scoped_annual(sy,ty,choices-0,actor); RAISE EXCEPTION 'choix incomplet accepté';
 EXCEPTION WHEN SQLSTATE '22023' THEN IF SQLERRM NOT LIKE '%Décisions manquantes%' THEN RAISE; END IF; END;
 RAISE NOTICE 'PASS EXT-05 décision explicite pour chaque actif';
 BEGIN
  UPDATE public.schoolnet_school_memberships SET status='revoked',revoked_at=now() WHERE user_id=stu;
  PERFORM schoolnet_private.review_lot5d_scoped_annual(sy,ty,choices,actor); RAISE EXCEPTION 'affiliation inactive acceptée';
 EXCEPTION WHEN SQLSTATE '22023' THEN IF SQLERRM NOT LIKE '%Affiliation ou affectation%' THEN RAISE; END IF; END;
 RAISE NOTICE 'PASS EXT-06 affiliation révoquée refusée';
 BEGIN
  INSERT INTO schoolnet_private.sg_admission_intents VALUES(txid_current(),gen_random_uuid(),fr2,f1);
  INSERT INTO public.student_enrollments(student_id,school_year_id,class_id,status) VALUES(fr2,sy,f1,'active') RETURNING id INTO sg2_en;
  INSERT INTO public.class_students(class_id,student_id) VALUES(f1,fr2);
  DELETE FROM schoolnet_private.sg_admission_intents WHERE transaction_id=txid_current();
  PERFORM schoolnet_private.review_lot5d_scoped_annual(sy,ty,choices||jsonb_build_array(jsonb_build_object('source_enrollment_id',sg2_en,'decision','re_enroll','target_class_id',f2)),actor);
  RAISE EXCEPTION 'capacité dépassée acceptée';
 EXCEPTION WHEN SQLSTATE '22023' THEN IF SQLERRM NOT LIKE '%Capacité cumulée%' THEN RAISE; END IF; END;
 RAISE NOTICE 'PASS EXT-07 cumul des propositions limité par capacité';
 BEGIN
  INSERT INTO public.class_students(class_id,student_id) VALUES('c0260000-0000-4000-8000-000000000026','22222222-2222-4222-8222-222222222222');
  PERFORM schoolnet_private.review_lot5d_scoped_annual(sy,ty,choices,actor); RAISE EXCEPTION 'affectation cible acceptée';
 EXCEPTION WHEN SQLSTATE '22023' THEN IF SQLERRM NOT LIKE '%Affectations cible%' THEN RAISE; END IF; END;
 RAISE NOTICE 'PASS EXT-08 affectation cible existante refusée';
 BEGIN
  INSERT INTO public.student_enrollments(student_id,school_year_id,class_id,status) VALUES('22222222-2222-4222-8222-222222222222',ty,'c0260000-0000-4000-8000-000000000026','draft');
  PERFORM schoolnet_private.review_lot5d_scoped_annual(sy,ty,choices,actor); RAISE EXCEPTION 'dossier cible accepté';
 EXCEPTION WHEN SQLSTATE '22023' THEN IF SQLERRM NOT LIKE '%Registre à rapprocher%' THEN RAISE; END IF; END;
 RAISE NOTICE 'PASS EXT-09 même un brouillon cible bloque';
 SELECT jsonb_build_array((SELECT jsonb_agg(to_jsonb(e) ORDER BY id) FROM public.student_enrollments e),(SELECT jsonb_agg(to_jsonb(y) ORDER BY id) FROM public.school_years y),
 (SELECT jsonb_agg(to_jsonb(a) ORDER BY id) FROM public.schoolnet_school_student_class_assignments a),(SELECT jsonb_agg(to_jsonb(r) ORDER BY class_id,student_id) FROM public.class_students r),
 (SELECT jsonb_agg(to_jsonb(v) ORDER BY id) FROM public.student_enrollment_events v)) INTO after_data;
 IF before_data IS DISTINCT FROM after_data THEN RAISE EXCEPTION 'Empreinte modifiée'; END IF;
 RAISE NOTICE 'PASS EXT-10 aucun registre, calendrier, événement ou roster modifié';
END $$;
ROLLBACK;
