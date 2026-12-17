\set ON_ERROR_STOP on
BEGIN;
CREATE TEMP TABLE recovery_test_session (id integer);
CREATE FUNCTION pg_temp.check_result(p_ok boolean,p_label text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'ECHEC %',p_label; END IF;
  RAISE NOTICE 'PASS %',p_label;
END $$;
CREATE FUNCTION pg_temp.snapshot() RETURNS jsonb LANGUAGE sql AS $$
 SELECT jsonb_build_object(
   'years',(SELECT jsonb_agg(to_jsonb(y) ORDER BY id) FROM public.school_years y),
   'classes',(SELECT jsonb_agg(to_jsonb(c) ORDER BY id) FROM public.classes c),
   'enrollments',(SELECT jsonb_agg(to_jsonb(e) ORDER BY id) FROM public.student_enrollments e),
   'events',(SELECT jsonb_agg(to_jsonb(e) ORDER BY id) FROM public.student_enrollment_events e),
   'memberships',(SELECT jsonb_agg(to_jsonb(c) ORDER BY class_id,student_id) FROM public.class_students c),
   'profiles',(SELECT jsonb_agg(to_jsonb(p) ORDER BY id) FROM public.profiles p),
   'official',(SELECT jsonb_agg(to_jsonb(a) ORDER BY id) FROM public.schoolnet_school_student_class_assignments a),
   'receipts',(SELECT jsonb_agg(to_jsonb(r) ORDER BY operation_id) FROM schoolnet_private.lot5d_recovery_receipts r))
$$;
CREATE FUNCTION pg_temp.recover(
 p_operation uuid DEFAULT '10000000-0000-4000-8000-000000000001',
 p_actor uuid DEFAULT 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
 p_decision text DEFAULT 're_enroll',
 p_class uuid DEFAULT 'c0270000-0000-4000-8000-000000000027',
 p_date date DEFAULT current_date,
 p_year uuid DEFAULT '20262026-2026-4026-8026-202620262026',
 p_origin uuid DEFAULT 'c0250000-0000-4000-8000-000000000025'
) RETURNS jsonb LANGUAGE sql AS $$
 SELECT schoolnet_private.recover_lot5d_enrollment(
   p_operation,p_actor,
   (SELECT id FROM public.student_enrollments WHERE student_id='11111111-1111-4111-8111-111111111111'
     AND school_year_id='20252025-2025-4025-8025-202520252025'),
   '11111111-1111-4111-8111-111111111111','20252025-2025-4025-8025-202520252025',p_origin,
   p_year,p_decision,p_class,p_date)
$$;
DO $$
DECLARE s jsonb; r jsonb;
BEGIN
  PERFORM pg_temp.check_result(NOT has_function_privilege('anon','schoolnet_private.recover_lot5d_enrollment(uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,uuid,date)','EXECUTE')
    AND NOT has_function_privilege('authenticated','schoolnet_private.recover_lot5d_enrollment(uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,uuid,date)','EXECUTE')
    AND NOT has_function_privilege('service_role','schoolnet_private.recover_lot5d_enrollment(uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,uuid,date)','EXECUTE')
    AND NOT has_table_privilege('authenticated','schoolnet_private.lot5d_recovery_receipts','SELECT,INSERT,UPDATE,DELETE'),
    '01 privileges API fermés');
  s:=pg_temp.snapshot();
  -- Les claims sont simulés par le rôle propriétaire du banc de test.
  BEGIN PERFORM pg_temp.recover(); RAISE EXCEPTION 'appel anonyme accepté';
  EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
  PERFORM pg_temp.check_result(pg_temp.snapshot()=s,'02 absence de session refusée');
  PERFORM set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
  BEGIN PERFORM pg_temp.recover(p_actor=>'11111111-1111-4111-8111-111111111111'); RAISE EXCEPTION 'élève accepté';
  EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
  PERFORM pg_temp.check_result(pg_temp.snapshot()=s,'03 élève refusé');
  PERFORM set_config('request.jwt.claim.sub','dddddddd-dddd-4ddd-8ddd-dddddddddddd',true);
  BEGIN PERFORM pg_temp.recover(p_actor=>'dddddddd-dddd-4ddd-8ddd-dddddddddddd'); RAISE EXCEPTION 'responsable accepté';
  EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
  PERFORM pg_temp.check_result(pg_temp.snapshot()=s,'04 responsable local refusé');
  PERFORM set_config('request.jwt.claim.sub','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',true);
  BEGIN PERFORM pg_temp.recover(p_actor=>'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'); RAISE EXCEPTION 'acteur usurpé';
  EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
  PERFORM pg_temp.check_result(pg_temp.snapshot()=s,'05 acteur usurpé refusé');
  BEGIN PERFORM pg_temp.recover(p_class=>NULL); RAISE EXCEPTION 'classe manquante acceptée';
  EXCEPTION WHEN SQLSTATE '22023' THEN NULL; END;
  PERFORM pg_temp.check_result(pg_temp.snapshot()=s,'06 décision incomplète refusée');
  BEGIN PERFORM pg_temp.recover(p_class=>'c0260000-0000-4000-8000-000000000026'); RAISE EXCEPTION 'promotion latérale acceptée';
  EXCEPTION WHEN SQLSTATE '22023' THEN NULL; END;
  PERFORM pg_temp.check_result(pg_temp.snapshot()=s,'07 promotion au même niveau refusée');
  BEGIN PERFORM pg_temp.recover(p_class=>'c0990000-0000-4000-8000-000000000099'); RAISE EXCEPTION 'classe officielle acceptée';
  EXCEPTION WHEN SQLSTATE '22023' THEN NULL; END;
  PERFORM pg_temp.check_result(pg_temp.snapshot()=s,'08 classe officielle refusée');
  BEGIN PERFORM pg_temp.recover(p_year=>'20272027-2027-4027-8027-202720272027'); RAISE EXCEPTION 'année future acceptée';
  EXCEPTION WHEN SQLSTATE '22023' THEN NULL; END;
  PERFORM pg_temp.check_result(pg_temp.snapshot()=s,'09 année future refusée');
  BEGIN PERFORM pg_temp.recover(p_date=>current_date+1); RAISE EXCEPTION 'date future acceptée';
  EXCEPTION WHEN SQLSTATE '22023' THEN NULL; END;
  PERFORM pg_temp.check_result(pg_temp.snapshot()=s,'10 date future refusée');
  BEGIN PERFORM pg_temp.recover(p_origin=>'c0260000-0000-4000-8000-000000000026'); RAISE EXCEPTION 'source périmée acceptée';
  EXCEPTION WHEN SQLSTATE '22023' THEN NULL; END;
  PERFORM pg_temp.check_result(pg_temp.snapshot()=s,'11 source périmée refusée');
  BEGIN
    INSERT INTO public.student_enrollments(student_id,school_year_id,class_id,status)
      VALUES('11111111-1111-4111-8111-111111111111','20262026-2026-4026-8026-202620262026',
        'c0270000-0000-4000-8000-000000000027','draft');
    PERFORM pg_temp.recover(); RAISE EXCEPTION 'doublon accepté';
  EXCEPTION WHEN SQLSTATE '23505' THEN NULL; END;
  PERFORM pg_temp.check_result(pg_temp.snapshot()=s,'12 dossier cible du même élève refusé et état restauré');
  BEGIN
    INSERT INTO public.schoolnet_school_student_class_assignments(school_year_id,school_id,class_id,student_id)
      VALUES('20262026-2026-4026-8026-202620262026','99999999-9999-4999-8999-999999999999',
        'c0990000-0000-4000-8000-000000000099','11111111-1111-4111-8111-111111111111');
    PERFORM pg_temp.recover(); RAISE EXCEPTION 'lien officiel accepté';
  EXCEPTION WHEN SQLSTATE '22023' THEN NULL; END;
  PERFORM pg_temp.check_result(pg_temp.snapshot()=s,'13 conflit affectation officielle refusé');
  BEGIN
    INSERT INTO public.class_students(class_id,student_id) VALUES(
      'c0260000-0000-4000-8000-000000000026','11111111-1111-4111-8111-111111111111');
    PERFORM pg_temp.recover(); RAISE EXCEPTION 'affectation existante acceptée';
  EXCEPTION WHEN SQLSTATE '22023' THEN NULL; END;
  PERFORM pg_temp.check_result(pg_temp.snapshot()=s,'14 affectation cible existante refusée');
  -- Deux branches métier alternatives sont essayées puis annulées indépendamment.
  BEGIN
    r:=pg_temp.recover(p_decision=>'repeat',p_class=>'c0260000-0000-4000-8000-000000000026');
    PERFORM pg_temp.check_result((r->>'new_registrations')::int=1,'15 redoublement admis');
    RAISE EXCEPTION 'rollback fixture' USING ERRCODE='P1001';
  EXCEPTION WHEN SQLSTATE 'P1001' THEN NULL; END;
  PERFORM pg_temp.check_result(pg_temp.snapshot()=s,'16 redoublement annulé intégralement');
  BEGIN
    r:=pg_temp.recover(p_decision=>'leave',p_class=>NULL,p_date=>NULL);
    PERFORM pg_temp.check_result((r->>'new_registrations')::int=0,'17 départ sans nouvelle inscription');
    RAISE EXCEPTION 'rollback fixture' USING ERRCODE='P1001';
  EXCEPTION WHEN SQLSTATE 'P1001' THEN NULL; END;
  PERFORM pg_temp.check_result(pg_temp.snapshot()=s,'18 départ annulé intégralement');
END $$;
-- Échec injecté en dernier, après dossier, affectation, profil et événements.
CREATE FUNCTION pg_temp.fail_receipt() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN RAISE EXCEPTION 'fixture-injected-failure' USING ERRCODE='P1002'; END $$;
CREATE TRIGGER recovery_fixture_failure BEFORE INSERT ON schoolnet_private.lot5d_recovery_receipts
 FOR EACH ROW EXECUTE FUNCTION pg_temp.fail_receipt();
DO $$
DECLARE s jsonb:=pg_temp.snapshot();
BEGIN
  BEGIN PERFORM pg_temp.recover(); RAISE EXCEPTION 'échec non injecté';
  EXCEPTION WHEN SQLSTATE 'P1002' THEN NULL; END;
  PERFORM pg_temp.check_result(pg_temp.snapshot()=s,'19 échec final restaure toutes les données et événements');
END $$;
DROP TRIGGER recovery_fixture_failure ON schoolnet_private.lot5d_recovery_receipts;
DO $$
DECLARE s jsonb:=pg_temp.snapshot(); r jsonb; after_success jsonb; prior_events integer;
BEGIN
  prior_events:=jsonb_array_length(s->'events');
  r:=pg_temp.recover();
  after_success:=pg_temp.snapshot();
  PERFORM pg_temp.check_result((r->>'closed')::int=1 AND (r->>'new_registrations')::int=1
    AND (SELECT count(*) FROM public.student_enrollments WHERE status='active' AND school_year_id='20262026-2026-4026-8026-202620262026')=2
    AND (SELECT count(*) FROM public.student_enrollments WHERE status='completed' AND school_year_id='20252025-2025-4025-8025-202520252025')=1,
    '20 reprise 5e A : une clôture et une création');
  PERFORM pg_temp.check_result(s->'years'=after_success->'years' AND s->'classes'=after_success->'classes'
    AND s->'official'=after_success->'official', '21 calendrier, catalogue et affectation officielle conservés');
  PERFORM pg_temp.check_result(
    (SELECT x FROM jsonb_array_elements(s->'enrollments') x WHERE x->>'student_id'='22222222-2222-4222-8222-222222222222')
    = (SELECT x FROM jsonb_array_elements(after_success->'enrollments') x WHERE x->>'student_id'='22222222-2222-4222-8222-222222222222'),
    '22 dossier de 6e B identique');
  PERFORM pg_temp.check_result(
    EXISTS(SELECT 1 FROM public.class_students WHERE class_id='c0250000-0000-4000-8000-000000000025' AND student_id='11111111-1111-4111-8111-111111111111')
    AND EXISTS(SELECT 1 FROM public.class_students WHERE class_id='c0270000-0000-4000-8000-000000000027' AND student_id='11111111-1111-4111-8111-111111111111')
    AND (SELECT class_name FROM public.profiles WHERE id='11111111-1111-4111-8111-111111111111')='5e A',
    '23 ancienne affectation conservée et nouvelle synchronisée');
  PERFORM pg_temp.check_result(jsonb_array_length(after_success->'events')=prior_events+2
      AND (SELECT count(*) FROM schoolnet_private.lot5d_recovery_receipts)=1, '24 deux événements et reçu unique');
  PERFORM pg_temp.check_result(pg_temp.recover()=r AND pg_temp.snapshot()=after_success,'25 même requête renvoie le même reçu sans écriture');
  BEGIN PERFORM pg_temp.recover(p_decision=>'repeat',p_class=>'c0260000-0000-4000-8000-000000000026'); RAISE EXCEPTION 'clé réutilisée';
  EXCEPTION WHEN SQLSTATE '23505' THEN NULL; END;
  PERFORM pg_temp.check_result(pg_temp.snapshot()=after_success,'26 clé réutilisée avec une autre décision refusée');
  BEGIN PERFORM pg_temp.recover(p_operation=>'10000000-0000-4000-8000-000000000002'); RAISE EXCEPTION 'seconde opération acceptée';
  EXCEPTION WHEN SQLSTATE '23505' THEN NULL; END;
  PERFORM pg_temp.check_result(pg_temp.snapshot()=after_success,'27 seconde opération sur même source refusée');
END $$;
ROLLBACK;
