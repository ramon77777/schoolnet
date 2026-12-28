-- Extend existing disconnected S4-E.3 fixture; no production identities or data.
ALTER TABLE public.classes ADD COLUMN school_year text NOT NULL DEFAULT '2026-2027';
ALTER TABLE public.courses ADD COLUMN status text NOT NULL DEFAULT 'active';
CREATE TABLE public.class_teachers(class_id uuid REFERENCES public.classes(id),teacher_id uuid REFERENCES public.profiles(id));
CREATE FUNCTION public.is_linked_parent_of(p_student uuid) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$ SELECT EXISTS(SELECT 1 FROM public.parent_links l WHERE l.parent_id=auth.uid() AND l.student_id=p_student) $$;
CREATE TABLE public.class_posts(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),class_id uuid NOT NULL REFERENCES public.classes(id),author_id uuid NOT NULL REFERENCES public.profiles(id),title text NOT NULL,body text NOT NULL,audience text NOT NULL DEFAULT 'students_and_parents',priority text NOT NULL DEFAULT 'normal',post_type text NOT NULL DEFAULT 'announcement',is_pinned boolean NOT NULL DEFAULT false,published_at timestamptz NOT NULL DEFAULT now(),expires_at timestamptz,created_at timestamptz NOT NULL DEFAULT now(),updated_at timestamptz NOT NULL DEFAULT now(),deleted_at timestamptz,archived_at timestamptz);
CREATE TABLE public.class_post_reads(post_id uuid REFERENCES public.class_posts(id),user_id uuid REFERENCES public.profiles(id),read_at timestamptz DEFAULT now(),PRIMARY KEY(post_id,user_id));
CREATE TABLE public.assessments(id uuid PRIMARY KEY,course_id uuid NOT NULL REFERENCES public.courses,created_by uuid NOT NULL REFERENCES public.profiles);
CREATE TABLE public.assessment_submissions(id uuid PRIMARY KEY,assessment_id uuid REFERENCES public.assessments,student_id uuid REFERENCES public.profiles);
CREATE TABLE schoolnet_private.school_course_links(id uuid PRIMARY KEY,course_id uuid,school_id uuid,class_id uuid,school_year_id uuid,teacher_assignment_id uuid,teacher_id uuid,subject_id uuid,status text DEFAULT 'active',revoked_at timestamptz);
CREATE TABLE schoolnet_private.school_assessment_links(id uuid PRIMARY KEY,assessment_id uuid,school_course_link_id uuid,status text DEFAULT 'active',revoked_at timestamptz);
CREATE TABLE schoolnet_private.s4e2_live_sessions(id uuid PRIMARY KEY,school_id uuid,school_year_id uuid,class_id uuid);
CREATE TABLE public.attendance_sessions(id uuid PRIMARY KEY,class_id uuid,teacher_id uuid,status text,session_date date DEFAULT current_date);
CREATE TABLE public.attendance_records(id uuid PRIMARY KEY,session_id uuid REFERENCES public.attendance_sessions,student_id uuid,status text);
CREATE TABLE public.attendance_justifications(id uuid PRIMARY KEY,attendance_record_id uuid REFERENCES public.attendance_records,submitted_by uuid);
CREATE TABLE public.timetable_slots(id uuid PRIMARY KEY,school_year_id uuid,class_id uuid,course_id uuid,teacher_id uuid,room_id uuid,day_of_week smallint,starts_at time,ends_at time,is_active boolean DEFAULT true,notes text,school_id uuid);
INSERT INTO public.classes(id,name,school_id,school_year_id,learning_context,school_year) VALUES(fixture_id(8),'Legacy A',NULL,fixture_id(3),'legacy_unclassified','2026-2027');
INSERT INTO public.class_teachers VALUES(fixture_id(8),fixture_id(101));
INSERT INTO public.class_students VALUES(fixture_id(8),fixture_id(102));
INSERT INTO public.class_posts(id,class_id,author_id,title,body) VALUES(fixture_id(501),fixture_id(8),fixture_id(101),'Legacy preserved','Legacy body');
INSERT INTO public.notifications(id,user_id,title,body,type,event_key,related_id,action_url) VALUES(fixture_id(510),fixture_id(102),'Legacy notice','Legacy notice','info','submission:homework',fixture_id(511),'/app/student/homework');
INSERT INTO public.courses(id,created_by,class_id) VALUES(fixture_id(520),fixture_id(101),fixture_id(5));
INSERT INTO public.assessments VALUES(fixture_id(521),fixture_id(520),fixture_id(101));
INSERT INTO public.assessment_submissions VALUES(fixture_id(522),fixture_id(521),fixture_id(102));
INSERT INTO schoolnet_private.school_course_links(id,course_id,school_id,class_id,school_year_id,teacher_assignment_id,teacher_id,subject_id) VALUES(fixture_id(523),fixture_id(520),fixture_id(1),fixture_id(5),fixture_id(3),fixture_id(211),fixture_id(101),fixture_id(301));
INSERT INTO schoolnet_private.school_assessment_links(id,assessment_id,school_course_link_id) VALUES(fixture_id(524),fixture_id(521),fixture_id(523));
INSERT INTO schoolnet_private.s4e2_live_sessions VALUES(fixture_id(530),fixture_id(1),fixture_id(3),fixture_id(5));
INSERT INTO public.attendance_sessions(id,class_id,teacher_id,status) VALUES(fixture_id(540),fixture_id(5),fixture_id(101),'draft');
INSERT INTO public.attendance_records VALUES(fixture_id(541),fixture_id(540),fixture_id(102),'absent');
INSERT INTO public.attendance_justifications VALUES(fixture_id(542),fixture_id(541),fixture_id(103));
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

  if not public.is_admin()
     and v_author_id <> v_user_id then
    raise exception 'Vous ne pouvez pas archiver cette publication';
  end if;

  update public.class_posts
  set
    archived_at = coalesce(archived_at, now()),
    updated_at = now()
  where id = p_post_id
    and deleted_at is null;

  return found;
