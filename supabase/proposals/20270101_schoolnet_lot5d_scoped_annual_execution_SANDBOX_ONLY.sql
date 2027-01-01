-- V9 EXT-D: disposable candidate, NOT a migration or API.
BEGIN;
DO $$ BEGIN
 IF current_database()<>'schoolnet_lot5d_ci' THEN RAISE EXCEPTION 'Recette jetable uniquement' USING ERRCODE='42501'; END IF;
 IF to_regprocedure('schoolnet_private.annual_rollover_ready_v9(uuid,uuid)') IS NULL
 OR to_regclass('schoolnet_private.lot5d_year_switch_permits') IS NULL
 OR to_regprocedure('schoolnet_private.sg_guard_enrollment()') IS NULL
 THEN RAISE EXCEPTION 'EXT-A/B et gardes existantes requis'; END IF;
END $$;
-- Reuse the immutable legacy run/audit tables. One private receipt binds the
-- exact reviewed version and distinguishes a V9 execution from a legacy run.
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
 SELECT current_database()='schoolnet_lot5d_ci' AND EXISTS(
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
-- Extend only the admission check of the exact already-installed SG guard.
-- Fail closed if its definition no longer matches. No trigger is disabled,
-- and current-year, transfer, status and capacity protections stay untouched.
DO $patch$
DECLARE old_def text; new_def text; old_clause text:=E' ) THEN RAISE EXCEPTION \'Utilisez la finalisation vérifiée d’une demande SCHOOLNET Général.\'';
BEGIN
 SELECT pg_get_functiondef('schoolnet_private.sg_guard_enrollment()'::regprocedure) INTO old_def;
 IF position(old_clause IN old_def)=0 OR position(old_clause IN substring(old_def FROM position(old_clause IN old_def)+length(old_clause)))<>0
 THEN RAISE EXCEPTION 'Garde SG différente : revoir le candidat'; END IF;
 new_def:=replace(old_def,old_clause,E' ) AND NOT schoolnet_private.annual_sg_permit_valid_v9(NEW) THEN RAISE EXCEPTION \'Utilisez la finalisation vérifiée d’une demande SCHOOLNET Général.\'');
 EXECUTE new_def;
END
$patch$;
-- Preview binds exact approved decisions (including versions and audit
-- snapshots), the source registry/catalog and the central actor. The hash is
-- a stale-plan check, never an authorization token.
CREATE FUNCTION schoolnet_private.annual_execution_plan_v9(p_source uuid,p_target uuid) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog SET TimeZone='UTC' AS $$
DECLARE summary jsonb; evidence jsonb; digest text;
BEGIN
 IF current_database()<>'schoolnet_lot5d_ci' OR NOT schoolnet_private.annual_central_v9(auth.uid()) OR NOT public.is_admin()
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
 IF current_database()<>'schoolnet_lot5d_ci' OR p_actor IS NULL OR auth.uid() IS DISTINCT FROM p_actor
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
COMMIT;
