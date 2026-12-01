-- SCHOOLNET V8 / S4-C.3-C: CANDIDATE ONLY -- NEVER APPLY TO THE MAIN DATABASE WITHOUT SEPARATE GO.
-- Compatible with the 2026-11-30 production schema, subject to restore and disposable JWT/RLS QA.
-- Existing global academic subject UUIDs and all existing school/grade references are preserved.
-- SECURITY: never run this file from the browser or re-run it after an installation.
BEGIN;
SET LOCAL lock_timeout = '10s';
SET LOCAL statement_timeout = '90s';

DO $preflight$
BEGIN
  IF to_regclass('public.academic_subjects') IS NULL
    OR to_regclass('public.schoolnet_schools') IS NULL
    OR to_regclass('public.schoolnet_school_memberships') IS NULL
    OR to_regclass('schoolnet_private.school_official_curriculum_subjects') IS NULL
    OR to_regprocedure('schoolnet_private.is_school_admin_for(uuid)') IS NULL
    OR to_regprocedure('public.is_admin()') IS NULL
  THEN RAISE EXCEPTION 'C3C_LOCAL_PREFLIGHT_SCHEMA_MISSING'; END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns
    WHERE table_schema='public' AND table_name='academic_subjects'
      AND column_name='school_id')
  THEN RAISE EXCEPTION 'C3C_LOCAL_ALREADY_INSTALLED'; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
    WHERE conrelid='public.academic_subjects'::regclass
      AND conname='academic_subjects_code_key')
  THEN RAISE EXCEPTION 'C3C_LOCAL_GLOBAL_CODE_CONSTRAINT_CHANGED'; END IF;
  IF EXISTS (SELECT 1 FROM public.academic_subjects
    WHERE code IS NULL OR btrim(code)=''
      OR code !~ '^[A-Za-z0-9_-]{2,32}$')
  THEN RAISE EXCEPTION 'C3C_LOCAL_EXISTING_CODE_REVIEW_REQUIRED'; END IF;
  IF EXISTS (SELECT 1 FROM public.academic_subjects
    GROUP BY upper(btrim(code)) HAVING count(*)>1)
  THEN RAISE EXCEPTION 'C3C_LOCAL_EXISTING_CODE_COLLISION'; END IF;
  IF EXISTS (SELECT 1 FROM public.academic_subjects
    GROUP BY lower(btrim(name)) HAVING count(*)>1)
  THEN RAISE EXCEPTION 'C3C_LOCAL_EXISTING_NAME_COLLISION'; END IF;
END $preflight$;

ALTER TABLE public.academic_subjects
  ADD COLUMN school_id uuid NULL
    REFERENCES public.schoolnet_schools(id) ON DELETE RESTRICT;

CREATE INDEX academic_subjects_school_id_idx
  ON public.academic_subjects(school_id) WHERE school_id IS NOT NULL;
CREATE UNIQUE INDEX academic_subjects_global_code_ci_idx
  ON public.academic_subjects ((upper(btrim(code))))
  WHERE school_id IS NULL;
CREATE UNIQUE INDEX academic_subjects_local_code_ci_idx
  ON public.academic_subjects (school_id, (upper(btrim(code))))
  WHERE school_id IS NOT NULL;
-- Also avoid indistinguishable names within each scope.
CREATE UNIQUE INDEX academic_subjects_global_name_ci_idx
  ON public.academic_subjects ((lower(btrim(name))))
  WHERE school_id IS NULL;
CREATE UNIQUE INDEX academic_subjects_local_name_ci_idx
  ON public.academic_subjects (school_id, (lower(btrim(name))))
  WHERE school_id IS NOT NULL;

-- The original global UNIQUE(code) forbids equal LOCAL codes in different schools.
-- Replace it only after the two new indexes exist, atomically in this transaction.
ALTER TABLE public.academic_subjects
  DROP CONSTRAINT academic_subjects_code_key;

