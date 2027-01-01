\set ON_ERROR_STOP on
BEGIN;
DO $$ BEGIN
 IF current_database()<>'schoolnet_lot5d_ci' THEN RAISE EXCEPTION 'Recette jetable uniquement'; END IF;
 IF has_function_privilege('authenticated','schoolnet_private.annual_rollover_action_v9(uuid,uuid,text,integer,text,uuid,text)','EXECUTE')
  OR has_function_privilege('anon','schoolnet_private.annual_rollover_list_v9(uuid,uuid,integer)','EXECUTE')
  OR has_function_privilege('service_role','schoolnet_private.annual_rollover_ready_v9(uuid,uuid)','EXECUTE')
  OR has_table_privilege('authenticated','schoolnet_private.annual_rollover_decisions_v9','SELECT')
  OR has_table_privilege('authenticated','schoolnet_private.annual_rollover_decision_events_v9','INSERT')
  OR NOT (SELECT bool_and(relrowsecurity) FROM pg_class WHERE oid IN ('schoolnet_private.annual_rollover_decisions_v9'::regclass,'schoolnet_private.annual_rollover_decision_events_v9'::regclass))
 THEN RAISE EXCEPTION 'ACL ouverte hors recette'; END IF;
 RAISE NOTICE 'PASS EXT-B01 candidat privé, RLS et API fermées';
END $$;
-- Grant only in this transaction to simulate a verified actor's gateway.
-- No transport or API grant occurs in the candidate file.
GRANT USAGE ON SCHEMA schoolnet_private TO authenticated;
GRANT EXECUTE ON FUNCTION schoolnet_private.annual_rollover_action_v9(uuid,uuid,text,integer,text,uuid,text),
 schoolnet_private.annual_rollover_list_v9(uuid,uuid,integer),schoolnet_private.annual_rollover_ready_v9(uuid,uuid) TO authenticated;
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
 INSERT INTO auth.users SELECT id,now(),now(),NULL FROM public.profiles;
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
CREATE TEMP TABLE extb_protected_before AS SELECT jsonb_build_array(
 (SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM public.student_enrollments x),
 (SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM public.student_enrollment_events x),
 (SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM public.school_years x),
 (SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM public.schoolnet_school_student_class_assignments x),
 (SELECT jsonb_agg(to_jsonb(x) ORDER BY class_id,student_id) FROM public.class_students x),
 (SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM public.profiles x),
 (SELECT jsonb_agg(to_jsonb(x) ORDER BY parent_id,student_id) FROM public.parent_links x),
 (SELECT jsonb_agg(to_jsonb(x) ORDER BY request_id) FROM public.public_enrollment_request_resolutions x),
 (SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM public.classes x)) AS fp;
SET LOCAL ROLE authenticated;
DO $$
DECLARE sy uuid:='20252025-2025-4025-8025-202520252025'; ty uuid:='20262026-2026-4026-8026-202620262026';
 sa_agent uuid:='a0010000-0000-4000-8000-000000000001'; sb_agent uuid:='a0010000-0000-4000-8000-000000000002';
 pa uuid:='a0020000-0000-4000-8000-000000000001'; pb uuid:='a0020000-0000-4000-8000-000000000002';
 fake uuid:='a0020000-0000-4000-8000-000000000003'; admin uuid:='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
 s2 uuid:='a1000000-0000-4000-8000-000000000002';
 s4 uuid:='a1000000-0000-4000-8000-000000000004'; f2 uuid:='a2000000-0000-4000-8000-000000000002';
 ea uuid:='b1000000-0000-4000-8000-000000000001'; eb uuid:='b1000000-0000-4000-8000-000000000002';
 ef uuid:='b1000000-0000-4000-8000-000000000003'; ef2 uuid:='b1000000-0000-4000-8000-000000000004';
 le uuid:=current_setting('fixture.legacy_en')::uuid; result jsonb;
