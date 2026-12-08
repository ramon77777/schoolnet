-- ROLLBACK ONLY: simulated identities on existing fictitious data; never persist decisions.
DO $qa$
DECLARE a uuid:='815e981c-b28a-4007-8f1a-7c5d53b7923e';p uuid:='1908827c-7349-442c-9ff8-8ff33835636e';c uuid:='87c9efab-0a3d-4926-b713-cea0e35c0e32';st uuid:='3610b265-040c-48b8-8a52-15da7d2185be';t uuid:='d93e36b4-c161-4855-a825-8978ecd7b744';u uuid:='616cd60a-5d06-4451-8e85-9fcc583f2774';f uuid:='b1b1bf50-7a05-4d24-b0f6-296d603703f8';m uuid:='4fd42dc1-7cfd-4a80-b20c-4b673a2dcf7d';
 ts uuid; us uuid; parent_user uuid; tc jsonb; uc jsonb; r jsonb; src jsonb; decision jsonb; eid uuid; first_id uuid; denied boolean; g uuid; sub uuid;
BEGIN
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_council_events) OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_subject_visa_events) THEN RAISE EXCEPTION 'QA_NOT_EMPTY';END IF;
 SELECT id INTO STRICT ts FROM auth.sessions WHERE user_id=t AND (not_after IS NULL OR not_after>now()) ORDER BY created_at DESC LIMIT 1;
 SELECT id INTO STRICT us FROM auth.sessions WHERE user_id=u AND (not_after IS NULL OR not_after>now()) ORDER BY created_at DESC LIMIT 1;
 SELECT id INTO STRICT parent_user FROM public.profiles WHERE role::text='parent' LIMIT 1;
 tc:=jsonb_build_object('sub',t,'role','authenticated','session_id',ts,'exp',floor(extract(epoch FROM now()+interval '15 min'))::bigint);
 uc:=jsonb_build_object('sub',u,'role','authenticated','session_id',us,'exp',floor(extract(epoch FROM now()+interval '15 min'))::bigint);
 decision:=jsonb_build_object('councilDate',current_date,'reference','QA-PV-001','appreciation','QA fictif : bon travail','distinction','honor_encouragement','workSanction','none','attendanceSanction','none');
 IF has_table_privilege('authenticated','schoolnet_private.school_bulletin_v2_council_events','SELECT') OR has_table_privilege('service_role','schoolnet_private.school_bulletin_v2_council_events','INSERT')
 OR has_function_privilege('anon','public.schoolnet_bulletin_v2_pilot_council(uuid,uuid,uuid,uuid)','EXECUTE')
 OR has_function_privilege('authenticated','schoolnet_private.s4g6b23_source(uuid,uuid,uuid,uuid)','EXECUTE') THEN RAISE EXCEPTION 'QA_PRIVILEGES';END IF;
 PERFORM set_config('request.jwt.claim.sub',t::text,true);PERFORM set_config('request.jwt.claims',tc::text,true);EXECUTE 'SET LOCAL ROLE authenticated';
 r:=public.schoolnet_bulletin_v2_pilot_council(a,p,c,st);
 IF r->>'state'<>'none' OR r->>'sourceState'<>'subject_visas_pending' OR r->'canPropose'<>'false'::jsonb OR r->'decision'<>'null'::jsonb THEN RAISE EXCEPTION 'QA_PENDING %',r;END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_council_action(a,p,c,st,'proposed',NULL,repeat('a',64),decision,NULL);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_PENDING_WRITE';END IF;
 FOREACH sub IN ARRAY ARRAY[f,m] LOOP
  src:=public.schoolnet_bulletin_v2_pilot_subject_visas(a,p,c,st,sub)->'subjects'->0;
  PERFORM public.schoolnet_bulletin_v2_pilot_subject_visa_action(a,p,c,st,sub,'signed',src->>'expectedDigest',NULL);
 END LOOP;
 r:=public.schoolnet_bulletin_v2_pilot_council(a,p,c,st);
 IF r->>'sourceState'<>'ready' OR r->'canPropose'<>'true'::jsonb OR r->'canConfirm'<>'false'::jsonb THEN RAISE EXCEPTION 'QA_READY';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_council_action(a,p,c,st,'proposed',NULL,r->>'expectedDigest',decision-'attendanceSanction',NULL);EXCEPTION WHEN invalid_parameter_value THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_EXPLICIT_NONE';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_council_action(a,p,c,st,'proposed',NULL,r->>'expectedDigest',decision||jsonb_build_object('distinction','auto'),NULL);EXCEPTION WHEN invalid_parameter_value THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_INVALID_DISTINCTION';END IF;
 PERFORM set_config('request.jwt.claims',(tc||jsonb_build_object('session_id',gen_random_uuid()))::text,true);
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_council_action(a,p,c,st,'proposed',NULL,r->>'expectedDigest',decision,NULL);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_SESSION';END IF;
 PERFORM set_config('request.jwt.claims',tc::text,true);
 src:=public.schoolnet_bulletin_v2_pilot_council_action(a,p,c,st,'proposed',NULL,r->>'expectedDigest',decision,NULL);eid:=(src->>'eventId')::uuid;first_id:=eid;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_council_action(a,p,c,st,'confirmed',eid,r->>'expectedDigest',NULL,NULL);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_SELF_CONFIRM';END IF;
 PERFORM set_config('request.jwt.claim.sub',u::text,true);PERFORM set_config('request.jwt.claims',uc::text,true);
 r:=public.schoolnet_bulletin_v2_pilot_council(a,p,c,st);
 IF r->>'state'<>'proposed' OR r->'canConfirm'<>'true'::jsonb OR r->'canPropose'<>'false'::jsonb OR r->'decision'<>decision THEN RAISE EXCEPTION 'QA_REVIEW %',r;END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_council_action(a,p,c,st,'confirmed',eid,r->>'expectedDigest',decision,NULL);EXCEPTION WHEN invalid_parameter_value THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_ADMIN_NO_EDIT';END IF;
 src:=public.schoolnet_bulletin_v2_pilot_council_action(a,p,c,st,'returned',eid,NULL,NULL,'QA corriger la référence');eid:=(src->>'eventId')::uuid;
 PERFORM set_config('request.jwt.claim.sub',t::text,true);PERFORM set_config('request.jwt.claims',tc::text,true);
 r:=public.schoolnet_bulletin_v2_pilot_council(a,p,c,st);
 IF r->>'state'<>'returned' OR r->'canPropose'<>'true'::jsonb THEN RAISE EXCEPTION 'QA_RETURN';END IF;
 decision:=decision||jsonb_build_object('reference','QA-PV-002','distinction','honor_congratulations');
 src:=public.schoolnet_bulletin_v2_pilot_council_action(a,p,c,st,'proposed',eid,r->>'expectedDigest',decision,NULL);eid:=(src->>'eventId')::uuid;
 PERFORM set_config('request.jwt.claim.sub',u::text,true);PERFORM set_config('request.jwt.claims',uc::text,true);
 r:=public.schoolnet_bulletin_v2_pilot_council(a,p,c,st);
 src:=public.schoolnet_bulletin_v2_pilot_council_action(a,p,c,st,'confirmed',eid,r->>'expectedDigest',NULL,NULL);eid:=(src->>'eventId')::uuid;
 r:=public.schoolnet_bulletin_v2_pilot_council(a,p,c,st);
 IF r->>'state'<>'confirmed' OR r->'canConfirm'<>'false'::jsonb OR r->'decision'<>decision OR jsonb_array_length(r->'history')<>4 THEN RAISE EXCEPTION 'QA_CONFIRM';END IF;
 PERFORM set_config('request.jwt.claim.sub',t::text,true);PERFORM set_config('request.jwt.claims',tc::text,true);
 r:=public.schoolnet_bulletin_draft_current(a,p,c,st,NULL);g:=(r->'draft'->>'id')::uuid;
 PERFORM public.schoolnet_bulletin_save_draft(a,p,c,st,NULL,g,'QA rollback modification synthèse');
 r:=public.schoolnet_bulletin_v2_pilot_council(a,p,c,st);
 IF r->>'state'<>'stale' OR r->'canPropose'<>'false'::jsonb THEN RAISE EXCEPTION 'QA_SOURCE_STALE';END IF;
 PERFORM set_config('request.jwt.claim.sub',u::text,true);PERFORM set_config('request.jwt.claims',uc::text,true);
 r:=public.schoolnet_bulletin_v2_pilot_council(a,p,c,st);
 IF r->'canReturn'<>'true'::jsonb OR r->'canConfirm'<>'false'::jsonb THEN RAISE EXCEPTION 'QA_STALE_REVIEW';END IF;
 PERFORM public.schoolnet_bulletin_v2_pilot_council_action(a,p,c,st,'returned',eid,NULL,NULL,'QA sources modifiées');
 PERFORM set_config('request.jwt.claim.sub',parent_user::text,true);
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_council(a,p,c,st);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_PARENT';END IF;
 PERFORM set_config('request.jwt.claim.sub',u::text,true);
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_council(a,'d8eb5e25-7fa8-4ab3-a76d-90409963c6fa',c,st);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_SCOPE';END IF;
 EXECUTE 'RESET ROLE';
 IF (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_council_events)<>5 OR (SELECT reference FROM schoolnet_private.school_bulletin_v2_council_events WHERE id=first_id)<>'QA-PV-001'
 OR (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_cases WHERE state='approved' AND row_version=3 AND document_revision=1)<>1
 OR to_regclass('schoolnet_private.school_bulletin_v2_publications') IS NOT NULL THEN RAISE EXCEPTION 'QA_HISTORY';END IF;
 denied:=false;BEGIN UPDATE schoolnet_private.school_bulletin_v2_council_events SET reference='QA';EXCEPTION WHEN OTHERS THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_IMMUTABLE';END IF;
END $qa$;
SELECT 'PASS' AS readiness_and_explicit_decisions,'PASS' AS roles_sessions_and_scope,'PASS' AS return_and_confirmation,'PASS' AS stale_source_and_history;
ROLLBACK;
