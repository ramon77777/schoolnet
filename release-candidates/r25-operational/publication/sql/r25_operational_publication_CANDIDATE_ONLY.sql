-- Candidate only. No grants, no activation, no data migration. Install after pedagogy/document.
-- A correction invalidates all previous subject visas and preserves every frozen PDF.
-- Restrict only the new namespace; no changes to legacy object access.
CREATE POLICY r25_op_private_direct_guard ON storage.objects AS RESTRICTIVE FOR ALL TO anon,authenticated
 USING (bucket_id<>'schoolnet-v2-pilot-private-pdf' OR name NOT LIKE 'r25-operational/%')
 WITH CHECK (bucket_id<>'schoolnet-v2-pilot-private-pdf' OR name NOT LIKE 'r25-operational/%');
CREATE TABLE schoolnet_private.r25_op_pub_requests(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 dossier_id uuid NOT NULL REFERENCES schoolnet_private.r25_op_dossiers(id),
 snapshot_id uuid NOT NULL REFERENCES schoolnet_private.r25_op_document_events(id),
 actor_id uuid NOT NULL, authority_id uuid NOT NULL, session_id uuid NOT NULL,
 source_digest text NOT NULL CHECK(source_digest ~ '^[0-9a-f]{64}$'),
 recipients jsonb NOT NULL CHECK(jsonb_typeof(recipients)='array' AND jsonb_array_length(recipients) BETWEEN 1 AND 20),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE TABLE schoolnet_private.r25_op_publications(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 request_id uuid NOT NULL UNIQUE REFERENCES schoolnet_private.r25_op_pub_requests(id),
 dossier_id uuid NOT NULL REFERENCES schoolnet_private.r25_op_dossiers(id),
 snapshot_id uuid NOT NULL UNIQUE REFERENCES schoolnet_private.r25_op_document_events(id),
 sha256 text NOT NULL CHECK(sha256 ~ '^[0-9a-f]{64}$'),
 bytes integer NOT NULL CHECK(bytes BETWEEN 500 AND 1048576),
 object_path text NOT NULL UNIQUE, fingerprint text NOT NULL CHECK(fingerprint ~ '^[0-9a-f]{64}$'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE TABLE schoolnet_private.r25_op_withdrawals(
 publication_id uuid PRIMARY KEY REFERENCES schoolnet_private.r25_op_publications(id),
 actor_id uuid NOT NULL, authority_id uuid NOT NULL,
 reason text NOT NULL CHECK(char_length(btrim(reason)) BETWEEN 5 AND 500),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE INDEX r25_op_publication_dossier ON schoolnet_private.r25_op_publications(dossier_id);
ALTER TABLE schoolnet_private.r25_op_pub_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE schoolnet_private.r25_op_publications ENABLE ROW LEVEL SECURITY;
ALTER TABLE schoolnet_private.r25_op_withdrawals ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON schoolnet_private.r25_op_pub_requests,schoolnet_private.r25_op_publications,schoolnet_private.r25_op_withdrawals FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER r25_op_req_immutable BEFORE UPDATE OR DELETE ON schoolnet_private.r25_op_pub_requests FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_op_immutable();
CREATE TRIGGER r25_op_pub_immutable BEFORE UPDATE OR DELETE ON schoolnet_private.r25_op_publications FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_op_immutable();
CREATE TRIGGER r25_op_withdraw_immutable BEFORE UPDATE OR DELETE ON schoolnet_private.r25_op_withdrawals FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_op_immutable();

CREATE FUNCTION schoolnet_private.r25_op_pub_recipients(d schoolnet_private.r25_op_dossiers)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog AS $f$
 SELECT coalesce(jsonb_agg(jsonb_build_object('recipientId',x.recipient,'role',x.role,'linkId',x.link) ORDER BY x.recipient,x.link),'[]')
 FROM (SELECT d.student_id recipient,'student'::text role,NULL::uuid link
       UNION ALL SELECT l.parent_id,'parent',l.id FROM public.parent_links l WHERE l.student_id=d.student_id) x
 WHERE schoolnet_private.r25_family_recipient_current(d.school_id,d.year_id,d.class_id,d.student_id,x.recipient,x.role,x.link);
$f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_op_pub_recipients(schoolnet_private.r25_op_dossiers) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_op_pub_path(d schoolnet_private.r25_op_dossiers,r schoolnet_private.r25_op_pub_requests,p_sha text)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path=pg_catalog AS $f$
 SELECT 'r25-operational/'||d.school_id||'/'||d.year_id||'/'||d.class_id||'/'||d.period_id||'/'||d.id||'/'||r.snapshot_id||'/'||r.id||'/'||p_sha||'.pdf';
$f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_op_pub_path(schoolnet_private.r25_op_dossiers,schoolnet_private.r25_op_pub_requests,text) FROM PUBLIC,anon,authenticated,service_role;

-- The same per-dossier lock serializes publish, withdrawal, reopening and pedagogical changes.
CREATE FUNCTION schoolnet_r25_operational_api.publication(p_action text,p_dossier uuid,p_snapshot uuid DEFAULT NULL,p_recipients uuid[] DEFAULT NULL,p_request uuid DEFAULT NULL,p_reason text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE d schoolnet_private.r25_op_dossiers; r schoolnet_private.r25_op_pub_requests; b schoolnet_private.r25_op_publications;
 a record; f record; actor uuid:=auth.uid(); authority uuid; src jsonb; candidates jsonb; selected jsonb; rid uuid;
BEGIN
 IF p_action IS NULL OR p_action NOT IN ('read','request','source','withdraw','reopen') OR p_dossier IS NULL THEN RAISE EXCEPTION 'R25_PUBLICATION_REQUEST' USING ERRCODE='22023';END IF;
 PERFORM schoolnet_private.s4g6b25_session(p_action IN ('request','withdraw','reopen'));
 SELECT * INTO STRICT d FROM schoolnet_private.r25_op_dossiers WHERE id=p_dossier;
 PERFORM schoolnet_private.c3c3_require_school_admin(d.school_id);
 SELECT m.id INTO STRICT authority FROM public.schoolnet_school_memberships m WHERE m.school_id=d.school_id AND m.user_id=actor AND m.member_role='school_admin' AND m.status='active' AND m.revoked_at IS NULL;
 IF p_action IN ('request','withdraw','reopen') THEN
  IF current_setting('transaction_isolation')<>'read committed' THEN RAISE EXCEPTION 'R25_RETRY' USING ERRCODE='40001';END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(d.school_id::text||':'||d.year_id::text||':'||d.class_id::text||':'||d.period_id::text||':'||d.student_id::text,8252026));
  PERFORM schoolnet_private.c3c3_require_school_admin(d.school_id);
  PERFORM 1 FROM public.schoolnet_school_memberships m WHERE m.id=authority AND m.status='active' AND m.revoked_at IS NULL FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'R25_ACTOR_DENIED' USING ERRCODE='42501';END IF;
 END IF;
 SELECT * INTO a FROM schoolnet_private.r25_op_events WHERE dossier_id=d.id AND kind<>'visa' ORDER BY seq DESC LIMIT 1;
 SELECT * INTO f FROM schoolnet_private.r25_op_document_events WHERE dossier_id=d.id AND approval_id=a.id AND kind='frozen';
 SELECT * INTO b FROM schoolnet_private.r25_op_publications WHERE dossier_id=d.id AND NOT EXISTS(SELECT 1 FROM schoolnet_private.r25_op_withdrawals w WHERE w.publication_id=r25_op_publications.id);
 candidates:=schoolnet_private.r25_op_pub_recipients(d);
 IF p_action='read' THEN
  RETURN jsonb_build_object('dossierId',d.id,'snapshotId',f.id,'approvalId',a.id,'publicationId',b.id,'published',b.id IS NOT NULL,
    'publishedRecipients',coalesce((SELECT jsonb_agg(x.value||jsonb_build_object('name',coalesce(nullif(btrim(pr.full_name),''),'Compte habilité'),'current',candidates @> jsonb_build_array(x.value)))
     FROM schoolnet_private.r25_op_pub_requests q CROSS JOIN LATERAL jsonb_array_elements(q.recipients) x JOIN public.profiles pr ON pr.id=(x.value->>'recipientId')::uuid WHERE q.id=b.request_id),'[]'),
    'canReopen',a.kind='approved' AND b.id IS NULL,'alreadyPublished',EXISTS(SELECT 1 FROM schoolnet_private.r25_op_publications WHERE snapshot_id=f.id),
    'recipients',coalesce((SELECT jsonb_agg(x.value||jsonb_build_object('name',coalesce(nullif(btrim(pr.full_name),''),'Compte habilité'))) FROM jsonb_array_elements(candidates) x JOIN public.profiles pr ON pr.id=(x.value->>'recipientId')::uuid),'[]'));
 END IF;
 IF p_action='withdraw' THEN
  IF b.id IS NULL OR b.snapshot_id IS DISTINCT FROM p_snapshot OR b.id IS DISTINCT FROM p_request OR coalesce(char_length(btrim(p_reason)),0) NOT BETWEEN 5 AND 500 THEN RAISE EXCEPTION 'R25_WITHDRAW_CHANGED' USING ERRCODE='40001';END IF;
  INSERT INTO schoolnet_private.r25_op_withdrawals VALUES(b.id,actor,authority,btrim(p_reason),clock_timestamp());
  RETURN jsonb_build_object('withdrawn',b.id);
 END IF;
 IF p_action='reopen' THEN
  IF a.kind IS DISTINCT FROM 'approved' OR a.id IS DISTINCT FROM p_request OR b.id IS NOT NULL OR coalesce(char_length(btrim(p_reason)),0) NOT BETWEEN 5 AND 500 THEN RAISE EXCEPTION 'R25_REOPEN_CHANGED' USING ERRCODE='40001';END IF;
  IF schoolnet_private.r25_operational_open_guard(d.school_id,d.year_id,d.class_id,d.period_id,d.student_id)<>'READY_FOR_ROLE_CHECKS' THEN RAISE EXCEPTION 'R25_SCOPE_BLOCKED' USING ERRCODE='42501';END IF;
  INSERT INTO schoolnet_private.r25_op_events(dossier_id,actor_id,kind,source_digest,authority_id,related_event_id,payload)
  VALUES(d.id,actor,'reopened',a.source_digest,authority,a.id,jsonb_build_object('reason',btrim(p_reason))) RETURNING id INTO rid;
  RETURN jsonb_build_object('reopened',rid);
 END IF;
 IF a.kind IS DISTINCT FROM 'approved' OR f.id IS NULL OR b.id IS NOT NULL OR EXISTS(SELECT 1 FROM schoolnet_private.r25_op_publications WHERE snapshot_id=f.id) THEN RAISE EXCEPTION 'R25_PUBLICATION_UNAVAILABLE' USING ERRCODE='42501';END IF;
 src:=schoolnet_r25_operational_api.document('source',d.school_id,d.year_id,d.class_id,d.period_id,d.student_id,NULL,NULL,f.id,NULL);
 IF p_action='request' THEN
  IF f.id IS DISTINCT FROM p_snapshot OR coalesce(cardinality(p_recipients),0) NOT BETWEEN 1 AND 20 OR array_position(p_recipients,NULL) IS NOT NULL THEN RAISE EXCEPTION 'R25_RECIPIENTS_REQUIRED' USING ERRCODE='22023';END IF;
  SELECT jsonb_agg(x.value ORDER BY x.value->>'recipientId') INTO selected FROM jsonb_array_elements(candidates) x WHERE (x.value->>'recipientId')::uuid=ANY(p_recipients);
  IF jsonb_array_length(selected) IS DISTINCT FROM cardinality(p_recipients) OR (SELECT count(DISTINCT x) FROM unnest(p_recipients) x)<>cardinality(p_recipients)
  THEN RAISE EXCEPTION 'R25_RECIPIENT_DENIED' USING ERRCODE='42501';END IF;
  -- Reuse an unexpired identical intent; cap new intent creation per snapshot.
  SELECT q.id INTO rid FROM schoolnet_private.r25_op_pub_requests q WHERE q.dossier_id=d.id AND q.snapshot_id=f.id AND q.actor_id=actor AND q.authority_id=authority AND q.session_id::text=auth.jwt()->>'session_id' AND q.source_digest=src->'expected'->>'sourceDigest' AND q.recipients=selected AND q.created_at>=clock_timestamp()-interval '5 minutes' ORDER BY q.created_at DESC LIMIT 1;
  IF rid IS NOT NULL THEN RETURN jsonb_build_object('requestId',rid);END IF;
  IF (SELECT count(*) FROM schoolnet_private.r25_op_pub_requests q WHERE q.snapshot_id=f.id AND q.created_at>=clock_timestamp()-interval '5 minutes')>=5 THEN RAISE EXCEPTION 'R25_RETRY_LATER' USING ERRCODE='22023';END IF;
  INSERT INTO schoolnet_private.r25_op_pub_requests(dossier_id,snapshot_id,actor_id,authority_id,session_id,source_digest,recipients)
  VALUES(d.id,f.id,actor,authority,(auth.jwt()->>'session_id')::uuid,src->'expected'->>'sourceDigest',selected) RETURNING id INTO rid;
  RETURN jsonb_build_object('requestId',rid);
 END IF;
 SELECT * INTO STRICT r FROM schoolnet_private.r25_op_pub_requests WHERE id=p_request AND dossier_id=d.id;
 IF r.snapshot_id<>f.id OR r.actor_id<>actor OR r.authority_id<>authority OR r.session_id::text IS DISTINCT FROM auth.jwt()->>'session_id'
 OR r.created_at<clock_timestamp()-interval '5 minutes' OR r.source_digest IS DISTINCT FROM src->'expected'->>'sourceDigest'
 OR NOT candidates @> r.recipients THEN RAISE EXCEPTION 'R25_REQUEST_STALE' USING ERRCODE='42501';END IF;
 RETURN src||jsonb_build_object('requestId',r.id);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_r25_operational_api.publication(text,uuid,uuid,uuid[],uuid,text) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_r25_operational_publication(p_action text,p_dossier uuid,p_snapshot uuid DEFAULT NULL,p_recipients uuid[] DEFAULT NULL,p_request uuid DEFAULT NULL,p_reason text DEFAULT NULL)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_r25_operational_api.publication(p_action,p_dossier,p_snapshot,p_recipients,p_request,p_reason)
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_r25_operational_publication(text,uuid,uuid,uuid[],uuid,text) FROM PUBLIC,anon,authenticated,service_role;

-- Only the trusted Edge worker can commit, following actual byte read-back.
-- Original user's verified claims are temporarily reinstated to reuse the exact source/session/role checks.
CREATE FUNCTION schoolnet_r25_operational_api.publish_worker(p_dossier uuid,p_request uuid,p_actor uuid,p_session uuid,p_exp bigint,p_content bytea)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE d schoolnet_private.r25_op_dossiers; r schoolnet_private.r25_op_pub_requests; src jsonb; sha text; path text; fp text; result uuid; claims text;
BEGIN
 IF auth.jwt()->>'role' IS DISTINCT FROM 'service_role' OR p_actor IS NULL OR p_session IS NULL OR p_exp IS NULL OR p_exp<=extract(epoch FROM clock_timestamp()) OR p_exp>extract(epoch FROM clock_timestamp()+interval '24 hours') OR p_content IS NULL OR octet_length(p_content) NOT BETWEEN 500 AND 1048576
 OR substring(p_content from 1 for 5)<>convert_to('%PDF-','UTF8') THEN RAISE EXCEPTION 'R25_WORKER_DENIED' USING ERRCODE='42501';END IF;
 SELECT * INTO STRICT d FROM schoolnet_private.r25_op_dossiers WHERE id=p_dossier;
 PERFORM pg_advisory_xact_lock(hashtextextended(d.school_id::text||':'||d.year_id::text||':'||d.class_id::text||':'||d.period_id::text||':'||d.student_id::text,8252026));
 SELECT * INTO STRICT r FROM schoolnet_private.r25_op_pub_requests WHERE id=p_request AND dossier_id=d.id AND actor_id=p_actor AND session_id=p_session;
 claims:=current_setting('request.jwt.claims',true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',p_actor,'role','authenticated','session_id',p_session,'exp',p_exp)::text,true);
 PERFORM schoolnet_private.s4g6b25_session(true);
 -- Pin the original administrative membership and nominated relationship incarnations.
 PERFORM 1 FROM public.schoolnet_school_memberships m WHERE m.id=r.authority_id AND m.school_id=d.school_id AND m.user_id=p_actor AND m.member_role='school_admin' AND m.status='active' AND m.revoked_at IS NULL FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_ACTOR_DENIED' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM schoolnet_private.r25_operational_years y WHERE y.school_id=d.school_id AND y.school_year_id=d.year_id AND y.enabled FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_SCOPE_BLOCKED' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM auth.users u WHERE u.id=d.student_id OR u.id IN (SELECT (x.value->>'recipientId')::uuid FROM jsonb_array_elements(r.recipients) x) ORDER BY u.id FOR SHARE;
 PERFORM 1 FROM public.parent_links l WHERE l.id IN (SELECT (x.value->>'linkId')::uuid FROM jsonb_array_elements(r.recipients) x WHERE x.value->>'role'='parent') ORDER BY l.id FOR SHARE;
 src:=schoolnet_r25_operational_api.publication('source',d.id,NULL,NULL,r.id,NULL);
 sha:=encode(sha256(p_content),'hex');path:=schoolnet_private.r25_op_pub_path(d,r,sha);
 PERFORM 1 FROM storage.objects o JOIN storage.buckets k ON k.id=o.bucket_id AND NOT k.public WHERE o.bucket_id='schoolnet-v2-pilot-private-pdf' AND o.name=path FOR SHARE OF o,k;
 fp:=schoolnet_private.s4g6b_object_fingerprint(path,octet_length(p_content));
 IF fp IS NULL THEN RAISE EXCEPTION 'R25_STORAGE_PROOF_REQUIRED' USING ERRCODE='42501';END IF;
 INSERT INTO schoolnet_private.r25_op_publications(request_id,dossier_id,snapshot_id,sha256,bytes,object_path,fingerprint)
 VALUES(r.id,d.id,r.snapshot_id,sha,octet_length(p_content),path,fp) RETURNING id INTO result;
 PERFORM schoolnet_private.s4g6b25_session(true);
 PERFORM set_config('request.jwt.claims',claims,true);
 RETURN jsonb_build_object('publicationId',result,'sha256',sha);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_r25_operational_api.publish_worker(uuid,uuid,uuid,uuid,bigint,bytea) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_r25_operational_publish_worker(p_dossier uuid,p_request uuid,p_actor uuid,p_session uuid,p_exp bigint,p_content bytea)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_r25_operational_api.publish_worker(p_dossier,p_request,p_actor,p_session,p_exp,p_content)
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_r25_operational_publish_worker(uuid,uuid,uuid,uuid,bigint,bytea) FROM PUBLIC,anon,authenticated,service_role;

-- Publication is immutable; availability is recalculated at every list/proof.
CREATE FUNCTION schoolnet_r25_operational_api.family(p_publication uuid DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE result jsonb; actor uuid:=auth.uid();
BEGIN
 PERFORM schoolnet_private.s4g6b25_session(false);
 IF public.get_my_role()::text NOT IN ('parent','student') THEN RAISE EXCEPTION 'R25_FAMILY_DENIED' USING ERRCODE='42501';END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('publicationId',b.id,'studentName',f.payload->'projection'->'professional'->'identity'->>'officialName',
  'schoolName',f.payload->'projection'->'professional'->'identity'->>'schoolName','periodName',f.payload->'projection'->'professional'->'identity'->>'periodName',
  'yearName',f.payload->'projection'->'professional'->'identity'->>'schoolYearName','publishedAt',b.created_at)
  ||CASE WHEN p_publication IS NULL THEN '{}'::jsonb ELSE jsonb_build_object('path',b.object_path,'sha256',b.sha256,'bytes',b.bytes,'fingerprint',b.fingerprint) END ORDER BY b.created_at DESC),'[]')
 INTO result FROM schoolnet_private.r25_op_publications b JOIN schoolnet_private.r25_op_pub_requests r ON r.id=b.request_id
 JOIN schoolnet_private.r25_op_dossiers d ON d.id=b.dossier_id JOIN schoolnet_private.r25_op_document_events f ON f.id=b.snapshot_id
 JOIN schoolnet_private.r25_operational_years y ON y.school_id=d.school_id AND y.school_year_id=d.year_id AND y.enabled
 JOIN public.schoolnet_schools s ON s.id=d.school_id AND s.status='active'
 WHERE (p_publication IS NULL OR b.id=p_publication) AND NOT EXISTS(SELECT 1 FROM schoolnet_private.r25_op_withdrawals w WHERE w.publication_id=b.id)
 AND EXISTS(SELECT 1 FROM jsonb_array_elements(r.recipients) x WHERE (x.value->>'recipientId')::uuid=actor AND schoolnet_private.r25_family_recipient_current(d.school_id,d.year_id,d.class_id,d.student_id,actor,x.value->>'role',(x.value->>'linkId')::uuid))
 AND EXISTS(SELECT 1 FROM public.student_enrollments e WHERE e.student_id=d.student_id AND e.school_year_id=d.year_id AND e.class_id=d.class_id AND e.status::text='active' AND char_length(btrim(e.enrollment_number))>0)
 AND b.fingerprint=schoolnet_private.s4g6b_object_fingerprint(b.object_path,b.bytes);
 IF p_publication IS NOT NULL THEN
  IF jsonb_array_length(result)<>1 THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;RETURN result->0;
 END IF;
 RETURN result;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_r25_operational_api.family(uuid) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_r25_operational_family(p_publication uuid DEFAULT NULL)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_r25_operational_api.family(p_publication)
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_r25_operational_family(uuid) FROM PUBLIC,anon,authenticated,service_role;
