-- S4-G.6-B2.3: nonofficial council decision record, strictly bounded hosted pilot.
BEGIN;
SET LOCAL lock_timeout='4s';
SET LOCAL statement_timeout='60s';
DO $guard$
BEGIN
 IF to_regclass('schoolnet_private.school_bulletin_v2_council_events') IS NOT NULL
 OR to_regclass('schoolnet_private.school_bulletin_v2_subject_visa_events') IS NULL
 OR to_regclass('schoolnet_private.school_bulletin_v2_publications') IS NOT NULL
 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_cases WHERE school_id='815e981c-b28a-4007-8f1a-7c5d53b7923e' AND class_id='87c9efab-0a3d-4926-b713-cea0e35c0e32' AND student_id='3610b265-040c-48b8-8a52-15da7d2185be' AND period_id='1908827c-7349-442c-9ff8-8ff33835636e' AND state='approved' AND document_revision=1 AND row_version=3)
 THEN RAISE EXCEPTION 'S4G6B23_PREFLIGHT';END IF;
END $guard$;

-- One explicit decision per category, including "none"; never inferred from marks.
CREATE TABLE schoolnet_private.school_bulletin_v2_council_events(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 school_id uuid NOT NULL REFERENCES public.schoolnet_schools(id) CHECK(school_id='815e981c-b28a-4007-8f1a-7c5d53b7923e'),
 school_year_id uuid NOT NULL REFERENCES public.school_years(id) CHECK(school_year_id='9583e1c8-528e-42f8-ac43-197da5a988d0'),
 class_id uuid NOT NULL REFERENCES public.classes(id) CHECK(class_id='87c9efab-0a3d-4926-b713-cea0e35c0e32'),
 period_id uuid NOT NULL REFERENCES schoolnet_private.school_grading_periods(id) CHECK(period_id='1908827c-7349-442c-9ff8-8ff33835636e'),
 student_id uuid NOT NULL REFERENCES public.profiles(id) CHECK(student_id='3610b265-040c-48b8-8a52-15da7d2185be'),
 actor_id uuid NOT NULL REFERENCES public.profiles(id),
 actor_name text NOT NULL CHECK(char_length(btrim(actor_name)) BETWEEN 1 AND 500),
 principal_mandate_id uuid NOT NULL REFERENCES schoolnet_private.school_class_principal_mandates(id),
 sequence_no integer NOT NULL CHECK(sequence_no BETWEEN 1 AND 100),
 action text NOT NULL CHECK(action IN ('proposed','confirmed','returned')),
 previous_id uuid UNIQUE REFERENCES schoolnet_private.school_bulletin_v2_council_events(id),
 source_digest text NOT NULL CHECK(source_digest ~ '^[0-9a-f]{64}$'),
 council_date date NOT NULL,
 reference text NOT NULL CHECK(char_length(btrim(reference)) BETWEEN 3 AND 120),
 appreciation text NOT NULL CHECK(char_length(btrim(appreciation)) BETWEEN 1 AND 1000),
 distinction text NOT NULL CHECK(distinction IN ('none','honor_roll','honor_encouragement','honor_congratulations')),
 work_sanction text NOT NULL CHECK(work_sanction IN ('none','warning','reprimand')),
 attendance_sanction text NOT NULL CHECK(attendance_sanction IN ('none','warning','reprimand')),
 reason text,
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK((action='proposed' AND actor_id='d93e36b4-c161-4855-a825-8978ecd7b744') OR (action IN ('confirmed','returned') AND actor_id='616cd60a-5d06-4451-8e85-9fcc583f2774')),
 CHECK((action='returned' AND reason IS NOT NULL AND char_length(btrim(reason)) BETWEEN 5 AND 2000) OR (action<>'returned' AND reason IS NULL)),
 CHECK((sequence_no=1 AND previous_id IS NULL AND action='proposed') OR (sequence_no>1 AND previous_id IS NOT NULL)),
 UNIQUE(school_id,school_year_id,class_id,period_id,student_id,sequence_no)
);
ALTER TABLE schoolnet_private.school_bulletin_v2_council_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE schoolnet_private.school_bulletin_v2_council_events FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER s4g6b23_immutable BEFORE UPDATE OR DELETE ON schoolnet_private.school_bulletin_v2_council_events
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4d3k_immutable();

