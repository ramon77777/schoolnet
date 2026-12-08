-- S4-E.1.4 CANDIDATE ONLY. After E.1.2 and E.1.3.
-- Atomic cutover requires the legacy client adapter. Never run on hosted alone.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='90s';
LOCK TABLE public.rooms,public.timetable_slots IN ACCESS EXCLUSIVE MODE;
DO $preflight$
BEGIN
 IF to_regclass('schoolnet_private.s4e1_slot_events') IS NULL
 OR to_regprocedure('schoolnet_private.s4e1_slot_write(uuid,text,uuid,uuid,bigint,uuid,uuid,integer,time,time,text,boolean)') IS NULL
 OR to_regprocedure('schoolnet_private.s4e1_require_read_committed()') IS NOT NULL
 OR to_regprocedure('public.schoolnet_legacy_slot_write(text,uuid,uuid,uuid,uuid,uuid,integer,time,time,uuid,text,boolean)') IS NOT NULL
 OR (SELECT count(*) FROM pg_constraint k JOIN pg_index i ON i.indexrelid=k.conindid WHERE k.conrelid='public.timetable_slots'::regclass AND k.contype='x' AND k.convalidated AND i.indisvalid AND i.indisready AND NOT k.condeferrable AND k.conname IN('timetable_slots_no_class_overlap','timetable_slots_no_teacher_overlap','timetable_slots_no_room_overlap'))<>3
 THEN RAISE EXCEPTION 'E1_CONFLICT_BASELINE_MISMATCH'; END IF;
END $preflight$;
-- Occupancy checks after waiting on a row lock need a fresh READ COMMITTED snapshot.
CREATE FUNCTION schoolnet_private.s4e1_require_read_committed()
RETURNS void LANGUAGE plpgsql SET search_path=pg_catalog AS $f$
BEGIN
 IF current_setting('transaction_isolation')<>'read committed'
 THEN RAISE EXCEPTION 'E1_REQUIRES_READ_COMMITTED' USING ERRCODE='0A000'; END IF;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4e1_require_read_committed() FROM PUBLIC,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION schoolnet_private.s4e1_room_guard()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $f$
BEGIN
 IF TG_OP='DELETE' THEN
  IF OLD.school_id IS NOT NULL THEN RAISE EXCEPTION 'E1_ROOM_ARCHIVE_ONLY' USING ERRCODE='23514'; END IF;
  RETURN OLD;
 END IF;
 IF TG_OP='UPDATE' THEN
  IF NEW.id IS DISTINCT FROM OLD.id OR NEW.school_id IS DISTINCT FROM OLD.school_id
  THEN RAISE EXCEPTION 'E1_ROOM_SCOPE_IMMUTABLE' USING ERRCODE='23514'; END IF;
  IF OLD.school_id IS NOT NULL THEN
   IF NEW.code IS DISTINCT FROM OLD.code OR NEW.created_at IS DISTINCT FROM OLD.created_at OR NEW.row_version IS DISTINCT FROM OLD.row_version+1
   THEN RAISE EXCEPTION 'E1_ROOM_VERSION_OR_IDENTITY' USING ERRCODE='23514'; END IF;
   IF OLD.is_active AND NOT NEW.is_active AND EXISTS(
    SELECT 1 FROM public.timetable_slots t JOIN public.school_years y ON y.id=t.school_year_id
    WHERE t.room_id=OLD.id AND t.is_active AND y.is_current)
   THEN RAISE EXCEPTION 'E1_ROOM_IN_USE' USING ERRCODE='23514'; END IF;
  END IF;
 ELSIF NEW.school_id IS NOT NULL AND NEW.row_version IS DISTINCT FROM 1::bigint THEN
  RAISE EXCEPTION 'E1_ROOM_VERSION_OR_IDENTITY' USING ERRCODE='23514';
 END IF;
 IF NEW.school_id IS NOT NULL THEN
  PERFORM schoolnet_private.s4e1_require_read_committed();
  PERFORM schoolnet_private.s4e1_room_require_admin(NEW.school_id);
  IF NEW.name IS NULL OR char_length(btrim(NEW.name)) NOT BETWEEN 1 AND 120
    OR (NEW.capacity IS NOT NULL AND NEW.capacity<=0)
    OR (NEW.notes IS NOT NULL AND char_length(NEW.notes)>1000)
  THEN RAISE EXCEPTION 'E1_ROOM_INVALID_INPUT' USING ERRCODE='22023'; END IF;
 END IF;
 RETURN NEW;
