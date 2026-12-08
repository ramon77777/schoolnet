-- S4-G.2-B1: versioned reference, comparison only. No official weights seeded or applied.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='45s';
CREATE TABLE schoolnet_private.regulatory_coefficient_versions (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 school_year_id uuid NOT NULL REFERENCES public.school_years(id) ON DELETE RESTRICT,
 programme_code text NOT NULL CHECK (programme_code ~ '^[A-Z0-9_-]{2,60}$'),
 version integer NOT NULL CHECK (version>0),
 source_reference text NOT NULL CHECK (char_length(btrim(source_reference)) BETWEEN 3 AND 300),
 source_url text NOT NULL CHECK (source_url ~ '^https://[^[:space:]]+$' AND char_length(source_url)<=1500),
 source_sha256 text CHECK (source_sha256 ~ '^[0-9a-f]{64}$'),
 source_date date,
 state text NOT NULL DEFAULT 'draft' CHECK (state IN ('draft','validated')),
 validated_at timestamptz,
 validated_by uuid REFERENCES public.profiles(id) ON DELETE RESTRICT,
 validation_note text,
 UNIQUE(school_year_id,programme_code,version),
 CHECK ((state='draft' AND validated_at IS NULL AND validated_by IS NULL)
 OR (state='validated' AND validated_at IS NOT NULL AND validated_by IS NOT NULL
  AND source_sha256 IS NOT NULL AND source_date IS NOT NULL AND validation_note IS NOT NULL
  AND char_length(btrim(validation_note)) BETWEEN 3 AND 1000))
);
CREATE TABLE schoolnet_private.regulatory_coefficient_profiles (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 version_id uuid NOT NULL REFERENCES schoolnet_private.regulatory_coefficient_versions(id) ON DELETE RESTRICT,
 cycle_code text NOT NULL CHECK (cycle_code ~ '^[A-Z0-9_-]{2,60}$'),
 level_id bigint NOT NULL REFERENCES public.levels(id) ON DELETE RESTRICT,
 series_code text NOT NULL CHECK (series_code ~ '^[A-Z0-9_-]{1,30}$'),
 variant_code text NOT NULL DEFAULT 'STANDARD' CHECK (variant_code ~ '^[A-Z0-9_-]{1,60}$'),
 UNIQUE(version_id,cycle_code,level_id,series_code,variant_code)
);
CREATE TABLE schoolnet_private.regulatory_coefficient_rules (
 profile_id uuid NOT NULL REFERENCES schoolnet_private.regulatory_coefficient_profiles(id) ON DELETE RESTRICT,
 subject_id uuid NOT NULL REFERENCES public.academic_subjects(id) ON DELETE RESTRICT,
 coefficient numeric NOT NULL CHECK (coefficient BETWEEN 0.25 AND 20 AND coefficient=round(coefficient,2)),
 source_locator text NOT NULL CHECK (char_length(btrim(source_locator)) BETWEEN 3 AND 300),
 PRIMARY KEY(profile_id,subject_id)
);
CREATE TABLE schoolnet_private.regulatory_coefficient_bindings (
 class_id uuid NOT NULL REFERENCES public.classes(id) ON DELETE RESTRICT,
 period_id uuid NOT NULL REFERENCES schoolnet_private.school_grading_periods(id) ON DELETE RESTRICT,
 profile_id uuid NOT NULL REFERENCES schoolnet_private.regulatory_coefficient_profiles(id) ON DELETE RESTRICT,
 bound_by uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 bound_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 reason text NOT NULL CHECK (char_length(btrim(reason)) BETWEEN 3 AND 500),
 PRIMARY KEY(class_id,period_id)
);
ALTER TABLE schoolnet_private.regulatory_coefficient_versions ENABLE ROW LEVEL SECURITY;
ALTER TABLE schoolnet_private.regulatory_coefficient_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE schoolnet_private.regulatory_coefficient_rules ENABLE ROW LEVEL SECURITY;
ALTER TABLE schoolnet_private.regulatory_coefficient_bindings ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON schoolnet_private.regulatory_coefficient_versions,schoolnet_private.regulatory_coefficient_profiles,
 schoolnet_private.regulatory_coefficient_rules,schoolnet_private.regulatory_coefficient_bindings FROM PUBLIC,anon,authenticated;
