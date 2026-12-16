-- R2.5-F.2-C.2-C.3-A candidate. Closed internal publication kernel only.
-- Install after F2C2A and F2C2C2. Never grant these functions to clients.
-- The old r25_scope_for_case stays R1-only for family/admin/legacy consumers.
BEGIN;
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='60s';

CREATE FUNCTION schoolnet_private.r25_revision_publication_scope(p_case uuid,p_config uuid)
RETURNS schoolnet_private.school_bulletin_r25_pedagogical_scopes
LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE;
 s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE;
BEGIN
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_PUBLICATION_SCOPE' USING ERRCODE='42501';END IF;
 IF c.document_revision=1 THEN RETURN schoolnet_private.r25_scope_for_case(p_case,p_config);END IF;
 s:=schoolnet_private.r25_pdf_scope_for_case(p_case,p_config);
 -- Refresh under the locks acquired by the scope helper.
 SELECT * INTO STRICT c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case;
 IF c.document_revision NOT BETWEEN 2 AND 50 OR c.row_version<>3*c.document_revision OR c.state<>'approved' OR c.r25_scope_id IS DISTINCT FROM s.id THEN RAISE EXCEPTION 'R25_BINDING_REVISION_MISMATCH' USING ERRCODE='42501';END IF;
 -- Evidence must predate the roster and remain exact at every transition.
 -- No client bytes, storage path, revision number or actor supplied to this guard.
 PERFORM 1
 FROM schoolnet_private.school_bulletin_v2_snapshots x
 JOIN schoolnet_private.school_bulletin_v2_pdf_artifacts a ON a.case_id=c.id AND a.school_id=c.school_id AND a.r25_scope_id=s.id AND a.snapshot_id=x.id AND a.document_revision=c.document_revision AND a.prepared_case_version=c.row_version AND a.prepared_by=c.approver_id AND a.status='prepared' AND a.bucket_id='schoolnet-v2-pilot-private-pdf' AND a.source_digest=x.source_digest
 JOIN schoolnet_private.school_bulletin_r25_pdf_reservations r ON r.case_id=c.id AND r.document_revision=c.document_revision AND r.school_id=c.school_id AND r.scope_id=s.id AND r.snapshot_id=x.id AND r.case_version=c.row_version AND r.actor_id=c.approver_id AND r.source_digest=x.source_digest AND r.pdf_sha256=a.pdf_sha256 AND r.bytes=a.bytes
 JOIN schoolnet_private.school_bulletin_v2_pilot_visas v ON v.artifact_id=a.id AND v.r25_scope_id=s.id AND v.actor_id=c.approver_id AND v.case_version=c.row_version AND v.pdf_sha256=a.pdf_sha256
 JOIN storage.objects o ON o.bucket_id=a.bucket_id AND o.name=a.object_path
 JOIN storage.buckets k ON k.id=o.bucket_id AND NOT k.public
 WHERE x.id=c.snapshot_id AND x.school_id=c.school_id AND x.r25_scope_id=s.id AND x.document_revision=c.document_revision AND x.school_year_id=c.school_year_id AND x.class_id=c.class_id AND x.period_id=c.period_id AND x.student_id=c.student_id
 AND x.source_digest=encode(sha256(convert_to(x.source_projection::text,'UTF8')),'hex')
 AND a.object_path=schoolnet_private.r25_pdf_path(c,x.source_digest,a.pdf_sha256)
 AND a.bytes BETWEEN 500 AND 1048576 AND a.object_fingerprint IS NOT NULL
 AND schoolnet_private.s4g6b_object_fingerprint(a.object_path,a.bytes)=a.object_fingerprint
 FOR SHARE OF x,a,r,v,o,k;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_REV_PUBLICATION_EVIDENCE' USING ERRCODE='42501';END IF;
 RETURN s;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_revision_publication_scope(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION schoolnet_private.r25_revision_binding_fence()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $f$
BEGIN
 IF NEW.document_revision NOT BETWEEN 1 AND 50 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_cases c WHERE c.id=NEW.case_id AND c.school_id=NEW.school_id AND c.document_revision=NEW.document_revision AND c.snapshot_id=NEW.snapshot_id AND c.requester_id=NEW.requester_id AND c.approver_id=NEW.approver_id AND c.row_version=NEW.case_version AND c.state='approved') THEN RAISE EXCEPTION 'R25_BINDING_REVISION_MISMATCH' USING ERRCODE='PT409';END IF;
 IF NEW.document_revision>1 THEN
  PERFORM schoolnet_private.r25_revision_publication_scope(NEW.case_id,NEW.configuration_id);
 END IF;
 RETURN NEW;
