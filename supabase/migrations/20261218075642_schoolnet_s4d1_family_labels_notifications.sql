-- S4-D.1. Additive only. The migration runner supplies one transaction.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '30s';

-- Return display metadata only. No caller-supplied parent, course, class or school.
CREATE FUNCTION schoolnet_private.s4d1_family_attendance_labels(p_record_ids uuid[])
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog
AS $labels$
DECLARE
  actor uuid := auth.uid();
  result jsonb;
BEGIN
  IF actor IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.profiles p WHERE p.id = actor AND p.role::text IN ('parent','student')
  ) THEN
    RAISE EXCEPTION 'S4D1_FAMILY_REQUIRED' USING ERRCODE = '42501';
  END IF;
  IF p_record_ids IS NULL OR cardinality(p_record_ids) > 200
     OR coalesce(array_ndims(p_record_ids), 1) <> 1 THEN
    RAISE EXCEPTION 'S4D1_INVALID_BATCH' USING ERRCODE = '22023';
  END IF;

  WITH family AS MATERIALIZED (
    SELECT p.id AS student_id
      FROM (SELECT actor AS id UNION SELECT l.student_id FROM public.parent_links l
            WHERE l.parent_id = actor) f
      JOIN public.profiles p ON p.id = f.id AND p.role::text = 'student'
     WHERE schoolnet_private.s4d1_family_student(p.id)
  ), current_classes AS (
    SELECT DISTINCT f.student_id, c.name
      FROM family f
      JOIN public.schoolnet_school_student_class_assignments a ON a.student_id = f.student_id
        AND a.status = 'active' AND a.revoked_at IS NULL
      JOIN public.classes c ON c.id = a.class_id AND c.learning_context = 'school'
        AND c.school_id = a.school_id AND c.school_year_id = a.school_year_id
      JOIN public.school_years y ON y.id = c.school_year_id AND y.is_current
      JOIN public.schoolnet_schools sc ON sc.id = c.school_id AND sc.status = 'active'
     WHERE schoolnet_private.s4d1_student_in_class(c.id, f.student_id)
  ), history AS (
    SELECT r.id, c.name, co.title
      FROM public.attendance_records r
      JOIN family f ON f.student_id = r.student_id
      JOIN public.attendance_sessions s ON s.id = r.session_id AND s.status::text = 'closed'
      JOIN public.classes c ON c.id = s.class_id AND c.learning_context = 'school'
      JOIN public.schoolnet_schools sc ON sc.id = c.school_id AND sc.status = 'active'
      -- V2 courses can have a null legacy class_id. Check the actual school link.
      LEFT JOIN public.courses co ON co.id = s.course_id AND EXISTS (
        SELECT 1 FROM schoolnet_private.school_course_links l
         WHERE l.course_id = s.course_id AND l.class_id = c.id
           AND l.school_id = c.school_id AND l.school_year_id = c.school_year_id
           AND l.teacher_id = s.teacher_id AND l.status = 'active' AND l.revoked_at IS NULL
      )
     WHERE r.id = ANY(p_record_ids)
       AND schoolnet_private.s4d1_record_read(r.session_id, r.student_id)
  )
  SELECT jsonb_build_object(
    'classes', coalesce((SELECT jsonb_agg(jsonb_build_object(
      'studentId', student_id, 'className', name) ORDER BY student_id, name)
      FROM current_classes), '[]'::jsonb),
    'records', coalesce((SELECT jsonb_agg(jsonb_build_object(
      'recordId', id, 'className', name, 'courseTitle', title) ORDER BY id)
      FROM history), '[]'::jsonb)
  ) INTO result;
  RETURN result;
END
$labels$;
REVOKE ALL ON FUNCTION schoolnet_private.s4d1_family_attendance_labels(uuid[])
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4d1_family_attendance_labels(uuid[]) TO authenticated;

CREATE FUNCTION public.schoolnet_family_attendance_labels(p_record_ids uuid[])
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path = pg_catalog
AS $wrapper$
  SELECT schoolnet_private.s4d1_family_attendance_labels(p_record_ids);
$wrapper$;
REVOKE ALL ON FUNCTION public.schoolnet_family_attendance_labels(uuid[])
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.schoolnet_family_attendance_labels(uuid[]) TO authenticated;

