-- Rollback-only sandbox fixture. Captured production table columns and core functions.
-- Never apply in production; all temporary DDL and data must be rolled back.
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_type t JOIN pg_namespace n ON n.oid=t.typnamespace WHERE n.nspname='public' AND t.typname='user_role') THEN CREATE TYPE public.user_role AS ENUM ('admin','teacher','student','parent','school_admin'); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_type t JOIN pg_namespace n ON n.oid=t.typnamespace WHERE n.nspname='public' AND t.typname='course_status') THEN CREATE TYPE public.course_status AS ENUM ('active','archived'); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_type t JOIN pg_namespace n ON n.oid=t.typnamespace WHERE n.nspname='public' AND t.typname='teacher_assignment_role') THEN CREATE TYPE public.teacher_assignment_role AS ENUM ('main','assistant'); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_type t JOIN pg_namespace n ON n.oid=t.typnamespace WHERE n.nspname='public' AND t.typname='resource_type') THEN CREATE TYPE public.resource_type AS ENUM ('pdf','video','link','file','word','powerpoint'); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_type t JOIN pg_namespace n ON n.oid=t.typnamespace WHERE n.nspname='public' AND t.typname='resource_visibility') THEN CREATE TYPE public.resource_visibility AS ENUM ('public_to_course','hidden'); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_type t JOIN pg_namespace n ON n.oid=t.typnamespace WHERE n.nspname='public' AND t.typname='assessment_type') THEN CREATE TYPE public.assessment_type AS ENUM ('quiz','assignment','exam'); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_type t JOIN pg_namespace n ON n.oid=t.typnamespace WHERE n.nspname='public' AND t.typname='assessment_status') THEN CREATE TYPE public.assessment_status AS ENUM ('draft','published','closed'); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_type t JOIN pg_namespace n ON n.oid=t.typnamespace WHERE n.nspname='public' AND t.typname='question_type') THEN CREATE TYPE public.question_type AS ENUM ('mcq','true_false','short_text'); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_type t JOIN pg_namespace n ON n.oid=t.typnamespace WHERE n.nspname='public' AND t.typname='submission_status') THEN CREATE TYPE public.submission_status AS ENUM ('in_progress','submitted','graded','published'); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_type t JOIN pg_namespace n ON n.oid=t.typnamespace WHERE n.nspname='public' AND t.typname='notification_type') THEN CREATE TYPE public.notification_type AS ENUM ('info','warning','success','error'); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_type t JOIN pg_namespace n ON n.oid=t.typnamespace WHERE n.nspname='public' AND t.typname='student_enrollment_status') THEN CREATE TYPE public.student_enrollment_status AS ENUM ('draft','active','withdrawn','completed','cancelled'); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_type t JOIN pg_namespace n ON n.oid=t.typnamespace WHERE n.nspname='public' AND t.typname='attendance_session_status') THEN CREATE TYPE public.attendance_session_status AS ENUM ('draft','open','closed','cancelled'); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_type t JOIN pg_namespace n ON n.oid=t.typnamespace WHERE n.nspname='public' AND t.typname='attendance_status') THEN CREATE TYPE public.attendance_status AS ENUM ('present','absent','late'); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_type t JOIN pg_namespace n ON n.oid=t.typnamespace WHERE n.nspname='public' AND t.typname='attendance_justification_status') THEN CREATE TYPE public.attendance_justification_status AS ENUM ('pending','approved','rejected'); END IF; END $$;
CREATE TABLE IF NOT EXISTS public.assessments (id uuid DEFAULT gen_random_uuid() NOT NULL,course_id uuid NOT NULL,section_id uuid,type assessment_type NOT NULL,title text NOT NULL,description text,due_at timestamp with time zone,time_limit_minutes integer,max_score numeric(8,2),status assessment_status DEFAULT 'draft'::assessment_status NOT NULL,created_by uuid NOT NULL,created_at timestamp with time zone DEFAULT now() NOT NULL,updated_at timestamp with time zone DEFAULT now() NOT NULL,submission_mode text DEFAULT 'online'::text,instruction_file_url text,instruction_file_name text,exam_content_mode text,exam_window_minutes integer,shuffle_questions boolean,exam_file_max_score numeric(10,2));
CREATE TABLE IF NOT EXISTS public.class_students (class_id uuid NOT NULL,student_id uuid NOT NULL,created_at timestamp with time zone DEFAULT now() NOT NULL);
CREATE TABLE IF NOT EXISTS public.class_teachers (class_id uuid NOT NULL,teacher_id uuid NOT NULL,assignment_role teacher_assignment_role DEFAULT 'main'::teacher_assignment_role NOT NULL,created_at timestamp with time zone DEFAULT now() NOT NULL);
CREATE TABLE IF NOT EXISTS public.course_enrollments (course_id uuid NOT NULL,student_id uuid NOT NULL,enrolled_at timestamp with time zone DEFAULT now() NOT NULL);
CREATE TABLE IF NOT EXISTS public.course_sections (id uuid DEFAULT gen_random_uuid() NOT NULL,course_id uuid NOT NULL,title text NOT NULL,order_index integer NOT NULL,created_at timestamp with time zone DEFAULT now() NOT NULL,updated_at timestamp with time zone DEFAULT now() NOT NULL);
CREATE TABLE IF NOT EXISTS public.course_subjects (course_id uuid NOT NULL,subject_id uuid NOT NULL,created_at timestamp with time zone DEFAULT now() NOT NULL,updated_at timestamp with time zone DEFAULT now() NOT NULL,created_by uuid,updated_by uuid);
CREATE TABLE IF NOT EXISTS public.course_teachers (course_id uuid NOT NULL,teacher_id uuid NOT NULL,created_at timestamp with time zone DEFAULT now() NOT NULL);
CREATE TABLE IF NOT EXISTS public.live_sessions (id uuid DEFAULT gen_random_uuid() NOT NULL,course_id uuid NOT NULL,class_id uuid NOT NULL,teacher_id uuid NOT NULL,title text NOT NULL,description text,starts_at timestamp with time zone NOT NULL,ends_at timestamp with time zone NOT NULL,status text DEFAULT 'scheduled'::text NOT NULL,started_at timestamp with time zone,finished_at timestamp with time zone,created_by uuid,created_at timestamp with time zone DEFAULT now() NOT NULL,updated_at timestamp with time zone DEFAULT now() NOT NULL);
CREATE TABLE IF NOT EXISTS public.resources (id uuid DEFAULT gen_random_uuid() NOT NULL,course_id uuid NOT NULL,section_id uuid,type resource_type NOT NULL,title text NOT NULL,url text NOT NULL,is_downloadable boolean DEFAULT false NOT NULL,visibility resource_visibility DEFAULT 'public_to_course'::resource_visibility NOT NULL,created_by uuid NOT NULL,created_at timestamp with time zone DEFAULT now() NOT NULL,updated_at timestamp with time zone DEFAULT now() NOT NULL);
CREATE TABLE IF NOT EXISTS public.student_enrollments (id uuid DEFAULT gen_random_uuid() NOT NULL,enrollment_number text NOT NULL,student_id uuid NOT NULL,school_year_id uuid NOT NULL,class_id uuid NOT NULL,status student_enrollment_status DEFAULT 'active'::student_enrollment_status NOT NULL,enrolled_on date DEFAULT CURRENT_DATE NOT NULL,admission_type text DEFAULT 'continuing'::text NOT NULL,previous_school text,notes text,created_at timestamp with time zone DEFAULT now() NOT NULL,updated_at timestamp with time zone DEFAULT now() NOT NULL,created_by uuid,updated_by uuid);
CREATE TABLE IF NOT EXISTS public.timetable_slots (id uuid DEFAULT gen_random_uuid() NOT NULL,school_year_id uuid NOT NULL,class_id uuid NOT NULL,course_id uuid NOT NULL,teacher_id uuid NOT NULL,room_id uuid,day_of_week smallint NOT NULL,starts_at time without time zone NOT NULL,ends_at time without time zone NOT NULL,notes text,is_active boolean DEFAULT true NOT NULL,created_by uuid DEFAULT auth.uid() NOT NULL,created_at timestamp with time zone DEFAULT now() NOT NULL,updated_at timestamp with time zone DEFAULT now() NOT NULL,time_window tsrange GENERATED ALWAYS AS (
CASE
    WHEN (ends_at > starts_at) THEN tsrange(('2000-01-01'::date + starts_at), ('2000-01-01'::date + ends_at), '[)'::text)
    ELSE 'empty'::tsrange
END) STORED,school_id uuid,school_course_link_id uuid,teacher_assignment_id uuid,row_version bigint,authority_stamp jsonb);
ALTER TABLE public.class_teachers ADD PRIMARY KEY(class_id,teacher_id);
ALTER TABLE public.course_teachers ADD PRIMARY KEY(course_id,teacher_id);
ALTER TABLE public.course_subjects ADD PRIMARY KEY(course_id);
ALTER TABLE public.class_students ADD PRIMARY KEY(class_id,student_id);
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
CREATE OR REPLACE FUNCTION public.is_admin()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(public.get_my_role() = 'admin'::public.user_role, false)
$function$
;
CREATE OR REPLACE FUNCTION public.is_teacher()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(public.get_my_role() = 'teacher'::public.user_role, false)
$function$
;
CREATE OR REPLACE FUNCTION public.is_parent() RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public AS $$ select coalesce(public.get_my_role()='parent'::public.user_role,false) $$;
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
CREATE OR REPLACE FUNCTION public.is_teacher_of_course(course_uuid uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (
    select 1
    from public.course_teachers ct
    where ct.course_id = course_uuid
      and ct.teacher_id = auth.uid()
  )
  or exists (
    select 1
    from public.courses c
    where c.id = course_uuid
      and c.created_by = auth.uid()
  )
$function$
;
CREATE OR REPLACE FUNCTION public.can_manage_course(course_uuid uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select
    public.is_admin()
    or public.is_teacher_of_course(course_uuid)
$function$
;
CREATE OR REPLACE FUNCTION public.can_access_course(course_uuid uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select
    public.is_admin()
    or public.is_teacher_of_course(course_uuid)
    or exists (
      select 1
      from public.course_enrollments ce
      where ce.course_id = course_uuid
        and ce.student_id = auth.uid()
    )
    or exists (
      select 1
      from public.parent_links pl
      join public.course_enrollments ce
        on ce.student_id = pl.student_id
      where pl.parent_id = auth.uid()
        and ce.course_id = course_uuid
    )
$function$
;
CREATE OR REPLACE FUNCTION public.validate_course_teacher_role()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
declare
  v_role public.user_role;
begin
  select role into v_role from public.profiles where id = new.teacher_id;
  if v_role is distinct from 'teacher'::public.user_role then
    raise exception 'course_teachers.teacher_id must reference a profile with role=teacher';
  end if;
  return new;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.validate_course_creator_role()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
declare
  v_role public.user_role;
begin
  select role into v_role from public.profiles where id = new.created_by;
  if v_role not in ('admin'::public.user_role, 'teacher'::public.user_role) then
    raise exception 'courses.created_by must be admin or teacher';
  end if;
  return new;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.set_assessment_publication(p_assessment_id uuid, p_publish boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  update public.assessments
  set
    status = case when p_publish then 'published'::assessment_status else 'draft'::assessment_status end,
    updated_at = now()
  where id = p_assessment_id
    and created_by = auth.uid()
    and status <> 'closed';

  if not found then
    raise exception 'Évaluation introuvable, non autorisée ou déjà clôturée.';
  end if;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.validate_timetable_slot()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$

declare
  v_class_school_year_id uuid;
  v_course_class_id uuid;
  v_course_status public.course_status;
  v_teacher_role public.user_role;
  v_room_active boolean;

begin

  -- ----------------------------------------------------------
  -- Classe + année scolaire
  -- ----------------------------------------------------------

  select
    c.school_year_id
  into
    v_class_school_year_id
  from public.classes c
  where c.id = new.class_id;


  if not found then
    raise exception
      'TIMETABLE_INVALID_CLASS: classe introuvable';
  end if;


  if v_class_school_year_id is null then
    raise exception
      'TIMETABLE_CLASS_WITHOUT_SCHOOL_YEAR: la classe ne possède pas de school_year_id';
  end if;


  if v_class_school_year_id <> new.school_year_id then
    raise exception
      'TIMETABLE_SCHOOL_YEAR_MISMATCH: l''année scolaire du créneau ne correspond pas à celle de la classe';
  end if;


  -- ----------------------------------------------------------
  -- Cours + classe
  -- ----------------------------------------------------------

  select
    co.class_id,
    co.status
  into
    v_course_class_id,
    v_course_status
  from public.courses co
  where co.id = new.course_id;


  if not found then
    raise exception
      'TIMETABLE_INVALID_COURSE: cours introuvable';
  end if;


  if v_course_class_id is null
     or v_course_class_id <> new.class_id then

    raise exception
      'TIMETABLE_COURSE_CLASS_MISMATCH: le cours n''appartient pas à la classe sélectionnée';

  end if;


  if v_course_status <> 'active'::public.course_status then
    raise exception
      'TIMETABLE_INACTIVE_COURSE: le cours sélectionné n''est pas actif';
  end if;


  -- ----------------------------------------------------------
  -- Enseignant
  -- ----------------------------------------------------------

  select
    p.role
  into
    v_teacher_role
  from public.profiles p
  where p.id = new.teacher_id;


  if not found
     or v_teacher_role <> 'teacher'::public.user_role then

    raise exception
      'TIMETABLE_INVALID_TEACHER: le profil sélectionné n''est pas un enseignant';

  end if;


  if not exists (
    select 1
    from public.course_teachers ct
    where ct.course_id = new.course_id
      and ct.teacher_id = new.teacher_id
  ) then

    raise exception
      'TIMETABLE_TEACHER_NOT_ASSIGNED_TO_COURSE: l''enseignant n''est pas affecté à ce cours';

  end if;


  if not exists (
    select 1
    from public.class_teachers ct
    where ct.class_id = new.class_id
      and ct.teacher_id = new.teacher_id
  ) then

    raise exception
      'TIMETABLE_TEACHER_NOT_ASSIGNED_TO_CLASS: l''enseignant n''est pas affecté à cette classe';

  end if;


  -- ----------------------------------------------------------
  -- Salle facultative
  -- ----------------------------------------------------------

  if new.room_id is not null then

    select
      r.is_active
    into
      v_room_active
    from public.rooms r
    where r.id = new.room_id;


    if not found then
      raise exception
        'TIMETABLE_INVALID_ROOM: salle introuvable';
    end if;


    if not v_room_active then
      raise exception
        'TIMETABLE_INACTIVE_ROOM: cette salle est inactive';
    end if;

  end if;


  return new;

end;

$function$
;
CREATE OR REPLACE FUNCTION schoolnet_private.live_can_read(p_class_id uuid, p_teacher_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select auth.uid() is not null and (
    public.is_admin()
    or (public.is_teacher() and p_teacher_id = auth.uid())
    or exists (
      select 1
      from public.student_enrollments se
      join public.class_students cs
        on cs.student_id = se.student_id and cs.class_id = se.class_id
      where se.student_id = auth.uid()
        and se.class_id = p_class_id
        and se.status::text = 'active'
    )
    or exists (
      select 1
      from public.parent_links pl
      join public.student_enrollments se on se.student_id = pl.student_id
      join public.class_students cs
        on cs.student_id = se.student_id and cs.class_id = se.class_id
      where pl.parent_id = auth.uid()
        and se.class_id = p_class_id
        and se.status::text = 'active'
    )
  );
$function$
;
CREATE OR REPLACE FUNCTION schoolnet_private.live_create_session(p_course_id uuid, p_teacher_id uuid, p_starts_at timestamp with time zone, p_ends_at timestamp with time zone, p_title text, p_description text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_class_id uuid;
  v_course_title text;
  v_title text;
  v_description text;
  v_session_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Connexion requise.';
  end if;

  if not (
    public.is_admin()
    or (public.is_teacher() and p_teacher_id = auth.uid())
  ) then
    raise exception 'Vous ne pouvez pas programmer cette seance.';
  end if;

  select co.class_id, co.title
    into v_class_id, v_course_title
  from public.courses co
  where co.id = p_course_id and co.status::text = 'active';

  if not found or v_class_id is null then
    raise exception 'Cours actif avec classe obligatoire.';
  end if;

  if not exists (
    select 1 from public.profiles p
    where p.id = p_teacher_id and p.role::text = 'teacher'
  ) then
    raise exception 'Enseignant invalide.';
  end if;

  if not exists (
    select 1 from public.class_teachers ct
    where ct.class_id = v_class_id and ct.teacher_id = p_teacher_id
  ) or not exists (
    select 1 from public.courses co
    where co.id = p_course_id
      and (
        co.created_by = p_teacher_id
        or exists (
          select 1 from public.course_teachers t
          where t.course_id = co.id and t.teacher_id = p_teacher_id
        )
      )
  ) then
    raise exception 'Enseignant non affecte au cours et a la classe.';
  end if;

  if not exists (
    select 1
    from public.classes c
    join public.school_years sy on (
      sy.id = c.school_year_id
      or (c.school_year_id is null and sy.name = c.school_year)
    )
    where c.id = v_class_id and sy.is_current = true
  ) then
    raise exception 'La classe doit appartenir a l''annee scolaire courante.';
  end if;

  if p_starts_at is null or p_ends_at is null
    or p_starts_at < now() - interval '5 minutes'
    or p_starts_at > now() + interval '365 days'
    or p_ends_at <= p_starts_at
    or p_ends_at > p_starts_at + interval '4 hours' then
    raise exception 'Horaire invalide (duree maximale : 4 heures).';
  end if;

  v_title := btrim(coalesce(nullif(p_title, ''), v_course_title));
  v_description := nullif(btrim(p_description), '');

  if v_title is null or char_length(v_title) not between 3 and 160
    or (v_description is not null and char_length(v_description) > 2000) then
    raise exception 'Titre ou description invalide.';
  end if;

  insert into public.live_sessions (
    course_id, class_id, teacher_id, title, description,
    starts_at, ends_at, status, created_by
  ) values (
    p_course_id, v_class_id, p_teacher_id, v_title, v_description,
    p_starts_at, p_ends_at, 'scheduled', auth.uid()
  ) returning id into v_session_id;

  return jsonb_build_object(
    'session_id', v_session_id, 'status', 'scheduled'
  );
end;
$function$
;
CREATE TRIGGER sg_fixture_creator BEFORE INSERT OR UPDATE ON public.courses FOR EACH ROW EXECUTE FUNCTION public.validate_course_creator_role();
CREATE TRIGGER sg_fixture_teacher BEFORE INSERT OR UPDATE ON public.course_teachers FOR EACH ROW EXECUTE FUNCTION public.validate_course_teacher_role();
CREATE TRIGGER sg_fixture_slot BEFORE INSERT OR UPDATE ON public.timetable_slots FOR EACH ROW EXECUTE FUNCTION public.validate_timetable_slot();
DO $$ DECLARE p record; BEGIN FOR p IN SELECT policyname FROM pg_policies WHERE schemaname='public' AND tablename='courses' LOOP EXECUTE format('DROP POLICY %I ON public.courses',p.policyname); END LOOP; END $$;
ALTER TABLE public.courses ENABLE ROW LEVEL SECURITY;
GRANT SELECT,INSERT,UPDATE,DELETE ON public.courses TO authenticated;
DO $$ DECLARE p record; BEGIN FOR p IN SELECT policyname FROM pg_policies WHERE schemaname='public' AND tablename='classes' LOOP EXECUTE format('DROP POLICY %I ON public.classes',p.policyname); END LOOP; END $$;
ALTER TABLE public.classes ENABLE ROW LEVEL SECURITY;
GRANT SELECT,INSERT,UPDATE,DELETE ON public.classes TO authenticated;
DO $$ DECLARE p record; BEGIN FOR p IN SELECT policyname FROM pg_policies WHERE schemaname='public' AND tablename='class_students' LOOP EXECUTE format('DROP POLICY %I ON public.class_students',p.policyname); END LOOP; END $$;
ALTER TABLE public.class_students ENABLE ROW LEVEL SECURITY;
GRANT SELECT,INSERT,UPDATE,DELETE ON public.class_students TO authenticated;
DO $$ DECLARE p record; BEGIN FOR p IN SELECT policyname FROM pg_policies WHERE schemaname='public' AND tablename='class_teachers' LOOP EXECUTE format('DROP POLICY %I ON public.class_teachers',p.policyname); END LOOP; END $$;
ALTER TABLE public.class_teachers ENABLE ROW LEVEL SECURITY;
GRANT SELECT,INSERT,UPDATE,DELETE ON public.class_teachers TO authenticated;
DO $$ DECLARE p record; BEGIN FOR p IN SELECT policyname FROM pg_policies WHERE schemaname='public' AND tablename='course_teachers' LOOP EXECUTE format('DROP POLICY %I ON public.course_teachers',p.policyname); END LOOP; END $$;
ALTER TABLE public.course_teachers ENABLE ROW LEVEL SECURITY;
GRANT SELECT,INSERT,UPDATE,DELETE ON public.course_teachers TO authenticated;
DO $$ DECLARE p record; BEGIN FOR p IN SELECT policyname FROM pg_policies WHERE schemaname='public' AND tablename='assessments' LOOP EXECUTE format('DROP POLICY %I ON public.assessments',p.policyname); END LOOP; END $$;
ALTER TABLE public.assessments ENABLE ROW LEVEL SECURITY;
GRANT SELECT,INSERT,UPDATE,DELETE ON public.assessments TO authenticated;
CREATE POLICY fixture_classes ON public.classes FOR SELECT TO authenticated USING(public.is_admin() OR learning_context='legacy_unclassified');
CREATE POLICY sg_free_class_own_family ON public.classes FOR SELECT TO authenticated USING (((learning_context = 'free_group'::text) AND (EXISTS ( SELECT 1
   FROM class_students cs
  WHERE ((cs.class_id = classes.id) AND ((cs.student_id = ( SELECT auth.uid() AS uid)) OR is_linked_parent_of(cs.student_id))))))) ;
CREATE POLICY class_students_admin_write ON public.class_students FOR ALL TO authenticated USING (is_admin()) WITH CHECK (is_admin());
CREATE POLICY class_students_select_admin_teacher_student_parent ON public.class_students FOR SELECT TO authenticated USING ((is_admin() OR (student_id = auth.uid()) OR is_linked_parent_of(student_id) OR (EXISTS ( SELECT 1
   FROM class_teachers ct
  WHERE ((ct.class_id = class_students.class_id) AND (ct.teacher_id = auth.uid())))))) ;
CREATE POLICY class_teachers_admin_write ON public.class_teachers FOR ALL TO authenticated USING (is_admin()) WITH CHECK (is_admin());
CREATE POLICY class_teachers_select_admin_or_own ON public.class_teachers FOR SELECT TO authenticated USING ((is_admin() OR (teacher_id = auth.uid()))) ;
CREATE POLICY courses_delete_if_manageable ON public.courses FOR DELETE TO authenticated USING (can_manage_course(id)) ;
CREATE POLICY courses_insert_admin_or_teacher ON public.courses FOR INSERT TO authenticated  WITH CHECK ((is_admin() OR (is_teacher() AND (created_by = auth.uid()))));
CREATE POLICY courses_select_if_accessible ON public.courses FOR SELECT TO authenticated USING (can_access_course(id)) ;
CREATE POLICY courses_student_read_class ON public.courses FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM class_students cs
  WHERE ((cs.class_id = courses.class_id) AND (cs.student_id = auth.uid()))))) ;
CREATE POLICY courses_student_read_enrolled ON public.courses FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM course_enrollments ce
  WHERE ((ce.course_id = courses.id) AND (ce.student_id = auth.uid()))))) ;
