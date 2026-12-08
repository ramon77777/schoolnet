-- Claims and SQL role switches are confined to this disposable fixture.
\set ON_ERROR_STOP on
CREATE FUNCTION public.qa_claim(n integer,s integer DEFAULT NULL) RETURNS text LANGUAGE sql AS $f$
 SELECT set_config('request.jwt.claims',jsonb_build_object('sub',public.qa_id(n),'role','authenticated','session_id',public.qa_id(coalesce(s,n+10)))::text,false)
$f$;
CREATE FUNCTION public.qa_assert(ok boolean,label text) RETURNS void LANGUAGE plpgsql AS $f$
 BEGIN IF ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'FAIL: %',label; END IF; RAISE NOTICE 'PASS: %',label; END $f$;
CREATE FUNCTION public.qa_denied(q text,expected text) RETURNS void LANGUAGE plpgsql AS $f$
 BEGIN BEGIN EXECUTE q; EXCEPTION WHEN OTHERS THEN IF SQLSTATE=expected THEN RETURN; END IF; RAISE; END; RAISE EXCEPTION 'unexpected success'; END $f$;
SELECT public.qa_assert((SELECT bool_and(to_jsonb(r)-'school_id'-'row_version'=b.row_value) FROM public.rooms r JOIN public.qa_legacy_baseline b USING(id)),'legacy rooms unchanged');
SELECT public.qa_assert((SELECT bool_and(to_jsonb(t)=b.row_value) FROM public.timetable_slots t JOIN public.qa_slot_baseline b USING(id)),'legacy slots unchanged');
SELECT public.qa_assert((SELECT count(*)=3 FROM pg_constraint WHERE conrelid='public.timetable_slots'::regclass AND contype='x'),'3 exclusions intact');
SELECT public.qa_assert((SELECT relrowsecurity FROM pg_class WHERE oid='schoolnet_private.s4e1_room_events'::regclass),'private journal RLS');
SELECT public.qa_assert(NOT has_function_privilege('anon','public.schoolnet_school_room_create(uuid,text,integer,text)','EXECUTE') AND NOT has_function_privilege('service_role','public.schoolnet_school_room_create(uuid,text,integer,text)','EXECUTE'),'no anon or service API');
SELECT public.qa_assert(NOT has_table_privilege('authenticated','schoolnet_private.s4e1_room_events','SELECT,INSERT,UPDATE,DELETE,TRUNCATE'),'no journal access');
SELECT public.qa_assert(NOT has_function_privilege('authenticated','schoolnet_private.s4e1_room_require_admin(uuid)','EXECUTE'),'internal helper closed');
SELECT public.qa_claim(2);
SET ROLE authenticated;
SELECT public.qa_assert((SELECT count(*)=0 FROM public.rooms),'A raw rooms hidden');
SELECT public.qa_assert(jsonb_array_length(public.schoolnet_school_room_catalog(public.qa_id(101))->'items')=0,'A initial empty');
SELECT public.schoolnet_school_room_create(public.qa_id(101),' Salle 01 ',45,'notes A') AS a \gset
SELECT public.qa_assert((:'a'::jsonb->>'code')~'^SAL-[0-9]{6,}$' AND (:'a'::jsonb->>'version')::int=1,'auto code and version');
SELECT public.qa_denied($q$SELECT public.schoolnet_school_room_create(public.qa_id(101),'salle 01',20,NULL)$q$,'23505');
SELECT public.qa_denied($q$SELECT public.schoolnet_school_room_create(public.qa_id(101),'Invalide',0,NULL)$q$,'22023');
SELECT public.qa_denied($q$SELECT public.schoolnet_school_room_create(public.qa_id(102),'Intrusion',30,NULL)$q$,'42501');
SELECT public.qa_denied($q$SELECT public.schoolnet_school_room_catalog(public.qa_id(102))$q$,'42501');
SELECT public.qa_denied($q$SELECT public.schoolnet_school_room_catalog(public.qa_id(101),NULL,101)$q$,'22023');
SELECT public.qa_denied($q$INSERT INTO public.rooms(name,school_id,row_version) VALUES('direct',public.qa_id(101),1)$q$,'42501');
SELECT public.schoolnet_school_room_create(public.qa_id(101),'Salle 02',NULL,NULL) AS a2 \gset
SELECT public.schoolnet_school_room_catalog(public.qa_id(101),NULL,1) AS page \gset
SELECT public.qa_assert(jsonb_array_length(:'page'::jsonb->'items')=1 AND :'page'::jsonb->>'nextCursor' IS NOT NULL,'bounded pagination');
SELECT public.qa_assert(jsonb_array_length(public.schoolnet_school_room_catalog(public.qa_id(101),(:'page'::jsonb->>'nextCursor')::uuid,1)->'items')=1,'next page');
RESET ROLE;
SELECT public.qa_claim(3);
SET ROLE authenticated;
SELECT public.schoolnet_school_room_create(public.qa_id(102),'Salle 01',50,'notes B') AS b \gset
SELECT public.qa_assert(:'b'::jsonb->>'code'<>:'a'::jsonb->>'code','same name across schools, different codes');
SELECT public.qa_assert(jsonb_array_length(public.schoolnet_school_room_catalog(public.qa_id(102))->'items')=1,'B scope');
SELECT set_config('qa.a_room',:'a'::jsonb->>'id',false);
SELECT public.qa_denied($q$SELECT public.schoolnet_school_room_update(public.qa_id(102),current_setting('qa.a_room')::uuid,1,'cross',20,NULL)$q$,'42501');
RESET ROLE;
SELECT public.qa_claim(2);
SET ROLE authenticated;
SELECT public.schoolnet_school_room_update(public.qa_id(101),(:'a'::jsonb->>'id')::uuid,1,'Salle 01 rénovée',46,'notes A') AS upd \gset
SELECT public.qa_assert((:'upd'::jsonb->>'version')::int=2 AND :'upd'::jsonb->>'code'=:'a'::jsonb->>'code','updated, immutable code');
SELECT public.qa_denied($q$SELECT public.schoolnet_school_room_update(public.qa_id(101),current_setting('qa.a_room')::uuid,1,'stale',20,NULL)$q$,'40001');
SELECT public.schoolnet_school_room_update(public.qa_id(101),(:'a'::jsonb->>'id')::uuid,2,'Salle 01 rénovée',46,'notes A') AS noop \gset
SELECT public.qa_assert((:'noop'::jsonb->>'version')::int=2,'no-op version unchanged');
SELECT public.schoolnet_school_room_set_active(public.qa_id(101),(:'a'::jsonb->>'id')::uuid,2,false) AS off \gset
SELECT public.qa_assert(NOT (:'off'::jsonb->>'isActive')::boolean AND (:'off'::jsonb->>'version')::int=3,'archive');
SELECT public.schoolnet_school_room_set_active(public.qa_id(101),(:'a'::jsonb->>'id')::uuid,3,true) AS on \gset
SELECT public.qa_assert((:'on'::jsonb->>'isActive')::boolean AND (:'on'::jsonb->>'version')::int=4,'reactivate');
RESET ROLE;
SELECT public.qa_assert((SELECT array_agg(action ORDER BY version)=ARRAY['created','updated','deactivated','reactivated'] FROM schoolnet_private.s4e1_room_events WHERE room_id=current_setting('qa.a_room')::uuid),'append-only lifecycle, no-op not logged');
SELECT public.qa_denied($q$UPDATE schoolnet_private.s4e1_room_events SET action='updated'$q$,'23514');
SELECT public.qa_denied($q$DELETE FROM schoolnet_private.s4e1_room_events$q$,'23514');
SELECT public.qa_denied($q$TRUNCATE schoolnet_private.s4e1_room_events$q$,'23514');
SELECT public.qa_denied($q$UPDATE public.rooms SET school_id=public.qa_id(102),row_version=row_version+1 WHERE id=current_setting('qa.a_room')::uuid$q$,'23514');
SELECT public.qa_denied($q$DELETE FROM public.rooms WHERE id=current_setting('qa.a_room')::uuid$q$,'23514');
SELECT public.qa_claim(1);
SET ROLE authenticated;
SELECT public.qa_assert((SELECT count(*)=2 FROM public.rooms),'global admin sees V1 only');
SELECT public.qa_denied($q$SELECT public.schoolnet_school_room_catalog(public.qa_id(101))$q$,'42501');
SELECT public.qa_denied($q$UPDATE public.rooms SET school_id=public.qa_id(101),row_version=1 WHERE id=public.qa_id(501)$q$,'23514');
SELECT public.qa_denied($q$UPDATE public.timetable_slots SET room_id=current_setting('qa.a_room')::uuid WHERE id=public.qa_id(601)$q$,'42501');
SELECT public.qa_denied($q$INSERT INTO public.timetable_slots(school_year_id,class_id,course_id,teacher_id,day_of_week,starts_at,ends_at) VALUES(public.qa_id(201),public.qa_id(302),public.qa_id(402),public.qa_id(4),2,'08:00','10:00')$q$,'42501');
UPDATE public.rooms SET capacity=31 WHERE id=public.qa_id(501);
SELECT public.qa_assert((SELECT capacity=31 AND code='LAB-01' FROM public.rooms WHERE id=public.qa_id(501)),'legacy update still works');
SELECT public.qa_denied($q$UPDATE public.rooms SET code='MANUAL' WHERE id=public.qa_id(501)$q$,'23514');
UPDATE public.timetable_slots SET notes='legacy edit' WHERE id=public.qa_id(601);
SELECT public.qa_assert((SELECT notes='legacy edit' FROM public.timetable_slots WHERE id=public.qa_id(601)),'legacy timetable update');
RESET ROLE;
SELECT public.qa_claim(4);
SET ROLE authenticated;
SELECT public.qa_assert((SELECT count(*)=2 FROM public.rooms),'teacher raw legacy only');
SELECT public.qa_denied($q$SELECT public.schoolnet_school_room_catalog(public.qa_id(101))$q$,'42501');
RESET ROLE;
SELECT public.qa_claim(5);
SET ROLE authenticated;
SELECT public.qa_assert((SELECT count(*)=2 FROM public.rooms),'student raw legacy only');
SELECT public.qa_denied($q$SELECT public.schoolnet_school_room_create(public.qa_id(101),'No',NULL,NULL)$q$,'42501');
RESET ROLE;
SELECT public.qa_claim(6);
SET ROLE authenticated;
SELECT public.qa_assert((SELECT count(*)=2 FROM public.rooms),'parent raw legacy only');
SELECT public.qa_denied($q$SELECT public.schoolnet_school_room_catalog(public.qa_id(101))$q$,'42501');
RESET ROLE;
SELECT public.qa_claim(2,13);
SET ROLE authenticated;
SELECT public.qa_denied($q$SELECT public.schoolnet_school_room_catalog(public.qa_id(101))$q$,'42501');
RESET ROLE;
SELECT public.qa_claim(2);
UPDATE public.schoolnet_school_memberships SET status='revoked',revoked_at=now() WHERE user_id=public.qa_id(2);
SET ROLE authenticated;
SELECT public.qa_denied($q$SELECT public.schoolnet_school_room_catalog(public.qa_id(101))$q$,'42501');
RESET ROLE;
UPDATE public.schoolnet_school_memberships SET status='active',revoked_at=NULL WHERE user_id=public.qa_id(2);
UPDATE public.schoolnet_schools SET status='suspended' WHERE id=public.qa_id(101);
SET ROLE authenticated;
SELECT public.qa_denied($q$SELECT public.schoolnet_school_room_catalog(public.qa_id(101))$q$,'42501');
RESET ROLE;
UPDATE public.schoolnet_schools SET status='active' WHERE id=public.qa_id(101);
UPDATE auth.users SET banned_until=now()+interval '1 day' WHERE id=public.qa_id(2);
SET ROLE authenticated;
SELECT public.qa_denied($q$SELECT public.schoolnet_school_room_catalog(public.qa_id(101))$q$,'42501');
RESET ROLE;
UPDATE auth.users SET banned_until=NULL WHERE id=public.qa_id(2);
UPDATE auth.sessions SET not_after=now()-interval '1 day' WHERE id=public.qa_id(12);
SET ROLE authenticated;
SELECT public.qa_denied($q$SELECT public.schoolnet_school_room_catalog(public.qa_id(101))$q$,'42501');
RESET ROLE;
DELETE FROM auth.sessions WHERE id=public.qa_id(12);
SET ROLE authenticated;
SELECT public.qa_denied($q$SELECT public.schoolnet_school_room_catalog(public.qa_id(101))$q$,'42501');
RESET ROLE;
SELECT 'S4E1_ROOMS_A_B_PASS';
