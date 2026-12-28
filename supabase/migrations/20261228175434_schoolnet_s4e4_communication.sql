-- SCHOOLNET V9 S4-E.4 A/B/C candidate only. No production authorization.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='90s';
DO $$ BEGIN
 IF to_regprocedure('schoolnet_private.s4e3_session_ok()') IS NULL OR to_regprocedure('public.class_post_feed(uuid,integer,integer)') IS NULL OR to_regclass('schoolnet_private.s4e2_live_sessions') IS NULL OR to_regclass('public.idx_notifications_event_unique') IS NULL THEN RAISE EXCEPTION 'S4E4_BASELINE_MISMATCH'; END IF;
END $$;

-- Existing classes and post/receipt storage are reused. Historical scope is never promoted.
CREATE FUNCTION schoolnet_private.s4e4_legacy_class(p_class uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT EXISTS(SELECT 1 FROM public.classes c WHERE c.id=p_class AND c.learning_context<>'school')
$$;
CREATE FUNCTION schoolnet_private.s4e4_legacy_post(p_post uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT EXISTS(SELECT 1 FROM public.class_posts p WHERE p.id=p_post AND schoolnet_private.s4e4_legacy_class(p.class_id))
$$;
CREATE FUNCTION schoolnet_private.s4e4_member(p_class uuid,p_user uuid,p_roles text[],p_child uuid DEFAULT NULL)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog SET join_collapse_limit=1 SET from_collapse_limit=1 AS $$
 SELECT EXISTS(SELECT 1 FROM schoolnet_private.s4e3_people v WHERE v.class_id=p_class AND v.user_id=p_user AND v.member_role=ANY(p_roles)
 AND (p_child IS NULL OR v.child_id=p_child))
$$;
CREATE FUNCTION schoolnet_private.s4e4_post_allowed(p_post uuid,p_actor uuid,p_mode text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog SET join_collapse_limit=1 SET from_collapse_limit=1 AS $$
 SELECT EXISTS(
 SELECT 1 FROM public.class_posts p WHERE p.id=p_post AND p.deleted_at IS NULL
 AND (
 (p_mode='manage' AND ((p.author_id=p_actor AND schoolnet_private.s4e4_member(p.class_id,p_actor,ARRAY['teacher','school_admin'])) OR schoolnet_private.s4e4_member(p.class_id,p_actor,ARRAY['school_admin'])))
 OR (p_mode='read' AND p.archived_at IS NULL AND (
 schoolnet_private.s4e4_member(p.class_id,p_actor,ARRAY['teacher','school_admin'])
 OR (p.published_at<=statement_timestamp() AND (p.expires_at IS NULL OR p.expires_at>statement_timestamp()) AND (
 (p.audience IN('students','students_and_parents') AND schoolnet_private.s4e4_member(p.class_id,p_actor,ARRAY['student']))
 OR (p.audience IN('parents','students_and_parents') AND schoolnet_private.s4e4_member(p.class_id,p_actor,ARRAY['parent']))))))
 ))
$$;

-- School scopes require a current session, not legacy author/admin privileges.


CREATE OR REPLACE FUNCTION public.class_post_can_publish(p_class_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
 SELECT CASE WHEN NOT schoolnet_private.s4e4_legacy_class(p_class_id) THEN (schoolnet_private.s4e3_session_ok() AND schoolnet_private.s4e4_member(p_class_id,auth.uid(),ARRAY['teacher','school_admin'])) ELSE (select
    auth.uid() is not null
    and (
      public.is_admin()

      or exists (
        select 1
        from public.class_teachers ct
        where ct.class_id = p_class_id
          and ct.teacher_id = auth.uid()
      )
    )) END;
$function$;

CREATE OR REPLACE FUNCTION public.class_post_can_read(p_post_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
 SELECT CASE WHEN NOT schoolnet_private.s4e4_legacy_post(p_post_id) THEN (schoolnet_private.s4e3_session_ok() AND schoolnet_private.s4e4_post_allowed(p_post_id,auth.uid(),'read')) ELSE (select exists (
    select 1
    from public.class_posts p
    where p.id = p_post_id

      and p.deleted_at is null
      and p.archived_at is null

      and (
        -- Admin
        public.is_admin()

        -- Auteur
        or p.author_id = auth.uid()

        -- Enseignant affecté à la classe
        or exists (
          select 1
          from public.class_teachers ct
          where ct.class_id = p.class_id
            and ct.teacher_id = auth.uid()
        )

        -- Élève de la classe
        or (
          p.audience in (
            'students',
            'students_and_parents'
          )

          and p.published_at <= now()

          and (
            p.expires_at is null
            or p.expires_at > now()
          )

          and exists (
            select 1
            from public.class_students cs
            where cs.class_id = p.class_id
              and cs.student_id = auth.uid()
          )
        )

        -- Parent d'un élève de la classe
        or (
          p.audience in (
            'parents',
            'students_and_parents'
          )

          and p.published_at <= now()

          and (
            p.expires_at is null
            or p.expires_at > now()
          )

          and exists (
            select 1
            from public.class_students cs
            where cs.class_id = p.class_id
              and public.is_linked_parent_of(
                cs.student_id
              )
          )
        )
      )
  )) END;
$function$;

CREATE OR REPLACE FUNCTION public.class_post_can_manage(p_post_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
 SELECT CASE WHEN NOT schoolnet_private.s4e4_legacy_post(p_post_id) THEN (schoolnet_private.s4e3_session_ok() AND schoolnet_private.s4e4_post_allowed(p_post_id,auth.uid(),'manage')) ELSE (select exists (
    select 1
    from public.class_posts p
    where p.id = p_post_id
      and (
        public.is_admin()

        or p.author_id = auth.uid()

        or exists (
          select 1
          from public.class_teachers ct
          where ct.class_id = p.class_id
            and ct.teacher_id = auth.uid()
        )
      )
  )) END;
$function$;

CREATE OR REPLACE FUNCTION public.class_post_publishable_classes()
 RETURNS TABLE(class_id uuid, class_name text, school_year text, school_year_id uuid)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select
    c.id,
    CASE WHEN c.learning_context='school' THEN c.name||' · '|| (SELECT s.name FROM public.schoolnet_schools s WHERE s.id=c.school_id) ELSE c.name END,
    c.school_year,
    c.school_year_id
  from public.classes c
  where
    public.class_post_can_publish(c.id)

  order by
    c.school_year desc,
    c.name asc;
$function$;

CREATE OR REPLACE FUNCTION public.class_post_feed(p_class_id uuid DEFAULT NULL::uuid, p_limit integer DEFAULT 50, p_offset integer DEFAULT 0)
 RETURNS TABLE(id uuid, class_id uuid, class_name text, school_year text, author_id uuid, author_name text, author_role text, author_avatar_url text, title text, body text, audience text, priority text, post_type text, is_pinned boolean, published_at timestamp with time zone, expires_at timestamp with time zone, created_at timestamp with time zone, updated_at timestamp with time zone, is_read boolean, read_at timestamp with time zone, read_count bigint, can_edit boolean, can_manage boolean)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$

  select
    p.id,
    p.class_id,
    CASE WHEN c.learning_context='school' THEN c.name||' · '||(SELECT s.name FROM public.schoolnet_schools s WHERE s.id=c.school_id) ELSE c.name END as class_name,
    c.school_year,

    p.author_id,

    coalesce(
      nullif(trim(pr.full_name), ''),
      'Utilisateur'
    ) as author_name,

    pr.role::text as author_role,
    pr.avatar_url as author_avatar_url,

    p.title,
    p.body,
    p.audience,
    p.priority,
    p.post_type,

    p.is_pinned,

    p.published_at,
    p.expires_at,
    p.created_at,
    p.updated_at,

    exists (
      select 1
      from public.class_post_reads r
      where r.post_id = p.id
        and r.user_id = auth.uid()
    ) as is_read,

    (
      select r.read_at
      from public.class_post_reads r
      where r.post_id = p.id
        and r.user_id = auth.uid()
    ) as read_at,

    case
      when public.class_post_can_manage(p.id)
      then (
        select count(*)::bigint
        from public.class_post_reads r
        where r.post_id = p.id
      )
      else null::bigint
    end as read_count,

    (CASE WHEN c.learning_context='school' THEN public.class_post_can_manage(p.id) ELSE public.is_admin() OR p.author_id=auth.uid() END) as can_edit,

    public.class_post_can_manage(p.id)
      as can_manage

  from public.class_posts p

  join public.classes c
    on c.id = p.class_id

  join public.profiles pr
    on pr.id = p.author_id

  where
    p.deleted_at is null

    and p.archived_at is null

    and public.class_post_can_read(p.id)

    and (
      p_class_id is null
      or p.class_id = p_class_id
    )

  order by
    p.is_pinned desc,
    p.published_at desc,
    p.created_at desc

  limit least(
    greatest(p_limit, 1),
    100
  )

  offset greatest(
    p_offset,
    0
  );

$function$;

CREATE OR REPLACE FUNCTION public.class_post_archive_feed(p_class_id uuid DEFAULT NULL::uuid, p_limit integer DEFAULT 50, p_offset integer DEFAULT 0)
 RETURNS TABLE(id uuid, class_id uuid, class_name text, school_year text, author_id uuid, author_name text, author_role text, author_avatar_url text, title text, body text, audience text, priority text, post_type text, is_pinned boolean, published_at timestamp with time zone, expires_at timestamp with time zone, created_at timestamp with time zone, updated_at timestamp with time zone, archived_at timestamp with time zone, is_read boolean, read_at timestamp with time zone, read_count bigint, can_edit boolean, can_manage boolean)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$

  select
    p.id,
    p.class_id,
    CASE WHEN c.learning_context='school' THEN c.name||' · '||(SELECT s.name FROM public.schoolnet_schools s WHERE s.id=c.school_id) ELSE c.name END as class_name,
    c.school_year,

    p.author_id,

    coalesce(
      nullif(trim(pr.full_name), ''),
      'Utilisateur'
    ) as author_name,

    pr.role::text as author_role,
    pr.avatar_url as author_avatar_url,

    p.title,
    p.body,
    p.audience,
    p.priority,
    p.post_type,

    p.is_pinned,

    p.published_at,
    p.expires_at,
    p.created_at,
    p.updated_at,
    p.archived_at,

    exists (
      select 1
      from public.class_post_reads r
      where r.post_id = p.id
        and r.user_id = auth.uid()
    ) as is_read,

    (
      select r.read_at
      from public.class_post_reads r
      where r.post_id = p.id
        and r.user_id = auth.uid()
    ) as read_at,

    (
      select count(*)::bigint
      from public.class_post_reads r
      where r.post_id = p.id
    ) as read_count,

    (CASE WHEN c.learning_context='school' THEN public.class_post_can_manage(p.id) ELSE public.is_admin() OR p.author_id=auth.uid() END) as can_edit,

    (CASE WHEN c.learning_context='school' THEN public.class_post_can_manage(p.id) ELSE public.is_admin() OR p.author_id=auth.uid() END) as can_manage

  from public.class_posts p

  join public.classes c
    on c.id = p.class_id

  join public.profiles pr
    on pr.id = p.author_id

  where
    p.deleted_at is null

    and p.archived_at is not null

    -- Une archive est privée à son auteur,
    -- sauf pour l'administrateur.
    and (CASE WHEN c.learning_context='school' THEN public.class_post_can_manage(p.id) ELSE public.is_admin() OR p.author_id=auth.uid() END)

    and (
      p_class_id is null
      or p.class_id = p_class_id
    )

  order by
    p.archived_at desc,
    p.updated_at desc

  limit least(
    greatest(p_limit, 1),
    100
  )

  offset greatest(
    p_offset,
    0
  );

$function$;

CREATE OR REPLACE FUNCTION public.class_post_create(p_class_id uuid, p_title text, p_body text, p_audience text DEFAULT 'students_and_parents'::text, p_priority text DEFAULT 'normal'::text, p_post_type text DEFAULT 'announcement'::text, p_is_pinned boolean DEFAULT false, p_published_at timestamp with time zone DEFAULT now(), p_expires_at timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_user_id uuid := auth.uid();
  v_post_id uuid;
begin
  if v_user_id is null then
    raise exception 'Utilisateur non authentifié';
  end if;

  if not public.class_post_can_publish(
    p_class_id
  ) then
    raise exception
      'Vous ne pouvez pas publier dans cette classe';
  end if;

  IF NOT schoolnet_private.s4e4_legacy_class(p_class_id) AND (p_title IS NULL OR p_body IS NULL OR char_length(btrim(p_title))>180 OR char_length(btrim(p_body))>10000 OR p_published_at IS NULL OR p_audience IS NULL OR p_priority IS NULL OR p_post_type IS NULL OR p_is_pinned IS NULL) THEN
    RAISE EXCEPTION 'S4E4_INVALID_POST' USING ERRCODE='22023';
  END IF;
  if char_length(trim(p_title)) = 0 then
    raise exception
      'Le titre est obligatoire';
  end if;

  if char_length(trim(p_body)) = 0 then
    raise exception
      'Le contenu est obligatoire';
  end if;

  if p_audience not in (
    'students',
    'parents',
    'students_and_parents'
  ) then
    raise exception
      'Audience invalide';
  end if;

  if p_priority not in (
    'normal',
    'important',
    'urgent'
  ) then
    raise exception
      'Priorité invalide';
  end if;

  if p_post_type not in (
    'announcement',
    'academic',
    'homework',
    'event',
    'reminder'
  ) then
    raise exception
      'Type de publication invalide';
  end if;

  if
    p_expires_at is not null
    and p_expires_at <= p_published_at
  then
    raise exception
      'La date d''expiration doit être postérieure à la publication';
  end if;

  insert into public.class_posts (
    class_id,
    author_id,
    title,
    body,
    audience,
    priority,
    post_type,
    is_pinned,
    published_at,
    expires_at
  )
  values (
    p_class_id,
    v_user_id,
    trim(p_title),
    trim(p_body),
    p_audience,
    p_priority,
    p_post_type,
    p_is_pinned,
    p_published_at,
    p_expires_at
  )
  returning id
  into v_post_id;

  return v_post_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.class_post_update(p_post_id uuid, p_title text, p_body text, p_audience text, p_priority text, p_post_type text, p_is_pinned boolean, p_published_at timestamp with time zone, p_expires_at timestamp with time zone)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_user_id uuid := auth.uid();
  v_class_id uuid;
  v_author_id uuid;
begin
  if v_user_id is null then
    raise exception 'Utilisateur non authentifié';
  end if;

  select
    p.class_id,
    p.author_id
  into
    v_class_id,
    v_author_id
  from public.class_posts p
  where p.id = p_post_id
    and p.deleted_at is null;

  if v_class_id is null then
    return false;
  end if;

  if not (CASE WHEN NOT schoolnet_private.s4e4_legacy_post(p_post_id) THEN (schoolnet_private.s4e3_session_ok() AND schoolnet_private.s4e4_post_allowed(p_post_id,auth.uid(),'manage')) ELSE public.is_admin() OR v_author_id=v_user_id END) then
    return false;
  end if;

  if
    not public.is_admin()
    and not public.class_post_can_publish(
      v_class_id
    )
  then
    return false;
  end if;

  IF NOT schoolnet_private.s4e4_legacy_class(v_class_id) AND (p_title IS NULL OR p_body IS NULL OR char_length(btrim(p_title))>180 OR char_length(btrim(p_body))>10000 OR p_published_at IS NULL OR p_audience IS NULL OR p_priority IS NULL OR p_post_type IS NULL OR p_is_pinned IS NULL) THEN
    RAISE EXCEPTION 'S4E4_INVALID_POST' USING ERRCODE='22023';
  END IF;
  if char_length(trim(p_title)) = 0 then
    raise exception
      'Le titre est obligatoire';
  end if;

  if char_length(trim(p_body)) = 0 then
    raise exception
      'Le contenu est obligatoire';
  end if;

  if p_audience not in (
    'students',
    'parents',
    'students_and_parents'
  ) then
    raise exception
      'Audience invalide';
  end if;

  if p_priority not in (
    'normal',
    'important',
    'urgent'
  ) then
    raise exception
      'Priorité invalide';
  end if;

  if p_post_type not in (
    'announcement',
    'academic',
    'homework',
    'event',
    'reminder'
  ) then
    raise exception
      'Type de publication invalide';
  end if;

  if
    p_expires_at is not null
    and p_expires_at <= p_published_at
  then
    raise exception
      'La date d''expiration doit être postérieure à la publication';
  end if;

  update public.class_posts
  set
    title = trim(p_title),
    body = trim(p_body),
    audience = p_audience,
    priority = p_priority,
    post_type = p_post_type,
    is_pinned = p_is_pinned,
    published_at = p_published_at,
    expires_at = p_expires_at
  where id = p_post_id AND (schoolnet_private.s4e4_legacy_post(p_post_id) OR (schoolnet_private.s4e3_session_ok() AND schoolnet_private.s4e4_post_allowed(p_post_id,auth.uid(),'manage')));

  return found;
end;
$function$;

CREATE OR REPLACE FUNCTION public.class_post_archive(p_post_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_user_id uuid := auth.uid();
  v_author_id uuid;
  v_deleted_at timestamptz;
begin
  if v_user_id is null then
    raise exception 'Utilisateur non authentifié';
  end if;

  IF NOT schoolnet_private.s4e4_legacy_post(p_post_id) AND NOT (schoolnet_private.s4e3_session_ok() AND schoolnet_private.s4e4_post_allowed(p_post_id,auth.uid(),'manage')) THEN
    RAISE EXCEPTION 'S4E4_UNAVAILABLE' USING ERRCODE='42501';
  END IF;

  select
    p.author_id,
    p.deleted_at
  into
    v_author_id,
    v_deleted_at
  from public.class_posts p
  where p.id = p_post_id;

  if not found then
    raise exception 'Publication introuvable';
  end if;

  if v_deleted_at is not null then
    raise exception 'Une publication supprimée ne peut pas être archivée';
  end if;

  if not (CASE WHEN NOT schoolnet_private.s4e4_legacy_post(p_post_id) THEN (schoolnet_private.s4e3_session_ok() AND schoolnet_private.s4e4_post_allowed(p_post_id,auth.uid(),'manage')) ELSE public.is_admin() OR v_author_id=v_user_id END) then
    raise exception 'Vous ne pouvez pas archiver cette publication';
  end if;

  update public.class_posts
  set
    archived_at = coalesce(archived_at, now()),
    updated_at = now()
  where id = p_post_id
    and deleted_at is null AND (schoolnet_private.s4e4_legacy_post(p_post_id) OR (schoolnet_private.s4e3_session_ok() AND schoolnet_private.s4e4_post_allowed(p_post_id,auth.uid(),'manage')));

  return found;
end;
$function$;

CREATE OR REPLACE FUNCTION public.class_post_restore(p_post_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_user_id uuid := auth.uid();
  v_author_id uuid;
  v_deleted_at timestamptz;
begin
  if v_user_id is null then
    raise exception 'Utilisateur non authentifié';
  end if;

  IF NOT schoolnet_private.s4e4_legacy_post(p_post_id) AND NOT (schoolnet_private.s4e3_session_ok() AND schoolnet_private.s4e4_post_allowed(p_post_id,auth.uid(),'manage')) THEN
    RAISE EXCEPTION 'S4E4_UNAVAILABLE' USING ERRCODE='42501';
  END IF;

  select
    p.author_id,
    p.deleted_at
  into
    v_author_id,
    v_deleted_at
  from public.class_posts p
  where p.id = p_post_id;

  if not found then
    raise exception 'Publication introuvable';
  end if;

  if v_deleted_at is not null then
    raise exception 'Une publication supprimée ne peut pas être restaurée depuis les archives';
  end if;

  if not (CASE WHEN NOT schoolnet_private.s4e4_legacy_post(p_post_id) THEN (schoolnet_private.s4e3_session_ok() AND schoolnet_private.s4e4_post_allowed(p_post_id,auth.uid(),'manage')) ELSE public.is_admin() OR v_author_id=v_user_id END) then
    raise exception 'Vous ne pouvez pas restaurer cette publication';
  end if;

  update public.class_posts
  set
    archived_at = null,
    updated_at = now()
  where id = p_post_id
    and deleted_at is null AND (schoolnet_private.s4e4_legacy_post(p_post_id) OR (schoolnet_private.s4e3_session_ok() AND schoolnet_private.s4e4_post_allowed(p_post_id,auth.uid(),'manage')));

  return found;
end;
$function$;

CREATE OR REPLACE FUNCTION public.class_post_delete(p_post_id uuid)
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

  update public.class_posts p
  set deleted_at = now()
  where p.id = p_post_id
    and p.deleted_at is null

    and (CASE WHEN NOT schoolnet_private.s4e4_legacy_post(p_post_id) THEN (schoolnet_private.s4e3_session_ok() AND schoolnet_private.s4e4_post_allowed(p_post_id,auth.uid(),'manage')) ELSE public.is_admin() OR p.author_id=v_user_id END);

  return found;
end;
$function$;

-- Raw legacy API remains valid, official content and receipts are exclusively checked RPCs.
ALTER POLICY class_posts_select_authorized ON public.class_posts USING(schoolnet_private.s4e4_legacy_class(class_id) AND public.class_post_can_read(id));
ALTER POLICY class_posts_insert_admin_teacher ON public.class_posts WITH CHECK(schoolnet_private.s4e4_legacy_class(class_id) AND author_id=auth.uid() AND public.class_post_can_publish(class_id));
ALTER POLICY class_posts_update_author_admin ON public.class_posts USING(schoolnet_private.s4e4_legacy_class(class_id) AND (public.is_admin() OR author_id=auth.uid())) WITH CHECK(schoolnet_private.s4e4_legacy_class(class_id) AND (public.is_admin() OR (author_id=auth.uid() AND public.class_post_can_publish(class_id))));
ALTER POLICY class_post_reads_select_authorized ON public.class_post_reads USING(schoolnet_private.s4e4_legacy_post(post_id) AND (user_id=auth.uid() OR public.class_post_can_manage(post_id)));
ALTER POLICY class_post_reads_insert_self ON public.class_post_reads WITH CHECK(schoolnet_private.s4e4_legacy_post(post_id) AND user_id=auth.uid() AND public.class_post_can_read(post_id));
ALTER POLICY class_post_reads_update_self ON public.class_post_reads USING(schoolnet_private.s4e4_legacy_post(post_id) AND user_id=auth.uid()) WITH CHECK(schoolnet_private.s4e4_legacy_post(post_id) AND user_id=auth.uid() AND public.class_post_can_read(post_id));

-- Generic, deduplicated notices; past publications remain untouched.
CREATE FUNCTION schoolnet_private.s4e4_class_notice() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog SET join_collapse_limit=1 SET from_collapse_limit=1 AS $$
BEGIN
 IF schoolnet_private.s4e4_legacy_class(NEW.class_id) OR NEW.archived_at IS NOT NULL OR NEW.deleted_at IS NOT NULL OR (NEW.expires_at IS NOT NULL AND NEW.expires_at<=statement_timestamp()) THEN RETURN NEW; END IF;
 IF TG_OP='UPDATE' AND (OLD.audience,OLD.published_at,OLD.expires_at,OLD.archived_at,OLD.deleted_at) IS NOT DISTINCT FROM (NEW.audience,NEW.published_at,NEW.expires_at,NEW.archived_at,NEW.deleted_at) THEN RETURN NEW; END IF;
 INSERT INTO public.notifications(user_id,title,body,type,is_read,event_key,related_id,action_url,created_at)
 SELECT DISTINCT v.user_id,'Nouvelle publication scolaire','Consultez le fil de votre classe.','info'::public.notification_type,false,
  'schoolnet_v2_class_post:published',NEW.id,'/app/'||v.member_role||'/class-feed?post='||NEW.id::text,greatest(NEW.published_at,statement_timestamp())
 FROM schoolnet_private.s4e3_people v WHERE v.class_id=NEW.class_id AND ((v.member_role='student' AND NEW.audience IN('students','students_and_parents')) OR (v.member_role='parent' AND NEW.audience IN('parents','students_and_parents')))
 ON CONFLICT(user_id,event_key,related_id) WHERE event_key IS NOT NULL AND related_id IS NOT NULL DO NOTHING;
 RETURN NEW;
END $$;
CREATE TRIGGER s4e4_class_notice AFTER INSERT OR UPDATE ON public.class_posts FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4e4_class_notice();

-- Notification source discriminator. Existing V1 routes and history are not rekeyed.
CREATE FUNCTION schoolnet_private.s4e4_notice_is_school(p_event text,p_related uuid,p_url text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT coalesce(p_event LIKE 'schoolnet_v2_chat:%' OR p_event LIKE 'schoolnet_v2_live:%'
 OR p_event LIKE 'schoolnet_v2_class_post:%' OR p_event LIKE 'schoolnet_v2_timetable:%'
 OR p_event LIKE 'schoolnet_v2_attendance:%' OR p_event LIKE 'school:assessment:%'
 OR p_event IN('attendance:justification:submitted','attendance:justification:reviewed')
 OR (p_event IN('assessment_published','assessment_withdrawn') AND (p_url LIKE '/app/student/school-courses/%' OR EXISTS(SELECT 1 FROM schoolnet_private.school_assessment_links x WHERE x.assessment_id=p_related)))
 OR (p_event LIKE 'attendance:closed:%' AND EXISTS(SELECT 1 FROM public.attendance_records r JOIN public.attendance_sessions s ON s.id=r.session_id JOIN public.classes c ON c.id=s.class_id WHERE r.id=p_related AND c.learning_context='school'))
 OR (p_event LIKE 'timetable:%' AND EXISTS(SELECT 1 FROM public.timetable_slots t JOIN public.classes c ON c.id=t.class_id WHERE t.id=p_related AND c.learning_context='school')),false)
$$;

CREATE FUNCTION schoolnet_private.s4e4_assessment_notice(p_assessment uuid,p_student uuid,p_actor uuid,p_event text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog SET join_collapse_limit=1 SET from_collapse_limit=1 AS $$
 SELECT EXISTS(
 SELECT 1 FROM schoolnet_private.school_assessment_links al
 JOIN schoolnet_private.school_course_links l ON l.id=al.school_course_link_id AND l.status='active' AND l.revoked_at IS NULL
 JOIN schoolnet_private.s4e3_classes sc ON (sc.class_id,sc.school_id,sc.year_id)=(l.class_id,l.school_id,l.school_year_id)
 JOIN public.assessments a ON a.id=al.assessment_id AND a.course_id=l.course_id AND a.created_by=l.teacher_id
 JOIN public.courses co ON co.id=l.course_id AND co.created_by=l.teacher_id AND co.status='active'
 JOIN public.schoolnet_school_teacher_subject_assignments t ON t.id=l.teacher_assignment_id AND t.school_id=l.school_id AND t.school_year_id=l.school_year_id AND t.class_id=l.class_id AND t.subject_id=l.subject_id AND t.teacher_id=l.teacher_id AND t.status='active' AND t.revoked_at IS NULL
 WHERE al.assessment_id=p_assessment AND (p_event='assessment_withdrawn' OR (al.status='active' AND al.revoked_at IS NULL))
 AND schoolnet_private.s4e4_member(l.class_id,l.teacher_id,ARRAY['teacher'])
 AND schoolnet_private.s4e4_member(l.class_id,p_student,ARRAY['student'],p_student)
 AND (CASE WHEN p_event='school:assessment:submission:teacher' THEN p_actor=l.teacher_id ELSE p_actor=p_student END)
 )
$$;

CREATE FUNCTION schoolnet_private.s4e4_notice_visible(p_user uuid,p_event text,p_related uuid,p_url text)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog SET join_collapse_limit=1 SET from_collapse_limit=1 AS $$
DECLARE v_actor uuid:=auth.uid();
BEGIN
 IF NOT schoolnet_private.s4e4_notice_is_school(p_event,p_related,p_url) THEN RETURN coalesce(p_user=v_actor OR public.is_admin(),false); END IF;
 IF v_actor IS NULL OR p_user IS DISTINCT FROM v_actor OR NOT schoolnet_private.s4e3_session_ok() THEN RETURN false; END IF;
 IF p_event LIKE 'schoolnet_v2_chat:%' THEN RETURN public.chat_is_member(p_related,v_actor);
 ELSIF p_event LIKE 'schoolnet_v2_class_post:%' THEN RETURN schoolnet_private.s4e4_post_allowed(p_related,v_actor,'read');
 ELSIF p_event LIKE 'schoolnet_v2_live:%' THEN
  RETURN EXISTS(SELECT 1 FROM schoolnet_private.s4e2_live_sessions s JOIN schoolnet_private.s4e3_classes c ON (c.class_id,c.school_id,c.year_id)=(s.class_id,s.school_id,s.school_year_id) WHERE s.id=p_related AND schoolnet_private.s4e4_member(s.class_id,v_actor,ARRAY['student','parent']));
 ELSIF p_event LIKE 'schoolnet_v2_timetable:%' OR p_event LIKE 'timetable:%' THEN
  RETURN EXISTS(SELECT 1 FROM public.timetable_slots t JOIN schoolnet_private.s4e3_classes c ON (c.class_id,c.school_id,c.year_id)=(t.class_id,t.school_id,t.school_year_id) WHERE t.id=p_related AND (schoolnet_private.s4e4_member(t.class_id,v_actor,ARRAY['student','parent','school_admin']) OR (t.teacher_id=v_actor AND schoolnet_private.s4e4_member(t.class_id,v_actor,ARRAY['teacher']))));
 ELSIF p_event LIKE 'schoolnet_v2_attendance:closed%' OR p_event LIKE 'attendance:closed:%' THEN
  RETURN EXISTS(SELECT 1 FROM public.attendance_records r JOIN public.attendance_sessions s ON s.id=r.session_id WHERE r.id=p_related AND schoolnet_private.s4e4_member(s.class_id,v_actor,ARRAY['parent'],r.student_id));
 ELSIF p_event IN('attendance:justification:submitted','attendance:justification:reviewed') THEN
  RETURN EXISTS(SELECT 1 FROM public.attendance_justifications j JOIN public.attendance_records r ON r.id=j.attendance_record_id JOIN public.attendance_sessions s ON s.id=r.session_id
  WHERE j.id=p_related AND schoolnet_private.s4e4_member(s.class_id,r.student_id,ARRAY['student'],r.student_id)
  AND schoolnet_private.s4e4_member(s.class_id,j.submitted_by,ARRAY['parent'],r.student_id)
  AND (CASE WHEN p_event='attendance:justification:submitted' THEN s.teacher_id=v_actor AND schoolnet_private.s4e4_member(s.class_id,v_actor,ARRAY['teacher']) ELSE j.submitted_by=v_actor END));
 ELSIF p_event IN ('assessment_published','assessment_withdrawn') THEN
  RETURN schoolnet_private.s4e4_assessment_notice(p_related,v_actor,v_actor,p_event);
 ELSIF p_event IN ('school:assessment:submission:teacher','school:assessment:result:published') THEN
  RETURN EXISTS(SELECT 1 FROM public.assessment_submissions s WHERE s.id=p_related AND schoolnet_private.s4e4_assessment_notice(s.assessment_id,s.student_id,v_actor,p_event));
 END IF;
 RETURN false;
END $$;
ALTER POLICY notifications_select_own_or_admin ON public.notifications USING(schoolnet_private.s4e4_notice_visible(user_id,event_key,related_id,action_url));
ALTER POLICY notifications_update_own_or_admin ON public.notifications USING(schoolnet_private.s4e4_notice_visible(user_id,event_key,related_id,action_url)) WITH CHECK(schoolnet_private.s4e4_notice_visible(user_id,event_key,related_id,action_url));
ALTER POLICY notifications_insert_admin_only ON public.notifications WITH CHECK(public.is_admin() AND NOT schoolnet_private.s4e4_notice_is_school(event_key,related_id,action_url));
ALTER POLICY notifications_delete_admin_only ON public.notifications USING(public.is_admin() AND NOT schoolnet_private.s4e4_notice_is_school(event_key,related_id,action_url));


CREATE OR REPLACE FUNCTION schoolnet_private.notify_attendance_closed_parents()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
BEGIN
  -- Défense en profondeur : ce déclencheur est réservé à la clôture d'appel.
  IF TG_TABLE_SCHEMA <> 'public'
     OR TG_TABLE_NAME <> 'attendance_sessions'
     OR TG_OP <> 'UPDATE'
     OR NEW.status::text <> 'closed'
     OR OLD.status::text = 'closed'
  THEN
    RETURN NEW;
  END IF;

  -- Official school attendance: current child link, generic alert and separate source key.
  IF NOT schoolnet_private.s4e4_legacy_class(NEW.class_id) THEN
    INSERT INTO public.notifications(user_id,title,body,type,is_read,event_key,related_id,action_url)
    SELECT DISTINCT v.user_id,CASE ar.status::text WHEN 'absent' THEN 'Absence enregistrée' ELSE 'Retard enregistré' END,
     'Consultez le suivi des présences de votre enfant.','warning'::public.notification_type,false,
     'schoolnet_v2_attendance:closed:'||NEW.id::text,ar.id,'/app/parent/attendance'
    FROM public.attendance_records ar JOIN schoolnet_private.s4e3_people v ON v.child_id=ar.student_id AND v.class_id=NEW.class_id AND v.member_role='parent'
    WHERE ar.session_id=NEW.id AND ar.status::text IN('absent','late')
    ON CONFLICT(user_id,event_key,related_id) WHERE event_key IS NOT NULL AND related_id IS NOT NULL DO NOTHING;
    RETURN NEW;
  END IF;
  -- parent_links est la source autoritative des liens parent-enfant,
  -- cohérente avec la fonction d'autorisation is_linked_parent_of().
  -- Pas d'accès ni de notification pour un parent non lié.
  INSERT INTO public.notifications (
    user_id, title, body, type, is_read, event_key, related_id, action_url
  )
  SELECT
    parent_profile.id,
    CASE ar.status::text
      WHEN 'absent' THEN 'Absence enregistrée'
      WHEN 'late' THEN 'Retard enregistré'
    END,
    CASE ar.status::text
      WHEN 'absent' THEN
        pg_catalog.format(
          'Une absence de %s a été enregistrée pour le cours du %s. Consultez les présences pour le détail.',
          COALESCE(NULLIF(pg_catalog.btrim(student_profile.full_name), ''), 'votre enfant'),
          COALESCE(pg_catalog.to_char(NEW.session_date, 'DD/MM/YYYY'), 'date non précisée')
        )
      WHEN 'late' THEN
        pg_catalog.format(
          'Un retard de %s a été enregistré pour le cours du %s. Consultez les présences pour le détail.',
          COALESCE(NULLIF(pg_catalog.btrim(student_profile.full_name), ''), 'votre enfant'),
          COALESCE(pg_catalog.to_char(NEW.session_date, 'DD/MM/YYYY'), 'date non précisée')
        )
    END,
    'warning'::public.notification_type,
    false,
    'attendance:closed:' || NEW.id::text,
    ar.id,
    '/app/parent/attendance'
  FROM public.attendance_records AS ar
  JOIN public.parent_links AS pl
    ON pl.student_id = ar.student_id
  JOIN public.profiles AS parent_profile
    ON parent_profile.id = pl.parent_id
   AND parent_profile.role::text = 'parent'
  JOIN public.profiles AS student_profile
    ON student_profile.id = ar.student_id
   AND student_profile.role::text = 'student'
  WHERE ar.session_id = NEW.id
    AND ar.status::text IN ('absent', 'late')
  ON CONFLICT DO NOTHING;

  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION schoolnet_private.notify_timetable_changes()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
DECLARE
  v_slot_id uuid;
  v_old_class uuid;
  v_new_class uuid;
  v_old_teacher uuid;
  v_new_teacher uuid;
  v_old_visible boolean := false;
  v_new_visible boolean := false;
  v_kind text;
  v_key text;
  v_old_schedule text;
  v_new_schedule text;
  v_message text;
BEGIN
  IF TG_WHEN <> 'AFTER'
     OR TG_TABLE_SCHEMA <> 'public'
     OR TG_TABLE_NAME <> 'timetable_slots'
     OR TG_OP NOT IN ('UPDATE', 'DELETE')
  THEN
    RAISE EXCEPTION 'SCHOOLNET 4.3.C: usage de declencheur non autorise';
  END IF;

  -- School slots have their own generic recipient calculation. Preserve legacy events.
  IF TG_OP='DELETE' THEN
    IF NOT schoolnet_private.s4e4_legacy_class(OLD.class_id) THEN RETURN OLD; END IF;
  ELSE
    IF NOT schoolnet_private.s4e4_legacy_class(NEW.class_id) OR NOT schoolnet_private.s4e4_legacy_class(OLD.class_id) THEN RETURN NEW; END IF;
  END IF;
  IF TG_OP = 'DELETE' THEN
    v_slot_id := OLD.id;
    v_old_class := OLD.class_id;
    v_old_teacher := OLD.teacher_id;
    SELECT COALESCE(OLD.is_active AND sy.is_current, false)
    INTO v_old_visible
    FROM public.school_years sy
    WHERE sy.id = OLD.school_year_id;

    IF NOT COALESCE(v_old_visible, false) THEN
      RETURN OLD;
    END IF;
    v_kind := 'deleted';
    v_old_schedule := pg_catalog.format(
      '%s de %s à %s',
      (ARRAY['lundi','mardi','mercredi','jeudi','vendredi','samedi','dimanche'])[OLD.day_of_week],
      pg_catalog.to_char(OLD.starts_at, 'HH24:MI'),
      pg_catalog.to_char(OLD.ends_at, 'HH24:MI')
    );

  ELSE
    -- Les champs techniques et les notes ne sont pas des changements notifiables.
    IF (OLD.school_year_id, OLD.class_id, OLD.course_id, OLD.teacher_id,
        OLD.room_id, OLD.day_of_week, OLD.starts_at, OLD.ends_at, OLD.is_active)
       IS NOT DISTINCT FROM
       (NEW.school_year_id, NEW.class_id, NEW.course_id, NEW.teacher_id,
        NEW.room_id, NEW.day_of_week, NEW.starts_at, NEW.ends_at, NEW.is_active)
    THEN
      RETURN NEW;
    END IF;

    v_slot_id := NEW.id;
    v_old_class := OLD.class_id;
    v_old_teacher := OLD.teacher_id;
    v_new_class := NEW.class_id;
    v_new_teacher := NEW.teacher_id;

    SELECT COALESCE(OLD.is_active AND sy.is_current, false)
    INTO v_old_visible
    FROM public.school_years sy WHERE sy.id=OLD.school_year_id;

    SELECT COALESCE(NEW.is_active AND sy.is_current, false)
    INTO v_new_visible
    FROM public.school_years sy WHERE sy.id=NEW.school_year_id;

    v_old_visible := COALESCE(v_old_visible, false);
    v_new_visible := COALESCE(v_new_visible, false);
    -- Modification invisible : creneau inactif ou annee archivee.
    IF NOT v_old_visible AND NOT v_new_visible THEN
      RETURN NEW;
    END IF;

    IF v_old_visible AND NOT v_new_visible THEN
      v_kind := 'disabled';
    ELSIF NOT v_old_visible AND v_new_visible THEN
      v_kind := 'reactivated';
    ELSE
      v_kind := 'updated';
    END IF;

    v_old_schedule := pg_catalog.format(
      '%s de %s à %s',
      (ARRAY['lundi','mardi','mercredi','jeudi','vendredi','samedi','dimanche'])[OLD.day_of_week],
      pg_catalog.to_char(OLD.starts_at, 'HH24:MI'),
      pg_catalog.to_char(OLD.ends_at, 'HH24:MI')
    );
    v_new_schedule := pg_catalog.format(
      '%s de %s à %s',
      (ARRAY['lundi','mardi','mercredi','jeudi','vendredi','samedi','dimanche'])[NEW.day_of_week],
      pg_catalog.to_char(NEW.starts_at, 'HH24:MI'),
      pg_catalog.to_char(NEW.ends_at, 'HH24:MI')
    );
  END IF;

  IF v_kind = 'deleted' THEN
    v_message := pg_catalog.format(
      'Le créneau hebdomadaire du %s a été supprimé. Vérifiez votre emploi du temps.',
      v_old_schedule
    );
  ELSIF v_kind = 'disabled' THEN
    v_message := pg_catalog.format(
      'Le créneau hebdomadaire du %s a été désactivé. Vérifiez votre emploi du temps.',
      v_old_schedule
    );
  ELSIF v_kind = 'reactivated' THEN
    v_message := pg_catalog.format(
      'Le créneau hebdomadaire du %s est de nouveau actif. Vérifiez votre emploi du temps.',
      v_new_schedule
    );
  ELSIF (OLD.day_of_week, OLD.starts_at, OLD.ends_at)
    IS DISTINCT FROM (NEW.day_of_week, NEW.starts_at, NEW.ends_at) THEN
    v_message := pg_catalog.format(
      'Un créneau a changé : %s devient %s. Consultez votre emploi du temps.',
      v_old_schedule, v_new_schedule
    );
  ELSIF OLD.room_id IS DISTINCT FROM NEW.room_id THEN
    v_message := 'La salle d’un créneau a changé. Consultez votre emploi du temps.';
  ELSIF OLD.teacher_id IS DISTINCT FROM NEW.teacher_id THEN
    v_message := 'L’enseignant d’un créneau a changé. Consultez votre emploi du temps.';
  ELSIF OLD.course_id IS DISTINCT FROM NEW.course_id THEN
    v_message := 'Le cours associé à un créneau a changé. Consultez votre emploi du temps.';
  ELSE
    v_message := 'Un créneau hebdomadaire de votre emploi du temps a changé. Consultez les détails.';
  END IF;

  -- Identifiant par evenement effectif, partage par les destinataires.
  -- Deux modifications successives sont deux evenements differents.
  v_key := 'timetable:' || v_kind || ':' || pg_catalog.gen_random_uuid()::text;

  WITH recipient_membership AS (
    SELECT v_old_teacher AS user_id, true AS was_member, false AS now_member
    WHERE v_old_visible AND v_old_teacher IS NOT NULL
    UNION ALL
    SELECT v_new_teacher, false, true
    WHERE v_new_visible AND v_new_teacher IS NOT NULL
    UNION ALL
    SELECT cs.student_id, true, false
    FROM public.class_students cs
    WHERE v_old_visible AND cs.class_id = v_old_class
    UNION ALL
    SELECT cs.student_id, false, true
    FROM public.class_students cs
    WHERE v_new_visible AND cs.class_id = v_new_class
  ),
  affected AS (
    SELECT user_id,
           pg_catalog.bool_or(was_member) AS was_member,
           pg_catalog.bool_or(now_member) AS now_member
    FROM recipient_membership
    GROUP BY user_id
  )
  INSERT INTO public.notifications (
    user_id, title, body, type, is_read,
    event_key, related_id, action_url
  )
  SELECT
    p.id,
    CASE
      WHEN v_kind='deleted' THEN 'Créneau supprimé'
      WHEN v_kind='disabled' THEN 'Créneau désactivé'
      WHEN v_kind='reactivated' THEN 'Créneau réactivé'
      WHEN a.was_member AND NOT a.now_member THEN 'Créneau retiré'
      WHEN NOT a.was_member AND a.now_member THEN 'Nouveau créneau attribué'
      ELSE 'Emploi du temps modifié'
    END,
    CASE
      WHEN v_kind IN ('deleted','disabled','reactivated') THEN v_message
      WHEN a.was_member AND NOT a.now_member THEN
        'Un créneau n’est plus attribué à votre emploi du temps. Consultez la version à jour.'
      WHEN NOT a.was_member AND a.now_member THEN
        pg_catalog.format(
          'Un créneau hebdomadaire du %s vous a été attribué. Consultez votre emploi du temps.',
          v_new_schedule
        )
      ELSE v_message
    END,
    CASE
      WHEN v_kind IN ('deleted','disabled') THEN 'warning'::public.notification_type
      ELSE 'info'::public.notification_type
    END,
    false,
    v_key,
    v_slot_id,
    CASE
      WHEN p.role::text='teacher' THEN '/app/teacher/timetable'
      ELSE '/app/student/timetable'
    END
  FROM affected a
  JOIN public.profiles p ON p.id=a.user_id
  WHERE p.role::text IN ('student','teacher')
  ON CONFLICT DO NOTHING;

  IF TG_OP='DELETE' THEN
    RETURN OLD;
  END IF;
  RETURN NEW;
END;
$function$;

CREATE FUNCTION schoolnet_private.s4e4_timetable_notice() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog SET join_collapse_limit=1 SET from_collapse_limit=1 AS $$
DECLARE v_event text; v_title text;
BEGIN
 IF schoolnet_private.s4e4_legacy_class(NEW.class_id) OR NEW.school_id IS NULL OR NOT EXISTS(SELECT 1 FROM schoolnet_private.s4e3_classes c WHERE (c.class_id,c.school_id,c.year_id)=(NEW.class_id,NEW.school_id,NEW.school_year_id)) THEN RETURN NEW; END IF;
 IF TG_OP='INSERT' THEN IF NOT NEW.is_active THEN RETURN NEW; END IF; v_title:='Nouveau créneau scolaire';
 ELSIF (OLD.school_year_id,OLD.class_id,OLD.course_id,OLD.teacher_id,OLD.room_id,OLD.day_of_week,OLD.starts_at,OLD.ends_at,OLD.is_active) IS NOT DISTINCT FROM (NEW.school_year_id,NEW.class_id,NEW.course_id,NEW.teacher_id,NEW.room_id,NEW.day_of_week,NEW.starts_at,NEW.ends_at,NEW.is_active) OR (NOT OLD.is_active AND NOT NEW.is_active) THEN RETURN NEW;
 ELSIF NOT NEW.is_active THEN v_title:='Créneau scolaire désactivé';
 ELSE v_title:='Emploi du temps scolaire actualisé'; END IF;
 v_event:='schoolnet_v2_timetable:change:'||gen_random_uuid()::text;
 INSERT INTO public.notifications(user_id,title,body,type,is_read,event_key,related_id,action_url)
 SELECT DISTINCT v.user_id,v_title,'Consultez votre emploi du temps scolaire.','info'::public.notification_type,false,v_event,NEW.id,
 CASE WHEN v.member_role='school_admin' THEN '/app/school/timetable' ELSE '/app/'||v.member_role||'/timetable' END
 FROM schoolnet_private.s4e3_people v WHERE v.class_id=NEW.class_id AND (v.member_role IN ('student','parent','school_admin') OR (v.member_role='teacher' AND v.user_id=NEW.teacher_id))
 ON CONFLICT(user_id,event_key,related_id) WHERE event_key IS NOT NULL AND related_id IS NOT NULL DO NOTHING;
 RETURN NEW;
END $$;
CREATE TRIGGER s4e4_timetable_notice AFTER INSERT OR UPDATE ON public.timetable_slots FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4e4_timetable_notice();

REVOKE ALL ON FUNCTION schoolnet_private.s4e4_legacy_class(uuid),schoolnet_private.s4e4_legacy_post(uuid),schoolnet_private.s4e4_member(uuid,uuid,text[],uuid),schoolnet_private.s4e4_post_allowed(uuid,uuid,text),schoolnet_private.s4e4_class_notice(),schoolnet_private.s4e4_notice_is_school(text,uuid,text),schoolnet_private.s4e4_assessment_notice(uuid,uuid,uuid,text),schoolnet_private.s4e4_notice_visible(uuid,text,uuid,text),schoolnet_private.s4e4_timetable_notice() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4e4_legacy_class(uuid),schoolnet_private.s4e4_legacy_post(uuid),schoolnet_private.s4e4_notice_is_school(text,uuid,text),schoolnet_private.s4e4_notice_visible(uuid,text,uuid,text) TO authenticated;
CREATE FUNCTION public.schoolnet_class_post_detail(p_post_id uuid)
 RETURNS TABLE(id uuid, class_id uuid, class_name text, school_year text, author_id uuid, author_name text, author_role text, author_avatar_url text, title text, body text, audience text, priority text, post_type text, is_pinned boolean, published_at timestamp with time zone, expires_at timestamp with time zone, created_at timestamp with time zone, updated_at timestamp with time zone, is_read boolean, read_at timestamp with time zone, read_count bigint, can_edit boolean, can_manage boolean)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$

  select
    p.id,
    p.class_id,
    CASE WHEN c.learning_context='school' THEN c.name||' · '||(SELECT s.name FROM public.schoolnet_schools s WHERE s.id=c.school_id) ELSE c.name END as class_name,
    c.school_year,

    p.author_id,

    coalesce(
      nullif(trim(pr.full_name), ''),
      'Utilisateur'
    ) as author_name,

    pr.role::text as author_role,
    pr.avatar_url as author_avatar_url,

    p.title,
    p.body,
    p.audience,
    p.priority,
    p.post_type,

    p.is_pinned,

    p.published_at,
    p.expires_at,
    p.created_at,
    p.updated_at,

    exists (
      select 1
      from public.class_post_reads r
      where r.post_id = p.id
        and r.user_id = auth.uid()
    ) as is_read,

    (
      select r.read_at
      from public.class_post_reads r
      where r.post_id = p.id
        and r.user_id = auth.uid()
    ) as read_at,

    case
      when public.class_post_can_manage(p.id)
      then (
        select count(*)::bigint
        from public.class_post_reads r
        where r.post_id = p.id
      )
      else null::bigint
    end as read_count,

    (CASE WHEN c.learning_context='school' THEN public.class_post_can_manage(p.id) ELSE public.is_admin() OR p.author_id=auth.uid() END) as can_edit,

    public.class_post_can_manage(p.id)
      as can_manage

  from public.class_posts p

  join public.classes c
    on c.id = p.class_id

  join public.profiles pr
    on pr.id = p.author_id

  where
    p.deleted_at is null

    and p.archived_at is null

    and public.class_post_can_read(p.id)

    and p.id=p_post_id

$function$;
REVOKE ALL ON FUNCTION public.schoolnet_class_post_detail(uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.schoolnet_class_post_detail(uuid) TO authenticated;

COMMIT;