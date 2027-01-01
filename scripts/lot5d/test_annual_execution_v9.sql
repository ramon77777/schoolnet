\set ON_ERROR_STOP on
BEGIN;
DO $$
DECLARE r text;
BEGIN
 IF current_database()<>'schoolnet_lot5d_ci' THEN RAISE EXCEPTION 'Recette jetable uniquement'; END IF;
 FOREACH r IN ARRAY ARRAY['anon','authenticated','service_role'] LOOP
  IF has_function_privilege(r,'schoolnet_private.finalize_lot5d_scoped_annual_v9(uuid,uuid,text,uuid,uuid,text)','EXECUTE')
   OR has_function_privilege(r,'schoolnet_private.annual_execution_plan_v9(uuid,uuid)','EXECUTE')
   OR has_function_privilege(r,'schoolnet_private.annual_sg_permit_valid_v9(public.student_enrollments)','EXECUTE')
   OR has_table_privilege(r,'schoolnet_private.annual_execution_receipts_v9','SELECT')
   OR has_table_privilege(r,'schoolnet_private.annual_sg_permits_v9','INSERT')
  THEN RAISE EXCEPTION 'Accès candidat %',r; END IF;
 END LOOP;
 IF NOT (SELECT bool_and(relrowsecurity) FROM pg_class WHERE oid IN('schoolnet_private.annual_execution_receipts_v9'::regclass,'schoolnet_private.annual_sg_permits_v9'::regclass)) THEN RAISE EXCEPTION 'RLS absente'; END IF;
 RAISE NOTICE 'PASS EXT-D01 ACL privées, RLS, aucune API de bascule';
END $$;
\ir prepare_annual_execution_v9.sql
CREATE TEMP TABLE extd_plan AS SELECT schoolnet_private.annual_execution_plan_v9('20252025-2025-4025-8025-202520252025','20262026-2026-4026-8026-202620262026') AS plan;
CREATE TEMP TABLE extd_e AS SELECT * FROM public.student_enrollments;
CREATE TEMP TABLE extd_events AS SELECT * FROM public.student_enrollment_events;
CREATE TEMP TABLE extd_a AS SELECT * FROM public.schoolnet_school_student_class_assignments;
CREATE TEMP TABLE extd_r AS SELECT * FROM public.class_students;
CREATE TEMP TABLE extd_p AS SELECT * FROM public.profiles;
CREATE TEMP TABLE extd_d AS SELECT * FROM schoolnet_private.annual_rollover_decisions_v9;
CREATE TEMP TABLE extd_de AS SELECT * FROM schoolnet_private.annual_rollover_decision_events_v9;
CREATE TEMP TABLE extd_links AS SELECT * FROM public.parent_links;
CREATE TEMP TABLE extd_res AS SELECT * FROM public.public_enrollment_request_resolutions;
CREATE TEMP TABLE extd_members AS SELECT * FROM public.schoolnet_school_memberships;
CREATE TEMP TABLE extd_classes AS SELECT * FROM public.classes;
CREATE TEMP TABLE extd_years AS SELECT * FROM public.school_years;
CREATE TEMP TABLE extd_auth AS SELECT * FROM auth.users;
DO $$
DECLARE sy uuid:='20252025-2025-4025-8025-202520252025'; ty uuid:='20262026-2026-4026-8026-202620262026';
 a uuid:='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'; op uuid:='d0000000-0000-4000-8000-000000000001'; h text; p jsonb;