end;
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
    c.name as class_name,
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

    (
      public.is_admin()
      or p.author_id = auth.uid()
    ) as can_edit,

    (
      public.is_admin()
      or p.author_id = auth.uid()
    ) as can_manage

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
    and (
      public.is_admin()
      or p.author_id = auth.uid()
    )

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
CREATE OR REPLACE FUNCTION public.class_post_can_manage(p_post_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select exists (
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
  );
$function$;
CREATE OR REPLACE FUNCTION public.class_post_can_publish(p_class_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select
    auth.uid() is not null
    and (
      public.is_admin()

      or exists (
        select 1
        from public.class_teachers ct
        where ct.class_id = p_class_id
          and ct.teacher_id = auth.uid()
      )
    );
$function$;
CREATE OR REPLACE FUNCTION public.class_post_can_read(p_post_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select exists (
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

    and (
      public.is_admin()
      or p.author_id = v_user_id
    );

  return found;
end;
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
    c.name as class_name,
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

    (
      public.is_admin()
      or p.author_id = auth.uid()
    ) as can_edit,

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
CREATE OR REPLACE FUNCTION public.class_post_mark_read(p_post_id uuid)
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

  if not public.class_post_can_read(
    p_post_id
  ) then
    return false;
  end if;

  insert into public.class_post_reads (
    post_id,
    user_id
  )
  values (
    p_post_id,
    v_user_id
  )
  on conflict (
    post_id,
    user_id
  )
  do nothing;

  return true;
end;
$function$;
CREATE OR REPLACE FUNCTION public.class_post_publishable_classes()
 RETURNS TABLE(class_id uuid, class_name text, school_year text, school_year_id uuid)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select
    c.id,
    c.name,
    c.school_year,
    c.school_year_id
  from public.classes c
  where
    public.is_admin()

    or exists (
      select 1
      from public.class_teachers ct
      where ct.class_id = c.id
        and ct.teacher_id = auth.uid()
    )

  order by
    c.school_year desc,
    c.name asc;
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

  if not public.is_admin()
     and v_author_id <> v_user_id then
    raise exception 'Vous ne pouvez pas restaurer cette publication';
  end if;

  update public.class_posts
  set
    archived_at = null,
    updated_at = now()
  where id = p_post_id
    and deleted_at is null;

  return found;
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

  if not (
    public.is_admin()
    or v_author_id = v_user_id
  ) then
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
  where id = p_post_id;

  return found;
end;
$function$;
CREATE OR REPLACE FUNCTION public.class_posts_touch_updated_at()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  new.updated_at = now();
  return new;
end;
$function$;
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
CREATE TRIGGER trg_class_posts_updated BEFORE UPDATE ON public.class_posts FOR EACH ROW EXECUTE FUNCTION public.class_posts_touch_updated_at();
CREATE TRIGGER trg_notify_attendance_closed_parents AFTER UPDATE ON public.attendance_sessions FOR EACH ROW EXECUTE FUNCTION schoolnet_private.notify_attendance_closed_parents();
CREATE TRIGGER trg_notify_timetable_changes AFTER UPDATE OR DELETE ON public.timetable_slots FOR EACH ROW EXECUTE FUNCTION schoolnet_private.notify_timetable_changes();
ALTER TABLE public.class_posts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.class_post_reads ENABLE ROW LEVEL SECURITY;
CREATE POLICY class_posts_select_authorized ON public.class_posts FOR SELECT USING(public.class_post_can_read(id));
CREATE POLICY class_posts_insert_admin_teacher ON public.class_posts FOR INSERT WITH CHECK(author_id=auth.uid() AND public.class_post_can_publish(class_id));
CREATE POLICY class_posts_update_author_admin ON public.class_posts FOR UPDATE USING(public.is_admin() OR author_id=auth.uid()) WITH CHECK(public.is_admin() OR (author_id=auth.uid() AND public.class_post_can_publish(class_id)));
CREATE POLICY class_post_reads_select_authorized ON public.class_post_reads FOR SELECT USING(user_id=auth.uid() OR public.class_post_can_manage(post_id));
CREATE POLICY class_post_reads_insert_self ON public.class_post_reads FOR INSERT WITH CHECK(user_id=auth.uid() AND public.class_post_can_read(post_id));
CREATE POLICY class_post_reads_update_self ON public.class_post_reads FOR UPDATE USING(user_id=auth.uid()) WITH CHECK(user_id=auth.uid() AND public.class_post_can_read(post_id));
GRANT SELECT,INSERT,UPDATE ON public.class_posts,public.class_post_reads TO authenticated;