END $f$;
CREATE OR REPLACE FUNCTION schoolnet_private.s4e1_slot_guard()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE l schoolnet_private.school_course_links%ROWTYPE; v_actor uuid;
BEGIN
 IF TG_OP='DELETE' THEN
  IF OLD.school_id IS NOT NULL THEN RAISE EXCEPTION 'E1_SLOT_ARCHIVE_ONLY' USING ERRCODE='23514'; END IF;
  RETURN OLD;
 END IF;
 IF TG_OP='UPDATE' AND (NEW.id IS DISTINCT FROM OLD.id OR NEW.school_id IS DISTINCT FROM OLD.school_id)
 THEN RAISE EXCEPTION 'E1_SLOT_SCOPE_IMMUTABLE' USING ERRCODE='23514'; END IF;
 IF NEW.school_id IS NULL THEN
  IF EXISTS(SELECT 1 FROM public.classes c WHERE c.id=NEW.class_id AND (c.school_id IS NOT NULL OR c.learning_context='school'))
   OR EXISTS(SELECT 1 FROM schoolnet_private.school_course_links l2 WHERE l2.course_id=NEW.course_id)
  THEN RAISE EXCEPTION 'E1_SLOT_SCOPE_UNAVAILABLE' USING ERRCODE='42501'; END IF;
  IF NEW.room_id IS NOT NULL THEN
   PERFORM 1 FROM public.rooms r WHERE r.id=NEW.room_id AND r.school_id IS NULL FOR SHARE;
   IF NOT FOUND THEN RAISE EXCEPTION 'E1_SLOT_SCOPE_UNAVAILABLE' USING ERRCODE='42501'; END IF;
  END IF;
  RETURN NEW;
 END IF;
 PERFORM schoolnet_private.s4e1_require_read_committed();
 v_actor:=schoolnet_private.s4e1_room_require_admin(NEW.school_id);
 IF TG_OP='INSERT' THEN
  IF NEW.row_version IS DISTINCT FROM 1::bigint OR NEW.created_by IS DISTINCT FROM v_actor OR NOT NEW.is_active
  THEN RAISE EXCEPTION 'E1_SLOT_VERSION_OR_IDENTITY' USING ERRCODE='23514'; END IF;
 ELSE
  IF NEW.school_year_id IS DISTINCT FROM OLD.school_year_id OR NEW.created_by IS DISTINCT FROM OLD.created_by
   OR NEW.created_at IS DISTINCT FROM OLD.created_at OR NEW.row_version IS DISTINCT FROM OLD.row_version+1
  THEN RAISE EXCEPTION 'E1_SLOT_VERSION_OR_IDENTITY' USING ERRCODE='23514'; END IF;
  -- Release a stale reservation even if an authority has since been revoked.
  IF OLD.is_active AND NOT NEW.is_active
   AND (NEW.class_id,NEW.course_id,NEW.teacher_id,NEW.school_course_link_id,NEW.teacher_assignment_id,NEW.room_id,NEW.day_of_week,NEW.starts_at,NEW.ends_at,NEW.notes)
   IS NOT DISTINCT FROM (OLD.class_id,OLD.course_id,OLD.teacher_id,OLD.school_course_link_id,OLD.teacher_assignment_id,OLD.room_id,OLD.day_of_week,OLD.starts_at,OLD.ends_at,OLD.notes)
  THEN RETURN NEW; END IF;
 END IF;
 IF NEW.day_of_week IS NULL OR NEW.day_of_week NOT BETWEEN 1 AND 7 OR NEW.starts_at IS NULL OR NEW.ends_at IS NULL
  OR NEW.starts_at>=NEW.ends_at OR NEW.ends_at>='24:00'::time
  OR (NEW.notes IS NOT NULL AND char_length(NEW.notes)>1000)
 THEN RAISE EXCEPTION 'E1_SLOT_INVALID_INPUT' USING ERRCODE='22023'; END IF;
 l:=schoolnet_private.s4e1_slot_source(NEW.school_id,NEW.school_year_id,NEW.school_course_link_id);
 IF (NEW.class_id,NEW.course_id,NEW.teacher_id,NEW.teacher_assignment_id) IS DISTINCT FROM (l.class_id,l.course_id,l.teacher_id,l.teacher_assignment_id)
 THEN RAISE EXCEPTION 'E1_SLOT_SOURCE_UNAVAILABLE' USING ERRCODE='42501'; END IF;
 IF NEW.room_id IS NOT NULL THEN
  PERFORM 1 FROM public.rooms r WHERE r.id=NEW.room_id AND r.school_id=NEW.school_id AND r.is_active FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'E1_SLOT_ROOM_UNAVAILABLE' USING ERRCODE='42501'; END IF;
 END IF;
 RETURN NEW;
