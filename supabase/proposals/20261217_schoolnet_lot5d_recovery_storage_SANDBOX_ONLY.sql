-- Supabase Storage API, real file backend, isolated CI only.
BEGIN;
DO $$ BEGIN IF current_database()<>'schoolnet_lot5d_recovery_ci' OR to_regclass('storage.objects') IS NULL THEN RAISE EXCEPTION 'Stockage jetable uniquement'; END IF; END $$;
-- This helper exposes no list of enrollments. Only central admin with a valid
-- JWT can check a path; taking a source lock serializes uploads and recovery.
-- Creating a mandate, even disabled, stops new uploads and signed URL issuance.
-- An operator must verify expiry and drain of previously signed uploads before activation.
CREATE FUNCTION schoolnet_private.lot5d_storage_access(p_name text,p_write boolean)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER VOLATILE SET search_path=pg_catalog AS $$
DECLARE v_source uuid;
BEGIN
 IF NOT public.is_admin() OR auth.uid() IS NULL OR p_name IS NULL OR p_name !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[^/]+$' THEN RETURN false; END IF;
 v_source:=split_part(p_name,'/',1)::uuid;
 IF p_write THEN
  PERFORM 1 FROM public.student_enrollments WHERE id=v_source FOR SHARE;
  IF NOT FOUND THEN RETURN false; END IF;
  RETURN NOT EXISTS(SELECT 1 FROM schoolnet_private.lot5d_recovery_receipts WHERE source_enrollment_id=v_source)
    AND NOT EXISTS(SELECT 1 FROM schoolnet_private.lot5d_release_mandate WHERE source=v_source);
 END IF;
 RETURN EXISTS(SELECT 1 FROM public.student_enrollments WHERE id=v_source);
END $$;
REVOKE ALL ON FUNCTION schoolnet_private.lot5d_storage_access(text,boolean) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION schoolnet_private.lot5d_storage_access(text,boolean) TO authenticated;
-- The policy references the private function by OID. No grant on tables.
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
