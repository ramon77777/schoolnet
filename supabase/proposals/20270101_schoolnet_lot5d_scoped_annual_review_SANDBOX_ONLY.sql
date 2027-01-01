-- 5.D-EXT-A: private, read-only structural review. NOT a migration.
-- Only disposable PostgreSQL. No assignment, approval, mandate or year switch.
BEGIN;
DO $$ BEGIN
 IF current_database()<>'schoolnet_lot5d_ci' THEN RAISE EXCEPTION 'Recette jetable uniquement'; END IF;
END $$;
CREATE FUNCTION schoolnet_private.review_lot5d_scoped_annual(
 p_source uuid,p_target uuid,p_decisions jsonb,p_actor uuid
) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $review$
DECLARE sy public.school_years%ROWTYPE; ty public.school_years%ROWTYPE;
 n integer; promoted integer; repeated integer; departed integer;
 d record;
BEGIN
 IF current_database()<>'schoolnet_lot5d_ci' OR p_actor IS NULL OR auth.uid() IS DISTINCT FROM p_actor OR public.is_admin() IS DISTINCT FROM true
 THEN RAISE EXCEPTION 'Administration centrale vérifiée requise' USING ERRCODE='42501'; END IF;
 SELECT * INTO sy FROM public.school_years WHERE id=p_source;
 SELECT * INTO ty FROM public.school_years WHERE id=p_target;
 IF sy.id IS NULL OR ty.id IS NULL OR NOT sy.is_current OR ty.is_current OR ty.starts_on<=sy.ends_on
 OR (SELECT count(*) FROM public.school_years WHERE is_current)<>1
 OR EXISTS(SELECT 1 FROM public.school_years y WHERE y.starts_on>sy.starts_on AND y.starts_on<ty.starts_on)
 OR EXISTS(SELECT 1 FROM public.school_years a JOIN public.school_years b ON a.id<b.id AND a.starts_on<=b.ends_on AND b.starts_on<=a.ends_on)
 THEN RAISE EXCEPTION 'Calendrier incohérent' USING ERRCODE='22023'; END IF;
 IF EXISTS(SELECT 1 FROM public.student_enrollments e WHERE e.school_year_id=p_target
    OR (e.status::text='active' AND e.school_year_id<>p_source)
    OR (e.status::text='draft' AND e.school_year_id=p_source))
 THEN RAISE EXCEPTION 'Registre à rapprocher avant préparation' USING ERRCODE='22023'; END IF;
 -- A pre-existing target assignment may have been prepared on another circuit.
 -- This candidate does not adopt or overwrite it automatically.
 IF EXISTS(SELECT 1 FROM public.schoolnet_school_student_class_assignments WHERE school_year_id=p_target)
 OR EXISTS(SELECT 1 FROM public.class_students cs JOIN public.classes c ON c.id=cs.class_id
   WHERE c.school_year_id=p_target OR (c.school_year_id IS NULL AND c.school_year=ty.name))
 THEN RAISE EXCEPTION 'Affectations cible déjà présentes' USING ERRCODE='22023'; END IF;
 -- No official active class assignment may disappear merely because it has no
 -- matching annual registration. S3-C identities and history are preserved.
 IF EXISTS(SELECT 1 FROM public.schoolnet_school_student_class_assignments a
   WHERE a.school_year_id=p_source AND a.status='active' AND NOT EXISTS(
     SELECT 1 FROM public.student_enrollments e JOIN public.classes c ON c.id=e.class_id
     WHERE e.school_year_id=p_source AND e.student_id=a.student_id AND e.class_id=a.class_id
       AND e.status::text='active' AND c.school_id=a.school_id AND c.learning_context='school'))
 THEN RAISE EXCEPTION 'Affectation officielle sans dossier source concordant' USING ERRCODE='22023'; END IF;
 IF jsonb_typeof(p_decisions) IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'Décisions invalides' USING ERRCODE='22023'; END IF;
 IF EXISTS(SELECT 1 FROM jsonb_array_elements(p_decisions) x WHERE jsonb_typeof(x)<>'object')
 THEN RAISE EXCEPTION 'Décision invalide' USING ERRCODE='22023'; END IF;
 IF EXISTS(SELECT 1 FROM jsonb_array_elements(p_decisions) x WHERE
   (SELECT count(*) FROM jsonb_object_keys(x))<>3 OR NOT (x ?& ARRAY['source_enrollment_id','decision','target_class_id']))
 THEN RAISE EXCEPTION 'Contrat de décision invalide' USING ERRCODE='22023'; END IF;
 SELECT count(*) INTO n FROM public.student_enrollments WHERE school_year_id=p_source AND status::text='active';
 IF n=0 OR jsonb_array_length(p_decisions)<>n OR (SELECT count(DISTINCT x.source_enrollment_id) FROM
    jsonb_to_recordset(p_decisions) AS x(source_enrollment_id uuid,decision text,target_class_id uuid))<>n
 THEN RAISE EXCEPTION 'Décisions manquantes, dupliquées ou périmées' USING ERRCODE='22023'; END IF;
 IF EXISTS(SELECT 1 FROM public.levels GROUP BY order_index HAVING count(*)>1)
 THEN RAISE EXCEPTION 'Ordre des niveaux ambigu' USING ERRCODE='22023'; END IF;
 FOR d IN
 SELECT x.*,e.student_id,e.class_id AS source_class,c.school_id,c.learning_context,c.level_id,c.school_year_id,c.school_year,
        dest.id AS dest_id,dest.school_id AS dest_school,dest.learning_context AS dest_context,dest.level_id AS dest_level,
        dest.school_year_id AS dest_year,dest.school_year AS dest_name,dest.max_students AS dest_capacity,
        l.order_index
 FROM jsonb_to_recordset(p_decisions) AS x(source_enrollment_id uuid,decision text,target_class_id uuid)
 LEFT JOIN public.student_enrollments e ON e.id=x.source_enrollment_id AND e.school_year_id=p_source AND e.status::text='active'
 LEFT JOIN public.classes c ON c.id=e.class_id
 LEFT JOIN public.classes dest ON dest.id=x.target_class_id
 LEFT JOIN public.levels l ON l.id=c.level_id
 LOOP
   IF d.student_id IS NULL OR d.source_class IS NULL OR d.order_index IS NULL OR d.school_year IS DISTINCT FROM sy.name
   OR (d.school_year_id IS DISTINCT FROM p_source AND NOT (d.school_year_id IS NULL AND d.learning_context='legacy_unclassified'))
   OR NOT EXISTS(SELECT 1 FROM public.profiles p WHERE p.id=d.student_id AND p.role::text='student')
   OR NOT ((d.learning_context='school' AND d.school_id IS NOT NULL) OR (d.learning_context IN ('legacy_unclassified','free_group') AND d.school_id IS NULL))
   THEN RAISE EXCEPTION 'Dossier source incohérent' USING ERRCODE='22023'; END IF;
   IF d.learning_context='school' THEN
     IF NOT EXISTS(SELECT 1 FROM public.schoolnet_schools s WHERE s.id=d.school_id AND s.status='active')
     OR NOT EXISTS(SELECT 1 FROM public.schoolnet_school_memberships m WHERE m.school_id=d.school_id AND m.user_id=d.student_id AND m.member_role='student' AND m.status='active' AND m.revoked_at IS NULL)
     OR (SELECT count(*) FROM public.schoolnet_school_student_class_assignments a WHERE a.student_id=d.student_id AND a.school_year_id=p_source AND a.status='active' AND a.revoked_at IS NULL)<>1
     OR NOT EXISTS(SELECT 1 FROM public.schoolnet_school_student_class_assignments a WHERE a.student_id=d.student_id AND a.school_year_id=p_source AND a.school_id=d.school_id AND a.class_id=d.source_class AND a.status='active' AND a.revoked_at IS NULL)
     THEN RAISE EXCEPTION 'Affiliation ou affectation officielle à vérifier' USING ERRCODE='22023'; END IF;
   ELSE
     IF NOT EXISTS(SELECT 1 FROM public.class_students cs WHERE cs.student_id=d.student_id AND cs.class_id=d.source_class)
     THEN RAISE EXCEPTION 'Affectation du registre à vérifier' USING ERRCODE='22023'; END IF;
   END IF;
   IF d.decision IS NULL OR d.decision NOT IN ('re_enroll','repeat','leave')
     OR (d.decision='leave' AND d.target_class_id IS NOT NULL)
   THEN RAISE EXCEPTION 'Décision explicite requise' USING ERRCODE='22023'; END IF;
   IF d.decision<>'leave' THEN
     IF d.dest_id IS NULL OR d.dest_school IS DISTINCT FROM d.school_id OR d.dest_context IS DISTINCT FROM d.learning_context
     OR d.dest_name IS DISTINCT FROM ty.name
     OR (d.dest_year IS DISTINCT FROM p_target AND NOT (d.dest_year IS NULL AND d.dest_context='legacy_unclassified'))
     OR (d.decision='repeat' AND d.dest_level IS DISTINCT FROM d.level_id)
     OR (d.decision='re_enroll' AND (d.dest_level IS DISTINCT FROM (SELECT id FROM public.levels WHERE order_index>d.order_index ORDER BY order_index LIMIT 1)
         OR NOT EXISTS(SELECT 1 FROM public.levels WHERE order_index>d.order_index)))
     OR (d.dest_context='free_group' AND (d.dest_capacity IS NULL OR d.dest_capacity NOT BETWEEN 1 AND 100))
     THEN RAISE EXCEPTION 'Destination hors périmètre, année, niveau ou capacité' USING ERRCODE='22023'; END IF;
   END IF;
 END LOOP;
 IF EXISTS(SELECT 1 FROM jsonb_to_recordset(p_decisions) AS x(source_enrollment_id uuid,decision text,target_class_id uuid)
  JOIN public.classes c ON c.id=x.target_class_id AND c.learning_context='free_group'
  WHERE x.decision IN ('repeat','re_enroll') GROUP BY c.id,c.max_students HAVING count(*)>c.max_students)
 THEN RAISE EXCEPTION 'Capacité cumulée du groupe libre dépassée' USING ERRCODE='22023'; END IF;
 SELECT count(*) FILTER(WHERE x.decision='re_enroll'),count(*) FILTER(WHERE x.decision='repeat'),count(*) FILTER(WHERE x.decision='leave')
 INTO promoted,repeated,departed FROM jsonb_to_recordset(p_decisions) AS x(source_enrollment_id uuid,decision text,target_class_id uuid);
 RETURN jsonb_build_object('structurally_valid',true,'can_write',false,'source_count',n,'re_enroll',promoted,'repeat',repeated,'leave',departed);
END;
$review$;
REVOKE ALL ON FUNCTION schoolnet_private.review_lot5d_scoped_annual(uuid,uuid,jsonb,uuid) FROM PUBLIC,anon,authenticated,service_role;
COMMIT;