BEGIN
 SELECT plan INTO p FROM extd_plan; h:=p->>'plan_digest';
 IF p->>'source_count'<>'5' OR p->>'re_enroll'<>'2' OR p->>'repeat'<>'2' OR p->>'leave'<>'1' OR h !~ '^[0-9a-f]{64}$'
 THEN RAISE EXCEPTION 'Plan incorrect %',p; END IF;
 PERFORM set_config('TimeZone','America/New_York',true);
 IF (schoolnet_private.annual_execution_plan_v9(sy,ty)->>'plan_digest') IS DISTINCT FROM h THEN RAISE EXCEPTION 'Empreinte dépendante du fuseau'; END IF;
 PERFORM set_config('TimeZone','UTC',true);
 BEGIN PERFORM schoolnet_private.finalize_lot5d_scoped_annual_v9(sy,ty,'2026-2027',a,op,repeat('0',64)); RAISE EXCEPTION 'Empreinte incorrecte acceptée'; EXCEPTION WHEN serialization_failure THEN NULL; END;
 BEGIN PERFORM schoolnet_private.finalize_lot5d_scoped_annual_v9(sy,ty,'2027-2028',a,op,h); RAISE EXCEPTION 'Confirmation incorrecte acceptée'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN
  PERFORM set_config('request.jwt.claim.sub','a0010000-0000-4000-8000-000000000001',true);
  PERFORM schoolnet_private.finalize_lot5d_scoped_annual_v9(sy,ty,'2026-2027',a,op,h); RAISE EXCEPTION 'Usurpation acceptée';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
  PERFORM set_config('request.jwt.claim.sub','a0020000-0000-4000-8000-000000000001',true);
  PERFORM schoolnet_private.finalize_lot5d_scoped_annual_v9(sy,ty,'2026-2027','a0020000-0000-4000-8000-000000000001',op,h); RAISE EXCEPTION 'Parent accepté';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 RAISE NOTICE 'PASS EXT-D02 plan exhaustif, confirmation exacte, acteur et empreinte obligatoires';
 BEGIN UPDATE public.schoolnet_school_memberships SET status='revoked',revoked_at=now() WHERE user_id='a0010000-0000-4000-8000-000000000001';
  PERFORM schoolnet_private.finalize_lot5d_scoped_annual_v9(sy,ty,'2026-2027',a,op,h); RAISE EXCEPTION 'Mandat révoqué accepté'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN DELETE FROM public.parent_links WHERE parent_id='a0020000-0000-4000-8000-000000000001';
  PERFORM schoolnet_private.finalize_lot5d_scoped_annual_v9(sy,ty,'2026-2027',a,op,h); RAISE EXCEPTION 'Lien révoqué accepté'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN UPDATE public.profiles SET class_name='Classe incompatible' WHERE id='44444444-4444-4444-8444-444444444444';
  PERFORM schoolnet_private.finalize_lot5d_scoped_annual_v9(sy,ty,'2026-2027',a,op,h); RAISE EXCEPTION 'Profil incohérent accepté'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN UPDATE schoolnet_private.annual_rollover_decision_events_v9 SET snapshot='{}' WHERE source_enrollment_id='b1000000-0000-4000-8000-000000000003' AND version=3;
  PERFORM schoolnet_private.finalize_lot5d_scoped_annual_v9(sy,ty,'2026-2027',a,op,h); RAISE EXCEPTION 'Audit incohérent accepté'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 RAISE NOTICE 'PASS EXT-D03 réévaluation mandats, famille, classe et preuve historique';
 BEGIN UPDATE public.classes SET name='Classe renommée' WHERE id='a1000000-0000-4000-8000-000000000002';
  PERFORM schoolnet_private.finalize_lot5d_scoped_annual_v9(sy,ty,'2026-2027',a,op,h); RAISE EXCEPTION 'Plan devenu périmé accepté'; EXCEPTION WHEN serialization_failure THEN NULL; END;
 BEGIN INSERT INTO public.student_enrollments(student_id,school_year_id,class_id,status) VALUES('22222222-2222-4222-8222-222222222222',ty,'c0260000-0000-4000-8000-000000000026','draft');
  PERFORM schoolnet_private.finalize_lot5d_scoped_annual_v9(sy,ty,'2026-2027',a,op,h); RAISE EXCEPTION 'Dossier cible accepté'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN INSERT INTO public.class_students(class_id,student_id) VALUES('c0260000-0000-4000-8000-000000000026','22222222-2222-4222-8222-222222222222');
  PERFORM schoolnet_private.finalize_lot5d_scoped_annual_v9(sy,ty,'2026-2027',a,op,h); RAISE EXCEPTION 'Affectation cible acceptée'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 RAISE NOTICE 'PASS EXT-D04 refus plan périmé, dossier et affectation préexistants';
 BEGIN INSERT INTO public.student_enrollments(student_id,school_year_id,class_id,status) VALUES('22222222-2222-4222-8222-222222222222',sy,'a2000000-0000-4000-8000-000000000001','active');
  RAISE EXCEPTION 'Admission SG générique acceptée'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN UPDATE public.school_years SET is_current=false WHERE id=sy;
  RAISE EXCEPTION 'Calendrier générique accepté'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN INSERT INTO public.class_students(class_id,student_id) VALUES('a2000000-0000-4000-8000-000000000001','22222222-2222-4222-8222-222222222222');
  RAISE EXCEPTION 'Roster SG générique accepté'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 RAISE NOTICE 'PASS EXT-D05 gardes SG et calendrier inchangées hors autorisation';
