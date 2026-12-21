-- SCHOOLNET S4-E.1.7 — atomic release candidate. Not an applied migration.
-- The migration runner must supply a single transaction. No hosted data seeding.
-- Rooms, slots, conflicts, readers and durable regularization are indivisible.
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='90s';
LOCK TABLE public.rooms, public.timetable_slots IN ACCESS EXCLUSIVE MODE;
CREATE TEMP TABLE s4e1_release_before ON COMMIT DROP AS
 SELECT
  (SELECT count(*) FROM public.rooms) AS room_count,
  (SELECT md5(coalesce(string_agg(to_jsonb(r)::text, ',' ORDER BY r.id),'')) FROM public.rooms r) AS room_hash,
  (SELECT count(*) FROM public.timetable_slots) AS slot_count,
  (SELECT md5(coalesce(string_agg(to_jsonb(t)::text, ',' ORDER BY t.id),'')) FROM public.timetable_slots t) AS slot_hash;

-- S4-E.1.2 CANDIDATE ONLY. Isolated tests. Not an official migration.
-- Do not install on hosted SCHOOLNET before the complete E.1 fences and GO.
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='90s';
LOCK TABLE public.rooms, public.timetable_slots IN ACCESS EXCLUSIVE MODE;
DO $preflight$
BEGIN
 IF to_regclass('schoolnet_private.school_course_links') IS NULL
 OR to_regclass('schoolnet_private.room_code_seq') IS NULL
 OR to_regclass('schoolnet_private.s4e1_room_events') IS NOT NULL
 OR EXISTS(SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name IN ('rooms','timetable_slots') AND column_name='school_id')
 OR NOT EXISTS(SELECT 1 FROM pg_class WHERE oid='public.rooms'::regclass AND relrowsecurity)
 OR (SELECT count(*) FROM pg_policies WHERE schemaname='public' AND tablename='rooms')<>2
 OR NOT EXISTS(SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='rooms' AND policyname='rooms_admin_all' AND cmd='ALL' AND roles=ARRAY['authenticated']::name[] AND qual='is_admin()' AND with_check='is_admin()')
 OR NOT EXISTS(SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='rooms' AND policyname='rooms_select_authenticated' AND cmd='SELECT' AND roles=ARRAY['authenticated']::name[] AND qual LIKE '%school_admin%')
 OR NOT EXISTS(SELECT 1 FROM pg_index WHERE indexrelid=to_regclass('public.rooms_name_unique_ci') AND indislive AND indisunique AND indisvalid AND indpred IS NULL)
 OR NOT EXISTS(SELECT 1 FROM pg_index WHERE indexrelid=to_regclass('public.rooms_code_unique_ci') AND indislive AND indisunique AND indisvalid)
 OR NOT EXISTS(SELECT 1 FROM pg_trigger WHERE tgrelid='public.rooms'::regclass AND tgname='trg_rooms_assign_code' AND tgenabled IN('O','A'))
 OR EXISTS(SELECT 1 FROM public.timetable_slots t JOIN public.classes c ON c.id=t.class_id WHERE c.school_id IS NOT NULL OR c.learning_context='school')
 OR EXISTS(SELECT 1 FROM public.timetable_slots t JOIN schoolnet_private.school_course_links l ON l.course_id=t.course_id)
 THEN RAISE EXCEPTION 'E1_ROOM_BASELINE_MISMATCH'; END IF;
END $preflight$;

ALTER TABLE public.rooms
 ADD COLUMN school_id uuid REFERENCES public.schoolnet_schools(id) ON DELETE RESTRICT,
 ADD COLUMN row_version bigint,
 ADD CONSTRAINT s4e1_room_scope CHECK(
  (school_id IS NULL AND row_version IS NULL) OR
  (school_id IS NOT NULL AND row_version IS NOT NULL AND row_version BETWEEN 1 AND 9007199254740991 AND code IS NOT NULL)),
 ADD CONSTRAINT s4e1_room_id_school_unique UNIQUE(id,school_id);
DROP INDEX public.rooms_name_unique_ci;
CREATE UNIQUE INDEX rooms_name_unique_ci ON public.rooms(lower(btrim(name))) WHERE school_id IS NULL;
CREATE UNIQUE INDEX s4e1_room_name_school_unique ON public.rooms(school_id,lower(btrim(name))) WHERE school_id IS NOT NULL;
ALTER POLICY rooms_admin_all ON public.rooms USING(school_id IS NULL AND public.is_admin()) WITH CHECK(school_id IS NULL AND public.is_admin());
ALTER POLICY rooms_select_authenticated ON public.rooms USING(school_id IS NULL AND COALESCE((SELECT public.get_my_role())::text<>'school_admin',false));

