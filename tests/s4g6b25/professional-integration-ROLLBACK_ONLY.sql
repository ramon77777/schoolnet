-- ROLLBACK ONLY. Existing fictitious pilot. No real approvals persist.
DO $qa$
DECLARE a uuid:='815e981c-b28a-4007-8f1a-7c5d53b7923e';p uuid:='1908827c-7349-442c-9ff8-8ff33835636e';c uuid:='87c9efab-0a3d-4926-b713-cea0e35c0e32';st uuid:='3610b265-040c-48b8-8a52-15da7d2185be';t uuid:='d93e36b4-c161-4855-a825-8978ecd7b744';u uuid:='616cd60a-5d06-4451-8e85-9fcc583f2774';f uuid:='b1b1bf50-7a05-4d24-b0f6-296d603703f8';m uuid:='4fd42dc1-7cfd-4a80-b20c-4b673a2dcf7d';
 ts uuid;us uuid;tc jsonb;uc jsonb;r jsonb;v jsonb;decision jsonb;d jsonb;sub uuid;eid uuid;cid uuid;original_snapshot uuid;original_digest text;old_pdf text;new_id uuid;denied boolean;ready_digest text;admin_digest text;identity_id uuid;parent_actor uuid;old_claims text;old_sub text;photo_fixture text;expires bigint;reservation_path text;format_name text:='SCHOOLNET_PROFESSIONAL_A4_V1'; qa_course uuid;
