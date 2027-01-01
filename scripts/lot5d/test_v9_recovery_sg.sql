\set ON_ERROR_STOP on
BEGIN;
DO $$ BEGIN
 IF current_database()<>'schoolnet_lot5d_recovery_ci' THEN RAISE EXCEPTION 'Recette jetable requise'; END IF;
END $$;
SELECT set_config('request.jwt.claim.sub','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',true);
DO $$
DECLARE
 actor uuid:='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
 student uuid:='11111111-1111-4111-8111-111111111111';
 sg_student uuid:='44444444-4444-4444-8444-444444444444';
 src_year uuid:='20252025-2025-4025-8025-202520252025';
 dst_year uuid:='20262026-2026-4026-8026-202620262026';
 src_class uuid:='c0250000-0000-4000-8000-000000000025';
 legacy_class uuid:='c0270000-0000-4000-8000-000000000027';
 sg_class uuid:='c0440000-0000-4000-8000-000000000044';
 op uuid:='10000000-0000-4000-8000-000000000301';
 source_id uuid;
 sg_before jsonb; sg_after jsonb; before_attempt jsonb; result jsonb;
BEGIN
 SELECT id INTO STRICT source_id FROM public.student_enrollments WHERE student_id=student AND school_year_id=src_year;
 INSERT INTO public.profiles(id,role,full_name,class_name) VALUES(sg_student,'student','Apprenant fictif SG','5e libre');
 INSERT INTO public.classes(id,level_id,name,school_year,school_year_id,learning_context,max_students)
 VALUES(sg_class,7,'5e libre','2026-2027',dst_year,'free_group',1);
 -- Admission SG vérifiée représentée par son intention transactionnelle réelle, puis supprimée.
 INSERT INTO schoolnet_private.sg_admission_intents VALUES(txid_current(),gen_random_uuid(),sg_student,sg_class);
 INSERT INTO public.student_enrollments(student_id,school_year_id,class_id,status) VALUES(sg_student,dst_year,sg_class,'active');
 INSERT INTO public.class_students(class_id,student_id) VALUES(sg_class,sg_student);
 DELETE FROM schoolnet_private.sg_admission_intents WHERE transaction_id=txid_current();
 SELECT jsonb_build_array(
 (SELECT to_jsonb(e) FROM public.student_enrollments e WHERE student_id=sg_student),
 (SELECT to_jsonb(c) FROM public.classes c WHERE id=sg_class),
 (SELECT to_jsonb(p) FROM public.profiles p WHERE id=sg_student),
 (SELECT to_jsonb(r) FROM public.class_students r WHERE student_id=sg_student),
 (SELECT jsonb_agg(to_jsonb(ev) ORDER BY ev.id) FROM public.student_enrollment_events ev
   JOIN public.student_enrollments e ON ev.enrollment_id=e.id WHERE e.student_id=sg_student),
 (SELECT jsonb_agg(to_jsonb(a) ORDER BY a.id) FROM public.schoolnet_school_student_class_assignments a)
 ) INTO sg_before;
 SELECT to_jsonb(e) INTO before_attempt FROM public.student_enrollments e WHERE id=source_id;
 BEGIN
  PERFORM schoolnet_private.recover_lot5d_enrollment(op,actor,source_id,student,src_year,src_class,dst_year,'re_enroll',sg_class,current_date);
  RAISE EXCEPTION 'ERREUR: cible SG acceptée';
 EXCEPTION WHEN SQLSTATE '22023' THEN
  IF SQLERRM NOT LIKE '%Classe cible hors registre%' THEN RAISE; END IF;
 END;
 IF (SELECT to_jsonb(e) FROM public.student_enrollments e WHERE id=source_id) IS DISTINCT FROM before_attempt THEN
  RAISE EXCEPTION 'ERREUR: source modifiée en cas de refus'; END IF;
 RAISE NOTICE 'PASS V9-SG-01 reprise legacy vers classe libre refusée';
 result:=schoolnet_private.recover_lot5d_enrollment(op,actor,source_id,student,src_year,src_class,dst_year,'re_enroll',legacy_class,current_date);
 IF result->>'new_registrations' IS DISTINCT FROM '1' THEN RAISE EXCEPTION 'Reprise legacy échouée'; END IF;
 SELECT jsonb_build_array(
 (SELECT to_jsonb(e) FROM public.student_enrollments e WHERE student_id=sg_student),
 (SELECT to_jsonb(c) FROM public.classes c WHERE id=sg_class),
 (SELECT to_jsonb(p) FROM public.profiles p WHERE id=sg_student),
 (SELECT to_jsonb(r) FROM public.class_students r WHERE student_id=sg_student),
 (SELECT jsonb_agg(to_jsonb(ev) ORDER BY ev.id) FROM public.student_enrollment_events ev
   JOIN public.student_enrollments e ON ev.enrollment_id=e.id WHERE e.student_id=sg_student),
 (SELECT jsonb_agg(to_jsonb(a) ORDER BY a.id) FROM public.schoolnet_school_student_class_assignments a)
 ) INTO sg_after;
 IF sg_before IS DISTINCT FROM sg_after THEN RAISE EXCEPTION 'ERREUR: périmètre SG ou officiel modifié'; END IF;
 RAISE NOTICE 'PASS V9-SG-02 réinscription legacy avec SG et établissement préservés';
END $$;
ROLLBACK;
