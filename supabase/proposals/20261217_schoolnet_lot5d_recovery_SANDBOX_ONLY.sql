-- SCHOOLNET V9 / Lot 5.D. Candidat de reprise d'une inscription.
-- PostgreSQL jetable exclusivement. Aucun accès API, aucune migration hébergée.
BEGIN;
DO $guard$
BEGIN
  IF current_database() <> 'schoolnet_lot5d_recovery_ci' THEN
    RAISE EXCEPTION 'Recette limitée à schoolnet_lot5d_recovery_ci';
  END IF;
END;
$guard$;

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
  IF current_database() <> 'schoolnet_lot5d_recovery_ci' THEN
    RAISE EXCEPTION 'Recette isolée seulement' USING ERRCODE='42501';
  END IF;
  IF p_actor IS NULL OR auth.uid() IS DISTINCT FROM p_actor OR NOT public.is_admin() THEN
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
  IF auth.uid() IS DISTINCT FROM p_actor OR NOT EXISTS (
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
COMMIT;
