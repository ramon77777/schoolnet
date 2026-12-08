-- S4-E.1.3 CANDIDATE ONLY. Requires E.1.2. Do not execute on hosted SCHOOLNET.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='90s';
LOCK TABLE public.rooms,public.timetable_slots IN ACCESS EXCLUSIVE MODE;
DO $preflight$
BEGIN
 IF to_regclass('schoolnet_private.s4e1_room_events') IS NULL
 OR to_regprocedure('schoolnet_private.s4e1_room_require_admin(uuid)') IS NULL
 OR to_regclass('schoolnet_private.s4e1_slot_events') IS NOT NULL
 OR EXISTS(SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='timetable_slots' AND column_name='school_id')
 OR (SELECT count(*) FROM pg_policies WHERE schemaname='public' AND tablename='timetable_slots')<>2
 OR NOT EXISTS(SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='timetable_slots' AND policyname='timetable_slots_admin_all' AND cmd='ALL' AND roles=ARRAY['authenticated']::name[] AND qual='is_admin()' AND with_check='is_admin()')
 OR NOT EXISTS(SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='timetable_slots' AND policyname='timetable_slots_select_authorized' AND cmd='SELECT' AND roles=ARRAY['authenticated']::name[] AND qual='timetable_can_read_slot(class_id, teacher_id)')
 OR NOT EXISTS(SELECT 1 FROM pg_class WHERE oid='public.timetable_slots'::regclass AND relrowsecurity)
 OR (SELECT count(*) FROM pg_constraint k JOIN pg_index i ON i.indexrelid=k.conindid WHERE k.conrelid='public.timetable_slots'::regclass AND k.contype='x' AND k.convalidated AND i.indisvalid AND i.indisready AND k.conname IN('timetable_slots_no_class_overlap','timetable_slots_no_teacher_overlap','timetable_slots_no_room_overlap'))<>3
 OR (SELECT count(*) FROM pg_trigger WHERE tgrelid='public.timetable_slots'::regclass AND tgname IN('trg_validate_timetable_slot','trg_s4e1_room_legacy_slot_fence','trg_notify_timetable_changes') AND tgenabled IN('O','A') AND NOT tgisinternal)<>3
 OR EXISTS(SELECT 1 FROM public.timetable_slots t JOIN public.classes c ON c.id=t.class_id WHERE c.school_id IS NOT NULL OR c.learning_context='school')
 OR EXISTS(SELECT 1 FROM public.timetable_slots t JOIN schoolnet_private.school_course_links l ON l.course_id=t.course_id)
 OR EXISTS(SELECT 1 FROM public.timetable_slots t JOIN public.rooms r ON r.id=t.room_id WHERE r.school_id IS NOT NULL)
 OR (SELECT count(*) FROM public.school_years WHERE is_current)<>1
 OR EXISTS(SELECT 1 FROM public.school_years a JOIN public.school_years b ON a.id<b.id AND a.starts_on<=b.ends_on AND b.starts_on<=a.ends_on)
 THEN RAISE EXCEPTION 'E1_SLOT_BASELINE_MISMATCH'; END IF;
END $preflight$;
ALTER TABLE public.timetable_slots
 ADD COLUMN school_id uuid REFERENCES public.schoolnet_schools(id) ON DELETE RESTRICT,
 ADD COLUMN school_course_link_id uuid REFERENCES schoolnet_private.school_course_links(id) ON DELETE RESTRICT,
 ADD COLUMN teacher_assignment_id uuid REFERENCES public.schoolnet_school_teacher_subject_assignments(id) ON DELETE RESTRICT,
 ADD COLUMN row_version bigint,
 ADD CONSTRAINT s4e1_slot_scope CHECK(
 (school_id IS NULL AND school_course_link_id IS NULL AND teacher_assignment_id IS NULL AND row_version IS NULL)
 OR (school_id IS NOT NULL AND school_course_link_id IS NOT NULL AND teacher_assignment_id IS NOT NULL AND row_version IS NOT NULL AND row_version BETWEEN 1 AND 9007199254740991)),
 ADD CONSTRAINT s4e1_slot_room_school_fk FOREIGN KEY(room_id,school_id) REFERENCES public.rooms(id,school_id) ON DELETE RESTRICT,
 ADD CONSTRAINT s4e1_slot_id_school_unique UNIQUE(id,school_id);
