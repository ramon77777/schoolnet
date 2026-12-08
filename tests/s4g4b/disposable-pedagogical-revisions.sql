-- S4-G.4-B2: disposable pedagogical corrections/decisions only, never hosted.
-- Reuses D5 document_revision, D3k snapshots/cases/events, G4A live drafts.
-- The legacy D3k and D7 policy guard still blocks publication and PDF.
DO $guard$
BEGIN
 IF to_regprocedure('schoolnet_private.s4g4b_live_source(uuid,uuid,uuid,uuid)') IS NULL
 OR to_regprocedure('public.schoolnet_bulletin_v2_prototype_restart_revision(uuid,integer,text)') IS NULL
 OR (SELECT count(*) FROM public.schoolnet_schools)<>2
 OR (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_cases)<>0
 THEN RAISE EXCEPTION 'S4G4B2_FRESH_DISPOSABLE_ONLY'; END IF;
END $guard$;

-- Policy/snapshot integrity is checked in both the new decision and resubmit path.
CREATE FUNCTION schoolnet_private.s4g4b_current_snapshot(c schoolnet_private.school_bulletin_v2_cases)
RETURNS schoolnet_private.school_bulletin_v2_snapshots
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE s schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'S4G4B2_DENIED' USING ERRCODE='42501'; END IF;
 PERFORM schoolnet_private.s4g4_read_scope(c.school_id,c.period_id,c.class_id);
 SELECT x.* INTO s FROM schoolnet_private.school_bulletin_v2_snapshots x
 JOIN schoolnet_private.school_bulletin_v2_policy_versions p ON p.id=x.policy_id AND p.school_id=x.school_id
 WHERE x.id=c.snapshot_id AND x.school_id=c.school_id AND x.school_year_id=c.school_year_id AND x.class_id=c.class_id
 AND x.period_id=c.period_id AND x.student_id=c.student_id AND x.document_revision=c.document_revision
 AND p.school_year_id=c.school_year_id AND p.class_id=c.class_id AND p.period_id=c.period_id AND p.status='approved'
 AND p.required_fields='["subject_appreciations","general_appreciation"]'::jsonb
 AND x.source_projection->>'projection'='schoolnet_v2_pedagogical_draft_v1'
 AND x.source_digest=encode(sha256(convert_to(x.source_projection::text,'UTF8')),'hex');
 IF NOT FOUND THEN RAISE EXCEPTION 'S4G4B2_POLICY_OR_SNAPSHOT_INVALID' USING ERRCODE='42501'; END IF;
 RETURN s;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g4b_current_snapshot(schoolnet_private.school_bulletin_v2_cases) FROM PUBLIC,anon,authenticated;

CREATE FUNCTION schoolnet_private.s4g4b_has_grant(p_school uuid,p_actor uuid,p_cap text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $f$
 SELECT auth.uid() IS NOT NULL AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_grants g
 WHERE g.school_id=p_school AND g.user_id=p_actor AND g.capability=p_cap
 AND g.mandate_verified AND g.revoked_at IS NULL AND g.valid_from<=now() AND g.valid_until>now());
$f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g4b_has_grant(uuid,uuid,text) FROM PUBLIC,anon,authenticated;