END $f$;
CREATE OR REPLACE FUNCTION schoolnet_private.s4e1_room_write(p_school uuid,p_action text,p_room uuid,p_version bigint,p_name text,p_capacity integer,p_notes text,p_active boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE r public.rooms%ROWTYPE; v_name text; v_notes text; v_constraint text;
BEGIN
 PERFORM schoolnet_private.s4e1_require_read_committed();
 PERFORM schoolnet_private.s4e1_room_require_admin(p_school);
 IF p_action IS NULL OR p_action NOT IN('create','update','set_active')
 OR (p_action='create' AND (p_room IS NOT NULL OR p_version IS NOT NULL OR p_active IS NOT NULL))
 OR (p_action='update' AND (p_room IS NULL OR p_version IS NULL OR p_active IS NOT NULL))
 OR (p_action='set_active' AND (p_room IS NULL OR p_version IS NULL OR p_name IS NOT NULL OR p_capacity IS NOT NULL OR p_notes IS NOT NULL OR p_active IS NULL))
 THEN RAISE EXCEPTION 'E1_ROOM_INVALID_INPUT' USING ERRCODE='22023'; END IF;
 IF p_action<>'set_active' THEN
  v_name:=btrim(p_name); v_notes:=nullif(btrim(p_notes),'');
  IF v_name IS NULL OR char_length(v_name) NOT BETWEEN 1 AND 120
   OR (p_capacity IS NOT NULL AND p_capacity<=0) OR char_length(v_notes)>1000
  THEN RAISE EXCEPTION 'E1_ROOM_INVALID_INPUT' USING ERRCODE='22023'; END IF;
 END IF;
 IF p_action='create' THEN
  INSERT INTO public.rooms(school_id,row_version,name,capacity,notes)
   VALUES(p_school,1,v_name,p_capacity,v_notes) RETURNING * INTO r;
 ELSE
  SELECT * INTO r FROM public.rooms WHERE id=p_room AND school_id=p_school FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'E1_ROOM_UNAVAILABLE' USING ERRCODE='42501'; END IF;
  IF r.row_version<>p_version THEN RAISE EXCEPTION 'E1_ROOM_STALE_VERSION' USING ERRCODE='40001'; END IF;
  IF p_action='update' THEN
   IF (r.name,r.capacity,r.notes) IS NOT DISTINCT FROM (v_name,p_capacity,v_notes) THEN RETURN schoolnet_private.s4e1_room_projection(r); END IF;
   UPDATE public.rooms SET name=v_name,capacity=p_capacity,notes=v_notes,row_version=row_version+1 WHERE id=r.id RETURNING * INTO r;
  ELSE
   IF r.is_active=p_active THEN RETURN schoolnet_private.s4e1_room_projection(r); END IF;
   UPDATE public.rooms SET is_active=p_active,row_version=row_version+1 WHERE id=r.id RETURNING * INTO r;
  END IF;
 END IF;
 RETURN schoolnet_private.s4e1_room_projection(r);
EXCEPTION WHEN unique_violation THEN
 GET STACKED DIAGNOSTICS v_constraint=CONSTRAINT_NAME;
 IF v_constraint='s4e1_room_name_school_unique' THEN RAISE EXCEPTION 'E1_ROOM_NAME_EXISTS' USING ERRCODE='23505'; END IF;
 RAISE EXCEPTION 'E1_ROOM_WRITE_FAILED' USING ERRCODE='P0001';
END $f$;
CREATE OR REPLACE FUNCTION schoolnet_private.s4e1_slot_write(p_school uuid,p_action text,p_year uuid,p_slot uuid,p_version bigint,p_link uuid,p_room uuid,p_day integer,p_start time,p_end time,p_notes text,p_active boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE v_actor uuid;t public.timetable_slots%ROWTYPE;l schoolnet_private.school_course_links%ROWTYPE;v_constraint text;v_notes text;
BEGIN
 PERFORM schoolnet_private.s4e1_require_read_committed();
 v_actor:=schoolnet_private.s4e1_room_require_admin(p_school);
 IF p_action IS NULL OR p_action NOT IN('create','update','set_active') OR p_year IS NULL
 OR (p_action='create' AND (p_slot IS NOT NULL OR p_version IS NOT NULL OR p_active IS NOT NULL))
 OR (p_action='update' AND (p_slot IS NULL OR p_version IS NULL OR p_active IS NOT NULL))
 OR (p_action='set_active' AND (p_slot IS NULL OR p_version IS NULL OR p_active IS NULL OR p_link IS NOT NULL OR p_room IS NOT NULL OR p_day IS NOT NULL OR p_start IS NOT NULL OR p_end IS NOT NULL OR p_notes IS NOT NULL))
 THEN RAISE EXCEPTION 'E1_SLOT_INVALID_INPUT' USING ERRCODE='22023'; END IF;
 IF p_action<>'create' THEN
  SELECT * INTO t FROM public.timetable_slots WHERE id=p_slot AND school_id=p_school AND school_year_id=p_year FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'E1_SLOT_UNAVAILABLE' USING ERRCODE='42501'; END IF;
  IF t.row_version<>p_version THEN RAISE EXCEPTION 'E1_SLOT_STALE_VERSION' USING ERRCODE='40001'; END IF;
 END IF;
 IF p_action='set_active' THEN
  IF t.is_active=p_active THEN RETURN schoolnet_private.s4e1_slot_projection(t); END IF;
  UPDATE public.timetable_slots SET is_active=p_active,row_version=row_version+1 WHERE id=t.id RETURNING * INTO t;
 ELSE
  v_notes:=NULLIF(btrim(p_notes),'');
  IF p_link IS NULL OR p_day IS NULL OR p_day NOT BETWEEN 1 AND 7 OR p_start IS NULL OR p_end IS NULL OR p_start>=p_end OR p_end>='24:00'::time OR char_length(v_notes)>1000
  THEN RAISE EXCEPTION 'E1_SLOT_INVALID_INPUT' USING ERRCODE='22023'; END IF;
  l:=schoolnet_private.s4e1_slot_source(p_school,p_year,p_link);
  IF p_room IS NOT NULL THEN
   PERFORM 1 FROM public.rooms r WHERE r.id=p_room AND r.school_id=p_school AND r.is_active FOR SHARE;
   IF NOT FOUND THEN RAISE EXCEPTION 'E1_SLOT_ROOM_UNAVAILABLE' USING ERRCODE='42501'; END IF;
  END IF;
  IF p_action='create' THEN
   INSERT INTO public.timetable_slots(school_id,school_year_id,class_id,course_id,teacher_id,school_course_link_id,teacher_assignment_id,room_id,day_of_week,starts_at,ends_at,notes,created_by,row_version)
   VALUES(p_school,p_year,l.class_id,l.course_id,l.teacher_id,l.id,l.teacher_assignment_id,p_room,p_day,p_start,p_end,v_notes,v_actor,1) RETURNING * INTO t;
  ELSE
   IF (t.school_course_link_id,t.room_id,t.day_of_week,t.starts_at,t.ends_at,t.notes) IS NOT DISTINCT FROM (p_link,p_room,p_day::smallint,p_start,p_end,v_notes)
   THEN RETURN schoolnet_private.s4e1_slot_projection(t); END IF;
   UPDATE public.timetable_slots SET class_id=l.class_id,course_id=l.course_id,teacher_id=l.teacher_id,school_course_link_id=l.id,
    teacher_assignment_id=l.teacher_assignment_id,room_id=p_room,day_of_week=p_day,starts_at=p_start,ends_at=p_end,notes=v_notes,row_version=row_version+1
   WHERE id=t.id RETURNING * INTO t;
  END IF;
 END IF;
 RETURN schoolnet_private.s4e1_slot_projection(t);
EXCEPTION WHEN exclusion_violation THEN
 GET STACKED DIAGNOSTICS v_constraint=CONSTRAINT_NAME;
 RAISE EXCEPTION USING ERRCODE='23P01',MESSAGE=CASE v_constraint WHEN 'timetable_slots_no_class_overlap' THEN 'E1_SLOT_CLASS_BUSY' WHEN 'timetable_slots_no_teacher_overlap' THEN 'E1_SLOT_TEACHER_BUSY' WHEN 'timetable_slots_no_room_overlap' THEN 'E1_SLOT_ROOM_BUSY' ELSE 'E1_SLOT_CONFLICT' END;
 WHEN deadlock_detected THEN
 RAISE EXCEPTION 'E1_SLOT_RETRY' USING ERRCODE='40P01';
END $f$;
CREATE OR REPLACE FUNCTION schoolnet_private.s4e1_slot_catalog(p_school uuid,p_year uuid,p_after uuid,p_limit integer)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE v_rows jsonb;v_next uuid;
BEGIN
 PERFORM schoolnet_private.s4e1_room_require_admin(p_school);
 IF p_year IS NULL OR p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'E1_SLOT_INVALID_INPUT' USING ERRCODE='22023'; END IF;
 WITH page AS MATERIALIZED(
  SELECT t.id,schoolnet_private.s4e1_slot_projection(t)||jsonb_build_object('className',c.name,'courseTitle',co.title,'teacherName',p.full_name,'roomName',r.name,'sourceAvailable',EXISTS(SELECT 1 FROM schoolnet_private.school_course_links l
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
 WHERE l.school_id=p_school AND l.school_year_id=p_year AND l.status='active' AND l.revoked_at IS NULL AND l.id=t.school_course_link_id AND l.class_id=t.class_id AND l.course_id=t.course_id AND l.teacher_id=t.teacher_id AND l.teacher_assignment_id=t.teacher_assignment_id
) AND (t.room_id IS NULL OR COALESCE(r.is_active,false))) AS payload,row_number() OVER(ORDER BY t.id) AS rn
  FROM public.timetable_slots t JOIN public.classes c ON c.id=t.class_id JOIN public.courses co ON co.id=t.course_id
  JOIN public.profiles p ON p.id=t.teacher_id LEFT JOIN public.rooms r ON r.id=t.room_id AND r.school_id=t.school_id
  WHERE t.school_id=p_school AND t.school_year_id=p_year AND (p_after IS NULL OR t.id>p_after) ORDER BY t.id LIMIT p_limit+1
 )
 SELECT COALESCE(jsonb_agg(payload ORDER BY id) FILTER(WHERE rn<=p_limit),'[]'::jsonb),
 CASE WHEN count(*)>p_limit THEN (array_agg(id ORDER BY id))[p_limit] ELSE NULL END INTO v_rows,v_next FROM page;
 RETURN jsonb_build_object('items',v_rows,'nextCursor',v_next);
END $f$;

-- Strictly legacy-scoped compatibility write. No V2 row may be changed.
CREATE FUNCTION schoolnet_private.s4e1_legacy_slot_write(p_action text,p_slot uuid,p_year uuid,p_class uuid,p_course uuid,p_teacher uuid,p_day integer,p_start time,p_end time,p_room uuid,p_notes text,p_active boolean)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE v_uid uuid:=auth.uid();v_session text:=auth.jwt()->>'session_id';v_id uuid;v_constraint text;
BEGIN
 PERFORM schoolnet_private.s4e1_require_read_committed();
 IF v_uid IS NULL OR auth.jwt()->>'role' IS DISTINCT FROM 'authenticated' OR v_session IS NULL
 OR v_session!~'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
 THEN RAISE EXCEPTION 'E1_LEGACY_UNAVAILABLE' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM auth.users u WHERE u.id=v_uid AND u.deleted_at IS NULL AND NOT u.is_anonymous AND (u.banned_until IS NULL OR u.banned_until<=clock_timestamp()) FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'E1_LEGACY_UNAVAILABLE' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM auth.sessions s WHERE s.id=v_session::uuid AND s.user_id=v_uid AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'E1_LEGACY_UNAVAILABLE' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM public.profiles p WHERE p.id=v_uid AND p.role::text='admin' FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'E1_LEGACY_UNAVAILABLE' USING ERRCODE='42501'; END IF;
 IF p_action IS NULL OR p_action NOT IN('create','update','set_active','delete')
 OR (p_action='create' AND p_slot IS NOT NULL) OR (p_action<>'create' AND p_slot IS NULL)
 OR (p_action IN('create','update') AND (p_year IS NULL OR p_class IS NULL OR p_course IS NULL OR p_teacher IS NULL OR p_day IS NULL OR p_day NOT BETWEEN 1 AND 7 OR p_start IS NULL OR p_end IS NULL OR p_start>=p_end OR p_active IS NULL))
 OR (p_action IN('set_active','delete') AND (p_year IS NOT NULL OR p_class IS NOT NULL OR p_course IS NOT NULL OR p_teacher IS NOT NULL OR p_day IS NOT NULL OR p_start IS NOT NULL OR p_end IS NOT NULL OR p_room IS NOT NULL OR p_notes IS NOT NULL))
 OR (p_action='set_active' AND p_active IS NULL) OR (p_action='delete' AND p_active IS NOT NULL)
 THEN RAISE EXCEPTION 'E1_LEGACY_INVALID_INPUT' USING ERRCODE='22023'; END IF;
 IF p_action<>'create' THEN
  SELECT t.id INTO v_id FROM public.timetable_slots t WHERE t.id=p_slot AND t.school_id IS NULL
    AND schoolnet_private.s4e1_slot_legacy_visible(t.class_id,t.course_id,t.teacher_id) FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'E1_LEGACY_UNAVAILABLE' USING ERRCODE='42501'; END IF;
 END IF;
 IF p_action IN('create','update') THEN
  IF NOT schoolnet_private.s4e1_slot_legacy_visible(p_class,p_course,p_teacher)
  THEN RAISE EXCEPTION 'E1_LEGACY_UNAVAILABLE' USING ERRCODE='42501'; END IF;
  IF p_action='create' THEN
   INSERT INTO public.timetable_slots(school_year_id,class_id,course_id,teacher_id,room_id,day_of_week,starts_at,ends_at,notes,is_active,created_by)
   VALUES(p_year,p_class,p_course,p_teacher,p_room,p_day,p_start,p_end,p_notes,p_active,v_uid) RETURNING id INTO v_id;
  ELSE
   UPDATE public.timetable_slots SET school_year_id=p_year,class_id=p_class,course_id=p_course,teacher_id=p_teacher,room_id=p_room,
   day_of_week=p_day,starts_at=p_start,ends_at=p_end,notes=p_notes,is_active=p_active WHERE id=v_id RETURNING id INTO v_id;
  END IF;
 ELSIF p_action='set_active' THEN
  UPDATE public.timetable_slots SET is_active=p_active WHERE id=v_id RETURNING id INTO v_id;
 ELSE
  DELETE FROM public.timetable_slots WHERE id=v_id RETURNING id INTO v_id;
 END IF;
 RETURN v_id;
EXCEPTION WHEN exclusion_violation THEN
 GET STACKED DIAGNOSTICS v_constraint=CONSTRAINT_NAME;
 RAISE EXCEPTION USING ERRCODE='23P01',MESSAGE=CASE v_constraint WHEN 'timetable_slots_no_class_overlap' THEN 'E1_SLOT_CLASS_BUSY' WHEN 'timetable_slots_no_teacher_overlap' THEN 'E1_SLOT_TEACHER_BUSY' WHEN 'timetable_slots_no_room_overlap' THEN 'E1_SLOT_ROOM_BUSY' ELSE 'E1_SLOT_CONFLICT' END;
 WHEN deadlock_detected THEN RAISE EXCEPTION 'E1_SLOT_RETRY' USING ERRCODE='40P01';
END $f$;
CREATE FUNCTION public.schoolnet_legacy_slot_write(p_action text,p_slot_id uuid DEFAULT NULL,p_year_id uuid DEFAULT NULL,p_class_id uuid DEFAULT NULL,p_course_id uuid DEFAULT NULL,p_teacher_id uuid DEFAULT NULL,p_day integer DEFAULT NULL,p_starts_at time DEFAULT NULL,p_ends_at time DEFAULT NULL,p_room_id uuid DEFAULT NULL,p_notes text DEFAULT NULL,p_active boolean DEFAULT NULL)
RETURNS uuid LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4e1_legacy_slot_write(p_action,p_slot_id,p_year_id,p_class_id,p_course_id,p_teacher_id,p_day,p_starts_at,p_ends_at,p_room_id,p_notes,p_active)
$f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4e1_legacy_slot_write(text,uuid,uuid,uuid,uuid,uuid,integer,time,time,uuid,text,boolean),
 public.schoolnet_legacy_slot_write(text,uuid,uuid,uuid,uuid,uuid,integer,time,time,uuid,text,boolean) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4e1_legacy_slot_write(text,uuid,uuid,uuid,uuid,uuid,integer,time,time,uuid,text,boolean),
 public.schoolnet_legacy_slot_write(text,uuid,uuid,uuid,uuid,uuid,integer,time,time,uuid,text,boolean) TO authenticated;

-- Raw legacy slot DML would otherwise expose PostgreSQL exclusion DETAIL.
-- RLS does not govern TRUNCATE: close non-DML table privileges as well.
REVOKE INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER ON public.timetable_slots FROM PUBLIC,anon,authenticated;
REVOKE TRUNCATE,REFERENCES,TRIGGER ON public.rooms FROM PUBLIC,anon,authenticated;
DO $acl$
BEGIN
 IF EXISTS(SELECT 1 FROM unnest(ARRAY['anon','authenticated']) r(role_name)
 CROSS JOIN unnest(ARRAY['INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER']) p(privilege)
 WHERE has_table_privilege(r.role_name,'public.timetable_slots',p.privilege))
 OR EXISTS(SELECT 1 FROM unnest(ARRAY['anon','authenticated']) r(role_name)
 CROSS JOIN unnest(ARRAY['TRUNCATE','REFERENCES','TRIGGER']) p(privilege)
 WHERE has_table_privilege(r.role_name,'public.rooms',p.privilege))
 OR EXISTS(SELECT 1 FROM pg_attribute a WHERE a.attrelid='public.timetable_slots'::regclass AND a.attnum>0 AND NOT a.attisdropped
 AND (has_column_privilege('authenticated',a.attrelid,a.attnum,'INSERT,UPDATE,REFERENCES') OR has_column_privilege('anon',a.attrelid,a.attnum,'INSERT,UPDATE,REFERENCES')))
 THEN RAISE EXCEPTION 'E1_CONFLICT_ACL_MISMATCH'; END IF;
END $acl$;
COMMIT;