CREATE POLICY courses_update_if_manageable ON public.courses FOR UPDATE TO authenticated USING (can_manage_course(id)) WITH CHECK (can_manage_course(id));
CREATE POLICY course_teachers_select_if_related ON public.course_teachers FOR SELECT TO authenticated USING ((is_admin() OR (teacher_id = auth.uid()) OR can_access_course(course_id))) ;
CREATE POLICY course_teachers_write_manageable_course ON public.course_teachers FOR ALL TO authenticated USING (can_manage_course(course_id)) WITH CHECK (can_manage_course(course_id));
CREATE POLICY assessments_select_if_course_accessible ON public.assessments FOR SELECT TO authenticated USING (can_access_course(course_id)) ;
CREATE POLICY assessments_write_if_course_manageable ON public.assessments FOR ALL TO authenticated USING (can_manage_course(course_id)) WITH CHECK (can_manage_course(course_id));
GRANT USAGE ON SCHEMA schoolnet_private TO authenticated;
CREATE TABLE public.assessment_submissions (id uuid DEFAULT gen_random_uuid() NOT NULL,assessment_id uuid NOT NULL,student_id uuid NOT NULL,status submission_status DEFAULT 'in_progress'::submission_status NOT NULL,score numeric(6,2),feedback text,started_at timestamp with time zone DEFAULT now() NOT NULL,submitted_at timestamp with time zone,graded_at timestamp with time zone,graded_by uuid,published_at timestamp with time zone,created_at timestamp with time zone DEFAULT now() NOT NULL,updated_at timestamp with time zone DEFAULT now() NOT NULL,freeform_answer text,freeform_score numeric(10,2),freeform_feedback text);
ALTER TABLE public.resources ENABLE ROW LEVEL SECURITY;
GRANT SELECT,INSERT,UPDATE,DELETE ON public.resources TO authenticated;
ALTER TABLE public.course_sections ENABLE ROW LEVEL SECURITY;
GRANT SELECT,INSERT,UPDATE,DELETE ON public.course_sections TO authenticated;
ALTER TABLE public.assessment_submissions ENABLE ROW LEVEL SECURITY;
GRANT SELECT,INSERT,UPDATE,DELETE ON public.assessment_submissions TO authenticated;
CREATE POLICY assessment_submissions_select_admin ON public.assessment_submissions FOR SELECT TO authenticated USING (is_admin()) ;
CREATE POLICY parent_read_linked_child_assessment_submissions ON public.assessment_submissions FOR SELECT TO authenticated USING (is_linked_parent_of(student_id)) ;
CREATE POLICY students_manage_own_submissions ON public.assessment_submissions FOR ALL TO authenticated USING ((student_id = auth.uid())) WITH CHECK ((student_id = auth.uid()));
CREATE POLICY teachers_view_submissions_for_own_assessments ON public.assessment_submissions FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM assessments a
  WHERE ((a.id = assessment_submissions.assessment_id) AND (a.created_by = auth.uid()))))) ;
