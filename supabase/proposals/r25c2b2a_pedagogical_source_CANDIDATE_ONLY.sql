-- R2.5-C.2-B.2-A CANDIDATE ONLY. Private live pedagogical projection.
-- No production migration, grant, policy/case/visa writer, or change to R2.
-- Existing fixed physical ledgers are deliberately NOT widened in this file.
BEGIN;
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='60s';
CREATE TABLE schoolnet_private.school_bulletin_r25_pedagogical_scopes (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 school_id uuid NOT NULL REFERENCES public.schoolnet_schools(id) ON DELETE RESTRICT,
 configuration_id uuid NOT NULL,
 school_year_id uuid NOT NULL REFERENCES public.school_years(id) ON DELETE RESTRICT,
 class_id uuid NOT NULL REFERENCES public.classes(id) ON DELETE RESTRICT,
 period_id uuid NOT NULL REFERENCES schoolnet_private.school_grading_periods(id) ON DELETE RESTRICT,
 student_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 principal_id uuid NOT NULL REFERENCES schoolnet_private.school_class_principal_mandates(id) ON DELETE RESTRICT,
 teacher_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 teacher_membership_id uuid NOT NULL REFERENCES public.schoolnet_school_memberships(id) ON DELETE RESTRICT,
 teacher_assigned_at timestamptz NOT NULL,
 approver_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 approver_membership_id uuid NOT NULL REFERENCES public.schoolnet_school_memberships(id) ON DELETE RESTRICT,
 approver_assigned_at timestamptz NOT NULL,
 subject_ids uuid[] NOT NULL CHECK(cardinality(subject_ids) BETWEEN 1 AND 2 AND array_position(subject_ids,NULL) IS NULL),
 created_by uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 reason text NOT NULL CHECK(char_length(btrim(reason)) BETWEEN 5 AND 500),
 valid_from timestamptz NOT NULL,
 valid_until timestamptz NOT NULL,
 CHECK(valid_until>valid_from AND valid_until<=valid_from+interval '7 days'),
 CHECK(teacher_id<>approver_id AND student_id NOT IN (teacher_id,approver_id)),
 -- Explicitly exclude the original R2 pilot school. Never reinterpret it.
 CHECK(school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid),
 UNIQUE(school_id,configuration_id),
 FOREIGN KEY(school_id,configuration_id) REFERENCES schoolnet_private.school_bulletin_publication_config_versions(school_id,id)
);
ALTER TABLE schoolnet_private.school_bulletin_r25_pedagogical_scopes ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE schoolnet_private.school_bulletin_r25_pedagogical_scopes FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER r25_ped_scope_immutable BEFORE UPDATE OR DELETE ON schoolnet_private.school_bulletin_r25_pedagogical_scopes FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_config_immutable();
CREATE TRIGGER r25_ped_scope_no_truncate BEFORE TRUNCATE ON schoolnet_private.school_bulletin_r25_pedagogical_scopes FOR EACH STATEMENT EXECUTE FUNCTION schoolnet_private.r25_config_immutable();

-- Recheck both named accounts, exact membership incarnations, principal mandate,
-- approved curriculum, subjects, and class/student context. One pilot scope per
-- school/configuration version; a new configuration invalidates the old scope.
CREATE FUNCTION schoolnet_private.r25_ped_valid(s schoolnet_private.school_bulletin_r25_pedagogical_scopes)
RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT coalesce(s.id IS NOT NULL AND s.valid_from<=statement_timestamp() AND s.valid_until>statement_timestamp()
 AND s.configuration_id=(SELECT x.id FROM schoolnet_private.school_bulletin_publication_config_versions x WHERE x.school_id=s.school_id ORDER BY x.version DESC LIMIT 1)
 AND EXISTS(SELECT 1 FROM public.schoolnet_schools k JOIN public.classes c ON c.school_id=k.id JOIN schoolnet_private.school_grading_periods p ON p.school_id=k.id AND p.school_year_id=c.school_year_id WHERE k.id=s.school_id AND k.status='active' AND c.id=s.class_id AND c.school_year_id=s.school_year_id AND c.learning_context='school' AND p.id=s.period_id)
 AND schoolnet_private.s4g4_student_current(s.school_id,s.class_id,s.school_year_id,s.student_id)
 AND EXISTS(SELECT 1 FROM public.schoolnet_school_memberships m JOIN public.profiles p ON p.id=m.user_id AND p.role::text='teacher' JOIN auth.users u ON u.id=m.user_id AND u.deleted_at IS NULL AND (u.banned_until IS NULL OR u.banned_until<statement_timestamp()) AND NOT coalesce(u.is_anonymous,false) AND u.email_confirmed_at IS NOT NULL WHERE m.id=s.teacher_membership_id AND m.school_id=s.school_id AND m.user_id=s.teacher_id AND m.assigned_at=s.teacher_assigned_at AND m.status='active' AND m.revoked_at IS NULL AND m.member_role='teacher')
 AND EXISTS(SELECT 1 FROM public.schoolnet_school_memberships m JOIN public.profiles p ON p.id=m.user_id AND p.role::text='school_admin' JOIN auth.users u ON u.id=m.user_id AND u.deleted_at IS NULL AND (u.banned_until IS NULL OR u.banned_until<statement_timestamp()) AND NOT coalesce(u.is_anonymous,false) AND u.email_confirmed_at IS NOT NULL WHERE m.id=s.approver_membership_id AND m.school_id=s.school_id AND m.user_id=s.approver_id AND m.assigned_at=s.approver_assigned_at AND m.status='active' AND m.revoked_at IS NULL AND m.member_role='school_admin')
 AND EXISTS(SELECT 1 FROM schoolnet_private.school_class_principal_mandates d WHERE d.id=s.principal_id AND d.school_id=s.school_id AND d.class_id=s.class_id AND d.school_year_id=s.school_year_id AND d.teacher_id=s.teacher_id AND d.membership_id=s.teacher_membership_id AND d.membership_assigned_at=s.teacher_assigned_at AND schoolnet_private.s4g1_principal_effective(d.id))
 AND s.subject_ids=(SELECT array_agg(cs.subject_id ORDER BY cs.subject_id) FROM schoolnet_private.school_official_curricula cu JOIN schoolnet_private.school_official_curriculum_subjects cs ON cs.curriculum_id=cu.id WHERE cu.school_id=s.school_id AND cu.school_year_id=s.school_year_id AND cu.class_id=s.class_id AND cu.period_id=s.period_id AND cu.status='approved')
 AND NOT EXISTS(SELECT 1 FROM unnest(s.subject_ids) sub WHERE (SELECT count(*) FROM public.schoolnet_school_teacher_subject_assignments a WHERE a.school_id=s.school_id AND a.school_year_id=s.school_year_id AND a.class_id=s.class_id AND a.subject_id=sub AND a.status='active' AND a.revoked_at IS NULL)<>1 OR NOT EXISTS(SELECT 1 FROM public.schoolnet_school_teacher_subject_assignments a JOIN schoolnet_private.school_class_principal_mandates d ON d.id=s.principal_id JOIN public.academic_subjects x ON x.id=a.subject_id AND x.is_active AND (x.school_id IS NULL OR x.school_id=s.school_id) WHERE a.school_id=s.school_id AND a.school_year_id=s.school_year_id AND a.class_id=s.class_id AND a.subject_id=sub AND a.teacher_id=s.teacher_id AND a.status='active' AND a.revoked_at IS NULL AND (d.assignment_snapshot->>a.id::text)::timestamptz=a.assigned_at))
 ,false);
