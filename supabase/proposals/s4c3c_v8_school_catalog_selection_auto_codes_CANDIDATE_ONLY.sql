-- S4-C.3-C: selected shared subjects per school and automatic immutable codes.
-- Additive to installed 20261201073619. No changes to grades or historical subject UUIDs.
BEGIN;
SET LOCAL lock_timeout='10s';
SET LOCAL statement_timeout='90s';
CREATE TABLE public.schoolnet_school_academic_catalog (
 school_id uuid NOT NULL REFERENCES public.schoolnet_schools(id) ON DELETE RESTRICT,
 subject_id uuid NOT NULL REFERENCES public.academic_subjects(id) ON DELETE RESTRICT,
 selected_by uuid DEFAULT auth.uid() REFERENCES auth.users(id),
 selected_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(school_id,subject_id)
);
ALTER TABLE public.schoolnet_school_academic_catalog ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.schoolnet_school_academic_catalog FROM PUBLIC, anon, authenticated;
GRANT SELECT,INSERT,DELETE ON public.schoolnet_school_academic_catalog TO authenticated;
CREATE INDEX schoolnet_school_academic_catalog_subject_idx ON public.schoolnet_school_academic_catalog(subject_id);

CREATE FUNCTION schoolnet_private.c3c_catalog_admin(p_school uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $fn$
 SELECT auth.uid() IS NOT NULL AND schoolnet_private.is_school_admin_for(p_school)
 AND EXISTS (SELECT 1 FROM public.schoolnet_school_memberships m
 WHERE m.school_id=p_school AND m.user_id=auth.uid() AND m.member_role='school_admin'
 AND m.status='active' AND m.revoked_at IS NULL);
$fn$;
REVOKE ALL ON FUNCTION schoolnet_private.c3c_catalog_admin(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION schoolnet_private.c3c_catalog_admin(uuid) TO authenticated;
CREATE POLICY c3c_catalog_read ON public.schoolnet_school_academic_catalog FOR SELECT TO authenticated
 USING (schoolnet_private.c3c_catalog_admin(school_id));
CREATE POLICY c3c_catalog_select_subject ON public.schoolnet_school_academic_catalog FOR INSERT TO authenticated
 WITH CHECK (schoolnet_private.c3c_catalog_admin(school_id) AND selected_by=auth.uid());
CREATE POLICY c3c_catalog_remove_subject ON public.schoolnet_school_academic_catalog FOR DELETE TO authenticated
 USING (schoolnet_private.c3c_catalog_admin(school_id));

-- The existing eight subject reference boundaries are also the source of historical preservation.
CREATE VIEW schoolnet_private.c3c_school_catalog_references WITH (security_invoker=true) AS
 SELECT school_id,subject_id FROM public.schoolnet_school_teacher_subject_assignments
 UNION ALL SELECT school_id,subject_id FROM public.schoolnet_school_assignment_events
 UNION ALL SELECT school_id,subject_id FROM schoolnet_private.school_course_links
 UNION ALL SELECT school_id,subject_id FROM schoolnet_private.school_teacher_coefficient_events
 UNION ALL SELECT c.school_id,s.subject_id FROM schoolnet_private.school_official_curriculum_subjects s
 JOIN schoolnet_private.school_official_curricula c ON c.id=s.curriculum_id
 UNION ALL SELECT p.school_id,c.subject_id FROM schoolnet_private.school_period_subject_coefficients c
 JOIN schoolnet_private.school_grading_periods p ON p.id=c.period_id
 UNION ALL SELECT c.school_id,s.subject_id FROM public.class_subject_settings s
 JOIN public.classes c ON c.id=s.class_id
 UNION ALL SELECT cl.school_id,s.subject_id FROM public.course_subjects s
 JOIN public.courses c ON c.id=s.course_id LEFT JOIN public.classes cl ON cl.id=c.class_id;
REVOKE ALL ON schoolnet_private.c3c_school_catalog_references FROM PUBLIC,anon,authenticated;

-- Backfill only shared subjects actually referenced by a school; no new subject or programme.
INSERT INTO public.schoolnet_school_academic_catalog(school_id,subject_id,selected_by)
 SELECT DISTINCT r.school_id,r.subject_id,NULL::uuid
 FROM schoolnet_private.c3c_school_catalog_references r
 JOIN public.academic_subjects s ON s.id=r.subject_id
 WHERE r.school_id IS NOT NULL AND s.school_id IS NULL;

CREATE FUNCTION schoolnet_private.c3c_catalog_selection_guard()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $fn$
BEGIN
 IF TG_OP='INSERT' THEN
  IF NOT schoolnet_private.c3c_catalog_admin(NEW.school_id)
    OR NEW.selected_by IS DISTINCT FROM auth.uid() THEN
   RAISE EXCEPTION 'C3C_CATALOG_ACCESS_DENIED' USING ERRCODE='42501';
  END IF;
  PERFORM 1 FROM public.academic_subjects s WHERE s.id=NEW.subject_id AND s.school_id IS NULL AND s.is_active FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'C3C_CATALOG_COMMON_ACTIVE_REQUIRED' USING ERRCODE='23514'; END IF;
  RETURN NEW;
 END IF;
 IF NOT schoolnet_private.c3c_catalog_admin(OLD.school_id) THEN
  RAISE EXCEPTION 'C3C_CATALOG_ACCESS_DENIED' USING ERRCODE='42501';
 END IF;
 -- PostgreSQL read-committed with row locks is required for safe concurrent removal.
 IF current_setting('transaction_isolation') <> 'read committed' THEN
  RAISE EXCEPTION 'C3C_CATALOG_RETRY_TRANSACTION' USING ERRCODE='40001';
 END IF;
 IF EXISTS(SELECT 1 FROM schoolnet_private.c3c_school_catalog_references r
  WHERE r.school_id=OLD.school_id AND r.subject_id=OLD.subject_id) THEN
  RAISE EXCEPTION 'C3C_CATALOG_SUBJECT_IN_USE' USING ERRCODE='23503';
 END IF;
 RETURN OLD;
END $fn$;
REVOKE ALL ON FUNCTION schoolnet_private.c3c_catalog_selection_guard() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER c3c_catalog_selection_guard BEFORE INSERT OR DELETE ON public.schoolnet_school_academic_catalog
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.c3c_catalog_selection_guard();

-- Allocate a global server-generated number, preserving all old codes.
CREATE SEQUENCE schoolnet_private.c3c_academic_subject_code_seq AS bigint START WITH 1 NO CYCLE;
REVOKE ALL ON SEQUENCE schoolnet_private.c3c_academic_subject_code_seq FROM PUBLIC,anon,authenticated;
DO $patch$
DECLARE def text; old_fragment text:='NEW.code := upper(btrim(NEW.code));';
BEGIN
 SELECT pg_get_functiondef('schoolnet_private.c3c_local_subject_write_guard()'::regprocedure) INTO def;
 IF (length(def)-length(replace(def,old_fragment,'')))<>length(old_fragment) THEN
  RAISE EXCEPTION 'C3C_CATALOG_CODE_GUARD_CHANGED';
 END IF;
 EXECUTE replace(def,old_fragment,$body$
 IF TG_OP='INSERT' THEN
  LOOP
   NEW.code := 'MAT-' || (SELECT lpad(n::text,greatest(5,length(n::text)),'0') FROM nextval('schoolnet_private.c3c_academic_subject_code_seq'::regclass) n);
   EXIT WHEN NOT EXISTS (SELECT 1 FROM public.academic_subjects s WHERE upper(btrim(s.code))=NEW.code);
  END LOOP;
 ELSIF NEW.code IS DISTINCT FROM OLD.code THEN
  RAISE EXCEPTION 'C3C_CATALOG_CODE_IMMUTABLE' USING ERRCODE='42501';
 END IF;
 $body$);
END $patch$;
-- Preserve the original local guard; extend it to every reference including historical events.
CREATE FUNCTION schoolnet_private.c3c_catalog_subject_retirement_guard()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $fn$
BEGIN
 IF TG_OP='DELETE' OR (OLD.is_active AND NOT NEW.is_active) THEN
  IF current_setting('transaction_isolation') <> 'read committed' THEN
   RAISE EXCEPTION 'C3C_CATALOG_RETRY_TRANSACTION' USING ERRCODE='40001';
  END IF;
  IF EXISTS(SELECT 1 FROM schoolnet_private.c3c_school_catalog_references WHERE subject_id=OLD.id)
   OR EXISTS(SELECT 1 FROM public.schoolnet_school_academic_catalog WHERE subject_id=OLD.id)
  THEN RAISE EXCEPTION 'C3C_CATALOG_SUBJECT_IN_USE' USING ERRCODE='23503'; END IF;
 END IF;
 IF TG_OP='DELETE' THEN RETURN OLD; END IF;
 RETURN NEW;
END $fn$;
REVOKE ALL ON FUNCTION schoolnet_private.c3c_catalog_subject_retirement_guard() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER c3c_catalog_subject_retirement_guard BEFORE DELETE OR UPDATE OF is_active ON public.academic_subjects
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.c3c_catalog_subject_retirement_guard();

-- Reuse the installed boundary trigger. Common V1 references without school_id remain unchanged.
DO $patch$
DECLARE def text;
 old_early text:='IF NOT FOUND OR v_owner IS NULL THEN RETURN NEW; END IF;';
 old_scope text:='IF v_school IS DISTINCT FROM v_owner THEN';
BEGIN
 SELECT pg_get_functiondef('schoolnet_private.c3c_subject_fk_scope_guard()'::regprocedure) INTO def;
 IF (length(def)-length(replace(def,old_early,'')))<>length(old_early)
 OR (length(def)-length(replace(def,old_scope,'')))<>length(old_scope) THEN
  RAISE EXCEPTION 'C3C_CATALOG_FK_GUARD_CHANGED';
 END IF;
 def:=replace(def,old_early,'IF NOT FOUND THEN RETURN NEW; END IF;');
 def:=replace(def,'IF v_active IS DISTINCT FROM true THEN','IF v_owner IS NOT NULL AND v_active IS DISTINCT FROM true THEN');
 def:=replace(def,'FROM public.academic_subjects WHERE id=NEW.subject_id;','FROM public.academic_subjects WHERE id=NEW.subject_id FOR SHARE;');
 EXECUTE replace(def,old_scope,$body$
 IF v_owner IS NULL THEN
  IF v_school IS NULL THEN RETURN NEW; END IF;
  PERFORM 1 FROM public.schoolnet_school_academic_catalog c
   WHERE c.school_id=v_school AND c.subject_id=NEW.subject_id FOR KEY SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'C3C_CATALOG_SUBJECT_NOT_SELECTED' USING ERRCODE='42501'; END IF;
  RETURN NEW;
 END IF;
 IF v_school IS DISTINCT FROM v_owner THEN
 $body$);
END $patch$;

-- Filter the existing S3-C assignment read model by the school's selected common subjects.
DO $patch$
DECLARE def text; old_fragment text:='FROM public.academic_subjects s WHERE s.is_active AND (s.school_id IS NULL OR s.school_id=p_school_id)';
BEGIN
 SELECT pg_get_functiondef('schoolnet_private.local_school_assignment_catalog(uuid)'::regprocedure) INTO def;
 IF (length(def)-length(replace(def,old_fragment,'')))<>length(old_fragment) THEN
  RAISE EXCEPTION 'C3C_CATALOG_ASSIGNMENTS_CHANGED';
 END IF;
 EXECUTE replace(def,old_fragment,$body$FROM public.academic_subjects s WHERE s.is_active AND (s.school_id=p_school_id OR (s.school_id IS NULL AND EXISTS(SELECT 1 FROM public.schoolnet_school_academic_catalog sc WHERE sc.school_id=p_school_id AND sc.subject_id=s.id)))$body$);
END $patch$;
NOTIFY pgrst, 'reload schema';
COMMIT;
