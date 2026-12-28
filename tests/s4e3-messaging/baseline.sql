-- Disconnected PostgreSQL fixture, no real identities or data.
CREATE ROLE anon NOLOGIN;
CREATE ROLE authenticated NOLOGIN;
CREATE ROLE service_role NOLOGIN BYPASSRLS;
CREATE SCHEMA auth;
CREATE SCHEMA schoolnet_private;
GRANT USAGE ON SCHEMA public,auth,schoolnet_private TO anon,authenticated,service_role;
CREATE FUNCTION auth.jwt() RETURNS jsonb LANGUAGE sql STABLE AS $$ SELECT coalesce(nullif(current_setting('request.jwt.claims',true),'')::jsonb,'{}'::jsonb) $$;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT nullif(auth.jwt()->>'sub','')::uuid $$;
CREATE TABLE auth.users(id uuid PRIMARY KEY,deleted_at timestamptz,is_anonymous boolean NOT NULL DEFAULT false,banned_until timestamptz,raw_app_meta_data jsonb NOT NULL DEFAULT '{}');
CREATE TABLE auth.sessions(id uuid PRIMARY KEY,user_id uuid NOT NULL REFERENCES auth.users(id),not_after timestamptz);
CREATE TABLE public.profiles(id uuid PRIMARY KEY REFERENCES auth.users(id),role text NOT NULL,full_name text,class_name text,child_ids uuid[],avatar_url text);
CREATE FUNCTION public.is_admin() RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$ SELECT EXISTS(SELECT 1 FROM public.profiles WHERE id=auth.uid() AND role='admin') $$;
CREATE TABLE public.schoolnet_schools(id uuid PRIMARY KEY,name text,status text);
CREATE TABLE public.school_years(id uuid PRIMARY KEY,name text,is_current boolean);
CREATE TABLE public.classes(id uuid PRIMARY KEY,name text,school_id uuid REFERENCES public.schoolnet_schools(id),school_year_id uuid REFERENCES public.school_years(id),learning_context text);
CREATE TABLE public.schoolnet_school_memberships(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),school_id uuid REFERENCES public.schoolnet_schools(id),user_id uuid REFERENCES public.profiles(id),member_role text,status text,revoked_at timestamptz,UNIQUE(school_id,user_id));
CREATE TABLE public.schoolnet_school_student_class_assignments(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),school_id uuid REFERENCES public.schoolnet_schools(id),school_year_id uuid REFERENCES public.school_years(id),class_id uuid REFERENCES public.classes(id),student_id uuid REFERENCES public.profiles(id),status text,revoked_at timestamptz,UNIQUE(class_id,student_id));
CREATE TABLE public.schoolnet_school_teacher_subject_assignments(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),school_id uuid REFERENCES public.schoolnet_schools(id),school_year_id uuid REFERENCES public.school_years(id),class_id uuid REFERENCES public.classes(id),teacher_id uuid REFERENCES public.profiles(id),subject_id uuid,status text,revoked_at timestamptz,UNIQUE(class_id,teacher_id,subject_id));
CREATE TABLE public.parent_links(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),parent_id uuid REFERENCES public.profiles(id),student_id uuid REFERENCES public.profiles(id),UNIQUE(parent_id,student_id));
CREATE TABLE public.schoolnet_student_no_email_requests(student_auth_user_id uuid,status text,activated_at timestamptz);
CREATE TABLE public.courses(id uuid PRIMARY KEY,created_by uuid,class_id uuid);
CREATE TABLE public.course_enrollments(course_id uuid,student_id uuid);
CREATE TABLE public.class_students(class_id uuid,student_id uuid);
CREATE TABLE public.chat_conversations(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),conversation_type text NOT NULL CHECK(conversation_type='direct'),direct_key text UNIQUE,created_by uuid REFERENCES public.profiles(id),
 last_message_at timestamptz,created_at timestamptz NOT NULL DEFAULT now(),updated_at timestamptz NOT NULL DEFAULT now());
