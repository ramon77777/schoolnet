-- Lot 5.D V9 — protection de l'historique après le reçu de reprise.
-- NE JAMAIS EXÉCUTER EN PRODUCTION. Recette PostgreSQL 17 exclusivement.
-- Aucun changement de signature ni de droit des RPC historiques.
BEGIN;
SET LOCAL lock_timeout='3s';
SET LOCAL statement_timeout='30s';
DO $$ BEGIN
 IF current_database()<>'schoolnet_lot5d_recovery_ci' OR
    current_setting('server_version_num')::integer<170000 OR
    to_regclass('schoolnet_private.lot5d_recovery_receipts') IS NULL THEN
  RAISE EXCEPTION 'Recette de reprise isolée requise' USING ERRCODE='42501';
 END IF;
END $$;

ALTER TABLE schoolnet_private.lot5d_recovery_receipts
 ADD CONSTRAINT lot5d_receipt_source_fk FOREIGN KEY(source_enrollment_id)
 REFERENCES public.student_enrollments(id) ON DELETE RESTRICT ON UPDATE RESTRICT;

-- Fonction volontairement VOLATILE : à READ COMMITTED la lecture est fraîche.
-- Le verrou de ligne FOR SHARE force aussi une transaction REPEATABLE READ
-- dont le snapshot est antérieur à la clôture à échouer (40001).
-- Aucun indice fourni par le navigateur ni GUC de contournement.
CREATE FUNCTION schoolnet_private.lot5d_history_assert_source(p_source uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER VOLATILE SET search_path=pg_catalog AS $body$
BEGIN
 PERFORM 1 FROM public.student_enrollments WHERE id=p_source FOR SHARE;
 IF EXISTS(SELECT 1 FROM schoolnet_private.lot5d_recovery_receipts WHERE source_enrollment_id=p_source) THEN
  RAISE EXCEPTION 'LOT5D_HISTORY_LOCK: le dossier historique issu d’une reprise confirmée est protégé.'
    USING ERRCODE='42501';
 END IF;
END
$body$;

CREATE FUNCTION schoolnet_private.lot5d_history_assert_membership(p_class uuid,p_student uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER VOLATILE SET search_path=pg_catalog AS $body$
DECLARE v_source uuid;
BEGIN
 -- Exact source pair plus any new legacy class link for the same student
 -- in the source year, including legacy classes without a year UUID.
 FOR v_source IN
  SELECT e.id FROM public.student_enrollments e
  JOIN public.school_years y ON y.id=e.school_year_id
  JOIN public.classes c ON c.id=p_class
  WHERE e.student_id=p_student AND
    (e.class_id=p_class OR c.school_year_id=e.school_year_id OR
     (c.school_year_id IS NULL AND c.school_year=y.name))
  ORDER BY e.id
 LOOP
  PERFORM schoolnet_private.lot5d_history_assert_source(v_source);
 END LOOP;
END
$body$;

CREATE FUNCTION schoolnet_private.lot5d_history_guard_row()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER VOLATILE SET search_path=pg_catalog AS $body$
DECLARE v_source uuid;
BEGIN
 IF TG_TABLE_SCHEMA='schoolnet_private' AND TG_TABLE_NAME='lot5d_recovery_receipts' THEN
  RAISE EXCEPTION 'LOT5D_HISTORY_LOCK: le reçu de reprise est immuable.' USING ERRCODE='42501';
 ELSIF TG_TABLE_SCHEMA='public' AND TG_TABLE_NAME='student_enrollments' THEN
  -- The UPDATE/DELETE already locks the source row. This guard does not
  -- protect unrelated historical dossiers lacking a recovery receipt.
  IF EXISTS(SELECT 1 FROM schoolnet_private.lot5d_recovery_receipts WHERE source_enrollment_id=OLD.id) THEN
   RAISE EXCEPTION 'LOT5D_HISTORY_LOCK: le dossier historique issu d’une reprise confirmée est protégé.'
    USING ERRCODE='42501';
  END IF;
 ELSIF TG_TABLE_SCHEMA='public' AND TG_TABLE_NAME='class_students' THEN
  IF TG_OP<>'INSERT' THEN
   PERFORM schoolnet_private.lot5d_history_assert_membership(OLD.class_id,OLD.student_id);
  END IF;
  IF TG_OP<>'DELETE' THEN
   PERFORM schoolnet_private.lot5d_history_assert_membership(NEW.class_id,NEW.student_id);
  END IF;
 ELSIF TG_TABLE_SCHEMA='public' AND TG_TABLE_NAME IN ('student_enrollment_documents','student_enrollment_events') THEN
  IF TG_OP<>'INSERT' THEN
   PERFORM schoolnet_private.lot5d_history_assert_source(OLD.enrollment_id);
  END IF;
  IF TG_OP<>'DELETE' THEN
   PERFORM schoolnet_private.lot5d_history_assert_source(NEW.enrollment_id);
  END IF;
 ELSIF TG_TABLE_SCHEMA='public' AND TG_TABLE_NAME IN ('classes','school_years') THEN
  IF TG_OP='DELETE' OR (to_jsonb(OLD)-'updated_at') IS DISTINCT FROM (to_jsonb(NEW)-'updated_at') THEN
   IF TG_TABLE_NAME='classes' THEN
    FOR v_source IN SELECT id FROM public.student_enrollments WHERE class_id=OLD.id ORDER BY id LOOP
     PERFORM schoolnet_private.lot5d_history_assert_source(v_source);
    END LOOP;
   ELSE
    FOR v_source IN SELECT id FROM public.student_enrollments WHERE school_year_id=OLD.id ORDER BY id LOOP
     PERFORM schoolnet_private.lot5d_history_assert_source(v_source);
    END LOOP;
   END IF;
  END IF;
 ELSE
  RAISE EXCEPTION 'Lot 5.D: déclencheur mal configuré' USING ERRCODE='42501';
 END IF;
 IF TG_OP='DELETE' THEN RETURN OLD; END IF;
 RETURN NEW;
END
$body$;

-- Les tables de la recette simplifiée n'ont pas de pièces. Le job catalogue
-- reproduit bien la table réelle et vérifie le déclencheur des pièces.
CREATE TRIGGER a_lot5d_archive_enrollment BEFORE UPDATE OR DELETE ON public.student_enrollments
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.lot5d_history_guard_row();
CREATE TRIGGER a_lot5d_archive_membership BEFORE INSERT OR UPDATE OR DELETE ON public.class_students
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.lot5d_history_guard_row();
CREATE TRIGGER a_lot5d_archive_events BEFORE INSERT OR UPDATE OR DELETE ON public.student_enrollment_events
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.lot5d_history_guard_row();
CREATE TRIGGER a_lot5d_archive_classes BEFORE UPDATE OR DELETE ON public.classes
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.lot5d_history_guard_row();
CREATE TRIGGER a_lot5d_archive_years BEFORE UPDATE OR DELETE ON public.school_years
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.lot5d_history_guard_row();
CREATE TRIGGER a_lot5d_archive_receipt BEFORE UPDATE OR DELETE ON schoolnet_private.lot5d_recovery_receipts
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.lot5d_history_guard_row();
DO $$ BEGIN
 IF to_regclass('public.student_enrollment_documents') IS NOT NULL THEN
  CREATE TRIGGER a_lot5d_archive_documents BEFORE INSERT OR UPDATE OR DELETE ON public.student_enrollment_documents
   FOR EACH ROW EXECUTE FUNCTION schoolnet_private.lot5d_history_guard_row();
 END IF;
END $$;

CREATE FUNCTION schoolnet_private.lot5d_history_guard_truncate()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER VOLATILE SET search_path=pg_catalog AS $body$
BEGIN
 -- TRUNCATE ignores row triggers and MVCC. Always refuse in the protected schema.
 RAISE EXCEPTION 'LOT5D_HISTORY_LOCK: purge interdite sur les tables protégées.' USING ERRCODE='42501';
END
$body$;
DO $$ DECLARE t regclass; BEGIN
 FOREACH t IN ARRAY ARRAY['public.student_enrollments'::regclass,'public.class_students'::regclass,
 'public.student_enrollment_events'::regclass,'public.classes'::regclass,'public.school_years'::regclass,
 'schoolnet_private.lot5d_recovery_receipts'::regclass,to_regclass('public.student_enrollment_documents')] LOOP
  IF t IS NOT NULL THEN
   EXECUTE format('CREATE TRIGGER a_lot5d_archive_truncate BEFORE TRUNCATE ON %s FOR EACH STATEMENT EXECUTE FUNCTION schoolnet_private.lot5d_history_guard_truncate()',t);
  END IF;
 END LOOP;
END $$;
REVOKE ALL ON FUNCTION schoolnet_private.lot5d_history_assert_source(uuid),
 schoolnet_private.lot5d_history_assert_membership(uuid,uuid),
 schoolnet_private.lot5d_history_guard_row(),schoolnet_private.lot5d_history_guard_truncate()
 FROM PUBLIC,anon,authenticated,service_role;
COMMIT;