BEGIN
 IF current_user<>'authenticated' THEN RAISE EXCEPTION 'wrong role'; END IF;
 BEGIN PERFORM 1 FROM schoolnet_private.annual_rollover_decisions_v9; RAISE EXCEPTION 'lecture directe acceptée'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN DELETE FROM schoolnet_private.annual_rollover_decision_events_v9; RAISE EXCEPTION 'suppression audit acceptée'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM set_config('request.jwt.claim.sub','',true);
 BEGIN PERFORM schoolnet_private.annual_rollover_list_v9(ty); RAISE EXCEPTION 'anonyme accepté'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
 BEGIN PERFORM schoolnet_private.annual_rollover_list_v9(ty); RAISE EXCEPTION 'élève accepté'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 RAISE NOTICE 'PASS EXT-B02 rôle API, refus accès direct, anonyme et élève';
 PERFORM set_config('request.jwt.claim.sub',sa_agent::text,true);
 result:=schoolnet_private.annual_rollover_list_v9(ty);
 IF jsonb_array_length(result)<>1 OR result->0->>'source_enrollment_id'<>ea::text OR result->0->'target_options'->0->>'id'<>s2::text THEN RAISE EXCEPTION 'liste A %',result; END IF;
 BEGIN PERFORM schoolnet_private.annual_rollover_action_v9(eb,ty,'propose',0,'re_enroll',s4); RAISE EXCEPTION 'autre école acceptée'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM schoolnet_private.annual_rollover_action_v9(ea,ty,'propose',0,'re_enroll',s4); RAISE EXCEPTION 'classe autre école acceptée'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN PERFORM schoolnet_private.annual_rollover_action_v9(ea,ty,'propose',0,'repeat',s2); RAISE EXCEPTION 'niveau invalide accepté'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 PERFORM schoolnet_private.annual_rollover_action_v9(ea,ty,'propose',0,'re_enroll',s2);
 BEGIN PERFORM schoolnet_private.annual_rollover_action_v9(ea,ty,'propose',0,'leave'); RAISE EXCEPTION 'version périmée acceptée'; EXCEPTION WHEN serialization_failure THEN NULL; END;
 PERFORM schoolnet_private.annual_rollover_action_v9(ea,ty,'approve',1);
 RAISE NOTICE 'PASS EXT-B03 école A cloisonnée, proposition et validation versionnées';
 PERFORM set_config('request.jwt.claim.sub',admin::text,true);
 BEGIN PERFORM schoolnet_private.annual_rollover_action_v9(eb,ty,'propose',0,'re_enroll',s4); RAISE EXCEPTION 'admin central substitué au responsable'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM schoolnet_private.annual_rollover_action_v9(ea,ty,'approve',2); RAISE EXCEPTION 'admin central substitué'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 result:=schoolnet_private.annual_rollover_list_v9(ty,NULL,1);
 IF jsonb_array_length(result)<>1 OR jsonb_array_length(schoolnet_private.annual_rollover_list_v9(ty,(result->0->>'source_enrollment_id')::uuid,100))<>4 THEN RAISE EXCEPTION 'pagination'; END IF;
 BEGIN PERFORM schoolnet_private.annual_rollover_ready_v9(sy,ty); RAISE EXCEPTION 'plan incomplet accepté'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 PERFORM schoolnet_private.annual_rollover_action_v9(le,ty,'propose',0,'leave');
 PERFORM schoolnet_private.annual_rollover_action_v9(le,ty,'approve',1);
 PERFORM schoolnet_private.annual_rollover_action_v9(ef,ty,'propose',0,'re_enroll',f2);
 PERFORM schoolnet_private.annual_rollover_action_v9(ef2,ty,'propose',0,'re_enroll',f2);
 BEGIN PERFORM schoolnet_private.annual_rollover_action_v9(ef,ty,'verify',1,NULL,NULL,'Vérification fictive'); RAISE EXCEPTION 'sans parent accepté'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN PERFORM schoolnet_private.annual_rollover_action_v9(ef,ty,'confirm',1); RAISE EXCEPTION 'admin usurpe parent'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 RAISE NOTICE 'PASS EXT-B04 central coordonne sans usurper les validations locales ou familiales';
 PERFORM set_config('request.jwt.claim.sub',sb_agent::text,true);
 result:=schoolnet_private.annual_rollover_list_v9(ty);
 IF jsonb_array_length(result)<>1 OR result->0->>'source_enrollment_id'<>eb::text THEN RAISE EXCEPTION 'liste B'; END IF;
 PERFORM schoolnet_private.annual_rollover_action_v9(eb,ty,'propose',0,'re_enroll',s4);
 PERFORM schoolnet_private.annual_rollover_action_v9(eb,ty,'approve',1);
 PERFORM set_config('request.jwt.claim.sub',fake::text,true);
 IF schoolnet_private.annual_rollover_list_v9(ty)<>'[]'::jsonb THEN RAISE EXCEPTION 'fuite sans preuve'; END IF;
 BEGIN PERFORM schoolnet_private.annual_rollover_action_v9(ef,ty,'confirm',1); RAISE EXCEPTION 'lien non vérifié accepté'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM set_config('request.jwt.claim.sub',pa::text,true);
 result:=schoolnet_private.annual_rollover_list_v9(ty);
 IF jsonb_array_length(result)<>1 OR result->0->>'source_enrollment_id'<>ef::text OR result->0->'target_options'<>'[]'::jsonb OR result->0 ? 'verification_note' OR result->0 ? 'family_by' THEN RAISE EXCEPTION 'fuite familiale %',result; END IF;
 BEGIN PERFORM schoolnet_private.annual_rollover_action_v9(ef2,ty,'confirm',1); RAISE EXCEPTION 'autre enfant accepté'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM schoolnet_private.annual_rollover_action_v9(ef,ty,'propose',1,'leave'); RAISE EXCEPTION 'parent propose'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM schoolnet_private.annual_rollover_action_v9(ef,ty,'confirm',1);
 RAISE NOTICE 'PASS EXT-B05 parent vérifié, périmètre enfant et aucune note administrative';
 PERFORM set_config('request.jwt.claim.sub',admin::text,true);
 BEGIN PERFORM schoolnet_private.annual_rollover_action_v9(ef,ty,'verify',2,NULL,NULL,'court'); RAISE EXCEPTION 'note invalide acceptée'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 PERFORM schoolnet_private.annual_rollover_action_v9(ef,ty,'verify',2,NULL,NULL,'Vérification familiale fictive');
 PERFORM set_config('request.jwt.claim.sub',pa::text,true);
 PERFORM schoolnet_private.annual_rollover_action_v9(ef,ty,'withdraw',3);
 PERFORM set_config('request.jwt.claim.sub',admin::text,true);
 BEGIN PERFORM schoolnet_private.annual_rollover_action_v9(ef,ty,'verify',4,NULL,NULL,'Vérification familiale fictive'); RAISE EXCEPTION 'retrait ignoré'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 PERFORM schoolnet_private.annual_rollover_action_v9(ef,ty,'propose',4,'re_enroll',f2);
 BEGIN PERFORM schoolnet_private.annual_rollover_action_v9(ef,ty,'verify',5,NULL,NULL,'Vérification familiale fictive'); RAISE EXCEPTION 'ancienne confirmation recyclée'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 PERFORM set_config('request.jwt.claim.sub',pa::text,true);
 PERFORM schoolnet_private.annual_rollover_action_v9(ef,ty,'confirm',5);
 PERFORM set_config('request.jwt.claim.sub',admin::text,true);
 PERFORM schoolnet_private.annual_rollover_action_v9(ef,ty,'verify',6,NULL,NULL,'Vérification familiale fictive');
 RAISE NOTICE 'PASS EXT-B06 retrait révocable, note requise et nouvelle version sans ancien accord';
 PERFORM set_config('request.jwt.claim.sub',pb::text,true);
 PERFORM schoolnet_private.annual_rollover_action_v9(ef2,ty,'decline',1);
 PERFORM set_config('request.jwt.claim.sub',admin::text,true);
 BEGIN PERFORM schoolnet_private.annual_rollover_ready_v9(sy,ty); RAISE EXCEPTION 'refus familial ignoré'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 PERFORM schoolnet_private.annual_rollover_action_v9(ef2,ty,'propose',2,'re_enroll',f2);
 PERFORM set_config('request.jwt.claim.sub',pb::text,true);
 PERFORM schoolnet_private.annual_rollover_action_v9(ef2,ty,'confirm',3);
 PERFORM set_config('request.jwt.claim.sub',admin::text,true);
 PERFORM schoolnet_private.annual_rollover_action_v9(ef2,ty,'verify',4,NULL,NULL,'Vérification familiale fictive');
 BEGIN PERFORM schoolnet_private.annual_rollover_ready_v9(sy,ty); RAISE EXCEPTION 'capacité dépassée acceptée'; EXCEPTION WHEN invalid_parameter_value THEN IF SQLERRM NOT LIKE '%Capacité cumulée%' THEN RAISE; END IF; END;
 PERFORM schoolnet_private.annual_rollover_action_v9(ef2,ty,'propose',5,'leave');
 PERFORM set_config('request.jwt.claim.sub',pb::text,true);
 PERFORM schoolnet_private.annual_rollover_action_v9(ef2,ty,'confirm',6);
 PERFORM set_config('request.jwt.claim.sub',admin::text,true);
 PERFORM schoolnet_private.annual_rollover_action_v9(ef2,ty,'verify',7,NULL,NULL,'Vérification familiale fictive');
 result:=schoolnet_private.annual_rollover_ready_v9(sy,ty);
 IF result IS DISTINCT FROM '{"structurally_valid":true,"can_write":false,"source_count":5,"re_enroll":3,"repeat":0,"leave":2,"decisions_verified":true,"can_write_enrollments":false,"activation_required":true}'::jsonb
 THEN RAISE EXCEPTION 'préparation globale %',result; END IF;
 RAISE NOTICE 'PASS EXT-B07 refus familial, conflit capacité, plan global vérifié sans bascule';
