-- S4-E.1.2 CANDIDATE ONLY. Isolated tests. Not an official migration.
-- Do not install on hosted SCHOOLNET before the complete E.1 fences and GO.
BEGIN;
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
COMMIT;
