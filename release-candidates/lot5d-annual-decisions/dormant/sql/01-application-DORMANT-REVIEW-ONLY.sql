-- GENERATED; source is build-dormant.py. REVIEW ONLY, NOT A MIGRATION.
-- Never deploy or activate without a separate owner decision.
BEGIN;
SET LOCAL search_path=pg_catalog;
SET LOCAL lock_timeout='3s';
SET LOCAL statement_timeout='60s';
DO $install$
DECLARE object_name text;
BEGIN
 IF current_user<>'postgres' OR session_user<>'postgres'
 OR current_setting('schoolnet.annual_install_authorization',true) IS DISTINCT FROM 'reviewed-dormant-v1'
 THEN RAISE EXCEPTION 'Autorisation distincte de livraison dormante requise' USING ERRCODE='42501'; END IF;
 IF (SELECT pg_get_userbyid(nspowner) FROM pg_namespace WHERE nspname='schoolnet_private') IS DISTINCT FROM current_user
 THEN RAISE EXCEPTION 'Propriétaire du schéma privé inattendu'; END IF;
 FOREACH object_name IN ARRAY ARRAY['schoolnet_private.lot5d_year_switch_permits','public.school_year_rollover_decisions','public.school_year_rollover_runs','public.school_year_rollover_audit','schoolnet_private.annual_rollover_decisions_v9','schoolnet_private.annual_rollover_decision_events_v9','schoolnet_private.annual_execution_receipts_v9','schoolnet_private.annual_sg_permits_v9'] LOOP
  IF to_regclass(object_name) IS NOT NULL THEN RAISE EXCEPTION 'Objet annuel déjà présent : %',object_name; END IF;
 END LOOP;
 IF EXISTS(SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname||'.'||p.proname=ANY(ARRAY['schoolnet_private.annual_release_enabled_v9','schoolnet_private.reject_lot5d_immutable_change','schoolnet_private.review_lot5d_scoped_annual','schoolnet_private.annual_actor_active_v9','schoolnet_private.annual_school_admin_v9','schoolnet_private.annual_family_v9','schoolnet_private.annual_central_v9','schoolnet_private.annual_target_ok_v9','schoolnet_private.annual_year_pair_v9','schoolnet_private.annual_source_ok_v9','schoolnet_private.annual_rollover_list_v9','schoolnet_private.annual_rollover_action_v9','schoolnet_private.annual_rollover_ready_v9','schoolnet_private.annual_sg_permit_valid_v9','schoolnet_private.annual_execution_plan_v9','schoolnet_private.finalize_lot5d_scoped_annual_v9']))
 THEN RAISE EXCEPTION 'Fonction annuelle déjà présente'; END IF;
 FOREACH object_name IN ARRAY ARRAY['public.school_years','public.levels','public.classes','public.profiles','public.student_enrollments','public.student_enrollment_events','public.class_students','public.schoolnet_schools','public.schoolnet_school_memberships','public.schoolnet_school_student_class_assignments','public.schoolnet_school_teacher_subject_assignments','public.schoolnet_school_audit','public.schoolnet_school_assignment_events','public.parent_links','public.public_enrollment_request_resolutions','auth.users','schoolnet_private.sg_admission_intents'] LOOP
  IF to_regclass(object_name) IS NULL THEN RAISE EXCEPTION 'Dépendance absente : %',object_name; END IF;
 END LOOP;
 IF to_regprocedure('auth.uid()') IS NULL OR to_regprocedure('public.is_admin()') IS NULL OR to_regprocedure('public.admin_set_current_school_year(uuid)') IS NULL OR to_regprocedure('schoolnet_private.sg_guard_enrollment()') IS NULL
 THEN RAISE EXCEPTION 'Fonctions de production attendues absentes'; END IF;
END $install$;
-- A deliberately constant false gate. No activation RPC, setting, row or grant.
CREATE FUNCTION schoolnet_private.annual_release_enabled_v9() RETURNS boolean
LANGUAGE sql IMMUTABLE SECURITY INVOKER SET search_path=pg_catalog AS $$ SELECT false $$;
REVOKE ALL ON FUNCTION schoolnet_private.annual_release_enabled_v9() FROM PUBLIC,anon,authenticated,service_role;

CREATE TABLE schoolnet_private.lot5d_year_switch_permits (
  tx_id bigint PRIMARY KEY,
  source_year_id uuid NOT NULL,
  target_year_id uuid NOT NULL,
  issued_at timestamptz NOT NULL DEFAULT pg_catalog.now()
);
REVOKE ALL ON TABLE schoolnet_private.lot5d_year_switch_permits FROM PUBLIC, anon, authenticated, service_role;
ALTER TABLE schoolnet_private.lot5d_year_switch_permits ENABLE ROW LEVEL SECURITY;

CREATE TABLE public.school_year_rollover_decisions (
  source_year_id uuid NOT NULL REFERENCES public.school_years(id) ON DELETE RESTRICT,
  target_year_id uuid NOT NULL REFERENCES public.school_years(id) ON DELETE RESTRICT,
  student_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  source_enrollment_id uuid NOT NULL REFERENCES public.student_enrollments(id) ON DELETE RESTRICT,
  decision text NOT NULL CHECK (decision IN ('pending','re_enroll','repeat','leave')),
  target_class_id uuid REFERENCES public.classes(id) ON DELETE RESTRICT,
  note text CHECK (note IS NULL OR pg_catalog.char_length(note)<=1000),
  decided_by uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  decided_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  PRIMARY KEY(source_year_id,target_year_id,student_id),
  CHECK (source_year_id <> target_year_id),
  CHECK (
    (decision IN ('re_enroll','repeat') AND target_class_id IS NOT NULL)
    OR (decision IN ('leave','pending') AND target_class_id IS NULL)
  )
);
CREATE TABLE public.school_year_rollover_runs (
  source_year_id uuid PRIMARY KEY REFERENCES public.school_years(id) ON DELETE RESTRICT,
  target_year_id uuid NOT NULL UNIQUE REFERENCES public.school_years(id) ON DELETE RESTRICT,
  operation_id uuid NOT NULL UNIQUE,
  finalized_by uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  finalized_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  source_students integer NOT NULL CHECK (source_students>=0),
  re_enrolled integer NOT NULL CHECK (re_enrolled>=0),
  repeated integer NOT NULL CHECK (repeated>=0),
  departed integer NOT NULL CHECK (departed>=0),
  CHECK (source_year_id<>target_year_id),
  CHECK (source_students=re_enrolled+repeated+departed)
);
CREATE TABLE public.school_year_rollover_audit (
  source_year_id uuid NOT NULL REFERENCES public.school_year_rollover_runs(source_year_id) ON DELETE RESTRICT,
  student_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  source_enrollment_id uuid NOT NULL REFERENCES public.student_enrollments(id) ON DELETE RESTRICT,
  target_enrollment_id uuid REFERENCES public.student_enrollments(id) ON DELETE RESTRICT,
  decision text NOT NULL CHECK (decision IN ('re_enroll','repeat','leave')),
  source_class_id uuid NOT NULL REFERENCES public.classes(id) ON DELETE RESTRICT,
  target_class_id uuid REFERENCES public.classes(id) ON DELETE RESTRICT,
  actor_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  happened_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  PRIMARY KEY(source_year_id,student_id)
);