CREATE POLICY course_sections_select_if_course_accessible ON public.course_sections FOR SELECT TO authenticated USING (can_access_course(course_id)) ;
CREATE POLICY course_sections_teacher_manage_own_course ON public.course_sections FOR ALL TO authenticated USING ((EXISTS ( SELECT 1
   FROM courses c
  WHERE ((c.id = course_sections.course_id) AND (c.created_by = auth.uid()))))) WITH CHECK ((EXISTS ( SELECT 1
   FROM courses c
  WHERE ((c.id = course_sections.course_id) AND (c.created_by = auth.uid())))));
CREATE POLICY course_sections_write_if_course_manageable ON public.course_sections FOR ALL TO authenticated USING (can_manage_course(course_id)) WITH CHECK (can_manage_course(course_id));
CREATE POLICY resources_select_if_course_accessible_and_visible ON public.resources FOR SELECT TO authenticated USING ((can_access_course(course_id) AND ((visibility = 'public_to_course'::resource_visibility) OR can_manage_course(course_id)))) ;
CREATE POLICY resources_teacher_manage_own_course ON public.resources FOR ALL TO authenticated USING ((EXISTS ( SELECT 1
   FROM courses c
  WHERE ((c.id = resources.course_id) AND (c.created_by = auth.uid()))))) WITH CHECK (((created_by = auth.uid()) AND (EXISTS ( SELECT 1
   FROM courses c
  WHERE ((c.id = resources.course_id) AND (c.created_by = auth.uid()))))));
