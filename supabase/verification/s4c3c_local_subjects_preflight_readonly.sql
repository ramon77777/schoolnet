-- SCHOOLNET V8 S4-C.3-C / PREFLIGHT PRINCIPAL LECTURE SEULE
-- No INSERT/UPDATE/DELETE/DDL. This file does NOT authorize installation.
WITH subject_stats AS (
 SELECT count(*)::integer total,
   count(*) FILTER (WHERE code IS NULL OR code !~ '^[A-Za-z0-9_-]{2,32}$'
     OR name IS NULL OR length(btrim(name))<2 OR length(btrim(name))>100)::integer invalid
 FROM public.academic_subjects
), code_dups AS (
 SELECT count(*)::integer n FROM (
   SELECT upper(btrim(code)) FROM public.academic_subjects GROUP BY 1 HAVING count(*)>1
 ) d
), name_dups AS (
 SELECT count(*)::integer n FROM (
   SELECT lower(btrim(name)) FROM public.academic_subjects GROUP BY 1 HAVING count(*)>1
 ) d
)
SELECT jsonb_build_object(
 'pg_version', current_setting('server_version_num'),
 'academic_subjects_count', (SELECT total FROM subject_stats),
 'invalid_subjects', (SELECT invalid FROM subject_stats),
 'duplicate_code_groups', (SELECT n FROM code_dups),
 'duplicate_name_groups', (SELECT n FROM name_dups),
 'school_id_present', EXISTS (
   SELECT 1 FROM information_schema.columns WHERE table_schema='public'
     AND table_name='academic_subjects' AND column_name='school_id'),
 'academic_subjects_rls_enabled', (
   SELECT relrowsecurity FROM pg_class WHERE oid='public.academic_subjects'::regclass),
 'original_unique_constraint_present', EXISTS (
   SELECT 1 FROM pg_constraint WHERE conrelid='public.academic_subjects'::regclass
     AND conname='academic_subjects_code_key'),
 'original_read_policy_present', EXISTS (
   SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='academic_subjects'
     AND policyname='academic_subjects_read_authenticated'),
 'admin_function_present', to_regprocedure('public.is_admin()') IS NOT NULL,
 'tenant_admin_function_present', to_regprocedure('schoolnet_private.is_school_admin_for(uuid)') IS NOT NULL,
 'foreign_keys_to_subjects', (
   SELECT count(*) FROM pg_constraint WHERE confrelid='public.academic_subjects'::regclass AND contype='f'),
 'pg_cron_installed', EXISTS(SELECT 1 FROM pg_extension WHERE extname='pg_cron'),
 'approved_programme_count', (
   SELECT count(*) FROM schoolnet_private.school_official_curricula WHERE status='approved'),
 'production_sql_authorized', false,
 'real_private_restore_proven', false
) AS result;