CREATE TABLE public.chat_conversation_members(conversation_id uuid REFERENCES public.chat_conversations(id),user_id uuid REFERENCES public.profiles(id),joined_at timestamptz NOT NULL DEFAULT now(),last_read_at timestamptz,archived_at timestamptz,PRIMARY KEY(conversation_id,user_id));
CREATE TABLE public.chat_messages(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),conversation_id uuid REFERENCES public.chat_conversations(id),sender_id uuid REFERENCES public.profiles(id),body text NOT NULL CHECK(char_length(btrim(body)) BETWEEN 1 AND 5000),created_at timestamptz NOT NULL DEFAULT now(),edited_at timestamptz,deleted_at timestamptz);
CREATE TABLE public.chat_message_hidden_for_users(message_id uuid REFERENCES public.chat_messages(id),user_id uuid REFERENCES public.profiles(id),hidden_at timestamptz DEFAULT now(),PRIMARY KEY(message_id,user_id));
CREATE TYPE public.notification_type AS ENUM ('info','warning','success','error');
CREATE TABLE public.notifications(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),user_id uuid REFERENCES public.profiles(id),title text,body text,type public.notification_type,is_read boolean DEFAULT false,created_at timestamptz DEFAULT now(),action_url text CHECK(action_url IS NULL OR action_url~'^/app(/|$)'),event_key text,related_id uuid,read_at timestamptz);
CREATE UNIQUE INDEX idx_notifications_event_unique ON public.notifications(user_id,event_key,related_id) WHERE event_key IS NOT NULL AND related_id IS NOT NULL;
CREATE FUNCTION public.fixture_assert(p_value boolean,p_label text) RETURNS void LANGUAGE plpgsql AS $$ BEGIN IF p_value IS DISTINCT FROM true THEN RAISE EXCEPTION 'ASSERTION FAILED: %',p_label; END IF; END $$;
-- Fixed fixture identities: 101 teacher A, 102 student A, 103 parent A, 104 admin A,
-- 105 teacher B, 106 student B, 107 parent B, 108 school admin B, 109 central admin,
-- 110 parent with misleading legacy child_ids, 111 disabled no-email student.
CREATE FUNCTION public.fixture_id(p integer) RETURNS uuid LANGUAGE sql IMMUTABLE AS $$ SELECT ('00000000-0000-4000-8000-'||lpad(p::text,12,'0'))::uuid $$;
CREATE FUNCTION public.fixture_login(p integer) RETURNS text LANGUAGE sql AS $$
 SELECT set_config('request.jwt.claims',jsonb_build_object('sub',public.fixture_id(p),'role','authenticated','session_id',public.fixture_id(p+1000))::text,true)
$$;
INSERT INTO auth.users(id) SELECT public.fixture_id(x) FROM generate_series(101,111) x;
INSERT INTO auth.sessions(id,user_id) SELECT public.fixture_id(x+1000),public.fixture_id(x) FROM generate_series(101,111) x;
INSERT INTO public.profiles(id,role,full_name,child_ids) VALUES
 (fixture_id(101),'teacher','Teacher A',NULL),(fixture_id(102),'student','Student A',NULL),
 (fixture_id(103),'parent','Parent A',ARRAY[fixture_id(106)]),(fixture_id(104),'school_admin','Admin A',NULL),
 (fixture_id(105),'teacher','Teacher B',NULL),(fixture_id(106),'student','Student B',NULL),
 (fixture_id(107),'parent','Parent B',ARRAY[fixture_id(102)]),(fixture_id(108),'school_admin','Admin B',NULL),
 (fixture_id(109),'admin','Central administrator',NULL),(fixture_id(110),'parent','Unlinked legacy parent',ARRAY[fixture_id(102)]),
 (fixture_id(111),'student','Disabled student',NULL);
INSERT INTO public.schoolnet_schools VALUES (fixture_id(1),'School A','active'),(fixture_id(2),'School B','active');
INSERT INTO public.school_years VALUES(fixture_id(3),'2026-2027',true),(fixture_id(4),'2025-2026',false);
INSERT INTO public.classes VALUES(fixture_id(5),'6e A',fixture_id(1),fixture_id(3),'school'),(fixture_id(6),'6e B',fixture_id(2),fixture_id(3),'school'),(fixture_id(7),'Old',fixture_id(1),fixture_id(4),'school');
INSERT INTO public.schoolnet_school_memberships(school_id,user_id,member_role,status) VALUES
 (fixture_id(1),fixture_id(101),'teacher','active'),(fixture_id(1),fixture_id(102),'student','active'),
 (fixture_id(1),fixture_id(104),'school_admin','active'),(fixture_id(1),fixture_id(111),'student','active'),
 (fixture_id(2),fixture_id(105),'teacher','active'),(fixture_id(2),fixture_id(106),'student','active'),
 (fixture_id(2),fixture_id(108),'school_admin','active');
