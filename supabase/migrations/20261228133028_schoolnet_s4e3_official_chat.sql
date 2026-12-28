-- SCHOOLNET V9 S4-E.3 A/B/C — candidate only, no production installation.
-- Reuse V1 chat storage and UI. Official direct threads are distinct and access is
-- evaluated against current school/year/class/child links at every server operation.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='90s';
DO $$
BEGIN
 IF to_regclass('schoolnet_private.s4e3_chat_scopes') IS NOT NULL
 OR to_regprocedure('schoolnet_private.s4e1_student_current(uuid)') IS NULL
 OR to_regprocedure('public.chat_conversation_list()') IS NULL
 OR to_regclass('public.parent_links') IS NULL
 OR to_regclass('public.idx_notifications_event_unique') IS NULL
 THEN RAISE EXCEPTION 'S4E3_BASELINE_MISMATCH'; END IF;
END $$;
CREATE TABLE schoolnet_private.s4e3_chat_scopes(
 conversation_id uuid PRIMARY KEY REFERENCES public.chat_conversations(id),
 scope_key text NOT NULL UNIQUE CHECK(length(scope_key)=32),
 school_id uuid NOT NULL REFERENCES public.schoolnet_schools(id),
 year_id uuid NOT NULL REFERENCES public.school_years(id),
 class_id uuid NOT NULL REFERENCES public.classes(id),
 child_id uuid REFERENCES public.profiles(id),
 child_assignment_id uuid, -- immutable source ID; deletion/revocation must not be blocked
 -- The original parent link ID is retained for audit even after the link is deleted.
 parent_link_id uuid,
 user_lo uuid NOT NULL REFERENCES public.profiles(id),
 user_hi uuid NOT NULL REFERENCES public.profiles(id),
 created_at timestamptz NOT NULL DEFAULT now(),
 CHECK(user_lo<user_hi),
 CHECK((child_id IS NULL)=(child_assignment_id IS NULL)),
 CHECK(parent_link_id IS NULL OR child_id IS NOT NULL)
);
ALTER TABLE schoolnet_private.s4e3_chat_scopes ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON schoolnet_private.s4e3_chat_scopes FROM PUBLIC,anon,authenticated,service_role;

CREATE VIEW schoolnet_private.s4e3_classes AS
 SELECT c.id class_id,c.school_id,c.school_year_id year_id,sc.name school_name,c.name class_name,y.name year_name
 FROM public.classes c JOIN public.schoolnet_schools sc ON sc.id=c.school_id AND sc.status='active'
 JOIN public.school_years y ON y.id=c.school_year_id AND y.is_current
 WHERE c.learning_context='school' AND (SELECT count(*) FROM public.school_years WHERE is_current)=1;

CREATE VIEW schoolnet_private.s4e3_students AS
 SELECT a.student_id user_id,a.school_id,a.school_year_id year_id,a.class_id,a.id child_assignment_id
 FROM public.schoolnet_school_student_class_assignments a
 JOIN schoolnet_private.s4e3_classes c ON (c.school_id,c.year_id,c.class_id)=(a.school_id,a.school_year_id,a.class_id)
 JOIN LATERAL schoolnet_private.s4e1_student_current(a.student_id) s
 ON (s.student_id,s.school_id,s.year_id,s.class_id)=(a.student_id,a.school_id,a.school_year_id,a.class_id)
 WHERE a.status='active' AND a.revoked_at IS NULL;

