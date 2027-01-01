-- CANDIDATE DDL: never put this in automatic migrations.
-- Intentionally refuses execution without the local authorization marker.
BEGIN;
SET LOCAL lock_timeout='3s';
SET LOCAL statement_timeout='30s';
DO $preflight$
BEGIN
 IF current_setting('schoolnet.lot5d_install_authorization',true) IS DISTINCT FROM 'reviewed-dormant-v1'
    OR current_database() NOT IN ('postgres','schoolnet_lot5d_recovery_ci')
    OR current_user<>'postgres' OR current_setting('server_version_num')::int<170000
    OR NOT (SELECT rolbypassrls AND rolcreaterole AND NOT rolsuper FROM pg_roles WHERE rolname=current_user)
    OR pg_has_role(current_user,'supabase_auth_admin','SET') OR pg_has_role(current_user,'supabase_storage_admin','SET')
    OR to_regclass('auth.sessions') IS NULL OR to_regclass('storage.objects') IS NULL
    OR NOT has_table_privilege(current_user,'auth.sessions','SELECT')
    OR NOT has_table_privilege(current_user,'auth.sessions','UPDATE')
    OR EXISTS(SELECT 1 FROM pg_roles WHERE rolname IN ('lot5d_recovery_owner','lot5d_recovery_gateway'))
    OR to_regclass('schoolnet_private.lot5d_recovery_receipts') IS NOT NULL
    OR to_regclass('schoolnet_private.lot5d_release_mandate') IS NOT NULL
 THEN RAISE EXCEPTION 'Lot 5.D: preflight ou autorisation manquante' USING ERRCODE='42501';
 END IF;
END $preflight$;


