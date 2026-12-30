-- R25 operational candidate. New private ledger ONLY, not a migration on its own.
-- No scope enabled or production grants. Old case, grade, draft, enrollment and PDF unchanged.
CREATE TABLE schoolnet_private.r25_op_dossiers (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 school_id uuid NOT NULL REFERENCES public.schoolnet_schools(id) ON DELETE RESTRICT,
 year_id uuid NOT NULL REFERENCES public.school_years(id) ON DELETE RESTRICT,
 class_id uuid NOT NULL REFERENCES public.classes(id) ON DELETE RESTRICT,
 period_id uuid NOT NULL REFERENCES schoolnet_private.school_grading_periods(id) ON DELETE RESTRICT,
 student_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 opened_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(school_id,year_id,class_id,period_id,student_id)
);
CREATE TABLE schoolnet_private.r25_op_events (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 seq bigint GENERATED ALWAYS AS IDENTITY UNIQUE,
 dossier_id uuid NOT NULL REFERENCES schoolnet_private.r25_op_dossiers(id) ON DELETE RESTRICT,
 actor_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 kind text NOT NULL CHECK(kind IN ('visa','submitted','returned','approved','reopened')),
 subject_id uuid REFERENCES public.academic_subjects(id) ON DELETE RESTRICT,
 source_digest text NOT NULL CHECK(source_digest ~ '^[0-9a-f]{64}$'),
 authority_id uuid NOT NULL,
 related_event_id uuid REFERENCES schoolnet_private.r25_op_events(id) ON DELETE RESTRICT,
 payload jsonb NOT NULL CHECK(jsonb_typeof(payload)='object'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK((kind='visa')=(subject_id IS NOT NULL)),
 CHECK((kind IN ('returned','approved','reopened'))=(related_event_id IS NOT NULL))
);
CREATE INDEX r25_op_event_lookup ON schoolnet_private.r25_op_events(dossier_id,kind,subject_id,seq DESC);
ALTER TABLE schoolnet_private.r25_op_dossiers ENABLE ROW LEVEL SECURITY;
ALTER TABLE schoolnet_private.r25_op_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON schoolnet_private.r25_op_dossiers,schoolnet_private.r25_op_events FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON SEQUENCE schoolnet_private.r25_op_events_seq_seq FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_op_immutable() RETURNS trigger
LANGUAGE plpgsql SET search_path=pg_catalog AS $f$
BEGIN RAISE EXCEPTION 'R25_EVENT_IMMUTABLE' USING ERRCODE='42501'; END $f$;
CREATE TRIGGER r25_op_events_immutable BEFORE UPDATE OR DELETE ON schoolnet_private.r25_op_events
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_op_immutable();
CREATE TRIGGER r25_op_dossiers_immutable BEFORE UPDATE OR DELETE ON schoolnet_private.r25_op_dossiers
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_op_immutable();
REVOKE ALL ON FUNCTION schoolnet_private.r25_op_immutable() FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_op_hash(p_value jsonb) RETURNS text
LANGUAGE sql IMMUTABLE SET search_path=pg_catalog AS $f$
 SELECT encode(extensions.digest(convert_to(p_value::text,'UTF8'),'sha256'),'hex');
$f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_op_hash(jsonb) FROM PUBLIC,anon,authenticated,service_role;

-- Resolve current teaching authority using the SAME stamp as S4G4.
-- Each subject must have exactly one effective assignment (guard checks).
-- A restored assignment/membership invalidates its old visa.
CREATE FUNCTION schoolnet_private.r25_op_subject_authority(p_school uuid,p_year uuid,p_class uuid,p_subject uuid)
RETURNS TABLE(assignment_id uuid,teacher_id uuid,teacher_name text,stamp text)
LANGUAGE sql STABLE SET search_path=pg_catalog AS $f$
 SELECT a.id,a.teacher_id,p.full_name,
 md5(a.id::text||':'||extract(epoch from a.assigned_at)::text||':'||m.id::text||':'||extract(epoch from m.assigned_at)::text)
 FROM public.schoolnet_school_teacher_subject_assignments a
 JOIN public.schoolnet_school_memberships m ON m.school_id=a.school_id AND m.user_id=a.teacher_id
  AND m.member_role='teacher' AND m.status='active' AND m.revoked_at IS NULL
 JOIN public.profiles p ON p.id=a.teacher_id AND p.role::text='teacher'
 JOIN public.academic_subjects s ON s.id=a.subject_id AND s.is_active AND (s.school_id IS NULL OR s.school_id=a.school_id)
 JOIN auth.users u ON u.id=a.teacher_id AND u.deleted_at IS NULL AND (u.banned_until IS NULL OR u.banned_until<=statement_timestamp())
  AND NOT coalesce(u.is_anonymous,false) AND u.email_confirmed_at IS NOT NULL
 WHERE a.school_id=p_school AND a.school_year_id=p_year AND a.class_id=p_class AND a.subject_id=p_subject
 AND a.status='active' AND a.revoked_at IS NULL;
$f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_op_subject_authority(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Source adapter: no scores from client, per-subject evidence sealed even if the
-- rounded average does not change, only eligible authorized assessment links.
CREATE FUNCTION schoolnet_private.r25_op_inputs(p_school uuid,p_year uuid,p_class uuid,p_period uuid,p_student uuid,p_dossier uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE raw jsonb; s jsonb; sid uuid; a record; digest text; v record; rows jsonb:='[]'; baseline jsonb;
BEGIN
 raw:=schoolnet_private.r25_op_projection_internal(p_school,p_period,p_class,p_student,p_year);
 FOR s IN SELECT value FROM jsonb_array_elements(raw->'subjects') LOOP
  sid:=(s->>'subjectId')::uuid;
  SELECT * INTO STRICT a FROM schoolnet_private.r25_op_subject_authority(p_school,p_year,p_class,sid);
  SELECT schoolnet_private.r25_op_hash(jsonb_build_object('scope',jsonb_build_array(p_school,p_year,p_class,p_period,p_student),
   'subject',s,'authority',a.stamp,'teacher',a.teacher_id,
   'evidence',coalesce((SELECT jsonb_agg(e.value ORDER BY e.value->>'assessmentId') FROM jsonb_array_elements(raw->'_evidence') e
    WHERE e.value->>'subjectId'=sid::text),'[]'::jsonb))) INTO digest;
  SELECT x.* INTO v FROM schoolnet_private.r25_op_events x WHERE x.dossier_id=p_dossier AND x.kind='visa' AND x.subject_id=sid AND x.seq>coalesce((SELECT max(z.seq) FROM schoolnet_private.r25_op_events z WHERE z.dossier_id=p_dossier AND z.kind='reopened'),0) ORDER BY x.seq DESC LIMIT 1;
  -- The old teaching draft may be reused by the teacher as a suggestion. It never
  -- becomes an approval implicitly; a teacher must explicitly confirm its text.
  SELECT jsonb_build_object('id',d.id,'body',d.body) INTO baseline FROM schoolnet_private.school_bulletin_pedagogical_draft_events d
   WHERE d.school_id=p_school AND d.school_year_id=p_year AND d.class_id=p_class AND d.period_id=p_period
    AND d.student_id=p_student AND d.subject_id=sid AND d.actor_id=a.teacher_id AND d.authority_stamp=a.stamp
   ORDER BY d.created_at DESC,d.id DESC LIMIT 1;
  rows:=rows||jsonb_build_array(jsonb_build_object('subject',s,'teacherId',a.teacher_id,'teacherName',a.teacher_name,
   'sourceDigest',digest,'writeDigest',schoolnet_private.r25_op_hash(jsonb_build_array(digest,v.id)),'assignmentId',a.assignment_id,'suggestedDraft',baseline,
   'visa',CASE WHEN v.id IS NOT NULL AND v.source_digest=digest AND v.authority_id=a.assignment_id AND v.actor_id=a.teacher_id
       THEN jsonb_build_object('eventId',v.id,'teacherId',v.actor_id,'teacherName',a.teacher_name,'sourceDigest',v.source_digest,
                               'visaAt',v.created_at,'body',v.payload->>'body')
       ELSE NULL END));
 END LOOP;
 -- Exclude suggested drafts from the sealed input; they are nonbinding hints.
 RETURN jsonb_build_object('projection',raw-'_evidence','subjects',rows,
  'sourceDigest',schoolnet_private.r25_op_hash(jsonb_build_object('projection',raw-'_evidence',
   'subjects',(SELECT jsonb_agg(e.value-'suggestedDraft' ORDER BY e.ordinality) FROM jsonb_array_elements(rows) WITH ORDINALITY e(value,ordinality)))));
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_op_inputs(uuid,uuid,uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Dedicated, unexposed schema. Only this entry point may eventually receive
-- authenticated EXECUTE; no other private-schema privileges are necessary.
CREATE SCHEMA schoolnet_r25_operational_api;
REVOKE ALL ON SCHEMA schoolnet_r25_operational_api FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION schoolnet_r25_operational_api.pedagogy(
 p_action text,p_school uuid,p_year uuid,p_class uuid,p_period uuid,p_student uuid,
 p_subject uuid DEFAULT NULL,p_expected_digest text DEFAULT NULL,p_expected_event uuid DEFAULT NULL,p_body text DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE actor uuid:=auth.uid(); authority record; admin_membership uuid; guard text; dossier uuid;
 current_event record; state text:='draft'; inputs jsonb; item jsonb; eid uuid; summary jsonb; manifest jsonb; principal uuid;
BEGIN
 IF p_action IS NULL OR p_action NOT IN ('read_subject','visa','read_dossier','submit','return','approve')
 OR p_school IS NULL OR p_year IS NULL OR p_class IS NULL OR p_period IS NULL OR p_student IS NULL
 OR ((p_action IN ('read_subject','visa')) IS DISTINCT FROM (p_subject IS NOT NULL))
 THEN RAISE EXCEPTION 'R25_INVALID_REQUEST' USING ERRCODE='22023'; END IF;
 PERFORM schoolnet_private.s4g6b25_session(p_action NOT LIKE 'read_%');
 IF NOT EXISTS(SELECT 1 FROM auth.users u WHERE u.id=actor AND NOT coalesce(u.is_anonymous,false) AND u.email_confirmed_at IS NOT NULL)
 THEN RAISE EXCEPTION 'R25_ACTOR_DENIED' USING ERRCODE='42501';END IF;

 -- Authorize before returning ANY scope existence or diagnostic.
 IF p_action IN ('read_subject','visa','submit') OR (p_action='read_dossier' AND public.get_my_role()::text='teacher') THEN
  SELECT * INTO STRICT authority FROM schoolnet_private.s4g4_draft_authority(p_school,p_period,p_class,p_student,p_subject);
  IF authority.yr IS DISTINCT FROM p_year THEN RAISE EXCEPTION 'R25_SCOPE_DENIED' USING ERRCODE='42501';END IF;
 ELSE
  PERFORM schoolnet_private.c3c3_require_school_admin(p_school);
  SELECT m.id INTO STRICT admin_membership FROM public.schoolnet_school_memberships m WHERE m.school_id=p_school AND m.user_id=actor
   AND m.member_role='school_admin' AND m.status='active' AND m.revoked_at IS NULL;
 END IF;
 IF p_action NOT LIKE 'read_%' THEN
  IF current_setting('transaction_isolation')<>'read committed' THEN RAISE EXCEPTION 'R25_RETRY' USING ERRCODE='40001';END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(p_school::text||':'||p_year::text||':'||p_class::text||':'||p_period::text||':'||p_student::text,8252026));
  -- Recheck after waiting on the scope lock.
  IF admin_membership IS NOT NULL THEN
   PERFORM schoolnet_private.c3c3_require_school_admin(p_school);
   PERFORM 1 FROM public.schoolnet_school_memberships m WHERE m.id=admin_membership AND m.status='active' AND m.revoked_at IS NULL FOR SHARE;
   IF NOT FOUND THEN RAISE EXCEPTION 'R25_ACTOR_DENIED' USING ERRCODE='42501';END IF;
  ELSE
   SELECT * INTO STRICT authority FROM schoolnet_private.s4g4_draft_authority(p_school,p_period,p_class,p_student,p_subject);
   IF authority.yr IS DISTINCT FROM p_year THEN RAISE EXCEPTION 'R25_SCOPE_DENIED' USING ERRCODE='42501';END IF;
  END IF;
 END IF;
 guard:=schoolnet_private.r25_operational_open_guard(p_school,p_year,p_class,p_period,p_student);
 IF guard<>'READY_FOR_ROLE_CHECKS' THEN RAISE EXCEPTION 'R25_SCOPE_BLOCKED:%',guard USING ERRCODE='42501';END IF;
 IF NOT schoolnet_private.s4g4_student_current(p_school,p_class,p_year,p_student)
 THEN RAISE EXCEPTION 'R25_STUDENT_NOT_CURRENT' USING ERRCODE='42501';END IF;
 SELECT d.id INTO dossier FROM schoolnet_private.r25_op_dossiers d WHERE d.school_id=p_school AND d.year_id=p_year
  AND d.class_id=p_class AND d.period_id=p_period AND d.student_id=p_student;
 SELECT e.* INTO current_event FROM schoolnet_private.r25_op_events e WHERE e.dossier_id=dossier AND e.kind<>'visa' ORDER BY e.seq DESC LIMIT 1;
 state:=CASE WHEN current_event.kind='reopened' THEN 'returned' ELSE coalesce(current_event.kind,'draft') END;
 inputs:=schoolnet_private.r25_op_inputs(p_school,p_year,p_class,p_period,p_student,dossier);
 IF p_subject IS NOT NULL THEN
  SELECT e.value INTO STRICT item FROM jsonb_array_elements(inputs->'subjects') e WHERE (e.value->'subject'->>'subjectId')::uuid=p_subject;
  IF (item->>'teacherId')::uuid IS DISTINCT FROM actor OR (item->>'assignmentId')::uuid IS DISTINCT FROM authority.assignment_id
  THEN RAISE EXCEPTION 'R25_ACTOR_DENIED' USING ERRCODE='42501';END IF;
  IF p_action='read_subject' THEN
   RETURN jsonb_build_object('state',state,'dossierId',dossier,'reviewEventId',current_event.id,'scope',jsonb_build_object('schoolId',p_school,'schoolYearId',p_year,'classId',p_class,'periodId',p_period,'studentId',p_student),'subject',item);
  END IF;
 ELSE
  IF p_action='read_dossier' THEN
   -- Access via effective principal or school-admin only.
   RETURN (inputs||jsonb_build_object('dossierId',dossier,'state',state,'reviewEventId',current_event.id,
    'review',CASE WHEN state IN ('submitted','approved','returned') THEN current_event.payload ELSE NULL END));
  END IF;
 END IF;

 IF p_action IN ('visa','submit') AND state NOT IN ('draft','returned') THEN RAISE EXCEPTION 'R25_REVIEW_LOCKED' USING ERRCODE='42501';END IF;
 IF p_action IN ('return','approve') AND state<>'submitted' THEN RAISE EXCEPTION 'R25_NOT_SUBMITTED' USING ERRCODE='42501';END IF;
 IF p_expected_event IS DISTINCT FROM current_event.id THEN RAISE EXCEPTION 'R25_STALE_REVIEW' USING ERRCODE='40001';END IF;
 IF p_action='visa' THEN
  IF item->'subject'->>'state'<>'ready' THEN RAISE EXCEPTION 'R25_SUBJECT_INCOMPLETE' USING ERRCODE='22023';END IF;
  IF p_expected_digest IS DISTINCT FROM item->>'writeDigest' THEN RAISE EXCEPTION 'R25_STALE_SOURCE' USING ERRCODE='40001';END IF;
 ELSIF p_action<>'return' AND p_expected_digest IS DISTINCT FROM inputs->>'sourceDigest' THEN
  RAISE EXCEPTION 'R25_STALE_SOURCE' USING ERRCODE='40001';
 END IF;
 IF p_action IN ('visa','submit','return') AND (p_body IS NULL OR char_length(btrim(p_body)) NOT BETWEEN 1 AND 1000)
 THEN RAISE EXCEPTION 'R25_COMMENT_REQUIRED' USING ERRCODE='22023';END IF;

 IF p_action IN ('visa','submit') AND dossier IS NULL THEN
  INSERT INTO schoolnet_private.r25_op_dossiers(school_id,year_id,class_id,period_id,student_id) VALUES(p_school,p_year,p_class,p_period,p_student) RETURNING id INTO dossier;
 END IF;
 IF p_action='visa' THEN
  INSERT INTO schoolnet_private.r25_op_events(dossier_id,actor_id,kind,subject_id,source_digest,authority_id,payload)
  VALUES(dossier,actor,'visa',p_subject,item->>'sourceDigest',authority.assignment_id,jsonb_build_object('body',btrim(p_body))) RETURNING id INTO eid;
 ELSIF p_action='submit' THEN
  IF inputs->'projection'->>'state'<>'ready' OR EXISTS(SELECT 1 FROM jsonb_array_elements(inputs->'subjects') e WHERE e.value->'visa'='null'::jsonb)
  THEN RAISE EXCEPTION 'R25_ALL_SUBJECT_VISAS_REQUIRED' USING ERRCODE='22023';END IF;
  SELECT jsonb_build_object('teacherId',actor,'teacherName',p.full_name,'body',btrim(p_body),'mandateId',authority.mandate_id) INTO summary FROM public.profiles p WHERE p.id=actor;
  manifest:=jsonb_build_object('sourceDigest',inputs->>'sourceDigest','projection',inputs->'projection',
   'subjects',(SELECT jsonb_agg(e.value-'suggestedDraft' ORDER BY e.ordinality) FROM jsonb_array_elements(inputs->'subjects') WITH ORDINALITY e(value,ordinality)),
   'summary',summary);
  INSERT INTO schoolnet_private.r25_op_events(dossier_id,actor_id,kind,source_digest,authority_id,payload)
  VALUES(dossier,actor,'submitted',inputs->>'sourceDigest',authority.mandate_id,manifest) RETURNING id INTO eid;
 ELSE
  IF actor=current_event.actor_id THEN RAISE EXCEPTION 'R25_DISTINCT_APPROVER_REQUIRED' USING ERRCODE='42501';END IF;
  IF p_action='approve' THEN
   IF current_event.source_digest IS DISTINCT FROM inputs->>'sourceDigest' OR NOT schoolnet_private.s4g1_principal_effective(current_event.authority_id)
   THEN RAISE EXCEPTION 'R25_SUBMISSION_CHANGED' USING ERRCODE='40001';END IF;
   manifest:=current_event.payload;
  ELSE
   manifest:=jsonb_build_object('reason',btrim(p_body));
  END IF;
  INSERT INTO schoolnet_private.r25_op_events(dossier_id,actor_id,kind,source_digest,authority_id,related_event_id,payload)
  VALUES(dossier,actor,CASE WHEN p_action='approve' THEN 'approved' ELSE 'returned' END,current_event.source_digest,admin_membership,current_event.id,manifest) RETURNING id INTO eid;
 END IF;
 RETURN jsonb_build_object('dossierId',dossier,'eventId',eid,'action',p_action);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_r25_operational_api.pedagogy(text,uuid,uuid,uuid,uuid,uuid,uuid,text,uuid,text) FROM PUBLIC,anon,authenticated,service_role;

-- Dormant invoker wrapper. NOT an enabled API: neither authenticated nor service
-- role receive schema usage or execute. Activation is separate and G3-gated.
CREATE FUNCTION public.schoolnet_r25_operational_pedagogy(
 p_action text,p_school uuid,p_year uuid,p_class uuid,p_period uuid,p_student uuid,
 p_subject uuid DEFAULT NULL,p_expected_digest text DEFAULT NULL,p_expected_event uuid DEFAULT NULL,p_body text DEFAULT NULL
) RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_r25_operational_api.pedagogy(p_action,p_school,p_year,p_class,p_period,p_student,p_subject,p_expected_digest,p_expected_event,p_body);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_r25_operational_pedagogy(text,uuid,uuid,uuid,uuid,uuid,uuid,text,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
