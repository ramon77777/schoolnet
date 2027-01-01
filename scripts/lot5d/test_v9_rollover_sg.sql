\set ON_ERROR_STOP on
BEGIN;
DO $$ BEGIN
 IF current_database()<>'schoolnet_lot5d_ci' THEN RAISE EXCEPTION 'Recette jetable requise'; END IF;
END $$;
SELECT set_config('request.jwt.claim.sub','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',true);
DO $$
DECLARE
 actor uuid:='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
 student uuid:='11111111-1111-4111-8111-111111111111';
 src_year uuid:='20252025-2025-4025-8025-202520252025';
 dst_year uuid:='20262026-2026-4026-8026-202620262026';
 sg_class uuid:='c0440000-0000-4000-8000-000000000044';
 before_years jsonb; before_enrollments jsonb;
BEGIN
 INSERT INTO public.classes(id,level_id,name,school_year,school_year_id,learning_context,max_students)
 VALUES(sg_class,7,'5e libre','2026-2027',dst_year,'free_group',10);
 SELECT jsonb_agg(to_jsonb(y) ORDER BY id) INTO before_years FROM public.school_years y;
 SELECT jsonb_agg(to_jsonb(e) ORDER BY id) INTO before_enrollments FROM public.student_enrollments e;
 BEGIN
  PERFORM schoolnet_private.save_lot5d_legacy_decision(src_year,dst_year,student,'re_enroll',sg_class,NULL,actor);
  RAISE EXCEPTION 'ERREUR: décision vers groupe libre acceptée';
 EXCEPTION WHEN OTHERS THEN
  IF SQLERRM NOT LIKE '%classe cible legacy incompatible%' THEN RAISE; END IF;
 END;
 RAISE NOTICE 'PASS V9-SG-03 choix de groupe libre refusé par le moteur annuel';
 PERFORM schoolnet_private.save_lot5d_legacy_decision(src_year,dst_year,student,'re_enroll','c0270000-0000-4000-8000-000000000027',NULL,actor);
 BEGIN
  PERFORM schoolnet_private.finalize_lot5d_legacy_year(src_year,dst_year,'2026-2027',actor,'10000000-0000-4000-8000-000000000302');
  RAISE EXCEPTION 'ERREUR: calendrier libre basculé';
 EXCEPTION WHEN SQLSTATE '42501' THEN
  IF SQLERRM NOT LIKE '%groupes libres SCHOOLNET Général hors périmètre%' THEN RAISE; END IF;
 END;
 IF before_years IS DISTINCT FROM (SELECT jsonb_agg(to_jsonb(y) ORDER BY id) FROM public.school_years y)
 OR before_enrollments IS DISTINCT FROM (SELECT jsonb_agg(to_jsonb(e) ORDER BY id) FROM public.student_enrollments e)
 OR EXISTS(SELECT 1 FROM public.school_year_rollover_runs) THEN
  RAISE EXCEPTION 'ERREUR: données altérées malgré le refus'; END IF;
 RAISE NOTICE 'PASS V9-SG-04 même un groupe libre vide bloque la bascule globale';
END $$;
ROLLBACK;