END $f$;
CREATE OR REPLACE FUNCTION schoolnet_private.r25_bind_case(p_school uuid,p_case uuid,p_expected_case_version integer,p_expected_config_version integer,p_authorizer uuid,p_publisher uuid,p_reason text)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET lock_timeout='2s' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE;
 cfg schoolnet_private.school_bulletin_publication_config_versions%ROWTYPE;
 am public.schoolnet_school_memberships%ROWTYPE; zm public.schoolnet_school_memberships%ROWTYPE; pm public.schoolnet_school_memberships%ROWTYPE;
 result uuid; why text:=btrim(p_reason);
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_config_scope(p_school,true,true);
 IF p_case IS NULL OR p_expected_case_version IS NULL OR p_expected_case_version<1 OR p_expected_config_version IS NULL OR p_expected_config_version<1
 OR why IS NULL OR char_length(why) NOT BETWEEN 5 AND 500 THEN RAISE EXCEPTION 'R25_BINDING_INVALID' USING ERRCODE='22023';END IF;
 SELECT * INTO cfg FROM schoolnet_private.school_bulletin_publication_config_versions WHERE school_id=p_school ORDER BY version DESC LIMIT 1;
 IF NOT FOUND OR cfg.version IS DISTINCT FROM p_expected_config_version THEN RAISE EXCEPTION 'R25_BINDING_CONFIG' USING ERRCODE='PT409';END IF;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case AND school_id=p_school FOR UPDATE;
 IF NOT FOUND OR c.state IS DISTINCT FROM 'approved' OR c.row_version IS DISTINCT FROM p_expected_case_version OR c.document_revision<1
 THEN RAISE EXCEPTION 'R25_BINDING_CASE' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_revision_publication_scope(c.id,cfg.id);
 PERFORM schoolnet_private.r25_binding_no_legacy(c.id);
 IF NOT schoolnet_private.r25_actor_matrix(cfg.mode,c.requester_id,c.approver_id,p_authorizer,p_publisher)
 THEN RAISE EXCEPTION 'R25_BINDING_SEPARATION' USING ERRCODE='42501';END IF;
 IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events e WHERE e.school_id=c.school_id AND e.case_id=c.id AND e.actor_id=c.approver_id AND e.action='approval_granted' AND e.to_version=c.row_version)
 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_snapshots s WHERE s.school_id=c.school_id AND s.id=c.snapshot_id AND s.document_revision=c.document_revision AND s.school_year_id=c.school_year_id AND s.class_id=c.class_id AND s.period_id=c.period_id AND s.student_id=c.student_id)
 THEN RAISE EXCEPTION 'R25_BINDING_APPROVAL' USING ERRCODE='42501';END IF;
 am:=schoolnet_private.r25_membership(c.school_id,c.approver_id,NULL,NULL);
 zm:=schoolnet_private.r25_membership(c.school_id,p_authorizer,NULL,NULL);
 pm:=schoolnet_private.r25_membership(c.school_id,p_publisher,NULL,NULL);
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_bindings b WHERE b.case_id=c.id AND b.document_revision=c.document_revision)
 THEN RAISE EXCEPTION 'R25_BINDING_EXISTS' USING ERRCODE='PT409';END IF;
 INSERT INTO schoolnet_private.school_bulletin_publication_bindings(school_id,case_id,configuration_id,document_revision,case_version,snapshot_id,requester_id,approver_id,authorizer_id,publisher_id,approver_membership_id,approver_assigned_at,authorizer_membership_id,authorizer_assigned_at,publisher_membership_id,publisher_assigned_at,created_by,decision_reference)
 VALUES(c.school_id,c.id,cfg.id,c.document_revision,c.row_version,c.snapshot_id,c.requester_id,c.approver_id,p_authorizer,p_publisher,am.id,am.assigned_at,zm.id,zm.assigned_at,pm.id,pm.assigned_at,auth.uid(),why) RETURNING id INTO result;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN result;
