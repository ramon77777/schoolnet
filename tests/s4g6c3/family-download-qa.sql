  -- C3B exercises current family eligibility without opening the bucket.
  DECLARE
   publication uuid;parent uuid:=gen_random_uuid();parent_session uuid:=gen_random_uuid();student_session uuid:=gen_random_uuid();
   link uuid:=gen_random_uuid();new_link uuid:=gen_random_uuid();parent_access uuid:=gen_random_uuid();student_access uuid:=gen_random_uuid();
   parent2 uuid:=gen_random_uuid();parent2_session uuid:=gen_random_uuid();parent2_link uuid:=gen_random_uuid();
   manifest jsonb;cmd text;withdraw_cmd text;
  BEGIN
   IF NOT has_function_privilege('authenticated','public.schoolnet_bulletin_v2_pilot_family_download_proof(uuid,uuid)','EXECUTE')
   OR has_function_privilege('anon','public.schoolnet_bulletin_v2_pilot_family_download_proof(uuid,uuid)','EXECUTE')
   OR has_function_privilege('service_role','public.schoolnet_bulletin_v2_pilot_family_download_proof(uuid,uuid)','EXECUTE')
   OR EXISTS(SELECT 1 FROM unnest(array['anon','authenticated','service_role']) r CROSS JOIN unnest(array['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER']) a WHERE has_table_privilege(r,'schoolnet_private.school_bulletin_v2_family_test_access',a))
   OR NOT (SELECT relrowsecurity FROM pg_class WHERE oid='schoolnet_private.school_bulletin_v2_family_test_access'::regclass)
   THEN RAISE EXCEPTION 'C3B_ACL';END IF;
   SELECT id INTO STRICT publication FROM schoolnet_private.school_bulletin_v2_publication_events WHERE case_id=case_id_value AND action='published_specimen';
   cmd:=format('SELECT public.schoolnet_bulletin_v2_pilot_family_download_proof(%L,%L)',case_id_value,publication);
   INSERT INTO public.profiles VALUES(parent,'parent'),(parent2,'parent');
   INSERT INTO auth.users(id) VALUES(parent),(parent2),(stu);
   INSERT INTO auth.sessions VALUES(parent_session,parent,stamp+interval '2 hours'),(parent2_session,parent2,stamp+interval '2 hours'),(student_session,stu,stamp+interval '2 hours');
   INSERT INTO public.parent_links VALUES(link,parent,stu),(parent2_link,parent2,stu);
   -- A real relationship or student identity alone never enables this specimen.
   PERFORM pg_temp.qa_session(parent,parent_session,exp);PERFORM pg_temp.qa_expect(cmd,'42501');
   PERFORM pg_temp.qa_session(stu,student_session,exp);PERFORM pg_temp.qa_expect(cmd,'42501');
   INSERT INTO schoolnet_private.school_bulletin_v2_family_test_access(id,school_id,case_id,recipient_id,recipient_role,parent_link_id,decision_reference,valid_from,valid_until)
   VALUES(parent_access,sc,case_id_value,parent,'parent',link,'QA authorized parent',stamp-interval '1 day',stamp+interval '1 day'),
   (student_access,sc,case_id_value,stu,'student',NULL,'QA authorized student',stamp-interval '1 day',stamp+interval '1 day');
   PERFORM pg_temp.qa_session(parent,parent_session,exp);
   manifest:=public.schoolnet_bulletin_v2_pilot_family_download_proof(case_id_value,publication);
   IF manifest->>'publicationId' IS DISTINCT FROM publication::text OR manifest->>'sha256' IS DISTINCT FROM sha
   OR manifest->>'fingerprint' IS DISTINCT FROM fp OR manifest->>'bytes' IS DISTINCT FROM '1000'
   OR manifest->>'revision' IS DISTINCT FROM '3' OR manifest ? 'path' OR manifest ? 'objectPath' OR manifest ? 'studentId'
   THEN RAISE EXCEPTION 'C3B_MANIFEST';END IF;
   PERFORM pg_temp.qa_expect(format('SELECT public.schoolnet_bulletin_v2_pilot_family_download_proof(%L,%L)',gen_random_uuid(),publication),'42501');
   PERFORM pg_temp.qa_expect(format('SELECT public.schoolnet_bulletin_v2_pilot_family_download_proof(%L,%L)',case_id_value,gen_random_uuid()),'42501');
   PERFORM pg_temp.qa_session(parent2,parent2_session,exp);PERFORM pg_temp.qa_expect(cmd,'42501');
   PERFORM pg_temp.qa_session(stranger,stranger_session,exp);PERFORM pg_temp.qa_expect(cmd,'42501');
   PERFORM pg_temp.qa_session(approver,ap_session,exp);PERFORM pg_temp.qa_expect(cmd,'42501');
   PERFORM pg_temp.qa_session(stu,student_session,exp);
   IF public.schoolnet_bulletin_v2_pilot_family_download_proof(case_id_value,publication) IS DISTINCT FROM manifest THEN RAISE EXCEPTION 'C3B_STUDENT';END IF;
   UPDATE auth.users SET raw_app_meta_data='{"schoolnet_no_email_student":true}' WHERE id=stu;
   PERFORM pg_temp.qa_expect(cmd,'42501');
   INSERT INTO public.schoolnet_student_no_email_requests VALUES(stu,'enabled',stamp);
   IF public.schoolnet_bulletin_v2_pilot_family_download_proof(case_id_value,publication) IS DISTINCT FROM manifest THEN RAISE EXCEPTION 'C3B_ACTIVATED_STUDENT';END IF;
   UPDATE public.schoolnet_student_no_email_requests SET status='disabled' WHERE student_auth_user_id=stu;
   PERFORM pg_temp.qa_expect(cmd,'42501');
   UPDATE public.schoolnet_student_no_email_requests SET status='enabled' WHERE student_auth_user_id=stu;
   PERFORM pg_temp.qa_session(parent,parent_session,exp-7200);PERFORM pg_temp.qa_expect(cmd,'42501');
   PERFORM pg_temp.qa_session(parent,parent_session,exp);
   UPDATE auth.sessions SET not_after=clock_timestamp()-interval '1 second' WHERE id=parent_session;PERFORM pg_temp.qa_expect(cmd,'42501');UPDATE auth.sessions SET not_after=stamp+interval '2 hours' WHERE id=parent_session;
   UPDATE storage.objects SET version='changed' WHERE name=path;PERFORM pg_temp.qa_expect(cmd,'42501');UPDATE storage.objects SET version='R3' WHERE name=path;
   UPDATE storage.buckets SET public=true;PERFORM pg_temp.qa_expect(cmd,'42501');UPDATE storage.buckets SET public=false;
   -- Link deletion and re-creation are not blocked by the historical grant.
   DELETE FROM public.parent_links WHERE id=link;PERFORM pg_temp.qa_expect(cmd,'42501');
   INSERT INTO public.parent_links VALUES(new_link,parent,stu);PERFORM pg_temp.qa_expect(cmd,'42501');
   UPDATE schoolnet_private.school_bulletin_v2_family_test_access SET revoked_at=clock_timestamp(),revoke_reason='QA changed link' WHERE id=parent_access;
   PERFORM pg_temp.qa_expect(format('UPDATE schoolnet_private.school_bulletin_v2_family_test_access SET revoked_at=NULL,revoke_reason=NULL WHERE id=%L',parent_access),'42501');
   INSERT INTO schoolnet_private.school_bulletin_v2_family_test_access(school_id,case_id,recipient_id,recipient_role,parent_link_id,decision_reference,valid_from,valid_until)
   VALUES(sc,case_id_value,parent,'parent',new_link,'QA newly authorized parent',stamp-interval '1 day',stamp+interval '1 day');
   IF public.schoolnet_bulletin_v2_pilot_family_download_proof(case_id_value,publication) IS DISTINCT FROM manifest THEN RAISE EXCEPTION 'C3B_RELINK';END IF;
   -- Explicit revocation of the historical publication mandate freezes access.
   BEGIN
    UPDATE schoolnet_private.school_bulletin_v2_publication_mandates SET revoked_at=clock_timestamp(),revoke_reason='QA freeze publication' WHERE id=renewed_mandate;
    PERFORM pg_temp.qa_expect(cmd,'42501');
    RAISE EXCEPTION 'QA deliberate rollback' USING ERRCODE='Q0001';
   EXCEPTION WHEN SQLSTATE 'Q0001' THEN NULL;
   END;
   IF public.schoolnet_bulletin_v2_pilot_family_download_proof(case_id_value,publication) IS DISTINCT FROM manifest THEN RAISE EXCEPTION 'C3B_REVOKE_ROLLBACK';END IF;
   -- Independently exercise withdrawal while case/authorization/file are still
   -- valid, then roll back ONLY this synthetic scenario for C3A's later test.
   BEGIN
    PERFORM pg_temp.qa_session(publisher,pu_session,exp);
    withdraw_cmd:=format('SELECT schoolnet_private.s4g6c_withdraw_specimen(%L,%L,%L,%L)',case_id_value,publication,gen_random_uuid(),'QA immediate withdrawal');
    EXECUTE withdraw_cmd;
    PERFORM pg_temp.qa_session(parent,parent_session,exp);PERFORM pg_temp.qa_expect(cmd,'42501');
    PERFORM pg_temp.qa_session(stu,student_session,exp);PERFORM pg_temp.qa_expect(cmd,'42501');
    RAISE EXCEPTION 'QA deliberate rollback' USING ERRCODE='Q0001';
   EXCEPTION WHEN SQLSTATE 'Q0001' THEN NULL;
   END;
   PERFORM pg_temp.qa_session(parent,parent_session,exp);
   IF public.schoolnet_bulletin_v2_pilot_family_download_proof(case_id_value,publication) IS DISTINCT FROM manifest THEN RAISE EXCEPTION 'C3B_ROLLBACK';END IF;
   -- The original C3A block will now correct the case and cancel the
   -- authorization. Access must remain denied after the full scenario.
   PERFORM pg_temp.qa_session(authorizer,au_session,exp);
  END;