$f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_valid(schoolnet_private.school_bulletin_r25_pedagogical_scopes) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_register_ped_scope(p_school uuid,p_period uuid,p_class uuid,p_student uuid,p_principal uuid,p_approver uuid,p_config_version integer,p_days integer,p_reason text)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET lock_timeout='2s' AS $f$
DECLARE d schoolnet_private.school_class_principal_mandates%ROWTYPE; m public.schoolnet_school_memberships%ROWTYPE; s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; cfg schoolnet_private.school_bulletin_publication_config_versions%ROWTYPE; subjects uuid[]; stamped timestamptz;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_config_scope(p_school,true,true);
 IF p_school='815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid OR p_days IS NULL OR p_days NOT BETWEEN 1 AND 7 OR p_config_version IS NULL OR p_config_version<1 OR p_reason IS NULL OR char_length(btrim(p_reason)) NOT BETWEEN 5 AND 500 THEN RAISE EXCEPTION 'R25_PED_SCOPE_INVALID' USING ERRCODE='22023';END IF;
 SELECT * INTO cfg FROM schoolnet_private.school_bulletin_publication_config_versions WHERE school_id=p_school ORDER BY version DESC LIMIT 1;
 IF NOT FOUND OR cfg.version IS DISTINCT FROM p_config_version THEN RAISE EXCEPTION 'R25_PED_CONFIG' USING ERRCODE='PT409';END IF;
 SELECT * INTO d FROM schoolnet_private.school_class_principal_mandates WHERE id=p_principal AND school_id=p_school AND class_id=p_class FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_PED_SCOPE_DENIED' USING ERRCODE='42501';END IF;
 SELECT sm.* INTO STRICT m FROM public.schoolnet_school_memberships sm WHERE sm.school_id=p_school AND sm.user_id=p_approver AND sm.member_role='school_admin' AND sm.status='active' AND sm.revoked_at IS NULL FOR SHARE;
 SELECT array_agg(cs.subject_id ORDER BY cs.subject_id) INTO subjects FROM schoolnet_private.school_official_curricula cu JOIN schoolnet_private.school_official_curriculum_subjects cs ON cs.curriculum_id=cu.id WHERE cu.school_id=p_school AND cu.school_year_id=d.school_year_id AND cu.class_id=p_class AND cu.period_id=p_period AND cu.status='approved';
 IF subjects IS NULL OR cardinality(subjects) NOT BETWEEN 1 AND 2 OR p_approver=d.teacher_id OR p_student IS NULL THEN RAISE EXCEPTION 'R25_PED_SCOPE_DENIED' USING ERRCODE='42501';END IF;
 stamped:=statement_timestamp();
 INSERT INTO schoolnet_private.school_bulletin_r25_pedagogical_scopes(school_id,configuration_id,school_year_id,class_id,period_id,student_id,principal_id,teacher_id,teacher_membership_id,teacher_assigned_at,approver_id,approver_membership_id,approver_assigned_at,subject_ids,created_by,reason,valid_from,valid_until)
 VALUES(p_school,cfg.id,d.school_year_id,p_class,p_period,p_student,d.id,d.teacher_id,d.membership_id,d.membership_assigned_at,p_approver,m.id,m.assigned_at,subjects,auth.uid(),btrim(p_reason),stamped,stamped+make_interval(days=>p_days)) RETURNING * INTO s;
 -- Validate the exact just-created scope before committing.
 IF NOT schoolnet_private.r25_ped_valid(s) THEN RAISE EXCEPTION 'R25_PED_SCOPE_DENIED' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN s.id;
