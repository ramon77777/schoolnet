 -- The independent C3A withdrawal and case correction are complete.
 DECLARE pub uuid;who uuid;sid uuid;cmd text;
 BEGIN
  SELECT id INTO STRICT pub FROM schoolnet_private.school_bulletin_v2_publication_events WHERE case_id=case_id_value AND action='published_specimen';
  cmd:=format('SELECT public.schoolnet_bulletin_v2_pilot_family_download_proof(%L,%L)',case_id_value,pub);
  SELECT recipient_id INTO STRICT who FROM schoolnet_private.school_bulletin_v2_family_test_access WHERE case_id=case_id_value AND recipient_role='parent' AND revoked_at IS NULL;
  SELECT id INTO STRICT sid FROM auth.sessions WHERE user_id=who;
  PERFORM pg_temp.qa_session(who,sid,exp);PERFORM pg_temp.qa_expect(cmd,'42501');
  SELECT id INTO STRICT sid FROM auth.sessions WHERE user_id=stu;
  PERFORM pg_temp.qa_session(stu,sid,exp);PERFORM pg_temp.qa_expect(cmd,'42501');
  PERFORM pg_temp.qa_session(authorizer,au_session,exp);
 END;
