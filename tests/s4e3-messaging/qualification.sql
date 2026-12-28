-- Run in disconnected PostgreSQL only. All fixture actions rolled back.
BEGIN;
SET LOCAL ROLE authenticated;
SELECT fixture_login(101);
SELECT fixture_assert((SELECT count(*) FROM schoolnet_school_chat_contacts())=3,'teacher A sees only student A, parent A, admin A (two subjects deduped)');
SELECT fixture_assert(NOT EXISTS(SELECT 1 FROM schoolnet_school_chat_contacts() WHERE id IN(fixture_id(105),fixture_id(106),fixture_id(107),fixture_id(108),fixture_id(111))),'school B and disabled student excluded');
SELECT fixture_assert((SELECT count(*) FROM schoolnet_school_chat_contacts(NULL,'School A',1))=1,'bounded contact listing');
SELECT fixture_assert((SELECT count(*) FROM schoolnet_school_chat_contacts((SELECT scope_key FROM schoolnet_school_chat_contacts(NULL,'School A',1)),'School A',100))=2,'keyset pagination');
SELECT fixture_assert((SELECT count(*) FROM schoolnet_school_chat_contacts(NULL,'School B',100))=0,'server search does not extend scope');
SELECT fixture_assert((SELECT count(*) FROM chat_message_list(fixture_id(401)))=1,'historical V1 intact');
SELECT fixture_assert((SELECT count(*) FROM chat_conversation_list() WHERE conversation_type='direct')=1,'historical list intact');
SELECT fixture_assert(chat_get_or_create_direct_conversation(fixture_id(105))=fixture_id(401),'legacy pair not rekeyed');
INSERT INTO public.chat_messages(conversation_id,sender_id,body) VALUES(fixture_id(401),fixture_id(101),'V1 raw send remains functional');
SELECT set_config('fixture.scope_student',(SELECT scope_key FROM schoolnet_school_chat_contacts() WHERE id=fixture_id(102)),true);
SELECT set_config('fixture.scope_parent',(SELECT scope_key FROM schoolnet_school_chat_contacts() WHERE id=fixture_id(103)),true);
DO $$ BEGIN
 BEGIN PERFORM schoolnet_school_chat_open(current_setting('fixture.scope_student'),fixture_id(106)); RAISE EXCEPTION 'cross-school open succeeded'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
SELECT set_config('fixture.conv_student',schoolnet_school_chat_open(current_setting('fixture.scope_student'),fixture_id(102))::text,true);
SELECT set_config('fixture.conv_parent',schoolnet_school_chat_open(current_setting('fixture.scope_parent'),fixture_id(103))::text,true);
SELECT fixture_assert(schoolnet_school_chat_open(current_setting('fixture.scope_student'),fixture_id(102))=current_setting('fixture.conv_student')::uuid,'open idempotent');
SELECT fixture_assert((SELECT count(*) FROM chat_conversation_list() WHERE conversation_type='school')=2,'school threads are distinct from V1');
SELECT fixture_assert((SELECT count(*) FROM chat_conversations WHERE id=current_setting('fixture.conv_student')::uuid)=0,'raw V2 direct key unavailable');
SELECT fixture_assert((SELECT count(*) FROM chat_conversation_members WHERE conversation_id=current_setting('fixture.conv_student')::uuid)=0,'raw V2 membership unavailable');
SELECT fixture_assert(schoolnet_school_chat_send(current_setting('fixture.conv_student')::uuid,fixture_id(501),'Official test body')=fixture_id(501),'teacher official send');
SELECT fixture_assert(schoolnet_school_chat_send(current_setting('fixture.conv_student')::uuid,fixture_id(501),'Official test body')=fixture_id(501),'retry same message id is harmless');
SELECT fixture_assert(schoolnet_school_chat_send(current_setting('fixture.conv_parent')::uuid,fixture_id(502),'Parent official test')=fixture_id(502),'teacher-parent send');
DO $$ BEGIN
 BEGIN PERFORM schoolnet_school_chat_send(current_setting('fixture.conv_student')::uuid,fixture_id(501),'changed payload'); RAISE EXCEPTION 'reused id changed body'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN INSERT INTO chat_messages(conversation_id,sender_id,body) VALUES(current_setting('fixture.conv_student')::uuid,fixture_id(101),'raw bypass'); RAISE EXCEPTION 'raw send allowed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