INSERT INTO public.schoolnet_school_student_class_assignments(id,school_id,school_year_id,class_id,student_id,status) VALUES
 (fixture_id(201),fixture_id(1),fixture_id(3),fixture_id(5),fixture_id(102),'active'),
 (fixture_id(202),fixture_id(2),fixture_id(3),fixture_id(6),fixture_id(106),'active'),
 (fixture_id(203),fixture_id(1),fixture_id(3),fixture_id(5),fixture_id(111),'active');
INSERT INTO public.schoolnet_school_teacher_subject_assignments(id,school_id,school_year_id,class_id,teacher_id,subject_id,status) VALUES
 (fixture_id(211),fixture_id(1),fixture_id(3),fixture_id(5),fixture_id(101),fixture_id(301),'active'),
 (fixture_id(212),fixture_id(1),fixture_id(3),fixture_id(5),fixture_id(101),fixture_id(302),'active'),
 (fixture_id(213),fixture_id(2),fixture_id(3),fixture_id(6),fixture_id(105),fixture_id(301),'active'),
 (fixture_id(214),fixture_id(1),fixture_id(4),fixture_id(7),fixture_id(101),fixture_id(301),'active');
INSERT INTO public.parent_links(id,parent_id,student_id) VALUES(fixture_id(221),fixture_id(103),fixture_id(102)),(fixture_id(222),fixture_id(107),fixture_id(106));
UPDATE auth.users SET raw_app_meta_data='{"schoolnet_no_email_student":true}' WHERE id=fixture_id(111);
INSERT INTO public.schoolnet_student_no_email_requests VALUES(fixture_id(111),'pending',NULL);
INSERT INTO public.chat_conversations(id,conversation_type,direct_key,created_by) VALUES(fixture_id(401),'direct',fixture_id(101)::text||':'||fixture_id(105)::text,fixture_id(101));
INSERT INTO public.chat_conversation_members(conversation_id,user_id) VALUES(fixture_id(401),fixture_id(101)),(fixture_id(401),fixture_id(105));
INSERT INTO public.chat_messages(id,conversation_id,sender_id,body) VALUES(fixture_id(402),fixture_id(401),fixture_id(101),'Legacy message preserved');

