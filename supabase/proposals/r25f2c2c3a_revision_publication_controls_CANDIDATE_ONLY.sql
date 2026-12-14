-- Companion: install after D2A and C3A. Core R2 publication can be exercised
-- internally, but family reads and existing operator/API/Edge remain R1 only.
BEGIN;
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='60s';
CREATE OR REPLACE FUNCTION schoolnet_private.r25_publish_simplified(p_school uuid,p_case uuid,p_binding uuid,p_previous uuid,p_sha text,p_key uuid,p_content bytea)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; prev schoolnet_private.school_bulletin_publication_pending_events%ROWTYPE; published schoolnet_private.school_bulletin_publication_final_events%ROWTYPE; saved schoolnet_private.school_bulletin_r25_simplified_commands%ROWTYPE;
 config_mode text; proof jsonb; result jsonb; receipt uuid; request_id uuid; predecessor uuid; sid uuid; token_exp bigint; auth_key uuid; req_key uuid;
BEGIN
 IF p_key IS NULL OR p_sha IS NULL OR p_sha!~'^[0-9a-f]{64}$' OR p_content IS NULL OR octet_length(p_content) NOT BETWEEN 500 AND 1048576 THEN RAISE EXCEPTION 'R25_SIMPLE_INVALID' USING ERRCODE='22023';END IF;
 PERFORM schoolnet_private.r25_require_binding_actor(p_school,p_case,p_binding,'finalize');
 SELECT * INTO STRICT b FROM schoolnet_private.school_bulletin_publication_bindings WHERE id=p_binding;
 SELECT mode INTO config_mode FROM schoolnet_private.school_bulletin_publication_config_versions WHERE id=b.configuration_id AND school_id=b.school_id;
 IF config_mode IS DISTINCT FROM 'simplified' OR b.document_revision NOT BETWEEN 1 AND 50 OR b.approver_id IS DISTINCT FROM b.authorizer_id OR b.approver_id IS DISTINCT FROM b.publisher_id THEN RAISE EXCEPTION 'R25_SIMPLE_MODE_DENIED' USING ERRCODE='42501';END IF;
 sid:=(auth.jwt()->>'session_id')::uuid;token_exp:=(auth.jwt()->>'exp')::bigint;
 proof:=schoolnet_private.r25_pending_evidence(b.id,p_sha);
 IF NOT schoolnet_private.s4g6c_verify_pdf_bytes(p_content,(proof->>'bytes')::integer,p_sha) THEN RAISE EXCEPTION 'R25_FILE_MISMATCH' USING ERRCODE='PT409';END IF;
 SELECT * INTO saved FROM schoolnet_private.school_bulletin_r25_simplified_commands x WHERE x.binding_id=b.id;
 IF FOUND THEN
  IF saved.operation_key IS DISTINCT FROM p_key OR saved.actor_id IS DISTINCT FROM auth.uid() OR saved.session_id IS DISTINCT FROM sid OR saved.expected_previous IS DISTINCT FROM p_previous OR saved.pdf_sha256 IS DISTINCT FROM p_sha OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events x WHERE x.binding_id=b.id AND x.action='withdrawn') THEN RAISE EXCEPTION 'R25_SIMPLE_REPLAY_CONFLICT' USING ERRCODE='PT409';END IF;
  SELECT * INTO published FROM schoolnet_private.school_bulletin_publication_final_events x WHERE x.id=saved.publication_id AND x.binding_id=b.id AND x.action='published' AND x.actor_id=auth.uid() AND x.operation_key=p_key;
  IF NOT FOUND THEN RAISE EXCEPTION 'R25_SIMPLE_REPLAY_CONFLICT' USING ERRCODE='PT409';END IF;
  PERFORM schoolnet_private.r25_live_source_check(b.id,published.request_id);
  PERFORM schoolnet_private.s4g6b25_session(false);
  RETURN jsonb_build_object('bindingId',b.id,'caseId',b.case_id,'eventId',published.id,'action','published','replayed',true);
 END IF;
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events x WHERE x.binding_id=b.id) THEN RAISE EXCEPTION 'R25_FINAL_TERMINAL' USING ERRCODE='PT409';END IF;
 SELECT * INTO prev FROM schoolnet_private.school_bulletin_publication_pending_events x WHERE x.binding_id=b.id ORDER BY sequence_no DESC LIMIT 1;
 IF prev.id IS DISTINCT FROM p_previous OR prev.action='abandon' THEN RAISE EXCEPTION 'R25_TRANSITION_CHANGED' USING ERRCODE='PT409';END IF;
 auth_key:=md5('SCHOOLNET:R25:authorize:'||p_key::text)::uuid;
 req_key:=md5('SCHOOLNET:R25:request:'||p_key::text)::uuid;
 IF auth_key=p_key OR req_key=p_key OR auth_key=req_key THEN RAISE EXCEPTION 'R25_SIMPLE_INVALID' USING ERRCODE='22023';END IF;
 predecessor:=prev.id;
 IF prev.id IS NULL OR prev.action='cancel' THEN
  result:=schoolnet_private.r25_pending_transition(p_school,p_case,b.id,'authorize',predecessor,auth_key,p_sha,NULL);
  predecessor:=(result->>'eventId')::uuid;
 END IF;
 IF prev.id IS NULL OR prev.action IN ('cancel','authorize') THEN
  result:=schoolnet_private.r25_pending_transition(p_school,p_case,b.id,'request',predecessor,req_key,p_sha,NULL);
  request_id:=(result->>'eventId')::uuid;
 ELSIF prev.action='request' THEN
  IF prev.pdf_sha256 IS DISTINCT FROM p_sha THEN RAISE EXCEPTION 'R25_EVIDENCE_CHANGED' USING ERRCODE='PT409';END IF;
  request_id:=prev.id;
 ELSE RAISE EXCEPTION 'R25_TRANSITION_ORDER' USING ERRCODE='PT409';END IF;
 receipt:=schoolnet_private.r25_issue_receipt_core(p_school,b.id,request_id,auth.uid(),sid,token_exp,p_key,p_content);
 result:=schoolnet_private.r25_finalize(p_school,p_case,b.id,receipt,p_key,p_content);
 INSERT INTO schoolnet_private.school_bulletin_r25_simplified_commands(binding_id,operation_key,actor_id,session_id,expected_previous,pdf_sha256,publication_id)
 VALUES(b.id,p_key,auth.uid(),sid,p_previous,p_sha,(result->>'eventId')::uuid);
 RETURN jsonb_build_object('bindingId',b.id,'caseId',b.case_id,'eventId',result->>'eventId','action','published','replayed',false);
