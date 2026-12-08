 -- C2A has cancelled the authorization and changed the case; no prior request may pass.
 DECLARE req uuid;
 BEGIN
  SELECT id INTO STRICT req FROM schoolnet_private.school_bulletin_v2_publication_requests WHERE case_id=case_id_value ORDER BY sequence_no DESC LIMIT 1;
  PERFORM pg_temp.qa_session(approver,ap_session,exp);
  PERFORM pg_temp.qa_expect(format('SELECT schoolnet_private.s4g6c_final_publication_check(%L,11,%L,%L)',case_id_value,req,sha),'42501');
  PERFORM pg_temp.qa_session(authorizer,au_session,exp);
  RAISE NOTICE 'C2B FINAL CHECK PASS';
 END;
