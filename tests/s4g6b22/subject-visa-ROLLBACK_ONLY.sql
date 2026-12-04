-- ROLLBACK ONLY. Existing test pupil, no persisted visas or grades.
DO $qa$
DECLARE a uuid:='815e981c-b28a-4007-8f1a-7c5d53b7923e';c uuid:='87c9efab-0a3d-4926-b713-cea0e35c0e32';p uuid:='1908827c-7349-442c-9ff8-8ff33835636e';st uuid:='3610b265-040c-48b8-8a52-15da7d2185be';t uuid:='d93e36b4-c161-4855-a825-8978ecd7b744';u uuid:='616cd60a-5d06-4451-8e85-9fcc583f2774';f uuid:='b1b1bf50-7a05-4d24-b0f6-296d603703f8';m uuid:='4fd42dc1-7cfd-4a80-b20c-4b673a2dcf7d';
 sess uuid; parent_user uuid; r jsonb; fr jsonb; ma jsonb; fr_id uuid; ma_id uuid; digest text; denied boolean; draft_id uuid; claims jsonb; old text;
BEGIN
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_subject_visa_events) THEN RAISE EXCEPTION 'QA_NOT_EMPTY';END IF;
 SELECT id INTO STRICT sess FROM auth.sessions WHERE user_id=t AND (not_after IS NULL OR not_after>now()) ORDER BY created_at DESC LIMIT 1;
 SELECT id INTO STRICT parent_user FROM public.profiles WHERE role::text='parent' LIMIT 1;
 claims:=jsonb_build_object('sub',t,'role','authenticated','session_id',sess,'exp',floor(extract(epoch FROM now()+interval '15 min'))::bigint);
 IF has_table_privilege('authenticated','schoolnet_private.school_bulletin_v2_subject_visa_events','SELECT')
 OR has_table_privilege('service_role','schoolnet_private.school_bulletin_v2_subject_visa_events','INSERT')
 OR has_function_privilege('authenticated','schoolnet_private.s4g6b22_source(uuid,uuid,uuid,uuid,uuid)','EXECUTE')
 OR has_function_privilege('anon','public.schoolnet_bulletin_v2_pilot_subject_visa_action(uuid,uuid,uuid,uuid,uuid,text,text,uuid)','EXECUTE')
 THEN RAISE EXCEPTION 'QA_PRIVILEGES';END IF;
 PERFORM set_config('request.jwt.claim.sub',u::text,true);EXECUTE 'SET LOCAL ROLE authenticated';
 r:=public.schoolnet_bulletin_v2_pilot_subject_visas(a,p,c,st,NULL);
 IF jsonb_array_length(r->'subjects')<>2 OR EXISTS(SELECT 1 FROM jsonb_array_elements(r->'subjects') x WHERE x->'teachers'<>'["Yapi Bernard"]'::jsonb OR x->>'visaState'<>'pending' OR x->'canSign'<>'false'::jsonb OR x->'expectedDigest'<>'null'::jsonb)
 THEN RAISE EXCEPTION 'QA_ADMIN_READ';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_subject_visa_action(a,p,c,st,f,'signed',repeat('a',64),NULL);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_ADMIN_WRITE';END IF;
 PERFORM set_config('request.jwt.claim.sub',t::text,true);PERFORM set_config('request.jwt.claims',claims::text,true);
 fr:=public.schoolnet_bulletin_v2_pilot_subject_visas(a,p,c,st,f)->'subjects'->0;
 ma:=public.schoolnet_bulletin_v2_pilot_subject_visas(a,p,c,st,m)->'subjects'->0;
 IF fr->'canSign'<>'true'::jsonb OR ma->'canSign'<>'true'::jsonb OR (fr->>'averageOn20')::numeric<>20 OR fr->>'appreciation' IS NULL OR fr->>'expectedDigest'=ma->>'expectedDigest'
 THEN RAISE EXCEPTION 'QA_SOURCE';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_subject_visa_action(a,p,c,st,f,'signed',repeat('f',64),NULL);EXCEPTION WHEN SQLSTATE 'PT409' THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_WRONG_DIGEST';END IF;
 PERFORM set_config('request.jwt.claims',(claims||jsonb_build_object('session_id',gen_random_uuid()))::text,true);
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_subject_visa_action(a,p,c,st,f,'signed',fr->>'expectedDigest',NULL);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_SESSION';END IF;
 PERFORM set_config('request.jwt.claims',claims::text,true);
 r:=public.schoolnet_bulletin_v2_pilot_subject_visa_action(a,p,c,st,f,'signed',fr->>'expectedDigest',NULL);fr_id:=(r->>'eventId')::uuid;
 r:=public.schoolnet_bulletin_v2_pilot_subject_visa_action(a,p,c,st,m,'signed',ma->>'expectedDigest',NULL);ma_id:=(r->>'eventId')::uuid;
 fr:=public.schoolnet_bulletin_v2_pilot_subject_visas(a,p,c,st,f)->'subjects'->0;
 IF fr->>'visaState'<>'valid' OR fr->'canSign'<>'false'::jsonb OR fr->'canRevoke'<>'true'::jsonb OR fr->>'lastEventId'<>fr_id::text THEN RAISE EXCEPTION 'QA_SIGN';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_subject_visa_action(a,p,c,st,f,'signed',fr->>'expectedDigest',NULL);EXCEPTION WHEN SQLSTATE 'PT409' THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_STALE_EVENT';END IF;
 -- A new appreciation in French invalidates ONLY its visa.
 r:=public.schoolnet_bulletin_draft_current(a,p,c,st,f);
 draft_id:=(r->'draft'->>'id')::uuid;
 PERFORM public.schoolnet_bulletin_save_draft(a,p,c,st,f,draft_id,'QA rollback nouvelle appreciation');
 fr:=public.schoolnet_bulletin_v2_pilot_subject_visas(a,p,c,st,f)->'subjects'->0;
 ma:=public.schoolnet_bulletin_v2_pilot_subject_visas(a,p,c,st,m)->'subjects'->0;
 IF fr->>'visaState'<>'stale' OR fr->'canSign'<>'true'::jsonb OR ma->>'visaState'<>'valid' THEN RAISE EXCEPTION 'QA_ISOLATION';END IF;
 r:=public.schoolnet_bulletin_v2_pilot_subject_visa_action(a,p,c,st,f,'signed',fr->>'expectedDigest',fr_id);fr_id:=(r->>'eventId')::uuid;
 r:=public.schoolnet_bulletin_v2_pilot_subject_visa_action(a,p,c,st,f,'revoked',fr->>'expectedDigest',fr_id);
 fr:=public.schoolnet_bulletin_v2_pilot_subject_visas(a,p,c,st,f)->'subjects'->0;
 IF fr->>'visaState'<>'revoked' OR fr->'canSign'<>'true'::jsonb OR fr->'visaAt'<>'null'::jsonb THEN RAISE EXCEPTION 'QA_REVOKE';END IF;
 -- Grade evidence change with identical displayed average still invalidates math.
 EXECUTE 'RESET ROLE';
 UPDATE public.assessment_submissions sub SET updated_at=clock_timestamp()+interval '1 second'
 WHERE sub.student_id=st AND EXISTS(SELECT 1 FROM schoolnet_private.school_assessment_links al JOIN schoolnet_private.school_course_links cl ON cl.id=al.school_course_link_id WHERE al.assessment_id=sub.assessment_id AND cl.class_id=c AND cl.subject_id=m AND al.status='active' AND cl.status='active');
 EXECUTE 'SET LOCAL ROLE authenticated';
 ma:=public.schoolnet_bulletin_v2_pilot_subject_visas(a,p,c,st,m)->'subjects'->0;
 IF ma->>'visaState'<>'stale' OR (ma->>'averageOn20')::numeric<>20 THEN RAISE EXCEPTION 'QA_EVIDENCE_STALE';END IF;
 PERFORM set_config('request.jwt.claim.sub',parent_user::text,true);
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_subject_visas(a,p,c,st,NULL);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_PARENT';END IF;
 PERFORM set_config('request.jwt.claim.sub',t::text,true);
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_subject_visas(a,p,c,st,gen_random_uuid());EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_OTHER_SUBJECT';END IF;
 EXECUTE 'RESET ROLE';
 IF (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_subject_visa_events)<>4 OR (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_cases WHERE state='approved' AND row_version=3 AND document_revision=1)<>1
 OR to_regclass('schoolnet_private.school_bulletin_v2_publications') IS NOT NULL THEN RAISE EXCEPTION 'QA_HISTORY';END IF;
 denied:=false;BEGIN UPDATE schoolnet_private.school_bulletin_v2_subject_visa_events SET teacher_name='QA';EXCEPTION WHEN OTHERS THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_IMMUTABILITY';END IF;
END $qa$;
SELECT 'PASS' AS identification_and_scope,'PASS' AS explicit_visa_and_session,'PASS' AS subject_specific_staleness,'PASS' AS revocation_and_history;
ROLLBACK;