CREATE TABLE schoolnet_private.lot5d_recovery_receipts (
  operation_id uuid PRIMARY KEY,
  source_enrollment_id uuid NOT NULL UNIQUE,
  request jsonb NOT NULL,
  result jsonb NOT NULL,
  recorded_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE schoolnet_private.lot5d_recovery_receipts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON schoolnet_private.lot5d_recovery_receipts FROM PUBLIC, anon, authenticated, service_role;

-- Invoker privé : seule une future passerelle autorisée pourra appeler
-- cette transaction après contrôle d'une session réelle. Aucun GRANT API.
CREATE FUNCTION schoolnet_private.recover_lot5d_enrollment(
  p_operation uuid, p_actor uuid, p_source uuid, p_expected_student uuid,
  p_expected_year uuid, p_expected_class uuid, p_target_year uuid,
  p_decision text, p_target_class uuid, p_effective_on date
) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER
SET search_path = pg_catalog
AS $recover$
DECLARE
  v_source public.student_enrollments%ROWTYPE;
  v_old_year public.school_years%ROWTYPE;
  v_year public.school_years%ROWTYPE;
  v_old_class public.classes%ROWTYPE;
  v_class public.classes%ROWTYPE;
  v_profile public.profiles%ROWTYPE;
  v_saved schoolnet_private.lot5d_recovery_receipts%ROWTYPE;
  v_old_order integer;
  v_next_level bigint;
  v_new uuid;
  v_request jsonb;
  v_result jsonb;
BEGIN
  IF p_actor IS NULL OR nullif(current_setting('request.jwt.claim.sub',true),'')::uuid IS DISTINCT FROM p_actor OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'Administration centrale requise' USING ERRCODE='42501';
  END IF;
  IF p_operation IS NULL OR p_source IS NULL OR p_expected_student IS NULL
      OR p_expected_year IS NULL OR p_expected_class IS NULL OR p_target_year IS NULL
      OR p_decision IS NULL OR p_decision NOT IN ('re_enroll','repeat','leave')
      OR (p_decision IN ('re_enroll','repeat') AND (p_target_class IS NULL OR p_effective_on IS NULL))
      OR (p_decision='leave' AND (p_target_class IS NOT NULL OR p_effective_on IS NOT NULL)) THEN
    RAISE EXCEPTION 'Décision incomplète' USING ERRCODE='22023';
  END IF;
  PERFORM set_config('lock_timeout','3s',true);
  -- Verrous conservés jusqu'au COMMIT : les écritures legacy doivent attendre
  -- ou échouer. L'ordre devra être revu sur le schéma intégral avant livraison.
  LOCK TABLE public.school_years, public.classes, public.levels,
    public.student_enrollments, public.class_students, public.profiles,
    public.schoolnet_school_student_class_assignments,
    schoolnet_private.lot5d_recovery_receipts IN SHARE ROW EXCLUSIVE MODE;
  IF nullif(current_setting('request.jwt.claim.sub',true),'')::uuid IS DISTINCT FROM p_actor OR NOT EXISTS (
    SELECT 1 FROM public.profiles WHERE id=p_actor AND role::text='admin'
  ) THEN RAISE EXCEPTION 'Administration centrale requise' USING ERRCODE='42501'; END IF;

  v_request:=jsonb_build_object('actor',p_actor,'source',p_source,'student',p_expected_student,
    'source_year',p_expected_year,'source_class',p_expected_class,'target_year',p_target_year,
    'decision',p_decision,'target_class',p_target_class,'effective_on',p_effective_on);
  SELECT * INTO v_saved FROM schoolnet_private.lot5d_recovery_receipts WHERE operation_id=p_operation;
  IF FOUND THEN
    IF v_saved.request<>v_request THEN RAISE EXCEPTION 'Clé de reprise déjà utilisée' USING ERRCODE='23505'; END IF;
    RETURN v_saved.result;
  END IF;
  IF EXISTS(SELECT 1 FROM schoolnet_private.lot5d_recovery_receipts WHERE source_enrollment_id=p_source)
    THEN RAISE EXCEPTION 'Dossier déjà traité' USING ERRCODE='23505'; END IF;

  SELECT * INTO v_year FROM public.school_years WHERE id=p_target_year AND is_current;
  IF NOT FOUND OR (SELECT count(*) FROM public.school_years WHERE is_current)<>1
       OR current_date NOT BETWEEN v_year.starts_on AND v_year.ends_on
       OR EXISTS (SELECT 1 FROM public.school_years a JOIN public.school_years b ON a.id<b.id
                   AND a.starts_on<=b.ends_on AND b.starts_on<=a.ends_on)
  THEN RAISE EXCEPTION 'Calendrier incohérent' USING ERRCODE='22023'; END IF;
  SELECT * INTO v_old_year FROM public.school_years WHERE ends_on<v_year.starts_on
    ORDER BY ends_on DESC LIMIT 1;
  IF NOT FOUND OR v_old_year.id<>p_expected_year
  THEN RAISE EXCEPTION 'Année source inattendue' USING ERRCODE='22023'; END IF;

  SELECT * INTO v_source FROM public.student_enrollments WHERE id=p_source;
  IF NOT FOUND OR v_source.status::text<>'active' OR v_source.school_year_id<>p_expected_year
      OR v_source.student_id<>p_expected_student OR v_source.class_id<>p_expected_class
  THEN RAISE EXCEPTION 'Dossier source modifié ou absent' USING ERRCODE='22023'; END IF;
  IF EXISTS (SELECT 1 FROM public.student_enrollments WHERE student_id=p_expected_student
       AND (school_year_id=p_target_year OR (status::text='active' AND id<>p_source)))
  THEN RAISE EXCEPTION 'Dossier existant à rapprocher' USING ERRCODE='23505'; END IF;
  SELECT * INTO v_old_class FROM public.classes WHERE id=p_expected_class;
  IF NOT FOUND OR v_old_class.school_id IS NOT NULL OR v_old_class.learning_context<>'legacy_unclassified'
      OR v_old_class.school_year IS DISTINCT FROM v_old_year.name
      OR (v_old_class.school_year_id IS NOT NULL AND v_old_class.school_year_id<>v_old_year.id)
  THEN RAISE EXCEPTION 'Classe source hors registre central' USING ERRCODE='22023'; END IF;
  SELECT * INTO v_profile FROM public.profiles WHERE id=p_expected_student;
  IF NOT FOUND OR v_profile.role::text<>'student'
       OR (v_profile.class_name IS NOT NULL AND v_profile.class_name<>v_old_class.name)
  THEN RAISE EXCEPTION 'Profil à rapprocher' USING ERRCODE='22023'; END IF;
  -- Tout lien officiel concernant cet élève dans les deux années impose
  -- un rapprochement humain. Les affectations d'autres élèves sont conservées.
  IF EXISTS (SELECT 1 FROM public.schoolnet_school_student_class_assignments
       WHERE student_id=p_expected_student AND school_year_id IN (p_expected_year,p_target_year))
     OR EXISTS (SELECT 1 FROM public.class_students cs JOIN public.classes c ON c.id=cs.class_id
       WHERE cs.student_id=p_expected_student AND
         (c.school_year_id IN (p_expected_year,p_target_year)
          OR c.school_year IN (v_old_year.name,v_year.name))
         AND cs.class_id<>p_expected_class)
     OR NOT EXISTS (SELECT 1 FROM public.class_students WHERE class_id=p_expected_class AND student_id=p_expected_student)
  THEN RAISE EXCEPTION 'Affectation à rapprocher' USING ERRCODE='22023'; END IF;

  IF p_decision IN ('re_enroll','repeat') THEN
    SELECT * INTO v_class FROM public.classes WHERE id=p_target_class;
    IF NOT FOUND OR v_class.school_id IS NOT NULL OR v_class.learning_context<>'legacy_unclassified'
        OR v_class.school_year_id IS DISTINCT FROM p_target_year OR v_class.school_year IS DISTINCT FROM v_year.name
    THEN RAISE EXCEPTION 'Classe cible hors registre ou année' USING ERRCODE='22023'; END IF;
    IF p_effective_on NOT BETWEEN v_year.starts_on AND LEAST(v_year.ends_on,current_date)
    THEN RAISE EXCEPTION 'Date de réinscription à contrôler' USING ERRCODE='22023'; END IF;
    SELECT order_index INTO v_old_order FROM public.levels WHERE id=v_old_class.level_id;
    IF NOT FOUND THEN RAISE EXCEPTION 'Niveau source absent' USING ERRCODE='22023'; END IF;
    SELECT id INTO v_next_level FROM public.levels WHERE order_index>v_old_order ORDER BY order_index LIMIT 1;
    IF (p_decision='repeat' AND v_class.level_id<>v_old_class.level_id)
       OR (p_decision='re_enroll' AND v_class.level_id IS DISTINCT FROM v_next_level)
    THEN RAISE EXCEPTION 'Progression de niveau incompatible' USING ERRCODE='22023'; END IF;
  END IF;

  UPDATE public.student_enrollments SET status='completed',updated_by=p_actor WHERE id=p_source;
  IF p_decision IN ('re_enroll','repeat') THEN
    INSERT INTO public.student_enrollments(student_id,school_year_id,class_id,status,enrolled_on,
      admission_type,created_by,updated_by)
    VALUES(p_expected_student,p_target_year,p_target_class,'active',p_effective_on,'continuing',p_actor,p_actor)
    RETURNING id INTO v_new;
    INSERT INTO public.class_students(class_id,student_id) VALUES(p_target_class,p_expected_student);
    UPDATE public.profiles SET class_name=v_class.name WHERE id=p_expected_student;
  ELSE
    UPDATE public.profiles SET class_name=NULL WHERE id=p_expected_student;
  END IF;

  IF NOT EXISTS(SELECT 1 FROM public.student_enrollments WHERE id=p_source AND status::text='completed')
      OR NOT EXISTS(SELECT 1 FROM public.class_students WHERE class_id=p_expected_class AND student_id=p_expected_student)
      OR NOT EXISTS(SELECT 1 FROM public.school_years WHERE id=p_target_year AND is_current)
      OR (p_decision<>'leave' AND (v_new IS NULL OR NOT EXISTS (
        SELECT 1 FROM public.student_enrollments WHERE id=v_new AND school_year_id=p_target_year
          AND class_id=p_target_class AND student_id=p_expected_student AND status::text='active')
        OR NOT EXISTS (SELECT 1 FROM public.class_students WHERE class_id=p_target_class AND student_id=p_expected_student)))
  THEN RAISE EXCEPTION 'Contrôle final incohérent'; END IF;
  v_result:=jsonb_build_object('operation',p_operation,'source',p_source,'target_enrollment',v_new,
    'target_year',p_target_year,'decision',p_decision,'closed',1,
    'new_registrations',CASE WHEN v_new IS NULL THEN 0 ELSE 1 END);
  INSERT INTO schoolnet_private.lot5d_recovery_receipts(operation_id,source_enrollment_id,request,result)
    VALUES(p_operation,p_source,v_request,v_result);
  RETURN v_result;
END;
$recover$;
REVOKE ALL ON FUNCTION schoolnet_private.recover_lot5d_enrollment(uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,uuid,date)
  FROM PUBLIC, anon, authenticated, service_role;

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
  IF TG_TABLE_NAME='student_enrollment_documents' AND current_setting('transaction_isolation') NOT IN ('read committed','read uncommitted') THEN
   RAISE EXCEPTION 'Lot 5.D: lecture fraîche requise pour les pièces' USING ERRCODE='42501';
  END IF;
  IF TG_OP<>'INSERT' THEN
   PERFORM schoolnet_private.lot5d_history_assert_source(OLD.enrollment_id);
   IF TG_TABLE_NAME='student_enrollment_documents' AND EXISTS(SELECT 1 FROM schoolnet_private.lot5d_release_mandate WHERE source=OLD.enrollment_id) THEN
    RAISE EXCEPTION 'Lot 5.D: pièce gelée' USING ERRCODE='42501';
   END IF;
  END IF;
  IF TG_OP<>'DELETE' THEN
   PERFORM schoolnet_private.lot5d_history_assert_source(NEW.enrollment_id);
   IF TG_TABLE_NAME='student_enrollment_documents' AND EXISTS(SELECT 1 FROM schoolnet_private.lot5d_release_mandate WHERE source=NEW.enrollment_id) THEN
    RAISE EXCEPTION 'Lot 5.D: pièce gelée' USING ERRCODE='42501';
   END IF;
  END IF;
 ELSIF TG_TABLE_SCHEMA='public' AND TG_TABLE_NAME IN ('classes','school_years') THEN
  IF TG_OP='DELETE' OR
      (TG_TABLE_NAME='classes' AND (to_jsonb(OLD)-'updated_at') IS DISTINCT FROM (to_jsonb(NEW)-'updated_at')) OR
      (TG_TABLE_NAME='school_years' AND (to_jsonb(OLD)-'updated_at'-'is_current') IS DISTINCT FROM (to_jsonb(NEW)-'updated_at'-'is_current')) THEN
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

CREATE FUNCTION schoolnet_private.lot5d_assert_live_session(p_actor uuid,p_session uuid,p_exp bigint)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER VOLATILE SET search_path=pg_catalog AS $$
BEGIN
 IF p_actor IS NULL OR p_session IS NULL OR p_exp IS NULL OR to_timestamp(p_exp)<=clock_timestamp() THEN
  RAISE EXCEPTION 'Session inactive' USING ERRCODE='P0401';
 END IF;
 PERFORM 1 FROM auth.sessions WHERE id=p_session AND user_id=p_actor AND (not_after IS NULL OR not_after>clock_timestamp()) FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Session inactive' USING ERRCODE='P0401'; END IF;
END $$;
REVOKE ALL ON FUNCTION schoolnet_private.lot5d_assert_live_session(uuid,uuid,bigint) FROM PUBLIC,anon,authenticated,service_role;


CREATE FUNCTION schoolnet_private.recover_lot5d_from_session(
 p_actor uuid,p_session uuid,p_exp bigint,p_operation uuid,p_source uuid,
 p_student uuid,p_previous uuid,p_origin uuid,p_year uuid,p_decision text,
 p_class uuid,p_date date
) RETURNS jsonb LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $gate$
DECLARE v_result jsonb;
BEGIN
 PERFORM set_config('lock_timeout','3s',true);
 -- A sign-out/delete waits for this transaction or wins first and is denied.
 PERFORM schoolnet_private.lot5d_assert_live_session(p_actor,p_session,p_exp);
 PERFORM set_config('request.jwt.claim.sub',p_actor::text,true);
 IF NOT public.is_admin() THEN
   RAISE EXCEPTION 'Central admin required' USING ERRCODE='42501';
 END IF;
 v_result:=schoolnet_private.recover_lot5d_enrollment(
   p_operation,p_actor,p_source,p_student,p_previous,p_origin,p_year,
   p_decision,p_class,p_date);
 -- A request expiring during lock acquisition must not commit.
 PERFORM schoolnet_private.lot5d_assert_live_session(p_actor,p_session,p_exp);
 RETURN v_result;
END $gate$;
REVOKE ALL ON FUNCTION schoolnet_private.recover_lot5d_from_session(
 uuid,uuid,bigint,uuid,uuid,uuid,uuid,uuid,uuid,text,uuid,date)
 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.lot5d_storage_guard_ready()
RETURNS boolean LANGUAGE sql SECURITY DEFINER STABLE SET search_path=pg_catalog AS $$
 SELECT COALESCE((
  SELECT c.relrowsecurity
   AND (SELECT count(*) FROM pg_policy p WHERE p.polrelid=c.oid AND
     ((p.polname='lot5d_storage_read_restrict' AND NOT p.polpermissive AND p.polcmd='r' AND p.polroles=ARRAY[(SELECT oid FROM pg_roles WHERE rolname='authenticated')] AND pg_get_expr(p.polqual,p.polrelid) LIKE '%schoolnet_private.lot5d_storage_access(name, false)%')
      OR (p.polname='lot5d_storage_insert_restrict' AND NOT p.polpermissive AND p.polcmd='a' AND p.polroles=ARRAY[(SELECT oid FROM pg_roles WHERE rolname='authenticated')] AND pg_get_expr(p.polwithcheck,p.polrelid) LIKE '%schoolnet_private.lot5d_storage_access(name, true)%')
      OR (p.polname='lot5d_storage_no_delete' AND NOT p.polpermissive AND p.polcmd='d' AND p.polroles=ARRAY[0::oid] AND pg_get_expr(p.polqual,p.polrelid)='(bucket_id IS DISTINCT FROM ''student-enrollment-documents''::text)')
      OR (p.polname='lot5d_storage_no_update' AND NOT p.polpermissive AND p.polcmd='w' AND p.polroles=ARRAY[0::oid] AND pg_get_expr(p.polqual,p.polrelid)='(bucket_id IS DISTINCT FROM ''student-enrollment-documents''::text)' AND pg_get_expr(p.polwithcheck,p.polrelid)='(bucket_id IS DISTINCT FROM ''student-enrollment-documents''::text)')
      OR (p.polname='schoolnet_enrollment_docs_storage_admin_select' AND p.polpermissive AND p.polcmd='r' AND p.polroles=ARRAY[(SELECT oid FROM pg_roles WHERE rolname='authenticated')] AND pg_get_expr(p.polqual,p.polrelid) LIKE '%schoolnet_private.lot5d_storage_access(name, false)%')
      OR (p.polname='schoolnet_enrollment_docs_storage_admin_insert' AND p.polpermissive AND p.polcmd='a' AND p.polroles=ARRAY[(SELECT oid FROM pg_roles WHERE rolname='authenticated')] AND pg_get_expr(p.polwithcheck,p.polrelid) LIKE '%schoolnet_private.lot5d_storage_access(name, true)%'))) = 6
   AND NOT EXISTS(SELECT 1 FROM pg_policy WHERE polrelid=c.oid AND polname='schoolnet_enrollment_docs_storage_admin_delete')
  FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='storage' AND c.relname='objects'
 ),false) AND EXISTS(SELECT 1 FROM storage.buckets WHERE id='student-enrollment-documents' AND NOT public);
$$;
REVOKE ALL ON FUNCTION schoolnet_private.lot5d_storage_guard_ready() FROM PUBLIC,anon,authenticated,service_role;


CREATE ROLE lot5d_recovery_owner NOLOGIN NOINHERIT NOSUPERUSER NOBYPASSRLS NOCREATEROLE NOCREATEDB NOREPLICATION;
GRANT lot5d_recovery_owner TO CURRENT_USER WITH SET TRUE;
CREATE ROLE lot5d_recovery_gateway NOLOGIN NOINHERIT NOSUPERUSER NOBYPASSRLS NOCREATEROLE NOCREATEDB NOREPLICATION;
GRANT USAGE ON SCHEMA public,schoolnet_private TO lot5d_recovery_owner;
GRANT USAGE ON SCHEMA schoolnet_private TO lot5d_recovery_gateway;
GRANT CREATE ON SCHEMA schoolnet_private TO lot5d_recovery_owner;
-- UPDATE table permission is necessary for SHARE ROW EXCLUSIVE locks;
-- restrictive row policies permit actual updates only on profiles and enrollments.
GRANT SELECT,UPDATE ON public.school_years,public.classes,public.levels,public.student_enrollments,public.class_students,public.profiles,public.schoolnet_school_student_class_assignments,schoolnet_private.lot5d_recovery_receipts TO lot5d_recovery_owner;
GRANT INSERT ON public.student_enrollments,public.class_students,schoolnet_private.lot5d_recovery_receipts TO lot5d_recovery_owner;
DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['school_years','classes','levels','student_enrollments','class_students','profiles','schoolnet_school_student_class_assignments'] LOOP
 EXECUTE format('CREATE POLICY lot5d_worker_read ON public.%I FOR SELECT TO lot5d_recovery_owner USING (true)',t);
 END LOOP;
END $$;
CREATE POLICY lot5d_worker_profile ON public.profiles FOR UPDATE TO lot5d_recovery_owner USING (true) WITH CHECK (true);
CREATE POLICY lot5d_worker_enrollment ON public.student_enrollments FOR UPDATE TO lot5d_recovery_owner USING (true) WITH CHECK (true);
CREATE POLICY lot5d_worker_new_enrollment ON public.student_enrollments FOR INSERT TO lot5d_recovery_owner WITH CHECK (true);
CREATE POLICY lot5d_worker_new_membership ON public.class_students FOR INSERT TO lot5d_recovery_owner WITH CHECK (true);
CREATE POLICY lot5d_worker_receipt_read ON schoolnet_private.lot5d_recovery_receipts FOR SELECT TO lot5d_recovery_owner USING (true);
CREATE POLICY lot5d_worker_receipt_insert ON schoolnet_private.lot5d_recovery_receipts FOR INSERT TO lot5d_recovery_owner WITH CHECK (true);
GRANT EXECUTE ON FUNCTION schoolnet_private.recover_lot5d_enrollment(uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,uuid,date) TO lot5d_recovery_owner;
ALTER FUNCTION schoolnet_private.recover_lot5d_from_session(uuid,uuid,bigint,uuid,uuid,uuid,uuid,uuid,uuid,text,uuid,date) SECURITY DEFINER;
ALTER FUNCTION schoolnet_private.recover_lot5d_from_session(uuid,uuid,bigint,uuid,uuid,uuid,uuid,uuid,uuid,text,uuid,date) OWNER TO lot5d_recovery_owner;
REVOKE CREATE ON SCHEMA schoolnet_private FROM lot5d_recovery_owner;


CREATE TABLE schoolnet_private.lot5d_release_mandate(
 source uuid PRIMARY KEY, actor uuid NOT NULL, student uuid NOT NULL,
 source_year uuid NOT NULL, source_class uuid NOT NULL, target_year uuid NOT NULL,
 decision text NOT NULL CHECK(decision IN ('re_enroll','repeat','leave')),
 target_class uuid, effective_on date,
 enabled boolean NOT NULL DEFAULT false, expires_at timestamptz NOT NULL,
 frozen_at timestamptz NOT NULL DEFAULT clock_timestamp(), drained_at timestamptz,
 CHECK(drained_at IS NULL OR drained_at>=frozen_at+interval '2 hours')
);
ALTER TABLE schoolnet_private.lot5d_release_mandate ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON schoolnet_private.lot5d_release_mandate FROM PUBLIC,anon,authenticated,service_role;
GRANT SELECT,UPDATE ON schoolnet_private.lot5d_release_mandate TO lot5d_recovery_owner;
CREATE POLICY release_read ON schoolnet_private.lot5d_release_mandate FOR SELECT TO lot5d_recovery_owner USING(true);
CREATE POLICY release_lock ON schoolnet_private.lot5d_release_mandate FOR UPDATE TO lot5d_recovery_owner USING(true) WITH CHECK(false);
GRANT CREATE ON SCHEMA schoolnet_private TO lot5d_recovery_owner;
CREATE FUNCTION schoolnet_private.recover_lot5d_release(
 p_actor uuid,p_session uuid,p_exp bigint,p_operation uuid,p_source uuid,
 p_student uuid,p_previous uuid,p_origin uuid,p_year uuid,p_decision text,
 p_class uuid,p_date date
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE v_result jsonb;
BEGIN
 IF NOT schoolnet_private.lot5d_storage_guard_ready() THEN RAISE EXCEPTION 'Protection Storage non installée' USING ERRCODE='42501'; END IF;
 IF EXISTS(SELECT 1 FROM pg_namespace WHERE nspname NOT IN ('pg_catalog','information_schema','schoolnet_private') AND nspname NOT LIKE 'pg_%' AND has_schema_privilege('lot5d_recovery_gateway',oid,'USAGE')) THEN RAISE EXCEPTION 'Compte passerelle non isolé' USING ERRCODE='42501'; END IF;
 PERFORM set_config('lock_timeout','3s',true);
 PERFORM 1 FROM schoolnet_private.lot5d_release_mandate WHERE source=p_source AND actor=p_actor
   AND student=p_student AND source_year=p_previous AND source_class=p_origin
   AND target_year=p_year AND decision=p_decision AND target_class IS NOT DISTINCT FROM p_class
   AND effective_on IS NOT DISTINCT FROM p_date AND enabled AND expires_at>clock_timestamp()
   AND drained_at>=frozen_at+interval '2 hours' AND drained_at<=clock_timestamp() FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Mandat absent ou hors périmètre' USING ERRCODE='42501'; END IF;
 v_result:=schoolnet_private.recover_lot5d_from_session(p_actor,p_session,p_exp,p_operation,p_source,p_student,p_previous,p_origin,p_year,p_decision,p_class,p_date);
 IF NOT EXISTS(SELECT 1 FROM schoolnet_private.lot5d_release_mandate WHERE source=p_source AND expires_at>clock_timestamp())
 THEN RAISE EXCEPTION 'Mandat expiré' USING ERRCODE='42501'; END IF;
 RETURN v_result;
END $$;
REVOKE ALL ON FUNCTION schoolnet_private.recover_lot5d_release(uuid,uuid,bigint,uuid,uuid,uuid,uuid,uuid,uuid,text,uuid,date) FROM PUBLIC,anon,authenticated,service_role;
ALTER FUNCTION schoolnet_private.recover_lot5d_release(uuid,uuid,bigint,uuid,uuid,uuid,uuid,uuid,uuid,text,uuid,date) OWNER TO lot5d_recovery_owner;
REVOKE CREATE ON SCHEMA schoolnet_private FROM lot5d_recovery_owner;
GRANT USAGE ON SCHEMA schoolnet_private TO lot5d_recovery_gateway;
GRANT EXECUTE ON FUNCTION schoolnet_private.recover_lot5d_release(uuid,uuid,bigint,uuid,uuid,uuid,uuid,uuid,uuid,text,uuid,date) TO lot5d_recovery_gateway;
REVOKE EXECUTE ON FUNCTION schoolnet_private.recover_lot5d_from_session(uuid,uuid,bigint,uuid,uuid,uuid,uuid,uuid,uuid,text,uuid,date) FROM lot5d_recovery_gateway;

CREATE FUNCTION schoolnet_private.lot5d_storage_access(p_name text,p_write boolean)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER VOLATILE SET search_path=pg_catalog AS $$
DECLARE v_source uuid;
BEGIN
 IF NOT public.is_admin() OR auth.uid() IS NULL OR p_name IS NULL OR p_name !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[^/]+$' THEN RETURN false; END IF;
 v_source:=split_part(p_name,'/',1)::uuid;
 IF p_write THEN
  IF current_setting('transaction_isolation') NOT IN ('read committed','read uncommitted') THEN RETURN false; END IF;
  PERFORM 1 FROM public.student_enrollments WHERE id=v_source FOR SHARE;
  IF NOT FOUND THEN RETURN false; END IF;
  RETURN NOT EXISTS(SELECT 1 FROM schoolnet_private.lot5d_recovery_receipts WHERE source_enrollment_id=v_source)
    AND NOT EXISTS(SELECT 1 FROM schoolnet_private.lot5d_release_mandate WHERE source=v_source);
 END IF;
 RETURN EXISTS(SELECT 1 FROM public.student_enrollments WHERE id=v_source);
END $$;
REVOKE ALL ON FUNCTION schoolnet_private.lot5d_storage_access(text,boolean) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION schoolnet_private.lot5d_storage_access(text,boolean) TO authenticated;


CREATE FUNCTION schoolnet_private.lot5d_freeze_mandate()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF NOT schoolnet_private.lot5d_storage_guard_ready() THEN RAISE EXCEPTION 'Protection Storage non installée' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM public.student_enrollments WHERE id=NEW.source FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Dossier source absent' USING ERRCODE='22023'; END IF;
 NEW.frozen_at:=clock_timestamp(); NEW.drained_at:=NULL; NEW.enabled:=false;
 RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION schoolnet_private.lot5d_freeze_mandate() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER lot5d_freeze_mandate BEFORE INSERT ON schoolnet_private.lot5d_release_mandate
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.lot5d_freeze_mandate();
CREATE UNIQUE INDEX lot5d_only_one_active_mandate ON schoolnet_private.lot5d_release_mandate ((true)) WHERE enabled;


GRANT EXECUTE ON FUNCTION schoolnet_private.lot5d_assert_live_session(uuid,uuid,bigint),schoolnet_private.lot5d_storage_guard_ready() TO lot5d_recovery_owner;
GRANT USAGE ON SCHEMA schoolnet_private TO supabase_storage_admin;
GRANT EXECUTE ON FUNCTION schoolnet_private.lot5d_storage_access(text,boolean) TO supabase_storage_admin;
-- Default grants (if any) must not leave access to anyone except intended roles.
REVOKE ALL ON FUNCTION schoolnet_private.recover_lot5d_from_session(uuid,uuid,bigint,uuid,uuid,uuid,uuid,uuid,uuid,text,uuid,date) FROM lot5d_recovery_gateway;
GRANT lot5d_recovery_owner TO CURRENT_USER WITH SET FALSE;
COMMIT;