END $f$;

CREATE OR REPLACE FUNCTION schoolnet_private.r25_require_binding_actor(p_school uuid,p_case uuid,p_binding uuid,p_action text)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET lock_timeout='2s' AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE;
 c schoolnet_private.school_bulletin_v2_cases%ROWTYPE;
 cfg schoolnet_private.school_bulletin_publication_config_versions%ROWTYPE;
 expected uuid; role_name text;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 role_name:=schoolnet_private.r25_config_scope(p_school,false,true);
 IF role_name IS DISTINCT FROM 'school_admin' THEN RAISE EXCEPTION 'R25_BINDING_ACTOR' USING ERRCODE='42501';END IF;
 SELECT * INTO b FROM schoolnet_private.school_bulletin_publication_bindings x WHERE x.id=p_binding AND x.school_id=p_school AND x.case_id=p_case;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_BINDING_ACTOR' USING ERRCODE='42501';END IF;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases x WHERE x.id=b.case_id AND x.school_id=b.school_id FOR UPDATE;
 IF NOT FOUND OR c.state IS DISTINCT FROM 'approved' OR c.row_version IS DISTINCT FROM b.case_version
 OR c.document_revision IS DISTINCT FROM b.document_revision OR c.snapshot_id IS DISTINCT FROM b.snapshot_id
 OR c.approver_id IS DISTINCT FROM b.approver_id OR c.requester_id IS DISTINCT FROM b.requester_id
 THEN RAISE EXCEPTION 'R25_BINDING_STALE' USING ERRCODE='PT409';END IF;
 SELECT * INTO cfg FROM schoolnet_private.school_bulletin_publication_config_versions x WHERE x.id=b.configuration_id AND x.school_id=b.school_id;
 IF NOT FOUND OR NOT schoolnet_private.r25_actor_matrix(cfg.mode,b.requester_id,b.approver_id,b.authorizer_id,b.publisher_id)
 THEN RAISE EXCEPTION 'R25_BINDING_SEPARATION' USING ERRCODE='42501';END IF;
 expected:=CASE p_action WHEN 'authorize' THEN b.authorizer_id WHEN 'cancel' THEN b.authorizer_id WHEN 'request' THEN b.publisher_id WHEN 'finalize' THEN b.approver_id WHEN 'withdraw' THEN b.publisher_id ELSE NULL END;
 IF expected IS NULL OR expected IS DISTINCT FROM auth.uid() THEN RAISE EXCEPTION 'R25_BINDING_ACTOR' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.r25_membership(b.school_id,b.approver_id,b.approver_membership_id,b.approver_assigned_at);
 PERFORM schoolnet_private.r25_membership(b.school_id,b.authorizer_id,b.authorizer_membership_id,b.authorizer_assigned_at);
 PERFORM schoolnet_private.r25_membership(b.school_id,b.publisher_id,b.publisher_membership_id,b.publisher_assigned_at);
 PERFORM schoolnet_private.r25_revision_publication_scope(c.id,b.configuration_id);
 PERFORM schoolnet_private.r25_binding_no_legacy(c.id);
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN b.id;
END $f$;