ALTER TABLE public.school_year_rollover_decisions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.school_year_rollover_runs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.school_year_rollover_audit ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.school_year_rollover_decisions, public.school_year_rollover_runs,
 public.school_year_rollover_audit FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.reject_lot5d_immutable_change()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $immutable$
BEGIN
  RAISE EXCEPTION '5D AB : journal final immuable.' USING ERRCODE='42501';
END;
$immutable$;
CREATE TRIGGER trg_lot5d_runs_immutable BEFORE UPDATE OR DELETE ON public.school_year_rollover_runs
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.reject_lot5d_immutable_change();
CREATE TRIGGER trg_lot5d_audit_immutable BEFORE UPDATE OR DELETE ON public.school_year_rollover_audit
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.reject_lot5d_immutable_change();

CREATE FUNCTION schoolnet_private.review_lot5d_scoped_annual(
 p_source uuid,p_target uuid,p_decisions jsonb,p_actor uuid
) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $review$
DECLARE sy public.school_years%ROWTYPE; ty public.school_years%ROWTYPE;
 n integer; promoted integer; repeated integer; departed integer;
 d record;
BEGIN
 IF NOT schoolnet_private.annual_release_enabled_v9() OR p_actor IS NULL OR auth.uid() IS DISTINCT FROM p_actor OR public.is_admin() IS DISTINCT FROM true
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

CREATE TABLE schoolnet_private.annual_rollover_decisions_v9(
 source_enrollment_id uuid NOT NULL REFERENCES public.student_enrollments(id) ON DELETE RESTRICT,
 target_year_id uuid NOT NULL REFERENCES public.school_years(id) ON DELETE RESTRICT,
 source_year_id uuid NOT NULL REFERENCES public.school_years(id) ON DELETE RESTRICT,
 source_class_id uuid NOT NULL REFERENCES public.classes(id) ON DELETE RESTRICT,
 student_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 learning_context text NOT NULL CHECK(learning_context IN ('school','free_group','legacy_unclassified')),
 school_id uuid REFERENCES public.schoolnet_schools(id) ON DELETE RESTRICT,
 decision text NOT NULL CHECK(decision IN ('re_enroll','repeat','leave')),
 target_class_id uuid REFERENCES public.classes(id) ON DELETE RESTRICT,
 state text NOT NULL CHECK(state IN ('proposed','family_confirmed','family_declined','approved')),
 version integer NOT NULL CHECK(version>0),
 proposed_by uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 family_by uuid REFERENCES public.profiles(id) ON DELETE RESTRICT,
 approved_by uuid REFERENCES public.profiles(id) ON DELETE RESTRICT,
 updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(source_enrollment_id,target_year_id),
 CHECK(source_year_id<>target_year_id),
 CHECK((school_id IS NOT NULL)=(learning_context='school')),
 CHECK((target_class_id IS NULL)=(decision='leave')),
 CHECK((approved_by IS NOT NULL)=(state='approved')),
 CHECK((family_by IS NOT NULL)=(learning_context='free_group' AND state IN ('family_confirmed','family_declined','approved'))),
 CHECK(learning_context='free_group' OR state IN ('proposed','approved'))
);
CREATE TABLE schoolnet_private.annual_rollover_decision_events_v9(
 source_enrollment_id uuid NOT NULL,
 target_year_id uuid NOT NULL,
 version integer NOT NULL CHECK(version>0),
 action text NOT NULL CHECK(action IN ('propose','approve','confirm','decline','withdraw','verify')),
 actor_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 snapshot jsonb NOT NULL,
 verification_note text CHECK(verification_note IS NULL OR char_length(btrim(verification_note)) BETWEEN 10 AND 1000),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(source_enrollment_id,target_year_id,version),
 FOREIGN KEY(source_enrollment_id,target_year_id)
   REFERENCES schoolnet_private.annual_rollover_decisions_v9(source_enrollment_id,target_year_id) ON DELETE RESTRICT,
 CHECK((verification_note IS NOT NULL)=(action='verify'))
);
ALTER TABLE schoolnet_private.annual_rollover_decisions_v9 ENABLE ROW LEVEL SECURITY;
ALTER TABLE schoolnet_private.annual_rollover_decision_events_v9 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON schoolnet_private.annual_rollover_decisions_v9,schoolnet_private.annual_rollover_decision_events_v9 FROM PUBLIC,anon,authenticated,service_role;

-- Reuse the current identities, school memberships and Lot 5.C verified
-- links. A raw child_ids entry or historic resolution alone is insufficient.
CREATE FUNCTION schoolnet_private.annual_actor_active_v9(p_actor uuid,p_role text) RETURNS boolean
LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $$
 SELECT EXISTS(SELECT 1 FROM public.profiles p JOIN auth.users u ON u.id=p.id
  WHERE p.id=p_actor AND p.role::text=p_role AND u.last_sign_in_at IS NOT NULL
    AND u.deleted_at IS NULL AND NOT u.is_anonymous
    AND coalesce(u.banned_until,'-infinity'::timestamptz)<=now())
