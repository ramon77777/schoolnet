\set ON_ERROR_STOP on
BEGIN;
SELECT qa.ok((SELECT count(*)=0 FROM public.notifications),'no historical backfill');
SELECT qa.ok(NOT has_function_privilege('anon','public.schoolnet_family_attendance_labels(uuid[])','EXECUTE')
 AND NOT has_function_privilege('anon','schoolnet_private.s4d1_family_attendance_labels(uuid[])','EXECUTE')
 AND NOT has_function_privilege('authenticated','schoolnet_private.s4d1_notify_justification()','EXECUTE')
 AND NOT has_table_privilege('authenticated','public.notifications','INSERT')
 AND NOT has_table_privilege('authenticated','public.courses','SELECT'),'no broad table grants or anonymous reads');
SET LOCAL ROLE authenticated;
SELECT qa.actor('p');
DO $$
DECLARE x jsonb;
BEGIN
 x:=public.schoolnet_family_attendance_labels(ARRAY[qa.id('r-one'),qa.id('r-one'),qa.id('not-mine'),qa.id('r-open'),qa.id('r-legacy'),qa.id('unknown')]);
 PERFORM qa.ok(x->'classes'=jsonb_build_array(jsonb_build_object('studentId',qa.id('s'),'className','6e A')),'current class only');
 PERFORM qa.ok(x->'records'=jsonb_build_array(jsonb_build_object('recordId',qa.id('r-one'),'className','6e A','courseTitle','Français – 6e A')),'exact closed row; shared session, legacy, open and unknown excluded');
 PERFORM qa.ok(public.schoolnet_family_attendance_labels(ARRAY[qa.id('r-mismatch')])#>'{records,0,courseTitle}'='null'::jsonb,'foreign course never resolved');
 PERFORM qa.ok(public.schoolnet_family_attendance_labels(ARRAY[qa.id('r-old')])#>>'{records,0,className}'='Ancienne','history independent from current class');
 BEGIN
  PERFORM public.schoolnet_family_attendance_labels(array_fill(qa.id('r-one'),ARRAY[201]));
  RAISE EXCEPTION 'Oversize allowed';
 EXCEPTION WHEN invalid_parameter_value THEN RAISE NOTICE 'PASS bounded batch'; END;
END $$;
SELECT qa.actor('s');
SELECT qa.ok(jsonb_array_length(public.schoolnet_family_attendance_labels(ARRAY[qa.id('r-one'),qa.id('not-mine')])->'records')=1,'learner own row only');
SELECT qa.actor('stranger');
SELECT qa.ok(public.schoolnet_family_attendance_labels(ARRAY[qa.id('r-one')])='{"classes":[],"records":[]}'::jsonb,'another family cannot enumerate records');
DO $$
DECLARE who text;
BEGIN
 FOREACH who IN ARRAY ARRAY['other','admin',NULL::text] LOOP
   PERFORM qa.actor(who);
   BEGIN
    PERFORM public.schoolnet_family_attendance_labels('{}'::uuid[]);
    RAISE EXCEPTION 'unexpected authorization';
   EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE 'PASS family authorization %',who; END;
 END LOOP;
END $$;
SELECT qa.actor('p');
INSERT INTO public.attendance_justifications(id,attendance_record_id,submitted_by,reason,status)
 VALUES (qa.id('j1'),qa.id('r-one'),qa.id('p'),'PRIVATE_REASON','pending');
UPDATE public.attendance_justifications SET status='pending',reason='PRIVATE_REASON_EDITED' WHERE id=qa.id('j1');
SELECT qa.ok((SELECT count(*)=0 FROM public.notifications),'no self alert; teacher alert hidden from parent');
SELECT qa.actor('teacher');
SELECT qa.ok((SELECT count(*)=1 AND bool_and(user_id=qa.id('teacher') AND related_id=qa.id('j1')
 AND event_key='attendance:justification:submitted' AND action_url='/app/teacher/attendance' AND NOT is_read) FROM public.notifications),'exactly one teacher alert after deposit and edit');
UPDATE public.attendance_justifications SET status='approved',review_note='PRIVATE_DECISION' WHERE id=qa.id('j1');
SELECT qa.actor('p');
SELECT qa.ok((SELECT count(*)=1 AND bool_and(related_id=qa.id('j1') AND title='Justificatif accepté'
 AND action_url='/app/parent/attendance' AND event_key='attendance:justification:reviewed' AND NOT is_read) FROM public.notifications),'approved only to submitter');
SELECT qa.actor('p2');
SELECT qa.ok((SELECT count(*)=0 FROM public.notifications),'no alert to co-parent');
SELECT qa.actor('p');
INSERT INTO public.attendance_justifications(id,attendance_record_id,submitted_by,reason,status)
 VALUES (qa.id('j2'),qa.id('r-two'),qa.id('p'),'PRIVATE_REASON','pending');
SELECT qa.actor('teacher');
UPDATE public.attendance_justifications SET status='rejected' WHERE id=qa.id('j2');
SELECT qa.actor('p');
SELECT qa.ok((SELECT count(*)=1 FROM public.notifications WHERE title='Justificatif rejeté' AND related_id=qa.id('j2')),'rejected absence to submitter');
SAVEPOINT isolation;
INSERT INTO public.attendance_justifications(id,attendance_record_id,submitted_by,reason,status)
 VALUES (qa.id('j3'),qa.id('r-three'),qa.id('p'),'PRIVATE_REASON','pending');
RESET ROLE;
DELETE FROM public.parent_links WHERE parent_id=qa.id('p');
SET LOCAL ROLE authenticated;
SELECT qa.ok(public.schoolnet_family_attendance_labels(ARRAY[qa.id('r-one')])='{"classes":[],"records":[]}'::jsonb,'revoked parent link takes immediate effect');
SELECT qa.actor('teacher');
UPDATE public.attendance_justifications SET status='approved' WHERE id=qa.id('j3');
RESET ROLE;
SELECT qa.ok((SELECT status='approved' FROM public.attendance_justifications WHERE id=qa.id('j3'))
 AND (SELECT count(*)=1 FROM public.notifications WHERE related_id=qa.id('j3')),'no decision alert after unlink');
ROLLBACK TO isolation;
RESET ROLE;
SELECT qa.ok((SELECT count(*)=4 FROM public.notifications),'notifications roll back with transaction');
UPDATE public.schoolnet_school_teacher_subject_assignments SET revoked_at=now();
SET LOCAL ROLE authenticated;
SELECT qa.actor('p');
INSERT INTO public.attendance_justifications(id,attendance_record_id,submitted_by,reason,status)
 VALUES (qa.id('j4'),qa.id('r-four'),qa.id('p'),'PRIVATE_REASON','pending'),
        (qa.id('j5'),qa.id('r-legacy'),qa.id('p'),'PRIVATE_REASON','pending');
RESET ROLE;
SELECT qa.ok((SELECT count(*)=4 FROM public.notifications),'no revoked teacher or legacy alerts');
SELECT qa.ok(NOT EXISTS(SELECT FROM public.notifications WHERE title||body||action_url LIKE '%PRIVATE%' OR action_url LIKE '%?%'),'no private notes or user data in links');
UPDATE schoolnet_private.school_course_links SET revoked_at=now();
UPDATE public.schoolnet_school_student_class_assignments SET revoked_at=now();
SET LOCAL ROLE authenticated;
SELECT qa.actor('p');
SELECT qa.ok(public.schoolnet_family_attendance_labels(ARRAY[qa.id('r-one')])->'classes'='[]'::jsonb
 AND public.schoolnet_family_attendance_labels(ARRAY[qa.id('r-one')])#>'{records,0,courseTitle}'='null'::jsonb,'revoked current assignment and course are not exposed');
ROLLBACK;
\echo S4D1_FAMILY_PG17_PASS
