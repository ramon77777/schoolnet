 -- Additional C2B cases run inside the original C2A disposable QA block.
 DECLARE
  request1 uuid;request2 uuid;request3 uuid;request_key uuid:=gen_random_uuid();next_key uuid:=gen_random_uuid();
  other_mandate uuid:=gen_random_uuid();renewed_mandate uuid:=gen_random_uuid();expired_req uuid:=gen_random_uuid();
  result jsonb;request_call text;final_call text;check_count integer;
 BEGIN
  IF EXISTS(SELECT 1 FROM unnest(array['anon','authenticated','service_role']) r CROSS JOIN unnest(array['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER']) a WHERE has_table_privilege(r,'schoolnet_private.school_bulletin_v2_publication_requests',a))
  OR EXISTS(SELECT 1 FROM unnest(array['anon','authenticated','service_role']) r WHERE
    has_function_privilege(r,'schoolnet_private.s4g6c_request_publication(uuid,integer,uuid,text,uuid,uuid)','EXECUTE')
    OR has_function_privilege(r,'schoolnet_private.s4g6c_final_publication_check(uuid,integer,uuid,text)','EXECUTE')
    OR has_function_privilege(r,'schoolnet_private.s4g6c_mandate_effective(uuid,uuid,uuid,text)','EXECUTE')
    OR has_function_privilege(r,'schoolnet_private.s4g6c_current_authorization(uuid,integer,uuid,text)','EXECUTE'))
  OR NOT (SELECT relrowsecurity FROM pg_class WHERE oid='schoolnet_private.school_bulletin_v2_publication_requests'::regclass)
  THEN RAISE EXCEPTION 'C2B_ACL';END IF;
  INSERT INTO schoolnet_private.qa_live_projection VALUES(sc,pe,cl,stu,projection);
  request_call:=format('SELECT schoolnet_private.s4g6c_request_publication(%L,11,%L,%L,NULL,%L)',case_id_value,event1,sha,request_key);
  PERFORM pg_temp.qa_session(approver,ap_session,exp);PERFORM pg_temp.qa_expect(request_call,'42501');
  PERFORM pg_temp.qa_session(stranger,stranger_session,exp);PERFORM pg_temp.qa_expect(request_call,'42501');
  -- Even if an authorizer also has a publisher mandate, same-actor publication is refused.
  INSERT INTO schoolnet_private.school_bulletin_v2_publication_mandates(id,school_id,case_id,user_id,membership_id,membership_assigned_at,capability,decision_reference,valid_from,valid_until)
  VALUES(other_mandate,sc,case_id_value,authorizer,authorizer_mem,stamp,'execute_publication','QA conflicting mandate',stamp-interval '1 day',stamp+interval '1 day');
  PERFORM pg_temp.qa_session(authorizer,au_session,exp);PERFORM pg_temp.qa_expect(request_call,'42501');
  PERFORM pg_temp.qa_session(publisher,pu_session,exp-7200);PERFORM pg_temp.qa_expect(request_call,'42501');
  PERFORM pg_temp.qa_session(publisher,pu_session,exp);
  PERFORM pg_temp.qa_expect(format('SELECT schoolnet_private.s4g6c_request_publication(%L,7,%L,%L,NULL,%L)',case_id_value,event1,sha,request_key),'PT409');
  PERFORM pg_temp.qa_expect(format('SELECT schoolnet_private.s4g6c_request_publication(%L,11,%L,%L,NULL,%L)',case_id_value,event1,old_sha,request_key),'PT409');
  PERFORM pg_temp.qa_expect(format('SELECT schoolnet_private.s4g6c_request_publication(%L,11,%L,%L,NULL,%L)',case_id_value,gen_random_uuid(),sha,request_key),'PT409');
  result:=schoolnet_private.s4g6c_request_publication(case_id_value,11,event1,sha,NULL,request_key);
  request1:=(result->>'requestId')::uuid;
  IF request1 IS NULL OR result->>'status' IS DISTINCT FROM 'requested_pending_final_check'
  OR result->'publicationEnabled' IS DISTINCT FROM 'false'::jsonb OR result->'replayed' IS DISTINCT FROM 'false'::jsonb
  OR (result->>'expiresAt')::timestamptz>clock_timestamp()+interval '24 hours'
  OR result ? 'objectPath' THEN RAISE EXCEPTION 'C2B_REQUEST';END IF;
  result:=schoolnet_private.s4g6c_request_publication(case_id_value,11,event1,sha,NULL,request_key);
  IF result->>'requestId' IS DISTINCT FROM request1::text OR result->'replayed' IS DISTINCT FROM 'true'::jsonb THEN RAISE EXCEPTION 'C2B_REPLAY';END IF;
  PERFORM pg_temp.qa_expect(format('SELECT schoolnet_private.s4g6c_request_publication(%L,11,%L,%L,%L,%L)',case_id_value,event1,sha,request1,next_key),'PT409');
  final_call:=format('SELECT schoolnet_private.s4g6c_final_publication_check(%L,11,%L,%L)',case_id_value,request1,sha);
  PERFORM pg_temp.qa_expect(final_call,'42501');
  PERFORM pg_temp.qa_session(authorizer,au_session,exp);PERFORM pg_temp.qa_expect(final_call,'42501');
  PERFORM pg_temp.qa_session(approver,ap_session,exp);
  result:=schoolnet_private.s4g6c_final_publication_check(case_id_value,11,request1,sha);
  IF result->'liveInformationMatches' IS DISTINCT FROM 'true'::jsonb OR result->'byteVerificationRequired' IS DISTINCT FROM 'true'::jsonb
  OR result->'publicationEnabled' IS DISTINCT FROM 'false'::jsonb OR result->>'artifactId' IS DISTINCT FROM art::text
  OR result->>'visaId' IS DISTINCT FROM visa::text OR result ? 'objectPath' OR result ? 'projection'
  THEN RAISE EXCEPTION 'C2B_FINAL';END IF;
  -- The exact original approved_source recomputes a digest from the supplied live projection.
  UPDATE schoolnet_private.qa_live_projection SET source=projection||'{"marker":"notes changed"}'::jsonb;
  PERFORM pg_temp.qa_expect(final_call,'42501');
  UPDATE schoolnet_private.qa_live_projection SET source=projection;
  UPDATE storage.objects SET version='modified' WHERE name=path;
  PERFORM pg_temp.qa_expect(final_call,'42501');
  UPDATE storage.objects SET version='R3' WHERE name=path;
  UPDATE storage.buckets SET public=true;PERFORM pg_temp.qa_expect(final_call,'42501');UPDATE storage.buckets SET public=false;
  UPDATE auth.users SET banned_until=clock_timestamp()+interval '1 day' WHERE id=authorizer;PERFORM pg_temp.qa_expect(final_call,'42501');UPDATE auth.users SET banned_until=NULL WHERE id=authorizer;
  UPDATE public.schoolnet_school_memberships SET assigned_at=stamp+interval '1 second' WHERE id=publisher_mem;PERFORM pg_temp.qa_expect(final_call,'42501');UPDATE public.schoolnet_school_memberships SET assigned_at=stamp WHERE id=publisher_mem;
  PERFORM pg_temp.qa_expect(format('UPDATE schoolnet_private.school_bulletin_v2_publication_requests SET expires_at=clock_timestamp() WHERE id=%L',request1),'42501');
  PERFORM pg_temp.qa_expect(format('DELETE FROM schoolnet_private.school_bulletin_v2_publication_requests WHERE id=%L',request1),'42501');
  -- Replacing a revoked mandate is explicit; old request never becomes valid again.
  UPDATE schoolnet_private.school_bulletin_v2_publication_mandates SET revoked_at=clock_timestamp(),revoke_reason='QA publisher revoked' WHERE id=publisher_mandate;
  PERFORM pg_temp.qa_expect(final_call,'42501');
  INSERT INTO schoolnet_private.school_bulletin_v2_publication_mandates(id,school_id,case_id,user_id,membership_id,membership_assigned_at,capability,decision_reference,valid_from,valid_until)
  VALUES(renewed_mandate,sc,case_id_value,publisher,publisher_mem,stamp,'execute_publication','QA renewed publisher',stamp-interval '1 day',stamp+interval '1 day');
  PERFORM pg_temp.qa_session(publisher,pu_session,exp);
  result:=schoolnet_private.s4g6c_request_publication(case_id_value,11,event1,sha,request1,next_key);
  request2:=(result->>'requestId')::uuid;
  IF request2 IS NULL OR request2=request1 THEN RAISE EXCEPTION 'C2B_RENEW';END IF;
  PERFORM pg_temp.qa_expect(request_call,'PT409');
  PERFORM pg_temp.qa_session(approver,ap_session,exp);
  PERFORM pg_temp.qa_expect(final_call,'PT409');
  result:=schoolnet_private.s4g6c_final_publication_check(case_id_value,11,request2,sha);
  IF result->'liveInformationMatches' IS DISTINCT FROM 'true'::jsonb THEN RAISE EXCEPTION 'C2B_RENEW_CHECK';END IF;
  -- Synthetic expired row inserted by the fixture owner solely to exercise the expiry branch.
  INSERT INTO schoolnet_private.school_bulletin_v2_publication_requests(id,school_id,case_id,authorization_event_id,publisher_id,publisher_mandate_id,case_version,pdf_sha256,sequence_no,previous_request_id,idempotency_key,created_at,expires_at)
  VALUES(expired_req,sc,case_id_value,event1,publisher,renewed_mandate,11,sha,3,request2,gen_random_uuid(),clock_timestamp()-interval '2 hours',clock_timestamp()-interval '1 hour');
  PERFORM pg_temp.qa_expect(format('SELECT schoolnet_private.s4g6c_final_publication_check(%L,11,%L,%L)',case_id_value,expired_req,sha),'PT409');
  PERFORM pg_temp.qa_session(publisher,pu_session,exp);
  result:=schoolnet_private.s4g6c_request_publication(case_id_value,11,event1,sha,expired_req,gen_random_uuid());request3:=(result->>'requestId')::uuid;
  PERFORM pg_temp.qa_session(approver,ap_session,exp);
  result:=schoolnet_private.s4g6c_final_publication_check(case_id_value,11,request3,sha);
  SELECT count(*) INTO check_count FROM schoolnet_private.school_bulletin_v2_publication_requests;
  IF result->'liveInformationMatches' IS DISTINCT FROM 'true'::jsonb OR check_count<>4
  OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_cases WHERE id=case_id_value AND state='approved' AND row_version=11 AND publication_authorizer_id IS NULL)
  OR to_regclass('schoolnet_private.school_bulletin_v2_publications') IS NOT NULL
  THEN RAISE EXCEPTION 'C2B_HISTORY';END IF;
  -- Restore original C2A actor for its independent cancellation checks.
  PERFORM pg_temp.qa_session(authorizer,au_session,exp);
 END;