-- Private evidence includes exactly the live dossier, displayed ranking, and
-- current individual visa events. Not an official act, nor a full cohort freeze.
CREATE FUNCTION schoolnet_private.s4g6b23_source(p_school uuid,p_period uuid,p_class uuid,p_student uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE yr uuid; dossier jsonb; ranking jsonb; visas jsonb; evidence jsonb; mandate uuid;
BEGIN
 PERFORM schoolnet_private.s4g6a_scope(p_school,p_period,p_class,p_student);
 yr:=schoolnet_private.s4g4_read_scope(p_school,p_period,p_class);
 BEGIN
  dossier:=schoolnet_private.s4g4b_live_source(p_school,p_period,p_class,p_student);
 EXCEPTION WHEN insufficient_privilege THEN
  IF SQLERRM NOT IN ('S4G4B_PRINCIPAL_REQUIRED','S4G4B_INCOMPLETE_RESULTS','S4G4B_APPRECIATIONS_REQUIRED','S4D3B_CURRICULUM_NOT_APPROVED','S4D3B_INACTIVE_EXPECTED_SUBJECT') THEN RAISE;END IF;
  RETURN jsonb_build_object('state','dossier_incomplete','digest',NULL,'mandateId',NULL);
 END;
 ranking:=schoolnet_private.s4g6b21_ranking_preview(p_school,p_period,p_class,p_student);
 IF ranking->>'state' IS DISTINCT FROM 'ready' THEN RETURN jsonb_build_object('state','ranking_pending','digest',NULL,'mandateId',NULL);END IF;
 visas:=schoolnet_private.s4g6b22_read(p_school,p_period,p_class,p_student,NULL);
 IF jsonb_array_length(visas->'subjects')<>jsonb_array_length(dossier->'subjects')
 OR EXISTS(SELECT 1 FROM jsonb_array_elements(visas->'subjects') v WHERE v->>'visaState' IS DISTINCT FROM 'valid')
 OR EXISTS(SELECT 1 FROM jsonb_array_elements(dossier->'subjects') s WHERE NOT EXISTS(SELECT 1 FROM jsonb_array_elements(visas->'subjects') v WHERE v->>'subjectId'=s->>'subjectId'))
 THEN RETURN jsonb_build_object('state','subject_visas_pending','digest',NULL,'mandateId',NULL);END IF;
 SELECT jsonb_agg(jsonb_build_object('id',x.id,'subject',x.subject_id,'digest',x.source_digest,'teacher',x.teacher_id) ORDER BY x.subject_id)
 INTO evidence FROM (
  SELECT DISTINCT ON (e.subject_id) e.* FROM schoolnet_private.school_bulletin_v2_subject_visa_events e
  WHERE e.school_id=p_school AND e.school_year_id=yr AND e.class_id=p_class AND e.period_id=p_period AND e.student_id=p_student
  AND EXISTS(SELECT 1 FROM jsonb_array_elements(dossier->'subjects') s WHERE s->>'subjectId'=e.subject_id::text)
  ORDER BY e.subject_id,e.sequence_no DESC
 ) x WHERE x.action='signed';
 IF evidence IS NULL OR jsonb_array_length(evidence)<>jsonb_array_length(dossier->'subjects')
 THEN RETURN jsonb_build_object('state','subject_visas_pending','digest',NULL,'mandateId',NULL);END IF;
 mandate:=(dossier->>'principalMandateId')::uuid;
 RETURN jsonb_build_object('state','ready','mandateId',mandate,'digest',
 encode(sha256(convert_to(jsonb_build_object('rule','PILOT_COUNCIL_V1','dossier',dossier,'ranking',ranking,'subjectVisas',evidence)::text,'UTF8')),'hex'));
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g6b23_source(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.s4g6b23_read(p_school uuid,p_period uuid,p_class uuid,p_student uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE yr uuid; src jsonb; e schoolnet_private.school_bulletin_v2_council_events%ROWTYPE;
 principal boolean; admin boolean; state text; ready boolean; history jsonb;
BEGIN
 PERFORM schoolnet_private.s4g6a_scope(p_school,p_period,p_class,p_student);
 yr:=schoolnet_private.s4g4_read_scope(p_school,p_period,p_class);
 principal:=schoolnet_private.s4g1_is_class_principal(p_school,p_class,yr) AND schoolnet_private.s4g4b_has_grant(p_school,auth.uid(),'submit');
 admin:=public.get_my_role()::text='school_admin' AND schoolnet_private.s4g4b_has_grant(p_school,auth.uid(),'decide');
 src:=schoolnet_private.s4g6b23_source(p_school,p_period,p_class,p_student);
 ready:=src->>'state'='ready';
 SELECT * INTO e FROM schoolnet_private.school_bulletin_v2_council_events x WHERE x.school_id=p_school AND x.school_year_id=yr AND x.class_id=p_class AND x.period_id=p_period AND x.student_id=p_student
 ORDER BY x.sequence_no DESC LIMIT 1;
 state:=CASE WHEN e.id IS NULL THEN 'none' WHEN e.action='returned' THEN 'returned'
 WHEN NOT ready OR e.source_digest IS DISTINCT FROM src->>'digest' THEN 'stale' ELSE e.action END;
 SELECT COALESCE(jsonb_agg(jsonb_build_object('eventId',x.id,'sequence',x.sequence_no,'action',x.action,'actorName',x.actor_name,'createdAt',x.created_at,'reason',x.reason) ORDER BY x.sequence_no),'[]'::jsonb)
 INTO history FROM schoolnet_private.school_bulletin_v2_council_events x WHERE x.school_id=p_school AND x.school_year_id=yr AND x.class_id=p_class AND x.period_id=p_period AND x.student_id=p_student;
 RETURN jsonb_build_object('schoolId',p_school,'schoolYearId',yr,'classId',p_class,'periodId',p_period,'studentId',p_student,
 'previewOnly',true,'sourceState',src->>'state','state',state,'expectedDigest',CASE WHEN ready THEN src->>'digest' ELSE NULL END,
 'canPropose',COALESCE(principal AND ready AND state IN ('none','returned') AND COALESCE(e.sequence_no,0)<100,false),
 'canConfirm',COALESCE(admin AND state='proposed' AND e.actor_id<>auth.uid() AND e.sequence_no<100,false),
 'canReturn',COALESCE(admin AND state IN ('proposed','confirmed','stale') AND e.sequence_no<100,false),
 'eventId',e.id,'decision',CASE WHEN e.id IS NOT NULL THEN jsonb_build_object('councilDate',e.council_date,'reference',e.reference,'appreciation',e.appreciation,
 'distinction',e.distinction,'workSanction',e.work_sanction,'attendanceSanction',e.attendance_sanction) ELSE NULL END,'history',history);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g6b23_read(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4g6b23_read(uuid,uuid,uuid,uuid) TO authenticated;
CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_council(p_school_id uuid,p_period_id uuid,p_class_id uuid,p_student_id uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g6b23_read(p_school_id,p_period_id,p_class_id,p_student_id);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_v2_pilot_council(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.schoolnet_bulletin_v2_pilot_council(uuid,uuid,uuid,uuid) TO authenticated;

CREATE FUNCTION schoolnet_private.s4g6b23_write(p_school uuid,p_period uuid,p_class uuid,p_student uuid,p_action text,p_expected_event uuid,p_expected_digest text,p_decision jsonb,p_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE actor uuid:=auth.uid(); claims jsonb:=auth.jwt(); sess uuid; expires bigint; yr uuid; actor_name text;
 controls jsonb; e schoolnet_private.school_bulletin_v2_council_events%ROWTYPE; mandate uuid; digest text; decision jsonb; new_id uuid; date_value date;
BEGIN
 PERFORM schoolnet_private.s4g6a_scope(p_school,p_period,p_class,p_student);
 yr:=schoolnet_private.s4g4_read_scope(p_school,p_period,p_class);
 IF p_action IS NULL OR p_action NOT IN ('proposed','confirmed','returned')
 OR (p_action='proposed' AND actor IS DISTINCT FROM 'd93e36b4-c161-4855-a825-8978ecd7b744'::uuid)
 OR (p_action<>'proposed' AND actor IS DISTINCT FROM '616cd60a-5d06-4451-8e85-9fcc583f2774'::uuid)
 OR claims->>'sub' IS DISTINCT FROM actor::text OR claims->>'role' IS DISTINCT FROM 'authenticated'
 OR COALESCE(claims->>'session_id','') !~ '^[0-9a-fA-F-]{36}$' OR COALESCE(claims->>'exp','') !~ '^[0-9]{1,12}$'
 OR current_setting('transaction_isolation')<>'read committed'
 THEN RAISE EXCEPTION 'S4G6B23_WRITE_DENIED' USING ERRCODE='42501';END IF;
 sess:=(claims->>'session_id')::uuid;expires:=(claims->>'exp')::bigint;
 PERFORM pg_advisory_xact_lock(hashtextextended(p_school::text||':'||p_period::text||':'||p_class::text||':'||p_student::text,84623));
 PERFORM 1 FROM auth.sessions s JOIN auth.users u ON u.id=s.user_id WHERE s.id=sess AND s.user_id=actor
 AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) AND (u.banned_until IS NULL OR u.banned_until<clock_timestamp()) AND u.deleted_at IS NULL FOR SHARE OF s,u;
 IF NOT FOUND OR expires<=extract(epoch FROM clock_timestamp()) THEN RAISE EXCEPTION 'S4G6B23_SESSION_DENIED' USING ERRCODE='42501';END IF;
 controls:=schoolnet_private.s4g6b23_read(p_school,p_period,p_class,p_student);
 SELECT * INTO e FROM schoolnet_private.school_bulletin_v2_council_events x WHERE x.school_id=p_school AND x.school_year_id=yr AND x.class_id=p_class AND x.period_id=p_period AND x.student_id=p_student ORDER BY x.sequence_no DESC LIMIT 1;
 IF e.id IS DISTINCT FROM p_expected_event THEN RAISE EXCEPTION 'S4G6B23_EVENT_CHANGED' USING ERRCODE='PT409';END IF;
 IF p_action='proposed' THEN
  IF controls->'canPropose' IS DISTINCT FROM 'true'::jsonb THEN RAISE EXCEPTION 'S4G6B23_PROPOSAL_DENIED' USING ERRCODE='42501';END IF;
  IF p_reason IS NOT NULL OR jsonb_typeof(p_decision) IS DISTINCT FROM 'object' OR NOT (p_decision ?& ARRAY['councilDate','reference','appreciation','distinction','workSanction','attendanceSanction'])
  OR (SELECT count(*) FROM jsonb_object_keys(p_decision))<>6
  OR EXISTS(SELECT 1 FROM jsonb_each(p_decision) j WHERE jsonb_typeof(j.value)<>'string')
  OR p_decision->>'councilDate' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
  OR char_length(btrim(p_decision->>'reference')) NOT BETWEEN 3 AND 120 OR char_length(btrim(p_decision->>'appreciation')) NOT BETWEEN 1 AND 1000
  OR p_decision->>'distinction' NOT IN ('none','honor_roll','honor_encouragement','honor_congratulations')
  OR p_decision->>'workSanction' NOT IN ('none','warning','reprimand') OR p_decision->>'attendanceSanction' NOT IN ('none','warning','reprimand')
  THEN RAISE EXCEPTION 'S4G6B23_INVALID_DECISION' USING ERRCODE='22023';END IF;
  date_value:=(p_decision->>'councilDate')::date;
  IF date_value<(SELECT starts_on FROM schoolnet_private.school_grading_periods WHERE id=p_period) OR date_value>current_date
  THEN RAISE EXCEPTION 'S4G6B23_INVALID_DATE' USING ERRCODE='22023';END IF;
  decision:=p_decision;
  SELECT a.mandate_id INTO STRICT mandate FROM schoolnet_private.s4g4_draft_authority(p_school,p_period,p_class,p_student,NULL) a;
  digest:=controls->>'expectedDigest';
 ELSIF p_action='confirmed' THEN
  IF controls->'canConfirm' IS DISTINCT FROM 'true'::jsonb THEN RAISE EXCEPTION 'S4G6B23_CONFIRMATION_DENIED' USING ERRCODE='42501';END IF;
  IF p_decision IS NOT NULL OR p_reason IS NOT NULL THEN RAISE EXCEPTION 'S4G6B23_INVALID_DECISION' USING ERRCODE='22023';END IF;
  decision:=controls->'decision';mandate:=e.principal_mandate_id;digest:=controls->>'expectedDigest';date_value:=e.council_date;
 ELSE
  IF controls->'canReturn' IS DISTINCT FROM 'true'::jsonb THEN RAISE EXCEPTION 'S4G6B23_RETURN_DENIED' USING ERRCODE='42501';END IF;
  IF p_decision IS NOT NULL OR p_expected_digest IS NOT NULL OR p_reason IS NULL OR char_length(btrim(p_reason)) NOT BETWEEN 5 AND 2000
  THEN RAISE EXCEPTION 'S4G6B23_RETURN_REASON' USING ERRCODE='22023';END IF;
  decision:=controls->'decision';mandate:=e.principal_mandate_id;digest:=e.source_digest;date_value:=e.council_date;
 END IF;
 IF p_action<>'returned' AND (digest IS NULL OR p_expected_digest IS DISTINCT FROM digest) THEN RAISE EXCEPTION 'S4G6B23_SOURCE_CHANGED' USING ERRCODE='PT409';END IF;
 SELECT NULLIF(btrim(full_name),'') INTO actor_name FROM public.profiles WHERE id=actor;
 IF actor_name IS NULL THEN RAISE EXCEPTION 'S4G6B23_ACTOR_NAME' USING ERRCODE='42501';END IF;
 INSERT INTO schoolnet_private.school_bulletin_v2_council_events(school_id,school_year_id,class_id,period_id,student_id,actor_id,actor_name,principal_mandate_id,
 sequence_no,action,previous_id,source_digest,council_date,reference,appreciation,distinction,work_sanction,attendance_sanction,reason)
 VALUES(p_school,yr,p_class,p_period,p_student,actor,actor_name,mandate,COALESCE(e.sequence_no,0)+1,p_action,e.id,digest,date_value,
 btrim(decision->>'reference'),btrim(decision->>'appreciation'),decision->>'distinction',decision->>'workSanction',decision->>'attendanceSanction',btrim(p_reason))
 RETURNING id INTO new_id;
 RETURN jsonb_build_object('eventId',new_id,'action',p_action);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g6b23_write(uuid,uuid,uuid,uuid,text,uuid,text,jsonb,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4g6b23_write(uuid,uuid,uuid,uuid,text,uuid,text,jsonb,text) TO authenticated;
CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_council_action(p_school_id uuid,p_period_id uuid,p_class_id uuid,p_student_id uuid,p_action text,p_expected_event_id uuid,p_expected_digest text,p_decision jsonb,p_reason text)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g6b23_write(p_school_id,p_period_id,p_class_id,p_student_id,p_action,p_expected_event_id,p_expected_digest,p_decision,p_reason);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_v2_pilot_council_action(uuid,uuid,uuid,uuid,text,uuid,text,jsonb,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.schoolnet_bulletin_v2_pilot_council_action(uuid,uuid,uuid,uuid,text,uuid,text,jsonb,text) TO authenticated;
NOTIFY pgrst,'reload schema';
COMMIT;