CREATE VIEW schoolnet_private.s4e3_people AS
 SELECT DISTINCT t.teacher_id user_id,'teacher'::text member_role,t.school_id,t.school_year_id year_id,t.class_id,
 NULL::uuid child_id,NULL::uuid child_assignment_id,NULL::uuid parent_link_id
 FROM public.schoolnet_school_teacher_subject_assignments t
 JOIN schoolnet_private.s4e3_classes c ON (c.school_id,c.year_id,c.class_id)=(t.school_id,t.school_year_id,t.class_id)
 JOIN public.schoolnet_school_memberships m ON m.school_id=t.school_id AND m.user_id=t.teacher_id AND m.member_role='teacher' AND m.status='active' AND m.revoked_at IS NULL
 JOIN public.profiles p ON p.id=t.teacher_id AND p.role::text='teacher'
 JOIN auth.users u ON u.id=p.id AND u.deleted_at IS NULL AND NOT u.is_anonymous AND (u.banned_until IS NULL OR u.banned_until<=statement_timestamp())
 WHERE t.status='active' AND t.revoked_at IS NULL
 UNION ALL
 SELECT m.user_id,'school_admin',c.school_id,c.year_id,c.class_id,NULL::uuid,NULL::uuid,NULL::uuid
 FROM schoolnet_private.s4e3_classes c
 JOIN public.schoolnet_school_memberships m ON m.school_id=c.school_id AND m.member_role='school_admin' AND m.status='active' AND m.revoked_at IS NULL
 JOIN public.profiles p ON p.id=m.user_id AND p.role::text='school_admin'
 JOIN auth.users u ON u.id=p.id AND u.deleted_at IS NULL AND NOT u.is_anonymous AND (u.banned_until IS NULL OR u.banned_until<=statement_timestamp())
 UNION ALL
 SELECT s.user_id,'student',s.school_id,s.year_id,s.class_id,s.user_id,s.child_assignment_id,NULL::uuid FROM schoolnet_private.s4e3_students s
 UNION ALL
 SELECT f.parent_id,'parent',s.school_id,s.year_id,s.class_id,s.user_id,s.child_assignment_id,f.id
 FROM schoolnet_private.s4e3_students s JOIN public.parent_links f ON f.student_id=s.user_id
 JOIN public.profiles p ON p.id=f.parent_id AND p.role::text='parent'
 JOIN auth.users u ON u.id=p.id AND u.deleted_at IS NULL AND NOT u.is_anonymous AND (u.banned_until IS NULL OR u.banned_until<=statement_timestamp());

REVOKE ALL ON schoolnet_private.s4e3_classes,schoolnet_private.s4e3_students,schoolnet_private.s4e3_people FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.s4e3_session_ok()
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT COALESCE(auth.uid() IS NOT NULL AND auth.jwt()->>'role'='authenticated'
 AND EXISTS(SELECT 1 FROM auth.sessions s JOIN auth.users u ON u.id=s.user_id
 JOIN public.profiles p ON p.id=u.id AND p.role::text IN ('teacher','school_admin','student','parent')
 WHERE s.id::text=auth.jwt()->>'session_id' AND s.user_id=auth.uid()
 AND (s.not_after IS NULL OR s.not_after>statement_timestamp()) AND u.deleted_at IS NULL AND NOT u.is_anonymous
 AND (u.banned_until IS NULL OR u.banned_until<=statement_timestamp())
 AND (p.role::text<>'student' OR schoolnet_private.s4e1_student_account_enabled(u.id))),false)
$$;