END $$;
RESET ROLE;
-- Revoke after approval; subtransactions must invalidate readiness and restore
-- the exact fixture data. These mutations never touch production.
DO $$
DECLARE sy uuid:='20252025-2025-4025-8025-202520252025'; ty uuid:='20262026-2026-4026-8026-202620262026';
 sa_agent uuid:='a0010000-0000-4000-8000-000000000001'; pa uuid:='a0020000-0000-4000-8000-000000000001';
 fr uuid:='44444444-4444-4444-8444-444444444444'; ea uuid:='b1000000-0000-4000-8000-000000000001'; ef uuid:='b1000000-0000-4000-8000-000000000003';
 admin uuid:='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'; fp jsonb; result jsonb;
BEGIN
 PERFORM set_config('request.jwt.claim.sub',admin::text,true);
 BEGIN
  UPDATE public.schoolnet_school_memberships SET status='revoked',revoked_at=now() WHERE user_id=sa_agent;
  PERFORM schoolnet_private.annual_rollover_ready_v9(sy,ty); RAISE EXCEPTION 'mandat révoqué accepté';
 EXCEPTION WHEN invalid_parameter_value THEN IF SQLERRM NOT LIKE '%habilitations%' THEN RAISE; END IF; END;
 BEGIN
  DELETE FROM public.parent_links WHERE parent_id=pa AND student_id=fr;
  PERFORM schoolnet_private.annual_rollover_ready_v9(sy,ty); RAISE EXCEPTION 'lien révoqué accepté';
 EXCEPTION WHEN invalid_parameter_value THEN IF SQLERRM NOT LIKE '%habilitations%' THEN RAISE; END IF; END;
 BEGIN
  UPDATE auth.users SET banned_until=now()+interval '1 day' WHERE id=pa;
  PERFORM schoolnet_private.annual_rollover_ready_v9(sy,ty); RAISE EXCEPTION 'compte suspendu accepté';
 EXCEPTION WHEN invalid_parameter_value THEN IF SQLERRM NOT LIKE '%habilitations%' THEN RAISE; END IF; END;
 BEGIN
  UPDATE public.profiles SET child_ids='{}' WHERE id=pa;
  PERFORM schoolnet_private.annual_rollover_ready_v9(sy,ty); RAISE EXCEPTION 'lien incohérent accepté';
 EXCEPTION WHEN invalid_parameter_value THEN IF SQLERRM NOT LIKE '%habilitations%' THEN RAISE; END IF; END;
 RAISE NOTICE 'PASS EXT-B08 mandats, liens et comptes recontrôlés après validation';
 IF EXISTS(SELECT 1 FROM schoolnet_private.annual_rollover_decisions_v9 d WHERE d.version<>
    (SELECT count(*) FROM schoolnet_private.annual_rollover_decision_events_v9 e WHERE e.source_enrollment_id=d.source_enrollment_id AND e.target_year_id=d.target_year_id))
  OR (SELECT count(*) FROM schoolnet_private.annual_rollover_decision_events_v9 WHERE source_enrollment_id=ef)<>7
  OR (SELECT count(*) FROM schoolnet_private.annual_rollover_decision_events_v9 WHERE source_enrollment_id=ea)<>2 THEN RAISE EXCEPTION 'audit incomplet'; END IF;
 RAISE NOTICE 'PASS EXT-B09 audit séquentiel de chaque transition réussie, échecs non persistés';
 SELECT jsonb_build_array(
 (SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM public.student_enrollments x),
 (SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM public.student_enrollment_events x),
 (SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM public.school_years x),
 (SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM public.schoolnet_school_student_class_assignments x),
 (SELECT jsonb_agg(to_jsonb(x) ORDER BY class_id,student_id) FROM public.class_students x),
 (SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM public.profiles x),
 (SELECT jsonb_agg(to_jsonb(x) ORDER BY parent_id,student_id) FROM public.parent_links x),
 (SELECT jsonb_agg(to_jsonb(x) ORDER BY request_id) FROM public.public_enrollment_request_resolutions x),
 (SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM public.classes x)) INTO fp;
 IF fp IS DISTINCT FROM (SELECT b.fp FROM extb_protected_before b) OR EXISTS(SELECT 1 FROM schoolnet_private.sg_admission_intents) THEN RAISE EXCEPTION 'données métier changées'; END IF;
 RAISE NOTICE 'PASS EXT-B10 empreintes registres, profils, liens, classes et calendrier conservées';
END $$;
ROLLBACK;
DO $$ BEGIN
 IF EXISTS(SELECT 1 FROM schoolnet_private.annual_rollover_decisions_v9) OR EXISTS(SELECT 1 FROM schoolnet_private.annual_rollover_decision_events_v9)
 OR EXISTS(SELECT 1 FROM public.profiles WHERE id='a0010000-0000-4000-8000-000000000001')
 OR has_function_privilege('authenticated','schoolnet_private.annual_rollover_action_v9(uuid,uuid,text,integer,text,uuid,text)','EXECUTE')
 THEN RAISE EXCEPTION 'fixtures non nettoyées'; END IF;
 RAISE NOTICE 'PASS EXT-B11 fixtures et droits temporaires annulés';
END $$;
