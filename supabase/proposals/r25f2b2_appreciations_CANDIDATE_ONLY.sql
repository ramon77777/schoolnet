-- R2.5-F.2-B.2-A CANDIDATE ONLY: reuse the append-only appreciation register.
-- Install after F2A and closure-aware C2B2C for release; disposable recipe
-- exercises the pre-publication chain before installing the closure layer.
-- No table/API grants, data rewrite, calculations, or historical PDF changes.
BEGIN;
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='60s';

ALTER TABLE schoolnet_private.school_bulletin_pedagogical_draft_events
 ADD COLUMN r25_scope_id uuid REFERENCES schoolnet_private.school_bulletin_r25_pedagogical_scopes(id) ON DELETE RESTRICT;

-- Original events remain unmarked. Once a tuple has been enrolled in R25,
-- no legacy writer may append to it, including after expiry/closure.
-- The fixed R2 pilot school cannot have a R25 scope and is unaffected.
-- The SHARE lock conflicts with concurrent scope registration; NOWAIT
-- avoids an inversion with the source-lock/advisory-lock order.
CREATE FUNCTION schoolnet_private.r25_appreciation_insert_guard()
RETURNS trigger LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; a record; prior uuid;
BEGIN
 IF NEW.r25_scope_id IS NULL THEN
  IF NEW.school_id='815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid THEN RETURN NEW;END IF;
  LOCK TABLE schoolnet_private.school_bulletin_r25_pedagogical_scopes IN SHARE MODE NOWAIT;
  IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes x WHERE x.school_id=NEW.school_id AND x.school_year_id=NEW.school_year_id AND x.class_id=NEW.class_id AND x.period_id=NEW.period_id AND x.student_id=NEW.student_id)
  THEN RAISE EXCEPTION 'R25_APPRECIATION_LEGACY_BLOCKED' USING ERRCODE='42501';END IF;
  RETURN NEW;
 END IF;
 s:=schoolnet_private.r25_ped_api_scope(NEW.school_id,NEW.r25_scope_id,'teacher',true);
 IF NEW.school_year_id IS DISTINCT FROM s.school_year_id OR NEW.class_id IS DISTINCT FROM s.class_id OR NEW.period_id IS DISTINCT FROM s.period_id OR NEW.student_id IS DISTINCT FROM s.student_id OR NEW.actor_id IS DISTINCT FROM s.teacher_id
 OR (NEW.subject_id IS NOT NULL AND NOT NEW.subject_id=ANY(s.subject_ids))
 THEN RAISE EXCEPTION 'R25_APPRECIATION_SCOPE' USING ERRCODE='42501';END IF;
 SELECT * INTO STRICT a FROM schoolnet_private.s4g4_draft_authority(s.school_id,s.period_id,s.class_id,s.student_id,NEW.subject_id);
 IF a.yr IS DISTINCT FROM s.school_year_id OR NEW.authority_stamp IS DISTINCT FROM a.stamp OR NEW.teacher_assignment_id IS DISTINCT FROM a.assignment_id OR NEW.principal_mandate_id IS DISTINCT FROM a.mandate_id OR (NEW.subject_id IS NULL AND a.mandate_id IS DISTINCT FROM s.principal_id)
 THEN RAISE EXCEPTION 'R25_APPRECIATION_AUTHORITY' USING ERRCODE='42501';END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(s.school_id::text||':'||s.period_id::text||':'||s.class_id::text||':'||s.student_id::text||':'||coalesce(NEW.subject_id::text,'general')||':'||s.teacher_id::text,84004));
 SELECT e.id INTO prior FROM schoolnet_private.school_bulletin_pedagogical_draft_events e WHERE e.school_id=s.school_id AND e.school_year_id=s.school_year_id AND e.class_id=s.class_id AND e.period_id=s.period_id AND e.student_id=s.student_id AND e.actor_id=s.teacher_id AND e.subject_id IS NOT DISTINCT FROM NEW.subject_id AND e.authority_stamp=a.stamp ORDER BY e.created_at DESC,e.id DESC LIMIT 1;
 IF NEW.previous_id IS DISTINCT FROM prior THEN RAISE EXCEPTION 'R25_APPRECIATION_CHANGED' USING ERRCODE='PT409';END IF;
 IF NEW.body IS NULL OR char_length(NEW.body) NOT BETWEEN 1 AND 1000 OR NEW.body !~ '[^[:space:]]' OR octet_length(NEW.body)>4000 THEN RAISE EXCEPTION 'R25_APPRECIATION_TEXT' USING ERRCODE='22023';END IF;
 PERFORM schoolnet_private.r25_ped_writer_finish(s);
 RETURN NEW;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_appreciation_insert_guard() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER r25_appreciation_insert_guard BEFORE INSERT ON schoolnet_private.school_bulletin_pedagogical_draft_events FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_appreciation_insert_guard();

