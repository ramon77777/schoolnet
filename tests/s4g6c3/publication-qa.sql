  -- C3A: publication after the last valid C2B request, with the exact bytes.
  DECLARE
   content bytea:=convert_to('%PDF-1.4'||repeat('X',987)||'%%EOF','UTF8');
   wrong_content bytea:=convert_to('%PDF-1.4'||repeat('Y',987)||'%%EOF','UTF8');
   publish_key uuid:=gen_random_uuid();withdraw_id uuid:=gen_random_uuid();
   p_event uuid;release_result jsonb;release_call text;
  BEGIN
   IF EXISTS(SELECT 1 FROM unnest(array['anon','authenticated','service_role']) x CROSS JOIN unnest(array['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER']) a WHERE has_table_privilege(x,'schoolnet_private.school_bulletin_v2_publication_events',a))
   OR EXISTS(SELECT 1 FROM unnest(array['anon','authenticated','service_role']) x WHERE
    has_function_privilege(x,'schoolnet_private.s4g6c_publish_specimen(uuid,integer,uuid,text,uuid,uuid,bytea)','EXECUTE')
    OR has_function_privilege(x,'schoolnet_private.s4g6c_withdraw_specimen(uuid,uuid,uuid,text)','EXECUTE')
    OR has_function_privilege(x,'schoolnet_private.s4g6c_verify_pdf_bytes(bytea,integer,text)','EXECUTE'))
   OR NOT (SELECT relrowsecurity FROM pg_class WHERE oid='schoolnet_private.school_bulletin_v2_publication_events'::regclass)
   THEN RAISE EXCEPTION 'C3A_ACL';END IF;
   IF octet_length(content)<>1000 OR NOT schoolnet_private.s4g6c_verify_pdf_bytes(content,1000,sha)
   OR schoolnet_private.s4g6c_verify_pdf_bytes(wrong_content,1000,sha)
   OR schoolnet_private.s4g6c_verify_pdf_bytes(content,999,sha)
   OR schoolnet_private.s4g6c_verify_pdf_bytes(NULL,1000,sha)
   OR schoolnet_private.s4g6c_verify_pdf_bytes(content,1000,NULL)
   OR schoolnet_private.s4g6c_verify_pdf_bytes(content,1048577,sha)
   OR schoolnet_private.s4g6c_verify_pdf_bytes(wrong_content,1000,old_sha)
   THEN RAISE EXCEPTION 'C3A_BYTES';END IF;
   release_call:=format('SELECT schoolnet_private.s4g6c_publish_specimen(%L,11,%L,%L,NULL,%L,%L::bytea)',case_id_value,request3,sha,publish_key,content);
   PERFORM pg_temp.qa_session(publisher,pu_session,exp);PERFORM pg_temp.qa_expect(release_call,'42501');
   PERFORM pg_temp.qa_session(authorizer,au_session,exp);PERFORM pg_temp.qa_expect(release_call,'42501');
   PERFORM pg_temp.qa_session(stranger,stranger_session,exp);PERFORM pg_temp.qa_expect(release_call,'42501');
   PERFORM pg_temp.qa_session(approver,ap_session,exp);
   PERFORM pg_temp.qa_expect(format('SELECT schoolnet_private.s4g6c_publish_specimen(%L,11,%L,%L,NULL,%L,%L::bytea)',case_id_value,request3,sha,publish_key,wrong_content),'PT409');
   PERFORM pg_temp.qa_expect(format('SELECT schoolnet_private.s4g6c_publish_specimen(%L,11,%L,%L,NULL,%L,NULL)',case_id_value,request3,sha,publish_key),'22023');
   PERFORM pg_temp.qa_expect(format('SELECT schoolnet_private.s4g6c_publish_specimen(%L,11,%L,%L,NULL,%L,%L::bytea)',case_id_value,request2,sha,publish_key,content),'PT409');
   UPDATE schoolnet_private.qa_live_projection SET source=projection||'{"marker":"changed before publish"}'::jsonb;
   PERFORM pg_temp.qa_expect(release_call,'42501');
   UPDATE schoolnet_private.qa_live_projection SET source=projection;
   UPDATE storage.objects SET version='new-object' WHERE name=path;PERFORM pg_temp.qa_expect(release_call,'42501');UPDATE storage.objects SET version='R3' WHERE name=path;
   IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_publication_events) THEN RAISE EXCEPTION 'C3A_UNAUTHORIZED_INSERT';END IF;
   release_result:=schoolnet_private.s4g6c_publish_specimen(case_id_value,11,request3,sha,NULL,publish_key,content);
   p_event:=(release_result->>'eventId')::uuid;
   IF p_event IS NULL OR release_result->>'status' IS DISTINCT FROM 'published_specimen'
   OR release_result->'familyAccessEnabled' IS DISTINCT FROM 'false'::jsonb OR release_result->'replayed' IS DISTINCT FROM 'false'::jsonb
   OR release_result ? 'objectPath' OR release_result ? 'content'
   THEN RAISE EXCEPTION 'C3A_RESULT';END IF;
   release_result:=schoolnet_private.s4g6c_publish_specimen(case_id_value,11,request3,sha,NULL,publish_key,content);
   IF release_result->>'eventId' IS DISTINCT FROM p_event::text OR release_result->'replayed' IS DISTINCT FROM 'true'::jsonb THEN RAISE EXCEPTION 'C3A_REPLAY';END IF;
   PERFORM pg_temp.qa_expect(format('SELECT schoolnet_private.s4g6c_publish_specimen(%L,11,%L,%L,%L,%L,%L::bytea)',case_id_value,request3,sha,p_event,gen_random_uuid(),content),'PT409');
   PERFORM pg_temp.qa_expect(format('UPDATE schoolnet_private.school_bulletin_v2_publication_events SET bytes=999 WHERE id=%L',p_event),'42501');
   PERFORM pg_temp.qa_expect(format('DELETE FROM schoolnet_private.school_bulletin_v2_publication_events WHERE id=%L',p_event),'42501');
   IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_publication_events WHERE id=p_event AND artifact_id=art AND visa_id=visa AND snapshot_id=snapshot_id_value AND pdf_sha256=sha AND bytes=1000)
   OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_cases WHERE id=case_id_value AND state='approved' AND row_version=11)
   THEN RAISE EXCEPTION 'C3A_EXACT_HISTORY';END IF;
   PERFORM pg_temp.qa_expect(format('SELECT schoolnet_private.s4g6c_withdraw_specimen(%L,%L,%L,%L)',case_id_value,p_event,gen_random_uuid(),'QA retrait sans mandat'),'42501');
   INSERT INTO schoolnet_private.school_bulletin_v2_publication_mandates(id,school_id,case_id,user_id,membership_id,membership_assigned_at,capability,decision_reference,valid_from,valid_until)
   VALUES(withdraw_id,sc,case_id_value,publisher,publisher_mem,stamp,'withdraw','QA withdraw decision',stamp-interval '1 day',stamp+interval '1 day');
  END;
