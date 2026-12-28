-- S4-E.2-C candidate: private admission ledger, fail-closed room retirement,
-- scoped in-app notifications. Requires A+B. Scheduler is a separate gated candidate.
BEGIN;
ALTER TABLE schoolnet_private.s4e2_live_sessions ADD COLUMN room_generation integer NOT NULL DEFAULT 1 CHECK(room_generation BETWEEN 1 AND 1000000);
CREATE TABLE schoolnet_private.s4e2_live_admissions (
 session_id uuid NOT NULL REFERENCES schoolnet_private.s4e2_live_sessions(id),
 generation integer NOT NULL CHECK(generation>0),
 auth_session_id uuid NOT NULL,
 user_id uuid NOT NULL,
 member_role text NOT NULL CHECK(member_role IN('teacher','student')),
 valid_until timestamptz NOT NULL,
 PRIMARY KEY(session_id,generation,auth_session_id)
);
CREATE INDEX s4e2_admissions_active ON schoolnet_private.s4e2_live_admissions(valid_until,session_id,generation);
CREATE TABLE schoolnet_private.s4e2_live_retired_rooms (
 session_id uuid NOT NULL REFERENCES schoolnet_private.s4e2_live_sessions(id),
 generation integer NOT NULL CHECK(generation>0),
 retired_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 previous_started_at timestamptz,
 claim_id uuid,
 lease_until timestamptz,
 attempts integer NOT NULL DEFAULT 0,
 next_attempt_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 provider_absent_at timestamptz,
 closed_at timestamptz,
 PRIMARY KEY(session_id,generation)
);
CREATE INDEX s4e2_retired_pending ON schoolnet_private.s4e2_live_retired_rooms(next_attempt_at,retired_at) WHERE closed_at IS NULL;
CREATE TABLE schoolnet_private.s4e2_live_worker_state (
 singleton boolean PRIMARY KEY DEFAULT true CHECK(singleton),
 last_ok_at timestamptz
);
INSERT INTO schoolnet_private.s4e2_live_worker_state(singleton) VALUES(true);
ALTER TABLE schoolnet_private.s4e2_live_admissions ENABLE ROW LEVEL SECURITY;
ALTER TABLE schoolnet_private.s4e2_live_retired_rooms ENABLE ROW LEVEL SECURITY;
ALTER TABLE schoolnet_private.s4e2_live_worker_state ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON schoolnet_private.s4e2_live_admissions,schoolnet_private.s4e2_live_retired_rooms,schoolnet_private.s4e2_live_worker_state FROM PUBLIC,anon,authenticated,service_role;

