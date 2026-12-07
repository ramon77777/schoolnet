  -- Exercise the real public API wrappers inside a synthetic QA transaction.
  DECLARE
   api_content bytea:=convert_to('%PDF-1.4'||repeat('X',987)||'%%EOF','UTF8');
   bad_content bytea:=convert_to('%PDF-1.4'||repeat('Y',987)||'%%EOF','UTF8');
   op_key uuid:=gen_random_uuid(); receipt1 uuid; receipt2 uuid; expired_receipt uuid:=gen_random_uuid(); api_event uuid;
   other_session uuid:=gen_random_uuid(); proof jsonb; reply jsonb; controls jsonb;
   request_row schoolnet_private.school_bulletin_v2_publication_requests%ROWTYPE; issue_call text; consume_call text;
  BEGIN
   IF EXISTS(SELECT 1 FROM unnest(array['anon','authenticated','service_role']) r
    CROSS JOIN unnest(array['school_bulletin_v2_publication_file_receipts','school_bulletin_v2_publication_receipt_uses']) t
    CROSS JOIN unnest(array['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER']) a
    WHERE has_table_privilege(r,'schoolnet_private.'||t,a))
   OR (SELECT count(*) FROM pg_class WHERE oid IN ('schoolnet_private.school_bulletin_v2_publication_file_receipts'::regclass,'schoolnet_private.school_bulletin_v2_publication_receipt_uses'::regclass) AND relrowsecurity)<>2
   THEN RAISE EXCEPTION 'C3C_RECEIPT_ACL';END IF;
   IF NOT has_function_privilege('service_role','public.schoolnet_bulletin_v2_pilot_publication_file_receipt(uuid,uuid,bigint,uuid,integer,uuid,text,uuid,uuid,bytea)','EXECUTE')
    OR has_function_privilege('authenticated','public.schoolnet_bulletin_v2_pilot_publication_file_receipt(uuid,uuid,bigint,uuid,integer,uuid,text,uuid,uuid,bytea)','EXECUTE')
    OR has_function_privilege('anon','public.schoolnet_bulletin_v2_pilot_publication_file_receipt(uuid,uuid,bigint,uuid,integer,uuid,text,uuid,uuid,bytea)','EXECUTE')
    OR has_function_privilege('service_role','public.schoolnet_bulletin_v2_pilot_publication_finalize(uuid,bytea)','EXECUTE')
    OR NOT has_function_privilege('authenticated','public.schoolnet_bulletin_v2_pilot_publication_finalize(uuid,bytea)','EXECUTE')
    OR has_function_privilege('anon','public.schoolnet_bulletin_v2_pilot_publication_finalize(uuid,bytea)','EXECUTE')
   THEN RAISE EXCEPTION 'C3C_API_ACL';END IF;
   PERFORM pg_temp.qa_session(stranger,stranger_session,exp);
   IF public.schoolnet_bulletin_v2_pilot_publication_controls() IS DISTINCT FROM '{"available":false}'::jsonb OR public.schoolnet_bulletin_v2_pilot_my_published_bulletins() IS DISTINCT FROM '[]'::jsonb THEN RAISE EXCEPTION 'C3C_STRANGER';END IF;
   PERFORM pg_temp.qa_expect(format('SELECT public.schoolnet_bulletin_v2_pilot_publication_authorize(%L,11,%L,%L,NULL,%L,NULL)',case_id_value,sha,'authorize',key1),'42501');
   PERFORM pg_temp.qa_session(authorizer,au_session,exp);
   controls:=public.schoolnet_bulletin_v2_pilot_publication_controls();
   IF controls->'capabilities'->'authorize' IS DISTINCT FROM 'true'::jsonb OR controls->'capabilities'->'finalize' IS DISTINCT FROM 'false'::jsonb OR controls ? 'path' THEN RAISE EXCEPTION 'C3C_AUTHORIZE_CONTROLS';END IF;
   reply:=public.schoolnet_bulletin_v2_pilot_publication_authorize(case_id_value,11,sha,'authorize',NULL,key1,NULL);
   IF reply->'replayed' IS DISTINCT FROM 'true'::jsonb OR reply->>'eventId' IS DISTINCT FROM event1::text THEN RAISE EXCEPTION 'C3C_AUTHORIZE_REPLAY';END IF;
   PERFORM pg_temp.qa_session(publisher,pu_session,exp);
   controls:=public.schoolnet_bulletin_v2_pilot_publication_controls();
   IF controls->'capabilities'->'request' IS DISTINCT FROM 'true'::jsonb OR controls->'capabilities'->'finalize' IS DISTINCT FROM 'false'::jsonb THEN RAISE EXCEPTION 'C3C_PUBLISHER_CONTROLS';END IF;
   SELECT * INTO STRICT request_row FROM schoolnet_private.school_bulletin_v2_publication_requests WHERE id=request3;
   reply:=public.schoolnet_bulletin_v2_pilot_publication_request(case_id_value,11,event1,sha,request_row.previous_request_id,request_row.idempotency_key);
   IF reply->>'requestId' IS DISTINCT FROM request3::text OR reply->'replayed' IS DISTINCT FROM 'true'::jsonb THEN RAISE EXCEPTION 'C3C_REQUEST_REPLAY';END IF;
   PERFORM pg_temp.qa_expect(format('SELECT public.schoolnet_bulletin_v2_pilot_publication_preflight(%L,11,%L,%L)',case_id_value,request3,sha),'42501');
   PERFORM pg_temp.qa_session(approver,ap_session,exp);
   controls:=public.schoolnet_bulletin_v2_pilot_publication_controls();
   IF controls->'capabilities'->'finalize' IS DISTINCT FROM 'true'::jsonb OR controls->'capabilities'->'authorize' IS DISTINCT FROM 'false'::jsonb OR controls->'document'->>'sha256' IS DISTINCT FROM sha OR controls->'request'->>'requestId' IS DISTINCT FROM request3::text THEN RAISE EXCEPTION 'C3C_APPROVER_CONTROLS';END IF;
   proof:=public.schoolnet_bulletin_v2_pilot_publication_preflight(case_id_value,11,request3,sha);
   IF proof->>'sha256' IS DISTINCT FROM sha OR proof->>'fingerprint' IS DISTINCT FROM fp OR proof->>'requestId' IS DISTINCT FROM request3::text OR proof ? 'objectPath' OR proof ? 'content' THEN RAISE EXCEPTION 'C3C_PREFLIGHT';END IF;
   issue_call:=format('SELECT public.schoolnet_bulletin_v2_pilot_publication_file_receipt(%L,%L,%L, %L,11,%L,%L,NULL,%L,%L::bytea)',approver,ap_session,exp,case_id_value,request3,sha,op_key,api_content);
   -- Authenticated JWT is forbidden to issue a server receipt, even if the bytes match.
   PERFORM pg_temp.qa_expect(issue_call,'42501');
   -- Local test fixture only: emulate the worker's JWT role. The candidate
   -- itself never rewrites any auth claims or impersonates a caller.
   PERFORM set_config('qa.actor','',true);PERFORM set_config('qa.claims','{"role":"service_role"}',true);
   PERFORM pg_temp.qa_expect(format('SELECT public.schoolnet_bulletin_v2_pilot_publication_file_receipt(%L,%L,%L,%L,11,%L,%L,NULL,%L,%L::bytea)',approver,ap_session,exp,case_id_value,request3,sha,op_key,bad_content),'42501');
   PERFORM pg_temp.qa_expect(format('SELECT public.schoolnet_bulletin_v2_pilot_publication_file_receipt(%L,%L,%L,%L,11,%L,%L,NULL,%L,%L::bytea)',approver,pu_session,exp,case_id_value,request3,sha,op_key,api_content),'42501');
   reply:=public.schoolnet_bulletin_v2_pilot_publication_file_receipt(approver,ap_session,exp,case_id_value,11,request3,sha,NULL,op_key,api_content);
   receipt1:=(reply->>'receiptId')::uuid;
   IF receipt1 IS NULL OR (reply->>'expiresAt')::timestamptz>clock_timestamp()+interval '90 seconds' THEN RAISE EXCEPTION 'C3C_RECEIPT';END IF;
   consume_call:=format('SELECT public.schoolnet_bulletin_v2_pilot_publication_finalize(%L,%L::bytea)',receipt1,api_content);
   PERFORM pg_temp.qa_expect(consume_call,'42501');
   INSERT INTO auth.sessions VALUES(other_session,approver,stamp+interval '2 hours');
   PERFORM pg_temp.qa_session(approver,other_session,exp);PERFORM pg_temp.qa_expect(consume_call,'42501');
   PERFORM pg_temp.qa_session(publisher,pu_session,exp);PERFORM pg_temp.qa_expect(consume_call,'42501');
   PERFORM pg_temp.qa_session(approver,ap_session,exp);
   PERFORM pg_temp.qa_expect(format('SELECT public.schoolnet_bulletin_v2_pilot_publication_finalize(%L,%L::bytea)',receipt1,bad_content),'42501');
   PERFORM pg_temp.qa_expect(format('SELECT public.schoolnet_bulletin_v2_pilot_publication_finalize(%L,%L::bytea)',gen_random_uuid(),api_content),'42501');
   INSERT INTO schoolnet_private.school_bulletin_v2_publication_file_receipts(id,school_id,case_id,authorization_event_id,request_id,actor_id,session_id,case_version,artifact_id,pdf_sha256,bytes,object_fingerprint,expected_publication_id,operation_key,created_at,expires_at)
   SELECT expired_receipt,school_id,case_id,authorization_event_id,request_id,actor_id,session_id,case_version,artifact_id,pdf_sha256,bytes,object_fingerprint,expected_publication_id,operation_key,clock_timestamp()-interval '2 minutes',clock_timestamp()-interval '1 minute' FROM schoolnet_private.school_bulletin_v2_publication_file_receipts WHERE id=receipt1;
   PERFORM pg_temp.qa_expect(format('SELECT public.schoolnet_bulletin_v2_pilot_publication_finalize(%L,%L::bytea)',expired_receipt,api_content),'42501');
   UPDATE schoolnet_private.qa_live_projection SET source=projection||'{"marker":"changed after receipt"}'::jsonb;
   PERFORM pg_temp.qa_expect(consume_call,'42501');
   UPDATE schoolnet_private.qa_live_projection SET source=projection;
   UPDATE storage.objects SET version='changed after receipt' WHERE name=path;PERFORM pg_temp.qa_expect(consume_call,'42501');UPDATE storage.objects SET version='R3' WHERE name=path;
   IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_publication_receipt_uses) OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_publication_events) THEN RAISE EXCEPTION 'C3C_PREMATURE_PUBLICATION';END IF;
   -- Publish and retry in a disposable subtransaction; the original C3A
   -- contract then independently exercises its own first publication.
   BEGIN
    reply:=public.schoolnet_bulletin_v2_pilot_publication_finalize(receipt1,api_content);
    api_event:=(reply->>'eventId')::uuid;
    IF api_event IS NULL OR reply->>'status' IS DISTINCT FROM 'published_specimen' OR reply->'recipientAccessRequiresVerification' IS DISTINCT FROM 'true'::jsonb OR reply ? 'receiptId' OR reply ? 'familyAccessEnabled' THEN RAISE EXCEPTION 'C3C_FINAL_RESULT';END IF;
    PERFORM pg_temp.qa_expect(consume_call,'42501');
    PERFORM set_config('qa.actor','',true);PERFORM set_config('qa.claims','{"role":"service_role"}',true);
    reply:=public.schoolnet_bulletin_v2_pilot_publication_file_receipt(approver,ap_session,exp,case_id_value,11,request3,sha,NULL,op_key,api_content);receipt2:=(reply->>'receiptId')::uuid;
    PERFORM pg_temp.qa_session(approver,ap_session,exp);
    reply:=public.schoolnet_bulletin_v2_pilot_publication_finalize(receipt2,api_content);
    IF reply->>'eventId' IS DISTINCT FROM api_event::text OR reply->'replayed' IS DISTINCT FROM 'true'::jsonb
    OR (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_publication_events)<>1
    OR (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_publication_receipt_uses)<>2
    THEN RAISE EXCEPTION 'C3C_FINAL_RETRY';END IF;
    RAISE EXCEPTION 'QA deliberate rollback' USING ERRCODE='Q0001';
   EXCEPTION WHEN SQLSTATE 'Q0001' THEN NULL;
   END;
   IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_publication_receipt_uses) OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_publication_events) THEN RAISE EXCEPTION 'C3C_ROLLBACK';END IF;
   PERFORM pg_temp.qa_expect(format('DELETE FROM schoolnet_private.school_bulletin_v2_publication_file_receipts WHERE id=%L',receipt1),'42501');
   PERFORM pg_temp.qa_session(approver,ap_session,exp);
  END;
