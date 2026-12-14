-- F2C2B candidate: allow existing preparation read controls for explicitly returned/refused cases.
-- No writes or grants. Install after F2C2A; approval and PDF gates remain separate.
BEGIN;
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';
CREATE OR REPLACE FUNCTION schoolnet_private.r25_api_pedagogical_read(p_school uuid,p_scope uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; frozen schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE;
 actor_role text; identity jsonb; council jsonb; subjects jsonb:='[]'::jsonb; own_subject jsonb; sub uuid; pkg jsonb; preview jsonb; submitted_digest text; matches boolean; policy_ready boolean;
BEGIN
 s:=schoolnet_private.r25_ped_api_scope(p_school,p_scope,NULL,false);
 actor_role:=CASE WHEN auth.uid()=s.teacher_id THEN 'teacher' ELSE 'approver' END;
 SELECT x.* INTO c FROM schoolnet_private.school_bulletin_v2_cases x WHERE x.r25_scope_id=s.id AND x.school_id=s.school_id;
 IF FOUND AND (c.document_revision NOT BETWEEN 1 AND 50 OR c.state NOT IN ('submitted','approved','correction_requested','refused')) THEN RAISE EXCEPTION 'R25_PED_API_CASE' USING ERRCODE='PT409';END IF;
 identity:=schoolnet_private.r25_ped_identity_read(s.school_id,s.period_id,s.class_id,s.student_id);
 council:=schoolnet_private.r25_ped_council_read(s.school_id,s.period_id,s.class_id,s.student_id);
 IF actor_role='teacher' THEN
  FOREACH sub IN ARRAY s.subject_ids LOOP
   own_subject:=schoolnet_private.r25_ped_subject_read(s.school_id,s.period_id,s.class_id,s.student_id,sub);
   IF jsonb_array_length(own_subject->'subjects')<>1 THEN RAISE EXCEPTION 'R25_PED_API_CASE' USING ERRCODE='42501';END IF;
   subjects:=subjects||(own_subject->'subjects');
  END LOOP;
 ELSE
  subjects:=schoolnet_private.r25_ped_subject_read(s.school_id,s.period_id,s.class_id,s.student_id,NULL)->'subjects';
 END IF;
 IF jsonb_array_length(subjects) IS DISTINCT FROM cardinality(s.subject_ids) THEN RAISE EXCEPTION 'R25_PED_API_CASE' USING ERRCODE='42501';END IF;
 -- Read controls from the existing kernel, but disable all preparation
 -- actions once a case exists. Never let a stale preview imply edit rights.
 IF c.id IS NOT NULL AND (c.state NOT IN ('correction_requested','refused') OR c.document_revision>=50) THEN
  identity:=jsonb_set(identity,'{identity,canEdit}','false'::jsonb);
  council:=council||jsonb_build_object('canPropose',false,'canConfirm',false,'canReturn',false);
  SELECT coalesce(jsonb_agg(v.item||jsonb_build_object('canSign',false,'canRevoke',false) ORDER BY v.ordinality),'[]'::jsonb) INTO subjects FROM jsonb_array_elements(subjects) WITH ORDINALITY v(item,ordinality);
 END IF;
 pkg:=schoolnet_private.r25_ped_package(s.school_id,s.period_id,s.class_id,s.student_id);
 policy_ready:=EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_policy_versions p WHERE p.r25_scope_id=s.id AND p.school_id=s.school_id AND p.status='approved' AND p.required_fields='["subject_appreciations","general_appreciation"]'::jsonb);
 IF c.id IS NOT NULL THEN
  frozen:=schoolnet_private.r25_ped_current_snapshot(c);
  submitted_digest:=frozen.source_digest;
  matches:=coalesce(pkg->>'state'='ready' AND pkg->>'digest'=frozen.source_digest AND pkg->'source'=frozen.source_projection,false);
  preview:=frozen.source_projection;
 ELSE
  submitted_digest:=NULL;matches:=NULL;preview:=pkg->'source';
 END IF;
 -- The preview is the exact marked learner's projection, never raw
 -- attendance rows, classmate identities, photo bytes, or privileged paths.
 PERFORM schoolnet_private.r25_ped_writer_finish(s);
 RETURN jsonb_build_object('scopeId',s.id,'schoolId',s.school_id,'schoolYearId',s.school_year_id,'classId',s.class_id,'periodId',s.period_id,'studentId',s.student_id,'actorRole',actor_role,'validUntil',s.valid_until,'caseId',c.id,'caseVersion',c.row_version,'caseState',c.state,'packageState',pkg->>'state','liveDigest',pkg->>'digest','submittedDigest',submitted_digest,'sourceMatches',matches,'policyReady',policy_ready,'identity',identity,'subjects',subjects,'council',council,'preview',preview,'requiresAttendanceAck',coalesce(pkg->'source'->'professional'->'attendance'->>'state'='no_sessions',false),'canSubmit',coalesce(actor_role='teacher' AND c.id IS NULL AND policy_ready AND pkg->>'state'='ready',false),'canApprove',coalesce(actor_role='approver' AND c.state='submitted' AND c.row_version=2 AND policy_ready AND matches,false),'specimenOnly',true);
END $f$;
COMMIT;