CREATE FUNCTION schoolnet_private.s4e1_student_account_enabled(p_student uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $f$
 SELECT EXISTS(
 SELECT 1 FROM auth.users u JOIN public.profiles p ON p.id=u.id AND p.role::text='student'
 WHERE u.id=p_student AND u.deleted_at IS NULL AND NOT u.is_anonymous
 AND (u.banned_until IS NULL OR u.banned_until<=statement_timestamp())
 AND (
   (u.raw_app_meta_data->'schoolnet_no_email_student' IS DISTINCT FROM 'true'::jsonb
    AND NOT EXISTS(SELECT 1 FROM public.schoolnet_student_no_email_requests i WHERE i.student_auth_user_id=u.id))
   OR EXISTS(SELECT 1 FROM public.schoolnet_student_no_email_requests i WHERE i.student_auth_user_id=u.id AND i.status='enabled' AND i.activated_at IS NOT NULL)
 ))
$f$;

CREATE FUNCTION schoolnet_private.s4e1_student_current(p_student uuid)
RETURNS TABLE(student_id uuid,school_id uuid,class_id uuid,year_id uuid,student_name text,school_name text,class_name text,year_name text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $f$
 WITH active AS MATERIALIZED(
 SELECT a.* FROM public.schoolnet_school_student_class_assignments a JOIN public.school_years y ON y.id=a.school_year_id AND y.is_current
 WHERE a.student_id=p_student AND a.status='active' AND a.revoked_at IS NULL
 )
 SELECT a.student_id,a.school_id,a.class_id,a.school_year_id,COALESCE(NULLIF(btrim(p.full_name),''),'Apprenant'),
 sc.name,c.name,y.name
 FROM active a JOIN public.schoolnet_schools sc ON sc.id=a.school_id AND sc.status='active'
 JOIN public.school_years y ON y.id=a.school_year_id AND y.is_current
 JOIN public.classes c ON c.id=a.class_id AND c.school_id=a.school_id AND c.school_year_id=a.school_year_id AND c.learning_context='school'
 JOIN public.profiles p ON p.id=a.student_id AND p.role::text='student'
 JOIN public.schoolnet_school_memberships m ON m.school_id=a.school_id AND m.user_id=a.student_id AND m.member_role='student' AND m.status='active' AND m.revoked_at IS NULL
 WHERE (SELECT count(*) FROM active)=1 AND (SELECT count(*) FROM public.school_years WHERE is_current)=1
 AND schoolnet_private.s4e1_student_account_enabled(p_student)
$f$;


CREATE OR REPLACE FUNCTION public.chat_is_member(p_conversation_id uuid, p_user_id uuid DEFAULT auth.uid())
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
  SELECT COALESCE(
    auth.uid() IS NOT NULL
    AND (
      p_user_id=auth.uid()
      OR public.is_admin()
    )
    AND EXISTS(
      SELECT 1
      FROM public.chat_conversation_members m
      WHERE m.conversation_id=p_conversation_id
        AND m.user_id=p_user_id
    ),
    false
  );
$function$;

CREATE OR REPLACE FUNCTION public.chat_parent_is_linked_to_student(p_parent_id uuid, p_student_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
  SELECT COALESCE(
    auth.uid() IS NOT NULL
    AND (
      auth.uid()=p_parent_id
      OR auth.uid()=p_student_id
      OR public.is_admin()
    )
    AND EXISTS(
      SELECT 1 FROM public.profiles parent_profile
      WHERE parent_profile.id=p_parent_id
        AND parent_profile.role::text='parent'
        AND p_student_id=ANY(
          COALESCE(parent_profile.child_ids,ARRAY[]::uuid[])
        )
    ),
    false
  );
$function$;

CREATE OR REPLACE FUNCTION public.chat_teacher_teaches_student(p_teacher_id uuid, p_student_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
  SELECT COALESCE(
    auth.uid() IS NOT NULL
    AND (
      auth.uid()=p_teacher_id
      OR auth.uid()=p_student_id
      OR public.is_admin()
      OR EXISTS(
        SELECT 1
        FROM public.profiles parent_profile
        WHERE parent_profile.id=auth.uid()
          AND parent_profile.role::text='parent'
          AND p_student_id=ANY(
            COALESCE(parent_profile.child_ids,ARRAY[]::uuid[])
          )
      )
    )
    AND EXISTS(
      SELECT 1
      FROM public.courses c
      WHERE c.created_by=p_teacher_id
        AND (
          EXISTS(
            SELECT 1 FROM public.course_enrollments ce
            WHERE ce.course_id=c.id
              AND ce.student_id=p_student_id
          )
          OR (
            c.class_id IS NOT NULL
            AND EXISTS(
              SELECT 1 FROM public.class_students cs
              WHERE cs.class_id=c.class_id
                AND cs.student_id=p_student_id
            )
          )
        )
    ),
    false
  );
$function$;

CREATE OR REPLACE FUNCTION public.chat_can_contact(p_target_user_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_me uuid := auth.uid();

  v_my_role text;
  v_target_role text;
begin

  if v_me is null then
    return false;
  end if;

  if p_target_user_id is null then
    return false;
  end if;

  if p_target_user_id = v_me then
    return false;
  end if;


  select role::text
  into v_my_role
  from public.profiles
  where id = v_me;


  select role::text
  into v_target_role
  from public.profiles
  where id = p_target_user_id;


  if v_my_role is null
     or v_target_role is null then
    return false;
  end if;


  -- -----------------------------------------------------
  -- ADMIN
  -- -----------------------------------------------------

  if v_my_role = 'admin'
     or v_target_role = 'admin' then
    return true;
  end if;


  -- -----------------------------------------------------
  -- ENSEIGNANT <-> ENSEIGNANT
  -- -----------------------------------------------------

  if v_my_role = 'teacher'
     and v_target_role = 'teacher' then
    return true;
  end if;


  -- -----------------------------------------------------
  -- PARENT <-> ENFANT
  -- -----------------------------------------------------

  if v_my_role = 'parent'
     and v_target_role = 'student' then

    return public.chat_parent_is_linked_to_student(
      v_me,
      p_target_user_id
    );

  end if;


  if v_my_role = 'student'
     and v_target_role = 'parent' then

    return public.chat_parent_is_linked_to_student(
      p_target_user_id,
      v_me
    );

  end if;


  -- -----------------------------------------------------
  -- ENSEIGNANT <-> ÉLÈVE
  -- -----------------------------------------------------

  if v_my_role = 'teacher'
     and v_target_role = 'student' then

    return public.chat_teacher_teaches_student(
      v_me,
      p_target_user_id
    );

  end if;


  if v_my_role = 'student'
     and v_target_role = 'teacher' then

    return public.chat_teacher_teaches_student(
      p_target_user_id,
      v_me
    );

  end if;


  -- -----------------------------------------------------
  -- ENSEIGNANT <-> PARENT
  -- -----------------------------------------------------

  if v_my_role = 'teacher'
     and v_target_role = 'parent' then

    return exists (
      select 1
      from public.profiles parent_profile
      cross join lateral unnest(
        coalesce(
          parent_profile.child_ids,
          array[]::uuid[]
        )
      ) child(student_id)

      where parent_profile.id = p_target_user_id

        and public.chat_teacher_teaches_student(
          v_me,
          child.student_id
        )
    );

  end if;


  if v_my_role = 'parent'
     and v_target_role = 'teacher' then

    return exists (
      select 1
      from public.profiles parent_profile
      cross join lateral unnest(
        coalesce(
          parent_profile.child_ids,
          array[]::uuid[]
        )
      ) child(student_id)

      where parent_profile.id = v_me

        and public.chat_teacher_teaches_student(
          p_target_user_id,
          child.student_id
        )
    );

  end if;


  -- Tout le reste est refusé.
  return false;

end;
$function$;

CREATE OR REPLACE FUNCTION public.chat_available_contacts()
 RETURNS TABLE(id uuid, full_name text, role text, class_name text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select
    p.id,

    coalesce(
      nullif(btrim(p.full_name), ''),
      'Utilisateur'
    ) as full_name,

    p.role::text as role,

    p.class_name

  from public.profiles p

  where p.id <> auth.uid()

    and public.chat_can_contact(
      p.id
    )

  order by
    case p.role::text
      when 'admin' then 1
      when 'teacher' then 2
      when 'parent' then 3
      when 'student' then 4
      else 5
    end,

    lower(
      coalesce(
        p.full_name,
        ''
      )
    );
$function$;

CREATE OR REPLACE FUNCTION public.chat_conversation_list()
 RETURNS TABLE(conversation_id uuid, conversation_type text, contact_id uuid, contact_name text, contact_role text, contact_class_name text, contact_avatar_url text, last_message_id uuid, last_message_body text, last_message_sender_id uuid, last_message_at timestamp with time zone, last_message_is_mine boolean, unread_count bigint, last_read_at timestamp with time zone, archived_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  with my_conversations as (
    select
      c.id as conversation_id,
      c.conversation_type,
      c.created_at as conversation_created_at,
      c.last_message_at,
      cm.joined_at,
      cm.last_read_at,
      cm.archived_at
    from public.chat_conversations c
    join public.chat_conversation_members cm
      on cm.conversation_id = c.id
    where cm.user_id = auth.uid()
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

      p.class_name as contact_class_name,

      p.avatar_url as contact_avatar_url

    from my_conversations mc

    join public.chat_conversation_members other_member
      on other_member.conversation_id = mc.conversation_id
     and other_member.user_id <> auth.uid()

    join public.profiles p
      on p.id = other_member.user_id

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

      -- On ne compte jamais nos propres messages
      and m.sender_id <> auth.uid()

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
    and exists (
      select 1
      from public.chat_conversation_members cm
      where cm.conversation_id = p_conversation_id
        and cm.user_id = auth.uid()
    )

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

CREATE OR REPLACE FUNCTION public.chat_get_or_create_direct_conversation(p_target_user_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_me uuid := auth.uid();
  v_direct_key text;
  v_conversation_id uuid;
begin

  if v_me is null then
    raise exception 'Utilisateur non authentifié';
  end if;


  if p_target_user_id is null then
    raise exception 'Destinataire obligatoire';
  end if;


  if p_target_user_id = v_me then
    raise exception 'Impossible de créer une conversation avec soi-même';
  end if;


  if not public.chat_can_contact(p_target_user_id) then
    raise exception 'Vous n''êtes pas autorisé à contacter cet utilisateur';
  end if;


  v_direct_key :=
    least(
      v_me::text,
      p_target_user_id::text
    )
    || ':'
    ||
    greatest(
      v_me::text,
      p_target_user_id::text
    );


  insert into public.chat_conversations (
    conversation_type,
    direct_key,
    created_by
  )
  values (
    'direct',
    v_direct_key,
    v_me
  )
  on conflict (direct_key)
  do update
  set updated_at =
    public.chat_conversations.updated_at

  returning id
  into v_conversation_id;


  insert into public.chat_conversation_members (
    conversation_id,
    user_id
  )
  values
    (
      v_conversation_id,
      v_me
    ),
    (
      v_conversation_id,
      p_target_user_id
    )
  on conflict do nothing;


  return v_conversation_id;

end;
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
    and user_id = v_user_id;

  return found;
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
    and user_id = v_user_id;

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
  if not exists (
    select 1
    from public.chat_conversation_members cm
    where cm.conversation_id = v_conversation_id
      and cm.user_id = v_user_id
  ) then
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
    and exists (
      select 1
      from public.chat_conversation_members cm
      where cm.conversation_id = m.conversation_id
        and cm.user_id = v_user_id
    );

  return found;
end;
$function$;

CREATE OR REPLACE FUNCTION public.chat_touch_conversation()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin

  update public.chat_conversations
  set
    last_message_at = new.created_at,
    updated_at = now()
  where id = new.conversation_id;

  return new;

end;
$function$;

CREATE OR REPLACE FUNCTION public.chat_unarchive_conversation_on_new_message()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  update public.chat_conversation_members
  set archived_at = null
  where conversation_id = new.conversation_id
    and archived_at is not null;

  return new;
end;
$function$;


CREATE TRIGGER trg_chat_touch_conversation AFTER INSERT ON public.chat_messages FOR EACH ROW EXECUTE FUNCTION public.chat_touch_conversation();
CREATE TRIGGER trg_chat_unarchive_conversation_on_new_message AFTER INSERT ON public.chat_messages FOR EACH ROW EXECUTE FUNCTION public.chat_unarchive_conversation_on_new_message();
ALTER TABLE public.chat_conversations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.chat_conversation_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.chat_messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.chat_message_hidden_for_users ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;
CREATE POLICY chat_conversations_select_member ON public.chat_conversations FOR SELECT TO authenticated USING(public.chat_is_member(id,auth.uid()));
CREATE POLICY chat_members_select_conversation ON public.chat_conversation_members FOR SELECT TO authenticated USING(public.chat_is_member(conversation_id,auth.uid()));
CREATE POLICY chat_members_update_self ON public.chat_conversation_members FOR UPDATE TO authenticated USING(user_id=auth.uid()) WITH CHECK(user_id=auth.uid());
CREATE POLICY chat_messages_select_member ON public.chat_messages FOR SELECT TO authenticated USING(public.chat_is_member(conversation_id,auth.uid()));
CREATE POLICY chat_messages_insert_member ON public.chat_messages FOR INSERT TO authenticated WITH CHECK(sender_id=auth.uid() AND public.chat_is_member(conversation_id,auth.uid()));
CREATE POLICY notifications_select_own_or_admin ON public.notifications FOR SELECT TO authenticated USING(user_id=auth.uid() OR public.is_admin());
CREATE POLICY notifications_update_own_or_admin ON public.notifications FOR UPDATE TO authenticated USING(user_id=auth.uid() OR public.is_admin()) WITH CHECK(user_id=auth.uid() OR public.is_admin());
CREATE POLICY notifications_insert_admin_only ON public.notifications FOR INSERT TO authenticated WITH CHECK(public.is_admin());
CREATE POLICY notifications_delete_admin_only ON public.notifications FOR DELETE TO authenticated USING(public.is_admin());
GRANT ALL ON public.chat_conversations,public.chat_conversation_members,public.chat_messages TO authenticated;
GRANT SELECT,INSERT,DELETE ON public.notifications TO authenticated;
GRANT UPDATE(is_read) ON public.notifications TO authenticated;
