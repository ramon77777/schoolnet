-- Candidate document layer; no direct access, no enabled scopes, no publication
-- or Storage mutation. Reuse R2.5 PDF renderer after a frozen document source.
CREATE TABLE schoolnet_private.r25_op_document_events(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 seq bigint GENERATED ALWAYS AS IDENTITY UNIQUE,
 dossier_id uuid NOT NULL REFERENCES schoolnet_private.r25_op_dossiers(id) ON DELETE RESTRICT,
 approval_id uuid NOT NULL REFERENCES schoolnet_private.r25_op_events(id) ON DELETE RESTRICT,
 actor_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 authority_id uuid NOT NULL,
 kind text NOT NULL CHECK(kind IN ('council','frozen')),
 source_digest text NOT NULL CHECK(source_digest ~ '^[0-9a-f]{64}$'),
 council_id uuid REFERENCES schoolnet_private.r25_op_document_events(id) ON DELETE RESTRICT,
 payload jsonb NOT NULL CHECK(jsonb_typeof(payload)='object'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK((kind='frozen')=(council_id IS NOT NULL))
);
CREATE UNIQUE INDEX r25_op_one_frozen_document ON schoolnet_private.r25_op_document_events(dossier_id,approval_id) WHERE kind='frozen';
CREATE INDEX r25_op_document_lookup ON schoolnet_private.r25_op_document_events(dossier_id,kind,seq DESC);
ALTER TABLE schoolnet_private.r25_op_document_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON schoolnet_private.r25_op_document_events FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON SEQUENCE schoolnet_private.r25_op_document_events_seq_seq FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER r25_op_document_immutable BEFORE UPDATE OR DELETE ON schoolnet_private.r25_op_document_events
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_op_immutable();

-- The context is built in a STABLE function for a common statement snapshot.
-- It never returns the individual grades/evidence of the other pupils.
CREATE FUNCTION schoolnet_private.r25_op_document_context(p_school uuid,p_year uuid,p_class uuid,p_period uuid,p_student uuid,p_dossier uuid,p_approval uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE a record; submitted record; inputs jsonb; cohort jsonb; attendance jsonb; identity jsonb; output jsonb;
BEGIN
 SELECT e.* INTO STRICT a FROM schoolnet_private.r25_op_events e WHERE e.id=p_approval AND e.dossier_id=p_dossier AND e.kind='approved';
 SELECT e.* INTO STRICT submitted FROM schoolnet_private.r25_op_events e WHERE e.id=a.related_event_id AND e.dossier_id=p_dossier AND e.kind='submitted';
 IF NOT schoolnet_private.s4g1_principal_effective(submitted.authority_id) THEN RAISE EXCEPTION 'R25_PRINCIPAL_REVOKED' USING ERRCODE='42501';END IF;
 IF NOT EXISTS(SELECT 1 FROM public.schoolnet_school_memberships m JOIN public.profiles p ON p.id=m.user_id AND p.role::text='school_admin'
  JOIN auth.users u ON u.id=p.id AND u.deleted_at IS NULL AND (u.banned_until IS NULL OR u.banned_until<=statement_timestamp())
  WHERE m.id=a.authority_id AND m.school_id=p_school AND m.user_id=a.actor_id AND m.member_role='school_admin' AND m.status='active' AND m.revoked_at IS NULL)
 THEN RAISE EXCEPTION 'R25_APPROVER_REVOKED' USING ERRCODE='42501';END IF;
 inputs:=schoolnet_private.r25_op_inputs(p_school,p_year,p_class,p_period,p_student,p_dossier);
 IF a.source_digest IS DISTINCT FROM inputs->>'sourceDigest' OR a.payload IS DISTINCT FROM submitted.payload
 THEN RAISE EXCEPTION 'R25_APPROVED_SOURCE_CHANGED' USING ERRCODE='40001';END IF;
 cohort:=schoolnet_private.r25_op_cohort(p_school,p_year,p_class,p_period,p_student);
 attendance:=schoolnet_private.r25_op_attendance(p_school,p_year,p_period,p_class,p_student);
 identity:=schoolnet_private.r25_op_identity(p_school,p_year,p_class,p_period,p_student);
 output:=jsonb_build_object('approvalId',a.id,'pedagogyDigest',a.source_digest,'ranking',cohort->'ranking','cohortDigest',cohort->'cohortDigest',
 'attendance',attendance,'attendanceDigest',schoolnet_private.s4g6b25_attendance_evidence(p_school,p_year,p_period,p_class,p_student),
 'identity',identity,'principalMandateId',submitted.authority_id,'summary',submitted.payload->'summary');
 RETURN output||jsonb_build_object('contextDigest',schoolnet_private.r25_op_hash(output));
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_op_document_context(uuid,uuid,uuid,uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_op_council_validate(p_data jsonb,p_school uuid,p_year uuid,p_period uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog AS $f$
DECLARE day date; min_day date;
BEGIN
 IF jsonb_typeof(p_data) IS DISTINCT FROM 'object' OR (SELECT count(*) FROM jsonb_object_keys(p_data))<>6
 OR NOT (p_data ?& ARRAY['councilDate','reference','appreciation','distinction','workSanction','attendanceSanction'])
 OR EXISTS(SELECT 1 FROM jsonb_each(p_data) p WHERE jsonb_typeof(p.value)<>'string')
 OR coalesce(char_length(btrim(p_data->>'reference')),0) NOT BETWEEN 3 AND 180
 OR coalesce(char_length(btrim(p_data->>'appreciation')),0) NOT BETWEEN 1 AND 2000
 OR p_data->>'distinction' NOT IN ('none','honor_roll','honor_encouragement','honor_congratulations')
 OR p_data->>'workSanction' NOT IN ('none','warning','reprimand')
 OR p_data->>'attendanceSanction' NOT IN ('none','warning','reprimand')
 OR coalesce(p_data->>'councilDate','') !~ '^\d{4}-\d{2}-\d{2}$'
 THEN RAISE EXCEPTION 'R25_COUNCIL_FIELDS_REQUIRED' USING ERRCODE='22023';END IF;
 BEGIN day:=(p_data->>'councilDate')::date; EXCEPTION WHEN datetime_field_overflow OR invalid_datetime_format THEN RAISE EXCEPTION 'R25_COUNCIL_DATE' USING ERRCODE='22023';END;
 SELECT g.starts_on INTO STRICT min_day FROM schoolnet_private.school_grading_periods g WHERE g.id=p_period AND g.school_id=p_school AND g.school_year_id=p_year;
 IF day<min_day OR day>current_date THEN RAISE EXCEPTION 'R25_COUNCIL_DATE' USING ERRCODE='22023';END IF;
 RETURN p_data||jsonb_build_object('councilDate',day,'reference',btrim(p_data->>'reference'),'appreciation',btrim(p_data->>'appreciation'));
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_op_council_validate(jsonb,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Actual document source from the frozen approval, professional context and
-- recorded council; no fabricated comments, zero absences or ranks.
CREATE FUNCTION schoolnet_private.r25_op_build_document(p_approval uuid,p_snapshot uuid,p_context jsonb,p_council uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE a record; c record; p jsonb; s jsonb; v jsonb; idn jsonb; comments jsonb:='[]'; visas jsonb:='[]'; general jsonb;
BEGIN
 SELECT e.* INTO STRICT a FROM schoolnet_private.r25_op_events e WHERE e.id=p_approval AND e.kind='approved';
 SELECT e.* INTO STRICT c FROM schoolnet_private.r25_op_document_events e WHERE e.id=p_council AND e.dossier_id=a.dossier_id AND e.kind='council' AND e.approval_id=a.id;
 IF p_context->>'contextDigest' IS DISTINCT FROM c.source_digest OR p_context->>'approvalId' IS DISTINCT FROM a.id::text
 THEN RAISE EXCEPTION 'R25_COUNCIL_SOURCE_CHANGED' USING ERRCODE='40001';END IF;
 p:=a.payload->'projection';
 FOR s IN SELECT value FROM jsonb_array_elements(a.payload->'subjects') LOOP
  v:=s->'visa';
  IF jsonb_typeof(v) IS DISTINCT FROM 'object' OR v->>'sourceDigest' IS DISTINCT FROM s->>'sourceDigest'
  THEN RAISE EXCEPTION 'R25_INCOMPLETE_VISA' USING ERRCODE='22023';END IF;
  -- The operational visa is itself an immutable appreciation record, hence
  -- its event id is also the referenced draft id (not a legacy draft id).
  comments:=comments||jsonb_build_array(jsonb_build_object('id',v->>'eventId','subjectId',s->'subject'->>'subjectId','authorName',v->>'teacherName','body',v->>'body'));
  visas:=visas||jsonb_build_array(jsonb_build_object('subjectId',s->'subject'->>'subjectId','eventId',v->>'eventId','teacherId',v->>'teacherId',
   'teacherName',v->>'teacherName','draftId',v->>'eventId','sourceDigest',v->>'sourceDigest','visaAt',v->>'visaAt'));
 END LOOP;
 general:=a.payload->'summary';
 comments:=comments||jsonb_build_array(jsonb_build_object('id',a.related_event_id,'subjectId',NULL,'authorName',general->>'teacherName','body',general->>'body'));
 idn:=p_context->'identity';
 IF idn->>'recordId' IS NULL THEN idn:=idn||jsonb_build_object('recordId',p_snapshot,'recordVersion',1);END IF;
 RETURN p||jsonb_build_object('previewOnly',false,'documentState','administratively_validated','sourceEvidenceDigest',p_context->>'contextDigest',
  'principalMandateId',p_context->>'principalMandateId','comments',comments,
  'professional',jsonb_build_object('format','SCHOOLNET_PROFESSIONAL_A4_V1','pilotOnly',false,'attendancePolicy','OBSERVED_ONLY_NOT_CERTIFIED',
    'cohortDigest',p_context->>'cohortDigest','attendanceDigest',p_context->>'attendanceDigest',
    'identity',idn-'enrollmentDigest'-'identityRegistrySource','ranking',p_context->'ranking','attendance',p_context->'attendance',
    'principalName',general->>'teacherName','subjectVisas',visas,
    'council',jsonb_build_object('eventId',c.id,'sourceDigest',c.source_digest,'decision',c.payload)));
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_op_build_document(uuid,uuid,jsonb,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_r25_operational_api.document(
 p_action text,p_school uuid,p_year uuid,p_class uuid,p_period uuid,p_student uuid,
 p_expected_digest text DEFAULT NULL,p_expected_council uuid DEFAULT NULL,p_expected_snapshot uuid DEFAULT NULL,p_data jsonb DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE actor uuid:=auth.uid(); authority record; principal_mandate uuid; admin_id uuid; dossier uuid; approval record; council record; frozen record;
 ctx jsonb; decision jsonb; snapshot uuid; projection jsonb; expected jsonb; photodata text; guard text; state text;
BEGIN
 IF p_action IS NULL OR p_action NOT IN ('read','propose_council','freeze','source') OR p_school IS NULL OR p_year IS NULL OR p_class IS NULL OR p_period IS NULL OR p_student IS NULL
 THEN RAISE EXCEPTION 'R25_DOCUMENT_REQUEST' USING ERRCODE='22023';END IF;
 PERFORM schoolnet_private.s4g6b25_session(p_action IN ('propose_council','freeze'));
 IF NOT EXISTS(SELECT 1 FROM auth.users u WHERE u.id=actor AND NOT coalesce(u.is_anonymous,false) AND u.email_confirmed_at IS NOT NULL)
 THEN RAISE EXCEPTION 'R25_ACTOR_DENIED' USING ERRCODE='42501';END IF;
 IF p_action IN ('propose_council','read') AND public.get_my_role()::text='teacher' THEN
  SELECT * INTO STRICT authority FROM schoolnet_private.s4g4_draft_authority(p_school,p_period,p_class,p_student,NULL);
  IF authority.yr IS DISTINCT FROM p_year THEN RAISE EXCEPTION 'R25_SCOPE_DENIED' USING ERRCODE='42501';END IF; principal_mandate:=authority.mandate_id;
 ELSE
  PERFORM schoolnet_private.c3c3_require_school_admin(p_school);
  SELECT m.id INTO STRICT admin_id FROM public.schoolnet_school_memberships m WHERE m.school_id=p_school AND m.user_id=actor AND m.member_role='school_admin' AND m.status='active' AND m.revoked_at IS NULL;
  IF p_action='propose_council' THEN RAISE EXCEPTION 'R25_PRINCIPAL_REQUIRED' USING ERRCODE='42501';END IF;
 END IF;
 IF p_action IN ('propose_council','freeze') THEN
  IF current_setting('transaction_isolation')<>'read committed' THEN RAISE EXCEPTION 'R25_RETRY' USING ERRCODE='40001';END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(p_school::text||':'||p_year::text||':'||p_class::text||':'||p_period::text||':'||p_student::text,8252026));
  IF admin_id IS NOT NULL THEN
   PERFORM schoolnet_private.c3c3_require_school_admin(p_school);
   PERFORM 1 FROM public.schoolnet_school_memberships m WHERE m.id=admin_id AND m.status='active' AND m.revoked_at IS NULL FOR SHARE;
   IF NOT FOUND THEN RAISE EXCEPTION 'R25_ACTOR_DENIED' USING ERRCODE='42501';END IF;
  ELSE
   SELECT * INTO STRICT authority FROM schoolnet_private.s4g4_draft_authority(p_school,p_period,p_class,p_student,NULL);
   IF authority.yr IS DISTINCT FROM p_year THEN RAISE EXCEPTION 'R25_SCOPE_DENIED' USING ERRCODE='42501';END IF; principal_mandate:=authority.mandate_id;
  END IF;
 END IF;
 guard:=schoolnet_private.r25_operational_open_guard(p_school,p_year,p_class,p_period,p_student);
 IF guard<>'READY_FOR_ROLE_CHECKS' OR NOT schoolnet_private.s4g4_student_current(p_school,p_class,p_year,p_student)
 THEN RAISE EXCEPTION 'R25_SCOPE_BLOCKED:%',guard USING ERRCODE='42501';END IF;
 SELECT d.id INTO dossier FROM schoolnet_private.r25_op_dossiers d WHERE d.school_id=p_school AND d.year_id=p_year AND d.class_id=p_class AND d.period_id=p_period AND d.student_id=p_student;
 SELECT e.* INTO approval FROM schoolnet_private.r25_op_events e WHERE e.dossier_id=dossier AND e.kind<>'visa' ORDER BY seq DESC LIMIT 1;
 IF approval.kind IS DISTINCT FROM 'approved' THEN RAISE EXCEPTION 'R25_PEDAGOGY_APPROVAL_REQUIRED' USING ERRCODE='42501';END IF;
 ctx:=schoolnet_private.r25_op_document_context(p_school,p_year,p_class,p_period,p_student,dossier,approval.id);
 SELECT e.* INTO council FROM schoolnet_private.r25_op_document_events e WHERE e.dossier_id=dossier AND e.approval_id=approval.id AND e.kind='council' ORDER BY seq DESC LIMIT 1;
 SELECT e.* INTO frozen FROM schoolnet_private.r25_op_document_events e WHERE e.dossier_id=dossier AND e.approval_id=approval.id AND e.kind='frozen' ORDER BY seq DESC LIMIT 1;
 state:=CASE WHEN frozen.id IS NOT NULL AND frozen.source_digest IS DISTINCT FROM ctx->>'contextDigest' THEN 'frozen_source_changed'
  WHEN frozen.id IS NOT NULL THEN 'frozen'
  WHEN council.id IS NOT NULL AND council.source_digest=ctx->>'contextDigest' THEN 'council_recorded'
  ELSE 'council_required' END;
 IF p_action='read' THEN
  RETURN jsonb_build_object('scope',jsonb_build_object('schoolId',p_school,'schoolYearId',p_year,'classId',p_class,'periodId',p_period,'studentId',p_student),
   'dossierId',dossier,'approvalId',approval.id,'state',state,'contextDigest',ctx->>'contextDigest','ranking',ctx->'ranking',
   'attendance',ctx->'attendance','identity',(ctx->'identity')-'enrollmentDigest',
   'councilId',council.id,'council',council.payload,'snapshotId',frozen.id,
   'canPropose',admin_id IS NULL AND frozen.id IS NULL AND principal_mandate::text=ctx->>'principalMandateId',
   'canFreeze',admin_id IS NOT NULL AND state='council_recorded' AND council.actor_id<>actor AND schoolnet_private.s4g1_principal_effective(council.authority_id)
    AND ctx->'ranking'->>'state'='ready' AND ctx->'attendance'->>'state' IN ('observed','no_sessions'),
   'documentKind','OPERATIONAL_UNSIGNED');
 END IF;
 IF p_action='source' THEN
  IF admin_id IS NULL OR frozen.id IS NULL OR p_expected_snapshot IS DISTINCT FROM frozen.id OR state<>'frozen'
   OR NOT schoolnet_private.s4g1_principal_effective(council.authority_id)
   OR NOT EXISTS(SELECT 1 FROM public.schoolnet_school_memberships m JOIN public.profiles p ON p.id=m.user_id AND p.role::text='school_admin'
     WHERE m.id=frozen.authority_id AND m.school_id=p_school AND m.user_id=frozen.actor_id AND m.member_role='school_admin' AND m.status='active' AND m.revoked_at IS NULL)
  THEN RAISE EXCEPTION 'R25_DOCUMENT_SOURCE_DENIED' USING ERRCODE='42501';END IF;
  projection:=schoolnet_private.r25_op_build_document(approval.id,frozen.id,ctx,council.id);
  IF projection IS DISTINCT FROM frozen.payload->'projection' THEN RAISE EXCEPTION 'R25_FROZEN_SOURCE_CHANGED' USING ERRCODE='40001';END IF;
  expected:=jsonb_build_object('schoolId',p_school,'schoolYearId',p_year,'classId',p_class,'periodId',p_period,'studentId',p_student,
   'caseId',dossier,'snapshotId',frozen.id,'sourceDigest',schoolnet_private.r25_op_hash(projection),'documentRevision',(SELECT count(*) FROM schoolnet_private.r25_op_document_events e WHERE e.dossier_id=dossier AND e.kind='frozen' AND e.seq<=frozen.seq),'documentKind','OPERATIONAL_UNSIGNED');
  IF ctx->'identity'->>'photoState'='recorded' THEN
   SELECT regexp_replace(encode(i.photo_bytes,'base64'),'[[:space:]]','','g') INTO STRICT photodata FROM schoolnet_private.school_student_identity_events i
    WHERE i.id=(ctx->'identity'->>'recordId')::uuid AND i.school_id=p_school AND i.student_id=p_student AND i.school_year_id=p_year
      AND encode(sha256(i.photo_bytes),'hex')=ctx->'identity'->>'photoSha256';
  END IF;
  RETURN jsonb_build_object('source',expected||jsonb_build_object('caseState','approved','projection',projection,'photoBase64',photodata),
   'expected',expected,'sourceText',projection::text);
 END IF;
 IF frozen.id IS NOT NULL OR p_expected_digest IS DISTINCT FROM ctx->>'contextDigest' OR p_expected_council IS DISTINCT FROM council.id
 THEN RAISE EXCEPTION 'R25_DOCUMENT_STALE' USING ERRCODE='40001';END IF;
 IF p_action='propose_council' THEN
  IF admin_id IS NOT NULL OR principal_mandate::text IS DISTINCT FROM ctx->>'principalMandateId'
  THEN RAISE EXCEPTION 'R25_PRINCIPAL_REQUIRED' USING ERRCODE='42501';END IF;
  decision:=schoolnet_private.r25_op_council_validate(p_data,p_school,p_year,p_period);
  INSERT INTO schoolnet_private.r25_op_document_events(dossier_id,approval_id,actor_id,authority_id,kind,source_digest,payload)
  VALUES(dossier,approval.id,actor,principal_mandate,'council',ctx->>'contextDigest',decision) RETURNING id INTO snapshot;
 ELSE
  IF admin_id IS NULL OR state<>'council_recorded' OR council.actor_id=actor OR NOT schoolnet_private.s4g1_principal_effective(council.authority_id)
   OR ctx->'ranking'->>'state' IS DISTINCT FROM 'ready' OR ctx->'attendance'->>'state' NOT IN ('observed','no_sessions')
  THEN RAISE EXCEPTION 'R25_DOCUMENT_REQUIREMENTS' USING ERRCODE='42501';END IF;
  IF jsonb_typeof(p_data) IS DISTINCT FROM 'object' OR (SELECT count(*) FROM jsonb_object_keys(p_data))<>2
   OR p_data->'identityConfirmed' IS DISTINCT FROM 'true'::jsonb OR jsonb_typeof(p_data->'noSessionsAcknowledged') IS DISTINCT FROM 'boolean'
   OR (ctx->'attendance'->>'state'='no_sessions' AND p_data->'noSessionsAcknowledged' IS DISTINCT FROM 'true'::jsonb)
  THEN RAISE EXCEPTION 'R25_CONFIRMATION_REQUIRED' USING ERRCODE='22023';END IF;
  IF (SELECT count(*) FROM schoolnet_private.r25_op_document_events e WHERE e.dossier_id=dossier AND e.kind='frozen')>=50 THEN RAISE EXCEPTION 'R25_REVISION_LIMIT' USING ERRCODE='22023';END IF;
  snapshot:=gen_random_uuid();
  projection:=schoolnet_private.r25_op_build_document(approval.id,snapshot,ctx,council.id);
  INSERT INTO schoolnet_private.r25_op_document_events(id,dossier_id,approval_id,actor_id,authority_id,kind,source_digest,council_id,payload)
  VALUES(snapshot,dossier,approval.id,actor,admin_id,'frozen',ctx->>'contextDigest',council.id,
   jsonb_build_object('projection',projection,'confirmation',p_data,'sourceDigest',schoolnet_private.r25_op_hash(projection)));
 END IF;
 RETURN jsonb_build_object('eventId',snapshot,'action',p_action,'dossierId',dossier);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_r25_operational_api.document(text,uuid,uuid,uuid,uuid,uuid,text,uuid,uuid,jsonb) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_r25_operational_document(
 p_action text,p_school uuid,p_year uuid,p_class uuid,p_period uuid,p_student uuid,
 p_expected_digest text DEFAULT NULL,p_expected_council uuid DEFAULT NULL,p_expected_snapshot uuid DEFAULT NULL,p_data jsonb DEFAULT NULL
) RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_r25_operational_api.document(p_action,p_school,p_year,p_class,p_period,p_student,p_expected_digest,p_expected_council,p_expected_snapshot,p_data);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_r25_operational_document(text,uuid,uuid,uuid,uuid,uuid,text,uuid,uuid,jsonb) FROM PUBLIC,anon,authenticated,service_role;
