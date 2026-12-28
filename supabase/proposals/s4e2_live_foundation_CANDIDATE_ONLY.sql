-- S4-E.2-A: candidate only. No change to V1, R2.5, enrollment or video service.
-- Requires the installed S4-E.1 source and reader helpers.
BEGIN;
CREATE TABLE schoolnet_private.s4e2_live_sessions (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 school_id uuid NOT NULL REFERENCES public.schoolnet_schools(id),
 school_year_id uuid NOT NULL REFERENCES public.school_years(id),
 class_id uuid NOT NULL REFERENCES public.classes(id),
 course_id uuid NOT NULL REFERENCES public.courses(id),
 teacher_id uuid NOT NULL REFERENCES public.profiles(id),
 teacher_assignment_id uuid NOT NULL REFERENCES public.schoolnet_school_teacher_subject_assignments(id),
 school_course_link_id uuid NOT NULL REFERENCES schoolnet_private.school_course_links(id),
 title text NOT NULL CHECK (length(btrim(title)) BETWEEN 1 AND 160),
 starts_at timestamptz NOT NULL,
 ends_at timestamptz NOT NULL,
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 cancelled_at timestamptz,
 cancelled_by uuid REFERENCES public.profiles(id),
 CHECK (ends_at > starts_at AND ends_at - starts_at <= interval '4 hours'),
 CHECK ((cancelled_at IS NULL) = (cancelled_by IS NULL))
);
ALTER TABLE schoolnet_private.s4e2_live_sessions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON schoolnet_private.s4e2_live_sessions FROM PUBLIC,anon,authenticated,service_role;
CREATE INDEX s4e2_live_teacher_idx ON schoolnet_private.s4e2_live_sessions(teacher_id, starts_at) WHERE cancelled_at IS NULL;
CREATE INDEX s4e2_live_class_idx ON schoolnet_private.s4e2_live_sessions(school_id,school_year_id,class_id,id);

-- Read-time authorization re-evaluates the exact official source; no legacy memberships.
CREATE VIEW schoolnet_private.s4e2_live_current_sources AS
 SELECT DISTINCT l.id,l.school_id,l.school_year_id,l.class_id,l.course_id,l.teacher_id,l.teacher_assignment_id
 FROM schoolnet_private.school_course_links l
 JOIN public.schoolnet_schools sc ON sc.id=l.school_id AND sc.status='active'
 JOIN public.school_years y ON y.id=l.school_year_id AND y.is_current
 JOIN public.classes c ON c.id=l.class_id AND c.school_id=l.school_id AND c.school_year_id=l.school_year_id AND c.learning_context='school'
 JOIN public.courses co ON co.id=l.course_id AND co.status::text='active' AND (co.class_id IS NULL OR co.class_id=l.class_id)
 JOIN public.schoolnet_school_teacher_subject_assignments a ON a.id=l.teacher_assignment_id AND a.school_id=l.school_id
 AND a.school_year_id=l.school_year_id AND a.class_id=l.class_id AND a.teacher_id=l.teacher_id AND a.subject_id=l.subject_id AND a.status='active' AND a.revoked_at IS NULL
 JOIN public.academic_subjects sub ON sub.id=l.subject_id AND sub.is_active AND (sub.school_id IS NULL OR sub.school_id=l.school_id)
 JOIN public.profiles p ON p.id=l.teacher_id AND p.role::text='teacher'
 JOIN auth.users u ON u.id=l.teacher_id AND u.deleted_at IS NULL AND NOT u.is_anonymous AND (u.banned_until IS NULL OR u.banned_until<=statement_timestamp())
 JOIN public.schoolnet_school_memberships m ON m.school_id=l.school_id AND m.user_id=l.teacher_id AND m.member_role='teacher' AND m.status='active' AND m.revoked_at IS NULL
 WHERE l.status='active' AND l.revoked_at IS NULL AND (SELECT count(*) FROM public.school_years WHERE is_current)=1;