-- Validated snapshots are immutable. No client-side authoring or approval in this stage.
CREATE FUNCTION schoolnet_private.s4g2b_version_guard() RETURNS trigger LANGUAGE plpgsql
SET search_path=pg_catalog AS $f$
BEGIN
 IF TG_OP<>'INSERT' THEN
  IF OLD.state='validated' THEN RAISE EXCEPTION 'S4G2B_VALIDATED_IMMUTABLE' USING ERRCODE='42501'; END IF;
 END IF;
 IF TG_OP='DELETE' THEN RETURN OLD; END IF;
 IF NEW.state='validated' THEN
  IF TG_OP='INSERT' THEN RAISE EXCEPTION 'S4G2B_DRAFT_REQUIRED' USING ERRCODE='23514'; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.profiles WHERE id=NEW.validated_by AND role::text='admin')
  OR NOT EXISTS(SELECT 1 FROM schoolnet_private.regulatory_coefficient_profiles WHERE version_id=OLD.id)
  OR EXISTS(SELECT 1 FROM schoolnet_private.regulatory_coefficient_profiles pr WHERE pr.version_id=OLD.id
    AND NOT EXISTS(SELECT 1 FROM schoolnet_private.regulatory_coefficient_rules r WHERE r.profile_id=pr.id))
  THEN RAISE EXCEPTION 'S4G2B_REVIEW_OR_RULES_REQUIRED' USING ERRCODE='23514'; END IF;
 END IF;
 IF TG_OP='UPDATE' AND (NEW.id IS DISTINCT FROM OLD.id OR NEW.school_year_id IS DISTINCT FROM OLD.school_year_id
 OR NEW.programme_code IS DISTINCT FROM OLD.programme_code OR NEW.version IS DISTINCT FROM OLD.version)
 THEN RAISE EXCEPTION 'S4G2B_VERSION_IDENTITY_IMMUTABLE' USING ERRCODE='42501'; END IF;
 RETURN NEW;
END $f$;
CREATE TRIGGER s4g2b_version_guard BEFORE INSERT OR UPDATE OR DELETE ON schoolnet_private.regulatory_coefficient_versions
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4g2b_version_guard();
CREATE FUNCTION schoolnet_private.s4g2b_detail_guard() RETURNS trigger LANGUAGE plpgsql
SET search_path=pg_catalog AS $f$
DECLARE version_key uuid; profile_key uuid; version_state text;
BEGIN
 IF TG_TABLE_NAME='regulatory_coefficient_profiles' THEN
  IF TG_OP='UPDATE' AND (NEW.id IS DISTINCT FROM OLD.id OR NEW.version_id IS DISTINCT FROM OLD.version_id)
  THEN RAISE EXCEPTION 'S4G2B_PROFILE_IDENTITY_IMMUTABLE' USING ERRCODE='42501'; END IF;
  version_key:=CASE WHEN TG_OP='DELETE' THEN OLD.version_id ELSE NEW.version_id END;
 ELSE
  IF TG_OP='UPDATE' AND (NEW.profile_id IS DISTINCT FROM OLD.profile_id OR NEW.subject_id IS DISTINCT FROM OLD.subject_id)
  THEN RAISE EXCEPTION 'S4G2B_RULE_IDENTITY_IMMUTABLE' USING ERRCODE='42501'; END IF;
  profile_key:=CASE WHEN TG_OP='DELETE' THEN OLD.profile_id ELSE NEW.profile_id END;
  SELECT version_id INTO STRICT version_key FROM schoolnet_private.regulatory_coefficient_profiles WHERE id=profile_key;
  IF TG_OP<>'DELETE' THEN
   IF NOT EXISTS(SELECT 1 FROM public.academic_subjects s WHERE s.id=NEW.subject_id AND s.school_id IS NULL AND s.is_active)
   THEN RAISE EXCEPTION 'S4G2B_COMMON_SUBJECT_REQUIRED' USING ERRCODE='23514'; END IF;
  END IF;
 END IF;
 SELECT state INTO STRICT version_state FROM schoolnet_private.regulatory_coefficient_versions WHERE id=version_key FOR UPDATE;
 IF version_state<>'draft' THEN RAISE EXCEPTION 'S4G2B_VALIDATED_IMMUTABLE' USING ERRCODE='42501'; END IF;
 IF TG_OP='DELETE' THEN RETURN OLD; END IF;
 RETURN NEW;
