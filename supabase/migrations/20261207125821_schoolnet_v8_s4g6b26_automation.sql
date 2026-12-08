-- SCHOOLNET V8 B2.6 coordinated additive installation (2026-12-07).
-- Approved source commit d0bf626e5fdbd755fb8b8469263ddb305f044754.
-- s4g6b26a_auto_references 4e77ca4f3530d7a0812baaf6fb713a1c82ff51af
-- s4g6b26b_enrollment_bridge ba004214e86892f5fa88ee722146e41b221cbda2
-- s4g6b26d_suggestion_rules 9699c97b02cdd9ae1a44793d496d05d060cc78fc
BEGIN;

-- B2.6-A: additive candidate, NOT installed. Existing B2.5 and R1/R2 unchanged.
-- Exact references derived from stable existing primary keys, no counter or new table.

SET LOCAL lock_timeout='4s';
SET LOCAL statement_timeout='30s';
CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_identity_save_auto(
 p_school_id uuid,p_period_id uuid,p_class_id uuid,p_student_id uuid,p_expected_event_id uuid,p_identity jsonb,p_photo_action text,p_photo_base64 text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
DECLARE current_data jsonb; ref text;
BEGIN
 -- Existing read checks the live authenticated session, scope and grant.
 current_data:=public.schoolnet_bulletin_v2_pilot_identity_attendance(p_school_id,p_period_id,p_class_id,p_student_id);
 IF current_data->'identity'->'canEdit' IS DISTINCT FROM 'true'::jsonb THEN RAISE EXCEPTION 'B26_IDENTITY_DENIED' USING ERRCODE='42501';END IF;
 IF current_data->'identity'->>'recordId' IS DISTINCT FROM p_expected_event_id::text THEN RAISE EXCEPTION 'B26_IDENTITY_CHANGED' USING ERRCODE='PT409';END IF;
 IF jsonb_typeof(p_identity) IS DISTINCT FROM 'object' OR NOT(p_identity ? 'sourceReference') THEN RAISE EXCEPTION 'B26_IDENTITY_FIELDS' USING ERRCODE='22023';END IF;
 IF p_identity->>'sourceReference'='AUTO' THEN
  -- Keep a verified earlier documentary reference. Otherwise issue an internal
  -- annual dossier identifier, not a national matricule or proof of the document.
  ref:=COALESCE(current_data->'identity'->>'sourceReference','SN-DOS-'||replace(p_school_id::text,'-','')||'-'||replace(current_data->>'schoolYearId','-','')||'-'||replace(p_student_id::text,'-',''));
  p_identity:=jsonb_set(p_identity,'{sourceReference}',to_jsonb(ref));
 END IF;
 -- All original field, actor, session, expected version and photo checks remain.
 RETURN public.schoolnet_bulletin_v2_pilot_identity_save(p_school_id,p_period_id,p_class_id,p_student_id,p_expected_event_id,p_identity,p_photo_action,p_photo_base64);
END $f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_v2_pilot_identity_save_auto(uuid,uuid,uuid,uuid,uuid,jsonb,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.schoolnet_bulletin_v2_pilot_identity_save_auto(uuid,uuid,uuid,uuid,uuid,jsonb,text,text) TO authenticated;

CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_council_action_auto(
 p_school_id uuid,p_period_id uuid,p_class_id uuid,p_student_id uuid,p_action text,p_expected_event_id uuid,p_expected_digest text,p_decision jsonb,p_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
DECLARE current_data jsonb; ref text; council_day text;
BEGIN
 IF p_action='proposed' THEN
  current_data:=public.schoolnet_bulletin_v2_pilot_council(p_school_id,p_period_id,p_class_id,p_student_id);
  IF current_data->'canPropose' IS DISTINCT FROM 'true'::jsonb THEN RAISE EXCEPTION 'B26_COUNCIL_DENIED' USING ERRCODE='42501';END IF;
  IF jsonb_typeof(p_decision) IS DISTINCT FROM 'object' OR NOT(p_decision ? 'reference') OR p_decision->>'reference' IS DISTINCT FROM 'AUTO' THEN RAISE EXCEPTION 'B26_COUNCIL_FIELDS' USING ERRCODE='22023';END IF;
  council_day:=p_decision->>'councilDate';
  IF council_day IS NULL OR council_day !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN RAISE EXCEPTION 'B26_COUNCIL_DATE' USING ERRCODE='22023';END IF;
  -- Same class, grading period and actual council date = same internal PV identifier.
  -- Class and period UUIDs are already unique primary keys. No truncation/collision.
  ref:='SN-PV-'||replace(p_class_id::text,'-','')||'-'||replace(p_period_id::text,'-','')||'-'||replace(council_day,'-','');
  p_decision:=jsonb_set(p_decision,'{reference}',to_jsonb(ref));
 END IF;
 RETURN public.schoolnet_bulletin_v2_pilot_council_action(p_school_id,p_period_id,p_class_id,p_student_id,p_action,p_expected_event_id,p_expected_digest,p_decision,p_reason);
END $f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_v2_pilot_council_action_auto(uuid,uuid,uuid,uuid,text,uuid,text,jsonb,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.schoolnet_bulletin_v2_pilot_council_action_auto(uuid,uuid,uuid,uuid,text,uuid,text,jsonb,text) TO authenticated;
NOTIFY pgrst,'reload schema';

-- B2.6-B CANDIDATE ONLY. Canonical enrollment registry, no second numbering system.
-- Creation remains blocked until the historical year registry is reconciled.

SET LOCAL lock_timeout='4s';
SET LOCAL statement_timeout='45s';
CREATE FUNCTION schoolnet_private.s4g6b26_enrollment(p_school uuid,p_period uuid,p_class uuid,p_student uuid,p_action text,p_enrolled_on date,p_admission_type text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE actor uuid:=auth.uid(); claims jsonb:=auth.jwt(); sess uuid; yr uuid; control jsonb; y public.school_years%ROWTYPE; e public.student_enrollments%ROWTYPE;
 allowed boolean; aligned boolean; rollover_ready boolean; state text; blocker text; number_value text;
BEGIN
 IF actor IS NULL OR p_action IS NULL OR p_action NOT IN ('read','create') OR claims->>'sub' IS DISTINCT FROM actor::text OR claims->>'role' IS DISTINCT FROM 'authenticated'
 OR COALESCE(claims->>'session_id','') !~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$' OR COALESCE(claims->>'exp','') !~ '^[0-9]{1,12}$'
 OR current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'B26_ENROLLMENT_DENIED' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.s4g6a_scope(p_school,p_period,p_class,p_student);
 control:=schoolnet_private.s4g6b24_read(p_school,p_period,p_class,p_student);
 allowed:=COALESCE(control->'identity'->'canEdit'='true'::jsonb AND public.get_my_role()::text='school_admin' AND schoolnet_private.s4g4b_has_grant(p_school,actor,'decide'),false);
 IF NOT allowed THEN RAISE EXCEPTION 'B26_ENROLLMENT_DENIED' USING ERRCODE='42501';END IF;
 sess:=(claims->>'session_id')::uuid;
 PERFORM 1 FROM auth.sessions s JOIN auth.users u ON u.id=s.user_id WHERE s.id=sess AND s.user_id=actor AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) AND (u.banned_until IS NULL OR u.banned_until<clock_timestamp()) AND u.deleted_at IS NULL FOR SHARE OF s,u;
 IF NOT FOUND OR (claims->>'exp')::bigint<=extract(epoch FROM clock_timestamp()) THEN RAISE EXCEPTION 'B26_ENROLLMENT_SESSION' USING ERRCODE='42501';END IF;
 IF p_action='read' THEN
  IF p_enrolled_on IS NOT NULL OR p_admission_type IS NOT NULL THEN RAISE EXCEPTION 'B26_ENROLLMENT_FIELDS' USING ERRCODE='22023';END IF;
 ELSE
  -- Pilot-only bounded lock. Never wait behind year changes or source mutations.
  BEGIN
   LOCK TABLE public.class_students,public.classes,public.profiles,public.school_years,public.schoolnet_school_memberships,public.schoolnet_school_student_class_assignments,public.schoolnet_schools IN SHARE MODE NOWAIT;
   LOCK TABLE public.student_enrollments IN SHARE ROW EXCLUSIVE MODE NOWAIT;
   LOCK TABLE schoolnet_private.school_bulletin_v2_grants,schoolnet_private.school_grading_periods,schoolnet_private.school_student_identity_events IN SHARE MODE NOWAIT;
  EXCEPTION WHEN lock_not_available THEN RAISE EXCEPTION 'B26_ENROLLMENT_BUSY' USING ERRCODE='PT409';END;
  PERFORM schoolnet_private.s4g6a_scope(p_school,p_period,p_class,p_student);
  control:=schoolnet_private.s4g6b24_read(p_school,p_period,p_class,p_student);
  IF control->'identity'->'canEdit' IS DISTINCT FROM 'true'::jsonb OR public.get_my_role()::text IS DISTINCT FROM 'school_admin' OR NOT COALESCE(schoolnet_private.s4g4b_has_grant(p_school,actor,'decide'),false) OR (claims->>'exp')::bigint<=extract(epoch FROM clock_timestamp()) THEN RAISE EXCEPTION 'B26_ENROLLMENT_DENIED' USING ERRCODE='42501';END IF;
 END IF;
 yr:=schoolnet_private.s4g4_read_scope(p_school,p_period,p_class);
 SELECT * INTO STRICT y FROM public.school_years WHERE id=yr;
 SELECT * INTO e FROM public.student_enrollments x WHERE x.student_id=p_student AND x.school_year_id=yr;
 aligned:=y.is_current AND current_date BETWEEN y.starts_on AND y.ends_on
  AND (SELECT count(*) FROM public.school_years WHERE is_current)=1
  AND (SELECT count(*) FROM public.school_years WHERE current_date BETWEEN starts_on AND ends_on)=1
  AND NOT EXISTS(SELECT 1 FROM public.student_enrollments x WHERE x.status::text='active' AND x.school_year_id<>yr);
 rollover_ready:=to_regclass('public.school_year_rollover_decisions') IS NOT NULL AND to_regclass('public.school_year_rollover_runs') IS NOT NULL
 AND to_regprocedure('public.admin_finalize_school_year_rollover(uuid,uuid,text)') IS NOT NULL
 AND EXISTS(SELECT 1 FROM pg_trigger WHERE tgrelid='public.school_years'::regclass AND tgname='trg_schoolnet_guard_school_year_rollover' AND tgenabled IN ('O','A') AND NOT tgisinternal);
 blocker:=CASE WHEN NOT aligned THEN 'year_alignment_required' WHEN NOT rollover_ready THEN 'rollover_not_installed' ELSE NULL END;
 IF e.id IS NOT NULL THEN
  IF e.class_id=p_class AND e.status::text='active' AND NULLIF(btrim(e.enrollment_number),'') IS NOT NULL THEN state:='registered';number_value:=e.enrollment_number;
  ELSE state:='conflict';blocker:='existing_enrollment_conflict';END IF;
 ELSIF EXISTS(SELECT 1 FROM public.class_students cs JOIN public.classes c ON c.id=cs.class_id WHERE cs.student_id=p_student AND (c.school_year_id=yr OR (c.school_year_id IS NULL AND c.school_year=y.name))) THEN state:='conflict';blocker:='existing_enrollment_conflict';
 ELSIF blocker IS NOT NULL THEN state:='blocked';
 ELSIF control->'identity'->>'recordId' IS NULL THEN state:='blocked';blocker:='identity_required';
 ELSE state:='missing';END IF;
 IF p_action='create' THEN
  IF state<>'missing' OR blocker IS NOT NULL THEN RAISE EXCEPTION 'B26_ENROLLMENT_NOT_READY' USING ERRCODE='PT409';END IF;
  IF p_enrolled_on IS NULL OR p_enrolled_on<y.starts_on OR p_enrolled_on>least(current_date,y.ends_on)
   OR p_admission_type IS NULL OR p_admission_type NOT IN ('new','continuing','transfer','reentry')
  THEN RAISE EXCEPTION 'B26_ENROLLMENT_FIELDS' USING ERRCODE='22023';END IF;
  -- Only INSERT a real confirmed registration. Existing trigger allocates
  -- enrollment_number and logs its event. No V1 class/profile synchronization.
  INSERT INTO public.student_enrollments(student_id,school_year_id,class_id,status,enrolled_on,admission_type,created_by,updated_by)
  VALUES(p_student,yr,p_class,'active',p_enrolled_on,p_admission_type,actor,actor) RETURNING * INTO e;
  IF NULLIF(btrim(e.enrollment_number),'') IS NULL THEN RAISE EXCEPTION 'B26_ENROLLMENT_NUMBER_MISSING';END IF;
  state:='registered';number_value:=e.enrollment_number;blocker:=NULL;
 END IF;
 RETURN jsonb_build_object('schoolId',p_school,'schoolYearId',yr,'classId',p_class,'periodId',p_period,'studentId',p_student,
  'state',state,'blocker',blocker,'enrollmentNumber',number_value,
  'yearStart',y.starts_on,'yearEnd',y.ends_on,'today',current_date,
  'enrolledOn',CASE WHEN state='registered' THEN e.enrolled_on END,
  'admissionType',CASE WHEN state='registered' THEN e.admission_type END,
  'canCreate',state='missing' AND blocker IS NULL);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g6b26_enrollment(uuid,uuid,uuid,uuid,text,date,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4g6b26_enrollment(uuid,uuid,uuid,uuid,text,date,text) TO authenticated;
CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_enrollment(p_school_id uuid,p_period_id uuid,p_class_id uuid,p_student_id uuid,p_action text,p_enrolled_on date,p_admission_type text)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g6b26_enrollment(p_school_id,p_period_id,p_class_id,p_student_id,p_action,p_enrolled_on,p_admission_type);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_v2_pilot_enrollment(uuid,uuid,uuid,uuid,text,date,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.schoolnet_bulletin_v2_pilot_enrollment(uuid,uuid,uuid,uuid,text,date,text) TO authenticated;
NOTIFY pgrst,'reload schema';

-- B2.6-D CANDIDATE ONLY. Advisory templates, independent of approved bulletin policies.

SET LOCAL lock_timeout='4s';
SET LOCAL statement_timeout='45s';
CREATE TABLE schoolnet_private.school_bulletin_v2_suggestion_versions(
 school_id uuid NOT NULL, school_year_id uuid NOT NULL, class_id uuid NOT NULL, period_id uuid NOT NULL,
 version integer NOT NULL CHECK(version>0), policy jsonb NOT NULL CHECK(jsonb_typeof(policy)='object'),
 actor_id uuid NOT NULL, created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(school_id,school_year_id,class_id,period_id,version)
);
ALTER TABLE schoolnet_private.school_bulletin_v2_suggestion_versions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE schoolnet_private.school_bulletin_v2_suggestion_versions FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER s4g6b26_suggestions_immutable BEFORE UPDATE OR DELETE ON schoolnet_private.school_bulletin_v2_suggestion_versions FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4d3k_immutable();
CREATE FUNCTION schoolnet_private.s4g6b26_validate_suggestions(v jsonb)
RETURNS boolean LANGUAGE plpgsql IMMUTABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
DECLARE b jsonb; d jsonb; n numeric; previous numeric:=-1; i integer:=0; a numeric; e numeric; c numeric;
BEGIN
 IF jsonb_typeof(v) IS DISTINCT FROM 'object' THEN RETURN false;END IF;
 IF NOT(v ?& ARRAY['bands','distinctions']) OR (SELECT count(*) FROM jsonb_object_keys(v))<>2 OR jsonb_typeof(v->'bands') IS DISTINCT FROM 'array' OR jsonb_typeof(v->'distinctions') IS DISTINCT FROM 'object' THEN RETURN false;END IF;
 IF jsonb_array_length(v->'bands')<>6 OR octet_length(v::text)>12000 THEN RETURN false;END IF;
 FOR b IN SELECT value FROM jsonb_array_elements(v->'bands') LOOP
  IF jsonb_typeof(b) IS DISTINCT FROM 'object' THEN RETURN false;END IF;
  IF NOT(b ?& ARRAY['min','text']) OR (SELECT count(*) FROM jsonb_object_keys(b))<>2 OR jsonb_typeof(b->'min') IS DISTINCT FROM 'number' OR jsonb_typeof(b->'text') IS DISTINCT FROM 'string' THEN RETURN false;END IF;
  n:=(b->>'min')::numeric;
  IF n<0 OR n>20 OR n<>round(n,2) OR (i=0 AND n<>0) OR n<=previous OR char_length(b->>'text')>300 OR (b->>'text') !~ '[^[:space:]]' THEN RETURN false;END IF;
  previous:=n;i:=i+1;
 END LOOP;
 d:=v->'distinctions';
 IF NOT(d ?& ARRAY['enabled','honorRoll','encouragement','congratulations']) OR (SELECT count(*) FROM jsonb_object_keys(d))<>4 OR jsonb_typeof(d->'enabled') IS DISTINCT FROM 'boolean' OR jsonb_typeof(d->'honorRoll') IS DISTINCT FROM 'number' OR jsonb_typeof(d->'encouragement') IS DISTINCT FROM 'number' OR jsonb_typeof(d->'congratulations') IS DISTINCT FROM 'number' THEN RETURN false;END IF;
 a:=(d->>'honorRoll')::numeric;e:=(d->>'encouragement')::numeric;c:=(d->>'congratulations')::numeric;
 RETURN a>0 AND a<e AND e<c AND c<=20 AND a=round(a,2) AND e=round(e,2) AND c=round(c,2);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g6b26_validate_suggestions(jsonb) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION schoolnet_private.s4g6b26_suggestions(p_school uuid,p_period uuid,p_class uuid,p_student uuid,p_action text,p_expected integer,p_policy jsonb)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET lock_timeout='2s' AS $f$
DECLARE actor uuid:=auth.uid(); claims jsonb:=auth.jwt(); sess uuid; expires bigint; yr uuid; controls jsonb; editable boolean; current_row schoolnet_private.school_bulletin_v2_suggestion_versions%ROWTYPE;
BEGIN
 PERFORM schoolnet_private.s4g6a_scope(p_school,p_period,p_class,p_student);
 IF actor IS NULL OR p_action IS NULL OR p_action NOT IN ('read','save') OR claims->>'sub' IS DISTINCT FROM actor::text OR claims->>'role' IS DISTINCT FROM 'authenticated'
 OR COALESCE(claims->>'session_id','') !~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$' OR COALESCE(claims->>'exp','') !~ '^[0-9]{1,12}$' OR current_setting('transaction_isolation')<>'read committed' THEN RAISE EXCEPTION 'B26_SUGGESTIONS_DENIED' USING ERRCODE='42501';END IF;
 sess:=(claims->>'session_id')::uuid;expires:=(claims->>'exp')::bigint;
 PERFORM 1 FROM auth.sessions s JOIN auth.users u ON u.id=s.user_id WHERE s.id=sess AND s.user_id=actor AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) AND (u.banned_until IS NULL OR u.banned_until<clock_timestamp()) AND u.deleted_at IS NULL FOR SHARE OF s,u;
 IF NOT FOUND OR expires<=extract(epoch FROM clock_timestamp()) THEN RAISE EXCEPTION 'B26_SUGGESTIONS_SESSION_DENIED' USING ERRCODE='42501';END IF;
 IF p_action='save' THEN
  PERFORM pg_advisory_xact_lock(hashtextextended(p_school::text||':'||p_class::text||':'||p_period::text,84626));
 END IF;
 yr:=schoolnet_private.s4g4_read_scope(p_school,p_period,p_class);
 controls:=schoolnet_private.s4g4b_case_read(p_school,p_period,p_class,p_student);
 editable:=COALESCE(controls->'canDecide'='true'::jsonb AND public.get_my_role()::text='school_admin' AND schoolnet_private.s4g4b_has_grant(p_school,actor,'decide'),false);
 IF NOT editable AND NOT COALESCE(controls->'canSubmit'='true'::jsonb AND schoolnet_private.s4g4b_has_grant(p_school,actor,'submit'),false) THEN RAISE EXCEPTION 'B26_SUGGESTIONS_DENIED' USING ERRCODE='42501';END IF;
 SELECT * INTO current_row FROM schoolnet_private.school_bulletin_v2_suggestion_versions x WHERE x.school_id=p_school AND x.school_year_id=yr AND x.class_id=p_class AND x.period_id=p_period ORDER BY x.version DESC LIMIT 1;
 IF p_action='read' THEN
  IF p_expected IS NOT NULL OR p_policy IS NOT NULL THEN RAISE EXCEPTION 'B26_SUGGESTIONS_FIELDS' USING ERRCODE='22023';END IF;
 ELSE
  IF NOT editable THEN RAISE EXCEPTION 'B26_SUGGESTIONS_DENIED' USING ERRCODE='42501';END IF;
  IF p_expected IS DISTINCT FROM COALESCE(current_row.version,0) THEN RAISE EXCEPTION 'B26_SUGGESTIONS_CHANGED' USING ERRCODE='PT409';END IF;
  IF NOT schoolnet_private.s4g6b26_validate_suggestions(p_policy) THEN RAISE EXCEPTION 'B26_SUGGESTIONS_FIELDS' USING ERRCODE='22023';END IF;
  IF current_row.policy IS NOT DISTINCT FROM p_policy THEN RAISE EXCEPTION 'B26_SUGGESTIONS_UNCHANGED' USING ERRCODE='PT422';END IF;
  INSERT INTO schoolnet_private.school_bulletin_v2_suggestion_versions(school_id,school_year_id,class_id,period_id,version,policy,actor_id)
  VALUES(p_school,yr,p_class,p_period,COALESCE(current_row.version,0)+1,p_policy,actor) RETURNING * INTO current_row;
 END IF;
 RETURN jsonb_build_object('schoolId',p_school,'schoolYearId',yr,'classId',p_class,'periodId',p_period,'version',COALESCE(current_row.version,0),'policy',current_row.policy,'updatedAt',current_row.created_at,'canEdit',editable);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g6b26_suggestions(uuid,uuid,uuid,uuid,text,integer,jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4g6b26_suggestions(uuid,uuid,uuid,uuid,text,integer,jsonb) TO authenticated;
CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_suggestion_rules(p_school_id uuid,p_period_id uuid,p_class_id uuid,p_student_id uuid,p_action text,p_expected_version integer,p_policy jsonb)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g6b26_suggestions(p_school_id,p_period_id,p_class_id,p_student_id,p_action,p_expected_version,p_policy);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_v2_pilot_suggestion_rules(uuid,uuid,uuid,uuid,text,integer,jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.schoolnet_bulletin_v2_pilot_suggestion_rules(uuid,uuid,uuid,uuid,text,integer,jsonb) TO authenticated;
NOTIFY pgrst,'reload schema';

COMMIT;