END $f$;
CREATE OR REPLACE FUNCTION schoolnet_private.r25_family_manifest(p_case uuid,p_publication uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET join_collapse_limit=1 SET from_collapse_limit=1 SET jit=off AS $f$
 SELECT jsonb_build_object('caseId',c.id,'publicationId',e.id,'revision',b.document_revision,
 'schoolId',c.school_id,'schoolYearId',c.school_year_id,'classId',c.class_id,'periodId',c.period_id,
 'sourceDigest',p.source_digest,'sha256',p.pdf_sha256,'bytes',p.bytes,'fingerprint',p.object_fingerprint,
 'schoolName',school.name,'schoolYearName',yr.name,'className',klass.name,'periodName',gp.name,
 'studentName',child.full_name,'publishedAt',e.created_at,'specimenOnly',true)
 FROM schoolnet_private.school_bulletin_v2_cases c
 JOIN schoolnet_private.school_bulletin_publication_bindings b ON b.case_id=c.id AND b.school_id=c.school_id AND b.case_version=c.row_version AND b.document_revision=c.document_revision AND b.snapshot_id=c.snapshot_id AND b.requester_id=c.requester_id AND b.approver_id=c.approver_id
 JOIN schoolnet_private.school_bulletin_r25_pedagogical_scopes ps ON ps.id=c.r25_scope_id AND ps.school_id=c.school_id AND ps.configuration_id=b.configuration_id AND ps.school_year_id=c.school_year_id AND ps.class_id=c.class_id AND ps.period_id=c.period_id AND ps.student_id=c.student_id AND ps.teacher_id=c.requester_id AND ps.approver_id=c.approver_id AND ps.valid_from<=statement_timestamp() AND ps.valid_until>statement_timestamp()
 JOIN schoolnet_private.school_bulletin_publication_config_versions cv ON cv.id=b.configuration_id AND cv.school_id=b.school_id AND schoolnet_private.r25_actor_matrix(cv.mode,b.requester_id,b.approver_id,b.authorizer_id,b.publisher_id)
 JOIN schoolnet_private.school_bulletin_r25_family_grants g ON g.binding_id=b.id AND g.recipient_id=auth.uid() AND g.valid_from<=statement_timestamp() AND g.valid_until>statement_timestamp() AND g.valid_until<=ps.valid_until
 JOIN public.schoolnet_schools school ON school.id=c.school_id AND school.status='active'
 JOIN public.school_years yr ON yr.id=c.school_year_id
 JOIN public.classes klass ON klass.id=c.class_id AND klass.school_id=c.school_id AND klass.school_year_id=c.school_year_id AND klass.learning_context='school'
 JOIN schoolnet_private.school_grading_periods gp ON gp.id=c.period_id AND gp.school_id=c.school_id AND gp.school_year_id=c.school_year_id
 JOIN public.profiles child ON child.id=c.student_id AND child.role::text='student'
 JOIN schoolnet_private.school_bulletin_publication_final_events e ON e.binding_id=b.id AND e.id=p_publication AND e.action='published' AND e.actor_id=b.approver_id
 JOIN schoolnet_private.school_bulletin_publication_pending_events p ON p.id=e.request_id AND p.binding_id=b.id AND p.action='request' AND p.actor_id=b.publisher_id
 JOIN schoolnet_private.school_bulletin_publication_pending_events au ON au.id=p.previous_event_id AND au.binding_id=b.id AND au.action='authorize' AND au.actor_id=b.authorizer_id AND au.sequence_no+1=p.sequence_no AND (au.artifact_id,au.visa_id,au.pdf_sha256,au.bytes,au.source_digest,au.object_fingerprint)=(p.artifact_id,p.visa_id,p.pdf_sha256,p.bytes,p.source_digest,p.object_fingerprint)
 JOIN schoolnet_private.school_bulletin_publication_windows win ON win.binding_id=b.id AND p.created_at>=win.valid_from AND e.created_at<=win.valid_until AND win.valid_until<=ps.valid_until
 JOIN schoolnet_private.school_bulletin_publication_receipts rr ON rr.id=e.receipt_id AND rr.binding_id=b.id AND rr.request_id=p.id AND rr.actor_id=e.actor_id AND rr.operation_key=e.operation_key AND rr.pdf_sha256=p.pdf_sha256 AND rr.bytes=p.bytes AND rr.created_at>=p.created_at AND e.created_at>=rr.created_at AND e.created_at<=rr.expires_at AND e.created_at<=p.expires_at
 JOIN schoolnet_private.school_bulletin_v2_snapshots snap ON snap.id=c.snapshot_id AND snap.school_id=c.school_id AND snap.r25_scope_id=ps.id AND snap.school_year_id=c.school_year_id AND snap.class_id=c.class_id AND snap.period_id=c.period_id AND snap.student_id=c.student_id AND snap.document_revision=b.document_revision AND snap.source_digest=p.source_digest AND snap.source_digest=encode(sha256(convert_to(snap.source_projection::text,'UTF8')),'hex') AND snap.source_projection->'professional'->>'format'='SCHOOLNET_PROFESSIONAL_A4_V1' AND snap.source_projection->'professional'->'pilotOnly'='true'::jsonb
 JOIN schoolnet_private.school_bulletin_v2_pdf_artifacts a ON a.id=p.artifact_id AND a.r25_scope_id=ps.id AND a.case_id=c.id AND a.school_id=c.school_id AND a.snapshot_id=snap.id AND a.document_revision=b.document_revision AND a.prepared_case_version=b.case_version AND a.prepared_by=b.approver_id AND a.status='prepared' AND a.bucket_id='schoolnet-v2-pilot-private-pdf' AND (a.pdf_sha256,a.bytes,a.source_digest,a.object_fingerprint)=(p.pdf_sha256,p.bytes,p.source_digest,p.object_fingerprint)
 JOIN schoolnet_private.school_bulletin_v2_pilot_visas v ON v.id=p.visa_id AND v.r25_scope_id=ps.id AND v.artifact_id=a.id AND v.actor_id=b.approver_id AND v.case_version=b.case_version AND v.pdf_sha256=p.pdf_sha256
 WHERE c.id=p_case AND c.state='approved' AND b.document_revision=1
 AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_r25_family_revocations z WHERE z.grant_id=g.id)
 AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_r25_scope_closures z WHERE z.scope_id=ps.id)
 AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events x WHERE x.binding_id=b.id AND x.action='withdrawn')
 AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_pending_events x WHERE x.binding_id=b.id AND x.sequence_no>p.sequence_no)
 AND cv.id=(SELECT x.id FROM schoolnet_private.school_bulletin_publication_config_versions x WHERE x.school_id=c.school_id ORDER BY x.version DESC LIMIT 1)
 AND schoolnet_private.r25_family_recipient_current(c.school_id,c.school_year_id,c.class_id,c.student_id,g.recipient_id,g.recipient_role,g.parent_link_id)
 AND a.object_path=schoolnet_private.r25_pdf_path(c,p.source_digest,p.pdf_sha256)
 AND schoolnet_private.s4g6b_object_fingerprint(a.object_path,a.bytes)=p.object_fingerprint;
$f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_publish_simplified(uuid,uuid,uuid,uuid,text,uuid,bytea),schoolnet_private.r25_family_manifest(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
COMMIT;