CREATE POLICY resources_write_if_course_manageable ON public.resources FOR ALL TO authenticated USING (can_manage_course(course_id)) WITH CHECK (can_manage_course(course_id));
CREATE TABLE public.homework_submissions (id uuid DEFAULT gen_random_uuid() NOT NULL,homework_id uuid NOT NULL,student_id uuid NOT NULL,file_url text,file_name text,note text,submitted_at timestamp with time zone,status submission_status DEFAULT 'in_progress'::submission_status NOT NULL,score numeric(6,2),feedback text,graded_at timestamp with time zone,graded_by uuid,published_at timestamp with time zone,created_at timestamp with time zone DEFAULT now() NOT NULL,updated_at timestamp with time zone DEFAULT now() NOT NULL,detailed_feedback text);
ALTER TABLE public.homework_submissions ENABLE ROW LEVEL SECURITY;
GRANT SELECT,INSERT,UPDATE,DELETE ON public.homework_submissions TO authenticated;
CREATE POLICY homework_submissions_select_admin ON public.homework_submissions FOR SELECT TO authenticated USING (is_admin()) ;
CREATE POLICY parent_read_linked_child_homework_submissions ON public.homework_submissions FOR SELECT TO authenticated USING (is_linked_parent_of(student_id)) ;
CREATE POLICY students_manage_own_homework_submissions ON public.homework_submissions FOR ALL TO authenticated USING ((student_id = auth.uid())) WITH CHECK ((student_id = auth.uid()));
CREATE POLICY teachers_read_homework_submissions ON public.homework_submissions FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM assessments a
  WHERE ((a.id = homework_submissions.homework_id) AND (a.created_by = auth.uid()) AND (a.type = 'assignment'::assessment_type))))) ;
