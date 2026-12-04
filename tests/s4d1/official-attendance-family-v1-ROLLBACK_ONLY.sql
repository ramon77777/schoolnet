DO $qa$
DECLARE c uuid; a uuid; t uuid; co uuid; student uuid; parent_user uuid; sid uuid; rid uuid; jid uuid; v jsonb; n int; lc uuid; lt uuid; ls uuid; lsid uuid;
BEGIN
 SELECT cl.id,cl.school_id INTO STRICT c,a FROM public.classes cl JOIN public.schoolnet_schools s ON s.id=cl.school_id JOIN public.school_years y ON y.id=cl.school_year_id WHERE s.code='SCH-000001' AND s.name='Collège Test Code Auto' AND cl.name='6e A' AND cl.learning_context='school' AND y.name='2026-2027';
 SELECT m.user_id INTO STRICT t FROM public.schoolnet_school_memberships m WHERE m.school_id=a AND m.member_role='teacher' AND m.status='active' AND m.revoked_at IS NULL;
 SELECT l.course_id INTO STRICT co FROM schoolnet_private.school_course_links l JOIN public.academic_subjects s ON s.id=l.subject_id WHERE l.class_id=c AND l.teacher_id=t AND l.status='active' AND l.revoked_at IS NULL AND s.code='MATH';
 SELECT m.student_id INTO STRICT student FROM public.schoolnet_school_student_class_assignments m WHERE m.school_id=a AND m.class_id=c AND m.status='active' AND m.revoked_at IS NULL;
 SELECT l.parent_id INTO STRICT parent_user FROM public.parent_links l JOIN public.profiles p ON p.id=l.parent_id AND p.role::text='parent' WHERE l.student_id=student LIMIT 1;
 SELECT cl.id,ct.teacher_id INTO STRICT lc,lt FROM public.classes cl JOIN public.class_teachers ct ON ct.class_id=cl.id WHERE cl.learning_context<>'school' AND EXISTS(SELECT 1 FROM public.class_students cs WHERE cs.class_id=cl.id) LIMIT 1;
 IF has_table_privilege('authenticated','public.attendance_sessions','TRUNCATE') OR has_table_privilege('authenticated','public.attendance_records','TRUNCATE') OR has_table_privilege('authenticated','public.attendance_justifications','TRUNCATE') THEN RAISE EXCEPTION 'QA_TRUNCATE_GRANT'; END IF;
 PERFORM set_config('request.jwt.claim.sub',t::text,true);
 EXECUTE 'SET LOCAL ROLE authenticated';
 INSERT INTO public.attendance_sessions(class_id,course_id,teacher_id,session_date,starts_at,ends_at,status) VALUES(c,co,t,DATE '2026-12-01','10:00','11:00','open') RETURNING id INTO sid;
 BEGIN
  INSERT INTO public.attendance_sessions(class_id,course_id,teacher_id,session_date,starts_at,ends_at,status) VALUES(c,co,t,DATE '2026-12-01','11:00','12:00','open');
  RAISE EXCEPTION 'QA_DUPLICATE_OPEN_ALLOWED';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 INSERT INTO public.attendance_records(session_id,student_id,status,minutes_late,marked_by) VALUES(sid,student,'late',5,t) RETURNING id INTO rid;
 UPDATE public.attendance_sessions SET status='closed' WHERE id=sid;
 IF NOT EXISTS(SELECT 1 FROM public.attendance_records WHERE id=rid AND status='late' AND minutes_late=5) THEN RAISE EXCEPTION 'QA_LATE'; END IF;
 EXECUTE 'RESET ROLE';
 PERFORM set_config('request.jwt.claim.sub',parent_user::text,true);
 EXECUTE 'SET LOCAL ROLE authenticated';
 IF NOT EXISTS(SELECT 1 FROM public.attendance_records WHERE id=rid) THEN RAISE EXCEPTION 'QA_PARENT_READ'; END IF;
 INSERT INTO public.attendance_justifications(attendance_record_id,reason) VALUES(rid,'QA temporaire - annulation transactionnelle') RETURNING id INTO jid;
 EXECUTE 'RESET ROLE';
 PERFORM set_config('request.jwt.claim.sub',t::text,true);
 EXECUTE 'SET LOCAL ROLE authenticated';
 v:=public.review_attendance_justification(jid,'approved','QA temporaire');
 IF v->>'status' IS DISTINCT FROM 'approved' THEN RAISE EXCEPTION 'QA_REVIEW'; END IF;
 EXECUTE 'RESET ROLE';
 DELETE FROM public.parent_links WHERE parent_id=parent_user AND student_id=student;
 PERFORM set_config('request.jwt.claim.sub',parent_user::text,true);
 EXECUTE 'SET LOCAL ROLE authenticated';
 IF EXISTS(SELECT 1 FROM public.attendance_records WHERE id=rid) OR EXISTS(SELECT 1 FROM public.attendance_sessions WHERE id=sid) OR EXISTS(SELECT 1 FROM public.attendance_justifications WHERE id=jid) THEN RAISE EXCEPTION 'QA_REMOVED_PARENT_READ'; END IF;
 EXECUTE 'RESET ROLE';
 -- Verify V1 insertion, marks and closing through the original role policies.
 PERFORM set_config('request.jwt.claim.sub',lt::text,true);
 EXECUTE 'SET LOCAL ROLE authenticated';
 INSERT INTO public.attendance_sessions(class_id,teacher_id,session_date,starts_at,ends_at,status) VALUES(lc,lt,DATE '2026-12-01','22:13','22:14','open') RETURNING id INTO lsid;
 FOR ls IN SELECT student_id FROM public.class_students WHERE class_id=lc LOOP
  INSERT INTO public.attendance_records(session_id,student_id,status,marked_by) VALUES(lsid,ls,'present',lt);
 END LOOP;
 IF NOT EXISTS(SELECT 1 FROM public.attendance_records WHERE session_id=lsid) THEN RAISE EXCEPTION 'QA_V1_MARKS'; END IF;
 UPDATE public.attendance_sessions SET status='closed' WHERE id=lsid;
 GET DIAGNOSTICS n=ROW_COUNT;
 IF n<>1 THEN RAISE EXCEPTION 'QA_V1_CLOSE'; END IF;
 EXECUTE 'RESET ROLE';
END $qa$;
SELECT 'OFFICIAL_LATE_PARENT_REVIEW_AND_V1_REGRESSION_PASS' AS result;
ROLLBACK;
