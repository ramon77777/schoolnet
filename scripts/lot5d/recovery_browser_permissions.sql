-- Private test role, never a production credential or public RPC.
BEGIN;
DO $$ BEGIN IF current_database()<>'schoolnet_lot5d_recovery_ci' THEN RAISE EXCEPTION 'Base jetable uniquement'; END IF; END $$;
CREATE ROLE lot5d_browser_owner NOLOGIN NOINHERIT NOSUPERUSER NOBYPASSRLS;
CREATE ROLE lot5d_browser_gateway LOGIN NOINHERIT NOSUPERUSER NOBYPASSRLS PASSWORD 'browser_fixture_only';
GRANT USAGE ON SCHEMA public,auth,schoolnet_private TO lot5d_browser_owner;
GRANT USAGE ON SCHEMA schoolnet_private TO lot5d_browser_gateway;
GRANT CREATE ON SCHEMA schoolnet_private TO lot5d_browser_owner;
-- UPDATE table permission is necessary for SHARE ROW EXCLUSIVE locks;
-- restrictive row policies permit actual updates only on profiles and enrollments.
GRANT SELECT,UPDATE ON public.school_years,public.classes,public.levels,public.student_enrollments,public.class_students,public.profiles,public.schoolnet_school_student_class_assignments,schoolnet_private.lot5d_recovery_receipts TO lot5d_browser_owner;
GRANT INSERT ON public.student_enrollments,public.class_students,schoolnet_private.lot5d_recovery_receipts TO lot5d_browser_owner;
DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['school_years','classes','levels','student_enrollments','class_students','profiles','schoolnet_school_student_class_assignments'] LOOP
 EXECUTE format('CREATE POLICY browser_worker_read ON public.%I FOR SELECT TO lot5d_browser_owner USING (true)',t);
 END LOOP;
END $$;
CREATE POLICY browser_worker_profile ON public.profiles FOR UPDATE TO lot5d_browser_owner USING (true) WITH CHECK (true);
CREATE POLICY browser_worker_enrollment ON public.student_enrollments FOR UPDATE TO lot5d_browser_owner USING (true) WITH CHECK (true);
CREATE POLICY browser_worker_new_enrollment ON public.student_enrollments FOR INSERT TO lot5d_browser_owner WITH CHECK (true);
CREATE POLICY browser_worker_new_membership ON public.class_students FOR INSERT TO lot5d_browser_owner WITH CHECK (true);
CREATE POLICY browser_worker_receipt_read ON schoolnet_private.lot5d_recovery_receipts FOR SELECT TO lot5d_browser_owner USING (true);
CREATE POLICY browser_worker_receipt_insert ON schoolnet_private.lot5d_recovery_receipts FOR INSERT TO lot5d_browser_owner WITH CHECK (true);
GRANT SELECT,UPDATE ON auth.sessions TO lot5d_browser_owner;
CREATE POLICY browser_worker_session_read ON auth.sessions FOR SELECT TO lot5d_browser_owner USING (true);
CREATE POLICY browser_worker_session_lock ON auth.sessions FOR UPDATE TO lot5d_browser_owner USING (true) WITH CHECK (false);
GRANT EXECUTE ON FUNCTION schoolnet_private.recover_lot5d_enrollment(uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,uuid,date) TO lot5d_browser_owner;
ALTER FUNCTION schoolnet_private.recover_lot5d_from_session(uuid,uuid,bigint,uuid,uuid,uuid,uuid,uuid,uuid,text,uuid,date) SECURITY DEFINER;
ALTER FUNCTION schoolnet_private.recover_lot5d_from_session(uuid,uuid,bigint,uuid,uuid,uuid,uuid,uuid,uuid,text,uuid,date) OWNER TO lot5d_browser_owner;
REVOKE CREATE ON SCHEMA schoolnet_private FROM lot5d_browser_owner;
GRANT EXECUTE ON FUNCTION schoolnet_private.recover_lot5d_from_session(uuid,uuid,bigint,uuid,uuid,uuid,uuid,uuid,uuid,text,uuid,date) TO lot5d_browser_gateway;
COMMIT;