-- Reject attempts to change a subject's owner and avoid ambiguous local/global codes.
-- No local subject can be archived after being referenced (non-destructive history).
CREATE FUNCTION schoolnet_private.c3c_local_subject_write_guard()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog
AS $guard$
DECLARE v_user uuid := auth.uid();
BEGIN
  NEW.code := upper(btrim(NEW.code));
  IF NEW.code IS NULL OR NEW.code !~ '^[A-Z0-9_-]{2,32}$'
     OR NEW.name IS NULL OR length(btrim(NEW.name))<2
     OR length(btrim(NEW.name))>100 THEN
    RAISE EXCEPTION 'C3C_LOCAL_INVALID_CODE_OR_NAME' USING ERRCODE='23514';
  END IF;
  IF TG_OP='UPDATE' THEN
    IF OLD.school_id IS DISTINCT FROM NEW.school_id
       OR OLD.created_by IS DISTINCT FROM NEW.created_by THEN
      RAISE EXCEPTION 'C3C_LOCAL_OWNER_IMMUTABLE' USING ERRCODE='42501';
    END IF;
    IF OLD.is_active AND NOT NEW.is_active AND EXISTS (
       SELECT 1 FROM schoolnet_private.school_official_curriculum_subjects
         WHERE subject_id=OLD.id
       UNION ALL SELECT 1 FROM schoolnet_private.school_period_subject_coefficients
         WHERE subject_id=OLD.id
       UNION ALL SELECT 1 FROM public.schoolnet_school_teacher_subject_assignments
         WHERE subject_id=OLD.id
       UNION ALL SELECT 1 FROM schoolnet_private.school_course_links
         WHERE subject_id=OLD.id
    ) THEN
      RAISE EXCEPTION 'C3C_LOCAL_SUBJECT_REFERENCED_CANNOT_ARCHIVE'
        USING ERRCODE='23503';
    END IF;
  END IF;
  IF NEW.school_id IS NULL THEN
    IF public.is_admin() IS DISTINCT FROM true THEN
      RAISE EXCEPTION 'C3C_LOCAL_PLATFORM_ADMIN_REQUIRED' USING ERRCODE='42501';
    END IF;
  ELSE
    IF schoolnet_private.is_school_admin_for(NEW.school_id) IS DISTINCT FROM true
       OR NOT EXISTS (
         SELECT 1 FROM public.schoolnet_school_memberships owner_member
         WHERE owner_member.user_id=v_user AND owner_member.school_id=NEW.school_id
           AND owner_member.member_role='school_admin' AND owner_member.status='active'
           AND owner_member.revoked_at IS NULL
       )
       OR v_user IS NULL
       OR (TG_OP='INSERT' AND NEW.created_by IS DISTINCT FROM v_user)
       OR NEW.updated_by IS DISTINCT FROM v_user THEN
      RAISE EXCEPTION 'C3C_LOCAL_SCHOOL_ADMIN_REQUIRED' USING ERRCODE='42501';
    END IF;
  END IF;
  -- Serialize equal-code writes, including a common-vs-local race.
  -- Both global/local names and codes are locked to prevent a concurrent cross-scope race.
  PERFORM pg_advisory_xact_lock(hashtextextended(NEW.code, 830316));
  PERFORM pg_advisory_xact_lock(hashtextextended(lower(btrim(NEW.name)), 830317));
  IF EXISTS (
    SELECT 1 FROM public.academic_subjects other
    WHERE other.id IS DISTINCT FROM NEW.id
      AND (
        upper(btrim(other.code))=NEW.code
        OR lower(btrim(other.name))=lower(btrim(NEW.name))
      )
      AND (other.school_id IS NULL OR NEW.school_id IS NULL)
  ) THEN
    RAISE EXCEPTION 'C3C_LOCAL_CLASHES_WITH_COMMON'
      USING ERRCODE='23505';
  END IF;
  RETURN NEW;
END $guard$;
REVOKE ALL ON FUNCTION schoolnet_private.c3c_local_subject_write_guard()
  FROM PUBLIC, anon, authenticated;
CREATE TRIGGER c3c_local_subject_write_guard
  BEFORE INSERT OR UPDATE ON public.academic_subjects
  FOR EACH ROW EXECUTE FUNCTION schoolnet_private.c3c_local_subject_write_guard();

