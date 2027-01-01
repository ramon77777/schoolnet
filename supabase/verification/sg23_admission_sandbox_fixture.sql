-- Fixture temporaire exclusivement pour schoolnet-auth-sandbox, dans une transaction ROLLBACK.
CREATE TYPE public.student_enrollment_status AS ENUM ('draft','active','withdrawn','completed','cancelled');
CREATE SEQUENCE public.student_enrollment_number_seq;
CREATE TABLE public.class_students (class_id uuid NOT NULL, student_id uuid NOT NULL, created_at timestamp with time zone DEFAULT now() NOT NULL);
CREATE TABLE public.public_enrollment_request_resolutions (request_id uuid NOT NULL, request_type text NOT NULL, parent_id uuid NOT NULL, student_id uuid NOT NULL, enrollment_id uuid, verification_note text NOT NULL, verified_by uuid NOT NULL, verified_at timestamp with time zone DEFAULT now() NOT NULL);
CREATE TABLE public.student_enrollment_events (id uuid DEFAULT gen_random_uuid() NOT NULL, enrollment_id uuid NOT NULL, event_type text NOT NULL, from_class_id uuid, to_class_id uuid, from_status student_enrollment_status, to_status student_enrollment_status, note text, actor_id uuid, created_at timestamp with time zone DEFAULT now() NOT NULL);
CREATE TABLE public.student_enrollments (id uuid DEFAULT gen_random_uuid() NOT NULL, enrollment_number text NOT NULL, student_id uuid NOT NULL, school_year_id uuid NOT NULL, class_id uuid NOT NULL, status student_enrollment_status DEFAULT 'active'::student_enrollment_status NOT NULL, enrolled_on date DEFAULT CURRENT_DATE NOT NULL, admission_type text DEFAULT 'continuing'::text NOT NULL, previous_school text, notes text, created_at timestamp with time zone DEFAULT now() NOT NULL, updated_at timestamp with time zone DEFAULT now() NOT NULL, created_by uuid, updated_by uuid);
ALTER TABLE public.class_students ADD CONSTRAINT class_students_pkey PRIMARY KEY (class_id, student_id);
ALTER TABLE public.public_enrollment_request_resolutions ADD CONSTRAINT public_enrollment_request_resolutions_pkey PRIMARY KEY (request_id);
ALTER TABLE public.public_enrollment_request_resolutions ADD CONSTRAINT schoolnet_request_resolutions_distinct_chk CHECK ((parent_id <> student_id));
ALTER TABLE public.public_enrollment_request_resolutions ADD CONSTRAINT schoolnet_request_resolutions_note_chk CHECK (((char_length(btrim(verification_note)) >= 10) AND (char_length(btrim(verification_note)) <= 1000)));
ALTER TABLE public.public_enrollment_request_resolutions ADD CONSTRAINT schoolnet_request_resolutions_type_chk CHECK ((((request_type = 'student_enrollment'::text) AND (enrollment_id IS NOT NULL)) OR ((request_type = 'parent_access'::text) AND (enrollment_id IS NULL))));
ALTER TABLE public.student_enrollment_events ADD CONSTRAINT student_enrollment_events_pkey PRIMARY KEY (id);
ALTER TABLE public.student_enrollment_events ADD CONSTRAINT student_enrollment_events_type_check CHECK ((event_type = ANY (ARRAY['created'::text, 'class_changed'::text, 'status_changed'::text])));
ALTER TABLE public.student_enrollments ADD CONSTRAINT student_enrollments_admission_type_check CHECK ((admission_type = ANY (ARRAY['new'::text, 'continuing'::text, 'transfer'::text, 'reentry'::text])));
ALTER TABLE public.student_enrollments ADD CONSTRAINT student_enrollments_enrollment_number_key UNIQUE (enrollment_number);
ALTER TABLE public.student_enrollments ADD CONSTRAINT student_enrollments_pkey PRIMARY KEY (id);
ALTER TABLE public.student_enrollments ADD CONSTRAINT student_enrollments_student_year_key UNIQUE (student_id, school_year_id);
ALTER TABLE public.class_students ADD CONSTRAINT class_students_class_id_fkey FOREIGN KEY (class_id) REFERENCES classes(id) ON DELETE CASCADE;
ALTER TABLE public.class_students ADD CONSTRAINT class_students_student_id_fkey FOREIGN KEY (student_id) REFERENCES profiles(id) ON DELETE CASCADE;
ALTER TABLE public.public_enrollment_request_resolutions ADD CONSTRAINT public_enrollment_request_resolutions_enrollment_id_fkey FOREIGN KEY (enrollment_id) REFERENCES student_enrollments(id) ON DELETE RESTRICT;
ALTER TABLE public.public_enrollment_request_resolutions ADD CONSTRAINT public_enrollment_request_resolutions_parent_id_fkey FOREIGN KEY (parent_id) REFERENCES profiles(id) ON DELETE RESTRICT;
ALTER TABLE public.public_enrollment_request_resolutions ADD CONSTRAINT public_enrollment_request_resolutions_request_id_fkey FOREIGN KEY (request_id) REFERENCES public_enrollment_requests(id) ON DELETE RESTRICT;
ALTER TABLE public.public_enrollment_request_resolutions ADD CONSTRAINT public_enrollment_request_resolutions_student_id_fkey FOREIGN KEY (student_id) REFERENCES profiles(id) ON DELETE RESTRICT;
ALTER TABLE public.public_enrollment_request_resolutions ADD CONSTRAINT public_enrollment_request_resolutions_verified_by_fkey FOREIGN KEY (verified_by) REFERENCES profiles(id) ON DELETE RESTRICT;
ALTER TABLE public.student_enrollment_events ADD CONSTRAINT student_enrollment_events_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES profiles(id) ON DELETE SET NULL;
ALTER TABLE public.student_enrollment_events ADD CONSTRAINT student_enrollment_events_enrollment_id_fkey FOREIGN KEY (enrollment_id) REFERENCES student_enrollments(id) ON DELETE CASCADE;
ALTER TABLE public.student_enrollment_events ADD CONSTRAINT student_enrollment_events_from_class_id_fkey FOREIGN KEY (from_class_id) REFERENCES classes(id) ON DELETE SET NULL;
ALTER TABLE public.student_enrollment_events ADD CONSTRAINT student_enrollment_events_to_class_id_fkey FOREIGN KEY (to_class_id) REFERENCES classes(id) ON DELETE SET NULL;
ALTER TABLE public.student_enrollments ADD CONSTRAINT student_enrollments_class_id_fkey FOREIGN KEY (class_id) REFERENCES classes(id) ON DELETE RESTRICT;
ALTER TABLE public.student_enrollments ADD CONSTRAINT student_enrollments_created_by_fkey FOREIGN KEY (created_by) REFERENCES profiles(id) ON DELETE SET NULL;
ALTER TABLE public.student_enrollments ADD CONSTRAINT student_enrollments_school_year_id_fkey FOREIGN KEY (school_year_id) REFERENCES school_years(id) ON DELETE RESTRICT;
ALTER TABLE public.student_enrollments ADD CONSTRAINT student_enrollments_student_id_fkey FOREIGN KEY (student_id) REFERENCES profiles(id) ON DELETE CASCADE;
ALTER TABLE public.student_enrollments ADD CONSTRAINT student_enrollments_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES profiles(id) ON DELETE SET NULL;
CREATE UNIQUE INDEX schoolnet_request_resolutions_one_enrollment ON public.public_enrollment_request_resolutions(enrollment_id) WHERE enrollment_id IS NOT NULL;
CREATE OR REPLACE FUNCTION public.get_my_role()
 RETURNS user_role
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select p.role
  from public.profiles p
  where p.id = auth.uid()
