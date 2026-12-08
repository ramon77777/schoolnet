-- ROLLBACK ONLY. No Storage metadata writes; no impersonated HTTP sessions.
DO $qa$
DECLARE u uuid:='616cd60a-5d06-4451-8e85-9fcc583f2774'; t uuid:='d93e36b4-c161-4855-a825-8978ecd7b744'; cid uuid; ver integer; sess uuid; e bigint:=extract(epoch FROM now()+interval '15 minutes')::bigint; r jsonb; denied boolean;
BEGIN
 SELECT id,row_version INTO STRICT cid,ver FROM schoolnet_private.school_bulletin_v2_cases WHERE state='approved';
 SELECT id INTO STRICT sess FROM auth.sessions WHERE user_id=u AND (not_after IS NULL OR not_after>now()) ORDER BY created_at DESC LIMIT 1;
 IF has_function_privilege('authenticated','public.schoolnet_bulletin_v2_pilot_pdf_worker(uuid,uuid,bigint,uuid,integer,text,text,integer,text)','EXECUTE')
 OR has_function_privilege('anon','public.schoolnet_bulletin_v2_pilot_pdf_controls(uuid,integer)','EXECUTE')
 OR has_table_privilege('authenticated','schoolnet_private.school_bulletin_v2_pdf_artifacts','SELECT')
 OR has_table_privilege('service_role','schoolnet_private.school_bulletin_v2_pilot_visas','INSERT')
 OR to_regclass('schoolnet_private.school_bulletin_v2_publications') IS NOT NULL THEN RAISE EXCEPTION 'QA_GRANTS';END IF;
 PERFORM set_config('request.jwt.claim.sub',u::text,true);EXECUTE 'SET LOCAL ROLE authenticated';
 r:=public.schoolnet_bulletin_v2_pilot_pdf_controls(cid,ver);
 IF r->'canPrepare'<>'true'::jsonb OR r->'canVisa'<>'false'::jsonb OR r->'pdf'<>'null'::jsonb THEN RAISE EXCEPTION 'QA_CONTROLS %',r;END IF;
 PERFORM set_config('request.jwt.claim.sub',t::text,true);
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_pdf_controls(cid,ver);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_TEACHER_DENIAL';END IF;
 EXECUTE 'RESET ROLE'; EXECUTE 'SET LOCAL ROLE service_role';
 r:=public.schoolnet_bulletin_v2_pilot_pdf_worker(u,sess,e,cid,ver,'source',NULL,NULL,NULL);
 IF r->'exists'<>'false'::jsonb OR r->'source'->'projection'->>'averageOn20' IS NULL
 OR jsonb_array_length(r->'source'->'projection'->'comments')<>3 THEN RAISE EXCEPTION 'QA_SOURCE';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_pdf_worker(t,sess,e,cid,ver,'source',NULL,NULL,NULL);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_WRONG_ACTOR';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_pdf_worker(u,gen_random_uuid(),e,cid,ver,'source',NULL,NULL,NULL);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_SESSION';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_pdf_worker(u,sess,e,cid,ver-1,'source',NULL,NULL,NULL);EXCEPTION WHEN SQLSTATE 'PT409' THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_VERSION';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_pdf_worker(u,sess,e,cid,ver,'register',repeat('a',64),900,repeat('b',64));EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_MISSING_OBJECT';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_pdf_worker(u,sess,e,cid,ver,'visa',repeat('a',64),900,repeat('b',64));EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_NO_PDF_VISA';END IF;
 EXECUTE 'RESET ROLE';
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_pdf_artifacts) OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_pilot_visas) THEN RAISE EXCEPTION 'QA_UNEXPECTED_WRITE';END IF;
END $qa$;
SELECT 'PASS' AS exact_source,'PASS' AS private_role_gate,'PASS' AS session_and_version,'PASS' AS missing_pdf_and_no_publication;
ROLLBACK;
