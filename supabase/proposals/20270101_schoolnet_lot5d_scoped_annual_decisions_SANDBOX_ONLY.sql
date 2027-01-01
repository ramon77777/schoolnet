-- SCHOOLNET V9 / 5.D-EXT-B. Candidate only, NOT a migration.
-- Persistent proposals and verifications in the disposable database.
-- Never changes an enrollment, its event history, roster, school year or R2.5.
BEGIN;
DO $$ BEGIN
 IF current_database()<>'schoolnet_lot5d_ci' THEN RAISE EXCEPTION 'Recette jetable uniquement'; END IF;
 IF to_regprocedure('schoolnet_private.review_lot5d_scoped_annual(uuid,uuid,jsonb,uuid)') IS NULL
 THEN RAISE EXCEPTION 'EXT-A requis'; END IF;
END $$;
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
 IF current_database()<>'schoolnet_lot5d_ci' THEN RAISE EXCEPTION 'Recette jetable uniquement' USING ERRCODE='42501'; END IF;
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
 IF current_database()<>'schoolnet_lot5d_ci' OR a IS NULL THEN RAISE EXCEPTION 'Recette authentifiée requise' USING ERRCODE='42501'; END IF;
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
 IF current_database()<>'schoolnet_lot5d_ci' OR NOT schoolnet_private.annual_central_v9(a) OR NOT public.is_admin()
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
COMMIT;
