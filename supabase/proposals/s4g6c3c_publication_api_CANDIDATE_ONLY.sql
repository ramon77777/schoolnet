-- S4-G.6-C3C CANDIDATE ONLY. Narrow publication API and one-use server receipt.
-- Requires reviewed C2A/B/C3A/B stack. No hosted activation, recipients or grants
-- to people, no existing function replacements, no JWT or role impersonation.
BEGIN;
CREATE TABLE schoolnet_private.school_bulletin_v2_publication_file_receipts(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 school_id uuid NOT NULL CHECK(school_id='815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid),
 case_id uuid NOT NULL,
 authorization_event_id uuid NOT NULL,
 request_id uuid NOT NULL,
 actor_id uuid NOT NULL CHECK(actor_id='616cd60a-5d06-4451-8e85-9fcc583f2774'::uuid),
 session_id uuid NOT NULL,
 case_version integer NOT NULL CHECK(case_version BETWEEN 1 AND 200),
 artifact_id uuid NOT NULL REFERENCES schoolnet_private.school_bulletin_v2_pdf_artifacts(id),
 pdf_sha256 text NOT NULL CHECK(pdf_sha256 ~ '^[0-9a-f]{64}$'),
 bytes integer NOT NULL CHECK(bytes BETWEEN 500 AND 1048576),
 object_fingerprint text NOT NULL CHECK(object_fingerprint ~ '^[0-9a-f]{64}$'),
 expected_publication_id uuid,
 operation_key uuid NOT NULL,
 created_at timestamptz NOT NULL,
 expires_at timestamptz NOT NULL,
 CHECK(expires_at>created_at AND expires_at<=created_at+interval '90 seconds'),
 FOREIGN KEY(school_id,case_id) REFERENCES schoolnet_private.school_bulletin_v2_cases(school_id,id),
 FOREIGN KEY(case_id,authorization_event_id,request_id) REFERENCES schoolnet_private.school_bulletin_v2_publication_requests(case_id,authorization_event_id,id),
 FOREIGN KEY(case_id,expected_publication_id) REFERENCES schoolnet_private.school_bulletin_v2_publication_events(case_id,id),
 UNIQUE(case_id,id)
);
CREATE TABLE schoolnet_private.school_bulletin_v2_publication_receipt_uses(
 receipt_id uuid PRIMARY KEY,
 case_id uuid NOT NULL,
 publication_event_id uuid NOT NULL,
 used_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 FOREIGN KEY(case_id,receipt_id) REFERENCES schoolnet_private.school_bulletin_v2_publication_file_receipts(case_id,id),
 FOREIGN KEY(case_id,publication_event_id) REFERENCES schoolnet_private.school_bulletin_v2_publication_events(case_id,id)
);
ALTER TABLE schoolnet_private.school_bulletin_v2_publication_file_receipts ENABLE ROW LEVEL SECURITY;
ALTER TABLE schoolnet_private.school_bulletin_v2_publication_receipt_uses ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE schoolnet_private.school_bulletin_v2_publication_file_receipts,schoolnet_private.school_bulletin_v2_publication_receipt_uses FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER s4g6c_file_receipt_history BEFORE UPDATE OR DELETE ON schoolnet_private.school_bulletin_v2_publication_file_receipts FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4d3k_immutable();
CREATE TRIGGER s4g6c_receipt_use_history BEFORE UPDATE OR DELETE ON schoolnet_private.school_bulletin_v2_publication_receipt_uses FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4d3k_immutable();

-- Dedicated private definer entrypoints are necessary to access protected
-- ledgers; all business/actor/session checks remain in the original contracts.
CREATE FUNCTION schoolnet_private.s4g6c_api_authorize(p_case uuid,p_version integer,p_sha text,p_action text,p_expected uuid,p_key uuid,p_reason text)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g6c_record_authorization(p_case,p_version,p_sha,p_action,p_expected,p_key,p_reason);
$f$;

REVOKE ALL ON FUNCTION schoolnet_private.s4g6c_api_authorize(uuid,integer,text,text,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4g6c_api_authorize(uuid,integer,text,text,uuid,uuid,text) TO authenticated;
CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_publication_authorize(p_case uuid,p_version integer,p_sha text,p_action text,p_expected uuid,p_key uuid,p_reason text)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g6c_api_authorize(p_case,p_version,p_sha,p_action,p_expected,p_key,p_reason);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_v2_pilot_publication_authorize(uuid,integer,text,text,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.schoolnet_bulletin_v2_pilot_publication_authorize(uuid,integer,text,text,uuid,uuid,text) TO authenticated;

CREATE FUNCTION schoolnet_private.s4g6c_api_request(p_case uuid,p_version integer,p_event uuid,p_sha text,p_previous uuid,p_key uuid)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g6c_request_publication(p_case,p_version,p_event,p_sha,p_previous,p_key);
$f$;

REVOKE ALL ON FUNCTION schoolnet_private.s4g6c_api_request(uuid,integer,uuid,text,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4g6c_api_request(uuid,integer,uuid,text,uuid,uuid) TO authenticated;
CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_publication_request(p_case uuid,p_version integer,p_event uuid,p_sha text,p_previous uuid,p_key uuid)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g6c_api_request(p_case,p_version,p_event,p_sha,p_previous,p_key);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_v2_pilot_publication_request(uuid,integer,uuid,text,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.schoolnet_bulletin_v2_pilot_publication_request(uuid,integer,uuid,text,uuid,uuid) TO authenticated;

CREATE FUNCTION schoolnet_private.s4g6c_api_withdraw(p_case uuid,p_expected uuid,p_key uuid,p_reason text)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g6c_withdraw_specimen(p_case,p_expected,p_key,p_reason);
$f$;

REVOKE ALL ON FUNCTION schoolnet_private.s4g6c_api_withdraw(uuid,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4g6c_api_withdraw(uuid,uuid,uuid,text) TO authenticated;
CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_publication_withdraw(p_case uuid,p_expected uuid,p_key uuid,p_reason text)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g6c_api_withdraw(p_case,p_expected,p_key,p_reason);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_v2_pilot_publication_withdraw(uuid,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.schoolnet_bulletin_v2_pilot_publication_withdraw(uuid,uuid,uuid,text) TO authenticated;


-- Discover only the one authorized pilot dossier, without a caller-supplied
-- school/student selector. Capability flags are not write authorizations.
CREATE FUNCTION schoolnet_private.s4g6c_api_controls()
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE actor uuid:=auth.uid(); c schoolnet_private.school_bulletin_v2_cases%ROWTYPE;
 a schoolnet_private.school_bulletin_v2_pdf_artifacts%ROWTYPE; au schoolnet_private.school_bulletin_v2_publication_authorization_events%ROWTYPE;
 r schoolnet_private.school_bulletin_v2_publication_requests%ROWTYPE; pub schoolnet_private.school_bulletin_v2_publication_events%ROWTYPE;
 approve boolean:=false; authorize boolean:=false; request boolean:=false; withdraw boolean:=false;
BEGIN
 PERFORM schoolnet_private.s4g6b25_session(false);
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases x WHERE x.school_id='815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid AND x.school_year_id='9583e1c8-528e-42f8-ac43-197da5a988d0'::uuid AND x.class_id='87c9efab-0a3d-4926-b713-cea0e35c0e32'::uuid AND x.period_id='1908827c-7349-442c-9ff8-8ff33835636e'::uuid AND x.student_id='3610b265-040c-48b8-8a52-15da7d2185be'::uuid;
 IF NOT FOUND THEN RETURN jsonb_build_object('available',false);END IF;
 IF actor='616cd60a-5d06-4451-8e85-9fcc583f2774'::uuid THEN
  PERFORM schoolnet_private.s4g6a_scope(c.school_id,c.period_id,c.class_id,c.student_id);
  approve:=schoolnet_private.s4g4b_has_grant(c.school_id,actor,'decide');
 ELSE
  SELECT coalesce(bool_or(g.capability='authorize_publication'),false),coalesce(bool_or(g.capability='execute_publication'),false),coalesce(bool_or(g.capability='withdraw'),false)
  INTO authorize,request,withdraw
  FROM schoolnet_private.school_bulletin_v2_publication_mandates g WHERE g.case_id=c.id AND g.user_id=actor
  AND schoolnet_private.s4g6c_mandate_effective(g.id,c.id,actor,g.capability);
 END IF;
 IF NOT (approve OR authorize OR request OR withdraw) THEN RETURN jsonb_build_object('available',false);END IF;
 SELECT x.* INTO a FROM schoolnet_private.school_bulletin_v2_pdf_artifacts x
 JOIN schoolnet_private.school_bulletin_v2_pilot_visas v ON v.artifact_id=x.id AND v.actor_id=c.approver_id AND v.case_version=c.row_version AND v.pdf_sha256=x.pdf_sha256
 WHERE x.case_id=c.id AND x.school_id=c.school_id AND x.document_revision=c.document_revision AND x.snapshot_id=c.snapshot_id
 AND x.prepared_case_version=c.row_version AND x.prepared_by=c.approver_id AND x.status='prepared' AND c.state='approved'
 AND schoolnet_private.s4g6b_object_fingerprint(x.object_path,x.bytes)=x.object_fingerprint;
 SELECT * INTO au FROM schoolnet_private.school_bulletin_v2_publication_authorization_events WHERE case_id=c.id ORDER BY sequence_no DESC LIMIT 1;
 IF au.id IS NOT NULL THEN SELECT * INTO r FROM schoolnet_private.school_bulletin_v2_publication_requests WHERE case_id=c.id AND authorization_event_id=au.id ORDER BY sequence_no DESC LIMIT 1;END IF;
 SELECT * INTO pub FROM schoolnet_private.school_bulletin_v2_publication_events WHERE case_id=c.id ORDER BY sequence_no DESC LIMIT 1;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN jsonb_build_object('available',true,'caseId',c.id,'version',c.row_version,'revision',c.document_revision,'state',c.state,
 'schoolName','Collège Test Code Auto','schoolYear','2026-2027','className','6e A','periodName','Premier trimestre','specimen',true,
 'capabilities',jsonb_build_object('authorize',authorize,'request',request,'finalize',coalesce(approve AND c.approver_id=actor,false),'withdraw',withdraw),
 'document',CASE WHEN a.id IS NULL THEN NULL ELSE jsonb_build_object('sha256',a.pdf_sha256,'bytes',a.bytes) END,
 'authorization',CASE WHEN au.id IS NULL THEN NULL ELSE jsonb_build_object('eventId',au.id,'status',au.action,'version',au.case_version,'revision',au.document_revision,'sha256',au.pdf_sha256) END,
 'request',CASE WHEN r.id IS NULL THEN NULL ELSE jsonb_build_object('requestId',r.id,'expiresAt',r.expires_at,'current',r.expires_at>clock_timestamp() AND schoolnet_private.s4g6c_mandate_effective(r.publisher_mandate_id,c.id,r.publisher_id,'execute_publication')) END,
 'publication',CASE WHEN pub.id IS NULL THEN NULL ELSE jsonb_build_object('eventId',pub.id,'status',pub.action,'version',pub.case_version,'revision',pub.document_revision,'currentRevision',pub.case_version=c.row_version AND pub.document_revision=c.document_revision AND c.state='approved') END);
END $f$;

REVOKE ALL ON FUNCTION schoolnet_private.s4g6c_api_controls() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4g6c_api_controls() TO authenticated;
CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_publication_controls()
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g6c_api_controls();
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_v2_pilot_publication_controls() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.schoolnet_bulletin_v2_pilot_publication_controls() TO authenticated;


-- Family catalogue uses the same exact proof as the download, not a weaker
-- visibility predicate. No student names, source contents or file locator.
CREATE FUNCTION schoolnet_private.s4g6c_api_family_list()
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE actor uuid:=auth.uid(); x record; proof jsonb; docs jsonb:='[]'::jsonb;
BEGIN
 PERFORM schoolnet_private.s4g6b25_session(false);
 IF NOT EXISTS(SELECT 1 FROM public.profiles WHERE id=actor AND role::text IN ('parent','student')) THEN RETURN docs;END IF;
 FOR x IN SELECT e.case_id,e.id FROM schoolnet_private.school_bulletin_v2_publication_events e
  JOIN schoolnet_private.school_bulletin_v2_family_test_access g ON g.case_id=e.case_id AND g.recipient_id=actor AND g.revoked_at IS NULL
  WHERE e.action='published_specimen' AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_publication_events z WHERE z.case_id=e.case_id AND z.sequence_no>e.sequence_no)
  ORDER BY e.created_at DESC LIMIT 1
 LOOP
  BEGIN
   proof:=schoolnet_private.s4g6c_family_download_proof(x.case_id,x.id);
   docs:=docs||jsonb_build_array(jsonb_build_object('caseId',proof->'caseId','publicationId',proof->'publicationId','revision',proof->'revision','bytes',proof->'bytes',
    'schoolName','Collège Test Code Auto','schoolYear','2026-2027','className','6e A','periodName','Premier trimestre','specimen',true));
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
 END LOOP;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN docs;
END $f$;

REVOKE ALL ON FUNCTION schoolnet_private.s4g6c_api_family_list() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4g6c_api_family_list() TO authenticated;
CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_my_published_bulletins()
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g6c_api_family_list();
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_v2_pilot_my_published_bulletins() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.schoolnet_bulletin_v2_pilot_my_published_bulletins() TO authenticated;


-- Preflight with the genuine approver session. Not a durable permission.
CREATE FUNCTION schoolnet_private.s4g6c_api_publish_preflight(p_case uuid,p_version integer,p_request uuid,p_sha text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE proof jsonb; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; e schoolnet_private.school_bulletin_v2_publication_authorization_events%ROWTYPE;
BEGIN
 proof:=schoolnet_private.s4g6c_final_publication_check(p_case,p_version,p_request,p_sha);
 SELECT * INTO STRICT c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case;
 SELECT * INTO STRICT e FROM schoolnet_private.school_bulletin_v2_publication_authorization_events WHERE id=(proof->>'authorizationEventId')::uuid AND case_id=c.id;
 RETURN jsonb_build_object('caseId',c.id,'version',c.row_version,'requestId',p_request,'schoolId',c.school_id,'schoolYearId',c.school_year_id,'classId',c.class_id,'periodId',c.period_id,'revision',c.document_revision,'sourceDigest',e.source_digest,'sha256',e.pdf_sha256,'bytes',e.bytes,'fingerprint',e.object_fingerprint);
END $f$;

REVOKE ALL ON FUNCTION schoolnet_private.s4g6c_api_publish_preflight(uuid,integer,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4g6c_api_publish_preflight(uuid,integer,uuid,text) TO authenticated;
CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_publication_preflight(p_case uuid,p_version integer,p_request uuid,p_sha text)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g6c_api_publish_preflight(p_case,p_version,p_request,p_sha);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_v2_pilot_publication_preflight(uuid,integer,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.schoolnet_bulletin_v2_pilot_publication_preflight(uuid,integer,uuid,text) TO authenticated;


-- Service-only receipt issuer in the already isolated worker schema.
-- It NEVER sets auth claims or calls the approver's source kernel. The Edge
-- verifies the actual JWT, retrieves private bytes, and sends them here.
-- A receipt alone cannot publish; the original user/session must consume it.
CREATE FUNCTION schoolnet_pdf_worker_private.s4g6c_issue_file_receipt(p_actor uuid,p_session uuid,p_exp bigint,p_case uuid,p_version integer,p_request uuid,p_sha text,p_expected uuid,p_key uuid,p_content bytea)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; r schoolnet_private.school_bulletin_v2_publication_requests%ROWTYPE;
 e schoolnet_private.school_bulletin_v2_publication_authorization_events%ROWTYPE; a schoolnet_private.school_bulletin_v2_pdf_artifacts%ROWTYPE;
 receipt uuid; stamped timestamptz:=clock_timestamp(); deadline timestamptz;
BEGIN
 IF auth.jwt()->>'role' IS DISTINCT FROM 'service_role' OR p_actor IS DISTINCT FROM '616cd60a-5d06-4451-8e85-9fcc583f2774'::uuid OR p_session IS NULL OR p_exp IS NULL
 OR p_exp<=extract(epoch FROM stamped) OR p_exp>extract(epoch FROM stamped+interval '24 hours')
 OR p_case IS NULL OR p_version IS NULL OR p_version NOT BETWEEN 1 AND 200 OR p_request IS NULL OR p_sha IS NULL OR p_sha !~ '^[0-9a-f]{64}$' OR p_key IS NULL
 OR p_content IS NULL OR octet_length(p_content) NOT BETWEEN 500 AND 1048576 THEN RAISE EXCEPTION 'S4G6C_RECEIPT_DENIED' USING ERRCODE='42501';END IF;
 SELECT least(stamped+interval '90 seconds',to_timestamp(p_exp),coalesce(s.not_after,stamped+interval '90 seconds')) INTO deadline
 FROM auth.sessions s JOIN auth.users u ON u.id=s.user_id
 WHERE s.id=p_session AND s.user_id=p_actor AND (s.not_after IS NULL OR s.not_after>stamped)
 AND u.deleted_at IS NULL AND (u.banned_until IS NULL OR u.banned_until<stamped);
 IF deadline IS NULL OR deadline<=stamped THEN RAISE EXCEPTION 'S4G6C_RECEIPT_DENIED' USING ERRCODE='42501';END IF;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases x WHERE x.id=p_case AND x.school_id='815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid AND x.school_year_id='9583e1c8-528e-42f8-ac43-197da5a988d0'::uuid AND x.class_id='87c9efab-0a3d-4926-b713-cea0e35c0e32'::uuid AND x.period_id='1908827c-7349-442c-9ff8-8ff33835636e'::uuid AND x.student_id='3610b265-040c-48b8-8a52-15da7d2185be'::uuid
 AND x.approver_id=p_actor AND x.state='approved' AND x.row_version=p_version;
 IF NOT FOUND THEN RAISE EXCEPTION 'S4G6C_RECEIPT_DENIED' USING ERRCODE='42501';END IF;
 SELECT * INTO r FROM schoolnet_private.school_bulletin_v2_publication_requests WHERE id=p_request AND case_id=c.id AND case_version=p_version AND pdf_sha256=p_sha AND expires_at>stamped;
 IF NOT FOUND THEN RAISE EXCEPTION 'S4G6C_RECEIPT_DENIED' USING ERRCODE='42501';END IF;
 SELECT * INTO e FROM schoolnet_private.school_bulletin_v2_publication_authorization_events WHERE id=r.authorization_event_id AND case_id=c.id AND action='authorized_pending_checks' AND case_version=p_version AND document_revision=c.document_revision AND snapshot_id=c.snapshot_id AND pdf_sha256=p_sha;
 IF NOT FOUND THEN RAISE EXCEPTION 'S4G6C_RECEIPT_DENIED' USING ERRCODE='42501';END IF;
 SELECT * INTO a FROM schoolnet_private.school_bulletin_v2_pdf_artifacts WHERE id=e.artifact_id AND school_id=c.school_id AND case_id=c.id AND snapshot_id=c.snapshot_id AND document_revision=c.document_revision AND prepared_case_version=p_version AND prepared_by=p_actor AND status='prepared' AND pdf_sha256=p_sha AND bytes=e.bytes AND object_fingerprint=e.object_fingerprint AND source_digest=e.source_digest;
 IF NOT FOUND OR NOT schoolnet_private.s4g6c_verify_pdf_bytes(p_content,a.bytes,a.pdf_sha256)
 OR schoolnet_private.s4g6b_object_fingerprint(a.object_path,a.bytes) IS DISTINCT FROM a.object_fingerprint
 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_pilot_visas v WHERE v.id=e.visa_id AND v.artifact_id=a.id AND v.actor_id=p_actor AND v.case_version=p_version AND v.pdf_sha256=p_sha)
 THEN RAISE EXCEPTION 'S4G6C_RECEIPT_DENIED' USING ERRCODE='42501';END IF;
 -- No raw PDF stored. Final check must repeat authorization and source checks.
 deadline:=least(deadline,r.expires_at);
 IF deadline<=clock_timestamp() THEN RAISE EXCEPTION 'S4G6C_RECEIPT_DENIED' USING ERRCODE='42501';END IF;
 INSERT INTO schoolnet_private.school_bulletin_v2_publication_file_receipts(school_id,case_id,authorization_event_id,request_id,actor_id,session_id,case_version,artifact_id,pdf_sha256,bytes,object_fingerprint,expected_publication_id,operation_key,created_at,expires_at)
 VALUES(c.school_id,c.id,e.id,r.id,p_actor,p_session,p_version,a.id,a.pdf_sha256,a.bytes,a.object_fingerprint,p_expected,p_key,stamped,deadline) RETURNING id INTO receipt;
 RETURN jsonb_build_object('receiptId',receipt,'expiresAt',deadline);
END $f$;

REVOKE ALL ON FUNCTION schoolnet_pdf_worker_private.s4g6c_issue_file_receipt(uuid,uuid,bigint,uuid,integer,uuid,text,uuid,uuid,bytea) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION schoolnet_pdf_worker_private.s4g6c_issue_file_receipt(uuid,uuid,bigint,uuid,integer,uuid,text,uuid,uuid,bytea) TO service_role;
CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_publication_file_receipt(p_actor uuid,p_session uuid,p_exp bigint,p_case uuid,p_version integer,p_request uuid,p_sha text,p_expected uuid,p_key uuid,p_content bytea)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_pdf_worker_private.s4g6c_issue_file_receipt(p_actor,p_session,p_exp,p_case,p_version,p_request,p_sha,p_expected,p_key,p_content);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_v2_pilot_publication_file_receipt(uuid,uuid,bigint,uuid,integer,uuid,text,uuid,uuid,bytea) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.schoolnet_bulletin_v2_pilot_publication_file_receipt(uuid,uuid,bigint,uuid,integer,uuid,text,uuid,uuid,bytea) TO service_role;


CREATE FUNCTION schoolnet_private.s4g6c_api_consume_receipt(p_receipt uuid,p_content bytea)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE r schoolnet_private.school_bulletin_v2_publication_file_receipts%ROWTYPE; result jsonb; actor uuid:=auth.uid();
BEGIN
 IF actor IS DISTINCT FROM '616cd60a-5d06-4451-8e85-9fcc583f2774'::uuid OR p_receipt IS NULL OR p_content IS NULL OR octet_length(p_content) NOT BETWEEN 500 AND 1048576 THEN RAISE EXCEPTION 'S4G6C_RECEIPT_DENIED' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 SELECT * INTO r FROM schoolnet_private.school_bulletin_v2_publication_file_receipts WHERE id=p_receipt AND actor_id=actor
 AND session_id::text=auth.jwt()->>'session_id' AND expires_at>clock_timestamp() FOR UPDATE;
 IF NOT FOUND OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_publication_receipt_uses WHERE receipt_id=p_receipt)
 OR NOT schoolnet_private.s4g6c_verify_pdf_bytes(p_content,r.bytes,r.pdf_sha256)
 THEN RAISE EXCEPTION 'S4G6C_RECEIPT_DENIED' USING ERRCODE='42501';END IF;
 -- Original C3A atomically reruns C2B and all exact evidence checks.
 result:=schoolnet_private.s4g6c_publish_specimen(r.case_id,r.case_version,r.request_id,r.pdf_sha256,r.expected_publication_id,r.operation_key,p_content);
 IF r.expires_at<=clock_timestamp() OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_publication_events e WHERE e.id=(result->>'eventId')::uuid AND e.case_id=r.case_id AND e.authorization_event_id=r.authorization_event_id AND e.request_id=r.request_id AND e.artifact_id=r.artifact_id AND e.pdf_sha256=r.pdf_sha256 AND e.bytes=r.bytes AND e.object_fingerprint=r.object_fingerprint)
 THEN RAISE EXCEPTION 'S4G6C_RECEIPT_DENIED' USING ERRCODE='42501';END IF;
 INSERT INTO schoolnet_private.school_bulletin_v2_publication_receipt_uses(receipt_id,case_id,publication_event_id) VALUES(r.id,r.case_id,(result->>'eventId')::uuid);
 RETURN (result-'familyAccessEnabled')||jsonb_build_object('recipientAccessRequiresVerification',true);
END $f$;

REVOKE ALL ON FUNCTION schoolnet_private.s4g6c_api_consume_receipt(uuid,bytea) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4g6c_api_consume_receipt(uuid,bytea) TO authenticated;
CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_publication_finalize(p_receipt uuid,p_content bytea)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g6c_api_consume_receipt(p_receipt,p_content);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_v2_pilot_publication_finalize(uuid,bytea) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.schoolnet_bulletin_v2_pilot_publication_finalize(uuid,bytea) TO authenticated;

COMMIT;