END $f$;
CREATE TRIGGER s4g2b_profile_guard BEFORE INSERT OR UPDATE OR DELETE ON schoolnet_private.regulatory_coefficient_profiles
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4g2b_detail_guard();
CREATE TRIGGER s4g2b_rule_guard BEFORE INSERT OR UPDATE OR DELETE ON schoolnet_private.regulatory_coefficient_rules
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4g2b_detail_guard();
CREATE FUNCTION schoolnet_private.s4g2b_binding_guard() RETURNS trigger LANGUAGE plpgsql
SET search_path=pg_catalog AS $f$
BEGIN
 IF TG_OP<>'INSERT' THEN RAISE EXCEPTION 'S4G2B_BINDING_IMMUTABLE' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(
 SELECT 1 FROM public.classes c JOIN public.schoolnet_schools s ON s.id=c.school_id AND s.status='active'
 JOIN schoolnet_private.school_grading_periods p ON p.id=NEW.period_id AND p.school_id=c.school_id AND p.school_year_id=c.school_year_id
 JOIN schoolnet_private.regulatory_coefficient_profiles pr ON pr.id=NEW.profile_id AND pr.level_id=c.level_id
 JOIN schoolnet_private.regulatory_coefficient_versions v ON v.id=pr.version_id AND v.school_year_id=c.school_year_id AND v.state='validated'
 JOIN public.profiles a ON a.id=NEW.bound_by AND a.role::text='admin'
 WHERE c.id=NEW.class_id AND c.learning_context='school' AND NOT p.is_locked)
 THEN RAISE EXCEPTION 'S4G2B_BINDING_SCOPE_OR_REVIEW_REQUIRED' USING ERRCODE='23514'; END IF;
 RETURN NEW;
END $f$;
CREATE TRIGGER s4g2b_binding_guard BEFORE INSERT OR UPDATE OR DELETE ON schoolnet_private.regulatory_coefficient_bindings
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4g2b_binding_guard();
REVOKE ALL ON FUNCTION schoolnet_private.s4g2b_version_guard(),schoolnet_private.s4g2b_detail_guard(),
 schoolnet_private.s4g2b_binding_guard() FROM PUBLIC,anon,authenticated;

