-- S4-E.2-B candidate only. Requires S4-E.2-A; no V1 writes.
BEGIN;
ALTER TABLE schoolnet_private.s4e2_live_sessions ADD COLUMN started_at timestamptz;
ALTER TABLE schoolnet_private.s4e2_live_sessions ADD CONSTRAINT s4e2_start_window
 CHECK (started_at IS NULL OR (started_at>=starts_at-interval '15 minutes' AND started_at<ends_at));
-- Authoritative context; no old class_students or child_ids fallback.
CREATE FUNCTION public.schoolnet_school_live_context()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE v_context jsonb:=schoolnet_private.s4e1_reader_context(); v_courses jsonb:='[]'::jsonb;
BEGIN
 IF v_context->>'role'='teacher' THEN
  SELECT coalesce(jsonb_agg(jsonb_build_object('linkId',l.id,'schoolId',l.school_id,'yearId',l.school_year_id,
   'schoolName',sc.name,'className',c.name,'courseTitle',co.title) ORDER BY sc.name,c.name,co.title,l.id),'[]'::jsonb)
  INTO v_courses FROM (
    SELECT * FROM schoolnet_private.s4e2_live_current_sources WHERE teacher_id=auth.uid() ORDER BY id LIMIT 201
  ) l JOIN public.schoolnet_schools sc ON sc.id=l.school_id
  JOIN public.classes c ON c.id=l.class_id JOIN public.courses co ON co.id=l.course_id;
  IF jsonb_array_length(v_courses)>200 THEN RAISE EXCEPTION 'E2_LIVE_CONTEXT_LIMIT' USING ERRCODE='P0001'; END IF;
 END IF;
 RETURN v_context||jsonb_build_object('courses',v_courses);
END $f$;

-- The Edge Function invokes this RPC USING THE CALLER'S JWT, not service_role.
-- No Daily URL, token, other learner, or legacy entitlement is ever returned.
CREATE FUNCTION public.schoolnet_school_live_authorize(p_id uuid,p_start boolean DEFAULT false)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE v_role text:=schoolnet_private.s4e1_reader_identity();v_uid uuid:=auth.uid();
 v_session schoolnet_private.s4e2_live_sessions%ROWTYPE;v_link schoolnet_private.school_course_links%ROWTYPE;v_now timestamptz;v_name text;
BEGIN
 IF v_role NOT IN ('teacher','student') OR p_start IS NULL OR (p_start AND v_role<>'teacher') THEN
  RAISE EXCEPTION 'E2_LIVE_UNAVAILABLE' USING ERRCODE='42501';
 END IF;
 -- Scope first; denial is indistinguishable for absent and inaccessible sessions.
 SELECT s.* INTO v_session FROM schoolnet_private.s4e2_live_sessions s
 JOIN schoolnet_private.s4e2_live_current_sources l ON (l.id,l.school_id,l.school_year_id,l.class_id,l.course_id,l.teacher_id,l.teacher_assignment_id)
 =(s.school_course_link_id,s.school_id,s.school_year_id,s.class_id,s.course_id,s.teacher_id,s.teacher_assignment_id)
 WHERE s.id=p_id AND ((v_role='teacher' AND s.teacher_id=v_uid) OR (v_role='student' AND EXISTS(
 SELECT 1 FROM schoolnet_private.s4e1_student_current(v_uid) a
 WHERE (a.school_id,a.year_id,a.class_id)=(s.school_id,s.school_year_id,s.class_id))));
 IF NOT FOUND THEN RAISE EXCEPTION 'E2_LIVE_UNAVAILABLE' USING ERRCODE='42501'; END IF;
 IF p_start THEN
  -- Same source validation/locks as the scheduling RPC. Serialize with cancellation.
  SELECT * INTO v_session FROM schoolnet_private.s4e2_live_sessions WHERE id=p_id AND teacher_id=v_uid FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'E2_LIVE_UNAVAILABLE' USING ERRCODE='42501'; END IF;
  v_link:=schoolnet_private.s4e1_slot_source(v_session.school_id,v_session.school_year_id,v_session.school_course_link_id);
  IF (v_link.class_id,v_link.course_id,v_link.teacher_id,v_link.teacher_assignment_id) IS DISTINCT FROM
   (v_session.class_id,v_session.course_id,v_session.teacher_id,v_session.teacher_assignment_id)
  THEN RAISE EXCEPTION 'E2_LIVE_UNAVAILABLE' USING ERRCODE='42501'; END IF;
 END IF;
 v_now:=clock_timestamp();
 IF v_session.cancelled_at IS NOT NULL THEN RAISE EXCEPTION 'E2_LIVE_CANCELLED' USING ERRCODE='22023'; END IF;
 IF v_now<v_session.starts_at-interval '15 minutes' OR v_now>=v_session.ends_at THEN
  RAISE EXCEPTION 'E2_LIVE_TIME_WINDOW' USING ERRCODE='22023';
 END IF;
 IF v_role='student' AND v_session.started_at IS NULL THEN
  RAISE EXCEPTION 'E2_LIVE_WAIT_TEACHER' USING ERRCODE='22023';
 END IF;
 IF p_start AND v_session.started_at IS NULL THEN
  UPDATE schoolnet_private.s4e2_live_sessions SET started_at=v_now WHERE id=p_id
  RETURNING * INTO v_session;
 END IF;
 SELECT full_name INTO v_name FROM public.profiles WHERE id=v_uid;
 RETURN jsonb_build_object('id',v_session.id,'startsAt',v_session.starts_at,'endsAt',v_session.ends_at,
 'isTeacher',v_role='teacher','name',coalesce(nullif(btrim(v_name),''),CASE WHEN v_role='teacher' THEN 'Enseignant' ELSE 'Apprenant' END),
 'status',CASE WHEN v_session.started_at IS NULL THEN 'scheduled' ELSE 'live' END);