-- A parent never receives a global profile.child_ids fallback; a family route
-- is bound to a real child, class and parent_links row. Staff conversations
-- are bound to a common official class. No student/student or parent/parent directory.
CREATE FUNCTION schoolnet_private.s4e3_pairs(p_actor uuid,p_peer uuid DEFAULT NULL)
RETURNS TABLE(scope_key text,school_id uuid,year_id uuid,class_id uuid,child_id uuid,child_assignment_id uuid,parent_link_id uuid,peer_id uuid,peer_role text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 WITH candidate AS (
 SELECT a.school_id,a.year_id,a.class_id,coalesce(a.child_id,b.child_id) child_id,
 coalesce(a.child_assignment_id,b.child_assignment_id) child_assignment_id,
 coalesce(a.parent_link_id,b.parent_link_id) parent_link_id,b.user_id peer_id,b.member_role peer_role
 FROM schoolnet_private.s4e3_people a JOIN schoolnet_private.s4e3_people b
 ON (a.school_id,a.year_id,a.class_id)=(b.school_id,b.year_id,b.class_id)
 WHERE a.user_id=p_actor AND b.user_id<>p_actor AND (p_peer IS NULL OR b.user_id=p_peer)
 AND (
   (a.member_role IN('teacher','school_admin') AND b.member_role IN('student','parent'))
   OR (b.member_role IN('teacher','school_admin') AND a.member_role IN('student','parent'))
   OR (a.member_role IN('teacher','school_admin') AND b.member_role IN('teacher','school_admin') AND (a.member_role='teacher' OR b.member_role='teacher'))
   OR (a.child_id=b.child_id AND ((a.member_role='parent' AND b.member_role='student') OR (b.member_role='parent' AND a.member_role='student')))
 ))
 SELECT DISTINCT md5(concat_ws(':','S4E3',c.school_id,c.year_id,c.class_id,coalesce(c.child_id::text,'staff'),
 coalesce(c.child_assignment_id::text,'-'),coalesce(c.parent_link_id::text,'-'),least(p_actor,c.peer_id),greatest(p_actor,c.peer_id))),
 c.school_id,c.year_id,c.class_id,c.child_id,c.child_assignment_id,c.parent_link_id,c.peer_id,c.peer_role FROM candidate c
$$;

CREATE FUNCTION schoolnet_private.s4e3_scope_allowed(p_conversation uuid,p_actor uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT EXISTS(
 SELECT 1 FROM schoolnet_private.s4e3_chat_scopes s
 JOIN LATERAL schoolnet_private.s4e3_pairs(p_actor,CASE WHEN s.user_lo=p_actor THEN s.user_hi ELSE s.user_lo END) p
 ON p.scope_key=s.scope_key AND (p.school_id,p.year_id,p.class_id)=(s.school_id,s.year_id,s.class_id)
 AND p.child_id IS NOT DISTINCT FROM s.child_id AND p.child_assignment_id IS NOT DISTINCT FROM s.child_assignment_id
 AND p.parent_link_id IS NOT DISTINCT FROM s.parent_link_id
 WHERE s.conversation_id=p_conversation AND p_actor IN(s.user_lo,s.user_hi)
 AND EXISTS(SELECT 1 FROM public.chat_conversation_members cm WHERE cm.conversation_id=s.conversation_id AND cm.user_id=p_actor)
 )
$$;

-- The legacy public membership helper remains the common guard, but school
-- threads never inherit the historical global-administrator exception.
CREATE OR REPLACE FUNCTION public.chat_is_member(p_conversation_id uuid,p_user_id uuid DEFAULT auth.uid())
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT CASE WHEN EXISTS(SELECT 1 FROM schoolnet_private.s4e3_chat_scopes s WHERE s.conversation_id=p_conversation_id)
 THEN coalesce(p_user_id=auth.uid() AND schoolnet_private.s4e3_session_ok() AND schoolnet_private.s4e3_scope_allowed(p_conversation_id,p_user_id),false)
 ELSE coalesce(auth.uid() IS NOT NULL AND (p_user_id=auth.uid() OR public.is_admin())
 AND EXISTS(SELECT 1 FROM public.chat_conversation_members m WHERE m.conversation_id=p_conversation_id AND m.user_id=p_user_id),false)
 END
$$;
CREATE FUNCTION schoolnet_private.s4e3_legacy_member(p_conversation uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT auth.uid() IS NOT NULL AND NOT EXISTS(SELECT 1 FROM schoolnet_private.s4e3_chat_scopes s WHERE s.conversation_id=p_conversation)
 AND EXISTS(SELECT 1 FROM public.chat_conversation_members m WHERE m.conversation_id=p_conversation AND m.user_id=auth.uid())
$$;

-- Old raw REST/Realtime chat remains V1-only. School content is served through
-- the checked RPCs; official push payloads contain no message text or names.
ALTER POLICY chat_conversations_select_member ON public.chat_conversations USING (schoolnet_private.s4e3_legacy_member(id));
ALTER POLICY chat_members_select_conversation ON public.chat_conversation_members USING (schoolnet_private.s4e3_legacy_member(conversation_id));
ALTER POLICY chat_members_update_self ON public.chat_conversation_members USING (user_id=auth.uid() AND schoolnet_private.s4e3_legacy_member(conversation_id)) WITH CHECK(user_id=auth.uid() AND schoolnet_private.s4e3_legacy_member(conversation_id));
ALTER POLICY chat_messages_select_member ON public.chat_messages USING (schoolnet_private.s4e3_legacy_member(conversation_id));
ALTER POLICY chat_messages_insert_member ON public.chat_messages WITH CHECK(sender_id=auth.uid() AND schoolnet_private.s4e3_legacy_member(conversation_id));
REVOKE INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER ON public.chat_conversations FROM authenticated;
REVOKE INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER ON public.chat_conversation_members FROM authenticated;
GRANT UPDATE(last_read_at,archived_at) ON public.chat_conversation_members TO authenticated;
REVOKE INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER ON public.chat_messages FROM authenticated;
GRANT INSERT(conversation_id,sender_id,body) ON public.chat_messages TO authenticated;

CREATE FUNCTION schoolnet_private.s4e3_contacts(p_after text,p_search text,p_limit integer)
RETURNS TABLE(id uuid,full_name text,role text,class_name text,scope_key text)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF NOT schoolnet_private.s4e3_session_ok() THEN RAISE EXCEPTION 'S4E3_UNAVAILABLE' USING ERRCODE='42501'; END IF;
 IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100 OR length(coalesce(p_search,''))>100 OR (p_after IS NOT NULL AND p_after!~'^[0-9a-f]{32}$')
 THEN RAISE EXCEPTION 'S4E3_BAD_INPUT' USING ERRCODE='22023'; END IF;
 RETURN QUERY
 SELECT p.peer_id,coalesce(nullif(btrim(u.full_name),''),'Utilisateur'),p.peer_role,
 concat_ws(' · ',c.school_name,c.class_name,c.year_name,CASE WHEN p.child_id IS NOT NULL THEN 'Élève : '||coalesce(nullif(btrim(child.full_name),''),'Apprenant') END),p.scope_key
 FROM schoolnet_private.s4e3_pairs(auth.uid(),NULL) p JOIN public.profiles u ON u.id=p.peer_id
 JOIN schoolnet_private.s4e3_classes c ON (c.school_id,c.year_id,c.class_id)=(p.school_id,p.year_id,p.class_id)
 LEFT JOIN public.profiles child ON child.id=p.child_id
 WHERE (p_after IS NULL OR p.scope_key>p_after)
 AND (nullif(btrim(p_search),'') IS NULL OR strpos(lower(concat_ws(' ',u.full_name,p.peer_role,c.school_name,c.class_name,c.year_name,child.full_name)),lower(btrim(p_search)))>0)
 ORDER BY p.scope_key LIMIT p_limit;
END $$;

CREATE FUNCTION schoolnet_private.s4e3_create(p_scope_key text,p_peer uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE v_actor uuid:=auth.uid();v_pair record;v_conversation uuid;
BEGIN
 IF NOT schoolnet_private.s4e3_session_ok() OR p_scope_key IS NULL OR p_scope_key!~'^[0-9a-f]{32}$' OR p_peer IS NULL THEN RAISE EXCEPTION 'S4E3_UNAVAILABLE' USING ERRCODE='42501'; END IF;
 SELECT p.* INTO v_pair FROM schoolnet_private.s4e3_pairs(v_actor,p_peer) p WHERE p.scope_key=p_scope_key;
 IF NOT FOUND THEN RAISE EXCEPTION 'S4E3_UNAVAILABLE' USING ERRCODE='42501'; END IF;
 INSERT INTO public.chat_conversations(conversation_type,direct_key,created_by)
 VALUES ('direct','schoolnet-v2-chat:'||v_pair.scope_key,v_actor)
 ON CONFLICT(direct_key) DO UPDATE SET updated_at=public.chat_conversations.updated_at
 RETURNING id INTO v_conversation;
 INSERT INTO schoolnet_private.s4e3_chat_scopes(conversation_id,scope_key,school_id,year_id,class_id,child_id,child_assignment_id,parent_link_id,user_lo,user_hi)
 VALUES(v_conversation,v_pair.scope_key,v_pair.school_id,v_pair.year_id,v_pair.class_id,v_pair.child_id,v_pair.child_assignment_id,v_pair.parent_link_id,least(v_actor,p_peer),greatest(v_actor,p_peer))
 ON CONFLICT(conversation_id) DO NOTHING;
 IF NOT EXISTS(SELECT 1 FROM schoolnet_private.s4e3_chat_scopes s WHERE s.conversation_id=v_conversation AND s.scope_key=v_pair.scope_key
 AND (s.school_id,s.year_id,s.class_id,s.user_lo,s.user_hi)=(v_pair.school_id,v_pair.year_id,v_pair.class_id,least(v_actor,p_peer),greatest(v_actor,p_peer))
 AND s.child_id IS NOT DISTINCT FROM v_pair.child_id AND s.child_assignment_id IS NOT DISTINCT FROM v_pair.child_assignment_id AND s.parent_link_id IS NOT DISTINCT FROM v_pair.parent_link_id)
 THEN RAISE EXCEPTION 'S4E3_SCOPE_CONFLICT'; END IF;
 INSERT INTO public.chat_conversation_members(conversation_id,user_id) VALUES(v_conversation,v_actor),(v_conversation,p_peer) ON CONFLICT DO NOTHING;
 IF NOT schoolnet_private.s4e3_scope_allowed(v_conversation,v_actor) THEN RAISE EXCEPTION 'S4E3_UNAVAILABLE' USING ERRCODE='42501'; END IF;
 UPDATE public.chat_conversation_members SET archived_at=NULL WHERE conversation_id=v_conversation AND user_id=v_actor;
 RETURN v_conversation;
END $$;

CREATE FUNCTION schoolnet_private.s4e3_send(p_conversation uuid,p_message uuid,p_body text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE v_actor uuid:=auth.uid();v_new uuid;v_other uuid;v_route text;v_body text:=btrim(p_body);
BEGIN
 IF NOT schoolnet_private.s4e3_session_ok() OR p_message IS NULL OR v_body IS NULL OR length(v_body) NOT BETWEEN 1 AND 4000
 THEN RAISE EXCEPTION 'S4E3_UNAVAILABLE' USING ERRCODE='42501'; END IF;
 -- Serializes concurrent retries in the same conversation. Recheck after locking.
 SELECT CASE WHEN s.user_lo=v_actor THEN s.user_hi ELSE s.user_lo END INTO v_other
 FROM schoolnet_private.s4e3_chat_scopes s WHERE s.conversation_id=p_conversation AND v_actor IN(s.user_lo,s.user_hi) FOR UPDATE;
 IF NOT FOUND OR NOT schoolnet_private.s4e3_scope_allowed(p_conversation,v_actor) THEN RAISE EXCEPTION 'S4E3_UNAVAILABLE' USING ERRCODE='42501'; END IF;
 INSERT INTO public.chat_messages(id,conversation_id,sender_id,body)
 SELECT p_message,p_conversation,v_actor,v_body WHERE schoolnet_private.s4e3_scope_allowed(p_conversation,v_actor)
 ON CONFLICT(id) DO NOTHING RETURNING id INTO v_new;
 IF v_new IS NULL THEN
   IF EXISTS(SELECT 1 FROM public.chat_messages m WHERE m.id=p_message AND m.conversation_id=p_conversation AND m.sender_id=v_actor AND m.body=v_body AND m.deleted_at IS NULL)
   AND schoolnet_private.s4e3_scope_allowed(p_conversation,v_actor) THEN RETURN p_message; END IF;
   RAISE EXCEPTION 'S4E3_UNAVAILABLE' USING ERRCODE='42501';
 END IF;
 SELECT CASE role::text WHEN 'school_admin' THEN '/app/school/messages' WHEN 'teacher' THEN '/app/teacher/messages' WHEN 'student' THEN '/app/student/messages' WHEN 'parent' THEN '/app/parent/messages' END INTO v_route FROM public.profiles WHERE id=v_other;
 IF v_route IS NULL OR NOT schoolnet_private.s4e3_scope_allowed(p_conversation,v_other) THEN RAISE EXCEPTION 'S4E3_UNAVAILABLE' USING ERRCODE='42501'; END IF;
 INSERT INTO public.notifications(user_id,title,body,type,action_url,event_key,related_id)
 VALUES(v_other,'Nouveau message scolaire','Ouvrez SCHOOLNET pour consulter votre message.','info',v_route||'?context=school&conversation='||p_conversation,'schoolnet_v2_chat:message:'||p_message,p_conversation)
 ON CONFLICT(user_id,event_key,related_id) WHERE event_key IS NOT NULL AND related_id IS NOT NULL DO NOTHING;
 RETURN v_new;
END $$;

CREATE FUNCTION schoolnet_private.s4e3_mark_read(p_conversation uuid,p_through_message uuid)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE v_actor uuid:=auth.uid();v_at timestamptz;
BEGIN
 IF NOT schoolnet_private.s4e3_session_ok() OR NOT schoolnet_private.s4e3_scope_allowed(p_conversation,v_actor) THEN RETURN false; END IF;
 SELECT m.created_at INTO v_at FROM public.chat_messages m WHERE m.id=p_through_message AND m.conversation_id=p_conversation;
 IF NOT FOUND THEN RETURN false; END IF;
 UPDATE public.chat_conversation_members SET last_read_at=greatest(last_read_at,v_at)
 WHERE conversation_id=p_conversation AND user_id=v_actor AND schoolnet_private.s4e3_scope_allowed(p_conversation,v_actor);
 UPDATE public.notifications n SET is_read=true,read_at=coalesce(n.read_at,now())
 WHERE n.user_id=v_actor AND n.related_id=p_conversation AND n.event_key LIKE 'schoolnet_v2_chat:message:%'
 AND EXISTS(SELECT 1 FROM public.chat_messages m WHERE m.conversation_id=p_conversation AND n.event_key='schoolnet_v2_chat:message:'||m.id AND m.created_at<=v_at)
 AND schoolnet_private.s4e3_scope_allowed(p_conversation,v_actor);
 RETURN true;
END $$;

CREATE FUNCTION public.schoolnet_school_chat_contacts(p_after text DEFAULT NULL,p_search text DEFAULT NULL,p_limit integer DEFAULT 100)
RETURNS TABLE(id uuid,full_name text,role text,class_name text,scope_key text)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $$ SELECT * FROM schoolnet_private.s4e3_contacts(p_after,p_search,p_limit) $$;
CREATE FUNCTION public.schoolnet_school_chat_open(p_scope_key text,p_peer uuid)
RETURNS uuid LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $$ SELECT schoolnet_private.s4e3_create(p_scope_key,p_peer) $$;
CREATE FUNCTION public.schoolnet_school_chat_send(p_conversation uuid,p_message uuid,p_body text)
RETURNS uuid LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $$ SELECT schoolnet_private.s4e3_send(p_conversation,p_message,p_body) $$;
CREATE FUNCTION public.schoolnet_school_chat_mark_read(p_conversation uuid,p_through_message uuid)
RETURNS boolean LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $$ SELECT schoolnet_private.s4e3_mark_read(p_conversation,p_through_message) $$;

-- Reuse the same notification bell without exposing even generic school
-- notifications to former recipients or a central admin.
ALTER POLICY notifications_select_own_or_admin ON public.notifications USING (
 CASE WHEN coalesce(event_key,'') LIKE 'schoolnet_v2_chat:%' THEN user_id=auth.uid() AND public.chat_is_member(related_id,auth.uid())
 ELSE user_id=auth.uid() OR public.is_admin() END);
ALTER POLICY notifications_update_own_or_admin ON public.notifications USING (
 CASE WHEN coalesce(event_key,'') LIKE 'schoolnet_v2_chat:%' THEN user_id=auth.uid() AND public.chat_is_member(related_id,auth.uid())
 ELSE user_id=auth.uid() OR public.is_admin() END)
 WITH CHECK(CASE WHEN coalesce(event_key,'') LIKE 'schoolnet_v2_chat:%' THEN user_id=auth.uid() AND public.chat_is_member(related_id,auth.uid())
 ELSE user_id=auth.uid() OR public.is_admin() END);
ALTER POLICY notifications_insert_admin_only ON public.notifications WITH CHECK(public.is_admin() AND coalesce(event_key,'') NOT LIKE 'schoolnet_v2_chat:%');
ALTER POLICY notifications_delete_admin_only ON public.notifications USING(public.is_admin() AND coalesce(event_key,'') NOT LIKE 'schoolnet_v2_chat:%');

REVOKE ALL ON FUNCTION schoolnet_private.s4e3_session_ok(),schoolnet_private.s4e3_pairs(uuid,uuid),schoolnet_private.s4e3_scope_allowed(uuid,uuid),schoolnet_private.s4e3_legacy_member(uuid),
 schoolnet_private.s4e3_contacts(text,text,integer),schoolnet_private.s4e3_create(text,uuid),schoolnet_private.s4e3_send(uuid,uuid,text),schoolnet_private.s4e3_mark_read(uuid,uuid),
 public.schoolnet_school_chat_contacts(text,text,integer),public.schoolnet_school_chat_open(text,uuid),public.schoolnet_school_chat_send(uuid,uuid,text),public.schoolnet_school_chat_mark_read(uuid,uuid)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4e3_legacy_member(uuid),schoolnet_private.s4e3_contacts(text,text,integer),schoolnet_private.s4e3_create(text,uuid),
 schoolnet_private.s4e3_send(uuid,uuid,text),schoolnet_private.s4e3_mark_read(uuid,uuid),
 public.schoolnet_school_chat_contacts(text,text,integer),public.schoolnet_school_chat_open(text,uuid),public.schoolnet_school_chat_send(uuid,uuid,text),public.schoolnet_school_chat_mark_read(uuid,uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.chat_is_member(uuid,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.chat_is_member(uuid,uuid) TO authenticated,service_role;

-- Exact existing RPC signatures preserved; restricted server checks added.
CREATE OR REPLACE FUNCTION public.chat_conversation_list()
 RETURNS TABLE(conversation_id uuid, conversation_type text, contact_id uuid, contact_name text, contact_role text, contact_class_name text, contact_avatar_url text, last_message_id uuid, last_message_body text, last_message_sender_id uuid, last_message_at timestamp with time zone, last_message_is_mine boolean, unread_count bigint, last_read_at timestamp with time zone, archived_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  with my_conversations as (
    select
      c.id as conversation_id,
      CASE WHEN sc.conversation_id IS NULL THEN c.conversation_type ELSE 'school' END AS conversation_type,
      c.created_at as conversation_created_at,
      c.last_message_at,
      cm.joined_at,
      cm.last_read_at,
      cm.archived_at
    from public.chat_conversations c
    join public.chat_conversation_members cm
      on cm.conversation_id = c.id
    LEFT JOIN schoolnet_private.s4e3_chat_scopes sc ON sc.conversation_id=c.id
    where cm.user_id = auth.uid()
      and public.chat_is_member(c.id,auth.uid())
      and c.conversation_type = 'direct'
  ),

  contact_data as (
    select distinct on (mc.conversation_id)
      mc.conversation_id,

      p.id as contact_id,

      coalesce(
        nullif(trim(p.full_name), ''),
        'Utilisateur'
      ) as contact_name,

      p.role::text as contact_role,

      CASE WHEN mc.conversation_type='school' THEN concat_ws(' · ',s.name,cl.name,y.name,CASE WHEN sc.child_id IS NOT NULL THEN 'Élève : '||coalesce(nullif(btrim(child.full_name),''),'Apprenant') END) ELSE p.class_name END as contact_class_name,

      p.avatar_url as contact_avatar_url

    from my_conversations mc

    join public.chat_conversation_members other_member
      on other_member.conversation_id = mc.conversation_id
     and other_member.user_id <> auth.uid()

    join public.profiles p
      on p.id = other_member.user_id
    LEFT JOIN schoolnet_private.s4e3_chat_scopes sc ON sc.conversation_id=mc.conversation_id
    LEFT JOIN public.schoolnet_schools s ON s.id=sc.school_id
    LEFT JOIN public.classes cl ON cl.id=sc.class_id
    LEFT JOIN public.school_years y ON y.id=sc.year_id
    LEFT JOIN public.profiles child ON child.id=sc.child_id

    order by
      mc.conversation_id,
      other_member.joined_at asc
  ),

  last_messages as (
    select distinct on (m.conversation_id)
      m.conversation_id,
      m.id,
      m.sender_id,
      m.body,
      m.created_at

    from public.chat_messages m

    join my_conversations mc
      on mc.conversation_id = m.conversation_id

    where m.deleted_at is null
      AND NOT EXISTS(SELECT 1 FROM public.chat_message_hidden_for_users h WHERE h.message_id=m.id AND h.user_id=auth.uid())

    order by
      m.conversation_id,
      m.created_at desc,
      m.id desc
  ),

  unread_messages as (
    select
      m.conversation_id,
      count(*)::bigint as unread_count

    from public.chat_messages m

    join my_conversations mc
      on mc.conversation_id = m.conversation_id

    where m.deleted_at is null
      AND NOT EXISTS(SELECT 1 FROM public.chat_message_hidden_for_users h WHERE h.message_id=m.id AND h.user_id=auth.uid())

      -- On ne compte jamais nos propres messages
      and m.sender_id <> auth.uid()
      and mc.archived_at IS NULL

      -- On ne compte pas les messages antérieurs
      -- à notre arrivée dans la conversation
      and m.created_at >= mc.joined_at

      -- Message non encore lu
      and (
        mc.last_read_at is null
        or m.created_at > mc.last_read_at
      )

    group by m.conversation_id
  )

  select
    mc.conversation_id,
    mc.conversation_type,

    cd.contact_id,
    cd.contact_name,
    cd.contact_role,
    cd.contact_class_name,
    cd.contact_avatar_url,

    lm.id as last_message_id,
    lm.body as last_message_body,
    lm.sender_id as last_message_sender_id,
    lm.created_at as last_message_at,

    coalesce(
      lm.sender_id = auth.uid(),
      false
    ) as last_message_is_mine,

    coalesce(
      um.unread_count,
      0
    ) as unread_count,

    mc.last_read_at,
    mc.archived_at

  from my_conversations mc

  left join contact_data cd
    on cd.conversation_id = mc.conversation_id

  left join last_messages lm
    on lm.conversation_id = mc.conversation_id

  left join unread_messages um
    on um.conversation_id = mc.conversation_id

  order by
    coalesce(
      lm.created_at,
      mc.last_message_at,
      mc.conversation_created_at
    ) desc;
$function$;

CREATE OR REPLACE FUNCTION public.chat_message_list(p_conversation_id uuid)
 RETURNS TABLE(id uuid, conversation_id uuid, sender_id uuid, body text, created_at timestamp with time zone, edited_at timestamp with time zone, deleted_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select
    m.id,
    m.conversation_id,
    m.sender_id,
    m.body,
    m.created_at,
    m.edited_at,
    m.deleted_at
  from public.chat_messages m
  where m.conversation_id = p_conversation_id

    -- L'utilisateur connecté doit être membre.
    and public.chat_is_member(p_conversation_id,auth.uid())

    -- Le message ne doit pas avoir été masqué
    -- uniquement pour cet utilisateur.
    and not exists (
      select 1
      from public.chat_message_hidden_for_users h
      where h.message_id = m.id
        and h.user_id = auth.uid()
    )

  order by
    m.created_at asc,
    m.id asc;
$function$;

CREATE OR REPLACE FUNCTION public.chat_archive_conversation_for_me(p_conversation_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_user_id uuid := auth.uid();
begin
  if v_user_id is null then
    raise exception 'Utilisateur non authentifié';
  end if;

  update public.chat_conversation_members
  set
    archived_at = now(),

    -- Une conversation supprimée de ma liste
    -- ne doit pas conserver un badge fantôme.
    last_read_at = now()

  where conversation_id = p_conversation_id
    and user_id = v_user_id
    and public.chat_is_member(p_conversation_id,v_user_id);

  IF NOT FOUND THEN RETURN false; END IF;
  UPDATE public.notifications SET is_read=true,read_at=coalesce(read_at,now())
  WHERE user_id=v_user_id AND related_id=p_conversation_id AND event_key LIKE 'schoolnet_v2_chat:%';
  return true;
end;
$function$;

CREATE OR REPLACE FUNCTION public.chat_restore_conversation_for_me(p_conversation_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_user_id uuid := auth.uid();
begin
  if v_user_id is null then
    raise exception 'Utilisateur non authentifié';
  end if;

  update public.chat_conversation_members
  set archived_at = null
  where conversation_id = p_conversation_id
    and user_id = v_user_id
    and public.chat_is_member(p_conversation_id,v_user_id);

  return found;
end;
$function$;

CREATE OR REPLACE FUNCTION public.chat_hide_message_for_me(p_message_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_user_id uuid := auth.uid();
  v_conversation_id uuid;
begin
  if v_user_id is null then
    raise exception 'Utilisateur non authentifié';
  end if;

  select m.conversation_id
    into v_conversation_id
  from public.chat_messages m
  where m.id = p_message_id;

  if v_conversation_id is null then
    return false;
  end if;

  -- L'utilisateur doit appartenir à la conversation.
  if not public.chat_is_member(v_conversation_id,v_user_id) then
    return false;
  end if;

  insert into public.chat_message_hidden_for_users (
    message_id,
    user_id
  )
  values (
    p_message_id,
    v_user_id
  )
  on conflict (message_id, user_id)
  do nothing;

  return true;
end;
$function$;

CREATE OR REPLACE FUNCTION public.chat_delete_own_message(p_message_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_user_id uuid := auth.uid();
begin
  if v_user_id is null then
    raise exception 'Utilisateur non authentifié';
  end if;

  update public.chat_messages m
  set
    body = 'Message supprimé',
    deleted_at = now(),
    edited_at = null
  where m.id = p_message_id
    and m.sender_id = v_user_id
    and m.deleted_at is null
    AND NOT EXISTS(SELECT 1 FROM schoolnet_private.s4e3_chat_scopes sc WHERE sc.conversation_id=m.conversation_id)
    and exists (
      select 1
      from public.chat_conversation_members cm
      where cm.conversation_id = m.conversation_id
        and cm.user_id = v_user_id
    );

  return found;
end;
$function$;

-- Public legacy creation/contact RPCs retain their prior authenticated behaviour.
REVOKE ALL ON FUNCTION public.chat_available_contacts(),public.chat_can_contact(uuid),public.chat_get_or_create_direct_conversation(uuid),
 public.chat_conversation_list(),public.chat_message_list(uuid),public.chat_archive_conversation_for_me(uuid),public.chat_restore_conversation_for_me(uuid),public.chat_hide_message_for_me(uuid),public.chat_delete_own_message(uuid)
 FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.chat_available_contacts(),public.chat_can_contact(uuid),public.chat_get_or_create_direct_conversation(uuid),
 public.chat_conversation_list(),public.chat_message_list(uuid),public.chat_archive_conversation_for_me(uuid),public.chat_restore_conversation_for_me(uuid),public.chat_hide_message_for_me(uuid),public.chat_delete_own_message(uuid)
 TO authenticated;
COMMIT;
