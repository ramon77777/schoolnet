-- Candidate Storage policy DDL: run only via authorized platform owner route.
-- Do not change managed ownership, grant managed roles, or call it from the gateway.
BEGIN;
SET LOCAL lock_timeout='3s';
SET LOCAL statement_timeout='30s';
DO $guard$
BEGIN
 IF current_setting('schoolnet.lot5d_storage_authorization',true) IS DISTINCT FROM 'reviewed-storage-v1'
 OR current_user<>'supabase_storage_admin'
 OR current_database() NOT IN ('postgres','schoolnet_lot5d_recovery_ci')
 OR to_regprocedure('schoolnet_private.lot5d_storage_access(text,boolean)') IS NULL
 THEN RAISE EXCEPTION 'Storage: propriétaire et autorisation nécessaires' USING ERRCODE='42501'; END IF;
END $guard$;

DROP POLICY IF EXISTS schoolnet_enrollment_docs_storage_admin_delete ON storage.objects;
DROP POLICY IF EXISTS schoolnet_enrollment_docs_storage_admin_insert ON storage.objects;
DROP POLICY IF EXISTS schoolnet_enrollment_docs_storage_admin_select ON storage.objects;
CREATE POLICY schoolnet_enrollment_docs_storage_admin_select ON storage.objects FOR SELECT TO authenticated
 USING(bucket_id='student-enrollment-documents' AND schoolnet_private.lot5d_storage_access(name,false));
CREATE POLICY schoolnet_enrollment_docs_storage_admin_insert ON storage.objects FOR INSERT TO authenticated
 WITH CHECK(bucket_id='student-enrollment-documents' AND schoolnet_private.lot5d_storage_access(name,true));
CREATE POLICY lot5d_storage_read_restrict ON storage.objects AS RESTRICTIVE FOR SELECT TO authenticated
 USING(bucket_id IS DISTINCT FROM 'student-enrollment-documents' OR schoolnet_private.lot5d_storage_access(name,false));
CREATE POLICY lot5d_storage_insert_restrict ON storage.objects AS RESTRICTIVE FOR INSERT TO authenticated
 WITH CHECK(bucket_id IS DISTINCT FROM 'student-enrollment-documents' OR schoolnet_private.lot5d_storage_access(name,true));
-- No ordinary user may delete or overwrite a justificatif anywhere in this bucket.
-- Restrictive guards survive other permissive policies.
CREATE POLICY lot5d_storage_no_delete ON storage.objects AS RESTRICTIVE FOR DELETE TO PUBLIC
 USING(bucket_id IS DISTINCT FROM 'student-enrollment-documents');
CREATE POLICY lot5d_storage_no_update ON storage.objects AS RESTRICTIVE FOR UPDATE TO PUBLIC
 USING(bucket_id IS DISTINCT FROM 'student-enrollment-documents') WITH CHECK(bucket_id IS DISTINCT FROM 'student-enrollment-documents');
COMMIT;