$$;
CREATE FUNCTION schoolnet_private.annual_school_admin_v9(p_actor uuid,p_school uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $$
 SELECT schoolnet_private.annual_actor_active_v9(p_actor,'school_admin') AND EXISTS(
   SELECT 1 FROM public.schoolnet_school_memberships m JOIN public.schoolnet_schools s ON s.id=m.school_id
   WHERE m.user_id=p_actor AND m.school_id=p_school AND m.member_role='school_admin'
      AND m.status='active' AND m.revoked_at IS NULL AND s.status='active')
$$;
CREATE FUNCTION schoolnet_private.annual_family_v9(p_parent uuid,p_student uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $$
 SELECT schoolnet_private.annual_actor_active_v9(p_parent,'parent')
   AND EXISTS(SELECT 1 FROM auth.users u WHERE u.id=p_parent AND u.email_confirmed_at IS NOT NULL)
   AND EXISTS(SELECT 1 FROM public.profiles p WHERE p.id=p_parent AND p_student=ANY(coalesce(p.child_ids,ARRAY[]::uuid[])))
   AND EXISTS(SELECT 1 FROM public.parent_links l WHERE l.parent_id=p_parent AND l.student_id=p_student)
   AND EXISTS(SELECT 1 FROM public.public_enrollment_request_resolutions r WHERE r.parent_id=p_parent AND r.student_id=p_student AND r.verified_at IS NOT NULL)
$$;
CREATE FUNCTION schoolnet_private.annual_central_v9(p_actor uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $$
 SELECT schoolnet_private.annual_actor_active_v9(p_actor,'admin')
$$;
-- Single-row counterpart to EXT-A, used before each transition. The global
-- structural review remains authoritative for conflicts and cumulative capacity.
CREATE FUNCTION schoolnet_private.annual_target_ok_v9(p_source_class uuid,p_target_year uuid,p_decision text,p_target_class uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $$
 SELECT coalesce(CASE WHEN p_decision='leave' THEN p_target_class IS NULL
 ELSE p_decision IN ('re_enroll','repeat') AND EXISTS(
   SELECT 1 FROM public.classes s JOIN public.levels sl ON sl.id=s.level_id
   JOIN public.classes t ON t.id=p_target_class JOIN public.school_years y ON y.id=p_target_year
   WHERE s.id=p_source_class AND t.learning_context=s.learning_context
     AND t.school_id IS NOT DISTINCT FROM s.school_id AND t.school_year=y.name
     AND (t.school_year_id=y.id OR (t.school_year_id IS NULL AND t.learning_context='legacy_unclassified'))
     AND ((p_decision='repeat' AND t.level_id=s.level_id) OR (p_decision='re_enroll' AND t.level_id=
       (SELECT l.id FROM public.levels l WHERE l.order_index>sl.order_index ORDER BY l.order_index LIMIT 1)))
     AND (t.learning_context<>'free_group' OR t.max_students BETWEEN 1 AND 100))
 END,false) AND NOT EXISTS(SELECT 1 FROM public.levels GROUP BY order_index HAVING count(*)>1)
$$;
CREATE FUNCTION schoolnet_private.annual_year_pair_v9(p_source uuid,p_target uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $$
 SELECT EXISTS(SELECT 1 FROM public.school_years s JOIN public.school_years t ON t.id=p_target
  WHERE s.id=p_source AND s.is_current AND NOT t.is_current AND t.starts_on>s.ends_on
   AND (SELECT count(*) FROM public.school_years WHERE is_current)=1
   AND NOT EXISTS(SELECT 1 FROM public.school_years y WHERE y.starts_on>s.starts_on AND y.starts_on<t.starts_on)
   AND NOT EXISTS(SELECT 1 FROM public.school_years a JOIN public.school_years b ON a.id<b.id AND a.starts_on<=b.ends_on AND b.starts_on<=a.ends_on))
$$;
CREATE FUNCTION schoolnet_private.annual_source_ok_v9(p_enrollment uuid,p_target_year uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $$
 SELECT EXISTS(
  SELECT 1 FROM public.student_enrollments e JOIN public.classes c ON c.id=e.class_id
    JOIN public.school_years y ON y.id=e.school_year_id JOIN public.profiles p ON p.id=e.student_id
  WHERE e.id=p_enrollment AND e.status::text='active' AND p.role::text='student'
   AND schoolnet_private.annual_year_pair_v9(y.id,p_target_year)
   AND c.school_year=y.name AND (c.school_year_id=y.id OR (c.school_year_id IS NULL AND c.learning_context='legacy_unclassified'))
   AND NOT EXISTS(SELECT 1 FROM public.student_enrollments t WHERE t.student_id=e.student_id AND t.school_year_id=p_target_year)
   AND CASE WHEN c.learning_context='school' THEN c.school_id IS NOT NULL
      AND EXISTS(SELECT 1 FROM public.schoolnet_schools s WHERE s.id=c.school_id AND s.status='active')
      AND EXISTS(SELECT 1 FROM public.schoolnet_school_memberships m WHERE m.school_id=c.school_id AND m.user_id=e.student_id AND m.member_role='student' AND m.status='active' AND m.revoked_at IS NULL)
      AND (SELECT count(*) FROM public.schoolnet_school_student_class_assignments a WHERE a.student_id=e.student_id AND a.school_year_id=y.id AND a.status='active' AND a.revoked_at IS NULL)=1
      AND EXISTS(SELECT 1 FROM public.schoolnet_school_student_class_assignments a WHERE a.student_id=e.student_id AND a.school_year_id=y.id AND a.school_id=c.school_id AND a.class_id=c.id AND a.status='active' AND a.revoked_at IS NULL)
    ELSE c.learning_context IN ('free_group','legacy_unclassified') AND c.school_id IS NULL
      AND EXISTS(SELECT 1 FROM public.class_students r WHERE r.student_id=e.student_id AND r.class_id=c.id) END)
$$;
-- Three role-scoped read paths, one contract. No notes, family identities or
-- other-school data are returned. Pagination uses the source enrollment id.
CREATE FUNCTION schoolnet_private.annual_rollover_list_v9(p_target uuid,p_after uuid DEFAULT NULL,p_limit integer DEFAULT 50) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE a uuid:=auth.uid(); r text; y uuid; result jsonb;
BEGIN
 IF NOT schoolnet_private.annual_release_enabled_v9() THEN RAISE EXCEPTION 'Recette jetable uniquement' USING ERRCODE='42501'; END IF;
 SELECT p.role::text INTO r FROM public.profiles p WHERE p.id=a;
 IF r IS NULL OR r NOT IN ('admin','school_admin','parent') OR NOT schoolnet_private.annual_actor_active_v9(a,r)
 THEN RAISE EXCEPTION 'Accès refusé' USING ERRCODE='42501'; END IF;
 IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'Pagination invalide' USING ERRCODE='22023'; END IF;
 SELECT id INTO y FROM public.school_years WHERE is_current;
 IF NOT schoolnet_private.annual_year_pair_v9(y,p_target) THEN RAISE EXCEPTION 'Année cible invalide' USING ERRCODE='22023'; END IF;
 SELECT coalesce(jsonb_agg(to_jsonb(rows) ORDER BY rows.source_enrollment_id),'[]'::jsonb) INTO result FROM (
  SELECT e.id AS source_enrollment_id,e.student_id,p.full_name AS student_name,c.id AS source_class_id,c.name AS source_class,
    c.school_id,c.learning_context,p_target AS target_year_id,
    coalesce(d.version,0) AS version,
    CASE WHEN d.version IS NULL THEN 'pending' WHEN d.source_class_id<>c.id OR d.student_id<>e.student_id OR d.learning_context<>c.learning_context OR d.school_id IS DISTINCT FROM c.school_id OR d.source_year_id<>e.school_year_id THEN 'stale' ELSE d.state END AS state,
    CASE WHEN d.source_class_id=c.id AND d.student_id=e.student_id AND d.learning_context=c.learning_context AND d.school_id IS NOT DISTINCT FROM c.school_id AND d.source_year_id=e.school_year_id THEN d.decision END AS decision,
    CASE WHEN d.source_class_id=c.id AND d.student_id=e.student_id AND d.learning_context=c.learning_context AND d.school_id IS NOT DISTINCT FROM c.school_id AND d.source_year_id=e.school_year_id THEN d.target_class_id END AS target_class_id,
    (SELECT t.name FROM public.classes t WHERE t.id=d.target_class_id AND d.source_class_id=c.id AND d.learning_context=c.learning_context AND d.school_id IS NOT DISTINCT FROM c.school_id AND d.student_id=e.student_id AND d.source_year_id=e.school_year_id) AS target_class_name,
    schoolnet_private.annual_source_ok_v9(e.id,p_target) AS source_valid,
    CASE WHEN r='parent' THEN '[]'::jsonb ELSE coalesce((SELECT jsonb_agg(jsonb_build_object('id',t.id,'name',t.name,'decision',v.decision) ORDER BY t.name,t.id,v.decision)
      FROM public.classes t CROSS JOIN (VALUES('repeat'),('re_enroll')) v(decision)
      WHERE schoolnet_private.annual_target_ok_v9(c.id,p_target,v.decision,t.id)),'[]'::jsonb) END AS target_options,
    coalesce(r='parent' AND d.family_by=a,false) AS own_family_response
  FROM public.student_enrollments e JOIN public.classes c ON c.id=e.class_id JOIN public.profiles p ON p.id=e.student_id
  LEFT JOIN schoolnet_private.annual_rollover_decisions_v9 d ON d.source_enrollment_id=e.id AND d.target_year_id=p_target
  WHERE e.school_year_id=y AND e.status::text='active' AND (p_after IS NULL OR e.id>p_after)
    AND (r='admin' OR (r='school_admin' AND c.learning_context='school' AND schoolnet_private.annual_school_admin_v9(a,c.school_id))
      OR (r='parent' AND c.learning_context='free_group' AND c.school_id IS NULL AND schoolnet_private.annual_family_v9(a,e.student_id)
          AND d.version IS NOT NULL))
  ORDER BY e.id LIMIT p_limit
 ) rows;
 RETURN result;
END $$;
-- Optimistic versions + a row lock on the source serialize proposals and
-- avoid replay/overwriting. Central staff cannot impersonate a local vote
-- or a parent; the authenticated actor is never an argument.
CREATE FUNCTION schoolnet_private.annual_rollover_action_v9(
 p_enrollment uuid,p_target uuid,p_action text,p_version integer,p_decision text DEFAULT NULL,p_class uuid DEFAULT NULL,p_note text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE a uuid:=auth.uid(); e public.student_enrollments%ROWTYPE; c public.classes%ROWTYPE;
 d schoolnet_private.annual_rollover_decisions_v9%ROWTYPE; old_version integer; local_actor boolean; central_actor boolean; family_actor boolean;
BEGIN
 IF NOT schoolnet_private.annual_release_enabled_v9() OR a IS NULL THEN RAISE EXCEPTION 'Recette authentifiée requise' USING ERRCODE='42501'; END IF;
 IF p_action IS NULL OR p_action NOT IN ('propose','approve','confirm','decline','withdraw','verify')
   OR p_version IS NULL OR p_version<0 OR (p_action<>'propose' AND (p_decision IS NOT NULL OR p_class IS NOT NULL))
   OR (p_action<>'verify' AND p_note IS NOT NULL)
   OR (p_action='verify' AND (p_note IS NULL OR char_length(btrim(p_note)) NOT BETWEEN 10 AND 1000))
 THEN RAISE EXCEPTION 'Action invalide' USING ERRCODE='22023'; END IF;
 SELECT * INTO e FROM public.student_enrollments WHERE id=p_enrollment FOR UPDATE;
 SELECT * INTO c FROM public.classes WHERE id=e.class_id;
 local_actor:=c.learning_context='school' AND schoolnet_private.annual_school_admin_v9(a,c.school_id);
 central_actor:=schoolnet_private.annual_central_v9(a) AND c.learning_context IN ('free_group','legacy_unclassified');
 family_actor:=c.learning_context='free_group' AND schoolnet_private.annual_family_v9(a,e.student_id);
 IF NOT coalesce(CASE WHEN p_action='propose' THEN local_actor OR central_actor
    WHEN p_action='approve' THEN local_actor OR (central_actor AND c.learning_context='legacy_unclassified')
    WHEN p_action='verify' THEN central_actor AND c.learning_context='free_group'
    ELSE family_actor END,false)
 THEN RAISE EXCEPTION 'Action non habilitée' USING ERRCODE='42501'; END IF;
 IF NOT schoolnet_private.annual_source_ok_v9(p_enrollment,p_target)
 THEN RAISE EXCEPTION 'Source ou calendrier à rapprocher' USING ERRCODE='22023'; END IF;
 SELECT * INTO d FROM schoolnet_private.annual_rollover_decisions_v9 WHERE source_enrollment_id=p_enrollment AND target_year_id=p_target FOR UPDATE;
 old_version:=coalesce(d.version,0);
 IF old_version<>p_version THEN RAISE EXCEPTION 'Version périmée : actualisez' USING ERRCODE='40001'; END IF;
 IF p_action='propose' THEN
   IF NOT schoolnet_private.annual_target_ok_v9(c.id,p_target,p_decision,p_class)
   THEN RAISE EXCEPTION 'Choix hors périmètre, niveau ou année' USING ERRCODE='22023'; END IF;
   INSERT INTO schoolnet_private.annual_rollover_decisions_v9(source_enrollment_id,target_year_id,source_year_id,source_class_id,student_id,learning_context,school_id,decision,target_class_id,state,version,proposed_by,family_by,approved_by)
   VALUES(e.id,p_target,e.school_year_id,c.id,e.student_id,c.learning_context,c.school_id,p_decision,p_class,'proposed',old_version+1,a,NULL,NULL)
   ON CONFLICT(source_enrollment_id,target_year_id) DO UPDATE SET
    source_year_id=excluded.source_year_id,source_class_id=excluded.source_class_id,student_id=excluded.student_id,
    learning_context=excluded.learning_context,school_id=excluded.school_id,decision=excluded.decision,target_class_id=excluded.target_class_id,
    state='proposed',version=excluded.version,proposed_by=a,family_by=NULL,approved_by=NULL,updated_at=clock_timestamp()
   RETURNING * INTO d;
 ELSE
   IF old_version=0 OR d.source_year_id<>e.school_year_id OR d.source_class_id<>c.id OR d.student_id<>e.student_id
     OR d.school_id IS DISTINCT FROM c.school_id OR d.learning_context<>c.learning_context
     OR NOT schoolnet_private.annual_target_ok_v9(c.id,p_target,d.decision,d.target_class_id)
     OR NOT (CASE WHEN c.learning_context='school' THEN schoolnet_private.annual_school_admin_v9(d.proposed_by,c.school_id)
             ELSE schoolnet_private.annual_central_v9(d.proposed_by) END)
   THEN RAISE EXCEPTION 'Proposition à renouveler' USING ERRCODE='22023'; END IF;
   IF p_action='approve' AND d.state='proposed' THEN d.state:='approved'; d.approved_by:=a;
   ELSIF p_action='confirm' AND d.state='proposed' THEN d.state:='family_confirmed'; d.family_by:=a;
   ELSIF p_action='decline' AND d.state='proposed' THEN d.state:='family_declined'; d.family_by:=a;
   ELSIF p_action='withdraw' AND d.state IN ('family_confirmed','approved') AND d.family_by=a
    THEN d.state:='family_declined'; d.approved_by:=NULL;
   ELSIF p_action='verify' AND d.state='family_confirmed' AND schoolnet_private.annual_family_v9(d.family_by,e.student_id)
    THEN d.state:='approved'; d.approved_by:=a;
   ELSE RAISE EXCEPTION 'Transition non autorisée' USING ERRCODE='22023'; END IF;
   UPDATE schoolnet_private.annual_rollover_decisions_v9 SET state=d.state,family_by=d.family_by,approved_by=d.approved_by,version=old_version+1,updated_at=clock_timestamp()
    WHERE source_enrollment_id=e.id AND target_year_id=p_target RETURNING * INTO d;
 END IF;
 INSERT INTO schoolnet_private.annual_rollover_decision_events_v9(source_enrollment_id,target_year_id,version,action,actor_id,snapshot,verification_note)
 VALUES(e.id,p_target,d.version,p_action,a,to_jsonb(d),CASE WHEN p_action='verify' THEN btrim(p_note) END);
 RETURN jsonb_build_object('source_enrollment_id',e.id,'target_year_id',p_target,'version',d.version,'state',d.state,'decision',d.decision,'target_class_id',d.target_class_id,'can_write_enrollments',false);
END $$;

-- Snapshot-only central coordination. Never a persistent authorization or
-- a calendar switch; no "finalize" entrypoint exists.
CREATE FUNCTION schoolnet_private.annual_rollover_ready_v9(p_source uuid,p_target uuid) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE a uuid:=auth.uid(); choices jsonb; summary jsonb;
BEGIN
 IF NOT schoolnet_private.annual_release_enabled_v9() OR NOT schoolnet_private.annual_central_v9(a) OR NOT public.is_admin()
 THEN RAISE EXCEPTION 'Administration centrale requise' USING ERRCODE='42501'; END IF;
 IF NOT schoolnet_private.annual_year_pair_v9(p_source,p_target) THEN RAISE EXCEPTION 'Calendrier invalide' USING ERRCODE='22023'; END IF;
 IF EXISTS(
  SELECT 1 FROM public.student_enrollments e JOIN public.classes c ON c.id=e.class_id
  LEFT JOIN schoolnet_private.annual_rollover_decisions_v9 d ON d.source_enrollment_id=e.id AND d.target_year_id=p_target
  WHERE e.school_year_id=p_source AND e.status::text='active' AND
   (d.state IS DISTINCT FROM 'approved' OR d.source_year_id IS DISTINCT FROM p_source OR d.source_class_id IS DISTINCT FROM c.id
    OR d.student_id IS DISTINCT FROM e.student_id OR d.learning_context IS DISTINCT FROM c.learning_context OR d.school_id IS DISTINCT FROM c.school_id
    OR NOT schoolnet_private.annual_source_ok_v9(e.id,p_target)
    OR NOT (CASE WHEN c.learning_context='school'
      THEN schoolnet_private.annual_school_admin_v9(d.proposed_by,c.school_id) AND schoolnet_private.annual_school_admin_v9(d.approved_by,c.school_id)
      WHEN c.learning_context='free_group'
      THEN schoolnet_private.annual_central_v9(d.proposed_by) AND schoolnet_private.annual_central_v9(d.approved_by) AND schoolnet_private.annual_family_v9(d.family_by,e.student_id)
      ELSE schoolnet_private.annual_central_v9(d.proposed_by) AND schoolnet_private.annual_central_v9(d.approved_by) END)))
 OR EXISTS(SELECT 1 FROM schoolnet_private.annual_rollover_decisions_v9 d WHERE d.target_year_id=p_target AND NOT EXISTS(
    SELECT 1 FROM public.student_enrollments e WHERE e.id=d.source_enrollment_id AND e.school_year_id=p_source AND e.status::text='active'))
 THEN RAISE EXCEPTION 'Décisions ou habilitations à vérifier' USING ERRCODE='22023'; END IF;
 SELECT jsonb_agg(jsonb_build_object('source_enrollment_id',d.source_enrollment_id,'decision',d.decision,'target_class_id',d.target_class_id) ORDER BY d.source_enrollment_id)
 INTO choices FROM schoolnet_private.annual_rollover_decisions_v9 d WHERE d.source_year_id=p_source AND d.target_year_id=p_target;
 summary:=schoolnet_private.review_lot5d_scoped_annual(p_source,p_target,coalesce(choices,'[]'::jsonb),a);
 RETURN summary||jsonb_build_object('decisions_verified',true,'can_write_enrollments',false,'activation_required',true);
END $$;
REVOKE ALL ON FUNCTION
 schoolnet_private.annual_actor_active_v9(uuid,text),schoolnet_private.annual_school_admin_v9(uuid,uuid),
 schoolnet_private.annual_family_v9(uuid,uuid),schoolnet_private.annual_central_v9(uuid),
 schoolnet_private.annual_target_ok_v9(uuid,uuid,text,uuid),schoolnet_private.annual_year_pair_v9(uuid,uuid),schoolnet_private.annual_source_ok_v9(uuid,uuid),
 schoolnet_private.annual_rollover_list_v9(uuid,uuid,integer),
 schoolnet_private.annual_rollover_action_v9(uuid,uuid,text,integer,text,uuid,text),
 schoolnet_private.annual_rollover_ready_v9(uuid,uuid)
 FROM PUBLIC,anon,authenticated,service_role;

CREATE TABLE schoolnet_private.annual_execution_receipts_v9(
 source_year_id uuid PRIMARY KEY REFERENCES public.school_year_rollover_runs(source_year_id) ON DELETE RESTRICT,
 plan_digest text NOT NULL CHECK(plan_digest ~ '^[0-9a-f]{64}$'),
 confirmed_target_name text NOT NULL
);
CREATE TRIGGER trg_annual_execution_receipt_immutable BEFORE UPDATE OR DELETE ON schoolnet_private.annual_execution_receipts_v9
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.reject_lot5d_immutable_change();
CREATE TABLE schoolnet_private.annual_sg_permits_v9(
 transaction_id bigint PRIMARY KEY,
 source_enrollment_id uuid NOT NULL REFERENCES public.student_enrollments(id),
 target_year_id uuid NOT NULL REFERENCES public.school_years(id),
 target_enrollment_id uuid NOT NULL UNIQUE,
 decision_version integer NOT NULL CHECK(decision_version>0),
 operation_id uuid NOT NULL REFERENCES public.school_year_rollover_runs(operation_id),
 FOREIGN KEY(source_enrollment_id,target_year_id) REFERENCES schoolnet_private.annual_rollover_decisions_v9(source_enrollment_id,target_year_id)
);
ALTER TABLE schoolnet_private.annual_execution_receipts_v9 ENABLE ROW LEVEL SECURITY;
ALTER TABLE schoolnet_private.annual_sg_permits_v9 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON schoolnet_private.annual_execution_receipts_v9,schoolnet_private.annual_sg_permits_v9 FROM PUBLIC,anon,authenticated,service_role;
-- Exact one-row, transaction-bound permit; not an SG admission intention.
CREATE FUNCTION schoolnet_private.annual_sg_permit_valid_v9(p_new public.student_enrollments) RETURNS boolean
LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $$
 SELECT schoolnet_private.annual_release_enabled_v9() AND EXISTS(
  SELECT 1 FROM schoolnet_private.annual_sg_permits_v9 p
  JOIN schoolnet_private.annual_rollover_decisions_v9 d ON d.source_enrollment_id=p.source_enrollment_id AND d.target_year_id=p.target_year_id AND d.version=p.decision_version
  JOIN public.student_enrollments e ON e.id=d.source_enrollment_id
  JOIN public.school_year_rollover_runs r ON r.operation_id=p.operation_id AND r.source_year_id=d.source_year_id AND r.target_year_id=d.target_year_id
  JOIN schoolnet_private.annual_execution_receipts_v9 x ON x.source_year_id=r.source_year_id
  WHERE p.transaction_id=txid_current() AND p.target_enrollment_id=p_new.id
    AND d.state='approved' AND d.learning_context='free_group' AND d.decision IN ('re_enroll','repeat')
    AND d.student_id=p_new.student_id AND d.target_class_id=p_new.class_id AND d.target_year_id=p_new.school_year_id
    AND e.student_id=d.student_id AND e.school_year_id=d.source_year_id AND e.class_id=d.source_class_id AND e.status::text='completed'
    AND p_new.admission_type='continuing' AND p_new.status::text='active'
    AND r.finalized_by=auth.uid() AND schoolnet_private.annual_central_v9(r.finalized_by)
    AND schoolnet_private.annual_family_v9(d.family_by,d.student_id)
    AND schoolnet_private.annual_central_v9(d.proposed_by) AND schoolnet_private.annual_central_v9(d.approved_by))
$$;
-- Preview binds exact approved decisions (including versions and audit
-- snapshots), the source registry/catalog and the central actor. The hash is
-- a stale-plan check, never an authorization token.
CREATE FUNCTION schoolnet_private.annual_execution_plan_v9(p_source uuid,p_target uuid) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog SET TimeZone='UTC' AS $$
DECLARE summary jsonb; evidence jsonb; digest text;
BEGIN
 IF NOT schoolnet_private.annual_release_enabled_v9() OR NOT schoolnet_private.annual_central_v9(auth.uid()) OR NOT public.is_admin()
 THEN RAISE EXCEPTION 'Administration centrale vérifiée requise' USING ERRCODE='42501'; END IF;
 summary:=schoolnet_private.annual_rollover_ready_v9(p_source,p_target);
 IF EXISTS(SELECT 1 FROM schoolnet_private.annual_rollover_decisions_v9 d
  LEFT JOIN schoolnet_private.annual_rollover_decision_events_v9 v ON v.source_enrollment_id=d.source_enrollment_id AND v.target_year_id=d.target_year_id AND v.version=d.version
  JOIN public.classes c ON c.id=d.source_class_id JOIN public.profiles p ON p.id=d.student_id
  WHERE d.source_year_id=p_source AND d.target_year_id=p_target
  AND ((v.snapshot-'updated_at') IS DISTINCT FROM (to_jsonb(d)-'updated_at')
    OR (v.snapshot->>'updated_at')::timestamptz IS DISTINCT FROM d.updated_at OR v.actor_id IS DISTINCT FROM d.approved_by
    OR v.action IS DISTINCT FROM CASE WHEN d.learning_context='free_group' THEN 'verify' ELSE 'approve' END
    OR d.version<>(SELECT count(*) FROM schoolnet_private.annual_rollover_decision_events_v9 a WHERE a.source_enrollment_id=d.source_enrollment_id AND a.target_year_id=d.target_year_id)
    OR (p.class_name IS NOT NULL AND p.class_name<>c.name)
    OR EXISTS(SELECT 1 FROM public.class_students cs JOIN public.classes sc ON sc.id=cs.class_id WHERE cs.student_id=d.student_id
      AND sc.school_year=c.school_year AND cs.class_id<>c.id)))
 THEN RAISE EXCEPTION 'Historique décisionnel ou classe de profil à rapprocher' USING ERRCODE='22023'; END IF;
 IF EXISTS(SELECT 1 FROM schoolnet_private.sg_admission_intents) OR EXISTS(SELECT 1 FROM schoolnet_private.annual_sg_permits_v9)
  OR EXISTS(SELECT 1 FROM schoolnet_private.lot5d_year_switch_permits)
 THEN RAISE EXCEPTION 'Autre opération ou preuve résiduelle' USING ERRCODE='22023'; END IF;
 SELECT jsonb_build_object(
  'actor',auth.uid(),'source',p_source,'target',p_target,'summary',summary,
  'decisions',(SELECT jsonb_agg(to_jsonb(d) ORDER BY d.source_enrollment_id) FROM schoolnet_private.annual_rollover_decisions_v9 d WHERE d.source_year_id=p_source AND d.target_year_id=p_target),
  'decision_events',(SELECT jsonb_agg(to_jsonb(v) ORDER BY v.source_enrollment_id,v.version) FROM schoolnet_private.annual_rollover_decision_events_v9 v JOIN schoolnet_private.annual_rollover_decisions_v9 d USING(source_enrollment_id,target_year_id) WHERE d.source_year_id=p_source AND d.target_year_id=p_target),
  'years',(SELECT jsonb_agg(to_jsonb(y) ORDER BY y.id) FROM public.school_years y),
  'levels',(SELECT jsonb_agg(to_jsonb(l) ORDER BY l.id) FROM public.levels l),
  'classes',(SELECT jsonb_agg(to_jsonb(c) ORDER BY c.id) FROM public.classes c WHERE c.school_year_id IN(p_source,p_target) OR c.school_year IN(SELECT name FROM public.school_years WHERE id IN(p_source,p_target))),
  'enrollments',(SELECT jsonb_agg(to_jsonb(e) ORDER BY e.id) FROM public.student_enrollments e WHERE e.school_year_id IN(p_source,p_target)),
  'school_assignments',(SELECT jsonb_agg(to_jsonb(a) ORDER BY a.id) FROM public.schoolnet_school_student_class_assignments a WHERE a.school_year_id IN(p_source,p_target)),
  'profiles',(SELECT jsonb_agg(jsonb_build_array(p.id,p.role,p.class_name) ORDER BY p.id) FROM public.profiles p JOIN public.student_enrollments e ON e.student_id=p.id WHERE e.school_year_id=p_source AND e.status::text='active')
 ) INTO evidence;
 digest:=encode(sha256(convert_to(evidence::text,'UTF8')),'hex');
 RETURN summary||jsonb_build_object('plan_digest',digest,'confirmation_name',(SELECT name FROM public.school_years WHERE id=p_target),'candidate_only',true);
END $$;
-- Owner-only SQL candidate. No gateway or browser write action. All dependent
-- tables are locked before the authoritative readiness check. READ COMMITTED
-- is required so a waiting operation sees the latest committed state.
CREATE FUNCTION schoolnet_private.finalize_lot5d_scoped_annual_v9(
 p_source uuid,p_target uuid,p_confirmation text,p_actor uuid,p_operation uuid,p_digest text
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE sy public.school_years%ROWTYPE; ty public.school_years%ROWTYPE;
 r public.school_year_rollover_runs%ROWTYPE; receipt schoolnet_private.annual_execution_receipts_v9%ROWTYPE;
 plan jsonb; d record; target_en uuid; assignment_id uuid; n integer; promoted integer; repeated integer; departed integer; affected integer; created integer:=0; official_created integer:=0;
BEGIN
 IF NOT schoolnet_private.annual_release_enabled_v9() OR p_actor IS NULL OR auth.uid() IS DISTINCT FROM p_actor
 OR NOT schoolnet_private.annual_central_v9(p_actor) OR NOT public.is_admin()
 THEN RAISE EXCEPTION 'Administration centrale vérifiée requise' USING ERRCODE='42501'; END IF;
 IF p_source IS NULL OR p_target IS NULL OR p_source=p_target OR p_operation IS NULL
 OR p_digest IS NULL OR p_digest !~ '^[0-9a-f]{64}$' OR p_confirmation IS NULL
 OR current_setting('transaction_isolation')<>'read committed'
 THEN RAISE EXCEPTION 'Contrat de bascule invalide' USING ERRCODE='22023'; END IF;
 PERFORM set_config('lock_timeout','3s',true);
 LOCK TABLE public.school_years,public.classes,public.levels,public.student_enrollments,
 public.student_enrollment_events,public.class_students,public.profiles,
 public.school_year_rollover_decisions,public.school_year_rollover_runs,public.school_year_rollover_audit,
 public.schoolnet_school_student_class_assignments,public.schoolnet_school_teacher_subject_assignments,
 public.schoolnet_school_assignment_events,public.schoolnet_school_audit,public.schoolnet_schools,public.schoolnet_school_memberships,
 public.parent_links,public.public_enrollment_request_resolutions,auth.users,
 schoolnet_private.annual_rollover_decisions_v9,schoolnet_private.annual_rollover_decision_events_v9,
 schoolnet_private.annual_execution_receipts_v9,schoolnet_private.lot5d_year_switch_permits,
 schoolnet_private.sg_admission_intents,schoolnet_private.annual_sg_permits_v9 IN SHARE ROW EXCLUSIVE MODE;
 -- Recheck actor after locks, including on replay.
 IF NOT schoolnet_private.annual_central_v9(p_actor) OR NOT public.is_admin() THEN
  RAISE EXCEPTION 'Administration centrale révoquée' USING ERRCODE='42501'; END IF;
 SELECT * INTO sy FROM public.school_years WHERE id=p_source;
 SELECT * INTO ty FROM public.school_years WHERE id=p_target;
 IF sy.id IS NULL OR ty.id IS NULL OR p_confirmation<>ty.name THEN RAISE EXCEPTION 'Nom exact année cible requis' USING ERRCODE='22023'; END IF;
 SELECT * INTO r FROM public.school_year_rollover_runs WHERE source_year_id=p_source;
 IF FOUND THEN
  SELECT * INTO receipt FROM schoolnet_private.annual_execution_receipts_v9 WHERE source_year_id=p_source;
  IF receipt.source_year_id IS NULL OR r.target_year_id<>p_target OR r.operation_id<>p_operation OR r.finalized_by<>p_actor
   OR receipt.plan_digest<>p_digest OR receipt.confirmed_target_name<>p_confirmation
  THEN RAISE EXCEPTION 'Bascule déjà enregistrée ou clé différente' USING ERRCODE='22023'; END IF;
  RETURN jsonb_build_object('operation_id',r.operation_id,'source_year_id',p_source,'target_year_id',p_target,'source_count',r.source_students,'re_enroll',r.re_enrolled,'repeat',r.repeated,'leave',r.departed,'plan_digest',receipt.plan_digest);
 END IF;
 IF EXISTS(SELECT 1 FROM public.school_year_rollover_runs WHERE operation_id=p_operation OR target_year_id=p_target)
 THEN RAISE EXCEPTION 'Identifiant ou année cible déjà utilisé' USING ERRCODE='22023'; END IF;
 plan:=schoolnet_private.annual_execution_plan_v9(p_source,p_target);
 IF plan->>'plan_digest' IS DISTINCT FROM p_digest THEN RAISE EXCEPTION 'Plan modifié : nouvelle revue requise' USING ERRCODE='40001'; END IF;
 n:=(plan->>'source_count')::integer; promoted:=(plan->>'re_enroll')::integer; repeated:=(plan->>'repeat')::integer; departed:=(plan->>'leave')::integer;
 INSERT INTO public.school_year_rollover_runs(source_year_id,target_year_id,operation_id,finalized_by,source_students,re_enrolled,repeated,departed)
 VALUES(p_source,p_target,p_operation,p_actor,n,promoted,repeated,departed);
 INSERT INTO schoolnet_private.annual_execution_receipts_v9 VALUES(p_source,p_digest,p_confirmation);
 -- Preserve old entries: only close their status, retaining identifiers,
 -- prior class, dates, numbers, roster and official assignments for history.
 UPDATE public.student_enrollments SET status='completed',updated_by=p_actor WHERE school_year_id=p_source AND status='active';
 GET DIAGNOSTICS affected=ROW_COUNT;
 IF affected<>n THEN RAISE EXCEPTION 'Dossiers source incomplets'; END IF;
 INSERT INTO schoolnet_private.lot5d_year_switch_permits(tx_id,source_year_id,target_year_id) VALUES(txid_current(),p_source,p_target);
 UPDATE public.school_years SET is_current=false WHERE id=p_source;
 UPDATE public.school_years SET is_current=true WHERE id=p_target;
 DELETE FROM schoolnet_private.lot5d_year_switch_permits WHERE tx_id=txid_current();
 FOR d IN SELECT a.*,src.name AS source_name,dst.name AS target_name FROM schoolnet_private.annual_rollover_decisions_v9 a
  JOIN public.classes src ON src.id=a.source_class_id LEFT JOIN public.classes dst ON dst.id=a.target_class_id
  WHERE a.source_year_id=p_source AND a.target_year_id=p_target ORDER BY a.source_enrollment_id
 LOOP
  target_en:=NULL;
  IF d.decision IN ('re_enroll','repeat') THEN
   target_en:=gen_random_uuid();
   IF d.learning_context='free_group' THEN
    INSERT INTO schoolnet_private.annual_sg_permits_v9 VALUES(txid_current(),d.source_enrollment_id,p_target,target_en,d.version,p_operation);
   END IF;
   INSERT INTO public.student_enrollments(id,student_id,school_year_id,class_id,status,enrolled_on,admission_type,created_by,updated_by)
    VALUES(target_en,d.student_id,p_target,d.target_class_id,'active',ty.starts_on,'continuing',p_actor,p_actor);
   IF d.learning_context='free_group' THEN
    DELETE FROM schoolnet_private.annual_sg_permits_v9 WHERE transaction_id=txid_current() AND target_enrollment_id=target_en;
   END IF;
   IF d.learning_context='school' THEN
    -- Same S3-C invariants and journals, with the local decision approver
    -- as assignment author and actual executing central actor in the audit.
    INSERT INTO public.schoolnet_school_student_class_assignments(school_id,class_id,school_year_id,student_id,assigned_by)
     VALUES(d.school_id,d.target_class_id,p_target,d.student_id,d.approved_by) RETURNING id INTO assignment_id;
    INSERT INTO public.schoolnet_school_audit(school_id,action,actor_id,target_user_id)
     VALUES(d.school_id,'school_student_class_assigned',p_actor,d.student_id);
    INSERT INTO public.schoolnet_school_assignment_events(school_id,assignment_kind,assignment_id,class_id,school_year_id,person_id,subject_id,action,actor_id)
     VALUES(d.school_id,'student_class',assignment_id,d.target_class_id,p_target,d.student_id,NULL,'assigned',p_actor);
    official_created:=official_created+1;
   ELSE
    INSERT INTO public.class_students(class_id,student_id) VALUES(d.target_class_id,d.student_id);
   END IF;
   created:=created+1;
  END IF;
  UPDATE public.profiles SET class_name=d.target_name WHERE id=d.student_id AND (class_name IS NULL OR class_name=d.source_name);
  IF NOT FOUND THEN RAISE EXCEPTION 'Profil source modifié'; END IF;
  INSERT INTO public.school_year_rollover_audit(source_year_id,student_id,source_enrollment_id,target_enrollment_id,decision,source_class_id,target_class_id,actor_id)
   VALUES(p_source,d.student_id,d.source_enrollment_id,target_en,d.decision,d.source_class_id,d.target_class_id,p_actor);
 END LOOP;
 -- Assert all new projections and calendar after triggers, before commit.
 IF created<>promoted+repeated
 OR (SELECT count(*) FROM public.school_years WHERE is_current)<>1
 OR NOT (SELECT is_current FROM public.school_years WHERE id=p_target)
 OR EXISTS(SELECT 1 FROM public.student_enrollments WHERE status='active' AND school_year_id<>p_target)
 OR (SELECT count(*) FROM public.student_enrollments WHERE school_year_id=p_target AND status='active')<>created
 OR (SELECT count(*) FROM public.school_year_rollover_audit WHERE source_year_id=p_source)<>n
 OR (SELECT count(*) FROM public.schoolnet_school_student_class_assignments WHERE school_year_id=p_target AND status='active')<>official_created
 OR EXISTS(SELECT 1 FROM schoolnet_private.annual_rollover_decisions_v9 x JOIN public.school_year_rollover_audit a ON a.source_enrollment_id=x.source_enrollment_id AND a.source_year_id=p_source
  LEFT JOIN public.student_enrollments e ON e.id=a.target_enrollment_id
  WHERE x.source_year_id=p_source AND x.target_year_id=p_target AND
  (a.decision<>x.decision OR a.target_class_id IS DISTINCT FROM x.target_class_id OR (x.decision='leave' AND a.target_enrollment_id IS NOT NULL)
   OR (x.decision<>'leave' AND (e.id IS NULL OR e.student_id<>x.student_id OR e.class_id<>x.target_class_id OR e.school_year_id<>p_target OR e.status<>'active'
    OR (x.learning_context='school' AND NOT EXISTS(SELECT 1 FROM public.schoolnet_school_student_class_assignments s WHERE s.school_id=x.school_id AND s.student_id=x.student_id AND s.class_id=x.target_class_id AND s.school_year_id=p_target AND s.status='active'))
    OR (x.learning_context<>'school' AND NOT EXISTS(SELECT 1 FROM public.class_students cs WHERE cs.class_id=x.target_class_id AND cs.student_id=x.student_id))))))
 OR EXISTS(SELECT 1 FROM schoolnet_private.annual_sg_permits_v9) OR EXISTS(SELECT 1 FROM schoolnet_private.sg_admission_intents)
 OR EXISTS(SELECT 1 FROM schoolnet_private.lot5d_year_switch_permits)
 THEN RAISE EXCEPTION 'Postconditions de bascule non satisfaites'; END IF;
 RETURN jsonb_build_object('operation_id',p_operation,'source_year_id',p_source,'target_year_id',p_target,'source_count',n,'re_enroll',promoted,'repeat',repeated,'leave',departed,'plan_digest',p_digest);
END $$;
REVOKE ALL ON FUNCTION schoolnet_private.annual_sg_permit_valid_v9(public.student_enrollments),
 schoolnet_private.annual_execution_plan_v9(uuid,uuid),schoolnet_private.finalize_lot5d_scoped_annual_v9(uuid,uuid,text,uuid,uuid,text)
 FROM PUBLIC,anon,authenticated,service_role;

DO $acl$
DECLARE obj record; g record; role_sql text;
BEGIN
 FOR obj IN SELECT c.oid,format('%I.%I',n.nspname,c.relname) objname,c.relowner owner,c.relacl acl
  FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
  WHERE n.nspname||'.'||c.relname=ANY(ARRAY['schoolnet_private.lot5d_year_switch_permits','public.school_year_rollover_decisions','public.school_year_rollover_runs','public.school_year_rollover_audit','schoolnet_private.annual_rollover_decisions_v9','schoolnet_private.annual_rollover_decision_events_v9','schoolnet_private.annual_execution_receipts_v9','schoolnet_private.annual_sg_permits_v9'])
 LOOP
  FOR g IN SELECT DISTINCT grantee FROM aclexplode(coalesce(obj.acl,acldefault('r',obj.owner))) WHERE grantee<>obj.owner LOOP
   role_sql:=CASE WHEN g.grantee=0 THEN 'PUBLIC' ELSE quote_ident(pg_get_userbyid(g.grantee)) END;
   EXECUTE format('REVOKE ALL ON TABLE %s FROM %s CASCADE',obj.objname,role_sql);
  END LOOP;
 END LOOP;
 FOR obj IN SELECT p.oid,p.oid::regprocedure::text objname,p.proowner owner,p.proacl acl
  FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
  WHERE n.nspname||'.'||p.proname=ANY(ARRAY['schoolnet_private.annual_release_enabled_v9','schoolnet_private.reject_lot5d_immutable_change','schoolnet_private.review_lot5d_scoped_annual','schoolnet_private.annual_actor_active_v9','schoolnet_private.annual_school_admin_v9','schoolnet_private.annual_family_v9','schoolnet_private.annual_central_v9','schoolnet_private.annual_target_ok_v9','schoolnet_private.annual_year_pair_v9','schoolnet_private.annual_source_ok_v9','schoolnet_private.annual_rollover_list_v9','schoolnet_private.annual_rollover_action_v9','schoolnet_private.annual_rollover_ready_v9','schoolnet_private.annual_sg_permit_valid_v9','schoolnet_private.annual_execution_plan_v9','schoolnet_private.finalize_lot5d_scoped_annual_v9'])
 LOOP
  FOR g IN SELECT DISTINCT grantee FROM aclexplode(coalesce(obj.acl,acldefault('f',obj.owner))) WHERE grantee<>obj.owner LOOP
   role_sql:=CASE WHEN g.grantee=0 THEN 'PUBLIC' ELSE quote_ident(pg_get_userbyid(g.grantee)) END;
   EXECUTE format('REVOKE ALL ON FUNCTION %s FROM %s CASCADE',obj.objname,role_sql);
  END LOOP;
 END LOOP;
END $acl$;
DO $verify$
BEGIN
 IF schoolnet_private.annual_release_enabled_v9()
 OR EXISTS(SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace CROSS JOIN LATERAL aclexplode(coalesce(c.relacl,acldefault('r',c.relowner))) a
  WHERE n.nspname||'.'||c.relname=ANY(ARRAY['schoolnet_private.lot5d_year_switch_permits','public.school_year_rollover_decisions','public.school_year_rollover_runs','public.school_year_rollover_audit','schoolnet_private.annual_rollover_decisions_v9','schoolnet_private.annual_rollover_decision_events_v9','schoolnet_private.annual_execution_receipts_v9','schoolnet_private.annual_sg_permits_v9']) AND (NOT c.relrowsecurity OR a.grantee<>c.relowner))
 OR EXISTS(SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
  WHERE n.nspname||'.'||p.proname=ANY(ARRAY['schoolnet_private.annual_release_enabled_v9','schoolnet_private.reject_lot5d_immutable_change','schoolnet_private.review_lot5d_scoped_annual','schoolnet_private.annual_actor_active_v9','schoolnet_private.annual_school_admin_v9','schoolnet_private.annual_family_v9','schoolnet_private.annual_central_v9','schoolnet_private.annual_target_ok_v9','schoolnet_private.annual_year_pair_v9','schoolnet_private.annual_source_ok_v9','schoolnet_private.annual_rollover_list_v9','schoolnet_private.annual_rollover_action_v9','schoolnet_private.annual_rollover_ready_v9','schoolnet_private.annual_sg_permit_valid_v9','schoolnet_private.annual_execution_plan_v9','schoolnet_private.finalize_lot5d_scoped_annual_v9']) AND a.grantee<>p.proowner)
 THEN RAISE EXCEPTION 'Contrôle dormant/ACL échoué'; END IF;
END $verify$;
COMMIT;