REVOKE ALL ON schoolnet_private.s4e2_live_current_sources FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.schoolnet_school_live_schedule(p_school uuid,p_year uuid,p_link uuid,p_title text,p_start timestamptz,p_end timestamptz)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE v_uid uuid:=auth.uid(); v_link schoolnet_private.school_course_links%ROWTYPE; v_id uuid;
BEGIN
 IF schoolnet_private.s4e1_reader_identity()<>'teacher' THEN RAISE EXCEPTION 'E2_LIVE_UNAVAILABLE' USING ERRCODE='42501'; END IF;
 IF p_title IS NULL OR length(btrim(p_title)) NOT BETWEEN 1 AND 160 OR p_start IS NULL OR p_end IS NULL
 OR NOT isfinite(p_start) OR NOT isfinite(p_end) OR p_start<=clock_timestamp() OR p_end<=p_start OR p_end-p_start>interval '4 hours'
 THEN RAISE EXCEPTION 'E2_LIVE_INVALID_INPUT' USING ERRCODE='22023'; END IF;
 v_link:=schoolnet_private.s4e1_slot_source(p_school,p_year,p_link);
 IF v_link.teacher_id IS DISTINCT FROM v_uid THEN RAISE EXCEPTION 'E2_LIVE_UNAVAILABLE' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.school_years y WHERE y.id=p_year AND y.is_current
 AND (p_start AT TIME ZONE 'Africa/Abidjan')::date>=y.starts_on AND (p_end AT TIME ZONE 'Africa/Abidjan')::date<=y.ends_on)
 THEN RAISE EXCEPTION 'E2_LIVE_INVALID_INPUT' USING ERRCODE='22023'; END IF;
 -- Serialize concurrent schedules for the same teacher and class; order is fixed.
 PERFORM pg_advisory_xact_lock(hashtextextended('s4e2-teacher:'||v_uid::text,0));
 PERFORM pg_advisory_xact_lock(hashtextextended('s4e2-class:'||v_link.class_id::text,0));
 IF EXISTS(SELECT 1 FROM schoolnet_private.s4e2_live_sessions s WHERE s.cancelled_at IS NULL
 AND (s.teacher_id=v_uid OR s.class_id=v_link.class_id) AND s.starts_at<p_end AND s.ends_at>p_start)
 THEN RAISE EXCEPTION 'E2_LIVE_OVERLAP' USING ERRCODE='23P01'; END IF;
 INSERT INTO schoolnet_private.s4e2_live_sessions(school_id,school_year_id,class_id,course_id,teacher_id,teacher_assignment_id,school_course_link_id,title,starts_at,ends_at)
 VALUES(v_link.school_id,v_link.school_year_id,v_link.class_id,v_link.course_id,v_uid,v_link.teacher_assignment_id,v_link.id,btrim(p_title),p_start,p_end)
 RETURNING id INTO v_id;
 RETURN v_id;
END $f$;

CREATE FUNCTION public.schoolnet_school_live_cancel(p_id uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE v_uid uuid:=auth.uid(); v_session schoolnet_private.s4e2_live_sessions%ROWTYPE; v_link schoolnet_private.school_course_links%ROWTYPE;
BEGIN
 IF schoolnet_private.s4e1_reader_identity()<>'teacher' THEN RAISE EXCEPTION 'E2_LIVE_UNAVAILABLE' USING ERRCODE='42501'; END IF;
 SELECT * INTO v_session FROM schoolnet_private.s4e2_live_sessions s WHERE s.id=p_id AND s.teacher_id=v_uid FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'E2_LIVE_UNAVAILABLE' USING ERRCODE='42501'; END IF;
 v_link:=schoolnet_private.s4e1_slot_source(v_session.school_id,v_session.school_year_id,v_session.school_course_link_id);
 IF (v_link.class_id,v_link.course_id,v_link.teacher_id,v_link.teacher_assignment_id) IS DISTINCT FROM
 (v_session.class_id,v_session.course_id,v_session.teacher_id,v_session.teacher_assignment_id)
 THEN RAISE EXCEPTION 'E2_LIVE_UNAVAILABLE' USING ERRCODE='42501'; END IF;
 IF v_session.cancelled_at IS NULL THEN
  IF v_session.ends_at<=clock_timestamp() THEN RAISE EXCEPTION 'E2_LIVE_ENDED' USING ERRCODE='22023'; END IF;
  UPDATE schoolnet_private.s4e2_live_sessions SET cancelled_at=clock_timestamp(),cancelled_by=v_uid WHERE id=p_id;
 END IF;
 RETURN p_id;
END $f$;

CREATE FUNCTION public.schoolnet_school_my_live(p_student uuid DEFAULT NULL,p_after uuid DEFAULT NULL,p_limit integer DEFAULT 50)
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
 'teacherName',p.full_name,'startsAt',s.starts_at,'endsAt',s.ends_at,'status',CASE WHEN s.cancelled_at IS NOT NULL THEN 'cancelled' WHEN s.ends_at<=statement_timestamp() THEN 'ended' ELSE 'scheduled' END) AS payload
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
REVOKE ALL ON FUNCTION public.schoolnet_school_live_schedule(uuid,uuid,uuid,text,timestamptz,timestamptz),public.schoolnet_school_live_cancel(uuid),public.schoolnet_school_my_live(uuid,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.schoolnet_school_live_schedule(uuid,uuid,uuid,text,timestamptz,timestamptz),public.schoolnet_school_live_cancel(uuid),public.schoolnet_school_my_live(uuid,uuid,integer) TO authenticated;
COMMIT;
