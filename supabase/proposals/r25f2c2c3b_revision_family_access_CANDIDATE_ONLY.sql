-- R2.5-F.2-C.2-C.3-B CANDIDATE ONLY. After C3A family and C3A revision companion; only current published revision and exact grant.
-- No hosted grants, migrations or activation.
BEGIN;
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='60s';
CREATE OR REPLACE FUNCTION schoolnet_private.r25_family_grant(p_school uuid,p_binding uuid,p_recipient uuid,p_role text,p_link uuid,p_days integer,p_reason text)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; ps schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; stamp timestamptz; deadline timestamptz; result uuid; why text:=btrim(p_reason);
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_config_scope(p_school,true,true);
 IF p_days IS NULL OR p_days NOT BETWEEN 1 AND 7 OR why IS NULL OR char_length(why) NOT BETWEEN 5 AND 500 OR p_recipient IS NULL OR p_role IS NULL OR p_role NOT IN ('parent','student') THEN RAISE EXCEPTION 'R25_FAMILY_GRANT_INVALID' USING ERRCODE='22023';END IF;
 SELECT * INTO b FROM schoolnet_private.school_bulletin_publication_bindings x WHERE x.id=p_binding AND x.school_id=p_school;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases x WHERE x.id=b.case_id AND x.school_id=b.school_id FOR UPDATE;
 IF NOT FOUND OR c.row_version IS DISTINCT FROM b.case_version OR c.document_revision IS DISTINCT FROM b.document_revision OR c.snapshot_id IS DISTINCT FROM b.snapshot_id THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 ps:=schoolnet_private.r25_revision_publication_scope(c.id,b.configuration_id);
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_pending_events x WHERE x.binding_id=b.id AND x.action='abandon') OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events x WHERE x.binding_id=b.id AND x.action='withdrawn') THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM auth.users WHERE id IN(p_recipient,c.student_id) ORDER BY id FOR SHARE;
 IF p_role='parent' THEN
  PERFORM 1 FROM public.parent_links WHERE id=p_link AND parent_id=p_recipient AND student_id=c.student_id FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 END IF;
 IF NOT schoolnet_private.r25_family_recipient_current(c.school_id,c.school_year_id,c.class_id,c.student_id,p_recipient,p_role,p_link) THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_r25_family_grants g WHERE g.binding_id=b.id AND g.recipient_id=p_recipient) THEN RAISE EXCEPTION 'R25_FAMILY_GRANT_EXISTS' USING ERRCODE='PT409';END IF;
 stamp:=clock_timestamp(); deadline:=least(stamp+make_interval(days=>p_days),ps.valid_until);
 IF deadline<=stamp THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 INSERT INTO schoolnet_private.school_bulletin_r25_family_grants(binding_id,recipient_id,recipient_role,parent_link_id,actor_id,reason,valid_from,valid_until)
 VALUES(b.id,p_recipient,p_role,p_link,auth.uid(),why,stamp,deadline) RETURNING id INTO result;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN result;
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
 WHERE c.id=p_case AND c.state='approved' AND b.document_revision BETWEEN 1 AND 50 AND b.case_version=3*b.document_revision
 AND (b.document_revision=1 OR EXISTS(
  SELECT 1 FROM schoolnet_private.school_bulletin_r25_pdf_reservations res
  WHERE res.case_id=b.case_id AND res.document_revision=b.document_revision AND res.school_id=b.school_id AND res.scope_id=ps.id
  AND res.snapshot_id=b.snapshot_id AND res.case_version=b.case_version AND res.actor_id=b.approver_id
  AND res.source_digest=p.source_digest AND res.pdf_sha256=p.pdf_sha256 AND res.bytes=p.bytes
 ))
 AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_r25_family_revocations z WHERE z.grant_id=g.id)
 AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_r25_scope_closures z WHERE z.scope_id=ps.id)
 AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events x WHERE x.binding_id=b.id AND x.action='withdrawn')
 AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_pending_events x WHERE x.binding_id=b.id AND x.sequence_no>p.sequence_no)
 AND cv.id=(SELECT x.id FROM schoolnet_private.school_bulletin_publication_config_versions x WHERE x.school_id=c.school_id ORDER BY x.version DESC LIMIT 1)
 AND schoolnet_private.r25_family_recipient_current(c.school_id,c.school_year_id,c.class_id,c.student_id,g.recipient_id,g.recipient_role,g.parent_link_id)
 AND a.object_path=schoolnet_private.r25_pdf_path(c,p.source_digest,p.pdf_sha256)
 AND schoolnet_private.s4g6b_object_fingerprint(a.object_path,a.bytes)=p.object_fingerprint;
$f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_family_grant(uuid,uuid,uuid,text,uuid,integer,text),schoolnet_private.r25_family_manifest(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
COMMIT;
