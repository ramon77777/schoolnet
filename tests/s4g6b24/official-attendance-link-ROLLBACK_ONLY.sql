-- ROLLBACK ONLY. Real V2 attendance entry points on fictitious pilot; no persistence.
DO $qa$
DECLARE a uuid:='815e981c-b28a-4007-8f1a-7c5d53b7923e';p uuid:='1908827c-7349-442c-9ff8-8ff33835636e';c uuid:='87c9efab-0a3d-4926-b713-cea0e35c0e32';st uuid:='3610b265-040c-48b8-8a52-15da7d2185be';t uuid:='d93e36b4-c161-4855-a825-8978ecd7b744';u uuid:='616cd60a-5d06-4451-8e85-9fcc583f2774'; par uuid; co uuid; sid uuid; rid uuid; jid uuid; ts uuid; us uuid; tc jsonb; uc jsonb; v jsonb; n integer; d date:=DATE '2026-12-04'; abs_ids uuid[]:=ARRAY[]::uuid[]; rec uuid; jids uuid[]:=ARRAY[]::uuid[];
BEGIN
 IF EXISTS(SELECT 1 FROM public.attendance_sessions WHERE class_id=c) THEN RAISE EXCEPTION 'QA_EXISTING_SESSIONS';END IF;
 SELECT id INTO STRICT ts FROM auth.sessions WHERE user_id=t AND (not_after IS NULL OR not_after>now()) ORDER BY created_at DESC LIMIT 1;
 SELECT id INTO STRICT us FROM auth.sessions WHERE user_id=u AND (not_after IS NULL OR not_after>now()) ORDER BY created_at DESC LIMIT 1;
 SELECT parent_id INTO STRICT par FROM public.parent_links WHERE student_id=st LIMIT 1;
 SELECT l.course_id INTO STRICT co FROM schoolnet_private.school_course_links l JOIN public.academic_subjects s ON s.id=l.subject_id WHERE l.class_id=c AND l.teacher_id=t AND l.status='active' AND l.revoked_at IS NULL AND s.code='MATH';
 tc:=jsonb_build_object('sub',t,'role','authenticated','session_id',ts,'exp',floor(extract(epoch FROM now()+interval '15 min'))::bigint);
 uc:=jsonb_build_object('sub',u,'role','authenticated','session_id',us,'exp',floor(extract(epoch FROM now()+interval '15 min'))::bigint);
 PERFORM set_config('request.jwt.claim.sub',t::text,true);PERFORM set_config('request.jwt.claims',tc::text,true);EXECUTE 'SET LOCAL ROLE authenticated';
 FOR n IN 0..4 LOOP
  INSERT INTO public.attendance_sessions(class_id,course_id,teacher_id,session_date,starts_at,ends_at,status) VALUES(c,co,t,d, TIME '08:00'+n*interval '1 hour',TIME '09:00'+n*interval '1 hour','open') RETURNING id INTO sid;
  IF n<3 THEN
   INSERT INTO public.attendance_records(session_id,student_id,status,marked_by) VALUES(sid,st,'absent',t) RETURNING id INTO rid;
   abs_ids:=array_append(abs_ids,rid);
  ELSIF n=3 THEN
   INSERT INTO public.attendance_records(session_id,student_id,status,minutes_late,marked_by) VALUES(sid,st,'late',12,t);
  ELSE
   INSERT INTO public.attendance_records(session_id,student_id,status,marked_by) VALUES(sid,st,'present',t);
  END IF;
  UPDATE public.attendance_sessions SET status='closed' WHERE id=sid;
 END LOOP;
 PERFORM set_config('request.jwt.claim.sub',par::text,true);PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',par,'role','authenticated')::text,true);
 FOREACH rec IN ARRAY abs_ids LOOP
  INSERT INTO public.attendance_justifications(attendance_record_id,reason) VALUES(rec,'QA temporaire - annulation transactionnelle') RETURNING id INTO jid;
  jids:=array_append(jids,jid);
 END LOOP;
 PERFORM set_config('request.jwt.claim.sub',t::text,true);PERFORM set_config('request.jwt.claims',tc::text,true);
 v:=public.review_attendance_justification(jids[1],'approved','QA temporaire');
 IF v->>'status' IS DISTINCT FROM 'approved' THEN RAISE EXCEPTION 'QA_APPROVED';END IF;
 v:=public.review_attendance_justification(jids[2],'rejected','QA temporaire');
 IF v->>'status' IS DISTINCT FROM 'rejected' THEN RAISE EXCEPTION 'QA_REJECTED';END IF;
 v:=public.schoolnet_bulletin_v2_pilot_identity_attendance(a,p,c,st)->'attendance';
 IF v->>'state' IS DISTINCT FROM 'partial' OR v->>'observedSessions' IS DISTINCT FROM '5' OR v->>'present' IS DISTINCT FROM '1' OR v->>'justifiedAbsences' IS DISTINCT FROM '1' OR v->>'unjustifiedAbsences' IS DISTINCT FROM '1' OR v->>'pendingAbsences' IS DISTINCT FROM '1' OR v->>'late' IS DISTINCT FROM '1' OR v->>'lateMinutes' IS DISTINCT FROM '12' OR v->>'justifiedMinutes' IS DISTINCT FROM '60' OR v->>'unjustifiedMinutes' IS DISTINCT FROM '60' OR v->>'pendingMinutes' IS DISTINCT FROM '60' THEN RAISE EXCEPTION 'QA_REAL_AGGREGATE %',v;END IF;
 PERFORM set_config('request.jwt.claim.sub',u::text,true);PERFORM set_config('request.jwt.claims',uc::text,true);
 IF public.schoolnet_bulletin_v2_pilot_identity_attendance(a,p,c,st)->'attendance' IS DISTINCT FROM v THEN RAISE EXCEPTION 'QA_ADMIN_AGGREGATE';END IF;
 EXECUTE 'RESET ROLE';
 RAISE NOTICE 'B2.4 real V2 roll-call and justification linkage PASS';
END $qa$;