-- Re-scope the globally readable catalog. The current authenticated read-all
-- policy MUST NOT survive local subject creation.
DROP POLICY IF EXISTS academic_subjects_read_authenticated ON public.academic_subjects;
DROP POLICY IF EXISTS academic_subjects_admin_all ON public.academic_subjects;

CREATE POLICY academic_subjects_catalog_read ON public.academic_subjects
FOR SELECT TO authenticated
USING (
  school_id IS NULL
  OR (
    EXISTS (
      SELECT 1 FROM public.schoolnet_school_memberships member
      JOIN public.schoolnet_schools sch ON sch.id=member.school_id
      WHERE member.user_id=(SELECT auth.uid())
        AND member.school_id=academic_subjects.school_id
        AND member.status='active' AND member.revoked_at IS NULL
        AND sch.status='active'
    )
  )
);

CREATE POLICY academic_subjects_common_insert ON public.academic_subjects
FOR INSERT TO authenticated
WITH CHECK (school_id IS NULL AND public.is_admin());

CREATE POLICY academic_subjects_common_update ON public.academic_subjects
FOR UPDATE TO authenticated
USING (school_id IS NULL AND public.is_admin())
WITH CHECK (school_id IS NULL AND public.is_admin());

CREATE POLICY academic_subjects_common_delete ON public.academic_subjects
FOR DELETE TO authenticated
USING (school_id IS NULL AND public.is_admin());

CREATE POLICY academic_subjects_local_insert ON public.academic_subjects
FOR INSERT TO authenticated
WITH CHECK (
  school_id IS NOT NULL
  AND schoolnet_private.is_school_admin_for(school_id)
  AND EXISTS (SELECT 1 FROM public.schoolnet_school_memberships own
    WHERE own.school_id=academic_subjects.school_id
      AND own.user_id=(SELECT auth.uid())
      AND own.member_role='school_admin' AND own.status='active'
      AND own.revoked_at IS NULL)
  AND created_by=(SELECT auth.uid())
  AND updated_by=(SELECT auth.uid())
);

CREATE POLICY academic_subjects_local_update ON public.academic_subjects
FOR UPDATE TO authenticated
USING (
  school_id IS NOT NULL AND schoolnet_private.is_school_admin_for(school_id)
  AND EXISTS (SELECT 1 FROM public.schoolnet_school_memberships own
    WHERE own.school_id=academic_subjects.school_id
      AND own.user_id=(SELECT auth.uid())
      AND own.member_role='school_admin' AND own.status='active'
      AND own.revoked_at IS NULL)
)
WITH CHECK (
  school_id IS NOT NULL
  AND schoolnet_private.is_school_admin_for(school_id)
  AND EXISTS (SELECT 1 FROM public.schoolnet_school_memberships own
    WHERE own.school_id=academic_subjects.school_id
      AND own.user_id=(SELECT auth.uid())
      AND own.member_role='school_admin' AND own.status='active'
      AND own.revoked_at IS NULL)
  AND updated_by=(SELECT auth.uid())
);

ALTER TABLE public.academic_subjects ENABLE ROW LEVEL SECURITY;
GRANT SELECT,INSERT,UPDATE,DELETE ON public.academic_subjects TO authenticated;
REVOKE ALL ON public.academic_subjects FROM anon;