-- An admission is linked to the real auth session. A provider identity is the auth-session UUID.
-- Re-evaluate source authority, account and placement rather than trusting a cached profile/JWT.
CREATE FUNCTION schoolnet_private.s4e2_admission_still_valid(p_session uuid,p_generation integer,p_auth uuid,p_user uuid,p_role text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $f$
 SELECT EXISTS(
 SELECT 1 FROM schoolnet_private.s4e2_live_sessions s
 JOIN schoolnet_private.s4e2_live_current_sources l ON (l.id,l.school_id,l.school_year_id,l.class_id,l.course_id,l.teacher_id,l.teacher_assignment_id)
 =(s.school_course_link_id,s.school_id,s.school_year_id,s.class_id,s.course_id,s.teacher_id,s.teacher_assignment_id)
 JOIN auth.sessions a ON a.id=p_auth AND a.user_id=p_user AND (a.not_after IS NULL OR a.not_after>statement_timestamp())
 JOIN auth.users u ON u.id=p_user AND u.deleted_at IS NULL AND NOT u.is_anonymous AND (u.banned_until IS NULL OR u.banned_until<=statement_timestamp())
 JOIN public.profiles p ON p.id=p_user AND p.role::text=p_role
 WHERE s.id=p_session AND s.room_generation=p_generation AND s.cancelled_at IS NULL AND s.ends_at>statement_timestamp()
 AND ((p_role='teacher' AND s.teacher_id=p_user) OR (p_role='student' AND EXISTS(
  SELECT 1 FROM schoolnet_private.s4e1_student_current(p_user) x WHERE (x.school_id,x.year_id,x.class_id)=(s.school_id,s.school_year_id,s.class_id))))
 )
$f$;

CREATE FUNCTION public.schoolnet_school_live_admit(p_id uuid,p_generation integer DEFAULT NULL,p_expires_at timestamptz DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE v_auth jsonb;v_role text;v_sid uuid;v_uid uuid:=auth.uid();v_row schoolnet_private.s4e2_live_sessions%ROWTYPE;
 v_until timestamptz;v_record schoolnet_private.s4e2_live_admissions%ROWTYPE;
BEGIN
 -- This existing RPC checks the actual authenticated session and the exact school authority.
 v_auth:=public.schoolnet_school_live_authorize(p_id,false);
 v_role:=CASE WHEN (v_auth->>'isTeacher')::boolean THEN 'teacher' ELSE 'student' END;
 v_sid:=(auth.jwt()->>'session_id')::uuid;
 IF NOT EXISTS(SELECT 1 FROM schoolnet_private.s4e2_live_worker_state WHERE singleton AND last_ok_at>clock_timestamp()-interval '2 minutes')
 THEN RAISE EXCEPTION 'E2_LIVE_WORKER_UNAVAILABLE' USING ERRCODE='P0001'; END IF;
 SELECT * INTO v_row FROM schoolnet_private.s4e2_live_sessions WHERE id=p_id FOR UPDATE;
 IF NOT FOUND OR v_row.cancelled_at IS NOT NULL OR v_row.ends_at<=clock_timestamp()
 OR NOT schoolnet_private.s4e2_admission_still_valid(p_id,v_row.room_generation,v_sid,v_uid,v_role)
 THEN RAISE EXCEPTION 'E2_LIVE_UNAVAILABLE' USING ERRCODE='42501'; END IF;
 IF EXISTS(SELECT 1 FROM schoolnet_private.s4e2_live_retired_rooms r WHERE r.session_id=p_id AND r.closed_at IS NULL)
 THEN RAISE EXCEPTION 'E2_LIVE_ROOM_RECONCILING' USING ERRCODE='P0001'; END IF;
 IF p_generation IS NULL AND p_expires_at IS NULL THEN
  -- Provider-enforced hard expiry is a fallback if the worker or network fails.
  v_until:=least(v_row.ends_at,date_trunc('second',clock_timestamp())+interval '10 minutes');
  IF v_until<=clock_timestamp() THEN RAISE EXCEPTION 'E2_LIVE_TIME_WINDOW' USING ERRCODE='22023'; END IF;
  INSERT INTO schoolnet_private.s4e2_live_admissions(session_id,generation,auth_session_id,user_id,member_role,valid_until)
   VALUES(p_id,v_row.room_generation,v_sid,v_uid,v_role,v_until)
   ON CONFLICT(session_id,generation,auth_session_id) DO UPDATE
    SET valid_until=greatest(schoolnet_private.s4e2_live_admissions.valid_until,excluded.valid_until)
    WHERE schoolnet_private.s4e2_live_admissions.user_id=excluded.user_id AND schoolnet_private.s4e2_live_admissions.member_role=excluded.member_role
   RETURNING * INTO v_record;
  IF NOT FOUND THEN RAISE EXCEPTION 'E2_LIVE_UNAVAILABLE' USING ERRCODE='42501'; END IF;
 ELSE
  IF p_generation IS DISTINCT FROM v_row.room_generation OR p_expires_at IS NULL OR p_expires_at<=clock_timestamp()
  THEN RAISE EXCEPTION 'E2_LIVE_ROOM_RECONCILING' USING ERRCODE='P0001'; END IF;
  SELECT * INTO v_record FROM schoolnet_private.s4e2_live_admissions a WHERE a.session_id=p_id AND a.generation=p_generation
   AND a.auth_session_id=v_sid AND a.user_id=v_uid AND a.member_role=v_role AND a.valid_until>=p_expires_at;
  IF NOT FOUND THEN RAISE EXCEPTION 'E2_LIVE_UNAVAILABLE' USING ERRCODE='42501'; END IF;
  v_until:=p_expires_at;
  v_auth:=public.schoolnet_school_live_authorize(p_id,v_role='teacher');
 END IF;
 RETURN v_auth||jsonb_build_object('providerUserId',v_sid,'generation',v_row.room_generation,'expiresAt',v_until,'reservedAt',clock_timestamp());
END $f$;

CREATE FUNCTION public.schoolnet_school_live_check(p_id uuid,p_generation integer)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE v_auth jsonb:=public.schoolnet_school_live_authorize(p_id,false);
BEGIN
 RETURN v_auth->>'status'='live' AND EXISTS(
  SELECT 1 FROM schoolnet_private.s4e2_live_sessions s WHERE s.id=p_id AND s.room_generation=p_generation AND s.cancelled_at IS NULL
  AND NOT EXISTS(SELECT 1 FROM schoolnet_private.s4e2_live_retired_rooms r WHERE r.session_id=s.id AND r.closed_at IS NULL))
  AND EXISTS(SELECT 1 FROM schoolnet_private.s4e2_live_worker_state WHERE singleton AND last_ok_at>clock_timestamp()-interval '2 minutes');
END $f$;

-- No external IO in a transaction. Rotate first, durably queue the old room, then claim work.
-- Retiring on a single revoked credential deliberately disconnects the old room for everyone.
-- The remaining authorized users can rejoin the same lesson in a never-reused room.
CREATE FUNCTION public.schoolnet_school_live_reconcile_claim(p_limit integer DEFAULT 10)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE v_session schoolnet_private.s4e2_live_sessions%ROWTYPE;v_result jsonb;v_now timestamptz:=clock_timestamp();
BEGIN
 IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 10 THEN RAISE EXCEPTION 'E2_LIVE_INVALID_INPUT' USING ERRCODE='22023'; END IF;
 FOR v_session IN SELECT s.* FROM schoolnet_private.s4e2_live_sessions s
  WHERE EXISTS(SELECT 1 FROM schoolnet_private.s4e2_live_admissions a
    WHERE a.session_id=s.id AND a.generation=s.room_generation AND (s.cancelled_at IS NOT NULL OR
     (a.valid_until>v_now AND NOT schoolnet_private.s4e2_admission_still_valid(s.id,s.room_generation,a.auth_session_id,a.user_id,a.member_role))))
  ORDER BY s.id LIMIT p_limit FOR UPDATE OF s SKIP LOCKED
 LOOP
  INSERT INTO schoolnet_private.s4e2_live_retired_rooms(session_id,generation,previous_started_at,retired_at,next_attempt_at)
    VALUES(v_session.id,v_session.room_generation,v_session.started_at,v_now,v_now) ON CONFLICT DO NOTHING;
  UPDATE schoolnet_private.s4e2_live_sessions SET room_generation=room_generation+1,started_at=NULL WHERE id=v_session.id;
 END LOOP;
 WITH picked AS (
  SELECT r.session_id,r.generation FROM schoolnet_private.s4e2_live_retired_rooms r
   WHERE r.closed_at IS NULL AND r.next_attempt_at<=v_now AND (r.lease_until IS NULL OR r.lease_until<=v_now)
   ORDER BY r.next_attempt_at,r.retired_at,r.session_id LIMIT p_limit FOR UPDATE SKIP LOCKED
 ), claimed AS (
  UPDATE schoolnet_private.s4e2_live_retired_rooms r SET claim_id=gen_random_uuid(),lease_until=v_now+interval '2 minutes',attempts=attempts+1
   FROM picked p WHERE (r.session_id,r.generation)=(p.session_id,p.generation)
   RETURNING r.*
 )
 SELECT coalesce(jsonb_agg(jsonb_build_object('sessionId',r.session_id,'generation',r.generation,'claimId',r.claim_id,
  'userIds',coalesce((SELECT jsonb_agg(a.auth_session_id ORDER BY a.auth_session_id)
    FROM schoolnet_private.s4e2_live_admissions a WHERE a.session_id=r.session_id AND a.generation=r.generation),'[]'::jsonb)) ORDER BY r.retired_at),'[]'::jsonb)
 INTO v_result FROM claimed r;
 RETURN v_result;
END $f$;

-- Never call a failed/unknown provider response "closed". Require a second absence
-- observation >=60s after retirement to cover a provider request already in flight.
CREATE FUNCTION public.schoolnet_school_live_reconcile_result(p_session uuid,p_generation integer,p_claim uuid,p_absent boolean)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE v_row schoolnet_private.s4e2_live_retired_rooms%ROWTYPE;v_now timestamptz:=clock_timestamp();
BEGIN
 IF p_absent IS NULL THEN RAISE EXCEPTION 'E2_LIVE_INVALID_INPUT' USING ERRCODE='22023'; END IF;
 SELECT * INTO v_row FROM schoolnet_private.s4e2_live_retired_rooms
 WHERE session_id=p_session AND generation=p_generation AND claim_id=p_claim AND lease_until>v_now AND closed_at IS NULL FOR UPDATE;
 IF NOT FOUND THEN RETURN false; END IF;
 UPDATE schoolnet_private.s4e2_live_retired_rooms SET
  provider_absent_at=CASE WHEN p_absent THEN coalesce(provider_absent_at,v_now) ELSE NULL END,
  closed_at=CASE WHEN p_absent AND v_row.provider_absent_at IS NOT NULL AND v_now>=v_row.retired_at+interval '60 seconds'
   THEN v_now ELSE NULL END,
  claim_id=NULL,lease_until=NULL,next_attempt_at=v_now+interval '30 seconds'
 WHERE session_id=p_session AND generation=p_generation;
 RETURN true;
END $f$;
CREATE FUNCTION public.schoolnet_school_live_reconcile_heartbeat(p_ok boolean)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $f$
BEGIN
 IF p_ok IS DISTINCT FROM true THEN RETURN false; END IF;
 -- Refuse a healthy signal while a failed/unprocessed room has no observed absence.
 IF EXISTS(SELECT 1 FROM schoolnet_private.s4e2_live_retired_rooms WHERE closed_at IS NULL AND provider_absent_at IS NULL)
 OR EXISTS(SELECT 1 FROM schoolnet_private.s4e2_live_admissions a JOIN schoolnet_private.s4e2_live_sessions s ON s.id=a.session_id AND s.room_generation=a.generation
 WHERE a.valid_until>clock_timestamp() AND NOT schoolnet_private.s4e2_admission_still_valid(a.session_id,a.generation,a.auth_session_id,a.user_id,a.member_role))
 THEN RETURN false; END IF;
 UPDATE schoolnet_private.s4e2_live_worker_state SET last_ok_at=clock_timestamp() WHERE singleton;
 RETURN true;
END $f$;

-- Scope notifications to current pupils and actually linked, enabled parents; no historic fallback.
CREATE FUNCTION schoolnet_private.s4e2_notify_session()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE v_event text;v_title text;v_body text;
BEGIN
 IF TG_OP='INSERT' THEN v_event:='schoolnet_v2_live:scheduled';v_title:='Cours en direct programmé';
 ELSIF OLD.cancelled_at IS NULL AND NEW.cancelled_at IS NOT NULL THEN v_event:='schoolnet_v2_live:cancelled';v_title:='Cours en direct annulé';
 ELSE RETURN NEW; END IF;
 v_body:=CASE WHEN TG_OP='INSERT' THEN 'Un cours officiel est programmé. Consultez votre espace scolaire.' ELSE 'Une séance officielle est annulée. Consultez votre espace scolaire.' END;
 WITH candidates AS (
  SELECT DISTINCT a.student_id FROM public.schoolnet_school_student_class_assignments a WHERE a.school_id=NEW.school_id
   AND a.school_year_id=NEW.school_year_id AND a.class_id=NEW.class_id AND a.status='active' AND a.revoked_at IS NULL
 ), pupils AS MATERIALIZED(
  SELECT x.student_id FROM candidates a CROSS JOIN LATERAL schoolnet_private.s4e1_student_current(a.student_id) x
  WHERE (x.school_id,x.year_id,x.class_id)=(NEW.school_id,NEW.school_year_id,NEW.class_id)
 ), recipients AS (
  SELECT student_id AS user_id,'student' AS role FROM pupils
  UNION SELECT f.parent_id,'parent' FROM pupils x JOIN public.parent_links f ON f.student_id=x.student_id
   JOIN public.profiles p ON p.id=f.parent_id AND p.role::text='parent'
   JOIN auth.users u ON u.id=f.parent_id AND u.deleted_at IS NULL AND NOT u.is_anonymous AND (u.banned_until IS NULL OR u.banned_until<=clock_timestamp())
 )
 INSERT INTO public.notifications(user_id,title,body,type,is_read,event_key,related_id,action_url)
 SELECT user_id,v_title,v_body,CASE WHEN TG_OP='INSERT' THEN 'info'::public.notification_type ELSE 'warning'::public.notification_type END,
  false,v_event,NEW.id,'/app/'||role||'/live?context=school' FROM recipients
 ON CONFLICT (user_id,event_key,related_id) WHERE event_key IS NOT NULL AND related_id IS NOT NULL DO NOTHING;
 RETURN NEW;
END $f$;
CREATE TRIGGER s4e2_notify_insert AFTER INSERT ON schoolnet_private.s4e2_live_sessions FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4e2_notify_session();
CREATE TRIGGER s4e2_notify_cancel AFTER UPDATE OF cancelled_at ON schoolnet_private.s4e2_live_sessions FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4e2_notify_session();
REVOKE ALL ON FUNCTION schoolnet_private.s4e2_admission_still_valid(uuid,integer,uuid,uuid,text),schoolnet_private.s4e2_notify_session() FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.schoolnet_school_live_check(uuid,integer),public.schoolnet_school_live_admit(uuid,integer,timestamptz),public.schoolnet_school_live_reconcile_claim(integer),public.schoolnet_school_live_reconcile_result(uuid,integer,uuid,boolean),public.schoolnet_school_live_reconcile_heartbeat(boolean) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.schoolnet_school_live_check(uuid,integer),public.schoolnet_school_live_admit(uuid,integer,timestamptz) TO authenticated;
GRANT EXECUTE ON FUNCTION public.schoolnet_school_live_reconcile_claim(integer),public.schoolnet_school_live_reconcile_result(uuid,integer,uuid,boolean),public.schoolnet_school_live_reconcile_heartbeat(boolean) TO service_role;
COMMIT;