SELECT fixture_assert((SELECT count(*) FROM chat_message_list(current_setting('fixture.conv_student')::uuid))=1,'idempotent official message count');
SELECT fixture_assert((SELECT count(*) FROM chat_messages WHERE conversation_id=current_setting('fixture.conv_student')::uuid)=0,'official raw Realtime/REST content denied');
SELECT fixture_assert(NOT chat_delete_own_message(fixture_id(501)),'official message cannot be erased for everybody');
SELECT fixture_assert((SELECT count(*) FROM notifications WHERE event_key LIKE 'schoolnet_v2_chat:%')=0,'sender no self notification');

SELECT fixture_login(102);
SELECT fixture_assert((SELECT count(*) FROM schoolnet_school_chat_contacts())=3,'child sees teacher, own parent and own admin');
SELECT fixture_assert((SELECT count(*) FROM chat_message_list(current_setting('fixture.conv_student')::uuid))=1,'recipient reads server RPC');
SELECT fixture_assert((SELECT count(*) FROM chat_message_list(current_setting('fixture.conv_parent')::uuid))=0,'child cannot read parent-teacher private thread');
SELECT fixture_assert((SELECT count(*) FROM notifications WHERE event_key LIKE 'schoolnet_v2_chat:%')=1,'recipient gets exactly one notification');
SELECT fixture_assert((SELECT body='Ouvrez SCHOOLNET pour consulter votre message.' AND title='Nouveau message scolaire' AND action_url='/app/student/messages?context=school&conversation='||current_setting('fixture.conv_student')
 FROM notifications WHERE event_key LIKE 'schoolnet_v2_chat:%'),'generic notification and correct role-specific link');
SELECT fixture_assert(schoolnet_school_chat_mark_read(current_setting('fixture.conv_student')::uuid,fixture_id(501)),'mark read');
SELECT fixture_assert((SELECT count(*) FROM notifications WHERE event_key LIKE 'schoolnet_v2_chat:%' AND is_read)=1,'mark read updates same notification');
SELECT fixture_assert((SELECT unread_count FROM chat_conversation_list() WHERE conversation_id=current_setting('fixture.conv_student')::uuid)=0,'unread cleared');
SELECT fixture_assert(schoolnet_school_chat_send(current_setting('fixture.conv_student')::uuid,fixture_id(503),'Student response')=fixture_id(503),'student can respond');

SELECT fixture_login(103);
SELECT fixture_assert((SELECT count(*) FROM schoolnet_school_chat_contacts())=3,'parent official directory from real parent_links');
SELECT fixture_assert(NOT EXISTS(SELECT 1 FROM schoolnet_school_chat_contacts() WHERE id=fixture_id(106)),'profiles child_ids not trusted');
SELECT fixture_assert((SELECT count(*) FROM notifications WHERE event_key LIKE 'schoolnet_v2_chat:%')=1,'parent received only own notification');
SELECT fixture_assert((SELECT count(*) FROM chat_message_list(current_setting('fixture.conv_parent')::uuid))=1,'parent reads exact own thread');
SELECT fixture_assert(chat_hide_message_for_me(fixture_id(502)),'personal hide permitted');
SELECT fixture_assert((SELECT count(*) FROM chat_message_list(current_setting('fixture.conv_parent')::uuid))=0,'hidden message omitted');
SELECT fixture_assert((SELECT last_message_body IS NULL FROM chat_conversation_list() WHERE conversation_id=current_setting('fixture.conv_parent')::uuid),'hidden content not leaked in preview');
SELECT fixture_assert(chat_archive_conversation_for_me(current_setting('fixture.conv_parent')::uuid),'personal archival allowed');
SELECT fixture_assert((SELECT archived_at IS NOT NULL AND unread_count=0 FROM chat_conversation_list() WHERE conversation_id=current_setting('fixture.conv_parent')::uuid),'archived thread leaves no unread badge');
SELECT fixture_assert(chat_restore_conversation_for_me(current_setting('fixture.conv_parent')::uuid),'restore while authorized');