$function$
;
CREATE OR REPLACE FUNCTION public.is_parent()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(public.get_my_role() = 'parent'::public.user_role, false)
$function$;
CREATE OR REPLACE FUNCTION public.admin_finalize_public_enrollment_request(p_request_id uuid, p_parent_id uuid, p_student_id uuid, p_enrollment_id uuid, p_verified boolean, p_verification_note text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
DECLARE
  v_request public.public_enrollment_requests%ROWTYPE;
  v_existing public.public_enrollment_request_resolutions%ROWTYPE;
  v_enrollment public.student_enrollments%ROWTYPE;
  v_parent_role text;
  v_student_role text;
  v_actor uuid;
  v_result jsonb;
BEGIN
  v_actor := auth.uid();
  IF v_actor IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'Acces reserve a l administration.'
      USING ERRCODE='42501';
  END IF;

  IF p_request_id IS NULL OR p_parent_id IS NULL OR p_student_id IS NULL
     OR p_parent_id=p_student_id
     OR p_verified IS DISTINCT FROM TRUE
     OR p_verification_note IS NULL
     OR pg_catalog.char_length(pg_catalog.btrim(p_verification_note)) NOT BETWEEN 10 AND 1000
  THEN
    RAISE EXCEPTION
      'Selectionnez les deux comptes, confirmez la verification familiale et renseignez une note de 10 a 1000 caracteres.';
  END IF;

  -- Verrou pour serialiser les clics repetes et la concurrence d'administrateurs.
  SELECT * INTO v_request
  FROM public.public_enrollment_requests
  WHERE id=p_request_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Demande publique introuvable.';
  END IF;

  IF v_request.status='rejected' THEN
    RAISE EXCEPTION 'Une demande refusee ne peut pas etre finalisee.';
  END IF;
  IF v_request.request_type NOT IN ('student_enrollment','parent_access') THEN
    RAISE EXCEPTION 'Type de demande incompatible.';
  END IF;

  IF (v_request.request_type='student_enrollment' AND p_enrollment_id IS NULL)
     OR (v_request.request_type='parent_access' AND p_enrollment_id IS NOT NULL)
  THEN
    RAISE EXCEPTION
      'Une demande inscription exige un dossier scolaire ; une demande acces parent ne doit pas en creer.';
  END IF;

  -- Sur une demande anciennement Traitee sans resolution, la RPC permet
  -- une regularisation explicite avec nouvelle preuve et evenement d'audit.
  SELECT * INTO v_existing
  FROM public.public_enrollment_request_resolutions
  WHERE request_id=p_request_id
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing.parent_id IS DISTINCT FROM p_parent_id
      OR v_existing.student_id IS DISTINCT FROM p_student_id
      OR v_existing.enrollment_id IS DISTINCT FROM p_enrollment_id
    THEN
      RAISE EXCEPTION 'Cette demande est deja rattachee a des comptes ou a un dossier different.';
    END IF;
    IF v_request.status<>'processed' THEN
      RAISE EXCEPTION 'Rattachement existant sans statut Traitee : contacter l administration.';
    END IF;
    IF NOT EXISTS (
       SELECT 1 FROM public.parent_links l
       WHERE l.parent_id=p_parent_id AND l.student_id=p_student_id
    ) OR NOT EXISTS (
       SELECT 1 FROM public.profiles p
       WHERE p.id=p_parent_id
         AND p_student_id=ANY(COALESCE(p.child_ids,ARRAY[]::uuid[]))
    ) THEN
      RAISE EXCEPTION 'Rattachement historique incoherent : verifier le lien familial avant de poursuivre.';
    END IF;
    RETURN pg_catalog.jsonb_build_object(
      'request_id',v_request.id,
      'reference',v_request.reference,
      'status','processed',
      'parent_id',v_existing.parent_id,
      'student_id',v_existing.student_id,
      'enrollment_id',v_existing.enrollment_id,
      'verified_at',v_existing.verified_at,
      'already_finalized',true
    );
  END IF;

  SELECT p.role::text INTO v_parent_role
  FROM public.profiles p WHERE p.id=p_parent_id;
  SELECT p.role::text INTO v_student_role
  FROM public.profiles p WHERE p.id=p_student_id;
  IF v_parent_role IS DISTINCT FROM 'parent'
     OR v_student_role IS DISTINCT FROM 'student'
  THEN
    RAISE EXCEPTION 'Le responsable doit etre Parent/Tuteur et l enfant doit etre Apprenant.';
  END IF;

  -- Refuser le rattachement de comptes desactives ; le controle n'utilise
  -- aucune donnee modifiable par les utilisateurs (ex. user_metadata).
  IF EXISTS (
    SELECT 1 FROM auth.users u
    WHERE u.id IN (p_parent_id,p_student_id)
      AND u.banned_until IS NOT NULL
      AND u.banned_until > pg_catalog.now()
  ) THEN
    RAISE EXCEPTION 'Un compte selectionne est desactive : reactiver le compte avant de finaliser.';
  END IF;

  IF v_request.request_type='student_enrollment' THEN
    SELECT * INTO v_enrollment
    FROM public.student_enrollments
    WHERE id=p_enrollment_id;
    IF NOT FOUND OR v_enrollment.student_id IS DISTINCT FROM p_student_id THEN
      RAISE EXCEPTION 'Le dossier scolaire ne correspond pas a l apprenant selectionne.';
    END IF;
    IF v_enrollment.status::text NOT IN ('active','completed') THEN
      RAISE EXCEPTION 'Le dossier scolaire selectionne doit etre valide (actif ou termine).';
    END IF;
  END IF;

  -- Lien familial cree si absent, uniquement apres attestation explicite.
  -- La contrainte unique (parent_id,student_id) previent les doublons.
  INSERT INTO public.parent_links(parent_id,student_id,relation_type)
  VALUES (p_parent_id,p_student_id,v_request.guardian_relationship)
  ON CONFLICT(parent_id,student_id) DO NOTHING;

  IF NOT EXISTS (
    SELECT 1 FROM public.parent_links l
    WHERE l.parent_id=p_parent_id AND l.student_id=p_student_id
  ) THEN
    RAISE EXCEPTION 'Impossible de verifier ou etablir le lien familial.';
  END IF;

  -- SCHOOLNET utilise aussi profiles.child_ids (notamment pour la messagerie
  -- familiale). Synchroniser uniquement apres verification Admin, sans doublon
  -- et sans effacer les enfants deja rattaches.
  UPDATE public.profiles p
  SET child_ids = CASE
    WHEN p_student_id = ANY(COALESCE(p.child_ids, ARRAY[]::uuid[]))
      THEN p.child_ids
    ELSE pg_catalog.array_append(COALESCE(p.child_ids, ARRAY[]::uuid[]), p_student_id)
  END
  WHERE p.id=p_parent_id AND p.role::text='parent';

  IF NOT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id=p_parent_id AND p_student_id=ANY(COALESCE(p.child_ids, ARRAY[]::uuid[]))
  ) THEN
    RAISE EXCEPTION 'Synchronisation du lien familial impossible.';
  END IF;

  -- L'index unique enrollment_id evite une double admission vers le meme
  -- dossier ; la transaction annulera aussi un parent_link si elle echoue.
  INSERT INTO public.public_enrollment_request_resolutions(
    request_id,request_type,parent_id,student_id,enrollment_id,
    verification_note,verified_by
  ) VALUES (
    p_request_id,v_request.request_type,p_parent_id,p_student_id,p_enrollment_id,
    pg_catalog.btrim(p_verification_note),v_actor
  );

  IF v_request.status IS DISTINCT FROM 'processed' THEN
    UPDATE public.public_enrollment_requests
    SET status='processed',
        reviewed_by=v_actor,
        reviewed_at=pg_catalog.now(),
        updated_at=pg_catalog.now()
    WHERE id=p_request_id;
  ELSE
    -- Regularisation d'une demande ancienne : ne change pas son statut.
    UPDATE public.public_enrollment_requests
    SET reviewed_by=v_actor,
        reviewed_at=pg_catalog.now(),
        updated_at=pg_catalog.now()
    WHERE id=p_request_id;
  END IF;

  INSERT INTO public.public_enrollment_request_events(
    request_id,from_status,to_status,note,actor_id
  ) VALUES (
    p_request_id,v_request.status,'processed',
    CASE WHEN v_request.status='processed'
      THEN 'Regularisation de rattachement verifie (Lot 5.C).'
      ELSE 'Rattachement verifie et demande finalisee (Lot 5.C).' END,
    v_actor
  );

  SELECT pg_catalog.jsonb_build_object(
    'request_id',p_request_id,
    'reference',v_request.reference,
    'status','processed',
    'parent_id',p_parent_id,
    'student_id',p_student_id,
    'enrollment_id',p_enrollment_id,
    'verified_at',r.verified_at,
    'already_finalized',false
  ) INTO v_result
  FROM public.public_enrollment_request_resolutions r
  WHERE r.request_id=p_request_id;

  RETURN v_result;
