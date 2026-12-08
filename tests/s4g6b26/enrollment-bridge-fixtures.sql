-- Isolated test only. Exact candidate operates against minimal synthetic prior guards/sessions.
DO $roles$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='anon') THEN CREATE ROLE anon NOLOGIN;END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='authenticated') THEN CREATE ROLE authenticated NOLOGIN;END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='service_role') THEN CREATE ROLE service_role NOLOGIN;END IF;
END $roles$;
CREATE SCHEMA auth;
CREATE SCHEMA schoolnet_private;
REVOKE ALL ON SCHEMA schoolnet_private FROM PUBLIC,anon,authenticated,service_role;
GRANT USAGE ON SCHEMA schoolnet_private TO authenticated;
CREATE TABLE auth.users(id uuid PRIMARY KEY,banned_until timestamptz,deleted_at timestamptz);
CREATE TABLE auth.sessions(id uuid PRIMARY KEY,user_id uuid REFERENCES auth.users(id),not_after timestamptz);
INSERT INTO auth.users(id) VALUES('00000000-0000-4000-8000-000000000010'),('00000000-0000-4000-8000-000000000011');
INSERT INTO auth.sessions(id,user_id,not_after) VALUES
 ('00000000-0000-4000-8000-000000000020','00000000-0000-4000-8000-000000000010',now()+interval '1 hour'),
 ('00000000-0000-4000-8000-000000000021','00000000-0000-4000-8000-000000000011',now()+interval '1 hour'),
 ('00000000-0000-4000-8000-000000000022','00000000-0000-4000-8000-000000000010',now()-interval '1 hour');
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT NULLIF(current_setting('qa.actor',true),'')::uuid $$;
CREATE FUNCTION auth.jwt() RETURNS jsonb LANGUAGE sql STABLE AS $$ SELECT NULLIF(current_setting('qa.claims',true),'')::jsonb $$;
CREATE FUNCTION public.get_my_role() RETURNS text LANGUAGE sql STABLE AS $$ SELECT current_setting('qa.role',true) $$;
CREATE FUNCTION schoolnet_private.s4g6a_scope(uuid,uuid,uuid,uuid) RETURNS void LANGUAGE plpgsql STABLE AS $f$
BEGIN
 IF $1 IS DISTINCT FROM '00000000-0000-4000-8000-000000000001'::uuid OR $2 IS DISTINCT FROM '00000000-0000-4000-8000-000000000002'::uuid OR $3 IS DISTINCT FROM '00000000-0000-4000-8000-000000000003'::uuid OR $4 IS DISTINCT FROM '00000000-0000-4000-8000-000000000004'::uuid OR auth.uid() IS NULL OR auth.uid() NOT IN ('00000000-0000-4000-8000-000000000010'::uuid,'00000000-0000-4000-8000-000000000011'::uuid)
 THEN RAISE EXCEPTION 'SCOPE_DENIED' USING ERRCODE='42501';END IF;
END $f$;
CREATE FUNCTION schoolnet_private.s4g4_read_scope(uuid,uuid,uuid) RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT '00000000-0000-4000-8000-000000000005'::uuid $$;
CREATE FUNCTION schoolnet_private.s4g4b_has_grant(uuid,uuid,text) RETURNS boolean LANGUAGE sql STABLE AS $$
 SELECT current_setting('qa.grant',true)='yes' AND (($3='decide' AND $2='00000000-0000-4000-8000-000000000010'::uuid AND public.get_my_role()='school_admin') OR ($3='submit' AND $2='00000000-0000-4000-8000-000000000011'::uuid AND public.get_my_role()='teacher'))
$$;
CREATE FUNCTION schoolnet_private.s4g4b_case_read(uuid,uuid,uuid,uuid) RETURNS jsonb LANGUAGE sql STABLE AS $$
 SELECT jsonb_build_object('canDecide',schoolnet_private.s4g4b_has_grant($1,auth.uid(),'decide'),'canSubmit',schoolnet_private.s4g4b_has_grant($1,auth.uid(),'submit'))