CREATE FUNCTION schoolnet_private.s4g4b_decide(p_case uuid,p_action text,p_version integer,p_key text,p_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; s schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE;
 actor uuid:=auth.uid(); prior schoolnet_private.school_bulletin_v2_events%ROWTYPE; live jsonb; next_state text; reason text; k text;
BEGIN
 IF actor IS NULL OR public.get_my_role()::text IS DISTINCT FROM 'school_admin'
 OR p_action IS NULL OR p_action NOT IN ('approval_granted','approval_refused','correction_requested')
 OR p_version IS NULL OR p_version<1 OR p_key IS NULL OR char_length(p_key) NOT BETWEEN 8 AND 100
 THEN RAISE EXCEPTION 'S4G4B2_DECISION_DENIED' USING ERRCODE='42501'; END IF;
 reason:=NULLIF(btrim(p_reason),'');
 IF p_action='approval_granted' AND reason IS NOT NULL OR p_action<>'approval_granted' AND (reason IS NULL OR length(reason) NOT BETWEEN 5 AND 2000)
 THEN RAISE EXCEPTION 'S4G4B2_REASON_INVALID' USING ERRCODE='22023'; END IF;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case;
 IF NOT FOUND THEN RAISE EXCEPTION 'S4G4B2_DECISION_DENIED' USING ERRCODE='42501'; END IF;
 PERFORM schoolnet_private.c3c3_require_school_admin(c.school_id);
 IF NOT schoolnet_private.s4g4b_has_grant(c.school_id,actor,'decide') THEN RAISE EXCEPTION 'S4G4B2_DECIDE_GRANT_REQUIRED' USING ERRCODE='42501'; END IF;
 -- Class then case lock: same order as resubmission and designation.
 PERFORM 1 FROM public.classes WHERE id=c.class_id FOR UPDATE;
 SELECT * INTO STRICT c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case FOR UPDATE;
 IF c.requester_id IS NULL OR c.requester_id=actor OR NOT schoolnet_private.s4g4b_has_grant(c.school_id,actor,'decide')
 THEN RAISE EXCEPTION 'S4G4B2_SEPARATION_REQUIRED' USING ERRCODE='42501'; END IF;
 s:=schoolnet_private.s4g4b_current_snapshot(c);
 k:='pedagogical-decision:'||p_key;
 SELECT * INTO prior FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND idempotency_key=k;
 IF FOUND THEN
  IF prior.actor_id<>actor OR prior.action<>p_action OR prior.from_version<>p_version OR prior.reason IS DISTINCT FROM reason
  THEN RAISE EXCEPTION 'S4G4B2_IDEMPOTENCY_CONFLICT' USING ERRCODE='42501'; END IF;
  RETURN jsonb_build_object('caseId',c.id,'state',prior.to_state,'version',prior.to_version,'replayed',true);
 END IF;
 IF c.row_version<>p_version THEN RAISE EXCEPTION 'S4G4B2_STALE_VERSION' USING ERRCODE='PT409'; END IF;
 IF c.state<>'submitted' AND NOT (p_action='correction_requested' AND c.state IN ('approved','authorized_for_publication')
 AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_publications x WHERE x.case_id=c.id))
 THEN RAISE EXCEPTION 'S4G4B2_INVALID_STATE' USING ERRCODE='42501'; END IF;
 IF p_action='approval_granted' THEN
  -- Corrections may be requested even if source/mandate changed. Approval may not.
  IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_class_principal_mandates d
   WHERE d.id::text=s.source_projection->>'principalMandateId' AND d.teacher_id=c.requester_id
   AND d.school_id=c.school_id AND d.class_id=c.class_id AND d.school_year_id=c.school_year_id AND schoolnet_private.s4g1_principal_effective(d.id))
   OR NOT schoolnet_private.s4g4b_has_grant(c.school_id,c.requester_id,'submit')
  THEN RAISE EXCEPTION 'S4G4B2_REQUESTER_REVOKED' USING ERRCODE='42501'; END IF;
  live:=schoolnet_private.s4g4b_live_source(c.school_id,c.period_id,c.class_id,c.student_id);
  IF encode(sha256(convert_to(live::text,'UTF8')),'hex') IS DISTINCT FROM s.source_digest
  THEN RAISE EXCEPTION 'S4G4B2_OBSOLETE_SOURCE' USING ERRCODE='42501'; END IF;
 END IF;
 next_state:=CASE p_action WHEN 'approval_granted' THEN 'approved' WHEN 'approval_refused' THEN 'refused' ELSE 'correction_requested' END;
 UPDATE schoolnet_private.school_bulletin_v2_cases SET state=next_state,row_version=row_version+1,updated_at=clock_timestamp(),
 approver_id=CASE WHEN p_action='approval_granted' THEN actor ELSE NULL END,publication_authorizer_id=NULL WHERE id=c.id;
 INSERT INTO schoolnet_private.school_bulletin_v2_events(school_id,case_id,actor_id,action,from_state,to_state,from_version,to_version,idempotency_key,reason,created_at)
 VALUES(c.school_id,c.id,actor,p_action,c.state,next_state,c.row_version,c.row_version+1,k,reason,
 GREATEST(clock_timestamp(),(SELECT max(e.created_at)+interval '1 microsecond' FROM schoolnet_private.school_bulletin_v2_events e WHERE e.case_id=c.id)));
 RETURN jsonb_build_object('caseId',c.id,'state',next_state,'version',c.row_version+1,'replayed',false);
END $f$;

