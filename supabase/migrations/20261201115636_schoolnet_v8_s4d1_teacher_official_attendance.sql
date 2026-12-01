-- SCHOOLNET V8: official teacher roll call, same V1 tables, separate authorization boundary.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='60s';
-- RLS cannot protect TRUNCATE. Remove unused legacy client DDL privileges.
REVOKE TRUNCATE,REFERENCES,TRIGGER ON public.attendance_sessions,public.attendance_records,public.attendance_justifications FROM PUBLIC,anon,authenticated;

CREATE FUNCTION schoolnet_private.s4d1_is_school_class(p_class uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $f$
 SELECT EXISTS(SELECT 1 FROM public.classes c WHERE c.id=p_class AND c.learning_context='school');
$f$;

CREATE FUNCTION schoolnet_private.s4d1_teacher_class(p_class uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $f$
 SELECT auth.uid() IS NOT NULL AND EXISTS(
  SELECT 1 FROM public.classes c
  JOIN public.schoolnet_schools s ON s.id=c.school_id AND s.status='active'
  JOIN public.schoolnet_school_teacher_subject_assignments a
   ON a.class_id=c.id AND a.school_id=c.school_id AND a.school_year_id=c.school_year_id
  JOIN public.schoolnet_school_memberships m ON m.school_id=c.school_id AND m.user_id=a.teacher_id
  JOIN public.profiles p ON p.id=a.teacher_id AND p.role::text='teacher'
  WHERE c.id=p_class AND c.learning_context='school'
   AND a.teacher_id=auth.uid() AND a.status='active' AND a.revoked_at IS NULL
   AND m.member_role='teacher' AND m.status='active' AND m.revoked_at IS NULL);
$f$;

CREATE FUNCTION schoolnet_private.s4d1_teacher_course(p_class uuid,p_course uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4d1_teacher_class(p_class) AND EXISTS(
  SELECT 1 FROM schoolnet_private.school_course_links l
  JOIN public.classes c ON c.id=l.class_id AND c.school_id=l.school_id AND c.school_year_id=l.school_year_id
  JOIN public.schoolnet_school_teacher_subject_assignments a
   ON a.id=l.teacher_assignment_id AND a.class_id=l.class_id AND a.school_id=l.school_id
   AND a.school_year_id=l.school_year_id AND a.subject_id=l.subject_id AND a.teacher_id=l.teacher_id
  JOIN public.courses co ON co.id=l.course_id AND co.status::text='active'
  WHERE l.class_id=p_class AND l.course_id=p_course AND l.teacher_id=auth.uid()
   AND l.status='active' AND l.revoked_at IS NULL AND a.status='active' AND a.revoked_at IS NULL);
$f$;

CREATE FUNCTION schoolnet_private.s4d1_student_in_class(p_class uuid,p_student uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $f$
 SELECT EXISTS(
  SELECT 1 FROM public.classes c
  JOIN public.schoolnet_school_student_class_assignments a ON a.class_id=c.id AND a.school_id=c.school_id AND a.school_year_id=c.school_year_id
  JOIN public.schoolnet_school_memberships m ON m.school_id=c.school_id AND m.user_id=a.student_id
  JOIN public.profiles p ON p.id=a.student_id AND p.role::text='student'
  WHERE c.id=p_class AND c.learning_context='school' AND a.student_id=p_student
   AND a.status='active' AND a.revoked_at IS NULL AND m.member_role='student' AND m.status='active' AND m.revoked_at IS NULL);
$f$;

CREATE FUNCTION schoolnet_private.s4d1_school_session(p_session uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $f$
 SELECT EXISTS(SELECT 1 FROM public.attendance_sessions s WHERE s.id=p_session AND schoolnet_private.s4d1_is_school_class(s.class_id));
$f$;
CREATE FUNCTION schoolnet_private.s4d1_school_record(p_record uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $f$
 SELECT EXISTS(SELECT 1 FROM public.attendance_records r WHERE r.id=p_record AND schoolnet_private.s4d1_school_session(r.session_id));
$f$;
CREATE FUNCTION schoolnet_private.s4d1_session_owner(p_session uuid,p_edit boolean)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $f$
 SELECT EXISTS(SELECT 1 FROM public.attendance_sessions s WHERE s.id=p_session AND s.teacher_id=auth.uid()
  AND schoolnet_private.s4d1_teacher_class(s.class_id)
  AND (NOT p_edit OR (s.status::text IN ('draft','open') AND schoolnet_private.s4d1_teacher_course(s.class_id,s.course_id))));
$f$;
CREATE FUNCTION schoolnet_private.s4d1_family_student(p_student uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $f$
 SELECT auth.uid() IS NOT NULL AND EXISTS(SELECT 1 FROM public.profiles p WHERE p.id=auth.uid()
  AND ((p.role::text='student' AND p.id=p_student)
    OR (p.role::text='parent' AND EXISTS(SELECT 1 FROM public.parent_links l WHERE l.parent_id=p.id AND l.student_id=p_student))));
$f$;
CREATE FUNCTION schoolnet_private.s4d1_session_read(p_session uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $f$
 SELECT EXISTS(SELECT 1 FROM public.attendance_sessions s JOIN public.classes c ON c.id=s.class_id
 WHERE s.id=p_session AND c.learning_context='school' AND (
   schoolnet_private.s4d1_session_owner(s.id,false)
   OR schoolnet_private.c3c_catalog_admin(c.school_id)
   OR (s.status::text='closed' AND EXISTS(SELECT 1 FROM public.attendance_records r WHERE r.session_id=s.id AND schoolnet_private.s4d1_family_student(r.student_id)))));
$f$;
CREATE FUNCTION schoolnet_private.s4d1_record_read(p_session uuid,p_student uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $f$
 SELECT EXISTS(SELECT 1 FROM public.attendance_sessions s JOIN public.classes c ON c.id=s.class_id
 WHERE s.id=p_session AND c.learning_context='school' AND (
   schoolnet_private.s4d1_session_owner(s.id,false) OR schoolnet_private.c3c_catalog_admin(c.school_id)
   OR (s.status::text='closed' AND schoolnet_private.s4d1_family_student(p_student))));
$f$;
CREATE FUNCTION schoolnet_private.s4d1_justification_read(p_record uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $f$
 SELECT EXISTS(SELECT 1 FROM public.attendance_records r WHERE r.id=p_record AND schoolnet_private.s4d1_record_read(r.session_id,r.student_id));
$f$;
CREATE FUNCTION schoolnet_private.s4d1_justification_parent(p_record uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $f$
 SELECT EXISTS(SELECT 1 FROM public.attendance_records r JOIN public.attendance_sessions s ON s.id=r.session_id
 JOIN public.parent_links l ON l.student_id=r.student_id JOIN public.profiles p ON p.id=l.parent_id AND p.role::text='parent'
 WHERE r.id=p_record AND l.parent_id=auth.uid() AND s.status::text='closed' AND r.status::text IN ('absent','late'));
$f$;
CREATE FUNCTION schoolnet_private.s4d1_justification_teacher(p_record uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $f$
 SELECT EXISTS(SELECT 1 FROM public.attendance_records r JOIN public.attendance_sessions s ON s.id=r.session_id
 WHERE r.id=p_record AND s.status::text='closed' AND schoolnet_private.s4d1_session_owner(s.id,false));
$f$;

DO $grants$ DECLARE sig text;
BEGIN
 FOREACH sig IN ARRAY ARRAY['s4d1_is_school_class(uuid)','s4d1_teacher_class(uuid)','s4d1_teacher_course(uuid,uuid)','s4d1_student_in_class(uuid,uuid)','s4d1_school_session(uuid)','s4d1_school_record(uuid)','s4d1_session_owner(uuid,boolean)','s4d1_family_student(uuid)','s4d1_session_read(uuid)','s4d1_record_read(uuid,uuid)','s4d1_justification_read(uuid)','s4d1_justification_parent(uuid)','s4d1_justification_teacher(uuid)'] LOOP
  EXECUTE 'REVOKE ALL ON FUNCTION schoolnet_private.'||sig||' FROM PUBLIC,anon,authenticated';
  EXECUTE 'GRANT EXECUTE ON FUNCTION schoolnet_private.'||sig||' TO authenticated';
 END LOOP;
 -- student membership predicate is used only inside privileged functions and triggers.
 REVOKE EXECUTE ON FUNCTION schoolnet_private.s4d1_student_in_class(uuid,uuid) FROM authenticated;
 REVOKE EXECUTE ON FUNCTION schoolnet_private.s4d1_family_student(uuid) FROM authenticated;
END $grants$;

CREATE FUNCTION schoolnet_private.s4d1_teacher_attendance_catalog(p_class uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $f$
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS(SELECT 1 FROM public.profiles p WHERE p.id=auth.uid() AND p.role::text='teacher') THEN
  RAISE EXCEPTION 'S4D1_TEACHER_REQUIRED' USING ERRCODE='42501';
 END IF;
 IF p_class IS NULL THEN
  RETURN jsonb_build_object('classes',COALESCE((SELECT jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'schoolYear',y.name,'levelId',c.level_id,'assignmentRole','main','learningContext','school','schoolName',s.name) ORDER BY s.name,y.name,c.name)
   FROM public.classes c JOIN public.schoolnet_schools s ON s.id=c.school_id JOIN public.school_years y ON y.id=c.school_year_id
   WHERE schoolnet_private.s4d1_teacher_class(c.id)),'[]'::jsonb),'students','[]'::jsonb,'courses','[]'::jsonb);
 END IF;
 IF NOT schoolnet_private.s4d1_teacher_class(p_class) THEN RAISE EXCEPTION 'S4D1_CLASS_ACCESS_DENIED' USING ERRCODE='42501'; END IF;
 RETURN jsonb_build_object('classes','[]'::jsonb,
  'students',COALESCE((SELECT jsonb_agg(jsonb_build_object('id',p.id,'fullName',COALESCE(NULLIF(btrim(p.full_name),''),'Apprenant sans nom'),'avatarUrl',p.avatar_url) ORDER BY p.full_name,p.id)
   FROM (SELECT DISTINCT pr.id,pr.full_name,pr.avatar_url FROM public.schoolnet_school_student_class_assignments a
     JOIN public.profiles pr ON pr.id=a.student_id
     WHERE a.class_id=p_class AND schoolnet_private.s4d1_student_in_class(p_class,pr.id)) p),'[]'::jsonb),
  'courses',COALESCE((SELECT jsonb_agg(jsonb_build_object('id',co.id,'title',co.title,'classId',p_class,'status',co.status) ORDER BY co.title,co.id)
   FROM (SELECT DISTINCT cr.id,cr.title,cr.status FROM schoolnet_private.school_course_links l JOIN public.courses cr ON cr.id=l.course_id
    WHERE l.class_id=p_class AND schoolnet_private.s4d1_teacher_course(p_class,cr.id)) co),'[]'::jsonb));
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4d1_teacher_attendance_catalog(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4d1_teacher_attendance_catalog(uuid) TO authenticated;
CREATE FUNCTION public.schoolnet_teacher_attendance_catalog(p_class_id uuid DEFAULT NULL)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4d1_teacher_attendance_catalog(p_class_id);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_teacher_attendance_catalog(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.schoolnet_teacher_attendance_catalog(uuid) TO authenticated;

-- Restrictive policies ensure legacy OR policies cannot grant access to V2 data.
CREATE POLICY s4d1_school_session_read_boundary ON public.attendance_sessions AS RESTRICTIVE FOR SELECT TO authenticated
 USING (NOT schoolnet_private.s4d1_is_school_class(class_id)
  OR (teacher_id=auth.uid() AND schoolnet_private.s4d1_teacher_class(class_id))
  OR schoolnet_private.s4d1_session_read(id));
CREATE POLICY s4d1_school_session_read ON public.attendance_sessions FOR SELECT TO authenticated
 USING (schoolnet_private.s4d1_is_school_class(class_id) AND (
  (teacher_id=auth.uid() AND schoolnet_private.s4d1_teacher_class(class_id))
  OR schoolnet_private.s4d1_session_read(id)));
CREATE POLICY s4d1_school_session_insert_boundary ON public.attendance_sessions AS RESTRICTIVE FOR INSERT TO authenticated
 WITH CHECK (NOT schoolnet_private.s4d1_is_school_class(class_id) OR (teacher_id=auth.uid() AND schoolnet_private.s4d1_teacher_course(class_id,course_id)));
CREATE POLICY s4d1_school_session_insert ON public.attendance_sessions FOR INSERT TO authenticated
 WITH CHECK (schoolnet_private.s4d1_is_school_class(class_id) AND teacher_id=auth.uid() AND schoolnet_private.s4d1_teacher_course(class_id,course_id));
CREATE POLICY s4d1_school_session_update_boundary ON public.attendance_sessions AS RESTRICTIVE FOR UPDATE TO authenticated
 USING (NOT schoolnet_private.s4d1_is_school_class(class_id) OR schoolnet_private.s4d1_session_owner(id,true))
 WITH CHECK (NOT schoolnet_private.s4d1_is_school_class(class_id) OR (teacher_id=auth.uid() AND schoolnet_private.s4d1_teacher_course(class_id,course_id)));
CREATE POLICY s4d1_school_session_update ON public.attendance_sessions FOR UPDATE TO authenticated
 USING (schoolnet_private.s4d1_is_school_class(class_id) AND schoolnet_private.s4d1_session_owner(id,true))
 WITH CHECK (schoolnet_private.s4d1_is_school_class(class_id) AND teacher_id=auth.uid() AND schoolnet_private.s4d1_teacher_course(class_id,course_id));
CREATE POLICY s4d1_school_session_delete_boundary ON public.attendance_sessions AS RESTRICTIVE FOR DELETE TO authenticated
 USING (NOT schoolnet_private.s4d1_is_school_class(class_id));

CREATE POLICY s4d1_school_record_read_boundary ON public.attendance_records AS RESTRICTIVE FOR SELECT TO authenticated
 USING (NOT schoolnet_private.s4d1_school_session(session_id) OR schoolnet_private.s4d1_record_read(session_id,student_id));
CREATE POLICY s4d1_school_record_read ON public.attendance_records FOR SELECT TO authenticated
 USING (schoolnet_private.s4d1_school_session(session_id) AND schoolnet_private.s4d1_record_read(session_id,student_id));
CREATE POLICY s4d1_school_record_insert_boundary ON public.attendance_records AS RESTRICTIVE FOR INSERT TO authenticated
 WITH CHECK (NOT schoolnet_private.s4d1_school_session(session_id) OR (marked_by=auth.uid() AND schoolnet_private.s4d1_session_owner(session_id,true)));
CREATE POLICY s4d1_school_record_update_boundary ON public.attendance_records AS RESTRICTIVE FOR UPDATE TO authenticated
 USING (NOT schoolnet_private.s4d1_school_session(session_id) OR schoolnet_private.s4d1_session_owner(session_id,true))
 WITH CHECK (NOT schoolnet_private.s4d1_school_session(session_id) OR (marked_by=auth.uid() AND schoolnet_private.s4d1_session_owner(session_id,true)));
CREATE POLICY s4d1_school_record_delete_boundary ON public.attendance_records AS RESTRICTIVE FOR DELETE TO authenticated
 USING (NOT schoolnet_private.s4d1_school_session(session_id) OR schoolnet_private.s4d1_session_owner(session_id,true));

-- The session trigger also protects privileged paths and validates completeness server-side.
CREATE FUNCTION schoolnet_private.s4d1_official_session_guard()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE old_school boolean:=false; new_school boolean:=false;
BEGIN
 IF TG_OP<>'INSERT' THEN old_school:=schoolnet_private.s4d1_is_school_class(OLD.class_id); END IF;
 IF TG_OP<>'DELETE' THEN new_school:=schoolnet_private.s4d1_is_school_class(NEW.class_id); END IF;
 IF NOT old_school AND NOT new_school THEN
  IF TG_OP='DELETE' THEN RETURN OLD; END IF; RETURN NEW;
 END IF;
 IF TG_OP='DELETE' THEN RAISE EXCEPTION 'S4D1_OFFICIAL_SESSION_DELETE_FORBIDDEN' USING ERRCODE='42501'; END IF;
 IF NEW.teacher_id IS DISTINCT FROM auth.uid() OR NOT schoolnet_private.s4d1_teacher_course(NEW.class_id,NEW.course_id)
  THEN RAISE EXCEPTION 'S4D1_OFFICIAL_COURSE_REQUIRED' USING ERRCODE='42501'; END IF;
 IF NEW.starts_at IS NULL OR NEW.ends_at IS NULL OR NEW.ends_at<=NEW.starts_at
 OR NOT EXISTS(SELECT 1 FROM public.classes c JOIN public.school_years y ON y.id=c.school_year_id
   WHERE c.id=NEW.class_id AND NEW.session_date BETWEEN y.starts_on AND y.ends_on)
 THEN RAISE EXCEPTION 'S4D1_OFFICIAL_DATE_OR_TIME_INVALID' USING ERRCODE='23514'; END IF;
 IF TG_OP='INSERT' THEN
  PERFORM pg_advisory_xact_lock(hashtextextended(NEW.class_id::text||':'||NEW.teacher_id::text,84101));
  IF EXISTS(SELECT 1 FROM public.attendance_sessions ses WHERE ses.class_id=NEW.class_id AND ses.teacher_id=NEW.teacher_id AND ses.status::text IN ('draft','open')) THEN
   RAISE EXCEPTION 'S4D1_OFFICIAL_OPEN_SESSION_EXISTS' USING ERRCODE='23505'; END IF;
  IF NEW.status::text<>'open' OR NEW.created_by IS DISTINCT FROM auth.uid() OR NEW.closed_by IS NOT NULL OR NEW.closed_at IS NOT NULL
  THEN RAISE EXCEPTION 'S4D1_OFFICIAL_OPEN_REQUIRED' USING ERRCODE='42501'; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.schoolnet_school_student_class_assignments a
    WHERE a.class_id=NEW.class_id AND schoolnet_private.s4d1_student_in_class(NEW.class_id,a.student_id))
  THEN RAISE EXCEPTION 'S4D1_OFFICIAL_EMPTY_ROSTER' USING ERRCODE='23514'; END IF;
  RETURN NEW;
 END IF;
 IF NOT old_school OR NOT new_school OR NEW.id IS DISTINCT FROM OLD.id OR NEW.class_id IS DISTINCT FROM OLD.class_id
   OR NEW.course_id IS DISTINCT FROM OLD.course_id OR NEW.teacher_id IS DISTINCT FROM OLD.teacher_id
   OR NEW.created_by IS DISTINCT FROM OLD.created_by OR NEW.session_date IS DISTINCT FROM OLD.session_date
   OR NEW.starts_at IS DISTINCT FROM OLD.starts_at OR NEW.ends_at IS DISTINCT FROM OLD.ends_at
   OR OLD.status::text NOT IN ('draft','open') OR NEW.status::text NOT IN ('open','closed','cancelled')
 THEN RAISE EXCEPTION 'S4D1_OFFICIAL_SESSION_IMMUTABLE' USING ERRCODE='42501'; END IF;
 IF NEW.status::text='closed' THEN
  IF NOT EXISTS(SELECT 1 FROM public.attendance_records r WHERE r.session_id=OLD.id)
    OR EXISTS(SELECT 1 FROM public.schoolnet_school_student_class_assignments a
      WHERE a.class_id=OLD.class_id AND schoolnet_private.s4d1_student_in_class(OLD.class_id,a.student_id)
      AND NOT EXISTS(SELECT 1 FROM public.attendance_records r WHERE r.session_id=OLD.id AND r.student_id=a.student_id))
    OR NOT EXISTS(SELECT 1 FROM public.schoolnet_school_student_class_assignments a
      WHERE a.class_id=OLD.class_id AND schoolnet_private.s4d1_student_in_class(OLD.class_id,a.student_id))
  THEN RAISE EXCEPTION 'S4D1_OFFICIAL_ROLL_CALL_INCOMPLETE' USING ERRCODE='23514'; END IF;
  NEW.closed_by:=auth.uid(); NEW.closed_at:=now();
 ELSE NEW.closed_by:=NULL; NEW.closed_at:=NULL;
 END IF;
 RETURN NEW;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4d1_official_session_guard() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER s4d1_official_session_guard BEFORE INSERT OR UPDATE OR DELETE ON public.attendance_sessions
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4d1_official_session_guard();

CREATE FUNCTION schoolnet_private.s4d1_official_record_guard()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE v_session uuid; v_class uuid; v_course uuid; v_teacher uuid; v_status text; old_school boolean:=false; new_school boolean:=false;
BEGIN
 IF TG_OP<>'INSERT' THEN old_school:=schoolnet_private.s4d1_school_session(OLD.session_id); END IF;
 IF TG_OP<>'DELETE' THEN new_school:=schoolnet_private.s4d1_school_session(NEW.session_id); END IF;
 IF NOT old_school AND NOT new_school THEN IF TG_OP='DELETE' THEN RETURN OLD; END IF; RETURN NEW; END IF;
 IF TG_OP='UPDATE' AND (NEW.session_id IS DISTINCT FROM OLD.session_id OR NEW.student_id IS DISTINCT FROM OLD.student_id OR NEW.id IS DISTINCT FROM OLD.id)
 THEN RAISE EXCEPTION 'S4D1_OFFICIAL_RECORD_IDENTITY_IMMUTABLE' USING ERRCODE='42501'; END IF;
 v_session:=CASE WHEN TG_OP='DELETE' THEN OLD.session_id ELSE NEW.session_id END;
 -- Serialize against closure; no insert or update can commit against a closed call.
 SELECT class_id,course_id,teacher_id,status::text INTO v_class,v_course,v_teacher,v_status
 FROM public.attendance_sessions WHERE id=v_session FOR UPDATE;
 IF NOT FOUND OR v_teacher IS DISTINCT FROM auth.uid() OR v_status NOT IN ('draft','open')
 OR NOT schoolnet_private.s4d1_teacher_course(v_class,v_course)
 THEN RAISE EXCEPTION 'S4D1_OFFICIAL_RECORD_WRITE_DENIED' USING ERRCODE='42501'; END IF;
 IF TG_OP='DELETE' THEN RETURN OLD; END IF;
 IF NEW.marked_by IS DISTINCT FROM auth.uid() OR NOT schoolnet_private.s4d1_student_in_class(v_class,NEW.student_id)
 THEN RAISE EXCEPTION 'S4D1_OFFICIAL_STUDENT_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 RETURN NEW;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4d1_official_record_guard() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER s4d1_official_record_guard BEFORE INSERT OR UPDATE OR DELETE ON public.attendance_records
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4d1_official_record_guard();

-- Keep legacy validation logic intact for free classes.
CREATE OR REPLACE FUNCTION public.validate_attendance_session()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare
  v_course_class_id uuid;
  v_teacher_role public.user_role;
begin
  -- Official sessions are validated by s4d1_official_session_guard, including course link and roster.
  IF schoolnet_private.s4d1_is_school_class(NEW.class_id) THEN RETURN NEW; END IF;

  -- Le teacher_id doit correspondre à un profil enseignant.
  select role
  into v_teacher_role
  from public.profiles
  where id = new.teacher_id;

  if v_teacher_role is null then
    raise exception
      'Le profil enseignant indiqué est introuvable.';
  end if;

  if v_teacher_role <> 'teacher' then
    raise exception
      'teacher_id doit correspondre à un profil enseignant.';
  end if;


  -- Si un cours est indiqué, il doit appartenir à la même classe.
  if new.course_id is not null then

    select class_id
    into v_course_class_id
    from public.courses
    where id = new.course_id;

    if not found then
      raise exception
        'Le cours indiqué est introuvable.';
    end if;

    if v_course_class_id is null then
      raise exception
        'Le cours indiqué n''est rattaché à aucune classe.';
    end if;

    if v_course_class_id <> new.class_id then
      raise exception
        'Le cours sélectionné n''appartient pas à la classe sélectionnée.';
    end if;

  end if;


  -- Fermeture automatique
  if new.status = 'closed' then

    if new.closed_at is null then
      new.closed_at = now();
    end if;

    if new.closed_by is null then
      new.closed_by = auth.uid();
    end if;

  end if;


  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.validate_attendance_record()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare
  v_class_id uuid;
  v_student_role public.user_role;
begin

  select class_id
  into v_class_id
  from public.attendance_sessions
  where id = new.session_id;

  if not found then
    raise exception
      'La séance de présence indiquée est introuvable.';
  end if;


  select role
  into v_student_role
  from public.profiles
  where id = new.student_id;

  if v_student_role is null then
    raise exception
      'Le profil apprenant indiqué est introuvable.';
  end if;

  if v_student_role <> 'student' then
    raise exception
      'student_id doit correspondre à un profil apprenant.';
  end if;


  if (schoolnet_private.s4d1_is_school_class(v_class_id)
       AND NOT schoolnet_private.s4d1_student_in_class(v_class_id,NEW.student_id))
     OR (NOT schoolnet_private.s4d1_is_school_class(v_class_id) AND NOT EXISTS (
       SELECT 1 FROM public.class_students cs
       WHERE cs.class_id=v_class_id AND cs.student_id=NEW.student_id
     )) then
    raise exception
      'Cet apprenant n''est pas inscrit dans la classe de cette séance.';
  end if;


  -- Nettoyage automatique des informations de retard
  if new.status <> 'late' then
    new.minutes_late = 0;
    new.arrival_time = null;
  end if;


  if new.status = 'late'
     and new.minutes_late = 0 then
    raise exception
      'Le nombre de minutes de retard doit être supérieur à zéro.';
  end if;


  new.marked_at = now();

  return new;
end;
$function$;


-- V2 justification access is bounded by the current family link / active teacher.
CREATE POLICY s4d1_school_justification_boundary ON public.attendance_justifications AS RESTRICTIVE FOR ALL TO authenticated
 USING (NOT schoolnet_private.s4d1_school_record(attendance_record_id) OR schoolnet_private.s4d1_justification_read(attendance_record_id))
 WITH CHECK (NOT schoolnet_private.s4d1_school_record(attendance_record_id)
  OR (status::text='pending' AND submitted_by=auth.uid() AND schoolnet_private.s4d1_justification_parent(attendance_record_id))
  OR (status::text IN ('approved','rejected') AND reviewed_by=auth.uid() AND schoolnet_private.s4d1_justification_teacher(attendance_record_id)));
CREATE POLICY s4d1_school_justification_read ON public.attendance_justifications FOR SELECT TO authenticated
 USING (schoolnet_private.s4d1_school_record(attendance_record_id) AND schoolnet_private.s4d1_justification_read(attendance_record_id));
CREATE FUNCTION schoolnet_private.s4d1_official_justification_guard()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE old_school boolean:=false; new_school boolean:=false;
BEGIN
 IF TG_OP<>'INSERT' THEN old_school:=schoolnet_private.s4d1_school_record(OLD.attendance_record_id); END IF;
 IF TG_OP<>'DELETE' THEN new_school:=schoolnet_private.s4d1_school_record(NEW.attendance_record_id); END IF;
 IF NOT old_school AND NOT new_school THEN IF TG_OP='DELETE' THEN RETURN OLD; END IF; RETURN NEW; END IF;
 IF TG_OP='INSERT' THEN
  IF NEW.status::text<>'pending' OR NEW.submitted_by IS DISTINCT FROM auth.uid()
    OR NOT schoolnet_private.s4d1_justification_parent(NEW.attendance_record_id)
  THEN RAISE EXCEPTION 'S4D1_JUSTIFICATION_PARENT_DENIED' USING ERRCODE='42501'; END IF;
  RETURN NEW;
 END IF;
 IF OLD.status::text<>'pending' THEN RAISE EXCEPTION 'S4D1_JUSTIFICATION_FINAL' USING ERRCODE='42501'; END IF;
 IF TG_OP='DELETE' THEN
  IF OLD.submitted_by IS DISTINCT FROM auth.uid() OR NOT schoolnet_private.s4d1_justification_parent(OLD.attendance_record_id)
  THEN RAISE EXCEPTION 'S4D1_JUSTIFICATION_PARENT_DENIED' USING ERRCODE='42501'; END IF;
  RETURN OLD;
 END IF;
 IF NEW.id IS DISTINCT FROM OLD.id OR NEW.attendance_record_id IS DISTINCT FROM OLD.attendance_record_id OR NEW.submitted_by IS DISTINCT FROM OLD.submitted_by
 THEN RAISE EXCEPTION 'S4D1_JUSTIFICATION_IDENTITY_IMMUTABLE' USING ERRCODE='42501'; END IF;
 IF NEW.status::text='pending' THEN
  IF OLD.submitted_by IS DISTINCT FROM auth.uid() OR NOT schoolnet_private.s4d1_justification_parent(OLD.attendance_record_id)
  THEN RAISE EXCEPTION 'S4D1_JUSTIFICATION_PARENT_DENIED' USING ERRCODE='42501'; END IF;
 ELSIF NEW.status::text IN ('approved','rejected') THEN
  IF NOT schoolnet_private.s4d1_justification_teacher(OLD.attendance_record_id) OR NEW.reason IS DISTINCT FROM OLD.reason
  THEN RAISE EXCEPTION 'S4D1_JUSTIFICATION_TEACHER_DENIED' USING ERRCODE='42501'; END IF;
  NEW.reviewed_by:=auth.uid(); NEW.reviewed_at:=now();
 ELSE RAISE EXCEPTION 'S4D1_JUSTIFICATION_STATUS_INVALID' USING ERRCODE='23514'; END IF;
 RETURN NEW;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4d1_official_justification_guard() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER s4d1_official_justification_guard BEFORE INSERT OR UPDATE OR DELETE ON public.attendance_justifications
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4d1_official_justification_guard();
NOTIFY pgrst,'reload schema';
COMMIT;
