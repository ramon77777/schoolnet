\set ON_ERROR_STOP on
CREATE FUNCTION public.qa_claim(n integer,s integer DEFAULT NULL) RETURNS text LANGUAGE sql AS $f$ SELECT set_config('request.jwt.claims',jsonb_build_object('sub',public.qa_id(n),'role','authenticated','session_id',public.qa_id(coalesce(s,n+10)))::text,false) $f$;
CREATE FUNCTION public.qa_assert(ok boolean,label text) RETURNS void LANGUAGE plpgsql AS $f$ BEGIN IF ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'FAIL: %',label; END IF; RAISE NOTICE 'PASS: %',label; END $f$;
CREATE FUNCTION public.qa_denied(q text,expected text,msg text DEFAULT NULL) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE d text;
BEGIN BEGIN EXECUTE q; EXCEPTION WHEN OTHERS THEN IF SQLSTATE=expected AND (msg IS NULL OR SQLERRM=msg) THEN
 GET STACKED DIAGNOSTICS d=PG_EXCEPTION_DETAIL;
 IF msg IS NOT NULL AND coalesce(d,'')<>'' THEN RAISE EXCEPTION 'unsafe detail'; END IF;
 RETURN; END IF; RAISE; END; RAISE EXCEPTION 'unexpected success'; END $f$;