END $$;
-- Force an error after several actual writes (enrollments, SG permit,
-- roster, S3-C and calendar), then verify transaction restoration.
CREATE FUNCTION pg_temp.extd_fault() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN IF NEW.source_enrollment_id='b1000000-0000-4000-8000-000000000004' THEN RAISE EXCEPTION 'EXTD_FIXTURE_FAULT'; END IF; RETURN NEW; END $$;
CREATE TRIGGER extd_fault AFTER INSERT ON public.school_year_rollover_audit FOR EACH ROW EXECUTE FUNCTION pg_temp.extd_fault();
DO $$
DECLARE h text:=(SELECT plan->>'plan_digest' FROM extd_plan);
BEGIN
 BEGIN
  PERFORM schoolnet_private.finalize_lot5d_scoped_annual_v9('20252025-2025-4025-8025-202520252025','20262026-2026-4026-8026-202620262026','2026-2027','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','d0000000-0000-4000-8000-000000000001',h);
  RAISE EXCEPTION 'Échec injecté non déclenché';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'EXTD_FIXTURE_FAULT' THEN RAISE; END IF; END;
 IF (SELECT schoolnet_private.annual_execution_plan_v9('20252025-2025-4025-8025-202520252025','20262026-2026-4026-8026-202620262026')->>'plan_digest') IS DISTINCT FROM h
 OR EXISTS(SELECT * FROM public.student_enrollments EXCEPT ALL SELECT * FROM extd_e)
 OR EXISTS(SELECT * FROM public.student_enrollment_events EXCEPT ALL SELECT * FROM extd_events)
 OR EXISTS(SELECT * FROM public.schoolnet_school_student_class_assignments EXCEPT ALL SELECT * FROM extd_a)
 OR EXISTS(SELECT * FROM public.class_students EXCEPT ALL SELECT * FROM extd_r)
 OR EXISTS(SELECT * FROM public.profiles EXCEPT ALL SELECT * FROM extd_p)
 OR EXISTS(SELECT * FROM public.school_years EXCEPT ALL SELECT * FROM extd_years)
 OR EXISTS(SELECT 1 FROM public.school_year_rollover_runs) OR EXISTS(SELECT 1 FROM public.school_year_rollover_audit)
 OR EXISTS(SELECT 1 FROM public.schoolnet_school_assignment_events) OR EXISTS(SELECT 1 FROM public.schoolnet_school_audit)
 OR EXISTS(SELECT 1 FROM schoolnet_private.s4e1_authority_events)
 OR EXISTS(SELECT 1 FROM schoolnet_private.annual_execution_receipts_v9) OR EXISTS(SELECT 1 FROM schoolnet_private.annual_sg_permits_v9)
 THEN RAISE EXCEPTION 'Écriture partielle après erreur'; END IF;
 RAISE NOTICE 'PASS EXT-D06 erreur injectée après écritures, annulation atomique complète';
END $$;
DROP TRIGGER extd_fault ON public.school_year_rollover_audit;
DO $$
DECLARE sy uuid:='20252025-2025-4025-8025-202520252025'; ty uuid:='20262026-2026-4026-8026-202620262026';
 a uuid:='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'; op uuid:='d0000000-0000-4000-8000-000000000001'; h text:=(SELECT plan->>'plan_digest' FROM extd_plan); r jsonb; again jsonb;