EXCEPTION WHEN no_data_found OR too_many_rows THEN RAISE EXCEPTION 'R25_PED_SCOPE_DENIED' USING ERRCODE='42501';
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_register_ped_scope(uuid,uuid,uuid,uuid,uuid,uuid,integer,integer,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_ped_scope(p_school uuid,p_period uuid,p_class uuid,p_student uuid)
RETURNS void LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE;
BEGIN
 PERFORM schoolnet_private.s4g6b25_session(false);
 SELECT x.* INTO s FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes x JOIN schoolnet_private.school_bulletin_publication_config_versions v ON v.id=x.configuration_id AND v.school_id=x.school_id WHERE x.school_id=p_school AND x.period_id=p_period AND x.class_id=p_class AND x.student_id=p_student AND auth.uid() IN (x.teacher_id,x.approver_id) ORDER BY v.version DESC LIMIT 1;
 IF NOT FOUND OR NOT schoolnet_private.r25_ped_valid(s) THEN RAISE EXCEPTION 'R25_PED_SCOPE_DENIED' USING ERRCODE='42501';END IF;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_scope(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_ped_has_grant(p_school uuid,p_actor uuid,p_cap text)
RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes s WHERE s.school_id=p_school AND auth.uid() IN (s.teacher_id,s.approver_id) AND ((p_cap='submit' AND p_actor=s.teacher_id) OR (p_cap='decide' AND p_actor=s.approver_id)) AND schoolnet_private.r25_ped_valid(s));
$f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_has_grant(uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_ped_subject_allowed(p_school uuid,p_period uuid,p_class uuid,p_student uuid,p_subject uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes s WHERE s.school_id=p_school AND s.period_id=p_period AND s.class_id=p_class AND s.student_id=p_student AND p_subject=ANY(s.subject_ids) AND auth.uid() IN (s.teacher_id,s.approver_id) AND schoolnet_private.r25_ped_valid(s));
$f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_subject_allowed(uuid,uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Derived from 20261201155247_schoolnet_v8_s4g6a_hosted_pedagogical_pilot.sql / s4g4b_live_source; calculations unchanged.
CREATE FUNCTION schoolnet_private.r25_ped_live_source(p_school uuid,p_period uuid,p_class uuid,p_student uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE yr uuid; mandate uuid; dossier jsonb;
BEGIN
 PERFORM schoolnet_private.r25_ped_scope(p_school,p_period,p_class,p_student);
 yr:=schoolnet_private.s4g4_read_scope(p_school,p_period,p_class);
 IF NOT schoolnet_private.s4g4_student_current(p_school,p_class,yr,p_student) THEN RAISE EXCEPTION 'S4G4B_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 SELECT d.id INTO mandate FROM schoolnet_private.school_class_principal_mandates d
 WHERE d.school_id=p_school AND d.class_id=p_class AND d.school_year_id=yr AND schoolnet_private.s4g1_principal_effective(d.id);
 IF NOT FOUND THEN RAISE EXCEPTION 'S4G4B_PRINCIPAL_REQUIRED' USING ERRCODE='42501'; END IF;
 dossier:=schoolnet_private.s4g4_coordination_preview(p_school,p_period,p_class,p_student);
 IF dossier->>'projection' IS DISTINCT FROM 'schoolnet_v2_pedagogical_draft_v1'
 OR dossier->>'state' IS DISTINCT FROM 'ready'
 OR dossier->'previewOnly' IS DISTINCT FROM 'true'::jsonb
 OR dossier->>'schoolId' IS DISTINCT FROM p_school::text
 OR dossier->>'schoolYearId' IS DISTINCT FROM yr::text
 OR dossier->>'classId' IS DISTINCT FROM p_class::text
 OR dossier->>'periodId' IS DISTINCT FROM p_period::text
 OR dossier->>'studentId' IS DISTINCT FROM p_student::text
 OR jsonb_typeof(dossier->'averageOn20') IS DISTINCT FROM 'number'
 OR jsonb_typeof(dossier->'subjects') IS DISTINCT FROM 'array'
 OR jsonb_typeof(dossier->'comments') IS DISTINCT FROM 'array'
 OR COALESCE((dossier->>'expectedSubjects')::integer,0)<1
 OR dossier->>'readySubjects' IS DISTINCT FROM dossier->>'expectedSubjects'
 OR jsonb_array_length(dossier->'subjects')<>(dossier->>'expectedSubjects')::integer
 THEN RAISE EXCEPTION 'S4G4B_INCOMPLETE_RESULTS' USING ERRCODE='42501'; END IF;
 IF EXISTS(SELECT 1 FROM jsonb_array_elements(dossier->'subjects') s
  WHERE NOT EXISTS(SELECT 1 FROM jsonb_array_elements(dossier->'comments') x
   WHERE x->>'subjectId'=s->>'subjectId' AND char_length(btrim(x->>'body')) BETWEEN 1 AND 1000))
 OR (SELECT count(*) FROM jsonb_array_elements(dossier->'comments') x
 WHERE x->'subjectId'='null'::jsonb AND char_length(btrim(x->>'body')) BETWEEN 1 AND 1000)<>1
 THEN RAISE EXCEPTION 'S4G4B_APPRECIATIONS_REQUIRED' USING ERRCODE='42501'; END IF;
 RETURN (dossier-'canEditGeneral')||jsonb_build_object('principalMandateId',mandate,'sourceEvidenceDigest',schoolnet_private.s4g4b_evidence_digest(p_school,p_period,p_class,p_student));

END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_live_source(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Derived from 20261201155247_schoolnet_v8_s4g6a_hosted_pedagogical_pilot.sql / s4g4b_current_snapshot; calculations unchanged.
CREATE FUNCTION schoolnet_private.r25_ped_current_snapshot(c schoolnet_private.school_bulletin_v2_cases)
RETURNS schoolnet_private.school_bulletin_v2_snapshots
LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE s schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'S4G4B2_DENIED' USING ERRCODE='42501'; END IF;
 PERFORM schoolnet_private.r25_ped_scope(c.school_id,c.period_id,c.class_id,c.student_id);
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
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_current_snapshot(schoolnet_private.school_bulletin_v2_cases) FROM PUBLIC,anon,authenticated,service_role;

-- Derived from 20261204141446_schoolnet_v8_s4g6b21_hosted_ranking_preview.sql / s4g6b21_ranking_preview; calculations unchanged.
CREATE FUNCTION schoolnet_private.r25_ped_ranking(p_school uuid,p_period uuid,p_class uuid,p_student uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE yr uuid; n integer; distinct_n integer; roster jsonb; rows jsonb; context jsonb; blocked jsonb;
BEGIN
 PERFORM schoolnet_private.r25_ped_scope(p_school,p_period,p_class,p_student);
 yr:=schoolnet_private.s4g4_read_scope(p_school,p_period,p_class);
 context:=jsonb_build_object('schoolId',p_school,'schoolYearId',yr,'classId',p_class,'periodId',p_period,
 'studentId',p_student,'previewOnly',true,'rule','COMPETITION_ROUNDED_2_V1');
 SELECT count(*),count(DISTINCT a.student_id) INTO n,distinct_n FROM public.schoolnet_school_student_class_assignments a
 WHERE a.school_id=p_school AND a.class_id=p_class AND a.school_year_id=yr AND a.status='active' AND a.revoked_at IS NULL;
 IF n>250 THEN RAISE EXCEPTION 'S4G6B21_COHORT_LIMIT' USING ERRCODE='54000';END IF;
 blocked:=jsonb_build_object('state','cohort_review','studentCount',distinct_n,'readyCount',NULL,'rank',NULL,'tied',NULL,
 'classAverage',NULL,'classMin',NULL,'classMax',NULL,'subjects','[]'::jsonb);
 roster:=schoolnet_private.s4g4_roster(p_school,p_period,p_class)->'students';
 IF n=0 OR n<>distinct_n OR jsonb_array_length(roster)<>n OR EXISTS(
 SELECT 1 FROM jsonb_array_elements(roster) x WHERE
 NOT schoolnet_private.s4g4_student_current(p_school,p_class,yr,(x->>'studentId')::uuid)
 OR EXISTS(SELECT 1 FROM public.schoolnet_school_student_class_assignments h WHERE h.student_id=(x->>'studentId')::uuid
 AND h.school_year_id=yr AND (h.school_id<>p_school OR h.class_id<>p_class))
 ) THEN RETURN context||blocked;END IF;
 BEGIN
  SELECT jsonb_agg(schoolnet_private.s4g4_student_projection(p_school,p_period,p_class,(x->>'studentId')::uuid)
    ORDER BY x->>'studentId') INTO rows FROM jsonb_array_elements(roster) x;
 EXCEPTION WHEN insufficient_privilege THEN
  IF SQLERRM='S4D3B_CURRICULUM_NOT_APPROVED' OR SQLERRM='S4D3B_INACTIVE_EXPECTED_SUBJECT'
  THEN RETURN context||(blocked||jsonb_build_object('state','not_configured'));END IF;
  RAISE;
 END;
 RETURN context||schoolnet_private.s4g6b21_rank(rows,p_student);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_ranking(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Derived from 20261204142814_schoolnet_v8_s4g6b22_subject_visa.sql / s4g6b22_source; calculations unchanged.
CREATE FUNCTION schoolnet_private.r25_ped_subject_source(p_school uuid,p_period uuid,p_class uuid,p_student uuid,p_subject uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE yr uuid; curriculum uuid; curriculum_stamp timestamptz; subject_name text;
 names jsonb; n integer; n_valid integer; a_id uuid; teacher_id uuid; teacher_name text; authority text;
 expected jsonb; evaluations jsonb; avg_result jsonb; draft schoolnet_private.school_bulletin_pedagogical_draft_events%ROWTYPE;
 enrol jsonb; base jsonb; digest text;
BEGIN
 PERFORM schoolnet_private.r25_ped_scope(p_school,p_period,p_class,p_student);
 IF NOT schoolnet_private.r25_ped_subject_allowed(p_school,p_period,p_class,p_student,p_subject) THEN RAISE EXCEPTION 'S4G6B22_SUBJECT_DENIED' USING ERRCODE='42501';END IF;
 SELECT gp.school_year_id INTO STRICT yr FROM schoolnet_private.school_grading_periods gp WHERE gp.id=p_period AND gp.school_id=p_school;
 SELECT cu.id,cu.updated_at,s.name INTO curriculum,curriculum_stamp,subject_name
 FROM schoolnet_private.school_official_curricula cu
 JOIN schoolnet_private.school_official_curriculum_subjects cs ON cs.curriculum_id=cu.id AND cs.subject_id=p_subject
 JOIN public.academic_subjects s ON s.id=cs.subject_id AND s.is_active AND (s.school_id IS NULL OR s.school_id=p_school)
 WHERE cu.school_id=p_school AND cu.school_year_id=yr AND cu.class_id=p_class AND cu.period_id=p_period AND cu.status='approved';
 IF curriculum IS NULL THEN RAISE EXCEPTION 'S4G6B22_CURRICULUM_REQUIRED' USING ERRCODE='42501';END IF;
 SELECT count(*) INTO n FROM public.schoolnet_school_teacher_subject_assignments a
 WHERE a.school_id=p_school AND a.class_id=p_class AND a.school_year_id=yr AND a.subject_id=p_subject AND a.status='active' AND a.revoked_at IS NULL;
 IF n>20 THEN RAISE EXCEPTION 'S4G6B22_ASSIGNMENT_LIMIT' USING ERRCODE='54000';END IF;
 SELECT count(*),COALESCE(jsonb_agg(q.name ORDER BY q.name,q.id),'[]'::jsonb)
 INTO n_valid,names FROM (
  SELECT a.id,NULLIF(btrim(p.full_name),'') AS name
  FROM public.schoolnet_school_teacher_subject_assignments a
  JOIN public.schoolnet_school_memberships m ON m.school_id=a.school_id AND m.user_id=a.teacher_id AND m.member_role='teacher' AND m.status='active' AND m.revoked_at IS NULL
  JOIN public.profiles p ON p.id=a.teacher_id AND p.role::text='teacher'
  WHERE a.school_id=p_school AND a.class_id=p_class AND a.school_year_id=yr AND a.subject_id=p_subject AND a.status='active' AND a.revoked_at IS NULL
  AND char_length(btrim(p.full_name)) BETWEEN 1 AND 500
 ) q;
 base:=jsonb_build_object('subjectId',p_subject,'subjectName',subject_name,'teachers',names,'averageOn20',NULL,'coefficient',NULL,
 'appreciation',NULL,'draftId',NULL,'teacherId',NULL,'assignmentId',NULL,'authorityStamp',NULL,'digest',NULL);
 IF n=0 THEN RETURN base||jsonb_build_object('state','unassigned');END IF;
 IF n<>1 OR n_valid<>1 THEN RETURN base||jsonb_build_object('state','assignment_review');END IF;
 SELECT a.id,a.teacher_id,btrim(p.full_name),
 md5(a.id::text||':'||extract(epoch from a.assigned_at)::text||':'||m.id::text||':'||extract(epoch from m.assigned_at)::text)
 INTO STRICT a_id,teacher_id,teacher_name,authority
 FROM public.schoolnet_school_teacher_subject_assignments a
 JOIN public.schoolnet_school_memberships m ON m.school_id=a.school_id AND m.user_id=a.teacher_id AND m.member_role='teacher' AND m.status='active' AND m.revoked_at IS NULL
 JOIN public.profiles p ON p.id=a.teacher_id AND p.role::text='teacher'
 WHERE a.school_id=p_school AND a.class_id=p_class AND a.school_year_id=yr AND a.subject_id=p_subject AND a.status='active' AND a.revoked_at IS NULL;
 -- Current enrollment version also belongs to the signature evidence.
 SELECT jsonb_build_object('assignment',a.id,'assignedAt',a.assigned_at,'membership',m.id,'membershipAt',m.assigned_at)
 INTO STRICT enrol FROM public.schoolnet_school_student_class_assignments a
 JOIN public.schoolnet_school_memberships m ON m.school_id=a.school_id AND m.user_id=a.student_id AND m.member_role='student' AND m.status='active' AND m.revoked_at IS NULL
 WHERE a.school_id=p_school AND a.class_id=p_class AND a.school_year_id=yr AND a.student_id=p_student AND a.status='active' AND a.revoked_at IS NULL;
 SELECT jsonb_build_array(jsonb_build_object('subjectId',p_subject,'coefficient',co.coefficient,'participation','required','coefficientUpdatedAt',co.updated_at))
 INTO expected FROM (SELECT 1) anchor LEFT JOIN schoolnet_private.school_period_subject_coefficients co ON co.period_id=p_period AND co.class_id=p_class AND co.subject_id=p_subject;
 WITH eligible AS (
 SELECT DISTINCT a.id AS assessment_id,cl.subject_id,setting.coefficient,a.max_score,
 a.updated_at AS assessment_updated,setting.updated_at AS setting_updated,al.id AS assessment_link,al.linked_at AS assessment_link_at,
 cl.id AS course_link,cl.linked_at AS course_link_at
 FROM schoolnet_private.school_official_assessment_coefficients setting
 JOIN public.assessments a ON a.id=setting.assessment_id AND a.status::text IN ('published','closed')
 JOIN schoolnet_private.school_assessment_links al ON al.assessment_id=a.id AND al.status='active' AND al.revoked_at IS NULL
 JOIN schoolnet_private.school_course_links cl ON cl.id=al.school_course_link_id AND cl.course_id=a.course_id AND cl.school_id=p_school
 AND cl.school_year_id=yr AND cl.class_id=p_class AND cl.subject_id=p_subject AND cl.status='active' AND cl.revoked_at IS NULL AND cl.teacher_id=a.created_by
 JOIN public.courses course ON course.id=cl.course_id AND course.created_by=cl.teacher_id AND course.status::text='active'
 JOIN public.schoolnet_school_teacher_subject_assignments ta ON ta.id=cl.teacher_assignment_id AND ta.school_id=cl.school_id
 AND ta.school_year_id=cl.school_year_id AND ta.class_id=cl.class_id AND ta.subject_id=cl.subject_id AND ta.teacher_id=cl.teacher_id AND ta.status='active' AND ta.revoked_at IS NULL
 JOIN public.schoolnet_school_memberships tm ON tm.school_id=p_school AND tm.user_id=cl.teacher_id AND tm.member_role='teacher' AND tm.status='active' AND tm.revoked_at IS NULL
 JOIN public.profiles t ON t.id=cl.teacher_id AND t.role::text='teacher'
 JOIN schoolnet_private.school_official_curriculum_subjects cs ON cs.curriculum_id=curriculum AND cs.subject_id=cl.subject_id
 WHERE setting.period_id=p_period AND setting.include_in_average=true
 ), evaluated AS (
 SELECT e.*,sub.id AS submission_id,sub.updated_at AS submission_updated,sub.status::text='published' AND sub.published_at IS NOT NULL
 AND sub.score IS NOT NULL AND e.max_score>0 AND sub.score>=0 AND sub.score<=e.max_score AS valid,sub.score,sub.published_at
 FROM eligible e LEFT JOIN public.assessment_submissions sub ON sub.assessment_id=e.assessment_id AND sub.student_id=p_student
 )
 SELECT COALESCE(jsonb_agg(jsonb_build_object('assessmentId',e.assessment_id,'subjectId',e.subject_id,'coefficient',e.coefficient,
 'includeInAverage',true,'status',CASE WHEN e.valid THEN 'published' ELSE 'unpublished' END,
 'score',CASE WHEN e.valid THEN e.score ELSE NULL END,'maxScore',CASE WHEN e.max_score>0 THEN e.max_score ELSE NULL END,
 'publishedAt',CASE WHEN e.valid THEN e.published_at ELSE NULL END,
 'submissionId',e.submission_id,'submissionUpdatedAt',e.submission_updated,'assessmentUpdatedAt',e.assessment_updated,
 'settingUpdatedAt',e.setting_updated,'assessmentLink',e.assessment_link,'assessmentLinkAt',e.assessment_link_at,
 'courseLink',e.course_link,'courseLinkAt',e.course_link_at) ORDER BY e.assessment_id,e.assessment_link,e.course_link,e.submission_id),'[]'::jsonb)
 INTO evaluations FROM evaluated e;
 IF jsonb_array_length(evaluations)>500 THEN RAISE EXCEPTION 'S4G6B22_EVALUATION_LIMIT' USING ERRCODE='54000';END IF;
 avg_result:=schoolnet_private.compute_official_general_average_preview(expected,evaluations,true,'active');
 SELECT * INTO draft FROM schoolnet_private.school_bulletin_pedagogical_draft_events d
 WHERE d.school_id=p_school AND d.school_year_id=yr AND d.class_id=p_class AND d.period_id=p_period AND d.student_id=p_student
 AND d.subject_id=p_subject AND d.actor_id=teacher_id AND d.teacher_assignment_id=a_id AND d.authority_stamp=authority
 ORDER BY d.created_at DESC,d.id DESC LIMIT 1;
 base:=base||jsonb_build_object('teacherId',teacher_id,'assignmentId',a_id,'authorityStamp',authority,
 'averageOn20',avg_result->'subjects'->0->'averageOn20','coefficient',expected->0->'coefficient',
 'appreciation',draft.body,'draftId',draft.id);
 IF avg_result->>'state'<>'ready' THEN RETURN base||jsonb_build_object('state','results_incomplete');END IF;
 IF draft.id IS NULL OR char_length(btrim(draft.body)) NOT BETWEEN 1 AND 1000 THEN RETURN base||jsonb_build_object('state','appreciation_missing');END IF;
 digest:=encode(sha256(convert_to(jsonb_build_object('rule','PILOT_SUBJECT_VISA_V1','school',p_school,'year',yr,'class',p_class,'period',p_period,
 'student',p_student,'enrollment',enrol,'subject',p_subject,'subjectName',subject_name,'teacher',teacher_id,'teacherName',teacher_name,
 'assignment',a_id,'authority',authority,'curriculum',curriculum,'curriculumUpdatedAt',curriculum_stamp,'expected',expected,
 'evaluations',evaluations,'draft',draft.id,'appreciation',draft.body,'average',avg_result->'subjects'->0->'averageOn20')::text,'UTF8')),'hex');
 RETURN base||jsonb_build_object('state','ready','digest',digest);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_subject_source(uuid,uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Derived from 20261204142814_schoolnet_v8_s4g6b22_subject_visa.sql / s4g6b22_read; calculations unchanged.
CREATE FUNCTION schoolnet_private.r25_ped_subject_read(p_school uuid,p_period uuid,p_class uuid,p_student uuid,p_subject uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE yr uuid; source jsonb; sub uuid; rows jsonb:='[]'; status text; last_event schoolnet_private.school_bulletin_v2_subject_visa_events%ROWTYPE; own boolean:=p_subject IS NOT NULL;
BEGIN
 PERFORM schoolnet_private.r25_ped_scope(p_school,p_period,p_class,p_student);
 IF own THEN
  SELECT a.yr INTO STRICT yr FROM schoolnet_private.s4g4_draft_authority(p_school,p_period,p_class,p_student,p_subject) a;
 ELSE yr:=schoolnet_private.s4g4_read_scope(p_school,p_period,p_class);END IF;
 FOR sub IN SELECT cs.subject_id FROM schoolnet_private.school_official_curricula cu JOIN schoolnet_private.school_official_curriculum_subjects cs ON cs.curriculum_id=cu.id
 WHERE cu.school_id=p_school AND cu.school_year_id=yr AND cu.class_id=p_class AND cu.period_id=p_period AND cu.status='approved'
 AND (NOT own OR cs.subject_id=p_subject) ORDER BY cs.subject_id
 LOOP
  source:=schoolnet_private.r25_ped_subject_source(p_school,p_period,p_class,p_student,sub);
  SELECT * INTO last_event FROM schoolnet_private.school_bulletin_v2_subject_visa_events e
  WHERE e.school_id=p_school AND e.school_year_id=yr AND e.class_id=p_class AND e.period_id=p_period AND e.student_id=p_student AND e.subject_id=sub
  ORDER BY e.sequence_no DESC LIMIT 1;
  status:=CASE WHEN last_event.id IS NULL THEN 'pending' WHEN last_event.action='revoked' THEN 'revoked'
   WHEN source->>'state'='ready' AND last_event.source_digest=source->>'digest' AND last_event.teacher_id::text=source->>'teacherId' THEN 'valid' ELSE 'stale' END;
  rows:=rows||jsonb_build_array(jsonb_build_object('subjectId',sub,'subjectName',source->'subjectName','teachers',source->'teachers',
   'state',source->'state','visaState',status,'visaAt',CASE WHEN status='valid' THEN last_event.created_at ELSE NULL END,
   'averageOn20',source->'averageOn20','coefficient',source->'coefficient','appreciation',CASE WHEN own THEN source->'appreciation' ELSE 'null'::jsonb END,
   'expectedDigest',CASE WHEN own AND source->>'teacherId'=auth.uid()::text THEN source->'digest' ELSE 'null'::jsonb END,
   'lastEventId',CASE WHEN own AND source->>'teacherId'=auth.uid()::text THEN last_event.id ELSE NULL END,
   'canSign',COALESCE(own AND source->>'teacherId'=auth.uid()::text AND source->>'state'='ready' AND status<>'valid',false),
   'canRevoke',COALESCE(own AND source->>'teacherId'=auth.uid()::text AND status='valid',false)));
 END LOOP;
 IF jsonb_array_length(rows) NOT BETWEEN 1 AND 2 OR (own AND jsonb_array_length(rows)<>1) THEN RAISE EXCEPTION 'S4G6B22_SCOPE' USING ERRCODE='42501';END IF;
 RETURN jsonb_build_object('schoolId',p_school,'schoolYearId',yr,'classId',p_class,'periodId',p_period,'studentId',p_student,
 'subjectId',p_subject,'previewOnly',true,'subjects',rows);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_subject_read(uuid,uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Derived from 20261204154224_schoolnet_v8_s4g6b24_identity_attendance.sql / s4g6b24_read; calculations unchanged.
CREATE FUNCTION schoolnet_private.r25_ped_identity_read(p_school uuid,p_period uuid,p_class uuid,p_student uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE yr uuid; actor uuid:=auth.uid(); claims jsonb:=auth.jwt(); identity_data jsonb; attendance_data jsonb; start_day date; end_day date; as_of date; e schoolnet_private.school_student_identity_events%ROWTYPE; can_edit boolean;
BEGIN
 PERFORM schoolnet_private.r25_ped_scope(p_school,p_period,p_class,p_student);
 yr:=schoolnet_private.s4g4_read_scope(p_school,p_period,p_class);
 IF ((schoolnet_private.s4g1_is_class_principal(p_school,p_class,yr) AND schoolnet_private.r25_ped_has_grant(p_school,actor,'submit'))
 OR (public.get_my_role()::text='school_admin' AND schoolnet_private.r25_ped_has_grant(p_school,actor,'decide'))) IS NOT TRUE
 OR claims->>'sub' IS DISTINCT FROM actor::text OR claims->>'role' IS DISTINCT FROM 'authenticated'
 OR NOT (CASE WHEN COALESCE(claims->>'exp','') ~ '^[0-9]{1,12}$' THEN (claims->>'exp')::bigint>extract(epoch FROM now()) ELSE false END)
 OR NOT EXISTS(SELECT 1 FROM auth.sessions s JOIN auth.users u ON u.id=s.user_id WHERE s.id::text=claims->>'session_id' AND s.user_id=actor
 AND (s.not_after IS NULL OR s.not_after>now()) AND (u.banned_until IS NULL OR u.banned_until<now()) AND u.deleted_at IS NULL)
 THEN RAISE EXCEPTION 'S4G6B24_DENIED' USING ERRCODE='42501';END IF;
 SELECT g.starts_on,g.ends_on INTO STRICT start_day,end_day FROM schoolnet_private.school_grading_periods g WHERE g.id=p_period AND g.school_id=p_school AND g.school_year_id=yr;
 as_of:=least(current_date,end_day);
 can_edit:=COALESCE(actor IS NOT NULL AND public.get_my_role()::text='school_admin' AND schoolnet_private.r25_ped_has_grant(p_school,actor,'decide'),false);
 SELECT * INTO e FROM schoolnet_private.school_student_identity_events x WHERE x.school_id=p_school AND x.school_year_id=yr AND x.student_id=p_student ORDER BY x.sequence_no DESC LIMIT 1;
 SELECT jsonb_build_object('fullName',NULLIF(btrim(pr.full_name),''),'schoolName',sc.name,'className',c.name,'schoolYearName',y.name,'periodName',g.name,
 'declaredGender',NULLIF(btrim(pr.gender),''),
 'photoState',CASE WHEN e.photo_bytes IS NOT NULL THEN 'recorded' WHEN NULLIF(btrim(pr.avatar_url),'') IS NULL THEN 'not_provided' ELSE 'verification_required' END,
 'photoSha256',CASE WHEN e.photo_bytes IS NOT NULL THEN encode(sha256(e.photo_bytes),'hex') END,
 'internalEnrollmentNumber',(SELECT CASE WHEN count(*)=1 THEN min(NULLIF(btrim(enr.enrollment_number),'')) END FROM public.student_enrollments enr
 WHERE enr.student_id=p_student AND enr.class_id=p_class AND enr.school_year_id=yr AND enr.status::text='active'),
 'nationalMatricule',e.national_matricule,'birthDate',e.birth_date,'birthPlace',e.birth_place,'repeatingStatus',e.repeating_status,
 'officialName',e.official_name,'schoolGender',e.school_gender,'recordId',e.id,'recordVersion',COALESCE(e.sequence_no,0),'recordedAt',e.created_at,
 'sourceReference',CASE WHEN can_edit THEN e.source_reference END,'canEdit',can_edit AND COALESCE(e.sequence_no,0)<100)
 INTO STRICT identity_data FROM public.profiles pr JOIN public.classes c ON c.id=p_class AND c.school_id=p_school AND c.school_year_id=yr
 JOIN public.schoolnet_schools sc ON sc.id=p_school JOIN public.school_years y ON y.id=yr
 JOIN schoolnet_private.school_grading_periods g ON g.id=p_period AND g.school_id=p_school AND g.school_year_id=yr WHERE pr.id=p_student;
 WITH session_rows AS (
 SELECT s.id,s.session_date,s.starts_at,s.ends_at,s.status::text AS session_status,
 EXISTS(SELECT 1 FROM schoolnet_private.school_course_links l WHERE l.course_id=s.course_id AND l.school_id=p_school
 AND l.class_id=p_class AND l.school_year_id=yr AND l.teacher_id=s.teacher_id AND l.linked_at<=s.created_at
 AND (l.revoked_at IS NULL OR l.revoked_at>s.created_at))
 AND EXISTS(SELECT 1 FROM public.schoolnet_school_student_class_assignments x WHERE x.school_id=p_school AND x.school_year_id=yr AND x.class_id=p_class AND x.student_id=p_student AND x.assigned_at::date<=s.session_date AND x.assigned_at<=s.created_at AND (x.revoked_at IS NULL OR x.revoked_at>s.created_at))
 AND EXISTS(SELECT 1 FROM public.schoolnet_school_memberships m WHERE m.school_id=p_school AND m.user_id=p_student AND m.member_role='student' AND m.assigned_at::date<=s.session_date AND m.assigned_at<=s.created_at AND (m.revoked_at IS NULL OR m.revoked_at>s.created_at)) AS linked,
 r.status::text AS mark,r.minutes_late,j.status::text AS justification
 FROM public.attendance_sessions s LEFT JOIN public.attendance_records r ON r.session_id=s.id AND r.student_id=p_student
 LEFT JOIN public.attendance_justifications j ON j.attendance_record_id=r.id
 WHERE s.class_id=p_class AND s.session_date BETWEEN start_day AND as_of
 )
, marked AS (
 SELECT *, floor(extract(epoch FROM (ends_at-starts_at))/60)::integer AS duration_minutes
 FROM session_rows
 WHERE session_status='closed' AND linked AND starts_at IS NOT NULL AND ends_at>starts_at
), valid AS (
 SELECT * FROM marked WHERE duration_minutes>0 AND mark IN ('present','absent','late')
 AND (mark<>'late' OR (minutes_late>0 AND minutes_late<=duration_minutes))
), totals AS (
 SELECT count(*) FILTER (WHERE session_status='closed') AS closed_count,
 count(*) FILTER (WHERE session_status IN ('open','draft')) AS unfinished_count,
 count(*) FILTER (WHERE session_status='cancelled') AS cancelled_count,
 count(*) FILTER (WHERE session_status<>'cancelled' AND NOT linked) AS unlinked_count
 FROM session_rows
), measured AS (
 SELECT count(*) AS observed_count,
 count(*) FILTER (WHERE mark='present') AS present_count,
 count(*) FILTER (WHERE mark='absent' AND justification='approved') AS justified_count,
 count(*) FILTER (WHERE mark='absent' AND justification='pending') AS pending_count,
 count(*) FILTER (WHERE mark='absent' AND (justification IS NULL OR justification='rejected')) AS unjustified_count,
 count(*) FILTER (WHERE mark='late') AS late_count,
 count(*) FILTER (WHERE mark='late' AND justification='pending') AS pending_late_count,
 COALESCE(sum(duration_minutes) FILTER (WHERE mark='absent' AND justification='approved'),0) AS justified_minutes,
 COALESCE(sum(duration_minutes) FILTER (WHERE mark='absent' AND (justification IS NULL OR justification='rejected')),0) AS unjustified_minutes,
 COALESCE(sum(duration_minutes) FILTER (WHERE mark='absent' AND justification='pending'),0) AS pending_minutes,
 COALESCE(sum(minutes_late) FILTER (WHERE mark='late'),0) AS late_minutes
 FROM valid
), overlap_check AS (
 SELECT EXISTS(SELECT 1 FROM valid a JOIN valid b ON a.id<b.id AND a.session_date=b.session_date
 AND a.starts_at<b.ends_at AND b.starts_at<a.ends_at) AS overlapping
)
SELECT jsonb_build_object(
 'state',CASE WHEN closed_count+unfinished_count=0 THEN 'no_sessions'
 WHEN observed_count<>closed_count OR unfinished_count>0 OR unlinked_count>0 OR pending_count+pending_late_count>0 OR overlapping THEN 'partial'
 ELSE 'observed' END,
 'closedSessions',closed_count,'unfinishedSessions',unfinished_count,'cancelledSessions',cancelled_count,
 'observedSessions',observed_count,'unusableClosedSessions',closed_count-observed_count,'unlinkedSessions',unlinked_count,'overlap',overlapping,
 'present',CASE WHEN observed_count>0 THEN present_count END,
 'justifiedAbsences',CASE WHEN observed_count>0 THEN justified_count END,
 'unjustifiedAbsences',CASE WHEN observed_count>0 THEN unjustified_count END,
 'pendingAbsences',CASE WHEN observed_count>0 THEN pending_count END,
 'late',CASE WHEN observed_count>0 THEN late_count END,
 'pendingLateJustifications',CASE WHEN observed_count>0 THEN pending_late_count END,
 'justifiedMinutes',CASE WHEN observed_count>0 AND NOT overlapping THEN justified_minutes END,
 'unjustifiedMinutes',CASE WHEN observed_count>0 AND NOT overlapping THEN unjustified_minutes END,
 'pendingMinutes',CASE WHEN observed_count>0 AND NOT overlapping THEN pending_minutes END,
 'lateMinutes',CASE WHEN observed_count>0 AND NOT overlapping THEN late_minutes END
) INTO attendance_data FROM totals CROSS JOIN measured CROSS JOIN overlap_check;
 RETURN jsonb_build_object('schoolId',p_school,'schoolYearId',yr,'classId',p_class,'periodId',p_period,'studentId',p_student,
 'previewOnly',true,'rule','OBSERVED_SESSIONS_V1','asOf',as_of,'identity',identity_data,'attendance',attendance_data);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_identity_read(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Derived from 20261207075505_schoolnet_v8_s4g6b25_professional_pdf.sql / s4g6b23_source; calculations unchanged.
CREATE FUNCTION schoolnet_private.r25_ped_council_source(p_school uuid,p_period uuid,p_class uuid,p_student uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE yr uuid; dossier jsonb; ranking jsonb; visas jsonb; evidence jsonb; mandate uuid; ia jsonb; identity_proof jsonb;
BEGIN
 PERFORM schoolnet_private.r25_ped_scope(p_school,p_period,p_class,p_student);
 yr:=schoolnet_private.s4g4_read_scope(p_school,p_period,p_class);
 BEGIN
  dossier:=schoolnet_private.r25_ped_live_source(p_school,p_period,p_class,p_student);
 EXCEPTION WHEN insufficient_privilege THEN
  IF SQLERRM NOT IN ('S4G4B_PRINCIPAL_REQUIRED','S4G4B_INCOMPLETE_RESULTS','S4G4B_APPRECIATIONS_REQUIRED','S4D3B_CURRICULUM_NOT_APPROVED','S4D3B_INACTIVE_EXPECTED_SUBJECT') THEN RAISE;END IF;
  RETURN jsonb_build_object('state','dossier_incomplete','digest',NULL,'mandateId',NULL);
 END;
 ranking:=schoolnet_private.r25_ped_ranking(p_school,p_period,p_class,p_student);
 IF ranking->>'state' IS DISTINCT FROM 'ready' THEN RETURN jsonb_build_object('state','ranking_pending','digest',NULL,'mandateId',NULL);END IF;
 visas:=schoolnet_private.r25_ped_subject_read(p_school,p_period,p_class,p_student,NULL);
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
 ia:=schoolnet_private.r25_ped_identity_read(p_school,p_period,p_class,p_student);
 identity_proof:=jsonb_build_object('recordId',ia->'identity'->'recordId','photoSha256',ia->'identity'->'photoSha256');
 mandate:=(dossier->>'principalMandateId')::uuid;
 RETURN jsonb_build_object('state','ready','mandateId',mandate,'digest',
 encode(sha256(convert_to(jsonb_build_object('rule','PILOT_COUNCIL_V2','dossier',dossier,'ranking',ranking,'subjectVisas',evidence,'identity',identity_proof,'attendance',ia->'attendance','attendanceEvidence',schoolnet_private.s4g6b25_attendance_evidence(p_school,yr,p_period,p_class,p_student))::text,'UTF8')),'hex'));
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_council_source(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Derived from 20261204143502_schoolnet_v8_s4g6b23_council_decisions.sql / s4g6b23_read; calculations unchanged.
CREATE FUNCTION schoolnet_private.r25_ped_council_read(p_school uuid,p_period uuid,p_class uuid,p_student uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE yr uuid; src jsonb; e schoolnet_private.school_bulletin_v2_council_events%ROWTYPE;
 principal boolean; admin boolean; state text; ready boolean; history jsonb;
BEGIN
 PERFORM schoolnet_private.r25_ped_scope(p_school,p_period,p_class,p_student);
 yr:=schoolnet_private.s4g4_read_scope(p_school,p_period,p_class);
 principal:=schoolnet_private.s4g1_is_class_principal(p_school,p_class,yr) AND schoolnet_private.r25_ped_has_grant(p_school,auth.uid(),'submit');
 admin:=public.get_my_role()::text='school_admin' AND schoolnet_private.r25_ped_has_grant(p_school,auth.uid(),'decide');
 src:=schoolnet_private.r25_ped_council_source(p_school,p_period,p_class,p_student);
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
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_council_read(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Derived from 20261207075505_schoolnet_v8_s4g6b25_professional_pdf.sql / s4g6b25_package; calculations unchanged.
CREATE FUNCTION schoolnet_private.r25_ped_package(p_school uuid,p_period uuid,p_class uuid,p_student uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE ia jsonb; council jsonb; dossier jsonb; ranking jsonb; visas jsonb; yr uuid; ident jsonb; attendance jsonb; cohort jsonb; signed jsonb; attendance_rows jsonb; course_rows jsonb; enrollment_rows jsonb; principal_name text; start_day date; end_day date; cutoff date; details jsonb;
BEGIN
 -- B2.4 independently requires the live principal/administrator grant and valid GoTrue session.
 ia:=schoolnet_private.r25_ped_identity_read(p_school,p_period,p_class,p_student);
 yr:=(ia->>'schoolYearId')::uuid;
 council:=schoolnet_private.r25_ped_council_read(p_school,p_period,p_class,p_student);
 IF council->>'sourceState' IS DISTINCT FROM 'ready' THEN
  RETURN jsonb_build_object('state',council->>'sourceState','source',NULL,'digest',NULL);
 END IF;
 ident:=(ia->'identity')-'canEdit'-'sourceReference'-'declaredGender';
 -- Do not use self-edited name as verified identity. Optional absent fields stay NULL.
 IF ident->>'recordId' IS NULL OR ident->>'officialName' IS NULL THEN
  RETURN jsonb_build_object('state','identity_pending','source',NULL,'digest',NULL);
 END IF;
 IF council->>'state' IS DISTINCT FROM 'confirmed' THEN
  RETURN jsonb_build_object('state','council_pending','source',NULL,'digest',NULL);
 END IF;
 attendance:=ia->'attendance';
 IF attendance->>'state' IS DISTINCT FROM 'observed' AND attendance->>'state' IS DISTINCT FROM 'no_sessions' THEN
  RETURN jsonb_build_object('state','attendance_review','source',NULL,'digest',NULL);
 END IF;
 dossier:=schoolnet_private.r25_ped_live_source(p_school,p_period,p_class,p_student);
 ranking:=schoolnet_private.r25_ped_ranking(p_school,p_period,p_class,p_student);
 visas:=schoolnet_private.r25_ped_subject_read(p_school,p_period,p_class,p_student,NULL);
 IF ranking->>'state' IS DISTINCT FROM 'ready' OR EXISTS(SELECT 1 FROM jsonb_array_elements(visas->'subjects') v WHERE v->>'visaState' IS DISTINCT FROM 'valid') THEN RAISE EXCEPTION 'S4G6B25_SOURCE_INCONSISTENT' USING ERRCODE='42501';END IF;
 SELECT jsonb_agg(jsonb_build_object('student',a.student_id,'assignment',a.id,'assignedAt',a.assigned_at,
 'membership',m.id,'membershipAt',m.assigned_at,'grades',schoolnet_private.s4g4b_evidence_digest(p_school,p_period,p_class,a.student_id)) ORDER BY a.student_id,a.id,m.id)
 INTO cohort FROM public.schoolnet_school_student_class_assignments a JOIN public.schoolnet_school_memberships m ON m.school_id=a.school_id AND m.user_id=a.student_id AND m.member_role='student' AND m.status='active' AND m.revoked_at IS NULL
 WHERE a.school_id=p_school AND a.school_year_id=yr AND a.class_id=p_class AND a.status='active' AND a.revoked_at IS NULL;
 IF jsonb_array_length(cohort) IS DISTINCT FROM (ranking->>'studentCount')::int THEN RAISE EXCEPTION 'S4G6B25_COHORT_INCONSISTENT' USING ERRCODE='42501';END IF;
 SELECT jsonb_agg(jsonb_build_object('subjectId',x.subject_id,'eventId',x.id,'teacherName',x.teacher_name,'teacherId',x.teacher_id,'draftId',x.draft_id,'sourceDigest',x.source_digest,'visaAt',x.created_at) ORDER BY x.subject_id)
 INTO signed FROM (SELECT DISTINCT ON (e.subject_id) e.* FROM schoolnet_private.school_bulletin_v2_subject_visa_events e WHERE e.school_id=p_school AND e.school_year_id=yr AND e.class_id=p_class AND e.period_id=p_period AND e.student_id=p_student ORDER BY e.subject_id,e.sequence_no DESC) x WHERE x.action='signed';
 IF jsonb_array_length(signed) IS DISTINCT FROM jsonb_array_length(dossier->'subjects') THEN RAISE EXCEPTION 'S4G6B25_VISA_INCONSISTENT' USING ERRCODE='42501';END IF;
 SELECT gp.starts_on,gp.ends_on INTO STRICT start_day,end_day FROM schoolnet_private.school_grading_periods gp WHERE gp.id=p_period AND gp.school_id=p_school AND gp.school_year_id=yr;
 cutoff:=least(current_date,end_day);
 SELECT NULLIF(btrim(pr.full_name),'') INTO STRICT principal_name FROM schoolnet_private.school_class_principal_mandates m JOIN public.profiles pr ON pr.id=m.teacher_id WHERE m.id::text=dossier->>'principalMandateId';
 IF principal_name IS NULL THEN RAISE EXCEPTION 'S4G6B25_PRINCIPAL_NAME' USING ERRCODE='42501';END IF;
 -- asOf is not in the digest: an extra day without a new source is not a change.
 -- captured_at of the immutable snapshot records the actual freeze time.
 details:=jsonb_build_object('format','SCHOOLNET_PROFESSIONAL_A4_V1','pilotOnly',true,'identity',ident,'ranking',ranking,
 'cohortDigest',encode(sha256(convert_to(cohort::text,'UTF8')),'hex'),'subjectVisas',signed,
 'council',jsonb_build_object('eventId',council->'eventId','sourceDigest',council->'expectedDigest','decision',council->'decision'),
 'attendance',attendance,'attendanceDigest',schoolnet_private.s4g6b25_attendance_evidence(p_school,yr,p_period,p_class,p_student),
 'attendancePolicy','OBSERVED_ONLY_NOT_CERTIFIED','periodStartsOn',start_day,'periodEndsOn',end_day,'principalName',principal_name);
 dossier:=dossier||jsonb_build_object('professional',details);
 RETURN jsonb_build_object('state','ready','source',dossier,'digest',encode(sha256(convert_to(dossier::text,'UTF8')),'hex'));
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_package(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Derived from 20261207075505_schoolnet_v8_s4g6b25_professional_pdf.sql / s4g6b25_approved_source; calculations unchanged.
CREATE FUNCTION schoolnet_private.r25_ped_approved_source(p_case uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; s schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE; live jsonb;
BEGIN
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case;
 IF NOT FOUND OR c.state<>'approved' OR auth.uid() IS DISTINCT FROM c.approver_id
 OR c.requester_id IS NULL OR c.requester_id=c.approver_id OR public.get_my_role()::text IS DISTINCT FROM 'school_admin'
 THEN RAISE EXCEPTION 'S4G6B_APPROVAL_REQUIRED' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.c3c3_require_school_admin(c.school_id);
 IF NOT EXISTS(SELECT 1 FROM public.profiles pr
 JOIN public.schoolnet_school_memberships m ON m.user_id=pr.id AND m.school_id=c.school_id
 WHERE pr.id=c.approver_id AND pr.role::text='school_admin' AND m.member_role='school_admin'
 AND m.status='active' AND m.revoked_at IS NULL)
 OR NOT schoolnet_private.r25_ped_has_grant(c.school_id,c.approver_id,'decide')
 OR NOT schoolnet_private.r25_ped_has_grant(c.school_id,c.requester_id,'submit')
 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events e
 WHERE e.case_id=c.id AND e.school_id=c.school_id AND e.actor_id=c.approver_id AND e.action='approval_granted' AND e.to_version=c.row_version)
 THEN RAISE EXCEPTION 'S4G6B_APPROVAL_REVOKED' USING ERRCODE='42501';END IF;
 s:=schoolnet_private.r25_ped_current_snapshot(c);
 IF c.document_revision<2 OR s.source_projection->'professional'->>'format' IS DISTINCT FROM 'SCHOOLNET_PROFESSIONAL_A4_V1' THEN RAISE EXCEPTION 'S4G6B25_FORMAT_REQUIRED' USING ERRCODE='42501';END IF;
 IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_class_principal_mandates d
 WHERE d.id::text=s.source_projection->>'principalMandateId' AND d.teacher_id=c.requester_id
 AND d.school_id=c.school_id AND d.class_id=c.class_id AND d.school_year_id=c.school_year_id
 AND schoolnet_private.s4g1_principal_effective(d.id))
 THEN RAISE EXCEPTION 'S4G6B_MANDATE_REVOKED' USING ERRCODE='42501';END IF;
 live:=schoolnet_private.r25_ped_package(c.school_id,c.period_id,c.class_id,c.student_id)->'source';
 IF encode(sha256(convert_to(live::text,'UTF8')),'hex') IS DISTINCT FROM s.source_digest
 THEN RAISE EXCEPTION 'S4G6B_OBSOLETE_SOURCE' USING ERRCODE='42501';END IF;
 RETURN jsonb_build_object('caseId',c.id,'schoolId',c.school_id,'schoolYearId',c.school_year_id,'classId',c.class_id,
 'periodId',c.period_id,'studentId',c.student_id,'snapshotId',s.id,'documentRevision',c.document_revision,
 'sourceDigest',s.source_digest,'projection',s.source_projection,'caseState',c.state);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_approved_source(uuid) FROM PUBLIC,anon,authenticated,service_role;


-- Owner-only read contract for the future finalization adapter. Keep the actual
-- numerical kernel, snapshot checks and 29-table source barrier. The final
-- publication function is NOT redirected until physical-scope writers qualify.
CREATE FUNCTION schoolnet_private.r25_verify_approved_source(p_case uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; result jsonb;
BEGIN
 PERFORM schoolnet_private.s4g6b25_session(true);
 PERFORM schoolnet_private.s4g6b25_lock_sources();
 LOCK TABLE schoolnet_private.school_bulletin_r25_pedagogical_scopes,schoolnet_private.school_bulletin_publication_config_versions IN SHARE MODE NOWAIT;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case FOR SHARE;
 IF NOT FOUND OR c.approver_id IS DISTINCT FROM auth.uid() THEN RAISE EXCEPTION 'R25_PED_SCOPE_DENIED' USING ERRCODE='42501';END IF;
 SELECT x.* INTO s FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes x JOIN schoolnet_private.school_bulletin_publication_config_versions v ON v.id=x.configuration_id AND v.school_id=x.school_id WHERE x.school_id=c.school_id AND x.school_year_id=c.school_year_id AND x.period_id=c.period_id AND x.class_id=c.class_id AND x.student_id=c.student_id AND x.teacher_id=c.requester_id AND x.approver_id=c.approver_id ORDER BY v.version DESC LIMIT 1;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_PED_SCOPE_DENIED' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM auth.users WHERE id IN(s.teacher_id,s.approver_id) ORDER BY id FOR SHARE;
 IF NOT schoolnet_private.r25_ped_valid(s) THEN RAISE EXCEPTION 'R25_PED_SCOPE_DENIED' USING ERRCODE='42501';END IF;
 result:=schoolnet_private.r25_ped_approved_source(c.id);
 IF result->'projection'->>'principalMandateId' IS DISTINCT FROM s.principal_id::text OR s.valid_until<=clock_timestamp() THEN RAISE EXCEPTION 'R25_PED_SCOPE_DENIED' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN result;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_verify_approved_source(uuid) FROM PUBLIC,anon,authenticated,service_role;
COMMIT;
