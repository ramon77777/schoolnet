-- S4-E.1.6-A CANDIDATE ONLY. Read paths, after E.1.2-4, no hosted GO.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='90s';
DO $preflight$
BEGIN
 IF to_regclass('schoolnet_private.s4e1_slot_events') IS NULL
 OR to_regprocedure('schoolnet_private.s4e1_require_read_committed()') IS NULL
 OR to_regclass('public.schoolnet_student_no_email_requests') IS NULL
 OR to_regclass('public.schoolnet_school_student_class_assignments') IS NULL
 OR to_regprocedure('public.schoolnet_school_my_timetable(uuid,uuid,integer)') IS NOT NULL
 THEN RAISE EXCEPTION 'E1_READER_BASELINE_MISMATCH'; END IF;
END $preflight$;

-- Server-owned account marker, not user_metadata or a role sent by the client.
CREATE FUNCTION schoolnet_private.s4e1_student_account_enabled(p_student uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $f$
 SELECT EXISTS(
 SELECT 1 FROM auth.users u JOIN public.profiles p ON p.id=u.id AND p.role::text='student'
 WHERE u.id=p_student AND u.deleted_at IS NULL AND NOT u.is_anonymous
 AND (u.banned_until IS NULL OR u.banned_until<=statement_timestamp())
 AND (
   (u.raw_app_meta_data->'schoolnet_no_email_student' IS DISTINCT FROM 'true'::jsonb
    AND NOT EXISTS(SELECT 1 FROM public.schoolnet_student_no_email_requests i WHERE i.student_auth_user_id=u.id))
   OR EXISTS(SELECT 1 FROM public.schoolnet_student_no_email_requests i WHERE i.student_auth_user_id=u.id AND i.status='enabled' AND i.activated_at IS NOT NULL)
 ))
$f$;

CREATE FUNCTION schoolnet_private.s4e1_reader_identity()
RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE v_uid uuid:=auth.uid();v_session text:=auth.jwt()->>'session_id';v_role text;
BEGIN
 IF v_uid IS NULL OR auth.jwt()->>'role' IS DISTINCT FROM 'authenticated' OR v_session IS NULL
 OR v_session!~'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
 THEN RAISE EXCEPTION 'E1_READER_UNAVAILABLE' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM auth.users u WHERE u.id=v_uid AND u.deleted_at IS NULL AND NOT u.is_anonymous
 AND (u.banned_until IS NULL OR u.banned_until<=clock_timestamp()) FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'E1_READER_UNAVAILABLE' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM auth.sessions s WHERE s.id=v_session::uuid AND s.user_id=v_uid AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'E1_READER_UNAVAILABLE' USING ERRCODE='42501'; END IF;
 SELECT p.role::text INTO v_role FROM public.profiles p WHERE p.id=v_uid AND p.role::text IN('teacher','student','parent') FOR SHARE;
 IF NOT FOUND OR (v_role='student' AND NOT schoolnet_private.s4e1_student_account_enabled(v_uid))
 THEN RAISE EXCEPTION 'E1_READER_UNAVAILABLE' USING ERRCODE='42501'; END IF;
 IF (SELECT count(*) FROM public.school_years WHERE is_current)<>1
 THEN RAISE EXCEPTION 'E1_READER_YEAR_UNAVAILABLE' USING ERRCODE='P0001'; END IF;
 RETURN v_role;
END $f$;

-- First count every active current-year assignment, before filtering on affiliation.
-- An ambiguous active placement cannot silently choose the first class.
CREATE FUNCTION schoolnet_private.s4e1_student_current(p_student uuid)
RETURNS TABLE(student_id uuid,school_id uuid,class_id uuid,year_id uuid,student_name text,school_name text,class_name text,year_name text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $f$
 WITH active AS MATERIALIZED(
 SELECT a.* FROM public.schoolnet_school_student_class_assignments a JOIN public.school_years y ON y.id=a.school_year_id AND y.is_current
 WHERE a.student_id=p_student AND a.status='active' AND a.revoked_at IS NULL
 )
 SELECT a.student_id,a.school_id,a.class_id,a.school_year_id,COALESCE(NULLIF(btrim(p.full_name),''),'Apprenant'),
 sc.name,c.name,y.name
 FROM active a JOIN public.schoolnet_schools sc ON sc.id=a.school_id AND sc.status='active'
 JOIN public.school_years y ON y.id=a.school_year_id AND y.is_current
 JOIN public.classes c ON c.id=a.class_id AND c.school_id=a.school_id AND c.school_year_id=a.school_year_id AND c.learning_context='school'
 JOIN public.profiles p ON p.id=a.student_id AND p.role::text='student'
 JOIN public.schoolnet_school_memberships m ON m.school_id=a.school_id AND m.user_id=a.student_id AND m.member_role='student' AND m.status='active' AND m.revoked_at IS NULL
 WHERE (SELECT count(*) FROM active)=1 AND (SELECT count(*) FROM public.school_years WHERE is_current)=1
 AND schoolnet_private.s4e1_student_account_enabled(p_student)
$f$;

CREATE FUNCTION schoolnet_private.s4e1_reader_context()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE v_role text:=schoolnet_private.s4e1_reader_identity();v_children jsonb:='[]'::jsonb;
BEGIN
 IF v_role='parent' THEN
  SELECT COALESCE(jsonb_agg(jsonb_build_object('id',p.student_id,'name',p.student_name,'schoolName',p.school_name,'className',p.class_name,'yearName',p.year_name) ORDER BY p.student_name,p.student_id),'[]'::jsonb)
  INTO v_children FROM (
   SELECT DISTINCT f.student_id FROM public.parent_links f WHERE f.parent_id=auth.uid()
  ) f CROSS JOIN LATERAL schoolnet_private.s4e1_student_current(f.student_id) p;
  IF jsonb_array_length(v_children)>100 THEN RAISE EXCEPTION 'E1_READER_LIMIT' USING ERRCODE='P0001'; END IF;
 END IF;
 RETURN jsonb_build_object('role',v_role,'children',v_children);
END $f$;

CREATE FUNCTION schoolnet_private.s4e1_reader_timetable(p_student uuid,p_after uuid,p_limit integer)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE v_role text:=schoolnet_private.s4e1_reader_identity();v_uid uuid:=auth.uid();v_child uuid;v_rows jsonb;v_next uuid;
BEGIN
 IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'E1_READER_INVALID_INPUT' USING ERRCODE='22023'; END IF;
 IF v_role='parent' THEN
  IF p_student IS NULL THEN RAISE EXCEPTION 'E1_READER_UNAVAILABLE' USING ERRCODE='42501'; END IF;
  PERFORM 1 FROM public.parent_links f WHERE f.parent_id=v_uid AND f.student_id=p_student FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'E1_READER_UNAVAILABLE' USING ERRCODE='42501'; END IF;
  v_child:=p_student;
 ELSIF p_student IS NOT NULL THEN
  RAISE EXCEPTION 'E1_READER_UNAVAILABLE' USING ERRCODE='42501';
 ELSIF v_role='student' THEN v_child:=v_uid;
 END IF;
 -- Scope and projection in a single final statement. No administrative notes,
 -- creator, assignment/link IDs, other pupils or inactive/archived reservations.
 WITH child AS MATERIALIZED(SELECT * FROM schoolnet_private.s4e1_student_current(v_child)),
 page AS MATERIALIZED(
 SELECT t.id,jsonb_build_object('id',t.id,'schoolId',t.school_id,'schoolName',sc0.name,'yearId',t.school_year_id,'yearName',y0.name,
 'classId',t.class_id,'className',c0.name,'courseId',t.course_id,'courseTitle',co0.title,'teacherName',p0.full_name,
 'roomName',r.name,'roomCode',r.code,'day',t.day_of_week,'startsAt',t.starts_at,'endsAt',t.ends_at) AS payload,
 row_number() OVER(ORDER BY t.id) AS rn
 FROM public.timetable_slots t
 JOIN public.schoolnet_schools sc0 ON sc0.id=t.school_id AND sc0.status='active'
 JOIN public.school_years y0 ON y0.id=t.school_year_id AND y0.is_current
 JOIN public.classes c0 ON c0.id=t.class_id AND c0.school_id=t.school_id AND c0.school_year_id=t.school_year_id AND c0.learning_context='school'
 JOIN public.courses co0 ON co0.id=t.course_id
 JOIN public.profiles p0 ON p0.id=t.teacher_id
 LEFT JOIN public.rooms r ON r.id=t.room_id AND r.school_id=t.school_id AND r.is_active
 WHERE t.school_id IS NOT NULL AND t.is_active AND (p_after IS NULL OR t.id>p_after)
 AND (SELECT count(*) FROM public.school_years WHERE is_current)=1
 AND (t.room_id IS NULL OR r.id IS NOT NULL)
 AND ((v_role='teacher' AND t.teacher_id=v_uid) OR (v_role IN('student','parent') AND EXISTS(
 SELECT 1 FROM child a WHERE a.school_id=t.school_id AND a.year_id=t.school_year_id AND a.class_id=t.class_id
 AND (v_role='student' OR EXISTS(SELECT 1 FROM public.parent_links f WHERE f.parent_id=v_uid AND f.student_id=a.student_id)))))
 AND EXISTS(SELECT 1 FROM schoolnet_private.school_course_links l
 JOIN public.schoolnet_schools sc ON sc.id=l.school_id AND sc.status='active'
 JOIN public.school_years y ON y.id=l.school_year_id AND y.is_current
 JOIN public.classes c ON c.id=l.class_id AND c.school_id=l.school_id AND c.school_year_id=l.school_year_id AND c.learning_context='school'
 JOIN public.courses co ON co.id=l.course_id AND co.status::text='active' AND (co.class_id IS NULL OR co.class_id=l.class_id)
 JOIN public.schoolnet_school_teacher_subject_assignments a ON a.id=l.teacher_assignment_id AND a.school_id=l.school_id
  AND a.school_year_id=l.school_year_id AND a.class_id=l.class_id AND a.teacher_id=l.teacher_id AND a.subject_id=l.subject_id
  AND a.status='active' AND a.revoked_at IS NULL
 JOIN public.academic_subjects sub ON sub.id=l.subject_id AND sub.is_active AND (sub.school_id IS NULL OR sub.school_id=l.school_id)
 JOIN public.profiles p ON p.id=l.teacher_id AND p.role::text='teacher'
 JOIN auth.users u ON u.id=l.teacher_id AND u.deleted_at IS NULL AND NOT u.is_anonymous AND (u.banned_until IS NULL OR u.banned_until<=clock_timestamp())
 JOIN public.schoolnet_school_memberships m ON m.school_id=l.school_id AND m.user_id=l.teacher_id AND m.member_role='teacher' AND m.status='active' AND m.revoked_at IS NULL
 WHERE l.school_id=t.school_id AND l.school_year_id=t.school_year_id AND l.status='active' AND l.revoked_at IS NULL AND l.id=t.school_course_link_id AND l.class_id=t.class_id AND l.course_id=t.course_id AND l.teacher_id=t.teacher_id AND l.teacher_assignment_id=t.teacher_assignment_id
)
 ORDER BY t.id LIMIT p_limit+1
 )
 SELECT COALESCE(jsonb_agg(payload ORDER BY id) FILTER(WHERE rn<=p_limit),'[]'::jsonb),
 CASE WHEN count(*)>p_limit THEN (array_agg(id ORDER BY id))[p_limit] ELSE NULL END
 INTO v_rows,v_next FROM page;
 RETURN jsonb_build_object('role',v_role,'studentId',CASE WHEN v_role='parent' THEN v_child ELSE NULL END,'items',v_rows,'nextCursor',v_next);
END $f$;

CREATE FUNCTION public.schoolnet_school_timetable_context()
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4e1_reader_context()
$f$;
CREATE FUNCTION public.schoolnet_school_my_timetable(p_student_id uuid DEFAULT NULL,p_after uuid DEFAULT NULL,p_limit integer DEFAULT 50)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4e1_reader_timetable(p_student_id,p_after,p_limit)
$f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4e1_student_account_enabled(uuid),schoolnet_private.s4e1_reader_identity(),
 schoolnet_private.s4e1_student_current(uuid),schoolnet_private.s4e1_reader_context(),
 schoolnet_private.s4e1_reader_timetable(uuid,uuid,integer),public.schoolnet_school_timetable_context(),
 public.schoolnet_school_my_timetable(uuid,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4e1_reader_context(),schoolnet_private.s4e1_reader_timetable(uuid,uuid,integer),
 public.schoolnet_school_timetable_context(),public.schoolnet_school_my_timetable(uuid,uuid,integer) TO authenticated;
COMMIT;
