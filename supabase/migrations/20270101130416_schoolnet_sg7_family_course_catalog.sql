-- SG-7: read-only course memberships for family views and teacher counters.
-- Reuses the admission registry; never copies course enrollments.
BEGIN;
CREATE FUNCTION schoolnet_private.sg7_course_memberships(p_students uuid[],p_courses uuid[]) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE role_name text:=public.get_my_role()::text; ids uuid[];
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Connexion requise.' USING ERRCODE='42501'; END IF;
 IF role_name='parent' THEN
  IF p_students IS NULL OR p_courses IS NOT NULL OR cardinality(p_students)>50 THEN RAISE EXCEPTION 'Liste d’enfants invalide.' USING ERRCODE='22023'; END IF;
  ids:=p_students;
  IF EXISTS(SELECT 1 FROM unnest(ids) student WHERE NOT coalesce(public.is_linked_parent_of(student),false)) THEN
   RAISE EXCEPTION 'Enfant non rattaché à ce parent.' USING ERRCODE='42501'; END IF;
 ELSIF role_name='teacher' THEN
  IF p_courses IS NULL OR p_students IS NOT NULL OR cardinality(p_courses)>100 THEN RAISE EXCEPTION 'Liste de cours invalide.' USING ERRCODE='22023'; END IF;
  ids:=p_courses;
  IF EXISTS(SELECT 1 FROM unnest(ids) course WHERE NOT coalesce(public.can_manage_course(course),false)) THEN
   RAISE EXCEPTION 'Cours non affecté à cet enseignant.' USING ERRCODE='42501'; END IF;
 ELSE RAISE EXCEPTION 'Accès parent ou enseignant requis.' USING ERRCODE='42501'; END IF;
 IF EXISTS(SELECT 1 FROM unnest(ids) id WHERE id IS NULL) THEN RAISE EXCEPTION 'Identifiant absent.' USING ERRCODE='22023'; END IF;
 RETURN (WITH memberships AS (
  SELECT ce.course_id,ce.student_id FROM public.course_enrollments ce
  WHERE NOT schoolnet_private.sg_free_course(ce.course_id)
   AND ((role_name='parent' AND ce.student_id=ANY(p_students)) OR (role_name='teacher' AND ce.course_id=ANY(p_courses)))
  UNION
  SELECT co.id,e.student_id FROM public.courses co JOIN public.classes c ON c.id=co.class_id AND c.learning_context='free_group'
   JOIN public.student_enrollments e ON e.class_id=c.id AND e.school_year_id=c.school_year_id AND e.status::text='active'
   JOIN public.class_students cs ON cs.class_id=c.id AND cs.student_id=e.student_id
  WHERE public.can_access_course(co.id)
   AND ((role_name='parent' AND e.student_id=ANY(p_students)) OR (role_name='teacher' AND co.id=ANY(p_courses)))
 ) SELECT coalesce(jsonb_agg(jsonb_build_object('course_id',course_id,'student_id',student_id) ORDER BY student_id,course_id),'[]') FROM memberships);
END $$;
CREATE FUNCTION public.schoolnet_course_memberships(p_students uuid[] DEFAULT NULL,p_courses uuid[] DEFAULT NULL) RETURNS jsonb
LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $$ SELECT schoolnet_private.sg7_course_memberships(p_students,p_courses); $$;
REVOKE ALL ON FUNCTION schoolnet_private.sg7_course_memberships(uuid[],uuid[]),public.schoolnet_course_memberships(uuid[],uuid[]) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION schoolnet_private.sg7_course_memberships(uuid[],uuid[]),public.schoolnet_course_memberships(uuid[],uuid[]) TO authenticated;

-- Legacy grading RPCs run as definer; retain the free-class assignment check
-- even when an assessment's former author invokes them after revocation.
CREATE FUNCTION schoolnet_private.sg7_guard_free_correction() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE a uuid; co uuid; oldrow jsonb; newrow jsonb;
BEGIN
 IF public.get_my_role()::text='teacher' THEN
  IF TG_OP<>'INSERT' THEN oldrow:=to_jsonb(OLD); END IF;
  IF TG_OP<>'DELETE' THEN newrow:=to_jsonb(NEW); END IF;
  FOR a IN SELECT DISTINCT id FROM (VALUES
   (coalesce(oldrow->>'assessment_id',oldrow->>'homework_id')::uuid),
   (coalesce(newrow->>'assessment_id',newrow->>'homework_id')::uuid)) q(id) WHERE id IS NOT NULL LOOP
   SELECT course_id INTO co FROM public.assessments WHERE id=a;
   IF schoolnet_private.sg_free_course(co) AND NOT coalesce(public.can_manage_course(co),false) THEN
    RAISE EXCEPTION 'Affectation pédagogique révoquée pour ce cours libre.' USING ERRCODE='42501'; END IF;
  END LOOP;
 END IF;
 IF TG_OP='DELETE' THEN RETURN OLD; ELSE RETURN NEW; END IF;
END $$;
CREATE TRIGGER sg7_guard_free_correction BEFORE INSERT OR UPDATE OR DELETE ON public.assessment_submissions
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.sg7_guard_free_correction();
CREATE TRIGGER sg7_guard_free_correction BEFORE INSERT OR UPDATE OR DELETE ON public.homework_submissions
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.sg7_guard_free_correction();
REVOKE ALL ON FUNCTION schoolnet_private.sg7_guard_free_correction() FROM PUBLIC,anon,authenticated;
COMMIT;