CREATE INDEX s4e1_slot_school_year ON public.timetable_slots(school_id,school_year_id,id) WHERE school_id IS NOT NULL;
CREATE TABLE schoolnet_private.s4e1_slot_events(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),school_id uuid NOT NULL,slot_id uuid NOT NULL,
 actor_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 action text NOT NULL CHECK(action IN('created','updated','deactivated','reactivated')),
 version bigint NOT NULL CHECK(version>0),old_state jsonb,new_state jsonb NOT NULL,
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 FOREIGN KEY(slot_id,school_id) REFERENCES public.timetable_slots(id,school_id) ON DELETE RESTRICT,
 UNIQUE(slot_id,version)
);
ALTER TABLE schoolnet_private.s4e1_slot_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON schoolnet_private.s4e1_slot_events FROM PUBLIC,anon,authenticated,service_role;

-- Single source predicate for catalogue and locked writes. Not callable by clients.
CREATE FUNCTION schoolnet_private.s4e1_slot_source(p_school uuid,p_year uuid,p_link uuid)
RETURNS schoolnet_private.school_course_links LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE v_link schoolnet_private.school_course_links%ROWTYPE;
BEGIN
 SELECT l.* INTO v_link FROM schoolnet_private.school_course_links l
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
 WHERE l.school_id=p_school AND l.school_year_id=p_year AND l.status='active' AND l.revoked_at IS NULL AND l.id=p_link
 FOR SHARE OF l,sc,y,c,co,a,sub,p,u,m;
 IF NOT FOUND THEN RAISE EXCEPTION 'E1_SLOT_SOURCE_UNAVAILABLE' USING ERRCODE='42501'; END IF;
 RETURN v_link;
END $f$;

CREATE FUNCTION schoolnet_private.s4e1_slot_guard()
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
DROP TRIGGER trg_s4e1_room_legacy_slot_fence ON public.timetable_slots;
DROP TRIGGER trg_validate_timetable_slot ON public.timetable_slots;
CREATE TRIGGER trg_s4e1_slot_guard BEFORE INSERT OR UPDATE OR DELETE ON public.timetable_slots
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4e1_slot_guard();
-- Keep the exact historical validator and notification implementation; narrow their triggers.
CREATE TRIGGER trg_validate_timetable_slot BEFORE INSERT OR UPDATE ON public.timetable_slots
 FOR EACH ROW WHEN(NEW.school_id IS NULL) EXECUTE FUNCTION public.validate_timetable_slot();
DROP TRIGGER trg_notify_timetable_changes ON public.timetable_slots;
CREATE TRIGGER trg_notify_timetable_changes AFTER UPDATE OR DELETE ON public.timetable_slots
 FOR EACH ROW WHEN(OLD.school_id IS NULL) EXECUTE FUNCTION schoolnet_private.notify_timetable_changes();

-- Use row values rather than a lookup of the slot being inserted: INSERT
-- ... RETURNING must still work under RLS in the historical V1 UI.
CREATE FUNCTION schoolnet_private.s4e1_slot_legacy_visible(p_class uuid,p_course uuid,p_teacher uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $f$
 SELECT auth.uid() IS NOT NULL AND COALESCE(public.get_my_role()::text<>'school_admin',false)
 AND public.timetable_can_read_slot(p_class,p_teacher)
 AND EXISTS(SELECT 1 FROM public.classes c WHERE c.id=p_class AND c.school_id IS NULL AND c.learning_context<>'school')
 AND EXISTS(SELECT 1 FROM public.courses co WHERE co.id=p_course AND co.class_id=p_class)
 AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_course_links l WHERE l.course_id=p_course)