-- A privileged RPC can bypass academic_subjects RLS. Enforce ownership at
-- the actual foreign-key boundary, even when the caller knows a foreign UUID.
CREATE FUNCTION schoolnet_private.c3c_subject_fk_scope_guard()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog
AS $guard$
DECLARE v_owner uuid; v_school uuid; v_active boolean;
BEGIN
  IF NEW.subject_id IS NULL THEN RETURN NEW; END IF;
  SELECT school_id, is_active INTO v_owner,v_active
  FROM public.academic_subjects WHERE id=NEW.subject_id;
  IF NOT FOUND OR v_owner IS NULL THEN RETURN NEW; END IF;
  IF v_active IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'C3C_LOCAL_SUBJECT_INACTIVE' USING ERRCODE='42501';
  END IF;

  CASE TG_TABLE_SCHEMA||'.'||TG_TABLE_NAME
    WHEN 'public.schoolnet_school_teacher_subject_assignments'
      THEN v_school:=NEW.school_id;
    WHEN 'schoolnet_private.school_course_links'
      THEN v_school:=NEW.school_id;
    WHEN 'public.schoolnet_school_assignment_events'
      THEN v_school:=NEW.school_id;
    WHEN 'schoolnet_private.school_teacher_coefficient_events'
      THEN v_school:=NEW.school_id;
    WHEN 'schoolnet_private.school_official_curriculum_subjects' THEN
      SELECT school_id INTO v_school
      FROM schoolnet_private.school_official_curricula WHERE id=NEW.curriculum_id;
    WHEN 'schoolnet_private.school_period_subject_coefficients' THEN
      SELECT school_id INTO v_school
      FROM schoolnet_private.school_grading_periods WHERE id=NEW.period_id;
      IF NOT EXISTS (
        SELECT 1 FROM public.classes cl
        WHERE cl.id=NEW.class_id AND cl.school_id=v_school
      ) THEN
        RAISE EXCEPTION 'C3C_LOCAL_PERIOD_CLASS_MISMATCH' USING ERRCODE='42501';
      END IF;
    WHEN 'public.class_subject_settings' THEN
      SELECT school_id INTO v_school FROM public.classes WHERE id=NEW.class_id;
    WHEN 'public.course_subjects' THEN
      SELECT cl.school_id INTO v_school
      FROM public.courses c LEFT JOIN public.classes cl ON cl.id=c.class_id
      WHERE c.id=NEW.course_id;
    ELSE
      RAISE EXCEPTION 'C3C_LOCAL_UNKNOWN_SUBJECT_RELATION' USING ERRCODE='42501';
  END CASE;

  IF v_school IS DISTINCT FROM v_owner THEN
    RAISE EXCEPTION 'C3C_LOCAL_SUBJECT_OUTSIDE_SCHOOL' USING ERRCODE='42501';
  END IF;
  RETURN NEW;
END $guard$;
REVOKE ALL ON FUNCTION schoolnet_private.c3c_subject_fk_scope_guard()
  FROM PUBLIC, anon, authenticated;

DO $triggers$
DECLARE t text; parts text[];
BEGIN
 FOREACH t IN ARRAY ARRAY[
    'public.schoolnet_school_teacher_subject_assignments',
    'schoolnet_private.school_course_links',
    'public.schoolnet_school_assignment_events',
    'schoolnet_private.school_teacher_coefficient_events',
    'schoolnet_private.school_official_curriculum_subjects',
    'schoolnet_private.school_period_subject_coefficients',
    'public.class_subject_settings',
    'public.course_subjects'
 ] LOOP
   IF to_regclass(t) IS NULL THEN
     RAISE EXCEPTION 'C3C_LOCAL_MISSING_REFERENCE_TABLE: %', t;
   END IF;
   parts:=string_to_array(t,'.');
   EXECUTE format('CREATE TRIGGER c3c_local_fk_scope_guard
     BEFORE INSERT OR UPDATE ON %I.%I
     FOR EACH ROW EXECUTE FUNCTION schoolnet_private.c3c_subject_fk_scope_guard()',
     parts[1],parts[2]);
 END LOOP;
END $triggers$;

-- Close legacy SECURITY DEFINER catalogue enumeration before local subjects exist.
DO $catalog$
DECLARE def text; old_fragment text := 'FROM public.academic_subjects s WHERE s.is_active';
BEGIN
 SELECT pg_get_functiondef('schoolnet_private.local_school_assignment_catalog(uuid)'::regprocedure) INTO def;
 IF (length(def)-length(replace(def,old_fragment,'')))<>length(old_fragment)
 THEN RAISE EXCEPTION 'C3C_LOCAL_LEGACY_CATALOG_CHANGED'; END IF;
 EXECUTE replace(def,old_fragment,old_fragment||' AND (s.school_id IS NULL OR s.school_id=p_school_id)');
END $catalog$;
REVOKE TRUNCATE, REFERENCES, TRIGGER ON public.academic_subjects FROM authenticated, PUBLIC;

COMMIT;
