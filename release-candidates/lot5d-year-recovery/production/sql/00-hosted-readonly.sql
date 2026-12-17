-- Read only. Run against actual production before reviewing any DDL.
SELECT current_user, current_database(), current_setting('server_version_num') AS pg_version,
 (SELECT rolbypassrls AND rolcreaterole AND NOT rolsuper FROM pg_roles WHERE rolname=current_user) AS operator_shape,
 pg_has_role(current_user,'supabase_storage_admin','SET') AS managed_storage_switch,
 pg_has_role(current_user,'supabase_auth_admin','SET') AS managed_auth_switch,
 has_table_privilege(current_user,'auth.sessions','SELECT') AS session_select,
 has_table_privilege(current_user,'auth.sessions','UPDATE') AS session_row_lock,
 (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
  WHERE n.nspname='public' AND p.prosecdef AND EXISTS(SELECT 1 FROM aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a WHERE a.grantee=0 AND a.privilege_type='EXECUTE')) AS public_definers,
 (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
  WHERE n.nspname='schoolnet_private' AND EXISTS(SELECT 1 FROM aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a WHERE a.grantee=0 AND a.privilege_type='EXECUTE')) AS private_public_execute,
 (SELECT count(*) FROM public.student_enrollments WHERE status='active') AS active_enrollments,
 (SELECT name FROM public.school_years WHERE is_current) AS active_year,
 (SELECT count(*) FROM public.student_enrollment_documents) AS metadata_count,
 (SELECT count(*) FROM storage.objects WHERE bucket_id='student-enrollment-documents') AS objects_count,
 (SELECT public FROM storage.buckets WHERE id='student-enrollment-documents') AS public_bucket,
 (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
  WHERE n.nspname IN ('public','schoolnet_private','schoolnet_student_private') AND p.proname ILIKE '%r25%') AS r25_count,
 (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
  WHERE n.nspname IN ('public','schoolnet_private','schoolnet_student_private') AND p.proname ILIKE '%r25%'
  AND (has_function_privilege('anon',p.oid,'EXECUTE') OR has_function_privilege('authenticated',p.oid,'EXECUTE') OR has_function_privilege('service_role',p.oid,'EXECUTE'))) AS r25_accessible;