$f$;
ALTER POLICY timetable_slots_select_authorized ON public.timetable_slots USING(school_id IS NULL AND schoolnet_private.s4e1_slot_legacy_visible(class_id,course_id,teacher_id));
ALTER POLICY timetable_slots_admin_all ON public.timetable_slots USING(school_id IS NULL AND public.is_admin() AND schoolnet_private.s4e1_slot_legacy_visible(class_id,course_id,teacher_id)) WITH CHECK(school_id IS NULL AND public.is_admin() AND schoolnet_private.s4e1_slot_legacy_visible(class_id,course_id,teacher_id));
CREATE OR REPLACE FUNCTION public.get_timetable_teacher_directory(p_teacher_ids uuid[])
RETURNS TABLE(id uuid,full_name text) LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $f$
 SELECT p.id,p.full_name FROM public.profiles p
 WHERE p.role::text='teacher' AND p.id=ANY(COALESCE(p_teacher_ids,'{}'::uuid[]))
 AND EXISTS(SELECT 1 FROM public.timetable_slots t WHERE t.teacher_id=p.id AND t.school_id IS NULL AND schoolnet_private.s4e1_slot_legacy_visible(t.class_id,t.course_id,t.teacher_id))
 ORDER BY p.full_name NULLS LAST,p.id
$f$;
REVOKE ALL ON FUNCTION public.get_timetable_teacher_directory(uuid[]) FROM PUBLIC,anon,service_role;
GRANT EXECUTE ON FUNCTION public.get_timetable_teacher_directory(uuid[]) TO authenticated;

CREATE FUNCTION schoolnet_private.s4e1_slot_projection(t public.timetable_slots)
RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path=pg_catalog AS $f$
 SELECT jsonb_build_object('id',t.id,'schoolId',t.school_id,'yearId',t.school_year_id,'classId',t.class_id,
 'courseId',t.course_id,'teacherId',t.teacher_id,'linkId',t.school_course_link_id,'assignmentId',t.teacher_assignment_id,
 'roomId',t.room_id,'day',t.day_of_week,'startsAt',t.starts_at,'endsAt',t.ends_at,'notes',t.notes,
 'isActive',t.is_active,'version',t.row_version,'updatedAt',t.updated_at)
$f$;
CREATE FUNCTION schoolnet_private.s4e1_slot_record_event()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE v_old jsonb; v_action text;
BEGIN
 IF NEW.school_id IS NULL THEN RETURN NEW; END IF;
 IF TG_OP='INSERT' THEN v_action:='created';
 ELSE
  v_old:=schoolnet_private.s4e1_slot_projection(OLD)-'notes'-'updatedAt';
  v_action:=CASE WHEN OLD.is_active AND NOT NEW.is_active THEN 'deactivated' WHEN NOT OLD.is_active AND NEW.is_active THEN 'reactivated' ELSE 'updated' END;
 END IF;
 INSERT INTO schoolnet_private.s4e1_slot_events(school_id,slot_id,actor_id,action,version,old_state,new_state)
 VALUES(NEW.school_id,NEW.id,auth.uid(),v_action,NEW.row_version,v_old,schoolnet_private.s4e1_slot_projection(NEW)-'notes'-'updatedAt');
 RETURN NEW;
END $f$;
CREATE TRIGGER trg_s4e1_slot_event AFTER INSERT OR UPDATE ON public.timetable_slots FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4e1_slot_record_event();
CREATE FUNCTION schoolnet_private.s4e1_slot_event_immutable()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog AS $f$
BEGIN RAISE EXCEPTION 'E1_SLOT_EVENT_IMMUTABLE' USING ERRCODE='23514'; END $f$;
CREATE TRIGGER trg_s4e1_slot_event_immutable BEFORE UPDATE OR DELETE ON schoolnet_private.s4e1_slot_events FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4e1_slot_event_immutable();
CREATE TRIGGER trg_s4e1_slot_event_no_truncate BEFORE TRUNCATE ON schoolnet_private.s4e1_slot_events FOR EACH STATEMENT EXECUTE FUNCTION schoolnet_private.s4e1_slot_event_immutable();

