 -- Withdrawal remains available after academic correction, cancellation of the
 -- original authorization, and storage failure. It does not restore access.
 DECLARE pub schoolnet_private.school_bulletin_v2_publication_events%ROWTYPE; w uuid;
  key_withdraw uuid:=gen_random_uuid();res jsonb;cmd text;
 BEGIN
  SELECT * INTO STRICT pub FROM schoolnet_private.school_bulletin_v2_publication_events WHERE case_id=case_id_value AND action='published_specimen';
  cmd:=format('SELECT schoolnet_private.s4g6c_withdraw_specimen(%L,%L,%L,%L)',case_id_value,pub.id,key_withdraw,'QA retrait après correction');
  PERFORM pg_temp.qa_session(authorizer,au_session,exp);PERFORM pg_temp.qa_expect(cmd,'42501');
  PERFORM pg_temp.qa_session(publisher,pu_session,exp);
  PERFORM pg_temp.qa_expect(format('SELECT schoolnet_private.s4g6c_withdraw_specimen(%L,%L,%L,%L)',case_id_value,pub.id,key_withdraw,'x'),'22023');
  PERFORM pg_temp.qa_expect(format('SELECT schoolnet_private.s4g6c_withdraw_specimen(%L,%L,%L,%L)',case_id_value,gen_random_uuid(),key_withdraw,'QA incorrect'),'PT409');
  res:=schoolnet_private.s4g6c_withdraw_specimen(case_id_value,pub.id,key_withdraw,'QA retrait après correction');w:=(res->>'eventId')::uuid;
  IF w IS NULL OR res->>'status' IS DISTINCT FROM 'withdrawn_specimen' OR res->'familyAccessEnabled' IS DISTINCT FROM 'false'::jsonb THEN RAISE EXCEPTION 'C3A_WITHDRAW';END IF;
  res:=schoolnet_private.s4g6c_withdraw_specimen(case_id_value,pub.id,key_withdraw,'QA retrait après correction');
  IF res->>'eventId' IS DISTINCT FROM w::text OR res->'replayed' IS DISTINCT FROM 'true'::jsonb THEN RAISE EXCEPTION 'C3A_WITHDRAW_REPLAY';END IF;
  PERFORM pg_temp.qa_expect(format('SELECT schoolnet_private.s4g6c_withdraw_specimen(%L,%L,%L,%L)',case_id_value,pub.id,gen_random_uuid(),'QA retrait double'),'PT409');
  IF (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_publication_events)<>2
  OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_publication_events WHERE id=w AND previous_event_id=pub.id AND artifact_id=art AND pdf_sha256=sha)
  OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_cases WHERE id=case_id_value AND state='correction_requested' AND row_version=12)
  THEN RAISE EXCEPTION 'C3A_WITHDRAW_HISTORY';END IF;
  PERFORM pg_temp.qa_session(authorizer,au_session,exp);
 END;