CREATE FUNCTION schoolnet_private.s4g4b_resubmit(p_case uuid,p_version integer,p_key text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; s schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE;
 actor uuid:=auth.uid(); prior schoolnet_private.school_bulletin_v2_events%ROWTYPE; live jsonb; digest text;
 new_snapshot uuid; k text; event_time timestamptz;
BEGIN
 IF actor IS NULL OR public.get_my_role()::text IS DISTINCT FROM 'teacher' OR p_version IS NULL OR p_version<1
 OR p_key IS NULL OR char_length(p_key) NOT BETWEEN 8 AND 100
 THEN RAISE EXCEPTION 'S4G4B2_RESUBMIT_DENIED' USING ERRCODE='42501'; END IF;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case;
 IF NOT FOUND OR NOT schoolnet_private.s4g1_is_class_principal(c.school_id,c.class_id,c.school_year_id)
 OR NOT schoolnet_private.s4g4b_has_grant(c.school_id,actor,'submit')
 THEN RAISE EXCEPTION 'S4G4B2_RESUBMIT_DENIED' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM public.classes WHERE id=c.class_id FOR UPDATE;
 SELECT * INTO STRICT c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case FOR UPDATE;
 IF NOT schoolnet_private.s4g1_is_class_principal(c.school_id,c.class_id,c.school_year_id)
 OR NOT schoolnet_private.s4g4b_has_grant(c.school_id,actor,'submit')
 OR NOT schoolnet_private.s4g4_student_current(c.school_id,c.class_id,c.school_year_id,c.student_id)
 THEN RAISE EXCEPTION 'S4G4B2_RESUBMIT_DENIED' USING ERRCODE='42501'; END IF;
 s:=schoolnet_private.s4g4b_current_snapshot(c);
 k:='pedagogical-resubmit:'||p_key;
 SELECT * INTO prior FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND idempotency_key=k;
 IF FOUND THEN
  IF prior.actor_id<>actor OR prior.action<>'review_submitted' OR prior.from_version<>p_version+1
  OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_class_principal_mandates d
   WHERE d.id::text=s.source_projection->>'principalMandateId' AND d.teacher_id=actor AND schoolnet_private.s4g1_principal_effective(d.id))
  THEN RAISE EXCEPTION 'S4G4B2_IDEMPOTENCY_CONFLICT' USING ERRCODE='42501'; END IF;
  RETURN jsonb_build_object('caseId',c.id,'state',prior.to_state,'version',prior.to_version,'replayed',true);
 END IF;
 IF c.row_version<>p_version THEN RAISE EXCEPTION 'S4G4B2_STALE_VERSION' USING ERRCODE='PT409'; END IF;
 IF c.state NOT IN ('correction_requested','refused') OR c.document_revision>=50
 THEN RAISE EXCEPTION 'S4G4B2_INVALID_STATE' USING ERRCODE='42501'; END IF;
 live:=schoolnet_private.s4g4b_live_source(c.school_id,c.period_id,c.class_id,c.student_id);
 digest:=encode(sha256(convert_to(live::text,'UTF8')),'hex');
 IF digest=s.source_digest THEN RAISE EXCEPTION 'S4G4B2_NO_NEW_SOURCE' USING ERRCODE='PT422'; END IF;
 INSERT INTO schoolnet_private.school_bulletin_v2_snapshots(school_id,school_year_id,class_id,period_id,student_id,policy_id,source_projection,source_digest,document_revision)
 VALUES(c.school_id,c.school_year_id,c.class_id,c.period_id,c.student_id,s.policy_id,live,digest,c.document_revision+1) RETURNING id INTO new_snapshot;
 UPDATE schoolnet_private.school_bulletin_v2_cases SET snapshot_id=new_snapshot,document_revision=document_revision+1,
 state='submitted',row_version=row_version+2,requester_id=actor,approver_id=NULL,publication_authorizer_id=NULL,updated_at=clock_timestamp() WHERE id=c.id;
 event_time:=GREATEST(clock_timestamp(),(SELECT max(e.created_at)+interval '1 microsecond' FROM schoolnet_private.school_bulletin_v2_events e WHERE e.case_id=c.id));
 INSERT INTO schoolnet_private.school_bulletin_v2_events(school_id,case_id,actor_id,action,from_state,to_state,from_version,to_version,idempotency_key,created_at)
 VALUES(c.school_id,c.id,actor,'revision_started',c.state,'draft',c.row_version,c.row_version+1,'pedagogical-revision:'||p_key,event_time),
 (c.school_id,c.id,actor,'review_submitted','draft','submitted',c.row_version+1,c.row_version+2,k,event_time+interval '1 microsecond');
 RETURN jsonb_build_object('caseId',c.id,'state','submitted','version',c.row_version+2,'replayed',false);
END $f$;