CREATE FUNCTION schoolnet_private.s4e1_slot_options(p_school uuid,p_year uuid,p_after uuid,p_limit integer)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE v_rows jsonb;v_next uuid;
BEGIN
 PERFORM schoolnet_private.s4e1_room_require_admin(p_school);
 IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'E1_SLOT_INVALID_INPUT' USING ERRCODE='22023'; END IF;
 WITH page AS MATERIALIZED(
  SELECT l.id,l.class_id,l.course_id,l.teacher_id,l.teacher_assignment_id,l.subject_id,c.name AS class_name,co.title AS course_title,p.full_name AS teacher_name,sub.name AS subject_name,
  row_number() OVER(ORDER BY l.id) AS rn
  FROM schoolnet_private.school_course_links l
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
 WHERE l.school_id=p_school AND l.school_year_id=p_year AND l.status='active' AND l.revoked_at IS NULL AND (p_after IS NULL OR l.id>p_after) ORDER BY l.id LIMIT p_limit+1
 )
 SELECT COALESCE(jsonb_agg(jsonb_build_object('linkId',id,'classId',class_id,'courseId',course_id,'teacherId',teacher_id,'assignmentId',teacher_assignment_id,'subjectId',subject_id,'className',class_name,'courseTitle',course_title,'teacherName',teacher_name,'subjectName',subject_name) ORDER BY id) FILTER(WHERE rn<=p_limit),'[]'::jsonb),
 CASE WHEN count(*)>p_limit THEN (array_agg(id ORDER BY id))[p_limit] ELSE NULL END INTO v_rows,v_next FROM page;
 RETURN jsonb_build_object('items',v_rows,'nextCursor',v_next);
END $f$;
CREATE FUNCTION schoolnet_private.s4e1_slot_catalog(p_school uuid,p_year uuid,p_after uuid,p_limit integer)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE v_rows jsonb;v_next uuid;
BEGIN
 PERFORM schoolnet_private.s4e1_room_require_admin(p_school);
 IF p_year IS NULL OR p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'E1_SLOT_INVALID_INPUT' USING ERRCODE='22023'; END IF;
 WITH page AS MATERIALIZED(
  SELECT t.id,schoolnet_private.s4e1_slot_projection(t)||jsonb_build_object('className',c.name,'courseTitle',co.title,'teacherName',p.full_name,'roomName',r.name) AS payload,row_number() OVER(ORDER BY t.id) AS rn
  FROM public.timetable_slots t JOIN public.classes c ON c.id=t.class_id JOIN public.courses co ON co.id=t.course_id
  JOIN public.profiles p ON p.id=t.teacher_id LEFT JOIN public.rooms r ON r.id=t.room_id AND r.school_id=t.school_id
  WHERE t.school_id=p_school AND t.school_year_id=p_year AND (p_after IS NULL OR t.id>p_after) ORDER BY t.id LIMIT p_limit+1
 )
 SELECT COALESCE(jsonb_agg(payload ORDER BY id) FILTER(WHERE rn<=p_limit),'[]'::jsonb),
 CASE WHEN count(*)>p_limit THEN (array_agg(id ORDER BY id))[p_limit] ELSE NULL END INTO v_rows,v_next FROM page;
 RETURN jsonb_build_object('items',v_rows,'nextCursor',v_next);
END $f$;