-- Read one exact contribution (NULL subject = general synthesis), including
-- its current authority's history. Cursor is a previously returned event.
-- Existing drafts are visible but unchanged; only the named teacher reads
-- and edits this preparation view. Approver reads the frozen F2A projection.
CREATE FUNCTION schoolnet_private.r25_api_pedagogical_appreciation_read(p_school uuid,p_scope uuid,p_subject uuid,p_before uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; a record; head schoolnet_private.school_bulletin_pedagogical_draft_events%ROWTYPE; cursor_event schoolnet_private.school_bulletin_pedagogical_draft_events%ROWTYPE; history jsonb; next_before uuid; can_write boolean;
BEGIN
 s:=schoolnet_private.r25_ped_api_scope(p_school,p_scope,'teacher',false);
 IF p_subject IS NOT NULL AND NOT p_subject=ANY(s.subject_ids) THEN RAISE EXCEPTION 'R25_APPRECIATION_SCOPE' USING ERRCODE='42501';END IF;
 SELECT * INTO STRICT a FROM schoolnet_private.s4g4_draft_authority(s.school_id,s.period_id,s.class_id,s.student_id,p_subject);
 IF a.yr IS DISTINCT FROM s.school_year_id OR (p_subject IS NULL AND a.mandate_id IS DISTINCT FROM s.principal_id) THEN RAISE EXCEPTION 'R25_APPRECIATION_AUTHORITY' USING ERRCODE='42501';END IF;
 SELECT e.* INTO head FROM schoolnet_private.school_bulletin_pedagogical_draft_events e WHERE e.school_id=s.school_id AND e.school_year_id=s.school_year_id AND e.class_id=s.class_id AND e.period_id=s.period_id AND e.student_id=s.student_id AND e.actor_id=s.teacher_id AND e.subject_id IS NOT DISTINCT FROM p_subject AND e.authority_stamp=a.stamp ORDER BY e.created_at DESC,e.id DESC LIMIT 1;
 IF p_before IS NOT NULL THEN
  SELECT e.* INTO cursor_event FROM schoolnet_private.school_bulletin_pedagogical_draft_events e WHERE e.id=p_before AND e.school_id=s.school_id AND e.school_year_id=s.school_year_id AND e.class_id=s.class_id AND e.period_id=s.period_id AND e.student_id=s.student_id AND e.actor_id=s.teacher_id AND e.subject_id IS NOT DISTINCT FROM p_subject AND e.authority_stamp=a.stamp;
  IF NOT FOUND THEN RAISE EXCEPTION 'R25_APPRECIATION_CURSOR' USING ERRCODE='42501';END IF;
 END IF;
 WITH latest AS (
  SELECT e.id,e.previous_id,e.body,e.created_at FROM schoolnet_private.school_bulletin_pedagogical_draft_events e WHERE e.school_id=s.school_id AND e.school_year_id=s.school_year_id AND e.class_id=s.class_id AND e.period_id=s.period_id AND e.student_id=s.student_id AND e.actor_id=s.teacher_id AND e.subject_id IS NOT DISTINCT FROM p_subject AND e.authority_stamp=a.stamp AND (p_before IS NULL OR (e.created_at,e.id)<(cursor_event.created_at,cursor_event.id)) ORDER BY e.created_at DESC,e.id DESC LIMIT 21
 ), numbered AS (
  SELECT *,row_number() OVER(ORDER BY created_at DESC,id DESC) rn FROM latest
 )
 SELECT coalesce(jsonb_agg(jsonb_build_object('eventId',id,'previousId',previous_id,'body',body,'createdAt',created_at) ORDER BY rn) FILTER(WHERE rn<=20),'[]'::jsonb),CASE WHEN count(*)>20 THEN (array_agg(id ORDER BY rn))[20] END INTO history,next_before FROM numbered;
 can_write:=NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_cases c WHERE c.r25_scope_id=s.id);
 PERFORM schoolnet_private.r25_ped_writer_finish(s);
 RETURN jsonb_build_object('schoolId',s.school_id,'scopeId',s.id,'subjectId',p_subject,'current',CASE WHEN head.id IS NULL THEN NULL ELSE jsonb_build_object('eventId',head.id,'previousId',head.previous_id,'body',head.body,'createdAt',head.created_at) END,'history',history,'nextBefore',next_before,'canWrite',can_write,'specimenOnly',true);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_pedagogical_appreciation_read(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_pedagogical_appreciation_read(p_school uuid,p_scope uuid,p_subject uuid,p_before uuid)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_pedagogical_appreciation_read(p_school,p_scope,p_subject,p_before);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_pedagogical_appreciation_read(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_api_pedagogical_appreciation_write(p_school uuid,p_scope uuid,p_subject uuid,p_expected uuid,p_body text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; a record; head schoolnet_private.school_bulletin_pedagogical_draft_events%ROWTYPE; saved uuid; clean_body text;
BEGIN
 s:=schoolnet_private.r25_ped_api_scope(p_school,p_scope,'teacher',true);
 IF p_subject IS NOT NULL AND NOT p_subject=ANY(s.subject_ids) THEN RAISE EXCEPTION 'R25_APPRECIATION_SCOPE' USING ERRCODE='42501';END IF;
 IF p_body IS NULL OR octet_length(p_body)>4000 OR char_length(p_body)>1000 OR p_body !~ '[^[:space:]]' THEN RAISE EXCEPTION 'R25_APPRECIATION_TEXT' USING ERRCODE='22023';END IF;
 clean_body:=btrim(p_body);
 SELECT * INTO STRICT a FROM schoolnet_private.s4g4_draft_authority(s.school_id,s.period_id,s.class_id,s.student_id,p_subject);
 IF a.yr IS DISTINCT FROM s.school_year_id OR (p_subject IS NULL AND a.mandate_id IS DISTINCT FROM s.principal_id) THEN RAISE EXCEPTION 'R25_APPRECIATION_AUTHORITY' USING ERRCODE='42501';END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(s.school_id::text||':'||s.period_id::text||':'||s.class_id::text||':'||s.student_id::text||':'||coalesce(p_subject::text,'general')||':'||s.teacher_id::text,84004));
 SELECT e.* INTO head FROM schoolnet_private.school_bulletin_pedagogical_draft_events e WHERE e.school_id=s.school_id AND e.school_year_id=s.school_year_id AND e.class_id=s.class_id AND e.period_id=s.period_id AND e.student_id=s.student_id AND e.actor_id=s.teacher_id AND e.subject_id IS NOT DISTINCT FROM p_subject AND e.authority_stamp=a.stamp ORDER BY e.created_at DESC,e.id DESC LIMIT 1;
 IF head.id IS DISTINCT FROM p_expected THEN RAISE EXCEPTION 'R25_APPRECIATION_CHANGED' USING ERRCODE='PT409';END IF;
 IF head.body IS NOT DISTINCT FROM clean_body THEN RAISE EXCEPTION 'R25_APPRECIATION_UNCHANGED' USING ERRCODE='PT409';END IF;
 INSERT INTO schoolnet_private.school_bulletin_pedagogical_draft_events(r25_scope_id,school_id,school_year_id,class_id,period_id,student_id,subject_id,actor_id,teacher_assignment_id,principal_mandate_id,authority_stamp,previous_id,body,created_at)
 VALUES(s.id,s.school_id,s.school_year_id,s.class_id,s.period_id,s.student_id,p_subject,s.teacher_id,a.assignment_id,a.mandate_id,a.stamp,head.id,clean_body,greatest(clock_timestamp(),head.created_at+interval '1 microsecond')) RETURNING id INTO saved;
 PERFORM schoolnet_private.r25_ped_writer_finish(s);
 RETURN jsonb_build_object('scopeId',s.id,'subjectId',p_subject,'eventId',saved,'specimenOnly',true);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_pedagogical_appreciation_write(uuid,uuid,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_pedagogical_appreciation_write(p_school uuid,p_scope uuid,p_subject uuid,p_expected uuid,p_body text)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_pedagogical_appreciation_write(p_school,p_scope,p_subject,p_expected,p_body);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_pedagogical_appreciation_write(uuid,uuid,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
COMMIT;
