-- SG-4/SG-5: reuse class_teachers, course_teachers, course_subjects and all
-- existing teaching engines. No enrollment, roster or R2.5 data writes.
BEGIN;
CREATE TABLE schoolnet_private.sg_pedagogy_events (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), class_id uuid NOT NULL,
 course_id uuid NOT NULL, teacher_id uuid NOT NULL, subject_id uuid NOT NULL,
 action text NOT NULL CHECK(action IN ('assigned','enabled','disabled')),
 actor_id uuid NOT NULL, created_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE schoolnet_private.sg_pedagogy_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON schoolnet_private.sg_pedagogy_events FROM PUBLIC,anon,authenticated;

CREATE FUNCTION schoolnet_private.sg_free_course(p_course uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT EXISTS(SELECT 1 FROM public.courses co JOIN public.classes c ON c.id=co.class_id
 WHERE co.id=p_course AND c.learning_context='free_group');
$$;
CREATE FUNCTION schoolnet_private.sg_course_access(p_course uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT auth.uid() IS NOT NULL AND (public.is_admin() OR EXISTS(
 SELECT 1 FROM public.courses co JOIN public.classes c ON c.id=co.class_id
 JOIN public.school_years y ON y.id=c.school_year_id AND y.is_current
 JOIN public.course_subjects csu ON csu.course_id=co.id
 JOIN public.academic_subjects sub ON sub.id=csu.subject_id AND sub.school_id IS NULL AND sub.is_active
 WHERE co.id=p_course AND c.learning_context='free_group' AND co.status='active' AND (
  (public.is_teacher() AND EXISTS(SELECT 1 FROM public.course_teachers ct WHERE ct.course_id=co.id AND ct.teacher_id=auth.uid())
   AND EXISTS(SELECT 1 FROM public.class_teachers ct WHERE ct.class_id=c.id AND ct.teacher_id=auth.uid()))
  OR EXISTS(SELECT 1 FROM public.student_enrollments e JOIN public.class_students cs ON cs.class_id=e.class_id AND cs.student_id=e.student_id
    WHERE e.class_id=c.id AND e.school_year_id=y.id AND e.status::text='active'
    AND (e.student_id=auth.uid() OR public.is_linked_parent_of(e.student_id)))
 )));
$$;

-- Existing policies and resource/submission engines call these functions.
CREATE OR REPLACE FUNCTION public.is_teacher_of_course(course_uuid uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT CASE WHEN schoolnet_private.sg_free_course(course_uuid) THEN
  public.is_teacher() AND schoolnet_private.sg_course_access(course_uuid) AND EXISTS(SELECT 1 FROM public.course_teachers ct WHERE ct.course_id=course_uuid AND ct.teacher_id=auth.uid())
 ELSE EXISTS(SELECT 1 FROM public.course_teachers ct WHERE ct.course_id=course_uuid AND ct.teacher_id=auth.uid())
   OR EXISTS(SELECT 1 FROM public.courses c WHERE c.id=course_uuid AND c.created_by=auth.uid()) END;
$$;
CREATE OR REPLACE FUNCTION public.can_access_course(course_uuid uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT CASE WHEN schoolnet_private.sg_free_course(course_uuid) THEN schoolnet_private.sg_course_access(course_uuid)
 ELSE public.is_admin() OR public.is_teacher_of_course(course_uuid)
 OR EXISTS(SELECT 1 FROM public.course_enrollments ce WHERE ce.course_id=course_uuid AND ce.student_id=auth.uid())
 OR EXISTS(SELECT 1 FROM public.parent_links pl JOIN public.course_enrollments ce ON ce.student_id=pl.student_id
 WHERE pl.parent_id=auth.uid() AND ce.course_id=course_uuid) END;
$$;
CREATE POLICY sg_free_teacher_class ON public.classes FOR SELECT TO authenticated USING (
 learning_context='free_group' AND EXISTS(SELECT 1 FROM public.class_teachers ct WHERE ct.class_id=classes.id AND ct.teacher_id=(SELECT auth.uid()))
);
CREATE POLICY sg_free_course_read_fence ON public.courses AS RESTRICTIVE FOR SELECT TO authenticated
 USING(NOT schoolnet_private.sg_free_course(id) OR public.can_access_course(id));
CREATE POLICY sg_free_assessment_drafts ON public.assessments AS RESTRICTIVE FOR SELECT TO authenticated
 USING(NOT schoolnet_private.sg_free_course(course_id) OR status::text<>'draft' OR public.can_manage_course(course_id));
CREATE POLICY sg_free_live_read ON public.live_sessions AS RESTRICTIVE FOR SELECT TO authenticated
 USING(NOT schoolnet_private.sg_free_course(course_id) OR public.can_access_course(course_id));
CREATE POLICY sg_free_timetable_read ON public.timetable_slots AS RESTRICTIVE FOR SELECT TO authenticated
 USING(NOT schoolnet_private.sg_free_course(course_id) OR public.can_access_course(course_id));
CREATE POLICY sg_free_subject_read ON public.course_subjects AS RESTRICTIVE FOR SELECT TO authenticated
 USING(NOT schoolnet_private.sg_free_course(course_id) OR public.can_access_course(course_id));
CREATE FUNCTION schoolnet_private.sg_submission_access(p_assessment uuid,p_write boolean) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT EXISTS(SELECT 1 FROM public.assessments a WHERE a.id=p_assessment AND (
 NOT schoolnet_private.sg_free_course(a.course_id) OR (public.can_access_course(a.course_id)
 AND (NOT p_write OR public.can_manage_course(a.course_id) OR a.status::text='published'))));
$$;
CREATE POLICY sg_free_submission_fence ON public.assessment_submissions AS RESTRICTIVE FOR ALL TO authenticated
 USING(schoolnet_private.sg_submission_access(assessment_id,false))
 WITH CHECK(schoolnet_private.sg_submission_access(assessment_id,true));
CREATE POLICY sg_free_homework_fence ON public.homework_submissions AS RESTRICTIVE FOR ALL TO authenticated
 USING(schoolnet_private.sg_submission_access(homework_id,false))
 WITH CHECK(schoolnet_private.sg_submission_access(homework_id,true));

CREATE FUNCTION schoolnet_private.sg_pedagogy_guard() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE co uuid; cl uuid; old_cl uuid; ctx text;
BEGIN
 IF TG_TABLE_NAME='courses' THEN
  IF TG_OP<>'DELETE' THEN cl:=NEW.class_id; END IF;
  IF TG_OP<>'INSERT' THEN old_cl:=OLD.class_id; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.classes c WHERE c.id IN(cl,old_cl) AND c.learning_context='free_group') THEN
   IF TG_OP='DELETE' THEN RETURN OLD; ELSE RETURN NEW; END IF;
  END IF;
  IF TG_OP='UPDATE' AND (OLD.class_id,OLD.level_id,OLD.created_by) IS DISTINCT FROM (NEW.class_id,NEW.level_id,NEW.created_by) THEN
   RAISE EXCEPTION 'Classe, niveau et enseignant du cours libre immuables.' USING ERRCODE='42501';
  END IF;
  IF NOT coalesce(public.is_admin(),false) THEN
   IF TG_OP<>'UPDATE' THEN RAISE EXCEPTION 'Affectation réservée au Super Administrateur.' USING ERRCODE='42501'; END IF;
   IF NOT public.is_teacher_of_course(OLD.id) OR OLD.status IS DISTINCT FROM NEW.status OR OLD.join_code IS DISTINCT FROM NEW.join_code THEN
    RAISE EXCEPTION 'Affectation réservée au Super Administrateur.' USING ERRCODE='42501'; END IF;
  END IF;
 ELSIF TG_TABLE_NAME='class_teachers' THEN
  IF TG_OP<>'DELETE' THEN cl:=NEW.class_id; END IF;
  IF TG_OP<>'INSERT' THEN old_cl:=OLD.class_id; END IF;
  IF EXISTS(SELECT 1 FROM public.classes c WHERE c.id IN(cl,old_cl) AND c.learning_context='free_group') AND NOT coalesce(public.is_admin(),false) THEN
   RAISE EXCEPTION 'Affectation réservée au Super Administrateur.' USING ERRCODE='42501'; END IF;
 ELSE
  IF TG_OP='DELETE' THEN co:=OLD.course_id; ELSE co:=NEW.course_id; END IF;
  IF schoolnet_private.sg_free_course(co) OR (TG_OP='UPDATE' AND schoolnet_private.sg_free_course(OLD.course_id)) THEN
   IF TG_TABLE_NAME IN('course_teachers','course_subjects') THEN
    IF NOT coalesce(public.is_admin(),false) THEN RAISE EXCEPTION 'Affectation réservée au Super Administrateur.' USING ERRCODE='42501'; END IF;
    IF TG_TABLE_NAME='course_subjects' AND TG_OP<>'DELETE' THEN
     IF NOT EXISTS(SELECT 1 FROM public.academic_subjects s WHERE s.id=NEW.subject_id AND s.school_id IS NULL AND s.is_active) THEN
      RAISE EXCEPTION 'Matière centrale active requise.' USING ERRCODE='42501'; END IF;
    END IF;
   ELSIF NOT coalesce(public.can_manage_course(co),false) THEN
    RAISE EXCEPTION 'Enseignant non affecté au cours libre.' USING ERRCODE='42501';
   END IF;
  END IF;
 END IF;
 IF TG_OP='DELETE' THEN RETURN OLD; ELSE RETURN NEW; END IF;
END $$;
CREATE TRIGGER sg_pedagogy_guard BEFORE INSERT OR UPDATE OR DELETE ON public.courses FOR EACH ROW EXECUTE FUNCTION schoolnet_private.sg_pedagogy_guard();
CREATE TRIGGER sg_pedagogy_guard BEFORE INSERT OR UPDATE OR DELETE ON public.class_teachers FOR EACH ROW EXECUTE FUNCTION schoolnet_private.sg_pedagogy_guard();
CREATE TRIGGER sg_pedagogy_guard BEFORE INSERT OR UPDATE OR DELETE ON public.course_teachers FOR EACH ROW EXECUTE FUNCTION schoolnet_private.sg_pedagogy_guard();
CREATE TRIGGER sg_pedagogy_guard BEFORE INSERT OR UPDATE OR DELETE ON public.course_subjects FOR EACH ROW EXECUTE FUNCTION schoolnet_private.sg_pedagogy_guard();
CREATE TRIGGER sg_pedagogy_guard BEFORE INSERT OR UPDATE OR DELETE ON public.assessments FOR EACH ROW EXECUTE FUNCTION schoolnet_private.sg_pedagogy_guard();
CREATE TRIGGER sg_pedagogy_guard BEFORE INSERT OR UPDATE ON public.live_sessions FOR EACH ROW EXECUTE FUNCTION schoolnet_private.sg_pedagogy_guard();

CREATE FUNCTION schoolnet_private.sg_pedagogy_catalog() RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF auth.uid() IS NULL OR NOT coalesce(public.is_admin(),false) THEN RAISE EXCEPTION 'Accès réservé au Super Administrateur.' USING ERRCODE='42501'; END IF;
 RETURN jsonb_build_object(
 'teachers',coalesce((SELECT jsonb_agg(jsonb_build_object('id',id,'name',coalesce(full_name,'Enseignant')) ORDER BY full_name,id) FROM public.profiles WHERE role::text='teacher'),'[]'),
 'subjects',coalesce((SELECT jsonb_agg(jsonb_build_object('id',id,'name',name) ORDER BY sort_order,name) FROM public.academic_subjects WHERE school_id IS NULL AND is_active),'[]'),
 'courses',coalesce((SELECT jsonb_agg(jsonb_build_object('id',co.id,'title',co.title,'class_id',co.class_id,'teacher_id',co.created_by,'teacher_name',p.full_name,'subject_id',su.subject_id,'subject_name',s.name,'status',co.status) ORDER BY co.title,co.id)
 FROM public.courses co JOIN public.classes c ON c.id=co.class_id AND c.learning_context='free_group'
 JOIN public.profiles p ON p.id=co.created_by LEFT JOIN public.course_subjects su ON su.course_id=co.id LEFT JOIN public.academic_subjects s ON s.id=su.subject_id),'[]'));
END $$;

CREATE FUNCTION schoolnet_private.sg_assign_course(p_class uuid,p_teacher uuid,p_subject uuid,p_title text) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE c public.classes%ROWTYPE; co uuid;
BEGIN
 IF auth.uid() IS NULL OR NOT coalesce(public.is_admin(),false) THEN RAISE EXCEPTION 'Accès réservé au Super Administrateur.' USING ERRCODE='42501'; END IF;
 SELECT * INTO c FROM public.classes WHERE id=p_class AND learning_context='free_group' FOR UPDATE;
 IF NOT FOUND OR NOT EXISTS(SELECT 1 FROM public.school_years WHERE id=c.school_year_id AND is_current) THEN RAISE EXCEPTION 'Classe libre de l’année courante requise.' USING ERRCODE='22023'; END IF;
 PERFORM 1 FROM public.profiles WHERE id=p_teacher AND role::text='teacher' FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Enseignant valide requis.' USING ERRCODE='22023'; END IF;
 PERFORM 1 FROM public.academic_subjects WHERE id=p_subject AND school_id IS NULL AND is_active FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Matière centrale active requise.' USING ERRCODE='22023'; END IF;
 IF p_title IS NULL OR char_length(btrim(p_title)) NOT BETWEEN 2 AND 160 THEN RAISE EXCEPTION 'Titre : 2 à 160 caractères.' USING ERRCODE='22023'; END IF;
 IF EXISTS(SELECT 1 FROM public.courses co JOIN public.course_subjects s ON s.course_id=co.id
  WHERE co.class_id=p_class AND co.created_by=p_teacher AND s.subject_id=p_subject) THEN
  RAISE EXCEPTION 'Cette affectation existe déjà ; réactivez-la si nécessaire.' USING ERRCODE='23505'; END IF;
 INSERT INTO public.courses(title,class_id,level_id,created_by,status) VALUES(btrim(p_title),c.id,c.level_id,p_teacher,'active') RETURNING id INTO co;
 INSERT INTO public.class_teachers(class_id,teacher_id,assignment_role) VALUES(c.id,p_teacher,'assistant') ON CONFLICT DO NOTHING;
 INSERT INTO public.course_teachers(course_id,teacher_id) VALUES(co,p_teacher);
 INSERT INTO public.course_subjects(course_id,subject_id,created_by,updated_by) VALUES(co,p_subject,auth.uid(),auth.uid());
 INSERT INTO schoolnet_private.sg_pedagogy_events(class_id,course_id,teacher_id,subject_id,action,actor_id) VALUES(c.id,co,p_teacher,p_subject,'assigned',auth.uid());
 RETURN co;
END $$;

CREATE FUNCTION schoolnet_private.sg_set_course_active(p_course uuid,p_active boolean) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE co public.courses%ROWTYPE; sub uuid; cl public.classes%ROWTYPE;
BEGIN
 IF auth.uid() IS NULL OR NOT coalesce(public.is_admin(),false) THEN RAISE EXCEPTION 'Accès réservé au Super Administrateur.' USING ERRCODE='42501'; END IF;
 -- Lock class first, matching assignment creation to serialize duplicate changes.
 SELECT c.* INTO cl FROM public.classes c JOIN public.courses a ON a.class_id=c.id WHERE a.id=p_course AND c.learning_context='free_group' FOR UPDATE OF c;
 IF NOT FOUND OR p_active IS NULL THEN RAISE EXCEPTION 'Cours libre et statut requis.' USING ERRCODE='22023'; END IF;
 SELECT * INTO STRICT co FROM public.courses WHERE id=p_course FOR UPDATE;
 SELECT s.subject_id INTO sub FROM public.course_subjects s WHERE s.course_id=co.id;
 IF sub IS NULL THEN RAISE EXCEPTION 'Matière du cours absente.'; END IF;
 IF p_active AND (NOT EXISTS(SELECT 1 FROM public.school_years WHERE id=cl.school_year_id AND is_current)
 OR NOT EXISTS(SELECT 1 FROM public.academic_subjects WHERE id=sub AND school_id IS NULL AND is_active)
 OR NOT EXISTS(SELECT 1 FROM public.profiles WHERE id=co.created_by AND role::text='teacher')) THEN RAISE EXCEPTION 'Année, matière ou enseignant inactif.' USING ERRCODE='22023'; END IF;
 IF (co.status::text='active')=p_active THEN RETURN co.id; END IF;
 UPDATE public.courses SET status=CASE WHEN p_active THEN 'active'::public.course_status ELSE 'archived'::public.course_status END WHERE id=co.id;
 IF p_active THEN
  INSERT INTO public.class_teachers(class_id,teacher_id,assignment_role) VALUES(co.class_id,co.created_by,'assistant') ON CONFLICT DO NOTHING;
  INSERT INTO public.course_teachers(course_id,teacher_id) VALUES(co.id,co.created_by) ON CONFLICT DO NOTHING;
 ELSE
  DELETE FROM public.course_teachers WHERE course_id=co.id;
  IF NOT EXISTS(SELECT 1 FROM public.courses a JOIN public.course_teachers t ON t.course_id=a.id WHERE a.class_id=co.class_id AND a.status='active' AND t.teacher_id=co.created_by) THEN
   DELETE FROM public.class_teachers WHERE class_id=co.class_id AND teacher_id=co.created_by;
  END IF;
 END IF;
 INSERT INTO schoolnet_private.sg_pedagogy_events(class_id,course_id,teacher_id,subject_id,action,actor_id) VALUES(co.class_id,co.id,co.created_by,sub,CASE WHEN p_active THEN 'enabled' ELSE 'disabled' END,auth.uid());
 RETURN co.id;
END $$;

-- Virtual course membership; never adds or updates course_enrollments.
CREATE FUNCTION schoolnet_private.sg_teacher_course_roster(p_course uuid) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF auth.uid() IS NULL OR NOT coalesce(public.can_manage_course(p_course),false) THEN
  RAISE EXCEPTION 'Accès au cours non autorisé.' USING ERRCODE='42501'; END IF;
 RETURN (SELECT coalesce(jsonb_agg(jsonb_build_object('student_id',p.id,'profiles',jsonb_build_object('id',p.id,'full_name',p.full_name)) ORDER BY p.full_name,p.id),'[]')
 FROM public.profiles p WHERE p.role::text='student' AND (
  (schoolnet_private.sg_free_course(p_course) AND EXISTS(SELECT 1 FROM public.courses co JOIN public.student_enrollments e ON e.class_id=co.class_id
    JOIN public.class_students cs ON cs.class_id=e.class_id AND cs.student_id=e.student_id
    WHERE co.id=p_course AND e.student_id=p.id AND e.status::text='active'))
  OR (NOT schoolnet_private.sg_free_course(p_course) AND EXISTS(SELECT 1 FROM public.course_enrollments ce WHERE ce.course_id=p_course AND ce.student_id=p.id))));
END $$;
CREATE FUNCTION public.schoolnet_teacher_course_roster(p_course uuid) RETURNS jsonb
LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $$ SELECT schoolnet_private.sg_teacher_course_roster(p_course); $$;
REVOKE ALL ON FUNCTION schoolnet_private.sg_teacher_course_roster(uuid),public.schoolnet_teacher_course_roster(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION schoolnet_private.sg_teacher_course_roster(uuid),public.schoolnet_teacher_course_roster(uuid) TO authenticated;

CREATE FUNCTION schoolnet_private.sg_student_course_catalog() RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT coalesce(jsonb_agg(jsonb_build_object('course_id',co.id,'courses',jsonb_build_object(
 'id',co.id,'title',co.title,'description',co.description,'status',co.status,'created_at',co.created_at,'updated_at',co.updated_at)) ORDER BY co.updated_at DESC,co.id),'[]')
 FROM public.courses co WHERE public.get_my_role()::text='student' AND (
  (schoolnet_private.sg_free_course(co.id) AND schoolnet_private.sg_course_access(co.id))
  OR (NOT schoolnet_private.sg_free_course(co.id) AND EXISTS(SELECT 1 FROM public.course_enrollments ce WHERE ce.course_id=co.id AND ce.student_id=auth.uid()))
 );
$$;
CREATE FUNCTION public.admin_sg_pedagogy_catalog() RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $$ SELECT schoolnet_private.sg_pedagogy_catalog(); $$;
CREATE FUNCTION public.admin_sg_assign_course(p_class uuid,p_teacher uuid,p_subject uuid,p_title text) RETURNS uuid LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $$ SELECT schoolnet_private.sg_assign_course(p_class,p_teacher,p_subject,p_title); $$;
CREATE FUNCTION public.admin_sg_set_course_active(p_course uuid,p_active boolean) RETURNS uuid LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $$ SELECT schoolnet_private.sg_set_course_active(p_course,p_active); $$;
CREATE FUNCTION public.schoolnet_student_course_catalog() RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $$ SELECT schoolnet_private.sg_student_course_catalog(); $$;

REVOKE ALL ON FUNCTION schoolnet_private.sg_pedagogy_guard() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION schoolnet_private.sg_submission_access(uuid,boolean) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION schoolnet_private.sg_submission_access(uuid,boolean) TO authenticated;
REVOKE ALL ON FUNCTION schoolnet_private.sg_free_course(uuid),schoolnet_private.sg_course_access(uuid),
 schoolnet_private.sg_pedagogy_catalog(),schoolnet_private.sg_assign_course(uuid,uuid,uuid,text),schoolnet_private.sg_set_course_active(uuid,boolean),schoolnet_private.sg_student_course_catalog(),
 public.admin_sg_pedagogy_catalog(),public.admin_sg_assign_course(uuid,uuid,uuid,text),public.admin_sg_set_course_active(uuid,boolean),public.schoolnet_student_course_catalog() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION schoolnet_private.sg_free_course(uuid),schoolnet_private.sg_course_access(uuid),
 schoolnet_private.sg_pedagogy_catalog(),schoolnet_private.sg_assign_course(uuid,uuid,uuid,text),schoolnet_private.sg_set_course_active(uuid,boolean),schoolnet_private.sg_student_course_catalog(),
 public.admin_sg_pedagogy_catalog(),public.admin_sg_assign_course(uuid,uuid,uuid,text),public.admin_sg_set_course_active(uuid,boolean),public.schoolnet_student_course_catalog() TO authenticated;
COMMIT;