CREATE FUNCTION schoolnet_private.s4e1_slot_write(p_school uuid,p_action text,p_year uuid,p_slot uuid,p_version bigint,p_link uuid,p_room uuid,p_day integer,p_start time,p_end time,p_notes text,p_active boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE v_actor uuid;t public.timetable_slots%ROWTYPE;l schoolnet_private.school_course_links%ROWTYPE;v_constraint text;v_notes text;
BEGIN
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
END $f$;

CREATE FUNCTION public.schoolnet_school_slot_options(p_school_id uuid,p_year_id uuid,p_after uuid DEFAULT NULL,p_limit integer DEFAULT 50)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $f$ SELECT schoolnet_private.s4e1_slot_options(p_school_id,p_year_id,p_after,p_limit) $f$;
CREATE FUNCTION public.schoolnet_school_slot_catalog(p_school_id uuid,p_year_id uuid,p_after uuid DEFAULT NULL,p_limit integer DEFAULT 50)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $f$ SELECT schoolnet_private.s4e1_slot_catalog(p_school_id,p_year_id,p_after,p_limit) $f$;
CREATE FUNCTION public.schoolnet_school_slot_create(p_school_id uuid,p_year_id uuid,p_link_id uuid,p_day integer,p_starts_at time,p_ends_at time,p_room_id uuid DEFAULT NULL,p_notes text DEFAULT NULL)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $f$ SELECT schoolnet_private.s4e1_slot_write(p_school_id,'create',p_year_id,NULL,NULL,p_link_id,p_room_id,p_day,p_starts_at,p_ends_at,p_notes,NULL) $f$;
CREATE FUNCTION public.schoolnet_school_slot_update(p_school_id uuid,p_year_id uuid,p_slot_id uuid,p_expected_version bigint,p_link_id uuid,p_day integer,p_starts_at time,p_ends_at time,p_room_id uuid DEFAULT NULL,p_notes text DEFAULT NULL)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $f$ SELECT schoolnet_private.s4e1_slot_write(p_school_id,'update',p_year_id,p_slot_id,p_expected_version,p_link_id,p_room_id,p_day,p_starts_at,p_ends_at,p_notes,NULL) $f$;
CREATE FUNCTION public.schoolnet_school_slot_set_active(p_school_id uuid,p_year_id uuid,p_slot_id uuid,p_expected_version bigint,p_active boolean)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $f$ SELECT schoolnet_private.s4e1_slot_write(p_school_id,'set_active',p_year_id,p_slot_id,p_expected_version,NULL,NULL,NULL,NULL,NULL,NULL,p_active) $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4e1_slot_source(uuid,uuid,uuid),schoolnet_private.s4e1_slot_guard(),schoolnet_private.s4e1_slot_legacy_visible(uuid,uuid,uuid),
 schoolnet_private.s4e1_slot_projection(public.timetable_slots),schoolnet_private.s4e1_slot_record_event(),schoolnet_private.s4e1_slot_event_immutable(),
 schoolnet_private.s4e1_slot_options(uuid,uuid,uuid,integer),schoolnet_private.s4e1_slot_catalog(uuid,uuid,uuid,integer),
 schoolnet_private.s4e1_slot_write(uuid,text,uuid,uuid,bigint,uuid,uuid,integer,time,time,text,boolean),
 public.schoolnet_school_slot_options(uuid,uuid,uuid,integer),public.schoolnet_school_slot_catalog(uuid,uuid,uuid,integer),
 public.schoolnet_school_slot_create(uuid,uuid,uuid,integer,time,time,uuid,text),
 public.schoolnet_school_slot_update(uuid,uuid,uuid,bigint,uuid,integer,time,time,uuid,text),
 public.schoolnet_school_slot_set_active(uuid,uuid,uuid,bigint,boolean)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4e1_slot_legacy_visible(uuid,uuid,uuid),
 schoolnet_private.s4e1_slot_options(uuid,uuid,uuid,integer),schoolnet_private.s4e1_slot_catalog(uuid,uuid,uuid,integer),
 schoolnet_private.s4e1_slot_write(uuid,text,uuid,uuid,bigint,uuid,uuid,integer,time,time,text,boolean),
 public.schoolnet_school_slot_options(uuid,uuid,uuid,integer),public.schoolnet_school_slot_catalog(uuid,uuid,uuid,integer),
 public.schoolnet_school_slot_create(uuid,uuid,uuid,integer,time,time,uuid,text),
 public.schoolnet_school_slot_update(uuid,uuid,uuid,bigint,uuid,integer,time,time,uuid,text),
 public.schoolnet_school_slot_set_active(uuid,uuid,uuid,bigint,boolean) TO authenticated;
COMMIT;