$$;
CREATE FUNCTION schoolnet_private.s4d3k_immutable() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'IMMUTABLE' USING ERRCODE='42501';END $$;

-- Synthetic V1/V2 tables. Real hosted enrollment trigger definitions follow.
CREATE TABLE public.school_years(id uuid PRIMARY KEY,name text NOT NULL,starts_on date NOT NULL,ends_on date NOT NULL,is_current boolean NOT NULL);
CREATE TABLE public.classes(id uuid PRIMARY KEY,school_year_id uuid,school_year text);
CREATE TABLE public.profiles(id uuid PRIMARY KEY,role text NOT NULL);
CREATE TABLE public.class_students(class_id uuid,student_id uuid,PRIMARY KEY(class_id,student_id));
CREATE TABLE public.schoolnet_school_memberships(id uuid PRIMARY KEY);
CREATE TABLE public.schoolnet_school_student_class_assignments(id uuid PRIMARY KEY);
CREATE TABLE public.schoolnet_schools(id uuid PRIMARY KEY);
CREATE TABLE schoolnet_private.school_bulletin_v2_grants(id uuid PRIMARY KEY);
CREATE TABLE schoolnet_private.school_grading_periods(id uuid PRIMARY KEY);
CREATE TABLE schoolnet_private.school_student_identity_events(id uuid PRIMARY KEY);
CREATE TYPE public.student_enrollment_status AS ENUM('draft','active','completed','withdrawn','cancelled');
CREATE SEQUENCE public.student_enrollment_number_seq;
CREATE TABLE public.student_enrollments(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),enrollment_number text UNIQUE NOT NULL,student_id uuid NOT NULL,school_year_id uuid NOT NULL,class_id uuid NOT NULL,status public.student_enrollment_status NOT NULL,enrolled_on date NOT NULL,admission_type text NOT NULL,created_by uuid,updated_by uuid,created_at timestamptz NOT NULL DEFAULT now(),updated_at timestamptz NOT NULL DEFAULT now(),UNIQUE(student_id,school_year_id));
CREATE TABLE public.student_enrollment_events(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),enrollment_id uuid NOT NULL,event_type text NOT NULL,from_class_id uuid,to_class_id uuid,from_status public.student_enrollment_status,to_status public.student_enrollment_status,actor_id uuid);
INSERT INTO public.school_years VALUES
 ('00000000-0000-4000-8000-000000000005','2026-2027',current_date-90,current_date+90,false),
 ('00000000-0000-4000-8000-000000000006','2025-2026',current_date-365,current_date-91,true);
INSERT INTO public.classes VALUES
 ('00000000-0000-4000-8000-000000000003','00000000-0000-4000-8000-000000000005','2026-2027'),
 ('00000000-0000-4000-8000-000000000007','00000000-0000-4000-8000-000000000006','2025-2026');
INSERT INTO public.profiles VALUES('00000000-0000-4000-8000-000000000004','student'),('00000000-0000-4000-8000-000000000008','student');
CREATE FUNCTION schoolnet_private.s4g6b24_read(uuid,uuid,uuid,uuid) RETURNS jsonb LANGUAGE sql STABLE AS $f$
 SELECT jsonb_build_object('identity',jsonb_build_object('canEdit',schoolnet_private.s4g4b_has_grant($1,auth.uid(),'decide'),'recordId',CASE WHEN current_setting('qa.identity',true)='yes' THEN '00000000-0000-4000-8000-000000000009' END));
$f$;
CREATE OR REPLACE FUNCTION public.log_student_enrollment_event()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin

  if tg_op = 'INSERT' then

    insert into
      public.student_enrollment_events (
        enrollment_id,
        event_type,
        to_class_id,
        to_status,
        actor_id
      )
    values (
      new.id,
      'created',
      new.class_id,
      new.status,
      auth.uid()
    );

    return new;

  end if;


  if old.class_id
     is distinct from
     new.class_id
  then

    insert into
      public.student_enrollment_events (
        enrollment_id,
        event_type,
        from_class_id,
        to_class_id,
        from_status,
        to_status,
        actor_id
      )
    values (
      new.id,
      'class_changed',
      old.class_id,
      new.class_id,
      old.status,
      new.status,
      auth.uid()
    );

  end if;


  if old.status
     is distinct from
     new.status
  then

    insert into
      public.student_enrollment_events (
        enrollment_id,
        event_type,
        from_class_id,
        to_class_id,
        from_status,
        to_status,
        actor_id
      )
    values (
      new.id,
      'status_changed',
      old.class_id,
      new.class_id,
      old.status,
      new.status,
      auth.uid()
    );

  end if;


  return new;