CREATE OR REPLACE FUNCTION schoolnet_private.r25_open_publication_window(p_school uuid,p_binding uuid,p_days integer,p_reason text)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET lock_timeout='2s' AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; stamped timestamptz; s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_config_scope(p_school,true,true);
 IF p_days IS NULL OR p_days NOT BETWEEN 1 AND 7 OR p_reason IS NULL OR char_length(btrim(p_reason)) NOT BETWEEN 5 AND 500
 THEN RAISE EXCEPTION 'R25_WINDOW_INVALID' USING ERRCODE='22023';END IF;
 SELECT * INTO b FROM schoolnet_private.school_bulletin_publication_bindings WHERE id=p_binding AND school_id=p_school;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_WINDOW_DENIED' USING ERRCODE='42501';END IF;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=b.case_id AND school_id=b.school_id FOR UPDATE;
 IF NOT FOUND OR c.state IS DISTINCT FROM 'approved' OR c.row_version IS DISTINCT FROM b.case_version OR c.document_revision IS DISTINCT FROM b.document_revision OR c.snapshot_id IS DISTINCT FROM b.snapshot_id OR c.requester_id IS DISTINCT FROM b.requester_id OR c.approver_id IS DISTINCT FROM b.approver_id THEN RAISE EXCEPTION 'R25_BINDING_STALE' USING ERRCODE='PT409';END IF;
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_pending_events WHERE binding_id=b.id AND action='abandon')
 OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_windows WHERE binding_id=b.id)
 THEN RAISE EXCEPTION 'R25_WINDOW_CLOSED_OR_EXISTS' USING ERRCODE='PT409';END IF;
 s:=schoolnet_private.r25_revision_publication_scope(c.id,b.configuration_id);
 PERFORM schoolnet_private.r25_binding_no_legacy(c.id);
 PERFORM schoolnet_private.r25_membership(b.school_id,b.approver_id,b.approver_membership_id,b.approver_assigned_at);
 PERFORM schoolnet_private.r25_membership(b.school_id,b.authorizer_id,b.authorizer_membership_id,b.authorizer_assigned_at);
 PERFORM schoolnet_private.r25_membership(b.school_id,b.publisher_id,b.publisher_membership_id,b.publisher_assigned_at);
 stamped:=clock_timestamp();
 INSERT INTO schoolnet_private.school_bulletin_publication_windows VALUES(b.id,auth.uid(),stamped,least(stamped+make_interval(days=>p_days),s.valid_until),btrim(p_reason));
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN b.id;
END $f$;