-- Compare existing weights with an exact, explicitly bound version. No fallback to another year,
-- no inference from class name, no application to the calculation engine.
CREATE FUNCTION schoolnet_private.s4g2b_regulatory_comparison(p_school uuid,p_period uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE yr uuid; is_admin boolean; caller uuid:=auth.uid();
BEGIN
 IF caller IS NULL THEN RAISE EXCEPTION 'S4G2B_ACCESS_DENIED' USING ERRCODE='42501'; END IF;
 SELECT p.school_year_id INTO yr FROM schoolnet_private.school_grading_periods p
 JOIN public.schoolnet_schools s ON s.id=p.school_id AND s.status='active'
 WHERE p.id=p_period AND p.school_id=p_school;
 IF NOT FOUND THEN RAISE EXCEPTION 'S4G2B_ACCESS_DENIED' USING ERRCODE='42501'; END IF;
 is_admin:=COALESCE(schoolnet_private.c3c_catalog_admin(p_school),false);
 IF NOT is_admin AND NOT EXISTS(
  SELECT 1 FROM public.schoolnet_school_teacher_subject_assignments a
  JOIN public.classes c ON c.id=a.class_id AND c.school_id=a.school_id AND c.school_year_id=a.school_year_id
  WHERE a.school_id=p_school AND a.school_year_id=yr AND a.teacher_id=caller
  AND a.status='active' AND a.revoked_at IS NULL AND schoolnet_private.s4d1_teacher_class(c.id))
 THEN RAISE EXCEPTION 'S4G2B_ACCESS_DENIED' USING ERRCODE='42501'; END IF;
 RETURN jsonb_build_object('schoolId',p_school,'periodId',p_period,'schoolYearId',yr,'previewOnly',true,
  'rows',COALESCE((
  WITH eligible AS (
   SELECT DISTINCT c.id AS class_id,a.subject_id
   FROM public.schoolnet_school_teacher_subject_assignments a
   JOIN public.classes c ON c.id=a.class_id AND c.school_id=a.school_id AND c.school_year_id=a.school_year_id AND c.learning_context='school'
   JOIN public.schoolnet_school_memberships m ON m.school_id=a.school_id AND m.user_id=a.teacher_id AND m.member_role='teacher'
    AND m.status='active' AND m.revoked_at IS NULL
   JOIN public.profiles t ON t.id=a.teacher_id AND t.role::text='teacher'
   WHERE a.school_id=p_school AND a.school_year_id=yr AND a.status='active' AND a.revoked_at IS NULL
    AND (is_admin OR a.teacher_id=caller)
   UNION
   SELECT c.id,cs.subject_id FROM schoolnet_private.school_official_curricula cu
   JOIN public.classes c ON c.id=cu.class_id AND c.school_id=cu.school_id AND c.school_year_id=cu.school_year_id AND c.learning_context='school'
   JOIN schoolnet_private.school_official_curriculum_subjects cs ON cs.curriculum_id=cu.id
   WHERE is_admin AND cu.school_id=p_school AND cu.school_year_id=yr AND cu.period_id=p_period
  )
  SELECT jsonb_agg(jsonb_build_object(
   'classId',c.id,'className',c.name,'subjectId',sub.id,'subjectName',sub.name,
   'savedCoefficient',saved.coefficient,'referenceCoefficient',rule.coefficient,
   'status',CASE
     WHEN sub.school_id IS NOT NULL THEN 'local_subject'
     WHEN pr.id IS NULL THEN 'unbound'
     WHEN rule.subject_id IS NULL THEN 'missing_rule'
     WHEN saved.coefficient IS NULL THEN 'not_configured'
     WHEN saved.coefficient=rule.coefficient THEN 'match' ELSE 'different' END,
   'reference',CASE WHEN pr.id IS NULL THEN NULL ELSE jsonb_build_object(
     'programme',v.programme_code,'version',v.version,'cycle',pr.cycle_code,'series',pr.series_code,
     'variant',pr.variant_code,'source',v.source_reference,'locator',rule.source_locator) END)
   ORDER BY c.name,c.id,sub.name,sub.id)
  FROM eligible e JOIN public.classes c ON c.id=e.class_id AND c.school_id=p_school AND c.school_year_id=yr AND c.learning_context='school'
  JOIN public.academic_subjects sub ON sub.id=e.subject_id AND sub.is_active AND (sub.school_id IS NULL OR sub.school_id=p_school)
  LEFT JOIN schoolnet_private.school_period_subject_coefficients saved ON saved.period_id=p_period AND saved.class_id=c.id AND saved.subject_id=sub.id
  LEFT JOIN schoolnet_private.regulatory_coefficient_bindings b ON b.class_id=c.id AND b.period_id=p_period
  LEFT JOIN schoolnet_private.regulatory_coefficient_profiles pr ON pr.id=b.profile_id AND pr.level_id=c.level_id
    AND EXISTS(SELECT 1 FROM schoolnet_private.regulatory_coefficient_versions v0 WHERE v0.id=pr.version_id AND v0.state='validated' AND v0.school_year_id=yr)
  LEFT JOIN schoolnet_private.regulatory_coefficient_versions v ON v.id=pr.version_id
  LEFT JOIN schoolnet_private.regulatory_coefficient_rules rule ON rule.profile_id=pr.id AND rule.subject_id=sub.id AND sub.school_id IS NULL
  ),'[]'::jsonb));
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g2b_regulatory_comparison(uuid,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4g2b_regulatory_comparison(uuid,uuid) TO authenticated;
CREATE FUNCTION public.schoolnet_regulatory_coefficient_comparison(p_school_id uuid,p_period_id uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g2b_regulatory_comparison(p_school_id,p_period_id);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_regulatory_coefficient_comparison(uuid,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.schoolnet_regulatory_coefficient_comparison(uuid,uuid) TO authenticated;
NOTIFY pgrst,'reload schema';
COMMIT;