end;
$function$;
CREATE OR REPLACE FUNCTION public.prepare_student_enrollment()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_student_role text;

  v_class_school_year_id uuid;
  v_class_school_year_name text;

  v_school_year_name text;
  v_year_code text;
begin

  -- ----------------------------------------------------------
  -- Vérifier que le profil est bien un apprenant
  -- ----------------------------------------------------------

  select p.role::text
  into v_student_role
  from public.profiles p
  where p.id = new.student_id;

  if not found
     or v_student_role <> 'student'
  then
    raise exception
      'Le profil sélectionné n''est pas un apprenant.';
  end if;


  -- ----------------------------------------------------------
  -- Année scolaire cible
  -- ----------------------------------------------------------

  select sy.name
  into v_school_year_name
  from public.school_years sy
  where sy.id = new.school_year_id;

  if not found then
    raise exception
      'Année scolaire introuvable.';
  end if;


  -- ----------------------------------------------------------
  -- Classe cible
  -- ----------------------------------------------------------

  select
    c.school_year_id,
    c.school_year
  into
    v_class_school_year_id,
    v_class_school_year_name
  from public.classes c
  where c.id = new.class_id;

  if not found then
    raise exception
      'Classe introuvable.';
  end if;


  -- ----------------------------------------------------------
  -- Cohérence classe / année scolaire
  -- ----------------------------------------------------------

  if v_class_school_year_id is not null then

    if v_class_school_year_id <> new.school_year_id then
      raise exception
        'La classe sélectionnée ne correspond pas à l''année scolaire du dossier.';
    end if;

  else

    if v_class_school_year_name
       is distinct from
       v_school_year_name
    then
      raise exception
        'La classe sélectionnée ne correspond pas à l''année scolaire du dossier.';
    end if;

  end if;


  -- ----------------------------------------------------------
  -- Numéro d'inscription automatique
  -- Exemple : INS-2026-000001
  -- ----------------------------------------------------------

  if new.enrollment_number is null
     or btrim(new.enrollment_number) = ''
  then

    v_year_code :=
      substring(
        v_school_year_name
        from '([0-9]{4})'
      );

    if v_year_code is null then
      v_year_code :=
        to_char(current_date, 'YYYY');
    end if;

    new.enrollment_number :=
      'INS-' ||
      v_year_code ||
      '-' ||
      lpad(
        nextval(
          'public.student_enrollment_number_seq'::regclass
        )::text,
        6,
        '0'
      );

  end if;


  -- ----------------------------------------------------------
  -- Métadonnées
  -- ----------------------------------------------------------

  if tg_op = 'INSERT' then

    new.created_at :=
      coalesce(
        new.created_at,
        now()
      );

    if new.created_by is null then
      new.created_by := auth.uid();
    end if;

  end if;

  new.updated_at := now();

  if auth.uid() is not null then
    new.updated_by := auth.uid();
  end if;


  return new;

end;
$function$;
CREATE TRIGGER trg_prepare_student_enrollment BEFORE INSERT OR UPDATE ON public.student_enrollments FOR EACH ROW EXECUTE FUNCTION public.prepare_student_enrollment();
CREATE TRIGGER trg_log_student_enrollment_event AFTER INSERT OR UPDATE ON public.student_enrollments FOR EACH ROW EXECUTE FUNCTION public.log_student_enrollment_event();
INSERT INTO public.student_enrollments(student_id,school_year_id,class_id,status,enrolled_on,admission_type)
 VALUES('00000000-0000-4000-8000-000000000008','00000000-0000-4000-8000-000000000006','00000000-0000-4000-8000-000000000007','active',current_date-180,'continuing');