CREATE OR REPLACE FUNCTION schoolnet_private.r25_pending_evidence(p_binding uuid,p_sha text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; a schoolnet_private.school_bulletin_v2_pdf_artifacts%ROWTYPE; v schoolnet_private.school_bulletin_v2_pilot_visas%ROWTYPE; ps schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE;
BEGIN
 SELECT * INTO STRICT b FROM schoolnet_private.school_bulletin_publication_bindings WHERE id=p_binding;
 ps:=schoolnet_private.r25_revision_publication_scope(b.case_id,b.configuration_id);
 IF p_sha IS NULL OR p_sha !~ '^[0-9a-f]{64}$' THEN RAISE EXCEPTION 'R25_EVIDENCE_DENIED' USING ERRCODE='42501';END IF;
 SELECT f.* INTO STRICT a FROM schoolnet_private.school_bulletin_v2_pdf_artifacts f JOIN schoolnet_private.school_bulletin_v2_snapshots s ON s.id=b.snapshot_id AND s.school_id=b.school_id AND s.document_revision=b.document_revision
 WHERE f.r25_scope_id=ps.id AND s.r25_scope_id=ps.id AND f.school_id=b.school_id AND f.case_id=b.case_id AND f.snapshot_id=b.snapshot_id AND f.document_revision=b.document_revision AND f.prepared_case_version=b.case_version AND f.prepared_by=b.approver_id AND f.status='prepared' AND f.bucket_id='schoolnet-v2-pilot-private-pdf' AND f.pdf_sha256=p_sha AND f.bytes BETWEEN 500 AND 1048576 AND f.source_digest=s.source_digest AND s.source_digest=encode(sha256(convert_to(s.source_projection::text,'UTF8')),'hex') FOR SHARE OF f,s;
 SELECT * INTO STRICT v FROM schoolnet_private.school_bulletin_v2_pilot_visas x WHERE x.r25_scope_id=ps.id AND x.artifact_id=a.id AND x.actor_id=b.approver_id AND x.case_version=b.case_version AND x.pdf_sha256=a.pdf_sha256 FOR SHARE;
 PERFORM 1 FROM storage.objects o JOIN storage.buckets k ON k.id=o.bucket_id AND NOT k.public WHERE o.bucket_id=a.bucket_id AND o.name=a.object_path FOR SHARE OF o,k;
 IF NOT FOUND OR a.object_fingerprint IS NULL OR schoolnet_private.s4g6b_object_fingerprint(a.object_path,a.bytes) IS DISTINCT FROM a.object_fingerprint THEN RAISE EXCEPTION 'R25_EVIDENCE_DENIED' USING ERRCODE='42501';END IF;
 RETURN jsonb_build_object('artifactId',a.id,'visaId',v.id,'sha256',a.pdf_sha256,'sourceDigest',a.source_digest,'fingerprint',a.object_fingerprint,'bytes',a.bytes);
EXCEPTION WHEN no_data_found OR too_many_rows THEN RAISE EXCEPTION 'R25_EVIDENCE_DENIED' USING ERRCODE='42501';
END $f$;

CREATE OR REPLACE FUNCTION schoolnet_private.r25_final_request(p_binding uuid,p_request uuid)
RETURNS schoolnet_private.school_bulletin_publication_pending_events LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE;
 p schoolnet_private.school_bulletin_publication_pending_events%ROWTYPE; a schoolnet_private.school_bulletin_publication_pending_events%ROWTYPE; proof jsonb;
BEGIN
 SELECT * INTO STRICT b FROM schoolnet_private.school_bulletin_publication_bindings WHERE id=p_binding;
 SELECT * INTO STRICT c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=b.case_id AND school_id=b.school_id FOR UPDATE;
 IF c.state IS DISTINCT FROM 'approved' OR c.row_version IS DISTINCT FROM b.case_version OR c.document_revision IS DISTINCT FROM b.document_revision OR c.snapshot_id IS DISTINCT FROM b.snapshot_id OR c.requester_id IS DISTINCT FROM b.requester_id OR c.approver_id IS DISTINCT FROM b.approver_id THEN RAISE EXCEPTION 'R25_BINDING_STALE' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_revision_publication_scope(b.case_id,b.configuration_id);
 PERFORM schoolnet_private.r25_binding_no_legacy(b.case_id);
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events WHERE binding_id=b.id) THEN RAISE EXCEPTION 'R25_FINAL_TERMINAL' USING ERRCODE='PT409';END IF;
 SELECT * INTO p FROM schoolnet_private.school_bulletin_publication_pending_events WHERE binding_id=b.id ORDER BY sequence_no DESC LIMIT 1;
 IF NOT FOUND OR p.id IS DISTINCT FROM p_request OR p.action<>'request' OR p.actor_id IS DISTINCT FROM b.publisher_id OR p.expires_at<=clock_timestamp()
 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_windows w WHERE w.binding_id=b.id AND w.valid_from<=clock_timestamp() AND w.valid_until>clock_timestamp()) THEN RAISE EXCEPTION 'R25_FINAL_REQUEST' USING ERRCODE='PT409';END IF;
 SELECT * INTO a FROM schoolnet_private.school_bulletin_publication_pending_events WHERE binding_id=b.id AND id=p.previous_event_id;
 IF NOT FOUND OR a.action<>'authorize' OR a.actor_id IS DISTINCT FROM b.authorizer_id OR a.sequence_no+1<>p.sequence_no OR a.expires_at<=clock_timestamp() OR (a.artifact_id,a.visa_id,a.pdf_sha256,a.source_digest,a.object_fingerprint,a.bytes) IS DISTINCT FROM (p.artifact_id,p.visa_id,p.pdf_sha256,p.source_digest,p.object_fingerprint,p.bytes) THEN RAISE EXCEPTION 'R25_FINAL_REQUEST' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_membership(b.school_id,b.approver_id,b.approver_membership_id,b.approver_assigned_at);
 PERFORM schoolnet_private.r25_membership(b.school_id,b.authorizer_id,b.authorizer_membership_id,b.authorizer_assigned_at);
 PERFORM schoolnet_private.r25_membership(b.school_id,b.publisher_id,b.publisher_membership_id,b.publisher_assigned_at);
 proof:=schoolnet_private.r25_pending_evidence(b.id,p.pdf_sha256);
 IF (p.artifact_id::text,p.visa_id::text,p.pdf_sha256,p.source_digest,p.object_fingerprint,p.bytes) IS DISTINCT FROM (proof->>'artifactId',proof->>'visaId',proof->>'sha256',proof->>'sourceDigest',proof->>'fingerprint',(proof->>'bytes')::integer) THEN RAISE EXCEPTION 'R25_EVIDENCE_CHANGED' USING ERRCODE='PT409';END IF;
 RETURN p;