-- Read the frozen record, rather than presenting the editable live draft as the submitted version.
CREATE FUNCTION schoolnet_private.s4g4b_case_read(p_school uuid,p_period uuid,p_class uuid,p_student uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE yr uuid; actor uuid:=auth.uid(); principal boolean; can_submit boolean; can_decide boolean;
 c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; s schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE; history jsonb; result jsonb;
BEGIN
 yr:=schoolnet_private.s4g4_read_scope(p_school,p_period,p_class);
 IF NOT schoolnet_private.s4g4_student_current(p_school,p_class,yr,p_student) THEN RAISE EXCEPTION 'S4G4B2_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 principal:=schoolnet_private.s4g1_is_class_principal(p_school,p_class,yr);
 can_submit:=principal AND schoolnet_private.s4g4b_has_grant(p_school,actor,'submit');
 can_decide:=public.get_my_role()::text='school_admin' AND schoolnet_private.s4g4b_has_grant(p_school,actor,'decide');
 IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_policy_versions p
 WHERE p.school_id=p_school AND p.school_year_id=yr AND p.class_id=p_class AND p.period_id=p_period AND p.status='approved'
 AND p.required_fields='["subject_appreciations","general_appreciation"]'::jsonb)
 THEN RAISE EXCEPTION 'S4G4B2_POLICY_REQUIRED' USING ERRCODE='42501'; END IF;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases x WHERE x.school_id=p_school AND x.school_year_id=yr
 AND x.class_id=p_class AND x.period_id=p_period AND x.student_id=p_student;
 IF FOUND THEN
  s:=schoolnet_private.s4g4b_current_snapshot(c);
  SELECT COALESCE(jsonb_agg(jsonb_build_object('action',e.action,'version',e.to_version,'reason',e.reason,'createdAt',e.created_at,
  'authorName',COALESCE(NULLIF(btrim(p.full_name),''),'Responsable')) ORDER BY e.to_version),'[]'::jsonb) INTO history
  FROM schoolnet_private.school_bulletin_v2_events e JOIN public.profiles p ON p.id=e.actor_id WHERE e.case_id=c.id AND e.school_id=p_school;
  result:=jsonb_build_object('caseId',c.id,'state',c.state,'version',c.row_version,'documentRevision',c.document_revision,
    'snapshot',s.source_projection-'sourceEvidenceDigest'-'principalMandateId','history',history);
 END IF;
 RETURN jsonb_build_object('schoolId',p_school,'schoolYearId',yr,'classId',p_class,'periodId',p_period,'studentId',p_student,
  'canSubmit',can_submit,'canDecide',can_decide AND (c.requester_id IS DISTINCT FROM actor),'case',result);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g4b_decide(uuid,text,integer,text,text),schoolnet_private.s4g4b_resubmit(uuid,integer,text),
 schoolnet_private.s4g4b_case_read(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4g4b_decide(uuid,text,integer,text,text),schoolnet_private.s4g4b_resubmit(uuid,integer,text),
 schoolnet_private.s4g4b_case_read(uuid,uuid,uuid,uuid) TO authenticated;
CREATE FUNCTION public.schoolnet_bulletin_v2_prototype_pedagogical_decide(p_case_id uuid,p_action text,p_expected_version integer,p_idempotency_key text,p_reason text)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g4b_decide(p_case_id,p_action,p_expected_version,p_idempotency_key,p_reason);
$f$;
CREATE FUNCTION public.schoolnet_bulletin_v2_prototype_principal_resubmit(p_case_id uuid,p_expected_version integer,p_idempotency_key text)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g4b_resubmit(p_case_id,p_expected_version,p_idempotency_key);
$f$;
CREATE FUNCTION public.schoolnet_bulletin_v2_prototype_pedagogical_case(p_school_id uuid,p_period_id uuid,p_class_id uuid,p_student_id uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g4b_case_read(p_school_id,p_period_id,p_class_id,p_student_id);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_v2_prototype_pedagogical_decide(uuid,text,integer,text,text),
 public.schoolnet_bulletin_v2_prototype_principal_resubmit(uuid,integer,text),public.schoolnet_bulletin_v2_prototype_pedagogical_case(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.schoolnet_bulletin_v2_prototype_pedagogical_decide(uuid,text,integer,text,text),
 public.schoolnet_bulletin_v2_prototype_principal_resubmit(uuid,integer,text),public.schoolnet_bulletin_v2_prototype_pedagogical_case(uuid,uuid,uuid,uuid) TO authenticated;