SELECT public.qa_assert((SELECT bool_and(to_jsonb(t)-'school_id'-'school_course_link_id'-'teacher_assignment_id'-'row_version'=b.row_value) FROM public.timetable_slots t JOIN public.qa_slot_baseline b USING(id)),'legacy rows unchanged');
SELECT public.qa_assert((SELECT count(*)=3 FROM pg_constraint WHERE conrelid='public.timetable_slots'::regclass AND contype='x'),'three original exclusions');
SELECT public.qa_assert(NOT has_table_privilege('authenticated','schoolnet_private.s4e1_slot_events','SELECT,INSERT,UPDATE,DELETE,TRUNCATE'),'private journal closed');
SELECT public.qa_assert(NOT has_function_privilege('authenticated','schoolnet_private.s4e1_slot_source(uuid,uuid,uuid)','EXECUTE'),'source helper closed');
SELECT public.qa_assert(NOT has_function_privilege('anon','public.schoolnet_school_slot_catalog(uuid,uuid,uuid,integer)','EXECUTE'),'anon closed');
SELECT public.qa_claim(2);
SET ROLE authenticated;
SELECT public.schoolnet_school_room_create(public.qa_id(101),'Salle A',45,NULL) AS ra \gset
SELECT set_config('qa.ra',:'ra'::jsonb->>'id',false);
SELECT public.qa_assert(jsonb_array_length(public.schoolnet_school_slot_options(public.qa_id(101),public.qa_id(201))->'items')=2,'A official choices');
SELECT public.qa_denied($q$SELECT public.schoolnet_school_slot_options(public.qa_id(102),public.qa_id(201))$q$,'42501');
SELECT public.qa_denied($q$SELECT public.schoolnet_school_slot_create(public.qa_id(101),public.qa_id(201),public.qa_id(902),2,'08:00','10:00')$q$,'42501','E1_SLOT_SOURCE_UNAVAILABLE');
SELECT public.qa_denied($q$SELECT public.schoolnet_school_slot_create(public.qa_id(101),public.qa_id(201),public.qa_id(901),0,'08:00','10:00')$q$,'22023');
SELECT public.qa_denied($q$SELECT public.schoolnet_school_slot_create(public.qa_id(101),public.qa_id(201),public.qa_id(901),2,'10:00','08:00')$q$,'22023');
SELECT public.qa_denied($q$SELECT public.schoolnet_school_slot_create(public.qa_id(101),public.qa_id(201),public.qa_id(901),1,'09:00','11:00')$q$,'23P01','E1_SLOT_TEACHER_BUSY');
SELECT public.schoolnet_school_slot_create(public.qa_id(101),public.qa_id(201),public.qa_id(901),2,'08:00','10:00',current_setting('qa.ra')::uuid,'note interne') AS sa \gset
SELECT set_config('qa.sa',:'sa'::jsonb->>'id',false);
SELECT public.qa_assert(:'sa'::jsonb->>'teacherId'=public.qa_id(4)::text AND :'sa'::jsonb->>'classId'=public.qa_id(302)::text AND (:'sa'::jsonb->>'version')::int=1,'derived teacher/class from official source');
SELECT public.qa_assert((SELECT count(*)=0 FROM public.timetable_slots),'school admin raw slots hidden');
SELECT public.qa_denied($q$SELECT public.schoolnet_school_room_set_active(public.qa_id(101),current_setting('qa.ra')::uuid,1,false)$q$,'23514','E1_ROOM_IN_USE');
SELECT public.qa_assert(jsonb_array_length(public.schoolnet_school_slot_catalog(public.qa_id(101),public.qa_id(201))->'items')=1,'A catalogue');
SELECT public.qa_denied($q$INSERT INTO public.timetable_slots(school_id,school_year_id,class_id,course_id,teacher_id,school_course_link_id,teacher_assignment_id,day_of_week,starts_at,ends_at,row_version) VALUES(public.qa_id(101),public.qa_id(201),public.qa_id(302),public.qa_id(402),public.qa_id(4),public.qa_id(901),public.qa_id(801),3,'08:00','10:00',1)$q$,'42501');
RESET ROLE;
SELECT public.qa_claim(3);
SET ROLE authenticated;
SELECT public.schoolnet_school_room_create(public.qa_id(102),'Salle A',50,NULL) AS rb \gset
SELECT set_config('qa.rb',:'rb'::jsonb->>'id',false);
SELECT public.schoolnet_school_slot_create(public.qa_id(102),public.qa_id(201),public.qa_id(902),2,'08:00','10:00',current_setting('qa.rb')::uuid) AS sb \gset
SELECT public.qa_assert(:'sb'::jsonb->>'teacherId'=public.qa_id(7)::text,'same time B independent teacher');
SELECT public.qa_denied($q$SELECT public.schoolnet_school_slot_create(public.qa_id(102),public.qa_id(201),public.qa_id(903),2,'09:00','11:00',current_setting('qa.ra')::uuid)$q$,'42501','E1_SLOT_ROOM_UNAVAILABLE');
SELECT public.qa_denied($q$SELECT public.schoolnet_school_slot_create(public.qa_id(102),public.qa_id(201),public.qa_id(903),2,'09:00','11:00')$q$,'23P01');
SELECT public.qa_denied($q$SELECT public.schoolnet_school_slot_set_active(public.qa_id(102),public.qa_id(201),current_setting('qa.sa')::uuid,1,false)$q$,'42501','E1_SLOT_UNAVAILABLE');
SELECT public.qa_assert(jsonb_array_length(public.schoolnet_school_slot_catalog(public.qa_id(102),public.qa_id(201))->'items')=1,'B catalogue isolated');
RESET ROLE;
SELECT public.qa_claim(2);
SET ROLE authenticated;
SELECT public.schoolnet_school_slot_update(public.qa_id(101),public.qa_id(201),current_setting('qa.sa')::uuid,1,public.qa_id(901),2,'10:00','12:00',current_setting('qa.ra')::uuid,'note modifiée') AS ua \gset
SELECT public.qa_assert((:'ua'::jsonb->>'version')::int=2,'update optimistic version');
SELECT public.qa_denied($q$SELECT public.schoolnet_school_slot_set_active(public.qa_id(101),public.qa_id(201),current_setting('qa.sa')::uuid,1,false)$q$,'40001','E1_SLOT_STALE_VERSION');
SELECT public.schoolnet_school_slot_update(public.qa_id(101),public.qa_id(201),current_setting('qa.sa')::uuid,2,public.qa_id(901),2,'10:00','12:00',current_setting('qa.ra')::uuid,'note modifiée') AS same \gset
SELECT public.qa_assert((:'same'::jsonb->>'version')::int=2,'no-op keeps version');
SELECT public.schoolnet_school_slot_create(public.qa_id(101),public.qa_id(201),public.qa_id(904),2,'12:00','13:00') AS adjacent \gset
SELECT public.qa_assert((:'adjacent'::jsonb->>'version')::int=1,'adjacent time and optional room');
RESET ROLE;
UPDATE public.schoolnet_school_teacher_subject_assignments SET status='revoked',revoked_at=now() WHERE id=public.qa_id(801);
SET ROLE authenticated;
SELECT public.qa_assert(jsonb_array_length(public.schoolnet_school_slot_options(public.qa_id(101),public.qa_id(201))->'items')=1,'revoked assignment absent from options');
SELECT public.qa_denied($q$SELECT public.schoolnet_school_slot_create(public.qa_id(101),public.qa_id(201),public.qa_id(901),3,'08:00','10:00')$q$,'42501','E1_SLOT_SOURCE_UNAVAILABLE');
SELECT public.schoolnet_school_slot_set_active(public.qa_id(101),public.qa_id(201),current_setting('qa.sa')::uuid,2,false) AS da \gset
SELECT public.qa_assert(NOT (:'da'::jsonb->>'isActive')::boolean,'stale reservation may be released');
SELECT public.qa_denied($q$SELECT public.schoolnet_school_slot_set_active(public.qa_id(101),public.qa_id(201),current_setting('qa.sa')::uuid,3,true)$q$,'42501','E1_SLOT_SOURCE_UNAVAILABLE');
SELECT public.schoolnet_school_room_set_active(public.qa_id(101),current_setting('qa.ra')::uuid,1,false) AS roomoff \gset
SELECT public.qa_assert(NOT (:'roomoff'::jsonb->>'isActive')::boolean,'released room can be archived');
RESET ROLE;
UPDATE public.schoolnet_school_teacher_subject_assignments SET status='active',revoked_at=NULL WHERE id=public.qa_id(801);
SET ROLE authenticated;
SELECT public.qa_denied($q$SELECT public.schoolnet_school_slot_set_active(public.qa_id(101),public.qa_id(201),current_setting('qa.sa')::uuid,3,true)$q$,'42501','E1_SLOT_ROOM_UNAVAILABLE');
SELECT public.schoolnet_school_room_set_active(public.qa_id(101),current_setting('qa.ra')::uuid,2,true) AS roomon \gset
SELECT public.schoolnet_school_slot_set_active(public.qa_id(101),public.qa_id(201),current_setting('qa.sa')::uuid,3,true) AS re \gset
SELECT public.qa_assert((:'re'::jsonb->>'isActive')::boolean AND (:'re'::jsonb->>'version')::int=4,'reactivate only after sources and room valid');
RESET ROLE;
SELECT public.qa_assert((SELECT array_agg(action ORDER BY version)=ARRAY['created','updated','deactivated','reactivated'] FROM schoolnet_private.s4e1_slot_events WHERE slot_id=current_setting('qa.sa')::uuid),'journal exact lifecycle');
SELECT public.qa_assert((SELECT count(*)=0 FROM public.notifications),'no V2 legacy notifications');
SELECT public.qa_denied($q$DELETE FROM schoolnet_private.s4e1_slot_events$q$,'23514');
SELECT public.qa_denied($q$TRUNCATE schoolnet_private.s4e1_slot_events$q$,'23514');
SELECT public.qa_denied($q$DELETE FROM public.timetable_slots WHERE id=current_setting('qa.sa')::uuid$q$,'23514');
SELECT public.qa_claim(1);
SET ROLE authenticated;
SELECT public.qa_assert((SELECT count(*)=1 FROM public.timetable_slots),'global admin sees only V1');
SELECT public.qa_denied($q$SELECT public.schoolnet_school_slot_catalog(public.qa_id(101),public.qa_id(201))$q$,'42501');
SELECT public.qa_assert((SELECT count(*)=0 FROM public.get_timetable_teacher_directory(ARRAY[public.qa_id(7)])),'V2 teacher absent from V1 directory');
SELECT public.qa_denied($q$UPDATE public.timetable_slots SET school_id=public.qa_id(101) WHERE id=public.qa_id(601)$q$,'23514');
SELECT public.qa_denied($q$UPDATE public.timetable_slots SET room_id=current_setting('qa.ra')::uuid WHERE id=public.qa_id(601)$q$,'42501');
INSERT INTO public.timetable_slots(id,school_year_id,class_id,course_id,teacher_id,day_of_week,starts_at,ends_at) VALUES(public.qa_id(602),public.qa_id(201),public.qa_id(301),public.qa_id(401),public.qa_id(4),5,'14:00','15:00') RETURNING id AS legacy_inserted \gset
SELECT public.qa_assert(:'legacy_inserted'::uuid=public.qa_id(602),'legacy INSERT RETURNING under RLS');
UPDATE public.timetable_slots SET ends_at='15:30' WHERE id=public.qa_id(602) RETURNING ends_at AS legacy_edited \gset
SELECT public.qa_assert(:'legacy_edited'::time='15:30'::time,'legacy UPDATE RETURNING under RLS');
DELETE FROM public.timetable_slots WHERE id=public.qa_id(602) RETURNING id AS legacy_deleted \gset
SELECT public.qa_assert(:'legacy_deleted'::uuid=public.qa_id(602),'legacy DELETE RETURNING under RLS');
UPDATE public.timetable_slots SET ends_at='09:30' WHERE id=public.qa_id(601);
RESET ROLE;
SELECT public.qa_assert((SELECT count(*)=2 FROM public.notifications WHERE related_id=public.qa_id(601)),'historical notification reaches teacher and student');
SELECT public.qa_claim(4);
SET ROLE authenticated;
SELECT public.qa_assert((SELECT count(*)=1 FROM public.timetable_slots),'teacher sees V1 only before E.1.6');
SELECT public.qa_denied($q$SELECT public.schoolnet_school_slot_catalog(public.qa_id(101),public.qa_id(201))$q$,'42501');
RESET ROLE;
SELECT public.qa_claim(5);
SET ROLE authenticated;
SELECT public.qa_assert((SELECT count(*)=1 FROM public.timetable_slots),'student legacy preserved');
SELECT public.qa_denied($q$SELECT public.schoolnet_school_slot_options(public.qa_id(101),public.qa_id(201))$q$,'42501');
RESET ROLE;
SELECT public.qa_claim(6);
SET ROLE authenticated;
SELECT public.qa_assert((SELECT count(*)=1 FROM public.timetable_slots),'parent legacy preserved');
SELECT public.qa_denied($q$SELECT public.schoolnet_school_slot_catalog(public.qa_id(101),public.qa_id(201))$q$,'42501');
RESET ROLE;
SELECT public.qa_claim(2);
UPDATE auth.sessions SET not_after=now()-interval '1 day' WHERE id=public.qa_id(12);
SET ROLE authenticated;
SELECT public.qa_denied($q$SELECT public.schoolnet_school_slot_catalog(public.qa_id(101),public.qa_id(201))$q$,'42501');
RESET ROLE;
UPDATE auth.sessions SET not_after=NULL WHERE id=public.qa_id(12);
UPDATE public.schoolnet_school_memberships SET status='revoked',revoked_at=now() WHERE user_id=public.qa_id(2);
SET ROLE authenticated;
SELECT public.qa_denied($q$SELECT public.schoolnet_school_slot_options(public.qa_id(101),public.qa_id(201))$q$,'42501');
RESET ROLE;
SELECT 'S4E1_SLOTS_A_B_PASS';
