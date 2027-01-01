-- Production parent/grade functions reused without changing their bodies.
CREATE TABLE IF NOT EXISTS schoolnet_private.school_assessment_links(assessment_id uuid);
CREATE OR REPLACE FUNCTION public.parent_can_read_child(p_child_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select public.is_linked_parent_of(p_child_id);
$function$
;
CREATE OR REPLACE FUNCTION public.get_parent_child_assessment_submissions(p_child_id uuid)
 RETURNS TABLE(assessment_id uuid, status submission_status, score numeric, submitted_at timestamp with time zone, published_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$

  select
    s.assessment_id,
    s.status,

    case
      when s.status = 'published'
        then s.score
      else null
    end as score,

    s.submitted_at,
    s.published_at

  from public.assessment_submissions s

  where s.student_id = p_child_id
    and not exists (
      select 1 from schoolnet_private.school_assessment_links official_link
      where official_link.assessment_id = s.assessment_id
    )

    and public.parent_can_read_child(
      p_child_id
    );

$function$
;
CREATE OR REPLACE FUNCTION public.get_parent_child_homework_submissions(p_child_id uuid)
 RETURNS TABLE(homework_id uuid, status submission_status, score numeric, submitted_at timestamp with time zone, published_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$

  select
    s.homework_id,
    s.status,

    case
      when s.status = 'published'
        then s.score
      else null
    end as score,

    s.submitted_at,
    s.published_at

  from public.homework_submissions s

  where s.student_id = p_child_id
    and not exists (
      select 1 from schoolnet_private.school_assessment_links official_link
      where official_link.assessment_id = s.homework_id
    )

    and public.parent_can_read_child(
      p_child_id
    );

$function$
;
CREATE OR REPLACE FUNCTION schoolnet_private.s4b3b0_is_official_assessment(p_assessment_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
 SELECT COALESCE(
  auth.uid() IS NOT NULL AND p_assessment_id IS NOT NULL
  AND EXISTS (
    SELECT 1 FROM schoolnet_private.school_assessment_links al
    WHERE al.assessment_id=p_assessment_id
  ),false);
$function$
;
CREATE OR REPLACE FUNCTION schoolnet_private.s4b3b0_protect_student_submission()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
DECLARE v_uid uuid:=auth.uid();
BEGIN
 IF TG_WHEN <> 'BEFORE' OR TG_OP NOT IN ('INSERT','UPDATE')
    OR TG_TABLE_SCHEMA<>'public'
    OR TG_TABLE_NAME NOT IN ('assessment_submissions','homework_submissions')
 THEN RAISE EXCEPTION 'S4B3B0_UNEXPECTED_TRIGGER'; END IF;
 IF v_uid IS NULL OR public.get_my_role()::text IS DISTINCT FROM 'student'
 THEN RETURN NEW; END IF;

 IF NEW.student_id IS DISTINCT FROM v_uid
  OR NEW.status::text NOT IN ('in_progress','submitted')
  OR NEW.score IS NOT NULL OR NEW.feedback IS NOT NULL
  OR NEW.graded_by IS NOT NULL OR NEW.graded_at IS NOT NULL
  OR NEW.published_at IS NOT NULL
 THEN RAISE EXCEPTION 'S4B3B0_STUDENT_CANNOT_SET_GRADE' USING ERRCODE='42501'; END IF;

 IF TG_TABLE_NAME='assessment_submissions' THEN
  IF NEW.freeform_score IS NOT NULL OR NEW.freeform_feedback IS NOT NULL
  THEN RAISE EXCEPTION 'S4B3B0_STUDENT_CANNOT_SET_GRADE' USING ERRCODE='42501'; END IF;
 ELSE
  IF NEW.detailed_feedback IS NOT NULL
  THEN RAISE EXCEPTION 'S4B3B0_STUDENT_CANNOT_SET_GRADE' USING ERRCODE='42501'; END IF;
 END IF;

 IF TG_OP='UPDATE' THEN
  IF NEW.id IS DISTINCT FROM OLD.id OR NEW.student_id IS DISTINCT FROM OLD.student_id
    OR OLD.status::text IN ('graded','published')
    OR NEW.score IS DISTINCT FROM OLD.score
    OR NEW.feedback IS DISTINCT FROM OLD.feedback
    OR NEW.graded_by IS DISTINCT FROM OLD.graded_by
    OR NEW.graded_at IS DISTINCT FROM OLD.graded_at
    OR NEW.published_at IS DISTINCT FROM OLD.published_at
  THEN RAISE EXCEPTION 'S4B3B0_STUDENT_IMMUTABLE_GRADING' USING ERRCODE='42501'; END IF;
  IF TG_TABLE_NAME='assessment_submissions' THEN
   IF NEW.assessment_id IS DISTINCT FROM OLD.assessment_id
     OR NEW.freeform_score IS DISTINCT FROM OLD.freeform_score
     OR NEW.freeform_feedback IS DISTINCT FROM OLD.freeform_feedback
   THEN RAISE EXCEPTION 'S4B3B0_STUDENT_IMMUTABLE_GRADING' USING ERRCODE='42501'; END IF;
  ELSE
   IF NEW.homework_id IS DISTINCT FROM OLD.homework_id
     OR NEW.detailed_feedback IS DISTINCT FROM OLD.detailed_feedback
   THEN RAISE EXCEPTION 'S4B3B0_STUDENT_IMMUTABLE_GRADING' USING ERRCODE='42501'; END IF;
  END IF;
 END IF;
 RETURN NEW;
END;
$function$
;
CREATE OR REPLACE FUNCTION public.mark_homework_submission_as_graded(p_submission_id uuid, p_score numeric, p_feedback text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
begin
  update public.homework_submissions hs
  set
    status = 'graded',
    score = p_score,
    feedback = p_feedback,
    graded_at = now(),
    graded_by = auth.uid(),
    updated_at = now()
  where hs.id = p_submission_id
    and exists (
      select 1
      from public.assessments a
      where a.id = hs.homework_id
        and a.created_by = auth.uid()
        and a.type = 'assignment'
        AND NOT schoolnet_private.s4b3b0_is_official_assessment(a.id)
    );

  if not found then
    raise exception 'Rendu introuvable ou non autorisé.';
  end if;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.mark_homework_submission_as_graded(p_submission_id uuid, p_score numeric, p_feedback text, p_detailed_feedback text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
begin
  update public.homework_submissions hs
  set
    status = 'graded',
    score = p_score,
    feedback = p_feedback,
    detailed_feedback = p_detailed_feedback,
    graded_at = now(),
    graded_by = auth.uid(),
    updated_at = now()
  where hs.id = p_submission_id
    and exists (
      select 1
      from public.assessments a
      where a.id = hs.homework_id
        and a.created_by = auth.uid()
        and a.type = 'assignment'
        AND NOT schoolnet_private.s4b3b0_is_official_assessment(a.id)
    );

  if not found then
    raise exception 'Rendu introuvable ou non autorisé.';
  end if;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.mark_submission_as_graded_v2(p_submission_id uuid, p_feedback text DEFAULT NULL::text, p_freeform_score numeric DEFAULT NULL::numeric, p_freeform_feedback text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare
  v_question_total numeric(10,2) := 0;
  v_file_score numeric(10,2) := 0;
  v_file_max numeric(10,2) := 0;
  v_assessment_max numeric(10,2) := 0;
  v_exam_content_mode text;
  v_total numeric(10,2) := 0;
  v_has_file_part boolean := false;
begin
  /*
   * Vérifie que la soumission existe
   * et que l'évaluation appartient bien à l'enseignant connecté.
   */
  select
    coalesce(a.max_score, 0),
    coalesce(a.exam_file_max_score, 0),
    a.exam_content_mode
  into
    v_assessment_max,
    v_file_max,
    v_exam_content_mode
  from public.assessment_submissions s
  join public.assessments a
    on a.id = s.assessment_id
  where s.id = p_submission_id
    and a.created_by = auth.uid()
    AND NOT schoolnet_private.s4b3b0_is_official_assessment(a.id);

  if not found then
    raise exception
      'Soumission introuvable ou non autorisée.';
  end if;

  v_has_file_part :=
    v_exam_content_mode in (
      'file_and_questions',
      'file_only'
    );

  /*
   * Total des questions SchoolNet.
   */
  select
    coalesce(sum(points_awarded), 0)
  into v_question_total
  from public.submission_question_grades
  where submission_id = p_submission_id;

  /*
   * Partie sujet fichier.
   */
  if v_has_file_part then
    v_file_score := coalesce(p_freeform_score, 0);

    if v_file_score < 0 then
      raise exception
        'La note du sujet fichier ne peut pas être négative.';
    end if;

    if v_file_score > v_file_max then
      raise exception
        'La note du sujet fichier (%) dépasse le maximum autorisé (%).',
        v_file_score,
        v_file_max;
    end if;
  else
    v_file_score := 0;
  end if;

  /*
   * Score global.
   */
  v_total := round(
    v_question_total + v_file_score,
    2
  );

  if v_assessment_max > 0
     and v_total > v_assessment_max then
    raise exception
      'Le score calculé (%) dépasse la note maximale de l''évaluation (%).',
      v_total,
      v_assessment_max;
  end if;

  /*
   * Enregistrement atomique de la correction.
   */
  update public.assessment_submissions
  set
    status = 'graded',
    score = v_total,
    feedback = p_feedback,
    freeform_score =
      case
        when v_has_file_part then v_file_score
        else null
      end,
    freeform_feedback =
      case
        when v_has_file_part
          then nullif(trim(p_freeform_feedback), '')
        else null
      end,
    graded_at = now(),
    graded_by = auth.uid()
  where id = p_submission_id;

  if not found then
    raise exception 'Soumission introuvable.';
  end if;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.publish_assessment_submission(p_submission_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT EXISTS (
    SELECT 1
      FROM public.assessment_submissions s
      JOIN public.assessments a ON a.id=s.assessment_id
    WHERE s.id=p_submission_id
      AND a.created_by=auth.uid()
      AND NOT schoolnet_private.s4b3b0_is_official_assessment(a.id)
  ) THEN
    RAISE EXCEPTION 'S4B3B0_GRADING_NOT_AUTHORIZED' USING ERRCODE='42501';
  END IF;
  update public.assessment_submissions
  set
    status = 'published',
    published_at = now()
  where id = p_submission_id
    and status = 'graded';

  if not found then
    raise exception 'Soumission introuvable ou non corrigée.';
  end if;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.publish_homework_submission(p_submission_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
begin
  update public.homework_submissions hs
  set
    status = 'published',
    published_at = now(),
    updated_at = now()
  where hs.id = p_submission_id
    and hs.status = 'graded'
    and exists (
      select 1
      from public.assessments a
      where a.id = hs.homework_id
        and a.created_by = auth.uid()
        and a.type = 'assignment'
        AND NOT schoolnet_private.s4b3b0_is_official_assessment(a.id)
    );

  if not found then
    raise exception 'Rendu introuvable ou non corrigé.';
  end if;
end;
$function$
;
CREATE TRIGGER trg_s4b3b0_protect_assessment_submissions BEFORE INSERT OR UPDATE ON public.assessment_submissions FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4b3b0_protect_student_submission();
CREATE TRIGGER trg_s4b3b0_protect_homework_submissions BEFORE INSERT OR UPDATE ON public.homework_submissions FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4b3b0_protect_student_submission();
CREATE TABLE public.submission_question_grades(submission_id uuid,points_awarded numeric);