END $f$;
CREATE OR REPLACE FUNCTION public.schoolnet_school_my_live(p_student uuid DEFAULT NULL,p_after uuid DEFAULT NULL,p_limit integer DEFAULT 50)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE v_role text:=schoolnet_private.s4e1_reader_identity(); v_uid uuid:=auth.uid(); v_child uuid; v_rows jsonb; v_next uuid;
BEGIN
 IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'E2_LIVE_INVALID_INPUT' USING ERRCODE='22023'; END IF;
 IF v_role='parent' THEN
  IF p_student IS NULL THEN RAISE EXCEPTION 'E2_LIVE_UNAVAILABLE' USING ERRCODE='42501'; END IF;
  PERFORM 1 FROM public.parent_links f WHERE f.parent_id=v_uid AND f.student_id=p_student FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'E2_LIVE_UNAVAILABLE' USING ERRCODE='42501'; END IF;
  v_child:=p_student;
 ELSIF p_student IS NOT NULL THEN RAISE EXCEPTION 'E2_LIVE_UNAVAILABLE' USING ERRCODE='42501';
 ELSIF v_role='student' THEN v_child:=v_uid;
 END IF;
 WITH child AS MATERIALIZED(SELECT * FROM schoolnet_private.s4e1_student_current(v_child)),
 page AS MATERIALIZED(
 SELECT s.id,row_number() OVER(ORDER BY s.id) AS rn,
 jsonb_build_object('id',s.id,'title',s.title,'schoolName',sc.name,'className',c.name,'courseTitle',co.title,
 'teacherName',p.full_name,'startsAt',s.starts_at,'endsAt',s.ends_at,'status',CASE WHEN s.cancelled_at IS NOT NULL THEN 'cancelled' WHEN s.ends_at<=statement_timestamp() THEN 'ended' WHEN s.started_at IS NOT NULL THEN 'live' ELSE 'scheduled' END) AS payload
 FROM schoolnet_private.s4e2_live_sessions s
 JOIN schoolnet_private.s4e2_live_current_sources l ON (l.id,l.school_id,l.school_year_id,l.class_id,l.course_id,l.teacher_id,l.teacher_assignment_id)
 =(s.school_course_link_id,s.school_id,s.school_year_id,s.class_id,s.course_id,s.teacher_id,s.teacher_assignment_id)
 JOIN public.schoolnet_schools sc ON sc.id=s.school_id
 JOIN public.classes c ON c.id=s.class_id
 JOIN public.courses co ON co.id=s.course_id
 JOIN public.profiles p ON p.id=s.teacher_id
 WHERE (p_after IS NULL OR s.id>p_after)
 AND ((v_role='teacher' AND s.teacher_id=v_uid) OR (v_role IN ('student','parent') AND EXISTS(
 SELECT 1 FROM child a WHERE a.school_id=s.school_id AND a.year_id=s.school_year_id AND a.class_id=s.class_id
 AND (v_role='student' OR EXISTS(SELECT 1 FROM public.parent_links f WHERE f.parent_id=v_uid AND f.student_id=a.student_id)))))
 ORDER BY s.id LIMIT p_limit+1)
 SELECT coalesce(jsonb_agg(payload ORDER BY id) FILTER(WHERE rn<=p_limit),'[]'::jsonb),
 CASE WHEN count(*)>p_limit THEN (array_agg(id ORDER BY id))[p_limit] END INTO v_rows,v_next FROM page;
 RETURN jsonb_build_object('role',v_role,'items',v_rows,'nextCursor',v_next);
END $f$;

REVOKE ALL ON FUNCTION public.schoolnet_school_live_context(),public.schoolnet_school_live_authorize(uuid,boolean) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.schoolnet_school_live_context(),public.schoolnet_school_live_authorize(uuid,boolean) TO authenticated;
COMMIT;