BEGIN
 SELECT l.course_id INTO STRICT qa_course FROM schoolnet_private.school_course_links l JOIN public.academic_subjects x ON x.id=l.subject_id WHERE l.class_id=c AND l.teacher_id=t AND l.status='active' AND l.revoked_at IS NULL AND x.code='MATH';
 SELECT x.id,x.snapshot_id INTO STRICT cid,original_snapshot FROM schoolnet_private.school_bulletin_v2_cases x WHERE x.student_id=st AND x.period_id=p AND x.state='approved' AND x.row_version=3 AND x.document_revision=1;
 SELECT source_digest INTO STRICT original_digest FROM schoolnet_private.school_bulletin_v2_snapshots WHERE id=original_snapshot;
 SELECT pdf_sha256 INTO STRICT old_pdf FROM schoolnet_private.school_bulletin_v2_pdf_artifacts WHERE case_id=cid AND document_revision=1;
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_council_events) OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_subject_visa_events) OR EXISTS(SELECT 1 FROM schoolnet_private.school_student_identity_events) THEN RAISE EXCEPTION 'QA_NOT_EMPTY';END IF;
 IF has_function_privilege('authenticated','schoolnet_private.s4g6b25_package(uuid,uuid,uuid,uuid)','EXECUTE') OR has_function_privilege('anon','public.schoolnet_bulletin_v2_pilot_professional_readiness(uuid,uuid,uuid,uuid)','EXECUTE') OR has_function_privilege('authenticated','schoolnet_private.s4g4b_resubmit(uuid,integer,text)','EXECUTE') THEN RAISE EXCEPTION 'QA_PRIVATE';END IF;
 SELECT id INTO STRICT ts FROM auth.sessions WHERE user_id=t AND (not_after IS NULL OR not_after>now()) ORDER BY created_at DESC LIMIT 1;
 SELECT id INTO STRICT us FROM auth.sessions WHERE user_id=u AND (not_after IS NULL OR not_after>now()) ORDER BY created_at DESC LIMIT 1;
 SELECT id INTO STRICT parent_actor FROM public.profiles WHERE role::text='parent' LIMIT 1;
 tc:=jsonb_build_object('sub',t,'role','authenticated','session_id',ts,'exp',floor(extract(epoch FROM now()+interval '15 min'))::bigint);
 uc:=jsonb_build_object('sub',u,'role','authenticated','session_id',us,'exp',floor(extract(epoch FROM now()+interval '15 min'))::bigint);
 expires:=(uc->>'exp')::bigint;
 photo_fixture:=replace(encode(decode('ffd8ff'||repeat('00',70)||'ffd9','hex'),'base64'),chr(10),'');
 decision:=jsonb_build_object('councilDate',current_date,'reference','QA-PV-001','appreciation','QA fictif : bon travail','distinction','honor_encouragement','workSanction','none','attendanceSanction','none');
 d:=jsonb_build_object('officialName','QA ELEVE FICTIF','nationalMatricule','QA-FICTIF-001','birthDate','2014-01-02','birthPlace','QA FICTIF','schoolGender','male','repeatingStatus','no','sourceReference','QA-REGISTRE-001','correctionReason',NULL);
 PERFORM set_config('request.jwt.claim.sub',t::text,true);PERFORM set_config('request.jwt.claims',tc::text,true);EXECUTE 'SET LOCAL ROLE authenticated';
 r:=public.schoolnet_bulletin_v2_pilot_professional_readiness(a,p,c,st);
 IF r->>'state' IS DISTINCT FROM 'subject_visas_pending' OR r->'digest' IS DISTINCT FROM 'null'::jsonb OR r->'canSubmit' IS DISTINCT FROM 'false'::jsonb THEN RAISE EXCEPTION 'QA_PENDING';END IF;
 FOREACH sub IN ARRAY ARRAY[f,m] LOOP
  v:=public.schoolnet_bulletin_v2_pilot_subject_visas(a,p,c,st,sub)->'subjects'->0;
  PERFORM public.schoolnet_bulletin_v2_pilot_subject_visa_action(a,p,c,st,sub,'signed',v->>'expectedDigest',NULL);
 END LOOP;
 r:=public.schoolnet_bulletin_v2_pilot_professional_readiness(a,p,c,st);
 IF r->>'state' IS DISTINCT FROM 'identity_pending' THEN RAISE EXCEPTION 'QA_IDENTITY_PENDING';END IF;
 r:=public.schoolnet_bulletin_v2_pilot_council(a,p,c,st);
 v:=public.schoolnet_bulletin_v2_pilot_council_action(a,p,c,st,'proposed',NULL,r->>'expectedDigest',decision,NULL);eid:=(v->>'eventId')::uuid;
 PERFORM set_config('request.jwt.claim.sub',u::text,true);PERFORM set_config('request.jwt.claims',uc::text,true);
 r:=public.schoolnet_bulletin_v2_pilot_council(a,p,c,st);
 PERFORM public.schoolnet_bulletin_v2_pilot_council_action(a,p,c,st,'confirmed',eid,r->>'expectedDigest',NULL,NULL);
 r:=public.schoolnet_bulletin_v2_pilot_professional_readiness(a,p,c,st);
 IF r->>'state' IS DISTINCT FROM 'identity_pending' THEN RAISE EXCEPTION 'QA_IDENTITY_PENDING';END IF;
 -- The fake JPEG markers test private bytes transport only; no real photo.
 v:=public.schoolnet_bulletin_v2_pilot_identity_save(a,p,c,st,NULL,d,'replace',photo_fixture);identity_id:=(v->>'eventId')::uuid;
 r:=public.schoolnet_bulletin_v2_pilot_council(a,p,c,st);
 IF r->>'state' IS DISTINCT FROM 'stale' THEN RAISE EXCEPTION 'QA_COUNCIL_IDENTITY_STALE';END IF;
 v:=public.schoolnet_bulletin_v2_pilot_council_action(a,p,c,st,'returned',(r->>'eventId')::uuid,NULL,NULL,'QA relecture identité');
 eid:=(v->>'eventId')::uuid;
 PERFORM set_config('request.jwt.claim.sub',t::text,true);PERFORM set_config('request.jwt.claims',tc::text,true);
 r:=public.schoolnet_bulletin_v2_pilot_council(a,p,c,st);
 v:=public.schoolnet_bulletin_v2_pilot_council_action(a,p,c,st,'proposed',eid,r->>'expectedDigest',decision,NULL);eid:=(v->>'eventId')::uuid;
 PERFORM set_config('request.jwt.claim.sub',u::text,true);PERFORM set_config('request.jwt.claims',uc::text,true);
 r:=public.schoolnet_bulletin_v2_pilot_council(a,p,c,st);
 PERFORM public.schoolnet_bulletin_v2_pilot_council_action(a,p,c,st,'confirmed',eid,r->>'expectedDigest',NULL,NULL);
 r:=public.schoolnet_bulletin_v2_pilot_professional_readiness(a,p,c,st);admin_digest:=r->>'digest';
 IF r->>'state' IS DISTINCT FROM 'ready' OR r->>'attendanceState' IS DISTINCT FROM 'no_sessions' OR admin_digest IS NULL OR r ? 'source' OR r->'canSubmit' IS DISTINCT FROM 'false'::jsonb THEN RAISE EXCEPTION 'QA_READY_ADMIN';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_professional_resubmit(cid,3,'qa-prohibited',admin_digest,true);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_ADMIN_SUBMIT';END IF;
 PERFORM public.schoolnet_bulletin_v2_pilot_pedagogical_decide(cid,'correction_requested',3,'qa-b25-correction','QA nouvelle présentation professionnelle');
 PERFORM set_config('request.jwt.claim.sub',t::text,true);PERFORM set_config('request.jwt.claims',tc::text,true);
 r:=public.schoolnet_bulletin_v2_pilot_professional_readiness(a,p,c,st);ready_digest:=r->>'digest';
 IF ready_digest IS DISTINCT FROM admin_digest OR r->'canSubmit' IS DISTINCT FROM 'true'::jsonb THEN RAISE EXCEPTION 'QA_ROLE_INDEPENDENT';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_professional_resubmit(cid,4,'qa-wrong-digest',repeat('0',64),true);EXCEPTION WHEN SQLSTATE 'PT409' THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_STALE_DIGEST';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_principal_resubmit(cid,4,'qa-legacy-bypass');EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_LEGACY_BYPASS';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_professional_resubmit(cid,4,'qa-no-ack',ready_digest,false);EXCEPTION WHEN invalid_parameter_value THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_ACK_REQUIRED';END IF;
 v:=public.schoolnet_bulletin_v2_pilot_professional_resubmit(cid,4,'qa-professional-v2',ready_digest,true);
 IF v->>'state' IS DISTINCT FROM 'submitted' OR v->>'version' IS DISTINCT FROM '6' THEN RAISE EXCEPTION 'QA_NEW_REVISION';END IF;
 v:=public.schoolnet_bulletin_v2_pilot_professional_resubmit(cid,4,'qa-professional-v2',ready_digest,true);
 IF v->'replayed' IS DISTINCT FROM 'true'::jsonb THEN RAISE EXCEPTION 'QA_REPLAY';END IF;
 PERFORM set_config('request.jwt.claims',(tc||jsonb_build_object('session_id',gen_random_uuid()))::text,true);
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_professional_resubmit(cid,4,'qa-professional-v2',ready_digest,true);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_REPLAY_SESSION';END IF;
 PERFORM set_config('request.jwt.claims',tc::text,true);
 r:=public.schoolnet_bulletin_v2_pilot_professional_readiness(a,p,c,st);
 IF r->'frozenProfessional' IS DISTINCT FROM 'true'::jsonb OR r->>'frozenDigest' IS DISTINCT FROM ready_digest OR r->>'documentRevision' IS DISTINCT FROM '2' THEN RAISE EXCEPTION 'QA_FROZEN';END IF;
 IF r->'frozenDetails'->>'format' IS DISTINCT FROM 'SCHOOLNET_PROFESSIONAL_A4_V1'
 OR r->'frozenDetails'->'identity'->>'officialName' IS DISTINCT FROM 'QA ELEVE FICTIF'
 OR r->'frozenDetails'->'identity' ? 'sourceReference'
 OR r->'frozenDetails'->'identity' ? 'canEdit'
 OR r->'frozenDetails' ? 'cohortDigest' OR r->'frozenDetails' ? 'attendanceDigest'
 OR jsonb_array_length(r->'frozenDetails'->'subjectVisas')<>2
 OR EXISTS(SELECT 1 FROM jsonb_array_elements(r->'frozenDetails'->'subjectVisas') AS visa_row(item) WHERE visa_row.item ? 'sourceDigest' OR visa_row.item ? 'teacherId' OR visa_row.item ? 'draftId')
 OR r->'frozenDetails'->'attendance'->'late' IS DISTINCT FROM 'null'::jsonb
 THEN RAISE EXCEPTION 'QA_FROZEN_REDACTION';END IF;
 EXECUTE 'RESET ROLE';
 SELECT snapshot_id INTO STRICT new_id FROM schoolnet_private.school_bulletin_v2_cases WHERE id=cid;
 IF new_id=original_snapshot OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_snapshots s WHERE s.id=new_id AND s.source_digest=ready_digest AND s.source_projection->'professional'->'identity'->>'officialName'='QA ELEVE FICTIF' AND s.source_projection->'professional'->'attendance'->'late'='null'::jsonb AND s.source_projection->'professional'->'ranking'->>'rank'='1' AND jsonb_array_length(s.source_projection->'professional'->'subjectVisas')=2) THEN RAISE EXCEPTION 'QA_SNAPSHOT_CONTENT';END IF;
 PERFORM set_config('request.jwt.claim.sub',u::text,true);PERFORM set_config('request.jwt.claims',uc::text,true);EXECUTE 'SET LOCAL ROLE authenticated';
 v:=public.schoolnet_bulletin_v2_pilot_pedagogical_decide(cid,'approval_granted',6,'qa-professional-approval',NULL);
 IF v->>'state' IS DISTINCT FROM 'approved' OR v->>'version' IS DISTINCT FROM '7' THEN RAISE EXCEPTION 'QA_APPROVAL';END IF;
 r:=public.schoolnet_bulletin_v2_pilot_pdf_controls(cid,7);
 IF r->'canPrepare' IS DISTINCT FROM 'true'::jsonb OR r->'sourceReady' IS DISTINCT FROM 'true'::jsonb THEN RAISE EXCEPTION 'QA_RENDERER_GATE';END IF;
 IF has_function_privilege('authenticated','public.schoolnet_bulletin_v2_pilot_professional_pdf_worker(uuid,uuid,bigint,uuid,integer,text,text,integer,text,text)','EXECUTE') OR has_function_privilege('anon','public.schoolnet_bulletin_v2_pilot_professional_pdf_worker(uuid,uuid,bigint,uuid,integer,text,text,integer,text,text)','EXECUTE') OR has_table_privilege('service_role','schoolnet_private.school_bulletin_v2_pdf_intents','INSERT') THEN RAISE EXCEPTION 'QA_WORKER_PRIVILEGES';END IF;
 EXECUTE 'RESET ROLE';
 PERFORM set_config('request.jwt.claim.sub','',true);PERFORM set_config('request.jwt.claims','{"role":"service_role"}',true);
 old_sub:=current_setting('request.jwt.claim.sub',true);old_claims:=current_setting('request.jwt.claims',true);
 EXECUTE 'SET LOCAL ROLE service_role';
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_pdf_worker(u,us,expires,cid,7,'source',NULL,NULL,NULL);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_LEGACY_RENDERER_DENIED';END IF;
 r:=public.schoolnet_bulletin_v2_pilot_professional_pdf_worker(u,us,expires,cid,7,'source',NULL,NULL,NULL,format_name);
 IF r->'exists' IS DISTINCT FROM 'false'::jsonb OR r->'source'->>'documentRevision' IS DISTINCT FROM '2' OR r->'source'->>'sourceDigest' IS DISTINCT FROM ready_digest OR r->'source'->>'photoBase64' IS DISTINCT FROM photo_fixture THEN RAISE EXCEPTION 'QA_WORKER_SOURCE';END IF;
 IF current_setting('request.jwt.claim.sub',true) IS DISTINCT FROM old_sub OR current_setting('request.jwt.claims',true) IS DISTINCT FROM old_claims THEN RAISE EXCEPTION 'QA_CLAIMS_RESTORE';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_professional_pdf_worker(u,gen_random_uuid(),expires,cid,7,'source',NULL,NULL,NULL,format_name);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_WORKER_SESSION';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_professional_pdf_worker(u,us,expires,cid,7,'source',NULL,NULL,NULL,'LEGACY');EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_WORKER_FORMAT';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_professional_pdf_worker(u,us,expires,cid,7,'register',repeat('a',64),900,repeat('b',64),format_name);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_WITHOUT_RESERVATION';END IF;
 r:=public.schoolnet_bulletin_v2_pilot_professional_pdf_worker(u,us,expires,cid,7,'reserve',repeat('a',64),900,NULL,format_name);
 IF r->'reserved' IS DISTINCT FROM 'true'::jsonb THEN RAISE EXCEPTION 'QA_RESERVE';END IF;
 reservation_path:=r->>'path';
 v:=public.schoolnet_bulletin_v2_pilot_professional_pdf_worker(u,us,expires,cid,7,'reserve',repeat('a',64),900,NULL,format_name);
 IF v IS DISTINCT FROM r THEN RAISE EXCEPTION 'QA_RESERVATION_RETRY';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_professional_pdf_worker(u,us,expires,cid,7,'reserve',repeat('c',64),901,NULL,format_name);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_RESERVATION_CONFLICT';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_professional_pdf_worker(u,us,expires,cid,7,'inspect',repeat('a',64),900,NULL,format_name);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_STORAGE_MISSING';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_professional_pdf_worker(u,us,expires,cid,7,'visa',repeat('a',64),900,repeat('b',64),format_name);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_VISA_WITHOUT_PDF';END IF;
 EXECUTE 'RESET ROLE';
 IF (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_pdf_intents WHERE case_id=cid AND object_path=reservation_path)<>1 THEN RAISE EXCEPTION 'QA_INTENT_COUNT';END IF;
 PERFORM set_config('request.jwt.claim.sub',u::text,true);PERFORM set_config('request.jwt.claims',uc::text,true);EXECUTE 'SET LOCAL ROLE authenticated';
 -- In an inner transaction, exercise the real attendance module without retaining even a temporary mark for the rest of this scenario.
 BEGIN
  PERFORM set_config('request.jwt.claim.sub',t::text,true);PERFORM set_config('request.jwt.claims',tc::text,true);
  DECLARE sid uuid;
  BEGIN
   INSERT INTO public.attendance_sessions(class_id,course_id,teacher_id,session_date,starts_at,ends_at,status) VALUES(c,qa_course,t,current_date,TIME '08:00',TIME '09:00','open') RETURNING id INTO sid;
   INSERT INTO public.attendance_records(session_id,student_id,status,marked_by) VALUES(sid,st,'present',t);
   UPDATE public.attendance_sessions SET status='closed' WHERE id=sid;
  END;
  v:=public.schoolnet_bulletin_v2_pilot_council(a,p,c,st);
  IF v->>'state' IS DISTINCT FROM 'stale' THEN RAISE EXCEPTION 'QA_ATTENDANCE_COUNCIL_STALE';END IF;
  r:=public.schoolnet_bulletin_v2_pilot_professional_readiness(a,p,c,st);
  IF r->>'state' IS DISTINCT FROM 'council_pending' OR r->>'digest' IS NOT NULL THEN RAISE EXCEPTION 'QA_ATTENDANCE_PROFESSIONAL_STALE';END IF;
  PERFORM set_config('request.jwt.claim.sub',u::text,true);PERFORM set_config('request.jwt.claims',uc::text,true);
  r:=public.schoolnet_bulletin_v2_pilot_pdf_controls(cid,7);
  IF r->'sourceReady' IS DISTINCT FROM 'false'::jsonb OR r->'canPrepare' IS DISTINCT FROM 'false'::jsonb THEN RAISE EXCEPTION 'QA_ATTENDANCE_PDF_GATE';END IF;
  RAISE EXCEPTION USING ERRCODE='P8471',MESSAGE='QA_ROLLBACK_ATTENDANCE_ONLY';
 EXCEPTION WHEN SQLSTATE 'P8471' THEN NULL;
 END;
 PERFORM set_config('request.jwt.claim.sub',u::text,true);PERFORM set_config('request.jwt.claims',uc::text,true);
 r:=public.schoolnet_bulletin_v2_pilot_pdf_controls(cid,7);
 IF r->'sourceReady' IS DISTINCT FROM 'true'::jsonb THEN RAISE EXCEPTION 'QA_ATTENDANCE_SUBROLLBACK';END IF;
 -- Next revision: source correction after submit must invalidate approval even if marks unchanged.
 PERFORM public.schoolnet_bulletin_v2_pilot_pedagogical_decide(cid,'correction_requested',7,'qa-correction-v2','QA corriger les informations');
 v:=public.schoolnet_bulletin_v2_pilot_identity_save(a,p,c,st,identity_id,d||jsonb_build_object('birthPlace','QA CORRIGE','correctionReason','QA correction de la fiche'),'keep',NULL);identity_id:=(v->>'eventId')::uuid;
 PERFORM set_config('request.jwt.claim.sub',t::text,true);PERFORM set_config('request.jwt.claims',tc::text,true);
 r:=public.schoolnet_bulletin_v2_pilot_professional_readiness(a,p,c,st);
 IF r->>'state' IS DISTINCT FROM 'council_pending' OR r->'canSubmit' IS DISTINCT FROM 'false'::jsonb THEN RAISE EXCEPTION 'QA_CHANGED_IDENTITY';END IF;
 r:=public.schoolnet_bulletin_v2_pilot_council(a,p,c,st);
 PERFORM set_config('request.jwt.claim.sub',u::text,true);PERFORM set_config('request.jwt.claims',uc::text,true);
 v:=public.schoolnet_bulletin_v2_pilot_council_action(a,p,c,st,'returned',(r->>'eventId')::uuid,NULL,NULL,'QA relecture identité corrigée');eid:=(v->>'eventId')::uuid;
 PERFORM set_config('request.jwt.claim.sub',t::text,true);PERFORM set_config('request.jwt.claims',tc::text,true);
 r:=public.schoolnet_bulletin_v2_pilot_council(a,p,c,st);
 v:=public.schoolnet_bulletin_v2_pilot_council_action(a,p,c,st,'proposed',eid,r->>'expectedDigest',decision,NULL);eid:=(v->>'eventId')::uuid;
 PERFORM set_config('request.jwt.claim.sub',u::text,true);PERFORM set_config('request.jwt.claims',uc::text,true);
 r:=public.schoolnet_bulletin_v2_pilot_council(a,p,c,st);
 PERFORM public.schoolnet_bulletin_v2_pilot_council_action(a,p,c,st,'confirmed',eid,r->>'expectedDigest',NULL,NULL);
 PERFORM set_config('request.jwt.claim.sub',t::text,true);PERFORM set_config('request.jwt.claims',tc::text,true);
 r:=public.schoolnet_bulletin_v2_pilot_professional_readiness(a,p,c,st);
 IF r->>'digest' IS NOT DISTINCT FROM ready_digest OR r->'canSubmit' IS DISTINCT FROM 'true'::jsonb THEN RAISE EXCEPTION 'QA_RECONFIRMED';END IF;
 PERFORM public.schoolnet_bulletin_v2_pilot_professional_resubmit(cid,8,'qa-professional-v3',r->>'digest',true);
 PERFORM set_config('request.jwt.claim.sub',u::text,true);PERFORM set_config('request.jwt.claims',uc::text,true);
 PERFORM public.schoolnet_bulletin_v2_pilot_identity_save(a,p,c,st,identity_id,d||jsonb_build_object('birthPlace','QA CORRIGE ENCORE','correctionReason','QA correction apres soumission'),'keep',NULL);
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_pedagogical_decide(cid,'approval_granted',10,'qa-stale-approval',NULL);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_STALE_APPROVAL';END IF;
 PERFORM set_config('request.jwt.claim.sub',parent_actor::text,true);PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',parent_actor,'role','authenticated')::text,true);
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_professional_readiness(a,p,c,st);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_FAMILY';END IF;
 EXECUTE 'RESET ROLE';
 IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_snapshots WHERE id=original_snapshot AND source_digest=original_digest AND document_revision=1 AND NOT(source_projection ? 'professional')) OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_pdf_artifacts WHERE case_id=cid AND document_revision=1 AND pdf_sha256=old_pdf) THEN RAISE EXCEPTION 'QA_HISTORY_PRESERVED';END IF;
 IF (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_pdf_artifacts)<>1 OR (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_pilot_visas)<>1 THEN RAISE EXCEPTION 'QA_NO_ARTIFACT_WRITE';END IF;
 RAISE NOTICE 'B2.5-B integrated source, council binding, session, reservation and historical integrity PASS';
END $qa$;