END $f$;

CREATE OR REPLACE FUNCTION schoolnet_private.r25_live_source_check(p_binding uuid,p_request uuid)
RETURNS void LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; p schoolnet_private.school_bulletin_publication_pending_events%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; live jsonb;
BEGIN
 SELECT * INTO STRICT b FROM schoolnet_private.school_bulletin_publication_bindings WHERE id=p_binding;
 SELECT * INTO STRICT p FROM schoolnet_private.school_bulletin_publication_pending_events WHERE id=p_request AND binding_id=b.id;
 SELECT * INTO STRICT c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=b.case_id AND school_id=b.school_id;
 PERFORM schoolnet_private.r25_revision_publication_scope(c.id,b.configuration_id);
 live:=schoolnet_private.r25_verify_approved_source(c.id);
 IF live->>'caseId' IS DISTINCT FROM c.id::text OR live->>'schoolId' IS DISTINCT FROM c.school_id::text OR live->>'schoolYearId' IS DISTINCT FROM c.school_year_id::text OR live->>'classId' IS DISTINCT FROM c.class_id::text OR live->>'periodId' IS DISTINCT FROM c.period_id::text OR live->>'studentId' IS DISTINCT FROM c.student_id::text OR live->>'snapshotId' IS DISTINCT FROM b.snapshot_id::text OR live->>'documentRevision' IS DISTINCT FROM b.document_revision::text OR live->>'caseState' IS DISTINCT FROM 'approved' OR live->>'sourceDigest' IS DISTINCT FROM p.source_digest OR encode(sha256(convert_to((live->'projection')::text,'UTF8')),'hex') IS DISTINCT FROM p.source_digest THEN RAISE EXCEPTION 'R25_LIVE_SOURCE_CHANGED' USING ERRCODE='PT409';END IF;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_revision_binding_fence(),schoolnet_private.r25_bind_case(uuid,uuid,integer,integer,uuid,uuid,text),schoolnet_private.r25_require_binding_actor(uuid,uuid,uuid,text),schoolnet_private.r25_open_publication_window(uuid,uuid,integer,text),schoolnet_private.r25_pending_evidence(uuid,text),schoolnet_private.r25_final_request(uuid,uuid),schoolnet_private.r25_live_source_check(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
COMMIT;