END;
$function$
;
CREATE OR REPLACE FUNCTION public.admin_upsert_student_enrollment(p_student_id uuid, p_class_id uuid, p_enrolled_on date DEFAULT CURRENT_DATE, p_admission_type text DEFAULT 'continuing'::text, p_previous_school text DEFAULT NULL::text, p_notes text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_student_name text;

  v_class_name text;

  v_school_year_id uuid;
  v_school_year_name text;
  v_is_current_year boolean;

  v_enrollment_id uuid;
  v_enrollment_number text;

  v_previous_class_id uuid;
  v_previous_class_name text;

  v_target_status
    public.student_enrollment_status;
begin

  if not public.is_admin() then
    raise exception
      'Accès refusé.';
  end if;


  if p_admission_type not in (
    'new',
    'continuing',
    'transfer',
    'reentry'
  ) then
    raise exception
      'Type d''admission invalide.';
  end if;


  -- ----------------------------------------------------------
  -- Apprenant
  -- ----------------------------------------------------------

  select p.full_name
  into v_student_name
  from public.profiles p
  where p.id = p_student_id
    and p.role::text = 'student';

  if not found then
    raise exception
      'Apprenant introuvable.';
  end if;


  -- ----------------------------------------------------------
  -- Classe + année scolaire
  -- ----------------------------------------------------------

  select
    c.name,
    sy.id,
    sy.name,
    sy.is_current
  into
    v_class_name,
    v_school_year_id,
    v_school_year_name,
    v_is_current_year
  from public.classes c

  join public.school_years sy
    on (
      sy.id = c.school_year_id
      or (
        c.school_year_id is null
        and sy.name = c.school_year
      )
    )

  where c.id = p_class_id;

  if not found then
    raise exception
      'Classe ou année scolaire introuvable.';
  end if;


  v_target_status :=
    case
      when v_is_current_year
        then 'active'
          ::public.student_enrollment_status
      else 'completed'
          ::public.student_enrollment_status
    end;


  -- ----------------------------------------------------------
  -- Dossier existant ?
  -- ----------------------------------------------------------

  select
    se.id,
    se.class_id
  into
    v_enrollment_id,
    v_previous_class_id
  from public.student_enrollments se
  where se.student_id = p_student_id
    and se.school_year_id = v_school_year_id;


  if found then

    if v_previous_class_id
       is distinct from
       p_class_id
    then

      select c.name
      into v_previous_class_name
      from public.classes c
      where c.id = v_previous_class_id;

    end if;


    update public.student_enrollments se
    set
      class_id = p_class_id,
      status = v_target_status,
      admission_type = p_admission_type,
      previous_school = p_previous_school,
      notes = p_notes
    where se.id = v_enrollment_id
    returning
      se.enrollment_number
    into
      v_enrollment_number;

  else

    insert into public.student_enrollments (
      student_id,
      school_year_id,
      class_id,
      status,
      enrolled_on,
      admission_type,
      previous_school,
      notes
    )
    values (
      p_student_id,
      v_school_year_id,
      p_class_id,
      v_target_status,
      coalesce(
        p_enrolled_on,
        current_date
      ),
      p_admission_type,
      p_previous_school,
      p_notes
    )
    returning
      id,
      enrollment_number
    into
      v_enrollment_id,
      v_enrollment_number;

  end if;


  -- ----------------------------------------------------------
  -- Synchronisation class_students
  -- Une seule classe par apprenant / année
  -- ----------------------------------------------------------

  delete from public.class_students cs
  using public.classes c
  where cs.class_id = c.id
    and cs.student_id = p_student_id
    and (
      c.school_year_id = v_school_year_id
      or (
        c.school_year_id is null
        and c.school_year = v_school_year_name
      )
    )
    and cs.class_id <> p_class_id;


  insert into public.class_students (
    class_id,
    student_id
  )
  values (
    p_class_id,
    p_student_id
  )
  on conflict do nothing;


  -- ----------------------------------------------------------
  -- Classe courante du profil
  -- ----------------------------------------------------------

  if v_is_current_year then

    update public.profiles
    set class_name = v_class_name
    where id = p_student_id;

  end if;


  return jsonb_build_object(
    'enrollment_id',
      v_enrollment_id,

    'enrollment_number',
      v_enrollment_number,

    'student_id',
      p_student_id,

    'student_name',
      coalesce(
        v_student_name,
        'Apprenant'
      ),

    'class_id',
      p_class_id,

    'class_name',
      v_class_name,

    'school_year_id',
      v_school_year_id,

    'school_year',
      v_school_year_name,

    'previous_class',
      v_previous_class_name,

    'transferred',
      v_previous_class_id is not null
      and v_previous_class_id <> p_class_id,

    'status',
      v_target_status::text
  );

end;
$function$
;
CREATE OR REPLACE FUNCTION public.ensure_student_single_class_per_school_year()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_school_year text;
  v_role text;
  v_has_conflict boolean;
begin
  select c.school_year
  into v_school_year
  from public.classes c
  where c.id = new.class_id;

  if v_school_year is null then
    raise exception 'Classe introuvable.';
  end if;

  select p.role::text
  into v_role
  from public.profiles p
  where p.id = new.student_id;

  if v_role is null then
    raise exception 'Profil apprenant introuvable.';
  end if;

  if v_role <> 'student' then
    raise exception 'Seul un profil apprenant peut être affecté à une classe.';
  end if;

  if tg_op = 'UPDATE' then
    select exists (
      select 1
      from public.class_students cs
      join public.classes c
        on c.id = cs.class_id
      where cs.student_id = new.student_id
        and c.school_year = v_school_year
        and cs.class_id <> new.class_id
        and not (
          cs.class_id = old.class_id
          and cs.student_id = old.student_id
        )
    )
    into v_has_conflict;
  else
    select exists (
      select 1
      from public.class_students cs
      join public.classes c
        on c.id = cs.class_id
      where cs.student_id = new.student_id
        and c.school_year = v_school_year
        and cs.class_id <> new.class_id
    )
    into v_has_conflict;
  end if;

  if v_has_conflict then
    raise exception
      'Cet apprenant est déjà affecté à une autre classe pour l''année scolaire %.',
      v_school_year;
  end if;

  return new;
end;
$function$
;
CREATE OR REPLACE FUNCTION schoolnet_private.guard_public_request_resolution()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
BEGIN
  IF TG_OP='INSERT' THEN
    IF NEW.status='processed' THEN
      RAISE EXCEPTION 'Une demande ne peut etre creee directement comme traitee.';
    END IF;
    RETURN NEW;
  END IF;

  IF NEW.status='processed'
    AND OLD.status IS DISTINCT FROM NEW.status
    AND NOT EXISTS (
      SELECT 1 FROM public.public_enrollment_request_resolutions r
      WHERE r.request_id=NEW.id
    )
  THEN
    RAISE EXCEPTION
      'Rattachement verifie obligatoire avant le statut Traitee (Lot 5.C).';
  END IF;

  IF OLD.status='processed' AND NEW.status IS DISTINCT FROM OLD.status
    AND EXISTS (
      SELECT 1 FROM public.public_enrollment_request_resolutions r
      WHERE r.request_id=NEW.id
    )
  THEN
    RAISE EXCEPTION
      'Demande finalisee : le rattachement doit rester traçable et le statut Traitee conserve.';
  END IF;
  RETURN NEW;
END;
$function$
;
CREATE OR REPLACE FUNCTION public.is_linked_parent_of(student_uuid uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select
    public.is_parent()
    and exists (
      select 1
      from public.parent_links pl
      where pl.parent_id = auth.uid()
        and pl.student_id = student_uuid
    );
$function$
;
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
$function$
;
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
$function$
;
CREATE OR REPLACE FUNCTION public.validate_class_student_role()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
declare
  v_role public.user_role;
begin
  select role into v_role from public.profiles where id = new.student_id;
  if v_role is distinct from 'student'::public.user_role then
    raise exception 'class_students.student_id must reference a profile with role=student';
  end if;
  return new;
end;
$function$
;
CREATE TRIGGER trg_validate_class_student_role BEFORE INSERT OR UPDATE ON public.class_students FOR EACH ROW EXECUTE FUNCTION validate_class_student_role();
CREATE TRIGGER trg_class_students_set_updated_at BEFORE UPDATE ON public.class_students FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE TRIGGER trg_class_students_single_class_per_year BEFORE INSERT OR UPDATE OF class_id, student_id ON public.class_students FOR EACH ROW EXECUTE FUNCTION ensure_student_single_class_per_school_year();
CREATE TRIGGER trg_prepare_student_enrollment BEFORE INSERT OR UPDATE ON public.student_enrollments FOR EACH ROW EXECUTE FUNCTION prepare_student_enrollment();
CREATE TRIGGER trg_log_student_enrollment_event AFTER INSERT OR UPDATE ON public.student_enrollments FOR EACH ROW EXECUTE FUNCTION log_student_enrollment_event();
CREATE TRIGGER trg_schoolnet_public_request_verified_status BEFORE INSERT OR UPDATE OF status ON public.public_enrollment_requests FOR EACH ROW EXECUTE FUNCTION schoolnet_private.guard_public_request_resolution();
ALTER TABLE public.class_students ENABLE ROW LEVEL SECURITY;
GRANT SELECT ON public.class_students TO authenticated;
CREATE POLICY sg_fixture_class_students_read ON public.class_students FOR SELECT TO authenticated USING (public.is_admin() OR student_id=auth.uid() OR public.is_linked_parent_of(student_id));
ALTER TABLE public.student_enrollments ENABLE ROW LEVEL SECURITY;
GRANT SELECT,INSERT,UPDATE,DELETE ON public.student_enrollments TO authenticated;
CREATE POLICY sg_fixture_enrollment_admin ON public.student_enrollments FOR ALL TO authenticated USING(public.is_admin()) WITH CHECK(public.is_admin());
GRANT SELECT ON public.classes TO authenticated;
CREATE POLICY sg_fixture_existing_class_read ON public.classes FOR SELECT TO authenticated USING (public.is_admin() OR (public.get_my_role()::text IN ('student','teacher','parent') AND learning_context='legacy_unclassified'));