CREATE TABLE schoolnet_private.s4e1_room_events(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 school_id uuid NOT NULL,
 room_id uuid NOT NULL,
 actor_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 action text NOT NULL CHECK(action IN('created','updated','deactivated','reactivated')),
 version bigint NOT NULL CHECK(version>0),
 old_state jsonb,
 new_state jsonb NOT NULL,
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 FOREIGN KEY(room_id,school_id) REFERENCES public.rooms(id,school_id) ON DELETE RESTRICT,
 UNIQUE(room_id,version)
);
ALTER TABLE schoolnet_private.s4e1_room_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE schoolnet_private.s4e1_room_events FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.s4e1_room_require_admin(p_school uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE v_uid uuid:=auth.uid(); v_session uuid; v_claim text:=auth.jwt()->>'session_id';
BEGIN
 IF v_uid IS NULL OR p_school IS NULL OR auth.jwt()->>'role' IS DISTINCT FROM 'authenticated'
 OR v_claim IS NULL OR v_claim !~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
 THEN RAISE EXCEPTION 'E1_ROOM_UNAVAILABLE' USING ERRCODE='42501'; END IF;
 v_session:=v_claim::uuid;
 -- Row locks also serialize against changes to the authority while writing.
 PERFORM 1 FROM auth.users u WHERE u.id=v_uid AND u.deleted_at IS NULL AND NOT u.is_anonymous
 AND (u.banned_until IS NULL OR u.banned_until<=clock_timestamp()) FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'E1_ROOM_UNAVAILABLE' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM auth.sessions s WHERE s.id=v_session AND s.user_id=v_uid AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'E1_ROOM_UNAVAILABLE' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM public.profiles p WHERE p.id=v_uid AND p.role::text='school_admin' FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'E1_ROOM_UNAVAILABLE' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM public.schoolnet_schools s WHERE s.id=p_school AND s.status='active' FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'E1_ROOM_UNAVAILABLE' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM public.schoolnet_school_memberships m WHERE m.school_id=p_school AND m.user_id=v_uid
 AND m.member_role='school_admin' AND m.status='active' AND m.revoked_at IS NULL FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'E1_ROOM_UNAVAILABLE' USING ERRCODE='42501'; END IF;
 RETURN v_uid;
END $f$;

CREATE FUNCTION schoolnet_private.s4e1_room_guard()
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
  PERFORM schoolnet_private.s4e1_room_require_admin(NEW.school_id);
  IF NEW.name IS NULL OR char_length(btrim(NEW.name)) NOT BETWEEN 1 AND 120
    OR (NEW.capacity IS NOT NULL AND NEW.capacity<=0)
    OR (NEW.notes IS NOT NULL AND char_length(NEW.notes)>1000)
  THEN RAISE EXCEPTION 'E1_ROOM_INVALID_INPUT' USING ERRCODE='22023'; END IF;
 END IF;
 RETURN NEW;
END $f$;
CREATE TRIGGER trg_s4e1_room_guard BEFORE INSERT OR UPDATE OR DELETE ON public.rooms
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4e1_room_guard();

-- Temporary guard: room stage is not an independently deployable V2 feature.
-- Slot stage will replace this with the complete legacy/V2 scope validator.
CREATE FUNCTION schoolnet_private.s4e1_room_legacy_slot_fence()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $f$
BEGIN
 IF EXISTS(SELECT 1 FROM public.classes c WHERE c.id=NEW.class_id AND (c.school_id IS NOT NULL OR c.learning_context='school'))
 OR EXISTS(SELECT 1 FROM schoolnet_private.school_course_links l WHERE l.course_id=NEW.course_id)
 THEN RAISE EXCEPTION 'E1_SLOT_SCOPE_UNAVAILABLE' USING ERRCODE='42501'; END IF;
 IF NEW.room_id IS NOT NULL THEN
  PERFORM 1 FROM public.rooms r WHERE r.id=NEW.room_id AND r.school_id IS NULL FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'E1_SLOT_SCOPE_UNAVAILABLE' USING ERRCODE='42501'; END IF;
 END IF;
 RETURN NEW;
END $f$;
CREATE TRIGGER trg_s4e1_room_legacy_slot_fence BEFORE INSERT OR UPDATE ON public.timetable_slots
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4e1_room_legacy_slot_fence();

CREATE FUNCTION schoolnet_private.s4e1_room_projection(r public.rooms)
RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path=pg_catalog AS $f$
 SELECT jsonb_build_object('id',r.id,'schoolId',r.school_id,'code',r.code,'name',r.name,
 'capacity',r.capacity,'notes',r.notes,'isActive',r.is_active,'version',r.row_version,
 'updatedAt',r.updated_at);
$f$;
CREATE FUNCTION schoolnet_private.s4e1_room_record_event()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE v_old jsonb; v_action text; v_actor uuid:=auth.uid();
BEGIN
 IF NEW.school_id IS NULL THEN RETURN NEW; END IF;
 IF TG_OP='INSERT' THEN v_action:='created';
 ELSE
  v_old:=jsonb_build_object('name',OLD.name,'capacity',OLD.capacity,'active',OLD.is_active,'version',OLD.row_version);
  v_action:=CASE WHEN OLD.is_active AND NOT NEW.is_active THEN 'deactivated'
    WHEN NOT OLD.is_active AND NEW.is_active THEN 'reactivated' ELSE 'updated' END;
 END IF;
 INSERT INTO schoolnet_private.s4e1_room_events(school_id,room_id,actor_id,action,version,old_state,new_state)
 VALUES(NEW.school_id,NEW.id,v_actor,v_action,NEW.row_version,v_old,
 jsonb_build_object('name',NEW.name,'capacity',NEW.capacity,'active',NEW.is_active,'version',NEW.row_version));
 RETURN NEW;
END $f$;
CREATE TRIGGER trg_s4e1_room_record_event AFTER INSERT OR UPDATE ON public.rooms
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4e1_room_record_event();

CREATE FUNCTION schoolnet_private.s4e1_room_event_immutable()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog AS $f$
BEGIN RAISE EXCEPTION 'E1_ROOM_EVENT_IMMUTABLE' USING ERRCODE='23514'; END $f$;
CREATE TRIGGER trg_s4e1_room_event_immutable BEFORE UPDATE OR DELETE ON schoolnet_private.s4e1_room_events
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4e1_room_event_immutable();
CREATE TRIGGER trg_s4e1_room_event_no_truncate BEFORE TRUNCATE ON schoolnet_private.s4e1_room_events
 FOR EACH STATEMENT EXECUTE FUNCTION schoolnet_private.s4e1_room_event_immutable();

CREATE FUNCTION schoolnet_private.s4e1_room_catalog(p_school uuid,p_after uuid,p_limit integer)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE v_rows jsonb; v_next uuid;
BEGIN
 PERFORM schoolnet_private.s4e1_room_require_admin(p_school);
 IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'E1_ROOM_INVALID_INPUT' USING ERRCODE='22023'; END IF;
 WITH page AS MATERIALIZED(
  SELECT r.*,row_number() OVER(ORDER BY r.id) AS rn FROM public.rooms r
  WHERE r.school_id=p_school AND (p_after IS NULL OR r.id>p_after)
  ORDER BY r.id LIMIT p_limit+1
 )
 SELECT COALESCE(jsonb_agg(jsonb_build_object('id',id,'schoolId',school_id,'code',code,'name',name,
 'capacity',capacity,'notes',notes,'isActive',is_active,'version',row_version,'updatedAt',updated_at) ORDER BY id) FILTER(WHERE rn<=p_limit),'[]'::jsonb),
 CASE WHEN count(*)>p_limit THEN (array_agg(id ORDER BY id))[p_limit] ELSE NULL END
 INTO v_rows,v_next FROM page;
 RETURN jsonb_build_object('items',v_rows,'nextCursor',v_next);
END $f$;

CREATE FUNCTION schoolnet_private.s4e1_room_write(p_school uuid,p_action text,p_room uuid,p_version bigint,p_name text,p_capacity integer,p_notes text,p_active boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE r public.rooms%ROWTYPE; v_name text; v_notes text; v_constraint text;
BEGIN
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

CREATE FUNCTION public.schoolnet_school_room_catalog(p_school_id uuid,p_after uuid DEFAULT NULL,p_limit integer DEFAULT 50)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4e1_room_catalog(p_school_id,p_after,p_limit)
$f$;
CREATE FUNCTION public.schoolnet_school_room_create(p_school_id uuid,p_name text,p_capacity integer DEFAULT NULL,p_notes text DEFAULT NULL)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4e1_room_write(p_school_id,'create',NULL,NULL,p_name,p_capacity,p_notes,NULL)
$f$;
CREATE FUNCTION public.schoolnet_school_room_update(p_school_id uuid,p_room_id uuid,p_expected_version bigint,p_name text,p_capacity integer DEFAULT NULL,p_notes text DEFAULT NULL)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4e1_room_write(p_school_id,'update',p_room_id,p_expected_version,p_name,p_capacity,p_notes,NULL)
$f$;
CREATE FUNCTION public.schoolnet_school_room_set_active(p_school_id uuid,p_room_id uuid,p_expected_version bigint,p_active boolean)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4e1_room_write(p_school_id,'set_active',p_room_id,p_expected_version,NULL,NULL,NULL,p_active)
$f$;

REVOKE ALL ON FUNCTION schoolnet_private.s4e1_room_require_admin(uuid),schoolnet_private.s4e1_room_guard(),
 schoolnet_private.s4e1_room_legacy_slot_fence(),schoolnet_private.s4e1_room_projection(public.rooms),
 schoolnet_private.s4e1_room_record_event(),schoolnet_private.s4e1_room_event_immutable(),
 schoolnet_private.s4e1_room_catalog(uuid,uuid,integer),
 schoolnet_private.s4e1_room_write(uuid,text,uuid,bigint,text,integer,text,boolean),
 public.schoolnet_school_room_catalog(uuid,uuid,integer),public.schoolnet_school_room_create(uuid,text,integer,text),
 public.schoolnet_school_room_update(uuid,uuid,bigint,text,integer,text),public.schoolnet_school_room_set_active(uuid,uuid,bigint,boolean)
 FROM PUBLIC,anon,authenticated,service_role;
-- Candidate test grants. The final combined E.1 install will revoke these before commit.
GRANT EXECUTE ON FUNCTION schoolnet_private.s4e1_room_catalog(uuid,uuid,integer),
 schoolnet_private.s4e1_room_write(uuid,text,uuid,bigint,text,integer,text,boolean),
 public.schoolnet_school_room_catalog(uuid,uuid,integer),public.schoolnet_school_room_create(uuid,text,integer,text),
 public.schoolnet_school_room_update(uuid,uuid,bigint,text,integer,text),public.schoolnet_school_room_set_active(uuid,uuid,bigint,boolean)
 TO authenticated;

-- S4-E.1.3 CANDIDATE ONLY. Requires E.1.2. Do not execute on hosted SCHOOLNET.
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

-- S4-E.1.4 CANDIDATE ONLY. After E.1.2 and E.1.3.
-- Atomic cutover requires the legacy client adapter. Never run on hosted alone.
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

-- S4-E.1.6-A CANDIDATE ONLY. Read paths, after E.1.2-4, no hosted GO.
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

-- S4-E.1.6-C CANDIDATE ONLY. After rooms, slots, conflicts, readers.
-- Durable pedagogical invalidation. No hosted install. No migration history.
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


-- Verify legacy rows survived unchanged, including all original metadata.
DO $release_verify$
BEGIN
 IF EXISTS (
  SELECT 1 FROM pg_temp.s4e1_release_before b WHERE
   b.room_count<>(SELECT count(*) FROM public.rooms)
   OR b.room_hash<>(SELECT md5(coalesce(string_agg((to_jsonb(r)-'school_id'-'row_version')::text, ',' ORDER BY r.id),'')) FROM public.rooms r)
   OR b.slot_count<>(SELECT count(*) FROM public.timetable_slots)
   OR b.slot_hash<>(SELECT md5(coalesce(string_agg((to_jsonb(t)-'school_id'-'school_course_link_id'-'teacher_assignment_id'-'row_version'-'authority_stamp')::text, ',' ORDER BY t.id),'')) FROM public.timetable_slots t)
 ) OR EXISTS(SELECT FROM public.rooms WHERE school_id IS NOT NULL)
   OR EXISTS(SELECT FROM public.timetable_slots WHERE school_id IS NOT NULL)
   OR EXISTS(SELECT FROM schoolnet_private.s4e1_room_events)
   OR EXISTS(SELECT FROM schoolnet_private.s4e1_slot_events)
   OR EXISTS(SELECT FROM schoolnet_private.s4e1_authority_events)
 THEN RAISE EXCEPTION 'E1_RELEASE_LEGACY_DATA_CHANGED';
 END IF;
END $release_verify$;
NOTIFY pgrst, 'reload schema';
