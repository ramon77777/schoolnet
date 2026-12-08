-- B2.6-B CANDIDATE ONLY. Canonical enrollment registry, no second numbering system.
-- Creation remains blocked until the historical year registry is reconciled.
BEGIN;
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
COMMIT;
