-- S4-E.1.6-C CANDIDATE ONLY. After rooms, slots, conflicts, readers.
-- Durable pedagogical invalidation. No hosted install. No migration history.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='90s';
LOCK TABLE public.timetable_slots IN ACCESS EXCLUSIVE MODE;
DO $preflight$
BEGIN
 IF to_regprocedure('schoolnet_private.s4e1_reader_timetable(uuid,uuid,integer)') IS NULL
 OR to_regclass('schoolnet_private.s4e1_authority_events') IS NOT NULL
 OR EXISTS(SELECT 1 FROM public.timetable_slots WHERE school_id IS NOT NULL)
 THEN RAISE EXCEPTION 'E1_REGULARIZATION_BASELINE_MISMATCH'; END IF;
END $preflight$;
-- Append-only source events, not updates to slot rows. Existing source row locks
-- serialize booking vs authority change without reverse locking of reservations.
CREATE TABLE schoolnet_private.s4e1_authority_events(
 event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 kind text NOT NULL CHECK(kind IN('school','assignment','link','membership','class','course','subject','year','teacher')),
 object_id uuid NOT NULL,
 scope_id uuid NOT NULL,
 created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE INDEX s4e1_authority_event_key ON schoolnet_private.s4e1_authority_events(kind,object_id,scope_id,event_id DESC);
ALTER TABLE schoolnet_private.s4e1_authority_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE schoolnet_private.s4e1_authority_events FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON SEQUENCE schoolnet_private.s4e1_authority_events_event_id_seq FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER trg_s4e1_authority_events_immutable BEFORE UPDATE OR DELETE ON schoolnet_private.s4e1_authority_events
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4e1_slot_event_immutable();
CREATE TRIGGER trg_s4e1_authority_events_no_truncate BEFORE TRUNCATE ON schoolnet_private.s4e1_authority_events
 FOR EACH STATEMENT EXECUTE FUNCTION schoolnet_private.s4e1_slot_event_immutable();

CREATE FUNCTION schoolnet_private.s4e1_authority_changed()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE v_old jsonb:=to_jsonb(OLD);v_new jsonb;v_kind text:=TG_ARGV[0];v_changed boolean:=false;
 v_old_key uuid;v_new_key uuid;v_old_scope uuid;v_new_scope uuid;
 v_zero constant uuid:='00000000-0000-0000-0000-000000000000';
BEGIN
 IF TG_OP='UPDATE' THEN
  v_new:=to_jsonb(NEW);
  FOR i IN 1..TG_NARGS-1 LOOP
   IF v_old->TG_ARGV[i] IS DISTINCT FROM v_new->TG_ARGV[i] THEN v_changed:=true; EXIT; END IF;
  END LOOP;
  IF NOT v_changed THEN RETURN NEW; END IF;
 END IF;
 IF v_kind='membership' THEN
  IF v_old->>'member_role'='teacher' THEN v_old_key:=(v_old->>'user_id')::uuid;v_old_scope:=(v_old->>'school_id')::uuid; END IF;
  IF v_new->>'member_role'='teacher' THEN v_new_key:=(v_new->>'user_id')::uuid;v_new_scope:=(v_new->>'school_id')::uuid; END IF;
 ELSIF v_kind='teacher' THEN
  IF v_old->>'role'='teacher' THEN v_old_key:=(v_old->>'id')::uuid;v_old_scope:=v_zero; END IF;
  IF v_new->>'role'='teacher' THEN v_new_key:=(v_new->>'id')::uuid;v_new_scope:=v_zero; END IF;
 ELSE
  v_old_key:=(v_old->>'id')::uuid;v_old_scope:=v_zero;
  v_new_key:=(v_new->>'id')::uuid;v_new_scope:=v_zero;
 END IF;
 IF v_old_key IS NOT NULL THEN
  INSERT INTO schoolnet_private.s4e1_authority_events(kind,object_id,scope_id) VALUES(v_kind,v_old_key,v_old_scope);
 END IF;
 IF v_new_key IS NOT NULL AND (v_new_key,v_new_scope) IS DISTINCT FROM (v_old_key,v_old_scope) THEN
  INSERT INTO schoolnet_private.s4e1_authority_events(kind,object_id,scope_id) VALUES(v_kind,v_new_key,v_new_scope);
 END IF;
 IF TG_OP='DELETE' THEN RETURN OLD; END IF;
 RETURN NEW;
END $f$;

CREATE TRIGGER trg_s4e1_epoch_school AFTER UPDATE OF id,status OR DELETE ON public.schoolnet_schools
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4e1_authority_changed('school','id','status');
CREATE TRIGGER trg_s4e1_epoch_assignment AFTER UPDATE OF id,school_id,school_year_id,class_id,teacher_id,subject_id,status,revoked_at OR DELETE ON public.schoolnet_school_teacher_subject_assignments
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4e1_authority_changed('assignment','id','school_id','school_year_id','class_id','teacher_id','subject_id','status','revoked_at');
CREATE TRIGGER trg_s4e1_epoch_link AFTER UPDATE OF id,school_id,school_year_id,class_id,course_id,teacher_assignment_id,teacher_id,subject_id,status,revoked_at OR DELETE ON schoolnet_private.school_course_links
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4e1_authority_changed('link','id','school_id','school_year_id','class_id','course_id','teacher_assignment_id','teacher_id','subject_id','status','revoked_at');
CREATE TRIGGER trg_s4e1_epoch_membership AFTER UPDATE OF id,school_id,user_id,member_role,status,revoked_at OR DELETE ON public.schoolnet_school_memberships
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4e1_authority_changed('membership','id','school_id','user_id','member_role','status','revoked_at');
CREATE TRIGGER trg_s4e1_epoch_class AFTER UPDATE OF id,school_id,school_year_id,learning_context OR DELETE ON public.classes
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4e1_authority_changed('class','id','school_id','school_year_id','learning_context');
CREATE TRIGGER trg_s4e1_epoch_course AFTER UPDATE OF id,class_id,status OR DELETE ON public.courses
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4e1_authority_changed('course','id','class_id','status');
CREATE TRIGGER trg_s4e1_epoch_subject AFTER UPDATE OF id,school_id,is_active OR DELETE ON public.academic_subjects
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4e1_authority_changed('subject','id','school_id','is_active');
CREATE TRIGGER trg_s4e1_epoch_year AFTER UPDATE OF id,is_current,starts_on,ends_on OR DELETE ON public.school_years
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4e1_authority_changed('year','id','is_current','starts_on','ends_on');
CREATE TRIGGER trg_s4e1_epoch_teacher AFTER UPDATE OF id,role OR DELETE ON public.profiles
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4e1_authority_changed('teacher','id','role');

-- Browser roles must not bypass row triggers using TRUNCATE. Trusted
-- maintenance (owner/service processes) is outside application authorization.
REVOKE TRUNCATE ON public.schoolnet_schools,public.schoolnet_school_teacher_subject_assignments,schoolnet_private.school_course_links,public.schoolnet_school_memberships,public.classes,public.courses,public.academic_subjects,public.school_years,public.profiles FROM PUBLIC,anon,authenticated;
DO $acl$
BEGIN
 IF EXISTS(SELECT 1 FROM unnest(ARRAY['anon','authenticated']) r(role_name)
 CROSS JOIN unnest(ARRAY['public.schoolnet_schools','public.schoolnet_school_teacher_subject_assignments','schoolnet_private.school_course_links','public.schoolnet_school_memberships','public.classes','public.courses','public.academic_subjects','public.school_years','public.profiles']) t(table_name)
 WHERE has_table_privilege(r.role_name,t.table_name,'TRUNCATE'))
 THEN RAISE EXCEPTION 'E1_REGULARIZATION_ACL_MISMATCH'; END IF;
END $acl$;
ALTER TABLE public.timetable_slots ADD COLUMN authority_stamp jsonb;
ALTER TABLE public.timetable_slots ADD CONSTRAINT s4e1_slot_authority_stamp CHECK(
 (school_id IS NULL AND authority_stamp IS NULL) OR
 (school_id IS NOT NULL AND authority_stamp IS NOT NULL AND jsonb_typeof(authority_stamp)='object')
);
-- Use source identifiers and their latest committed event IDs. No identity,
-- names, or secret metadata are exposed by the stamp. Deletes/reinserts retain
-- the old generation. Explicitly changing assignment/link/etc. also invalidates.
CREATE FUNCTION schoolnet_private.s4e1_slot_stamp(t public.timetable_slots)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $f$
 SELECT jsonb_object_agg(k.kind,COALESCE((SELECT max(e.event_id)
   FROM schoolnet_private.s4e1_authority_events e
   WHERE e.kind=k.kind AND e.object_id=k.object_id AND e.scope_id=k.scope_id),0))
 FROM (VALUES
  ('school',t.school_id,'00000000-0000-0000-0000-000000000000'::uuid),
  ('assignment',t.teacher_assignment_id,'00000000-0000-0000-0000-000000000000'::uuid),
  ('link',t.school_course_link_id,'00000000-0000-0000-0000-000000000000'::uuid),
  ('membership',t.teacher_id,t.school_id),
  ('class',t.class_id,'00000000-0000-0000-0000-000000000000'::uuid),
  ('course',t.course_id,'00000000-0000-0000-0000-000000000000'::uuid),
  ('subject',(SELECT l.subject_id FROM schoolnet_private.school_course_links l WHERE l.id=t.school_course_link_id),'00000000-0000-0000-0000-000000000000'::uuid),
  ('year',t.school_year_id,'00000000-0000-0000-0000-000000000000'::uuid),
  ('teacher',t.teacher_id,'00000000-0000-0000-0000-000000000000'::uuid)
 ) k(kind,object_id,scope_id)
$f$;
CREATE FUNCTION schoolnet_private.s4e1_slot_stamp_current(t public.timetable_slots)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $f$
 SELECT t.authority_stamp IS NOT NULL AND t.authority_stamp IS NOT DISTINCT FROM schoolnet_private.s4e1_slot_stamp(t)
$f$;
CREATE FUNCTION schoolnet_private.s4e1_slot_require_regular(t public.timetable_slots)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE l schoolnet_private.school_course_links%ROWTYPE;
BEGIN
 l:=schoolnet_private.s4e1_slot_source(t.school_id,t.school_year_id,t.school_course_link_id);
 IF (t.class_id,t.course_id,t.teacher_id,t.teacher_assignment_id) IS DISTINCT FROM (l.class_id,l.course_id,l.teacher_id,l.teacher_assignment_id)
 OR NOT schoolnet_private.s4e1_slot_stamp_current(t)
 THEN RAISE EXCEPTION 'E1_SLOT_REGULARIZATION_REQUIRED' USING ERRCODE='23514'; END IF;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4e1_authority_changed(),schoolnet_private.s4e1_slot_stamp(public.timetable_slots),
 schoolnet_private.s4e1_slot_stamp_current(public.timetable_slots),schoolnet_private.s4e1_slot_require_regular(public.timetable_slots)
 FROM PUBLIC,anon,authenticated,service_role;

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
  IF NEW.authority_stamp IS NOT NULL THEN RAISE EXCEPTION 'E1_SLOT_SCOPE_UNAVAILABLE' USING ERRCODE='42501'; END IF;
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
  THEN NEW.authority_stamp:=OLD.authority_stamp; RETURN NEW; END IF;
  IF OLD.is_active AND NEW.is_active THEN PERFORM schoolnet_private.s4e1_slot_require_regular(OLD); END IF;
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
 IF NEW.is_active THEN
  NEW.authority_stamp:=schoolnet_private.s4e1_slot_stamp(NEW);
 ELSE
  NEW.authority_stamp:=OLD.authority_stamp;
 END IF;
 RETURN NEW;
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
  -- Covers no-op commands as well as ordinary updates; release remains possible.
  IF t.is_active AND NOT (p_action='set_active' AND p_active=false) THEN
   PERFORM schoolnet_private.s4e1_slot_require_regular(t);
  END IF;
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
) AND (t.room_id IS NULL OR COALESCE(r.is_active,false)) AND (NOT t.is_active OR schoolnet_private.s4e1_slot_stamp_current(t))) AS payload,row_number() OVER(ORDER BY t.id) AS rn
  FROM public.timetable_slots t JOIN public.classes c ON c.id=t.class_id JOIN public.courses co ON co.id=t.course_id
  JOIN public.profiles p ON p.id=t.teacher_id LEFT JOIN public.rooms r ON r.id=t.room_id AND r.school_id=t.school_id
  WHERE t.school_id=p_school AND t.school_year_id=p_year AND (p_after IS NULL OR t.id>p_after) ORDER BY t.id LIMIT p_limit+1
 )
 SELECT COALESCE(jsonb_agg(payload ORDER BY id) FILTER(WHERE rn<=p_limit),'[]'::jsonb),
 CASE WHEN count(*)>p_limit THEN (array_agg(id ORDER BY id))[p_limit] ELSE NULL END INTO v_rows,v_next FROM page;
 RETURN jsonb_build_object('items',v_rows,'nextCursor',v_next);
END $f$;

CREATE OR REPLACE FUNCTION schoolnet_private.s4e1_reader_timetable(p_student uuid,p_after uuid,p_limit integer)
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
 AND schoolnet_private.s4e1_slot_stamp_current(t)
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

COMMIT;