-- Alert only the responsible teacher or the parent who filed the justification.
-- Never include a name, reason, review note or identifier in the displayed text or URL.
CREATE FUNCTION schoolnet_private.s4d1_notify_justification()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog
AS $notify$
DECLARE
  actor uuid := auth.uid();
  target uuid;
  event_name text;
  heading text;
  message_body text;
  destination text;
BEGIN
  IF TG_TABLE_SCHEMA <> 'public' OR TG_TABLE_NAME <> 'attendance_justifications'
     OR TG_WHEN <> 'AFTER' OR actor IS NULL THEN
    RETURN NEW;
  END IF;
  IF TG_OP = 'INSERT' THEN
    IF NEW.status::text <> 'pending' OR NEW.submitted_by IS DISTINCT FROM actor THEN
      RETURN NEW;
    END IF;
    event_name := 'attendance:justification:submitted';
    heading := 'Justificatif à examiner';
    message_body := 'Un parent a transmis un justificatif. Consultez vos présences pour le traiter.';
    destination := '/app/teacher/attendance';
  ELSIF TG_OP = 'UPDATE' THEN
    IF OLD.status::text <> 'pending' OR NEW.status::text NOT IN ('approved','rejected')
       OR NEW.reviewed_by IS DISTINCT FROM actor OR NEW.reviewed_at IS NULL
       OR NEW.submitted_by IS DISTINCT FROM OLD.submitted_by
       OR NEW.attendance_record_id IS DISTINCT FROM OLD.attendance_record_id THEN
      RETURN NEW;
    END IF;
    event_name := 'attendance:justification:reviewed';
    heading := CASE NEW.status::text WHEN 'approved' THEN 'Justificatif accepté' ELSE 'Justificatif rejeté' END;
    message_body := 'La décision est disponible dans le suivi des présences.';
    destination := '/app/parent/attendance';
  ELSE
    RETURN NEW;
  END IF;

  SELECT CASE WHEN TG_OP = 'INSERT' THEN s.teacher_id ELSE NEW.submitted_by END
    INTO target
    FROM public.attendance_records r
    JOIN public.attendance_sessions s ON s.id = r.session_id AND s.status::text = 'closed'
    JOIN public.classes c ON c.id = s.class_id AND c.learning_context = 'school'
    JOIN public.schoolnet_schools sc ON sc.id = c.school_id AND sc.status = 'active'
    JOIN public.profiles student ON student.id = r.student_id AND student.role::text = 'student'
    JOIN public.parent_links pl ON pl.student_id = r.student_id AND pl.parent_id = NEW.submitted_by
    JOIN public.profiles parent ON parent.id = pl.parent_id AND parent.role::text = 'parent'
    JOIN public.profiles teacher ON teacher.id = s.teacher_id AND teacher.role::text = 'teacher'
   WHERE r.id = NEW.attendance_record_id AND r.status::text IN ('absent','late')
     AND (TG_OP = 'INSERT' OR s.teacher_id = actor)
     AND EXISTS (
       SELECT 1 FROM public.schoolnet_school_memberships m
       JOIN public.schoolnet_school_teacher_subject_assignments a
         ON a.school_id = m.school_id AND a.teacher_id = m.user_id
        AND a.class_id = c.id AND a.school_year_id = c.school_year_id
        AND a.status = 'active' AND a.revoked_at IS NULL
       WHERE m.school_id = c.school_id AND m.user_id = s.teacher_id AND m.member_role = 'teacher'
         AND m.status = 'active' AND m.revoked_at IS NULL
     );
  IF target IS NULL OR target = actor THEN RETURN NEW; END IF;

  INSERT INTO public.notifications(user_id, title, body, type, is_read, event_key, related_id, action_url)
  VALUES (target, heading, message_body, 'info'::public.notification_type, false, event_name, NEW.id, destination)
  ON CONFLICT (user_id, event_key, related_id)
    WHERE event_key IS NOT NULL AND related_id IS NOT NULL DO NOTHING;
  RETURN NEW;
END
$notify$;
REVOKE ALL ON FUNCTION schoolnet_private.s4d1_notify_justification()
  FROM PUBLIC, anon, authenticated, service_role;
CREATE TRIGGER s4d1_notify_justification
  AFTER INSERT OR UPDATE OF status ON public.attendance_justifications
  FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4d1_notify_justification();