SELECT fixture_login(104);
SELECT fixture_assert((SELECT count(*) FROM schoolnet_school_chat_contacts())=3,'school admin A contacts teacher/student/parent only');
SELECT fixture_assert(NOT chat_is_member(current_setting('fixture.conv_student')::uuid,fixture_id(104)),'school admin cannot snoop teacher/student conversation');
SELECT set_config('fixture.conv_admin',schoolnet_school_chat_open((SELECT scope_key FROM schoolnet_school_chat_contacts() WHERE id=fixture_id(101)),fixture_id(101))::text,true);
SELECT fixture_assert(schoolnet_school_chat_send(current_setting('fixture.conv_admin')::uuid,fixture_id(504),'Admin official test')=fixture_id(504),'school admin can message assigned teacher');

SELECT fixture_login(105);
SELECT fixture_assert(NOT EXISTS(SELECT 1 FROM schoolnet_school_chat_contacts() WHERE id=fixture_id(101)),'teacher B cannot see teacher A in official context');
SELECT fixture_assert((SELECT count(*) FROM chat_message_list(current_setting('fixture.conv_student')::uuid))=0,'school B direct RPC denied');
SELECT fixture_assert((SELECT count(*) FROM notifications WHERE event_key LIKE 'schoolnet_v2_chat:%')=0,'school B no notification');
DO $$ BEGIN
 BEGIN PERFORM schoolnet_school_chat_send(current_setting('fixture.conv_student')::uuid,fixture_id(505),'cross school'); RAISE EXCEPTION 'cross school send succeeded'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
SELECT fixture_login(110);
SELECT fixture_assert((SELECT count(*) FROM schoolnet_school_chat_contacts())=0,'legacy child relation insufficient');
SELECT fixture_login(109);
SELECT fixture_assert((SELECT count(*) FROM notifications WHERE event_key LIKE 'schoolnet_v2_chat:%')=0,'central admin cannot read official private notifications');
SELECT fixture_assert((SELECT count(*) FROM chat_message_list(current_setting('fixture.conv_student')::uuid))=0,'central admin cannot read thread');
DO $$ BEGIN
 BEGIN INSERT INTO notifications(user_id,title,body,type,event_key,related_id) VALUES(fixture_id(102),'forged','forged','info','schoolnet_v2_chat:forged',current_setting('fixture.conv_student')::uuid); RAISE EXCEPTION 'admin forged official notification'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
SELECT fixture_assert((SELECT count(*) FROM chat_messages WHERE id IN(fixture_id(501),fixture_id(502),fixture_id(503),fixture_id(504)))=4,'four unique official messages');
SELECT fixture_assert((SELECT count(*) FROM notifications WHERE event_key LIKE 'schoolnet_v2_chat:%')=4,'four unique notifications');
SELECT fixture_assert((SELECT count(*) FROM schoolnet_private.s4e3_chat_scopes)=3,'three distinct scope mappings');
SELECT fixture_assert(NOT has_table_privilege('authenticated','schoolnet_private.s4e3_chat_scopes','SELECT'),'private scope metadata protected');
SELECT fixture_assert(NOT has_function_privilege('anon','public.schoolnet_school_chat_send(uuid,uuid,text)','EXECUTE'),'anon send denied');
SELECT fixture_assert(NOT has_function_privilege('authenticated','schoolnet_private.s4e3_pairs(uuid,uuid)','EXECUTE'),'internal graph not directly callable');