BEGIN
 r:=schoolnet_private.finalize_lot5d_scoped_annual_v9(sy,ty,'2026-2027',a,op,h);
 IF r->>'source_count'<>'5' OR r->>'re_enroll'<>'2' OR r->>'repeat'<>'2' OR r->>'leave'<>'1'
 OR (SELECT count(*) FROM public.student_enrollments WHERE school_year_id=sy AND status='completed')<>5
 OR (SELECT count(*) FROM public.student_enrollments WHERE school_year_id=ty AND status='active' AND enrolled_on='2026-09-01' AND admission_type='continuing')<>4
 OR EXISTS(SELECT 1 FROM public.student_enrollments WHERE school_year_id=ty AND student_id='55555555-5555-4555-8555-555555555555')
 OR NOT (SELECT is_current FROM public.school_years WHERE id=ty)
 OR (SELECT count(*) FROM public.school_years WHERE is_current)<>1
 THEN RAISE EXCEPTION 'Bascule incohérente %',r; END IF;
 RAISE NOTICE 'PASS EXT-D07 5 dossiers historiques clôturés, 2 promotions, 2 redoublements, 1 départ, année unique';
 IF (SELECT count(*) FROM public.schoolnet_school_student_class_assignments WHERE school_year_id=ty AND status='active')<>2
 OR (SELECT count(*) FROM public.schoolnet_school_assignment_events WHERE school_year_id=ty AND action='assigned' AND actor_id=a)<>2
 OR (SELECT count(*) FROM public.schoolnet_school_audit WHERE action='school_student_class_assigned' AND actor_id=a)<>2
 OR (SELECT count(*) FROM public.class_students cs JOIN public.classes c ON c.id=cs.class_id WHERE c.school_year_id=ty AND c.learning_context IN ('free_group','legacy_unclassified'))<>2
 OR EXISTS(SELECT 1 FROM public.class_students cs JOIN public.classes c ON c.id=cs.class_id WHERE c.school_year_id=ty AND c.learning_context='school')
 OR EXISTS(SELECT 1 FROM public.student_enrollments e JOIN public.classes c ON c.id=e.class_id WHERE e.school_year_id=ty AND e.status='active' AND (SELECT class_name FROM public.profiles p WHERE p.id=e.student_id) IS DISTINCT FROM c.name)
 OR (SELECT class_name FROM public.profiles WHERE id='55555555-5555-4555-8555-555555555555') IS NOT NULL
 OR EXISTS(SELECT 1 FROM schoolnet_private.sg_admission_intents) OR EXISTS(SELECT 1 FROM schoolnet_private.annual_sg_permits_v9)
 OR EXISTS(SELECT 1 FROM schoolnet_private.lot5d_year_switch_permits)
 THEN RAISE EXCEPTION 'Projection incohérente'; END IF;
 RAISE NOTICE 'PASS EXT-D08 projections S3-C et SG, aucun circuit d’admission ni privilège résiduel';
 IF EXISTS(SELECT 1 FROM extd_e a0 LEFT JOIN public.student_enrollments b ON b.id=a0.id
  WHERE (to_jsonb(a0)-ARRAY['status','updated_by','updated_at']) IS DISTINCT FROM (to_jsonb(b)-ARRAY['status','updated_by','updated_at']))
 OR EXISTS(SELECT * FROM extd_events EXCEPT ALL SELECT * FROM public.student_enrollment_events)
 OR (SELECT count(*) FROM public.student_enrollment_events)<>(SELECT count(*) FROM extd_events)+9
 OR EXISTS(SELECT * FROM extd_a EXCEPT ALL SELECT * FROM public.schoolnet_school_student_class_assignments)
 OR EXISTS(SELECT * FROM extd_r EXCEPT ALL SELECT * FROM public.class_students)
 OR EXISTS(SELECT * FROM extd_d EXCEPT ALL SELECT * FROM schoolnet_private.annual_rollover_decisions_v9)
 OR EXISTS(SELECT * FROM extd_de EXCEPT ALL SELECT * FROM schoolnet_private.annual_rollover_decision_events_v9)
 OR EXISTS(SELECT * FROM extd_links EXCEPT ALL SELECT * FROM public.parent_links)
 OR EXISTS(SELECT * FROM extd_res EXCEPT ALL SELECT * FROM public.public_enrollment_request_resolutions)
 OR EXISTS(SELECT * FROM extd_members EXCEPT ALL SELECT * FROM public.schoolnet_school_memberships)
 OR EXISTS(SELECT * FROM extd_classes EXCEPT ALL SELECT * FROM public.classes)
 OR EXISTS(SELECT * FROM extd_auth EXCEPT ALL SELECT * FROM auth.users)
 OR EXISTS(SELECT 1 FROM extd_p a0 LEFT JOIN public.profiles b ON b.id=a0.id WHERE (to_jsonb(a0)-ARRAY['class_name','updated_at']) IS DISTINCT FROM (to_jsonb(b)-ARRAY['class_name','updated_at']))
 OR (SELECT count(*) FROM public.school_year_rollover_audit)<>5
 OR (SELECT count(*) FROM schoolnet_private.annual_execution_receipts_v9)<>1
 THEN RAISE EXCEPTION 'Historique altéré'; END IF;
 RAISE NOTICE 'PASS EXT-D09 numéros, dates, identité, anciens événements, affectations, liens et décisions conservés';
 again:=schoolnet_private.finalize_lot5d_scoped_annual_v9(sy,ty,'2026-2027',a,op,h);
 IF again IS DISTINCT FROM r THEN RAISE EXCEPTION 'Réponse non idempotente'; END IF;
 BEGIN PERFORM schoolnet_private.finalize_lot5d_scoped_annual_v9(sy,ty,'2026-2027',a,'d0000000-0000-4000-8000-000000000002',h);
  RAISE EXCEPTION 'Deuxième opération acceptée'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN PERFORM schoolnet_private.finalize_lot5d_scoped_annual_v9(sy,ty,'2026-2027',a,op,repeat('1',64));
  RAISE EXCEPTION 'Autre empreinte acceptée'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN DELETE FROM schoolnet_private.annual_execution_receipts_v9; RAISE EXCEPTION 'Journal effaçable'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 RAISE NOTICE 'PASS EXT-D10 même clé même reçu, deuxième clé refusée, reçu immuable';
 IF (SELECT count(*) FROM schoolnet_private.s4e1_authority_events)<>2
 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.s4e1_authority_events WHERE kind='year' AND object_id=sy)
 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.s4e1_authority_events WHERE kind='year' AND object_id=ty)
 THEN RAISE EXCEPTION 'Invalider exactement les deux années du calendrier pédagogique'; END IF;
 RAISE NOTICE 'PASS EXT-D16 déclencheur S4-E.1 réel : deux invalidations et aucun événement résiduel après erreur';
END $$;
ROLLBACK;
DO $$ BEGIN
 IF (SELECT count(*) FROM public.student_enrollments)<>1 OR (SELECT count(*) FROM public.school_years WHERE is_current AND name='2025-2026')<>1
 OR EXISTS(SELECT 1 FROM public.school_year_rollover_runs) OR EXISTS(SELECT 1 FROM schoolnet_private.annual_execution_receipts_v9)
 OR EXISTS(SELECT 1 FROM schoolnet_private.annual_rollover_decisions_v9) OR EXISTS(SELECT 1 FROM public.schoolnet_school_assignment_events)
 OR EXISTS(SELECT 1 FROM schoolnet_private.annual_sg_permits_v9)
 OR EXISTS(SELECT 1 FROM schoolnet_private.s4e1_authority_events)
 THEN RAISE EXCEPTION 'Fixture non annulée'; END IF;
 RAISE NOTICE 'PASS EXT-D11 données transactionnelles fictives nettoyées';
END $$;