-- Revoke only isolated synthetic fixtures; production assignments/links untouched.
DELETE FROM parent_links WHERE id=fixture_id(221);
SET LOCAL ROLE authenticated;
SELECT fixture_login(103);
SELECT fixture_assert((SELECT count(*) FROM schoolnet_school_chat_contacts())=0,'revoked parent link removes official contacts');
SELECT fixture_assert((SELECT count(*) FROM chat_message_list(current_setting('fixture.conv_parent')::uuid))=0,'revoked parent cannot read historical official thread');
SELECT fixture_assert((SELECT count(*) FROM notifications WHERE event_key LIKE 'schoolnet_v2_chat:%')=0,'revoked parent notification hidden');
SELECT fixture_assert(NOT chat_restore_conversation_for_me(current_setting('fixture.conv_parent')::uuid),'revoked parent cannot restore');
SELECT fixture_assert(NOT chat_hide_message_for_me(fixture_id(502)),'revoked parent cannot mutate history');
DO $$ BEGIN
 BEGIN PERFORM schoolnet_school_chat_send(current_setting('fixture.conv_parent')::uuid,fixture_id(506),'revoked parent'); RAISE EXCEPTION 'revoked parent send succeeded'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
SELECT fixture_login(101);
SELECT fixture_assert((SELECT count(*) FROM chat_message_list(current_setting('fixture.conv_parent')::uuid))=0,'closed relationship invisible to both sides');
RESET ROLE;
UPDATE schoolnet_school_teacher_subject_assignments SET status='revoked',revoked_at=now() WHERE id=fixture_id(211);
SET LOCAL ROLE authenticated;
SELECT fixture_login(101);
SELECT fixture_assert((SELECT count(*) FROM chat_message_list(current_setting('fixture.conv_student')::uuid))=2,'another active subject keeps same class relationship');
RESET ROLE;
UPDATE schoolnet_school_teacher_subject_assignments SET status='revoked',revoked_at=now() WHERE id=fixture_id(212);
SET LOCAL ROLE authenticated;
SELECT fixture_login(101);
SELECT fixture_assert((SELECT count(*) FROM chat_message_list(current_setting('fixture.conv_student')::uuid))=0,'last assignment revoked: teacher cannot read');
SELECT fixture_assert((SELECT count(*) FROM notifications WHERE event_key LIKE 'schoolnet_v2_chat:%')=0,'teacher revoked no official notifications');
SELECT fixture_assert((SELECT count(*) FROM chat_message_list(fixture_id(401)))=2,'V1 still available after school revocation');
SELECT fixture_login(102);
SELECT fixture_assert((SELECT count(*) FROM chat_message_list(current_setting('fixture.conv_student')::uuid))=0,'student no longer has access to teacher thread');
RESET ROLE;
-- Parent re-link is a new context, not automatic access to revoked thread.
INSERT INTO parent_links(id,parent_id,student_id) VALUES(fixture_id(223),fixture_id(103),fixture_id(102));
UPDATE schoolnet_school_teacher_subject_assignments SET status='active',revoked_at=NULL WHERE id=fixture_id(211);
SET LOCAL ROLE authenticated;
SELECT fixture_login(103);
SELECT fixture_assert((SELECT count(*) FROM schoolnet_school_chat_contacts())=3,'relinked family has current contacts');
SELECT fixture_assert((SELECT count(*) FROM chat_message_list(current_setting('fixture.conv_parent')::uuid))=0,'old parent-link scope stays inaccessible');
SELECT fixture_assert(schoolnet_school_chat_open((SELECT scope_key FROM schoolnet_school_chat_contacts() WHERE id=fixture_id(101)),fixture_id(101))<>current_setting('fixture.conv_parent')::uuid,'new parent-link scope not old thread');
RESET ROLE;
DELETE FROM auth.sessions WHERE user_id=fixture_id(102);
SET LOCAL ROLE authenticated;
SELECT fixture_login(102);
SELECT fixture_assert((SELECT count(*) FROM chat_message_list(current_setting('fixture.conv_student')::uuid))=0,'withdrawn session cannot read school context');
DO $$ BEGIN
 BEGIN PERFORM schoolnet_school_chat_send(current_setting('fixture.conv_student')::uuid,fixture_id(507),'expired session'); RAISE EXCEPTION 'dead session send succeeded'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
SELECT fixture_assert((SELECT count(*) FROM chat_messages WHERE id IN(fixture_id(501),fixture_id(502),fixture_id(503),fixture_id(504)))=4,'revocation preserved audit records');
ROLLBACK;
SELECT 'S4E3_SCHOOL_CHAT_PASS' AS result;
