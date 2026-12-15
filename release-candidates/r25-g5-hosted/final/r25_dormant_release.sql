-- SCHOOLNET R25 G5 DORMANT HOSTED CANDIDATE
-- One atomic statement; exact reviewed catalog; no grants or activation.
DO $r25_g5_atomic$
BEGIN
 IF clock_timestamp() < TIMESTAMPTZ '2026-12-15 15:15:00+00' THEN RAISE EXCEPTION 'R25_G5_MAINTENANCE_WINDOW'; END IF;
 EXECUTE $r25_g5_sql$
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='60s';
DO $g51_catalog$
DECLARE actual jsonb; old_path text:=current_setting('search_path'); old_tz text:=current_setting('TimeZone'); BEGIN
 PERFORM set_config('search_path','pg_catalog',true); PERFORM set_config('TimeZone','UTC',true);
 SELECT q.snapshot INTO actual FROM (
WITH rels AS MATERIALIZED (
 SELECT c.oid,n.nspname||'.'||c.relname AS name,c.relkind,c.relowner,c.relacl,c.relrowsecurity,c.relforcerowsecurity,c.relpersistence
 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
 WHERE c.relkind IN ('r','p','v','m','f','S') AND
 (n.nspname IN ('public','schoolnet_private','schoolnet_pdf_worker_private') OR
  (n.nspname||'.'||c.relname) IN ('auth.users','auth.sessions','storage.buckets','storage.objects'))
), routines AS MATERIALIZED (
 SELECT p.*,n.nspname||'.'||p.proname AS name
 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
 WHERE n.nspname IN ('public','schoolnet_private','schoolnet_pdf_worker_private') AND p.prokind IN ('f','p')
), metadata(kind,k,v) AS (
 SELECT 'schema',nspname::text,jsonb_build_array(pg_get_userbyid(nspowner),nspacl::text) FROM pg_namespace WHERE nspname IN ('public','schoolnet_private','schoolnet_pdf_worker_private','auth','storage')
 UNION ALL SELECT 'relation',name,jsonb_build_array(relkind,pg_get_userbyid(relowner),relacl::text,relrowsecurity,relforcerowsecurity,relpersistence,CASE WHEN relkind IN ('v','m') THEN pg_get_viewdef(oid) END) FROM rels
 UNION ALL SELECT 'column',r.name||'.'||a.attname,jsonb_build_array(a.attnum,format_type(a.atttypid,a.atttypmod),a.attnotnull,a.attidentity,a.attgenerated,a.attacl::text,pg_get_expr(d.adbin,d.adrelid)) FROM rels r JOIN pg_attribute a ON a.attrelid=r.oid AND a.attnum>0 AND NOT a.attisdropped LEFT JOIN pg_attrdef d ON d.adrelid=a.attrelid AND d.adnum=a.attnum
 UNION ALL SELECT 'constraint',r.name||'.'||c.conname,jsonb_build_array(pg_get_constraintdef(c.oid),c.convalidated,c.condeferrable,c.condeferred) FROM rels r JOIN pg_constraint c ON c.conrelid=r.oid
 UNION ALL SELECT 'index',r.name||'.'||i.relname,jsonb_build_array(pg_get_indexdef(i.oid),x.indisvalid,x.indisready) FROM rels r JOIN pg_index x ON x.indrelid=r.oid JOIN pg_class i ON i.oid=x.indexrelid
 UNION ALL SELECT 'trigger',r.name||'.'||t.tgname,jsonb_build_array(pg_get_triggerdef(t.oid),t.tgenabled) FROM rels r JOIN pg_trigger t ON t.tgrelid=r.oid AND NOT t.tgisinternal
 UNION ALL SELECT 'policy',r.name||'.'||p.polname,jsonb_build_array(p.polcmd,p.polpermissive,p.polroles::text,pg_get_expr(p.polqual,p.polrelid),pg_get_expr(p.polwithcheck,p.polrelid)) FROM rels r JOIN pg_policy p ON p.polrelid=r.oid
 UNION ALL SELECT 'routine',name||'('||pg_get_function_identity_arguments(oid)||')',jsonb_build_array(pg_get_userbyid(proowner),proacl::text,pg_get_functiondef(oid)) FROM routines
 UNION ALL SELECT 'enum',n.nspname||'.'||t.typname||'.'||e.enumlabel,jsonb_build_array(e.enumsortorder) FROM pg_type t JOIN pg_namespace n ON n.oid=t.typnamespace JOIN pg_enum e ON e.enumtypid=t.oid WHERE n.nspname IN ('public','schoolnet_private','schoolnet_pdf_worker_private')
 UNION ALL SELECT 'default_acl',pg_get_userbyid(d.defaclrole)||':'||coalesce(n.nspname,'*')||':'||d.defaclobjtype::text,jsonb_build_array(d.defaclacl::text) FROM pg_default_acl d LEFT JOIN pg_namespace n ON n.oid=d.defaclnamespace WHERE d.defaclnamespace=0 OR n.nspname IN ('public','schoolnet_private','schoolnet_pdf_worker_private')
 UNION ALL SELECT 'extension',extname::text,jsonb_build_array(extversion) FROM pg_extension
)
SELECT jsonb_build_object(
 'catalog_sha256',encode(sha256(convert_to(coalesce(jsonb_agg(jsonb_build_array(kind,k,v) ORDER BY kind COLLATE "C",k COLLATE "C")::text,'[]'),'UTF8')),'hex'),
 'entries',count(*),'relations',(SELECT count(*) FROM rels),'routines',(SELECT count(*) FROM routines),
 'database',current_database(),'role',current_user,'version_num',current_setting('server_version_num'),
 'r25_routine_collisions',(SELECT count(*) FROM routines WHERE name LIKE 'schoolnet_private.r25\_%' ESCAPE '\' OR name LIKE 'public.schoolnet_bulletin_r25\_%' ESCAPE '\' OR name IN ('public.schoolnet_bulletin_publication_configuration','public.schoolnet_bulletin_publication_configure','public.schoolnet_bulletin_publication_config_history')),
 'r25_relation_collisions',(SELECT count(*) FROM rels WHERE name LIKE 'schoolnet_private.school_bulletin_r25\_%' ESCAPE '\' OR name IN ('schoolnet_private.school_bulletin_publication_config_versions','schoolnet_private.school_bulletin_publication_bindings','schoolnet_private.school_bulletin_publication_windows','schoolnet_private.school_bulletin_publication_pending_events','schoolnet_private.school_bulletin_publication_receipts','schoolnet_private.school_bulletin_publication_final_events')),
 'private_usage',jsonb_build_object('anon',has_schema_privilege('anon','schoolnet_private','USAGE'),'authenticated',has_schema_privilege('authenticated','schoolnet_private','USAGE'),'service_role',has_schema_privilege('service_role','schoolnet_private','USAGE')),
 'pdf_bucket_ok',coalesce((SELECT NOT public AND file_size_limit=1048576 AND allowed_mime_types=ARRAY['application/pdf']::text[] FROM storage.buckets WHERE id='schoolnet-v2-pilot-private-pdf'),false)
) AS snapshot FROM metadata
 ) q;
 PERFORM set_config('search_path',old_path,true); PERFORM set_config('TimeZone',old_tz,true);
 IF actual IS DISTINCT FROM '{"role":"postgres","entries":3499,"database":"postgres","routines":424,"relations":125,"version_num":"170006","pdf_bucket_ok":true,"private_usage":{"anon":false,"service_role":false,"authenticated":true},"catalog_sha256":"5145ad8a8cc7841f2b59bcbb6e51ce414fa90078d6760bbc038db6156eca0478","r25_routine_collisions":0,"r25_relation_collisions":0}'::jsonb THEN RAISE EXCEPTION 'R25_G51_CATALOG_DRIFT'; END IF;
 NULL; -- exact catalog matched; owner's G5 authorization, maintenance guard outside body
END $g51_catalog$;
DO $g4_preflight$
DECLARE x text; BEGIN
 NULL; -- G5.1 guard above; G4 body unchanged
 IF current_setting('server_version_num')::int/10000<>17 THEN RAISE EXCEPTION 'R25_G4_PG_MAJOR'; END IF;
 IF NOT pg_try_advisory_xact_lock(hashtextextended('schoolnet-r25-g4-install',0)) THEN RAISE EXCEPTION 'R25_G4_BUSY'; END IF;
 FOREACH x IN ARRAY ARRAY['anon','authenticated','service_role']::text[] LOOP IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname=x) THEN RAISE EXCEPTION 'R25_G4_ROLE_MISSING'; END IF; END LOOP;
 IF to_regnamespace('schoolnet_private') IS NULL THEN RAISE EXCEPTION 'R25_G4_SCHEMA_MISSING'; END IF;
 FOREACH x IN ARRAY ARRAY['schoolnet_private.school_bulletin_publication_config_versions','schoolnet_private.school_bulletin_r25_pedagogical_scopes','schoolnet_private.school_bulletin_publication_bindings','schoolnet_private.school_bulletin_publication_windows','schoolnet_private.school_bulletin_publication_pending_events','schoolnet_private.school_bulletin_publication_receipts','schoolnet_private.school_bulletin_publication_final_events','schoolnet_private.school_bulletin_r25_scope_closures','schoolnet_private.school_bulletin_r25_pdf_reservations','schoolnet_private.school_bulletin_r25_approval_reopenings','schoolnet_private.school_bulletin_r25_family_grants','schoolnet_private.school_bulletin_r25_family_revocations','schoolnet_private.school_bulletin_r25_simplified_commands']::text[] LOOP IF to_regclass(x) IS NOT NULL THEN RAISE EXCEPTION 'R25_G4_COLLISION %',x; END IF; END LOOP;
 FOREACH x IN ARRAY ARRAY['schoolnet_private.r25_config_immutable','schoolnet_private.r25_config_scope','schoolnet_private.r25_config_get','schoolnet_private.r25_config_set','schoolnet_private.r25_config_history','public.schoolnet_bulletin_publication_configuration','public.schoolnet_bulletin_publication_configure','public.schoolnet_bulletin_publication_config_history','schoolnet_private.r25_ped_valid','schoolnet_private.r25_register_ped_scope','schoolnet_private.r25_ped_scope','schoolnet_private.r25_ped_has_grant','schoolnet_private.r25_ped_subject_allowed','schoolnet_private.r25_ped_live_source','schoolnet_private.r25_ped_current_snapshot','schoolnet_private.r25_ped_ranking','schoolnet_private.r25_ped_subject_source','schoolnet_private.r25_ped_subject_read','schoolnet_private.r25_ped_identity_read','schoolnet_private.r25_ped_council_source','schoolnet_private.r25_ped_council_read','schoolnet_private.r25_ped_package','schoolnet_private.r25_ped_approved_source','schoolnet_private.r25_verify_approved_source','schoolnet_private.r25_ped_physical_guard','schoolnet_private.r25_ped_config_fence','schoolnet_private.r25_ped_writer_scope','schoolnet_private.r25_ped_writer_finish','schoolnet_private.r25_ped_activate_policy','schoolnet_private.r25_ped_subject_write','schoolnet_private.r25_ped_council_write','schoolnet_private.r25_ped_identity_write','schoolnet_private.r25_ped_submit','schoolnet_private.r25_ped_approve','schoolnet_private.r25_admin_context','schoolnet_private.r25_api_admin_open_scope','public.schoolnet_bulletin_r25_admin_open_scope','schoolnet_private.r25_api_admin_scope_list','public.schoolnet_bulletin_r25_admin_scope_list','schoolnet_private.r25_admin_discovery_contexts','schoolnet_private.r25_api_admin_context_options','public.schoolnet_bulletin_r25_admin_context_options','schoolnet_private.r25_api_admin_student_options','public.schoolnet_bulletin_r25_admin_student_options','schoolnet_private.r25_api_admin_staff_options','public.schoolnet_bulletin_r25_admin_staff_options','schoolnet_private.r25_ped_api_actor','schoolnet_private.r25_ped_api_scope','schoolnet_private.r25_api_pedagogical_list','public.schoolnet_bulletin_r25_pedagogical_list','schoolnet_private.r25_api_pedagogical_read','public.schoolnet_bulletin_r25_pedagogical_read','schoolnet_private.r25_api_pedagogical_identity_write','public.schoolnet_bulletin_r25_pedagogical_identity_write','schoolnet_private.r25_api_pedagogical_subject_write','public.schoolnet_bulletin_r25_pedagogical_subject_write','schoolnet_private.r25_api_pedagogical_council_write','public.schoolnet_bulletin_r25_pedagogical_council_write','schoolnet_private.r25_api_pedagogical_submit','public.schoolnet_bulletin_r25_pedagogical_submit','schoolnet_private.r25_api_pedagogical_approve','public.schoolnet_bulletin_r25_pedagogical_approve','schoolnet_private.r25_appreciation_insert_guard','schoolnet_private.r25_api_pedagogical_appreciation_read','public.schoolnet_bulletin_r25_pedagogical_appreciation_read','schoolnet_private.r25_api_pedagogical_appreciation_write','public.schoolnet_bulletin_r25_pedagogical_appreciation_write','schoolnet_private.r25_revision_transition_complete','schoolnet_private.r25_api_pedagogical_revision_read','public.schoolnet_bulletin_r25_pedagogical_revision_read','schoolnet_private.r25_api_pedagogical_revision_decide','public.schoolnet_bulletin_r25_pedagogical_revision_decide','schoolnet_private.r25_api_pedagogical_revision_submit','public.schoolnet_bulletin_r25_pedagogical_revision_submit','schoolnet_private.r25_api_pedagogical_revision_approve','public.schoolnet_bulletin_r25_pedagogical_revision_approve','schoolnet_private.r25_actor_matrix','schoolnet_private.r25_membership','schoolnet_private.r25_binding_no_legacy','schoolnet_private.r25_config_binding_fence','schoolnet_private.r25_bind_case','schoolnet_private.r25_require_binding_actor','schoolnet_private.r25_legacy_insert_fence','schoolnet_private.r25_open_publication_window','schoolnet_private.r25_pending_evidence','schoolnet_private.r25_pending_transition','schoolnet_private.r25_pending_final_fence','schoolnet_private.r25_final_request','schoolnet_private.r25_issue_receipt','schoolnet_private.r25_live_source_check','schoolnet_private.r25_finalize','schoolnet_private.r25_withdraw','schoolnet_private.r25_scope_for_case','schoolnet_private.r25_pdf_path','schoolnet_private.r25_pdf_physical_guard','schoolnet_private.r25_pdf_write','schoolnet_private.r25_close_ped_scope','schoolnet_private.r25_revision_binding_fence','schoolnet_private.r25_api_pdf_worker','public.schoolnet_bulletin_r25_pdf_worker','schoolnet_private.r25_pdf_reservation_revision_guard','schoolnet_private.r25_pdf_scope_for_case','schoolnet_private.r25_revision_publication_scope','schoolnet_private.r25_reopen_context','schoolnet_private.r25_reopen_insert_guard','schoolnet_private.r25_api_pedagogical_approval_reopen','public.schoolnet_bulletin_r25_pedagogical_approval_reopen','schoolnet_private.r25_assert_approval_not_reopened','schoolnet_private.r25_reopening_proof','schoolnet_private.r25_revision_editable','schoolnet_private.r25_api_pedagogical_revision_reopen_read','public.schoolnet_bulletin_r25_pedagogical_revision_reopen_read','schoolnet_private.r25_api_admin_circuit_reopen_read','public.schoolnet_bulletin_r25_admin_circuit_reopen_read','schoolnet_private.r25_api_admin_bind_open','public.schoolnet_bulletin_r25_admin_bind_open','schoolnet_private.r25_api_admin_circuit_read','public.schoolnet_bulletin_r25_admin_circuit_read','schoolnet_private.r25_api_admin_abandon','public.schoolnet_bulletin_r25_admin_abandon','schoolnet_private.r25_api_admin_close_scope','public.schoolnet_bulletin_r25_admin_close_scope','schoolnet_private.r25_api_admin_emergency_withdraw','public.schoolnet_bulletin_r25_admin_emergency_withdraw','schoolnet_private.r25_family_recipient_current','schoolnet_private.r25_family_grant','schoolnet_private.r25_family_revoke','schoolnet_private.r25_family_manifest','schoolnet_private.r25_family_download_proof','schoolnet_private.r25_family_list','schoolnet_private.r25_family_verify_bytes','schoolnet_private.r25_issue_receipt_core','schoolnet_private.r25_publish_simplified','schoolnet_private.r25_operator_controls','schoolnet_private.r25_family_api_list','schoolnet_private.r25_family_api_proof','public.schoolnet_bulletin_r25_family_list','public.schoolnet_bulletin_r25_family_download_proof','schoolnet_private.r25_api_admin_family_grant','public.schoolnet_bulletin_r25_admin_family_grant','schoolnet_private.r25_api_admin_family_revoke','public.schoolnet_bulletin_r25_admin_family_revoke','schoolnet_private.r25_api_admin_family_list','public.schoolnet_bulletin_r25_admin_family_list','schoolnet_private.r25_api_admin_recipient_options','public.schoolnet_bulletin_r25_admin_recipient_options','schoolnet_private.r25_operator_list','schoolnet_private.r25_operator_transition','schoolnet_private.r25_operator_file_proof','schoolnet_private.r25_operator_worker_commit','schoolnet_private.r25_api_operator_list','public.schoolnet_bulletin_r25_operator_list','schoolnet_private.r25_api_operator_controls','public.schoolnet_bulletin_r25_operator_controls','schoolnet_private.r25_api_operator_transition','public.schoolnet_bulletin_r25_operator_transition','schoolnet_private.r25_api_operator_file_proof','public.schoolnet_bulletin_r25_operator_file_proof','schoolnet_private.r25_api_operator_worker_commit','public.schoolnet_bulletin_r25_operator_worker_commit']::text[] LOOP IF EXISTS(SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname||'.'||p.proname=x) THEN RAISE EXCEPTION 'R25_G4_COLLISION %',x; END IF; END LOOP;
 FOREACH x IN ARRAY ARRAY['schoolnet_private.school_bulletin_pedagogical_draft_events','schoolnet_private.school_bulletin_v2_cases','schoolnet_private.school_bulletin_v2_council_events','schoolnet_private.school_bulletin_v2_events','schoolnet_private.school_bulletin_v2_family_test_access','schoolnet_private.school_bulletin_v2_pdf_artifacts','schoolnet_private.school_bulletin_v2_pilot_visas','schoolnet_private.school_bulletin_v2_policy_versions','schoolnet_private.school_bulletin_v2_publication_authorization_events','schoolnet_private.school_bulletin_v2_publication_events','schoolnet_private.school_bulletin_v2_publication_file_receipts','schoolnet_private.school_bulletin_v2_publication_mandates','schoolnet_private.school_bulletin_v2_publication_receipt_uses','schoolnet_private.school_bulletin_v2_publication_requests','schoolnet_private.school_bulletin_v2_snapshots','schoolnet_private.school_bulletin_v2_subject_visa_events','schoolnet_private.school_student_identity_events']::text[] LOOP IF to_regclass(x) IS NULL THEN RAISE EXCEPTION 'R25_G4_LEGACY_RELATION_MISSING %',x; END IF; END LOOP;
 END $g4_preflight$;
LOCK TABLE schoolnet_private.school_bulletin_pedagogical_draft_events, schoolnet_private.school_bulletin_v2_cases, schoolnet_private.school_bulletin_v2_council_events, schoolnet_private.school_bulletin_v2_events, schoolnet_private.school_bulletin_v2_family_test_access, schoolnet_private.school_bulletin_v2_pdf_artifacts, schoolnet_private.school_bulletin_v2_pilot_visas, schoolnet_private.school_bulletin_v2_policy_versions, schoolnet_private.school_bulletin_v2_publication_authorization_events, schoolnet_private.school_bulletin_v2_publication_events, schoolnet_private.school_bulletin_v2_publication_file_receipts, schoolnet_private.school_bulletin_v2_publication_mandates, schoolnet_private.school_bulletin_v2_publication_receipt_uses, schoolnet_private.school_bulletin_v2_publication_requests, schoolnet_private.school_bulletin_v2_snapshots, schoolnet_private.school_bulletin_v2_subject_visa_events, schoolnet_private.school_student_identity_events IN ACCESS EXCLUSIVE MODE NOWAIT;
CREATE TEMP TABLE r25_g4_legacy_before(relation text PRIMARY KEY, cols text NOT NULL, row_count bigint NOT NULL, row_digest text NOT NULL, acl text, rls boolean NOT NULL, force_rls boolean NOT NULL) ON COMMIT DROP;
DO $g4_capture$ DECLARE x text; cs text; nr bigint; dg text; BEGIN
 FOREACH x IN ARRAY ARRAY['schoolnet_private.school_bulletin_pedagogical_draft_events','schoolnet_private.school_bulletin_v2_cases','schoolnet_private.school_bulletin_v2_council_events','schoolnet_private.school_bulletin_v2_events','schoolnet_private.school_bulletin_v2_family_test_access','schoolnet_private.school_bulletin_v2_pdf_artifacts','schoolnet_private.school_bulletin_v2_pilot_visas','schoolnet_private.school_bulletin_v2_policy_versions','schoolnet_private.school_bulletin_v2_publication_authorization_events','schoolnet_private.school_bulletin_v2_publication_events','schoolnet_private.school_bulletin_v2_publication_file_receipts','schoolnet_private.school_bulletin_v2_publication_mandates','schoolnet_private.school_bulletin_v2_publication_receipt_uses','schoolnet_private.school_bulletin_v2_publication_requests','schoolnet_private.school_bulletin_v2_snapshots','schoolnet_private.school_bulletin_v2_subject_visa_events','schoolnet_private.school_student_identity_events']::text[] LOOP
 SELECT string_agg(quote_ident(attname),', ' ORDER BY attnum) INTO cs FROM pg_attribute WHERE attrelid=to_regclass(x) AND attnum>0 AND NOT attisdropped;
 EXECUTE format('SELECT count(*), encode(sha256(convert_to(coalesce(string_agg(to_jsonb(t)::text, chr(10) ORDER BY to_jsonb(t)::text),''''),''UTF8'')),''hex'') FROM (SELECT %s FROM %s) t',cs,x::regclass) INTO nr,dg;
 INSERT INTO pg_temp.r25_g4_legacy_before SELECT x,cs,nr,dg,relacl::text,relrowsecurity,relforcerowsecurity FROM pg_class WHERE oid=to_regclass(x);
 END LOOP; END $g4_capture$;

-- G4 CHECKPOINT 01 / 5555d387e031b87319d8e6e2aaf40f89e064ca9c / supabase/proposals/r25b_publication_configuration_CANDIDATE_ONLY.sql
-- R2.5-B CANDIDATE ONLY. Never apply to hosted databases at this stage.
-- Additive, dormant configuration ledger; deliberately does not alter the R2
-- pilot, confer publication rights, or change an existing case or PDF.
-- G4: outer BEGIN
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';
CREATE TABLE schoolnet_private.school_bulletin_publication_config_versions (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 school_id uuid NOT NULL REFERENCES public.schoolnet_schools(id) ON DELETE RESTRICT,
 version integer NOT NULL CHECK(version>0),
 previous_version integer GENERATED ALWAYS AS (CASE WHEN version>1 THEN version-1 ELSE NULL END) STORED,
 mode text NOT NULL CHECK(mode IN ('simplified','advanced')),
 actor_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 reason text NOT NULL CHECK(char_length(btrim(reason)) BETWEEN 5 AND 500),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(school_id,version),
 UNIQUE(school_id,id),
 FOREIGN KEY(school_id,previous_version) REFERENCES schoolnet_private.school_bulletin_publication_config_versions(school_id,version)
);
ALTER TABLE schoolnet_private.school_bulletin_publication_config_versions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE schoolnet_private.school_bulletin_publication_config_versions FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_config_immutable()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $f$
BEGIN
 RAISE EXCEPTION 'R25_CONFIG_IMMUTABLE' USING ERRCODE='42501';
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_config_immutable() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER r25_config_immutable_rows BEFORE UPDATE OR DELETE ON schoolnet_private.school_bulletin_publication_config_versions
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_config_immutable();
CREATE TRIGGER r25_config_immutable_truncate BEFORE TRUNCATE ON schoolnet_private.school_bulletin_publication_config_versions
 FOR EACH STATEMENT EXECUTE FUNCTION schoolnet_private.r25_config_immutable();

-- Invoker helper, accessible only through owner-executed private functions.
-- Reuse the real session guard; no caller-provided actor or editable JWT metadata.
-- Stable lock order: session/account, profile, school, membership. School row
-- serializes configuration writes, including concurrent first configurations.
CREATE FUNCTION schoolnet_private.r25_config_scope(p_school uuid,p_admin_only boolean,p_write boolean)
RETURNS text LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
DECLARE actor uuid:=auth.uid(); actor_role text; school_status text;
BEGIN
 IF actor IS NULL OR p_school IS NULL OR p_admin_only IS NULL OR p_write IS NULL
 THEN RAISE EXCEPTION 'R25_CONFIG_DENIED' USING ERRCODE='42501'; END IF;
 PERFORM schoolnet_private.s4g6b25_session(true);
 PERFORM 1 FROM auth.users u WHERE u.id=actor AND NOT coalesce(u.is_anonymous,false) AND u.email_confirmed_at IS NOT NULL FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_CONFIG_DENIED' USING ERRCODE='42501'; END IF;
 SELECT p.role::text INTO actor_role FROM public.profiles p WHERE p.id=actor FOR SHARE;
 IF actor_role IS NULL OR (p_admin_only AND actor_role<>'admin') OR actor_role NOT IN ('admin','school_admin')
 THEN RAISE EXCEPTION 'R25_CONFIG_DENIED' USING ERRCODE='42501'; END IF;
 IF p_write THEN
  SELECT s.status INTO school_status FROM public.schoolnet_schools s WHERE s.id=p_school FOR UPDATE;
 ELSE
  SELECT s.status INTO school_status FROM public.schoolnet_schools s WHERE s.id=p_school FOR SHARE;
 END IF;
 IF school_status IS DISTINCT FROM 'active' THEN RAISE EXCEPTION 'R25_CONFIG_DENIED' USING ERRCODE='42501'; END IF;
 IF actor_role='school_admin' THEN
  PERFORM 1 FROM public.schoolnet_school_memberships m WHERE m.school_id=p_school AND m.user_id=actor
   AND m.member_role='school_admin' AND m.status='active' AND m.revoked_at IS NULL FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'R25_CONFIG_DENIED' USING ERRCODE='42501'; END IF;
 END IF;
 RETURN actor_role;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_config_scope(uuid,boolean,boolean) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_config_get(p_school uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE actor_role text; c schoolnet_private.school_bulletin_publication_config_versions%ROWTYPE;
BEGIN
 actor_role:=schoolnet_private.r25_config_scope(p_school,false,false);
 SELECT * INTO c FROM schoolnet_private.school_bulletin_publication_config_versions x
 WHERE x.school_id=p_school ORDER BY x.version DESC LIMIT 1;
 RETURN jsonb_build_object('schoolId',p_school,'configured',c.id IS NOT NULL,
  'configurationId',c.id,'version',coalesce(c.version,0),'mode',c.mode,'configuredAt',c.created_at,
  'canConfigure',actor_role='admin');
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_config_get(uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_config_set(p_school uuid,p_expected_version integer,p_mode text,p_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE actor uuid:=auth.uid(); old_version integer; old_mode text; why text:=btrim(p_reason);
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed'
 THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409'; END IF;
 PERFORM schoolnet_private.r25_config_scope(p_school,true,true);
 IF p_expected_version IS NULL OR p_expected_version<0 OR p_expected_version>=2147483647
 OR p_mode IS NULL OR p_mode NOT IN ('simplified','advanced') OR why IS NULL OR char_length(why) NOT BETWEEN 5 AND 500
 THEN RAISE EXCEPTION 'R25_CONFIG_INVALID' USING ERRCODE='22023'; END IF;
 SELECT x.version,x.mode INTO old_version,old_mode FROM schoolnet_private.school_bulletin_publication_config_versions x
 WHERE x.school_id=p_school ORDER BY x.version DESC LIMIT 1;
 IF coalesce(old_version,0) IS DISTINCT FROM p_expected_version THEN RAISE EXCEPTION 'R25_CONFIG_VERSION_CONFLICT' USING ERRCODE='PT409'; END IF;
 IF old_mode IS NOT DISTINCT FROM p_mode THEN RAISE EXCEPTION 'R25_CONFIG_UNCHANGED' USING ERRCODE='PT409'; END IF;
 -- R2.5-C must share this school lock and bind future cases to an immutable
 -- configuration version. This registry alone is NOT a workflow transition.
 INSERT INTO schoolnet_private.school_bulletin_publication_config_versions(school_id,version,mode,actor_id,reason)
 VALUES(p_school,p_expected_version+1,p_mode,actor,why);
 RETURN schoolnet_private.r25_config_get(p_school);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_config_set(uuid,integer,text,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_config_history(p_school uuid,p_before_version integer,p_limit integer)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
BEGIN
 PERFORM schoolnet_private.r25_config_scope(p_school,true,false);
 IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100 OR (p_before_version IS NOT NULL AND p_before_version<1)
 THEN RAISE EXCEPTION 'R25_CONFIG_INVALID' USING ERRCODE='22023'; END IF;
 RETURN coalesce((SELECT jsonb_agg(jsonb_build_object('configurationId',x.id,'version',x.version,
  'mode',x.mode,'actorId',x.actor_id,'reason',x.reason,'createdAt',x.created_at) ORDER BY x.version DESC)
 FROM (SELECT * FROM schoolnet_private.school_bulletin_publication_config_versions c WHERE c.school_id=p_school
 AND (p_before_version IS NULL OR c.version<p_before_version) ORDER BY c.version DESC LIMIT p_limit) x),'[]'::jsonb);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_config_history(uuid,integer,integer) FROM PUBLIC,anon,authenticated,service_role;

-- Public wrappers are INVOKER. All six entrypoints (and helpers) are dormant;
-- later release review must authorize only these specific configuration grants.
CREATE FUNCTION public.schoolnet_bulletin_publication_configuration(p_school uuid)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_config_get(p_school);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_publication_configuration(uuid) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_publication_configure(p_school uuid,p_expected_version integer,p_mode text,p_reason text)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_config_set(p_school,p_expected_version,p_mode,p_reason);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_publication_configure(uuid,integer,text,text) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_publication_config_history(p_school uuid,p_before_version integer,p_limit integer)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_config_history(p_school,p_before_version,p_limit);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_publication_config_history(uuid,integer,integer) FROM PUBLIC,anon,authenticated,service_role;
-- G4: outer COMMIT


-- G4 CHECKPOINT 02 / 9f31a11dfd3a97257335012b8976c83df5e870da / supabase/proposals/r25c2b2a_pedagogical_source_CANDIDATE_ONLY.sql
-- R2.5-C.2-B.2-A CANDIDATE ONLY. Private live pedagogical projection.
-- No production migration, grant, policy/case/visa writer, or change to R2.
-- Existing fixed physical ledgers are deliberately NOT widened in this file.
-- G4: outer BEGIN
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='60s';
CREATE TABLE schoolnet_private.school_bulletin_r25_pedagogical_scopes (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 school_id uuid NOT NULL REFERENCES public.schoolnet_schools(id) ON DELETE RESTRICT,
 configuration_id uuid NOT NULL,
 school_year_id uuid NOT NULL REFERENCES public.school_years(id) ON DELETE RESTRICT,
 class_id uuid NOT NULL REFERENCES public.classes(id) ON DELETE RESTRICT,
 period_id uuid NOT NULL REFERENCES schoolnet_private.school_grading_periods(id) ON DELETE RESTRICT,
 student_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 principal_id uuid NOT NULL REFERENCES schoolnet_private.school_class_principal_mandates(id) ON DELETE RESTRICT,
 teacher_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 teacher_membership_id uuid NOT NULL REFERENCES public.schoolnet_school_memberships(id) ON DELETE RESTRICT,
 teacher_assigned_at timestamptz NOT NULL,
 approver_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 approver_membership_id uuid NOT NULL REFERENCES public.schoolnet_school_memberships(id) ON DELETE RESTRICT,
 approver_assigned_at timestamptz NOT NULL,
 subject_ids uuid[] NOT NULL CHECK(cardinality(subject_ids) BETWEEN 1 AND 2 AND array_position(subject_ids,NULL) IS NULL),
 created_by uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 reason text NOT NULL CHECK(char_length(btrim(reason)) BETWEEN 5 AND 500),
 valid_from timestamptz NOT NULL,
 valid_until timestamptz NOT NULL,
 CHECK(valid_until>valid_from AND valid_until<=valid_from+interval '7 days'),
 CHECK(teacher_id<>approver_id AND student_id NOT IN (teacher_id,approver_id)),
 -- Explicitly exclude the original R2 pilot school. Never reinterpret it.
 CHECK(school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid),
 UNIQUE(school_id,configuration_id),
 FOREIGN KEY(school_id,configuration_id) REFERENCES schoolnet_private.school_bulletin_publication_config_versions(school_id,id)
);
ALTER TABLE schoolnet_private.school_bulletin_r25_pedagogical_scopes ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE schoolnet_private.school_bulletin_r25_pedagogical_scopes FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER r25_ped_scope_immutable BEFORE UPDATE OR DELETE ON schoolnet_private.school_bulletin_r25_pedagogical_scopes FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_config_immutable();
CREATE TRIGGER r25_ped_scope_no_truncate BEFORE TRUNCATE ON schoolnet_private.school_bulletin_r25_pedagogical_scopes FOR EACH STATEMENT EXECUTE FUNCTION schoolnet_private.r25_config_immutable();

-- Recheck both named accounts, exact membership incarnations, principal mandate,
-- approved curriculum, subjects, and class/student context. One pilot scope per
-- school/configuration version; a new configuration invalidates the old scope.
CREATE FUNCTION schoolnet_private.r25_ped_valid(s schoolnet_private.school_bulletin_r25_pedagogical_scopes)
RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT coalesce(s.id IS NOT NULL AND s.valid_from<=statement_timestamp() AND s.valid_until>statement_timestamp()
 AND s.configuration_id=(SELECT x.id FROM schoolnet_private.school_bulletin_publication_config_versions x WHERE x.school_id=s.school_id ORDER BY x.version DESC LIMIT 1)
 AND EXISTS(SELECT 1 FROM public.schoolnet_schools k JOIN public.classes c ON c.school_id=k.id JOIN schoolnet_private.school_grading_periods p ON p.school_id=k.id AND p.school_year_id=c.school_year_id WHERE k.id=s.school_id AND k.status='active' AND c.id=s.class_id AND c.school_year_id=s.school_year_id AND c.learning_context='school' AND p.id=s.period_id)
 AND schoolnet_private.s4g4_student_current(s.school_id,s.class_id,s.school_year_id,s.student_id)
 AND EXISTS(SELECT 1 FROM public.schoolnet_school_memberships m JOIN public.profiles p ON p.id=m.user_id AND p.role::text='teacher' JOIN auth.users u ON u.id=m.user_id AND u.deleted_at IS NULL AND (u.banned_until IS NULL OR u.banned_until<statement_timestamp()) AND NOT coalesce(u.is_anonymous,false) AND u.email_confirmed_at IS NOT NULL WHERE m.id=s.teacher_membership_id AND m.school_id=s.school_id AND m.user_id=s.teacher_id AND m.assigned_at=s.teacher_assigned_at AND m.status='active' AND m.revoked_at IS NULL AND m.member_role='teacher')
 AND EXISTS(SELECT 1 FROM public.schoolnet_school_memberships m JOIN public.profiles p ON p.id=m.user_id AND p.role::text='school_admin' JOIN auth.users u ON u.id=m.user_id AND u.deleted_at IS NULL AND (u.banned_until IS NULL OR u.banned_until<statement_timestamp()) AND NOT coalesce(u.is_anonymous,false) AND u.email_confirmed_at IS NOT NULL WHERE m.id=s.approver_membership_id AND m.school_id=s.school_id AND m.user_id=s.approver_id AND m.assigned_at=s.approver_assigned_at AND m.status='active' AND m.revoked_at IS NULL AND m.member_role='school_admin')
 AND EXISTS(SELECT 1 FROM schoolnet_private.school_class_principal_mandates d WHERE d.id=s.principal_id AND d.school_id=s.school_id AND d.class_id=s.class_id AND d.school_year_id=s.school_year_id AND d.teacher_id=s.teacher_id AND d.membership_id=s.teacher_membership_id AND d.membership_assigned_at=s.teacher_assigned_at AND schoolnet_private.s4g1_principal_effective(d.id))
 AND s.subject_ids=(SELECT array_agg(cs.subject_id ORDER BY cs.subject_id) FROM schoolnet_private.school_official_curricula cu JOIN schoolnet_private.school_official_curriculum_subjects cs ON cs.curriculum_id=cu.id WHERE cu.school_id=s.school_id AND cu.school_year_id=s.school_year_id AND cu.class_id=s.class_id AND cu.period_id=s.period_id AND cu.status='approved')
 AND NOT EXISTS(SELECT 1 FROM unnest(s.subject_ids) sub WHERE (SELECT count(*) FROM public.schoolnet_school_teacher_subject_assignments a WHERE a.school_id=s.school_id AND a.school_year_id=s.school_year_id AND a.class_id=s.class_id AND a.subject_id=sub AND a.status='active' AND a.revoked_at IS NULL)<>1 OR NOT EXISTS(SELECT 1 FROM public.schoolnet_school_teacher_subject_assignments a JOIN schoolnet_private.school_class_principal_mandates d ON d.id=s.principal_id JOIN public.academic_subjects x ON x.id=a.subject_id AND x.is_active AND (x.school_id IS NULL OR x.school_id=s.school_id) WHERE a.school_id=s.school_id AND a.school_year_id=s.school_year_id AND a.class_id=s.class_id AND a.subject_id=sub AND a.teacher_id=s.teacher_id AND a.status='active' AND a.revoked_at IS NULL AND (d.assignment_snapshot->>a.id::text)::timestamptz=a.assigned_at))
 ,false);
$f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_valid(schoolnet_private.school_bulletin_r25_pedagogical_scopes) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_register_ped_scope(p_school uuid,p_period uuid,p_class uuid,p_student uuid,p_principal uuid,p_approver uuid,p_config_version integer,p_days integer,p_reason text)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET lock_timeout='2s' AS $f$
DECLARE d schoolnet_private.school_class_principal_mandates%ROWTYPE; m public.schoolnet_school_memberships%ROWTYPE; s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; cfg schoolnet_private.school_bulletin_publication_config_versions%ROWTYPE; subjects uuid[]; stamped timestamptz;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_config_scope(p_school,true,true);
 IF p_school='815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid OR p_days IS NULL OR p_days NOT BETWEEN 1 AND 7 OR p_config_version IS NULL OR p_config_version<1 OR p_reason IS NULL OR char_length(btrim(p_reason)) NOT BETWEEN 5 AND 500 THEN RAISE EXCEPTION 'R25_PED_SCOPE_INVALID' USING ERRCODE='22023';END IF;
 SELECT * INTO cfg FROM schoolnet_private.school_bulletin_publication_config_versions WHERE school_id=p_school ORDER BY version DESC LIMIT 1;
 IF NOT FOUND OR cfg.version IS DISTINCT FROM p_config_version THEN RAISE EXCEPTION 'R25_PED_CONFIG' USING ERRCODE='PT409';END IF;
 SELECT * INTO d FROM schoolnet_private.school_class_principal_mandates WHERE id=p_principal AND school_id=p_school AND class_id=p_class FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_PED_SCOPE_DENIED' USING ERRCODE='42501';END IF;
 SELECT sm.* INTO STRICT m FROM public.schoolnet_school_memberships sm WHERE sm.school_id=p_school AND sm.user_id=p_approver AND sm.member_role='school_admin' AND sm.status='active' AND sm.revoked_at IS NULL FOR SHARE;
 SELECT array_agg(cs.subject_id ORDER BY cs.subject_id) INTO subjects FROM schoolnet_private.school_official_curricula cu JOIN schoolnet_private.school_official_curriculum_subjects cs ON cs.curriculum_id=cu.id WHERE cu.school_id=p_school AND cu.school_year_id=d.school_year_id AND cu.class_id=p_class AND cu.period_id=p_period AND cu.status='approved';
 IF subjects IS NULL OR cardinality(subjects) NOT BETWEEN 1 AND 2 OR p_approver=d.teacher_id OR p_student IS NULL THEN RAISE EXCEPTION 'R25_PED_SCOPE_DENIED' USING ERRCODE='42501';END IF;
 stamped:=statement_timestamp();
 INSERT INTO schoolnet_private.school_bulletin_r25_pedagogical_scopes(school_id,configuration_id,school_year_id,class_id,period_id,student_id,principal_id,teacher_id,teacher_membership_id,teacher_assigned_at,approver_id,approver_membership_id,approver_assigned_at,subject_ids,created_by,reason,valid_from,valid_until)
 VALUES(p_school,cfg.id,d.school_year_id,p_class,p_period,p_student,d.id,d.teacher_id,d.membership_id,d.membership_assigned_at,p_approver,m.id,m.assigned_at,subjects,auth.uid(),btrim(p_reason),stamped,stamped+make_interval(days=>p_days)) RETURNING * INTO s;
 -- Validate the exact just-created scope before committing.
 IF NOT schoolnet_private.r25_ped_valid(s) THEN RAISE EXCEPTION 'R25_PED_SCOPE_DENIED' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN s.id;
EXCEPTION WHEN no_data_found OR too_many_rows THEN RAISE EXCEPTION 'R25_PED_SCOPE_DENIED' USING ERRCODE='42501';
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_register_ped_scope(uuid,uuid,uuid,uuid,uuid,uuid,integer,integer,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_ped_scope(p_school uuid,p_period uuid,p_class uuid,p_student uuid)
RETURNS void LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE;
BEGIN
 PERFORM schoolnet_private.s4g6b25_session(false);
 SELECT x.* INTO s FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes x JOIN schoolnet_private.school_bulletin_publication_config_versions v ON v.id=x.configuration_id AND v.school_id=x.school_id WHERE x.school_id=p_school AND x.period_id=p_period AND x.class_id=p_class AND x.student_id=p_student AND auth.uid() IN (x.teacher_id,x.approver_id) ORDER BY v.version DESC LIMIT 1;
 IF NOT FOUND OR NOT schoolnet_private.r25_ped_valid(s) THEN RAISE EXCEPTION 'R25_PED_SCOPE_DENIED' USING ERRCODE='42501';END IF;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_scope(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_ped_has_grant(p_school uuid,p_actor uuid,p_cap text)
RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes s WHERE s.school_id=p_school AND auth.uid() IN (s.teacher_id,s.approver_id) AND ((p_cap='submit' AND p_actor=s.teacher_id) OR (p_cap='decide' AND p_actor=s.approver_id)) AND schoolnet_private.r25_ped_valid(s));
$f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_has_grant(uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_ped_subject_allowed(p_school uuid,p_period uuid,p_class uuid,p_student uuid,p_subject uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes s WHERE s.school_id=p_school AND s.period_id=p_period AND s.class_id=p_class AND s.student_id=p_student AND p_subject=ANY(s.subject_ids) AND auth.uid() IN (s.teacher_id,s.approver_id) AND schoolnet_private.r25_ped_valid(s));
$f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_subject_allowed(uuid,uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Derived from 20261201155247_schoolnet_v8_s4g6a_hosted_pedagogical_pilot.sql / s4g4b_live_source; calculations unchanged.
CREATE FUNCTION schoolnet_private.r25_ped_live_source(p_school uuid,p_period uuid,p_class uuid,p_student uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE yr uuid; mandate uuid; dossier jsonb;
BEGIN
 PERFORM schoolnet_private.r25_ped_scope(p_school,p_period,p_class,p_student);
 yr:=schoolnet_private.s4g4_read_scope(p_school,p_period,p_class);
 IF NOT schoolnet_private.s4g4_student_current(p_school,p_class,yr,p_student) THEN RAISE EXCEPTION 'S4G4B_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 SELECT d.id INTO mandate FROM schoolnet_private.school_class_principal_mandates d
 WHERE d.school_id=p_school AND d.class_id=p_class AND d.school_year_id=yr AND schoolnet_private.s4g1_principal_effective(d.id);
 IF NOT FOUND THEN RAISE EXCEPTION 'S4G4B_PRINCIPAL_REQUIRED' USING ERRCODE='42501'; END IF;
 dossier:=schoolnet_private.s4g4_coordination_preview(p_school,p_period,p_class,p_student);
 IF dossier->>'projection' IS DISTINCT FROM 'schoolnet_v2_pedagogical_draft_v1'
 OR dossier->>'state' IS DISTINCT FROM 'ready'
 OR dossier->'previewOnly' IS DISTINCT FROM 'true'::jsonb
 OR dossier->>'schoolId' IS DISTINCT FROM p_school::text
 OR dossier->>'schoolYearId' IS DISTINCT FROM yr::text
 OR dossier->>'classId' IS DISTINCT FROM p_class::text
 OR dossier->>'periodId' IS DISTINCT FROM p_period::text
 OR dossier->>'studentId' IS DISTINCT FROM p_student::text
 OR jsonb_typeof(dossier->'averageOn20') IS DISTINCT FROM 'number'
 OR jsonb_typeof(dossier->'subjects') IS DISTINCT FROM 'array'
 OR jsonb_typeof(dossier->'comments') IS DISTINCT FROM 'array'
 OR COALESCE((dossier->>'expectedSubjects')::integer,0)<1
 OR dossier->>'readySubjects' IS DISTINCT FROM dossier->>'expectedSubjects'
 OR jsonb_array_length(dossier->'subjects')<>(dossier->>'expectedSubjects')::integer
 THEN RAISE EXCEPTION 'S4G4B_INCOMPLETE_RESULTS' USING ERRCODE='42501'; END IF;
 IF EXISTS(SELECT 1 FROM jsonb_array_elements(dossier->'subjects') s
  WHERE NOT EXISTS(SELECT 1 FROM jsonb_array_elements(dossier->'comments') x
   WHERE x->>'subjectId'=s->>'subjectId' AND char_length(btrim(x->>'body')) BETWEEN 1 AND 1000))
 OR (SELECT count(*) FROM jsonb_array_elements(dossier->'comments') x
 WHERE x->'subjectId'='null'::jsonb AND char_length(btrim(x->>'body')) BETWEEN 1 AND 1000)<>1
 THEN RAISE EXCEPTION 'S4G4B_APPRECIATIONS_REQUIRED' USING ERRCODE='42501'; END IF;
 RETURN (dossier-'canEditGeneral')||jsonb_build_object('principalMandateId',mandate,'sourceEvidenceDigest',schoolnet_private.s4g4b_evidence_digest(p_school,p_period,p_class,p_student));

END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_live_source(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Derived from 20261201155247_schoolnet_v8_s4g6a_hosted_pedagogical_pilot.sql / s4g4b_current_snapshot; calculations unchanged.
CREATE FUNCTION schoolnet_private.r25_ped_current_snapshot(c schoolnet_private.school_bulletin_v2_cases)
RETURNS schoolnet_private.school_bulletin_v2_snapshots
LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE s schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'S4G4B2_DENIED' USING ERRCODE='42501'; END IF;
 PERFORM schoolnet_private.r25_ped_scope(c.school_id,c.period_id,c.class_id,c.student_id);
 PERFORM schoolnet_private.s4g4_read_scope(c.school_id,c.period_id,c.class_id);
 SELECT x.* INTO s FROM schoolnet_private.school_bulletin_v2_snapshots x
 JOIN schoolnet_private.school_bulletin_v2_policy_versions p ON p.id=x.policy_id AND p.school_id=x.school_id
 WHERE x.id=c.snapshot_id AND x.school_id=c.school_id AND x.school_year_id=c.school_year_id AND x.class_id=c.class_id
 AND x.period_id=c.period_id AND x.student_id=c.student_id AND x.document_revision=c.document_revision
 AND p.school_year_id=c.school_year_id AND p.class_id=c.class_id AND p.period_id=c.period_id AND p.status='approved'
 AND p.required_fields='["subject_appreciations","general_appreciation"]'::jsonb
 AND x.source_projection->>'projection'='schoolnet_v2_pedagogical_draft_v1'
 AND x.source_digest=encode(sha256(convert_to(x.source_projection::text,'UTF8')),'hex');
 IF NOT FOUND THEN RAISE EXCEPTION 'S4G4B2_POLICY_OR_SNAPSHOT_INVALID' USING ERRCODE='42501'; END IF;
 RETURN s;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_current_snapshot(schoolnet_private.school_bulletin_v2_cases) FROM PUBLIC,anon,authenticated,service_role;

-- Derived from 20261204141446_schoolnet_v8_s4g6b21_hosted_ranking_preview.sql / s4g6b21_ranking_preview; calculations unchanged.
CREATE FUNCTION schoolnet_private.r25_ped_ranking(p_school uuid,p_period uuid,p_class uuid,p_student uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE yr uuid; n integer; distinct_n integer; roster jsonb; rows jsonb; context jsonb; blocked jsonb;
BEGIN
 PERFORM schoolnet_private.r25_ped_scope(p_school,p_period,p_class,p_student);
 yr:=schoolnet_private.s4g4_read_scope(p_school,p_period,p_class);
 context:=jsonb_build_object('schoolId',p_school,'schoolYearId',yr,'classId',p_class,'periodId',p_period,
 'studentId',p_student,'previewOnly',true,'rule','COMPETITION_ROUNDED_2_V1');
 SELECT count(*),count(DISTINCT a.student_id) INTO n,distinct_n FROM public.schoolnet_school_student_class_assignments a
 WHERE a.school_id=p_school AND a.class_id=p_class AND a.school_year_id=yr AND a.status='active' AND a.revoked_at IS NULL;
 IF n>250 THEN RAISE EXCEPTION 'S4G6B21_COHORT_LIMIT' USING ERRCODE='54000';END IF;
 blocked:=jsonb_build_object('state','cohort_review','studentCount',distinct_n,'readyCount',NULL,'rank',NULL,'tied',NULL,
 'classAverage',NULL,'classMin',NULL,'classMax',NULL,'subjects','[]'::jsonb);
 roster:=schoolnet_private.s4g4_roster(p_school,p_period,p_class)->'students';
 IF n=0 OR n<>distinct_n OR jsonb_array_length(roster)<>n OR EXISTS(
 SELECT 1 FROM jsonb_array_elements(roster) x WHERE
 NOT schoolnet_private.s4g4_student_current(p_school,p_class,yr,(x->>'studentId')::uuid)
 OR EXISTS(SELECT 1 FROM public.schoolnet_school_student_class_assignments h WHERE h.student_id=(x->>'studentId')::uuid
 AND h.school_year_id=yr AND (h.school_id<>p_school OR h.class_id<>p_class))
 ) THEN RETURN context||blocked;END IF;
 BEGIN
  SELECT jsonb_agg(schoolnet_private.s4g4_student_projection(p_school,p_period,p_class,(x->>'studentId')::uuid)
    ORDER BY x->>'studentId') INTO rows FROM jsonb_array_elements(roster) x;
 EXCEPTION WHEN insufficient_privilege THEN
  IF SQLERRM='S4D3B_CURRICULUM_NOT_APPROVED' OR SQLERRM='S4D3B_INACTIVE_EXPECTED_SUBJECT'
  THEN RETURN context||(blocked||jsonb_build_object('state','not_configured'));END IF;
  RAISE;
 END;
 RETURN context||schoolnet_private.s4g6b21_rank(rows,p_student);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_ranking(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Derived from 20261204142814_schoolnet_v8_s4g6b22_subject_visa.sql / s4g6b22_source; calculations unchanged.
CREATE FUNCTION schoolnet_private.r25_ped_subject_source(p_school uuid,p_period uuid,p_class uuid,p_student uuid,p_subject uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE yr uuid; curriculum uuid; curriculum_stamp timestamptz; subject_name text;
 names jsonb; n integer; n_valid integer; a_id uuid; teacher_id uuid; teacher_name text; authority text;
 expected jsonb; evaluations jsonb; avg_result jsonb; draft schoolnet_private.school_bulletin_pedagogical_draft_events%ROWTYPE;
 enrol jsonb; base jsonb; digest text;
BEGIN
 PERFORM schoolnet_private.r25_ped_scope(p_school,p_period,p_class,p_student);
 IF NOT schoolnet_private.r25_ped_subject_allowed(p_school,p_period,p_class,p_student,p_subject) THEN RAISE EXCEPTION 'S4G6B22_SUBJECT_DENIED' USING ERRCODE='42501';END IF;
 SELECT gp.school_year_id INTO STRICT yr FROM schoolnet_private.school_grading_periods gp WHERE gp.id=p_period AND gp.school_id=p_school;
 SELECT cu.id,cu.updated_at,s.name INTO curriculum,curriculum_stamp,subject_name
 FROM schoolnet_private.school_official_curricula cu
 JOIN schoolnet_private.school_official_curriculum_subjects cs ON cs.curriculum_id=cu.id AND cs.subject_id=p_subject
 JOIN public.academic_subjects s ON s.id=cs.subject_id AND s.is_active AND (s.school_id IS NULL OR s.school_id=p_school)
 WHERE cu.school_id=p_school AND cu.school_year_id=yr AND cu.class_id=p_class AND cu.period_id=p_period AND cu.status='approved';
 IF curriculum IS NULL THEN RAISE EXCEPTION 'S4G6B22_CURRICULUM_REQUIRED' USING ERRCODE='42501';END IF;
 SELECT count(*) INTO n FROM public.schoolnet_school_teacher_subject_assignments a
 WHERE a.school_id=p_school AND a.class_id=p_class AND a.school_year_id=yr AND a.subject_id=p_subject AND a.status='active' AND a.revoked_at IS NULL;
 IF n>20 THEN RAISE EXCEPTION 'S4G6B22_ASSIGNMENT_LIMIT' USING ERRCODE='54000';END IF;
 SELECT count(*),COALESCE(jsonb_agg(q.name ORDER BY q.name,q.id),'[]'::jsonb)
 INTO n_valid,names FROM (
  SELECT a.id,NULLIF(btrim(p.full_name),'') AS name
  FROM public.schoolnet_school_teacher_subject_assignments a
  JOIN public.schoolnet_school_memberships m ON m.school_id=a.school_id AND m.user_id=a.teacher_id AND m.member_role='teacher' AND m.status='active' AND m.revoked_at IS NULL
  JOIN public.profiles p ON p.id=a.teacher_id AND p.role::text='teacher'
  WHERE a.school_id=p_school AND a.class_id=p_class AND a.school_year_id=yr AND a.subject_id=p_subject AND a.status='active' AND a.revoked_at IS NULL
  AND char_length(btrim(p.full_name)) BETWEEN 1 AND 500
 ) q;
 base:=jsonb_build_object('subjectId',p_subject,'subjectName',subject_name,'teachers',names,'averageOn20',NULL,'coefficient',NULL,
 'appreciation',NULL,'draftId',NULL,'teacherId',NULL,'assignmentId',NULL,'authorityStamp',NULL,'digest',NULL);
 IF n=0 THEN RETURN base||jsonb_build_object('state','unassigned');END IF;
 IF n<>1 OR n_valid<>1 THEN RETURN base||jsonb_build_object('state','assignment_review');END IF;
 SELECT a.id,a.teacher_id,btrim(p.full_name),
 md5(a.id::text||':'||extract(epoch from a.assigned_at)::text||':'||m.id::text||':'||extract(epoch from m.assigned_at)::text)
 INTO STRICT a_id,teacher_id,teacher_name,authority
 FROM public.schoolnet_school_teacher_subject_assignments a
 JOIN public.schoolnet_school_memberships m ON m.school_id=a.school_id AND m.user_id=a.teacher_id AND m.member_role='teacher' AND m.status='active' AND m.revoked_at IS NULL
 JOIN public.profiles p ON p.id=a.teacher_id AND p.role::text='teacher'
 WHERE a.school_id=p_school AND a.class_id=p_class AND a.school_year_id=yr AND a.subject_id=p_subject AND a.status='active' AND a.revoked_at IS NULL;
 -- Current enrollment version also belongs to the signature evidence.
 SELECT jsonb_build_object('assignment',a.id,'assignedAt',a.assigned_at,'membership',m.id,'membershipAt',m.assigned_at)
 INTO STRICT enrol FROM public.schoolnet_school_student_class_assignments a
 JOIN public.schoolnet_school_memberships m ON m.school_id=a.school_id AND m.user_id=a.student_id AND m.member_role='student' AND m.status='active' AND m.revoked_at IS NULL
 WHERE a.school_id=p_school AND a.class_id=p_class AND a.school_year_id=yr AND a.student_id=p_student AND a.status='active' AND a.revoked_at IS NULL;
 SELECT jsonb_build_array(jsonb_build_object('subjectId',p_subject,'coefficient',co.coefficient,'participation','required','coefficientUpdatedAt',co.updated_at))
 INTO expected FROM (SELECT 1) anchor LEFT JOIN schoolnet_private.school_period_subject_coefficients co ON co.period_id=p_period AND co.class_id=p_class AND co.subject_id=p_subject;
 WITH eligible AS (
 SELECT DISTINCT a.id AS assessment_id,cl.subject_id,setting.coefficient,a.max_score,
 a.updated_at AS assessment_updated,setting.updated_at AS setting_updated,al.id AS assessment_link,al.linked_at AS assessment_link_at,
 cl.id AS course_link,cl.linked_at AS course_link_at
 FROM schoolnet_private.school_official_assessment_coefficients setting
 JOIN public.assessments a ON a.id=setting.assessment_id AND a.status::text IN ('published','closed')
 JOIN schoolnet_private.school_assessment_links al ON al.assessment_id=a.id AND al.status='active' AND al.revoked_at IS NULL
 JOIN schoolnet_private.school_course_links cl ON cl.id=al.school_course_link_id AND cl.course_id=a.course_id AND cl.school_id=p_school
 AND cl.school_year_id=yr AND cl.class_id=p_class AND cl.subject_id=p_subject AND cl.status='active' AND cl.revoked_at IS NULL AND cl.teacher_id=a.created_by
 JOIN public.courses course ON course.id=cl.course_id AND course.created_by=cl.teacher_id AND course.status::text='active'
 JOIN public.schoolnet_school_teacher_subject_assignments ta ON ta.id=cl.teacher_assignment_id AND ta.school_id=cl.school_id
 AND ta.school_year_id=cl.school_year_id AND ta.class_id=cl.class_id AND ta.subject_id=cl.subject_id AND ta.teacher_id=cl.teacher_id AND ta.status='active' AND ta.revoked_at IS NULL
 JOIN public.schoolnet_school_memberships tm ON tm.school_id=p_school AND tm.user_id=cl.teacher_id AND tm.member_role='teacher' AND tm.status='active' AND tm.revoked_at IS NULL
 JOIN public.profiles t ON t.id=cl.teacher_id AND t.role::text='teacher'
 JOIN schoolnet_private.school_official_curriculum_subjects cs ON cs.curriculum_id=curriculum AND cs.subject_id=cl.subject_id
 WHERE setting.period_id=p_period AND setting.include_in_average=true
 ), evaluated AS (
 SELECT e.*,sub.id AS submission_id,sub.updated_at AS submission_updated,sub.status::text='published' AND sub.published_at IS NOT NULL
 AND sub.score IS NOT NULL AND e.max_score>0 AND sub.score>=0 AND sub.score<=e.max_score AS valid,sub.score,sub.published_at
 FROM eligible e LEFT JOIN public.assessment_submissions sub ON sub.assessment_id=e.assessment_id AND sub.student_id=p_student
 )
 SELECT COALESCE(jsonb_agg(jsonb_build_object('assessmentId',e.assessment_id,'subjectId',e.subject_id,'coefficient',e.coefficient,
 'includeInAverage',true,'status',CASE WHEN e.valid THEN 'published' ELSE 'unpublished' END,
 'score',CASE WHEN e.valid THEN e.score ELSE NULL END,'maxScore',CASE WHEN e.max_score>0 THEN e.max_score ELSE NULL END,
 'publishedAt',CASE WHEN e.valid THEN e.published_at ELSE NULL END,
 'submissionId',e.submission_id,'submissionUpdatedAt',e.submission_updated,'assessmentUpdatedAt',e.assessment_updated,
 'settingUpdatedAt',e.setting_updated,'assessmentLink',e.assessment_link,'assessmentLinkAt',e.assessment_link_at,
 'courseLink',e.course_link,'courseLinkAt',e.course_link_at) ORDER BY e.assessment_id,e.assessment_link,e.course_link,e.submission_id),'[]'::jsonb)
 INTO evaluations FROM evaluated e;
 IF jsonb_array_length(evaluations)>500 THEN RAISE EXCEPTION 'S4G6B22_EVALUATION_LIMIT' USING ERRCODE='54000';END IF;
 avg_result:=schoolnet_private.compute_official_general_average_preview(expected,evaluations,true,'active');
 SELECT * INTO draft FROM schoolnet_private.school_bulletin_pedagogical_draft_events d
 WHERE d.school_id=p_school AND d.school_year_id=yr AND d.class_id=p_class AND d.period_id=p_period AND d.student_id=p_student
 AND d.subject_id=p_subject AND d.actor_id=teacher_id AND d.teacher_assignment_id=a_id AND d.authority_stamp=authority
 ORDER BY d.created_at DESC,d.id DESC LIMIT 1;
 base:=base||jsonb_build_object('teacherId',teacher_id,'assignmentId',a_id,'authorityStamp',authority,
 'averageOn20',avg_result->'subjects'->0->'averageOn20','coefficient',expected->0->'coefficient',
 'appreciation',draft.body,'draftId',draft.id);
 IF avg_result->>'state'<>'ready' THEN RETURN base||jsonb_build_object('state','results_incomplete');END IF;
 IF draft.id IS NULL OR char_length(btrim(draft.body)) NOT BETWEEN 1 AND 1000 THEN RETURN base||jsonb_build_object('state','appreciation_missing');END IF;
 digest:=encode(sha256(convert_to(jsonb_build_object('rule','PILOT_SUBJECT_VISA_V1','school',p_school,'year',yr,'class',p_class,'period',p_period,
 'student',p_student,'enrollment',enrol,'subject',p_subject,'subjectName',subject_name,'teacher',teacher_id,'teacherName',teacher_name,
 'assignment',a_id,'authority',authority,'curriculum',curriculum,'curriculumUpdatedAt',curriculum_stamp,'expected',expected,
 'evaluations',evaluations,'draft',draft.id,'appreciation',draft.body,'average',avg_result->'subjects'->0->'averageOn20')::text,'UTF8')),'hex');
 RETURN base||jsonb_build_object('state','ready','digest',digest);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_subject_source(uuid,uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Derived from 20261204142814_schoolnet_v8_s4g6b22_subject_visa.sql / s4g6b22_read; calculations unchanged.
CREATE FUNCTION schoolnet_private.r25_ped_subject_read(p_school uuid,p_period uuid,p_class uuid,p_student uuid,p_subject uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE yr uuid; source jsonb; sub uuid; rows jsonb:='[]'; status text; last_event schoolnet_private.school_bulletin_v2_subject_visa_events%ROWTYPE; own boolean:=p_subject IS NOT NULL;
BEGIN
 PERFORM schoolnet_private.r25_ped_scope(p_school,p_period,p_class,p_student);
 IF own THEN
  SELECT a.yr INTO STRICT yr FROM schoolnet_private.s4g4_draft_authority(p_school,p_period,p_class,p_student,p_subject) a;
 ELSE yr:=schoolnet_private.s4g4_read_scope(p_school,p_period,p_class);END IF;
 FOR sub IN SELECT cs.subject_id FROM schoolnet_private.school_official_curricula cu JOIN schoolnet_private.school_official_curriculum_subjects cs ON cs.curriculum_id=cu.id
 WHERE cu.school_id=p_school AND cu.school_year_id=yr AND cu.class_id=p_class AND cu.period_id=p_period AND cu.status='approved'
 AND (NOT own OR cs.subject_id=p_subject) ORDER BY cs.subject_id
 LOOP
  source:=schoolnet_private.r25_ped_subject_source(p_school,p_period,p_class,p_student,sub);
  SELECT * INTO last_event FROM schoolnet_private.school_bulletin_v2_subject_visa_events e
  WHERE e.school_id=p_school AND e.school_year_id=yr AND e.class_id=p_class AND e.period_id=p_period AND e.student_id=p_student AND e.subject_id=sub
  ORDER BY e.sequence_no DESC LIMIT 1;
  status:=CASE WHEN last_event.id IS NULL THEN 'pending' WHEN last_event.action='revoked' THEN 'revoked'
   WHEN source->>'state'='ready' AND last_event.source_digest=source->>'digest' AND last_event.teacher_id::text=source->>'teacherId' THEN 'valid' ELSE 'stale' END;
  rows:=rows||jsonb_build_array(jsonb_build_object('subjectId',sub,'subjectName',source->'subjectName','teachers',source->'teachers',
   'state',source->'state','visaState',status,'visaAt',CASE WHEN status='valid' THEN last_event.created_at ELSE NULL END,
   'averageOn20',source->'averageOn20','coefficient',source->'coefficient','appreciation',CASE WHEN own THEN source->'appreciation' ELSE 'null'::jsonb END,
   'expectedDigest',CASE WHEN own AND source->>'teacherId'=auth.uid()::text THEN source->'digest' ELSE 'null'::jsonb END,
   'lastEventId',CASE WHEN own AND source->>'teacherId'=auth.uid()::text THEN last_event.id ELSE NULL END,
   'canSign',COALESCE(own AND source->>'teacherId'=auth.uid()::text AND source->>'state'='ready' AND status<>'valid',false),
   'canRevoke',COALESCE(own AND source->>'teacherId'=auth.uid()::text AND status='valid',false)));
 END LOOP;
 IF jsonb_array_length(rows) NOT BETWEEN 1 AND 2 OR (own AND jsonb_array_length(rows)<>1) THEN RAISE EXCEPTION 'S4G6B22_SCOPE' USING ERRCODE='42501';END IF;
 RETURN jsonb_build_object('schoolId',p_school,'schoolYearId',yr,'classId',p_class,'periodId',p_period,'studentId',p_student,
 'subjectId',p_subject,'previewOnly',true,'subjects',rows);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_subject_read(uuid,uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Derived from 20261204154224_schoolnet_v8_s4g6b24_identity_attendance.sql / s4g6b24_read; calculations unchanged.
CREATE FUNCTION schoolnet_private.r25_ped_identity_read(p_school uuid,p_period uuid,p_class uuid,p_student uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE yr uuid; actor uuid:=auth.uid(); claims jsonb:=auth.jwt(); identity_data jsonb; attendance_data jsonb; start_day date; end_day date; as_of date; e schoolnet_private.school_student_identity_events%ROWTYPE; can_edit boolean;
BEGIN
 PERFORM schoolnet_private.r25_ped_scope(p_school,p_period,p_class,p_student);
 yr:=schoolnet_private.s4g4_read_scope(p_school,p_period,p_class);
 IF ((schoolnet_private.s4g1_is_class_principal(p_school,p_class,yr) AND schoolnet_private.r25_ped_has_grant(p_school,actor,'submit'))
 OR (public.get_my_role()::text='school_admin' AND schoolnet_private.r25_ped_has_grant(p_school,actor,'decide'))) IS NOT TRUE
 OR claims->>'sub' IS DISTINCT FROM actor::text OR claims->>'role' IS DISTINCT FROM 'authenticated'
 OR NOT (CASE WHEN COALESCE(claims->>'exp','') ~ '^[0-9]{1,12}$' THEN (claims->>'exp')::bigint>extract(epoch FROM now()) ELSE false END)
 OR NOT EXISTS(SELECT 1 FROM auth.sessions s JOIN auth.users u ON u.id=s.user_id WHERE s.id::text=claims->>'session_id' AND s.user_id=actor
 AND (s.not_after IS NULL OR s.not_after>now()) AND (u.banned_until IS NULL OR u.banned_until<now()) AND u.deleted_at IS NULL)
 THEN RAISE EXCEPTION 'S4G6B24_DENIED' USING ERRCODE='42501';END IF;
 SELECT g.starts_on,g.ends_on INTO STRICT start_day,end_day FROM schoolnet_private.school_grading_periods g WHERE g.id=p_period AND g.school_id=p_school AND g.school_year_id=yr;
 as_of:=least(current_date,end_day);
 can_edit:=COALESCE(actor IS NOT NULL AND public.get_my_role()::text='school_admin' AND schoolnet_private.r25_ped_has_grant(p_school,actor,'decide'),false);
 SELECT * INTO e FROM schoolnet_private.school_student_identity_events x WHERE x.school_id=p_school AND x.school_year_id=yr AND x.student_id=p_student ORDER BY x.sequence_no DESC LIMIT 1;
 SELECT jsonb_build_object('fullName',NULLIF(btrim(pr.full_name),''),'schoolName',sc.name,'className',c.name,'schoolYearName',y.name,'periodName',g.name,
 'declaredGender',NULLIF(btrim(pr.gender),''),
 'photoState',CASE WHEN e.photo_bytes IS NOT NULL THEN 'recorded' WHEN NULLIF(btrim(pr.avatar_url),'') IS NULL THEN 'not_provided' ELSE 'verification_required' END,
 'photoSha256',CASE WHEN e.photo_bytes IS NOT NULL THEN encode(sha256(e.photo_bytes),'hex') END,
 'internalEnrollmentNumber',(SELECT CASE WHEN count(*)=1 THEN min(NULLIF(btrim(enr.enrollment_number),'')) END FROM public.student_enrollments enr
 WHERE enr.student_id=p_student AND enr.class_id=p_class AND enr.school_year_id=yr AND enr.status::text='active'),
 'nationalMatricule',e.national_matricule,'birthDate',e.birth_date,'birthPlace',e.birth_place,'repeatingStatus',e.repeating_status,
 'officialName',e.official_name,'schoolGender',e.school_gender,'recordId',e.id,'recordVersion',COALESCE(e.sequence_no,0),'recordedAt',e.created_at,
 'sourceReference',CASE WHEN can_edit THEN e.source_reference END,'canEdit',can_edit AND COALESCE(e.sequence_no,0)<100)
 INTO STRICT identity_data FROM public.profiles pr JOIN public.classes c ON c.id=p_class AND c.school_id=p_school AND c.school_year_id=yr
 JOIN public.schoolnet_schools sc ON sc.id=p_school JOIN public.school_years y ON y.id=yr
 JOIN schoolnet_private.school_grading_periods g ON g.id=p_period AND g.school_id=p_school AND g.school_year_id=yr WHERE pr.id=p_student;
 WITH session_rows AS (
 SELECT s.id,s.session_date,s.starts_at,s.ends_at,s.status::text AS session_status,
 EXISTS(SELECT 1 FROM schoolnet_private.school_course_links l WHERE l.course_id=s.course_id AND l.school_id=p_school
 AND l.class_id=p_class AND l.school_year_id=yr AND l.teacher_id=s.teacher_id AND l.linked_at<=s.created_at
 AND (l.revoked_at IS NULL OR l.revoked_at>s.created_at))
 AND EXISTS(SELECT 1 FROM public.schoolnet_school_student_class_assignments x WHERE x.school_id=p_school AND x.school_year_id=yr AND x.class_id=p_class AND x.student_id=p_student AND x.assigned_at::date<=s.session_date AND x.assigned_at<=s.created_at AND (x.revoked_at IS NULL OR x.revoked_at>s.created_at))
 AND EXISTS(SELECT 1 FROM public.schoolnet_school_memberships m WHERE m.school_id=p_school AND m.user_id=p_student AND m.member_role='student' AND m.assigned_at::date<=s.session_date AND m.assigned_at<=s.created_at AND (m.revoked_at IS NULL OR m.revoked_at>s.created_at)) AS linked,
 r.status::text AS mark,r.minutes_late,j.status::text AS justification
 FROM public.attendance_sessions s LEFT JOIN public.attendance_records r ON r.session_id=s.id AND r.student_id=p_student
 LEFT JOIN public.attendance_justifications j ON j.attendance_record_id=r.id
 WHERE s.class_id=p_class AND s.session_date BETWEEN start_day AND as_of
 )
, marked AS (
 SELECT *, floor(extract(epoch FROM (ends_at-starts_at))/60)::integer AS duration_minutes
 FROM session_rows
 WHERE session_status='closed' AND linked AND starts_at IS NOT NULL AND ends_at>starts_at
), valid AS (
 SELECT * FROM marked WHERE duration_minutes>0 AND mark IN ('present','absent','late')
 AND (mark<>'late' OR (minutes_late>0 AND minutes_late<=duration_minutes))
), totals AS (
 SELECT count(*) FILTER (WHERE session_status='closed') AS closed_count,
 count(*) FILTER (WHERE session_status IN ('open','draft')) AS unfinished_count,
 count(*) FILTER (WHERE session_status='cancelled') AS cancelled_count,
 count(*) FILTER (WHERE session_status<>'cancelled' AND NOT linked) AS unlinked_count
 FROM session_rows
), measured AS (
 SELECT count(*) AS observed_count,
 count(*) FILTER (WHERE mark='present') AS present_count,
 count(*) FILTER (WHERE mark='absent' AND justification='approved') AS justified_count,
 count(*) FILTER (WHERE mark='absent' AND justification='pending') AS pending_count,
 count(*) FILTER (WHERE mark='absent' AND (justification IS NULL OR justification='rejected')) AS unjustified_count,
 count(*) FILTER (WHERE mark='late') AS late_count,
 count(*) FILTER (WHERE mark='late' AND justification='pending') AS pending_late_count,
 COALESCE(sum(duration_minutes) FILTER (WHERE mark='absent' AND justification='approved'),0) AS justified_minutes,
 COALESCE(sum(duration_minutes) FILTER (WHERE mark='absent' AND (justification IS NULL OR justification='rejected')),0) AS unjustified_minutes,
 COALESCE(sum(duration_minutes) FILTER (WHERE mark='absent' AND justification='pending'),0) AS pending_minutes,
 COALESCE(sum(minutes_late) FILTER (WHERE mark='late'),0) AS late_minutes
 FROM valid
), overlap_check AS (
 SELECT EXISTS(SELECT 1 FROM valid a JOIN valid b ON a.id<b.id AND a.session_date=b.session_date
 AND a.starts_at<b.ends_at AND b.starts_at<a.ends_at) AS overlapping
)
SELECT jsonb_build_object(
 'state',CASE WHEN closed_count+unfinished_count=0 THEN 'no_sessions'
 WHEN observed_count<>closed_count OR unfinished_count>0 OR unlinked_count>0 OR pending_count+pending_late_count>0 OR overlapping THEN 'partial'
 ELSE 'observed' END,
 'closedSessions',closed_count,'unfinishedSessions',unfinished_count,'cancelledSessions',cancelled_count,
 'observedSessions',observed_count,'unusableClosedSessions',closed_count-observed_count,'unlinkedSessions',unlinked_count,'overlap',overlapping,
 'present',CASE WHEN observed_count>0 THEN present_count END,
 'justifiedAbsences',CASE WHEN observed_count>0 THEN justified_count END,
 'unjustifiedAbsences',CASE WHEN observed_count>0 THEN unjustified_count END,
 'pendingAbsences',CASE WHEN observed_count>0 THEN pending_count END,
 'late',CASE WHEN observed_count>0 THEN late_count END,
 'pendingLateJustifications',CASE WHEN observed_count>0 THEN pending_late_count END,
 'justifiedMinutes',CASE WHEN observed_count>0 AND NOT overlapping THEN justified_minutes END,
 'unjustifiedMinutes',CASE WHEN observed_count>0 AND NOT overlapping THEN unjustified_minutes END,
 'pendingMinutes',CASE WHEN observed_count>0 AND NOT overlapping THEN pending_minutes END,
 'lateMinutes',CASE WHEN observed_count>0 AND NOT overlapping THEN late_minutes END
) INTO attendance_data FROM totals CROSS JOIN measured CROSS JOIN overlap_check;
 RETURN jsonb_build_object('schoolId',p_school,'schoolYearId',yr,'classId',p_class,'periodId',p_period,'studentId',p_student,
 'previewOnly',true,'rule','OBSERVED_SESSIONS_V1','asOf',as_of,'identity',identity_data,'attendance',attendance_data);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_identity_read(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Derived from 20261207075505_schoolnet_v8_s4g6b25_professional_pdf.sql / s4g6b23_source; calculations unchanged.
CREATE FUNCTION schoolnet_private.r25_ped_council_source(p_school uuid,p_period uuid,p_class uuid,p_student uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE yr uuid; dossier jsonb; ranking jsonb; visas jsonb; evidence jsonb; mandate uuid; ia jsonb; identity_proof jsonb;
BEGIN
 PERFORM schoolnet_private.r25_ped_scope(p_school,p_period,p_class,p_student);
 yr:=schoolnet_private.s4g4_read_scope(p_school,p_period,p_class);
 BEGIN
  dossier:=schoolnet_private.r25_ped_live_source(p_school,p_period,p_class,p_student);
 EXCEPTION WHEN insufficient_privilege THEN
  IF SQLERRM NOT IN ('S4G4B_PRINCIPAL_REQUIRED','S4G4B_INCOMPLETE_RESULTS','S4G4B_APPRECIATIONS_REQUIRED','S4D3B_CURRICULUM_NOT_APPROVED','S4D3B_INACTIVE_EXPECTED_SUBJECT') THEN RAISE;END IF;
  RETURN jsonb_build_object('state','dossier_incomplete','digest',NULL,'mandateId',NULL);
 END;
 ranking:=schoolnet_private.r25_ped_ranking(p_school,p_period,p_class,p_student);
 IF ranking->>'state' IS DISTINCT FROM 'ready' THEN RETURN jsonb_build_object('state','ranking_pending','digest',NULL,'mandateId',NULL);END IF;
 visas:=schoolnet_private.r25_ped_subject_read(p_school,p_period,p_class,p_student,NULL);
 IF jsonb_array_length(visas->'subjects')<>jsonb_array_length(dossier->'subjects')
 OR EXISTS(SELECT 1 FROM jsonb_array_elements(visas->'subjects') v WHERE v->>'visaState' IS DISTINCT FROM 'valid')
 OR EXISTS(SELECT 1 FROM jsonb_array_elements(dossier->'subjects') s WHERE NOT EXISTS(SELECT 1 FROM jsonb_array_elements(visas->'subjects') v WHERE v->>'subjectId'=s->>'subjectId'))
 THEN RETURN jsonb_build_object('state','subject_visas_pending','digest',NULL,'mandateId',NULL);END IF;
 SELECT jsonb_agg(jsonb_build_object('id',x.id,'subject',x.subject_id,'digest',x.source_digest,'teacher',x.teacher_id) ORDER BY x.subject_id)
 INTO evidence FROM (
  SELECT DISTINCT ON (e.subject_id) e.* FROM schoolnet_private.school_bulletin_v2_subject_visa_events e
  WHERE e.school_id=p_school AND e.school_year_id=yr AND e.class_id=p_class AND e.period_id=p_period AND e.student_id=p_student
  AND EXISTS(SELECT 1 FROM jsonb_array_elements(dossier->'subjects') s WHERE s->>'subjectId'=e.subject_id::text)
  ORDER BY e.subject_id,e.sequence_no DESC
 ) x WHERE x.action='signed';
 IF evidence IS NULL OR jsonb_array_length(evidence)<>jsonb_array_length(dossier->'subjects')
 THEN RETURN jsonb_build_object('state','subject_visas_pending','digest',NULL,'mandateId',NULL);END IF;
 ia:=schoolnet_private.r25_ped_identity_read(p_school,p_period,p_class,p_student);
 identity_proof:=jsonb_build_object('recordId',ia->'identity'->'recordId','photoSha256',ia->'identity'->'photoSha256');
 mandate:=(dossier->>'principalMandateId')::uuid;
 RETURN jsonb_build_object('state','ready','mandateId',mandate,'digest',
 encode(sha256(convert_to(jsonb_build_object('rule','PILOT_COUNCIL_V2','dossier',dossier,'ranking',ranking,'subjectVisas',evidence,'identity',identity_proof,'attendance',ia->'attendance','attendanceEvidence',schoolnet_private.s4g6b25_attendance_evidence(p_school,yr,p_period,p_class,p_student))::text,'UTF8')),'hex'));
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_council_source(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Derived from 20261204143502_schoolnet_v8_s4g6b23_council_decisions.sql / s4g6b23_read; calculations unchanged.
CREATE FUNCTION schoolnet_private.r25_ped_council_read(p_school uuid,p_period uuid,p_class uuid,p_student uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE yr uuid; src jsonb; e schoolnet_private.school_bulletin_v2_council_events%ROWTYPE;
 principal boolean; admin boolean; state text; ready boolean; history jsonb;
BEGIN
 PERFORM schoolnet_private.r25_ped_scope(p_school,p_period,p_class,p_student);
 yr:=schoolnet_private.s4g4_read_scope(p_school,p_period,p_class);
 principal:=schoolnet_private.s4g1_is_class_principal(p_school,p_class,yr) AND schoolnet_private.r25_ped_has_grant(p_school,auth.uid(),'submit');
 admin:=public.get_my_role()::text='school_admin' AND schoolnet_private.r25_ped_has_grant(p_school,auth.uid(),'decide');
 src:=schoolnet_private.r25_ped_council_source(p_school,p_period,p_class,p_student);
 ready:=src->>'state'='ready';
 SELECT * INTO e FROM schoolnet_private.school_bulletin_v2_council_events x WHERE x.school_id=p_school AND x.school_year_id=yr AND x.class_id=p_class AND x.period_id=p_period AND x.student_id=p_student
 ORDER BY x.sequence_no DESC LIMIT 1;
 state:=CASE WHEN e.id IS NULL THEN 'none' WHEN e.action='returned' THEN 'returned'
 WHEN NOT ready OR e.source_digest IS DISTINCT FROM src->>'digest' THEN 'stale' ELSE e.action END;
 SELECT COALESCE(jsonb_agg(jsonb_build_object('eventId',x.id,'sequence',x.sequence_no,'action',x.action,'actorName',x.actor_name,'createdAt',x.created_at,'reason',x.reason) ORDER BY x.sequence_no),'[]'::jsonb)
 INTO history FROM schoolnet_private.school_bulletin_v2_council_events x WHERE x.school_id=p_school AND x.school_year_id=yr AND x.class_id=p_class AND x.period_id=p_period AND x.student_id=p_student;
 RETURN jsonb_build_object('schoolId',p_school,'schoolYearId',yr,'classId',p_class,'periodId',p_period,'studentId',p_student,
 'previewOnly',true,'sourceState',src->>'state','state',state,'expectedDigest',CASE WHEN ready THEN src->>'digest' ELSE NULL END,
 'canPropose',COALESCE(principal AND ready AND state IN ('none','returned') AND COALESCE(e.sequence_no,0)<100,false),
 'canConfirm',COALESCE(admin AND state='proposed' AND e.actor_id<>auth.uid() AND e.sequence_no<100,false),
 'canReturn',COALESCE(admin AND state IN ('proposed','confirmed','stale') AND e.sequence_no<100,false),
 'eventId',e.id,'decision',CASE WHEN e.id IS NOT NULL THEN jsonb_build_object('councilDate',e.council_date,'reference',e.reference,'appreciation',e.appreciation,
 'distinction',e.distinction,'workSanction',e.work_sanction,'attendanceSanction',e.attendance_sanction) ELSE NULL END,'history',history);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_council_read(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Derived from 20261207075505_schoolnet_v8_s4g6b25_professional_pdf.sql / s4g6b25_package; calculations unchanged.
CREATE FUNCTION schoolnet_private.r25_ped_package(p_school uuid,p_period uuid,p_class uuid,p_student uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE ia jsonb; council jsonb; dossier jsonb; ranking jsonb; visas jsonb; yr uuid; ident jsonb; attendance jsonb; cohort jsonb; signed jsonb; attendance_rows jsonb; course_rows jsonb; enrollment_rows jsonb; principal_name text; start_day date; end_day date; cutoff date; details jsonb;
BEGIN
 -- B2.4 independently requires the live principal/administrator grant and valid GoTrue session.
 ia:=schoolnet_private.r25_ped_identity_read(p_school,p_period,p_class,p_student);
 yr:=(ia->>'schoolYearId')::uuid;
 council:=schoolnet_private.r25_ped_council_read(p_school,p_period,p_class,p_student);
 IF council->>'sourceState' IS DISTINCT FROM 'ready' THEN
  RETURN jsonb_build_object('state',council->>'sourceState','source',NULL,'digest',NULL);
 END IF;
 ident:=(ia->'identity')-'canEdit'-'sourceReference'-'declaredGender';
 -- Do not use self-edited name as verified identity. Optional absent fields stay NULL.
 IF ident->>'recordId' IS NULL OR ident->>'officialName' IS NULL THEN
  RETURN jsonb_build_object('state','identity_pending','source',NULL,'digest',NULL);
 END IF;
 IF council->>'state' IS DISTINCT FROM 'confirmed' THEN
  RETURN jsonb_build_object('state','council_pending','source',NULL,'digest',NULL);
 END IF;
 attendance:=ia->'attendance';
 IF attendance->>'state' IS DISTINCT FROM 'observed' AND attendance->>'state' IS DISTINCT FROM 'no_sessions' THEN
  RETURN jsonb_build_object('state','attendance_review','source',NULL,'digest',NULL);
 END IF;
 dossier:=schoolnet_private.r25_ped_live_source(p_school,p_period,p_class,p_student);
 ranking:=schoolnet_private.r25_ped_ranking(p_school,p_period,p_class,p_student);
 visas:=schoolnet_private.r25_ped_subject_read(p_school,p_period,p_class,p_student,NULL);
 IF ranking->>'state' IS DISTINCT FROM 'ready' OR EXISTS(SELECT 1 FROM jsonb_array_elements(visas->'subjects') v WHERE v->>'visaState' IS DISTINCT FROM 'valid') THEN RAISE EXCEPTION 'S4G6B25_SOURCE_INCONSISTENT' USING ERRCODE='42501';END IF;
 SELECT jsonb_agg(jsonb_build_object('student',a.student_id,'assignment',a.id,'assignedAt',a.assigned_at,
 'membership',m.id,'membershipAt',m.assigned_at,'grades',schoolnet_private.s4g4b_evidence_digest(p_school,p_period,p_class,a.student_id)) ORDER BY a.student_id,a.id,m.id)
 INTO cohort FROM public.schoolnet_school_student_class_assignments a JOIN public.schoolnet_school_memberships m ON m.school_id=a.school_id AND m.user_id=a.student_id AND m.member_role='student' AND m.status='active' AND m.revoked_at IS NULL
 WHERE a.school_id=p_school AND a.school_year_id=yr AND a.class_id=p_class AND a.status='active' AND a.revoked_at IS NULL;
 IF jsonb_array_length(cohort) IS DISTINCT FROM (ranking->>'studentCount')::int THEN RAISE EXCEPTION 'S4G6B25_COHORT_INCONSISTENT' USING ERRCODE='42501';END IF;
 SELECT jsonb_agg(jsonb_build_object('subjectId',x.subject_id,'eventId',x.id,'teacherName',x.teacher_name,'teacherId',x.teacher_id,'draftId',x.draft_id,'sourceDigest',x.source_digest,'visaAt',x.created_at) ORDER BY x.subject_id)
 INTO signed FROM (SELECT DISTINCT ON (e.subject_id) e.* FROM schoolnet_private.school_bulletin_v2_subject_visa_events e WHERE e.school_id=p_school AND e.school_year_id=yr AND e.class_id=p_class AND e.period_id=p_period AND e.student_id=p_student ORDER BY e.subject_id,e.sequence_no DESC) x WHERE x.action='signed';
 IF jsonb_array_length(signed) IS DISTINCT FROM jsonb_array_length(dossier->'subjects') THEN RAISE EXCEPTION 'S4G6B25_VISA_INCONSISTENT' USING ERRCODE='42501';END IF;
 SELECT gp.starts_on,gp.ends_on INTO STRICT start_day,end_day FROM schoolnet_private.school_grading_periods gp WHERE gp.id=p_period AND gp.school_id=p_school AND gp.school_year_id=yr;
 cutoff:=least(current_date,end_day);
 SELECT NULLIF(btrim(pr.full_name),'') INTO STRICT principal_name FROM schoolnet_private.school_class_principal_mandates m JOIN public.profiles pr ON pr.id=m.teacher_id WHERE m.id::text=dossier->>'principalMandateId';
 IF principal_name IS NULL THEN RAISE EXCEPTION 'S4G6B25_PRINCIPAL_NAME' USING ERRCODE='42501';END IF;
 -- asOf is not in the digest: an extra day without a new source is not a change.
 -- captured_at of the immutable snapshot records the actual freeze time.
 details:=jsonb_build_object('format','SCHOOLNET_PROFESSIONAL_A4_V1','pilotOnly',true,'identity',ident,'ranking',ranking,
 'cohortDigest',encode(sha256(convert_to(cohort::text,'UTF8')),'hex'),'subjectVisas',signed,
 'council',jsonb_build_object('eventId',council->'eventId','sourceDigest',council->'expectedDigest','decision',council->'decision'),
 'attendance',attendance,'attendanceDigest',schoolnet_private.s4g6b25_attendance_evidence(p_school,yr,p_period,p_class,p_student),
 'attendancePolicy','OBSERVED_ONLY_NOT_CERTIFIED','periodStartsOn',start_day,'periodEndsOn',end_day,'principalName',principal_name);
 dossier:=dossier||jsonb_build_object('professional',details);
 RETURN jsonb_build_object('state','ready','source',dossier,'digest',encode(sha256(convert_to(dossier::text,'UTF8')),'hex'));
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_package(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Derived from 20261207075505_schoolnet_v8_s4g6b25_professional_pdf.sql / s4g6b25_approved_source; calculations unchanged.
CREATE FUNCTION schoolnet_private.r25_ped_approved_source(p_case uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; s schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE; live jsonb;
BEGIN
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case;
 IF NOT FOUND OR c.state<>'approved' OR auth.uid() IS DISTINCT FROM c.approver_id
 OR c.requester_id IS NULL OR c.requester_id=c.approver_id OR public.get_my_role()::text IS DISTINCT FROM 'school_admin'
 THEN RAISE EXCEPTION 'S4G6B_APPROVAL_REQUIRED' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.c3c3_require_school_admin(c.school_id);
 IF NOT EXISTS(SELECT 1 FROM public.profiles pr
 JOIN public.schoolnet_school_memberships m ON m.user_id=pr.id AND m.school_id=c.school_id
 WHERE pr.id=c.approver_id AND pr.role::text='school_admin' AND m.member_role='school_admin'
 AND m.status='active' AND m.revoked_at IS NULL)
 OR NOT schoolnet_private.r25_ped_has_grant(c.school_id,c.approver_id,'decide')
 OR NOT schoolnet_private.r25_ped_has_grant(c.school_id,c.requester_id,'submit')
 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events e
 WHERE e.case_id=c.id AND e.school_id=c.school_id AND e.actor_id=c.approver_id AND e.action='approval_granted' AND e.to_version=c.row_version)
 THEN RAISE EXCEPTION 'S4G6B_APPROVAL_REVOKED' USING ERRCODE='42501';END IF;
 s:=schoolnet_private.r25_ped_current_snapshot(c);
 IF c.document_revision<2 OR s.source_projection->'professional'->>'format' IS DISTINCT FROM 'SCHOOLNET_PROFESSIONAL_A4_V1' THEN RAISE EXCEPTION 'S4G6B25_FORMAT_REQUIRED' USING ERRCODE='42501';END IF;
 IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_class_principal_mandates d
 WHERE d.id::text=s.source_projection->>'principalMandateId' AND d.teacher_id=c.requester_id
 AND d.school_id=c.school_id AND d.class_id=c.class_id AND d.school_year_id=c.school_year_id
 AND schoolnet_private.s4g1_principal_effective(d.id))
 THEN RAISE EXCEPTION 'S4G6B_MANDATE_REVOKED' USING ERRCODE='42501';END IF;
 live:=schoolnet_private.r25_ped_package(c.school_id,c.period_id,c.class_id,c.student_id)->'source';
 IF encode(sha256(convert_to(live::text,'UTF8')),'hex') IS DISTINCT FROM s.source_digest
 THEN RAISE EXCEPTION 'S4G6B_OBSOLETE_SOURCE' USING ERRCODE='42501';END IF;
 RETURN jsonb_build_object('caseId',c.id,'schoolId',c.school_id,'schoolYearId',c.school_year_id,'classId',c.class_id,
 'periodId',c.period_id,'studentId',c.student_id,'snapshotId',s.id,'documentRevision',c.document_revision,
 'sourceDigest',s.source_digest,'projection',s.source_projection,'caseState',c.state);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_approved_source(uuid) FROM PUBLIC,anon,authenticated,service_role;


-- Owner-only read contract for the future finalization adapter. Keep the actual
-- numerical kernel, snapshot checks and 29-table source barrier. The final
-- publication function is NOT redirected until physical-scope writers qualify.
CREATE FUNCTION schoolnet_private.r25_verify_approved_source(p_case uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; result jsonb;
BEGIN
 PERFORM schoolnet_private.s4g6b25_session(true);
 PERFORM schoolnet_private.s4g6b25_lock_sources();
 LOCK TABLE schoolnet_private.school_bulletin_r25_pedagogical_scopes,schoolnet_private.school_bulletin_publication_config_versions IN SHARE MODE NOWAIT;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case FOR SHARE;
 IF NOT FOUND OR c.approver_id IS DISTINCT FROM auth.uid() THEN RAISE EXCEPTION 'R25_PED_SCOPE_DENIED' USING ERRCODE='42501';END IF;
 SELECT x.* INTO s FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes x JOIN schoolnet_private.school_bulletin_publication_config_versions v ON v.id=x.configuration_id AND v.school_id=x.school_id WHERE x.school_id=c.school_id AND x.school_year_id=c.school_year_id AND x.period_id=c.period_id AND x.class_id=c.class_id AND x.student_id=c.student_id AND x.teacher_id=c.requester_id AND x.approver_id=c.approver_id ORDER BY v.version DESC LIMIT 1;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_PED_SCOPE_DENIED' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM auth.users WHERE id IN(s.teacher_id,s.approver_id) ORDER BY id FOR SHARE;
 IF NOT schoolnet_private.r25_ped_valid(s) THEN RAISE EXCEPTION 'R25_PED_SCOPE_DENIED' USING ERRCODE='42501';END IF;
 result:=schoolnet_private.r25_ped_approved_source(c.id);
 IF result->'projection'->>'principalMandateId' IS DISTINCT FROM s.principal_id::text OR s.valid_until<=clock_timestamp() THEN RAISE EXCEPTION 'R25_PED_SCOPE_DENIED' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN result;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_verify_approved_source(uuid) FROM PUBLIC,anon,authenticated,service_role;
-- G4: outer COMMIT


-- G4 CHECKPOINT 03 / 7ab1300cf000a60fdadf757126145956d239660b / supabase/proposals/r25c2b2b_pedagogical_writers_CANDIDATE_ONLY.sql
-- R2.5-C.2-B.2-B CANDIDATE ONLY. Bounded physical specimen and real writers.
-- Requires configuration and pedagogical source candidate. No hosted application.
-- Preserve every original fixed CHECK for NULL-marker legacy rows.
-- Install before any R2.5 scope is created; do not alter legacy row values.
-- G4: outer BEGIN
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='60s';
DO $guard$
DECLARE item record;
BEGIN
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes) THEN RAISE EXCEPTION 'R25_PHYSICAL_REQUIRES_EMPTY_SCOPE_REGISTRY';END IF;
 FOR item IN SELECT * FROM (VALUES
 ('school_bulletin_v2_cases','s4g6a_case_pilot','CHECK (((school_id = ''815e981c-b28a-4007-8f1a-7c5d53b7923e''::uuid) AND (school_year_id = ''9583e1c8-528e-42f8-ac43-197da5a988d0''::uuid) AND (class_id = ''87c9efab-0a3d-4926-b713-cea0e35c0e32''::uuid) AND (period_id = ''1908827c-7349-442c-9ff8-8ff33835636e''::uuid) AND (student_id = ''3610b265-040c-48b8-8a52-15da7d2185be''::uuid) AND (publication_authorizer_id IS NULL)))'),
 ('school_bulletin_v2_council_events','school_bulletin_v2_council_events_check','CHECK ((((action = ''proposed''::text) AND (actor_id = ''d93e36b4-c161-4855-a825-8978ecd7b744''::uuid)) OR ((action = ANY (ARRAY[''confirmed''::text, ''returned''::text])) AND (actor_id = ''616cd60a-5d06-4451-8e85-9fcc583f2774''::uuid))))'),
 ('school_bulletin_v2_council_events','school_bulletin_v2_council_events_class_id_check','CHECK ((class_id = ''87c9efab-0a3d-4926-b713-cea0e35c0e32''::uuid))'),
 ('school_bulletin_v2_council_events','school_bulletin_v2_council_events_period_id_check','CHECK ((period_id = ''1908827c-7349-442c-9ff8-8ff33835636e''::uuid))'),
 ('school_bulletin_v2_council_events','school_bulletin_v2_council_events_school_id_check','CHECK ((school_id = ''815e981c-b28a-4007-8f1a-7c5d53b7923e''::uuid))'),
 ('school_bulletin_v2_council_events','school_bulletin_v2_council_events_school_year_id_check','CHECK ((school_year_id = ''9583e1c8-528e-42f8-ac43-197da5a988d0''::uuid))'),
 ('school_bulletin_v2_council_events','school_bulletin_v2_council_events_student_id_check','CHECK ((student_id = ''3610b265-040c-48b8-8a52-15da7d2185be''::uuid))'),
 ('school_bulletin_v2_events','s4g6a_event_pilot','CHECK (((school_id = ''815e981c-b28a-4007-8f1a-7c5d53b7923e''::uuid) AND (actor_id = ANY (ARRAY[''d93e36b4-c161-4855-a825-8978ecd7b744''::uuid, ''616cd60a-5d06-4451-8e85-9fcc583f2774''::uuid]))))'),
 ('school_bulletin_v2_policy_versions','s4g6a_policy_pilot','CHECK (((school_id = ''815e981c-b28a-4007-8f1a-7c5d53b7923e''::uuid) AND (school_year_id = ''9583e1c8-528e-42f8-ac43-197da5a988d0''::uuid) AND (class_id = ''87c9efab-0a3d-4926-b713-cea0e35c0e32''::uuid) AND (period_id = ''1908827c-7349-442c-9ff8-8ff33835636e''::uuid) AND (required_fields = ''["subject_appreciations", "general_appreciation"]''::jsonb)))'),
 ('school_bulletin_v2_snapshots','s4g6a_snapshot_pilot','CHECK (((school_id = ''815e981c-b28a-4007-8f1a-7c5d53b7923e''::uuid) AND (school_year_id = ''9583e1c8-528e-42f8-ac43-197da5a988d0''::uuid) AND (class_id = ''87c9efab-0a3d-4926-b713-cea0e35c0e32''::uuid) AND (period_id = ''1908827c-7349-442c-9ff8-8ff33835636e''::uuid) AND (student_id = ''3610b265-040c-48b8-8a52-15da7d2185be''::uuid)))'),
 ('school_bulletin_v2_subject_visa_events','school_bulletin_v2_subject_visa_events_class_id_check','CHECK ((class_id = ''87c9efab-0a3d-4926-b713-cea0e35c0e32''::uuid))'),
 ('school_bulletin_v2_subject_visa_events','school_bulletin_v2_subject_visa_events_period_id_check','CHECK ((period_id = ''1908827c-7349-442c-9ff8-8ff33835636e''::uuid))'),
 ('school_bulletin_v2_subject_visa_events','school_bulletin_v2_subject_visa_events_school_id_check','CHECK ((school_id = ''815e981c-b28a-4007-8f1a-7c5d53b7923e''::uuid))'),
 ('school_bulletin_v2_subject_visa_events','school_bulletin_v2_subject_visa_events_school_year_id_check','CHECK ((school_year_id = ''9583e1c8-528e-42f8-ac43-197da5a988d0''::uuid))'),
 ('school_bulletin_v2_subject_visa_events','school_bulletin_v2_subject_visa_events_student_id_check','CHECK ((student_id = ''3610b265-040c-48b8-8a52-15da7d2185be''::uuid))'),
 ('school_bulletin_v2_subject_visa_events','school_bulletin_v2_subject_visa_events_subject_id_check','CHECK ((subject_id = ANY (ARRAY[''b1b1bf50-7a05-4d24-b0f6-296d603703f8''::uuid, ''4fd42dc1-7cfd-4a80-b20c-4b673a2dcf7d''::uuid])))'),
 ('school_bulletin_v2_subject_visa_events','school_bulletin_v2_subject_visa_events_teacher_id_check','CHECK ((teacher_id = ''d93e36b4-c161-4855-a825-8978ecd7b744''::uuid))'),
 ('school_student_identity_events','school_student_identity_events_actor_id_check','CHECK ((actor_id = ''616cd60a-5d06-4451-8e85-9fcc583f2774''::uuid))'),
 ('school_student_identity_events','school_student_identity_events_class_id_check','CHECK ((class_id = ''87c9efab-0a3d-4926-b713-cea0e35c0e32''::uuid))'),
 ('school_student_identity_events','school_student_identity_events_school_id_check','CHECK ((school_id = ''815e981c-b28a-4007-8f1a-7c5d53b7923e''::uuid))'),
 ('school_student_identity_events','school_student_identity_events_school_year_id_check','CHECK ((school_year_id = ''9583e1c8-528e-42f8-ac43-197da5a988d0''::uuid))'),
 ('school_student_identity_events','school_student_identity_events_student_id_check','CHECK ((student_id = ''3610b265-040c-48b8-8a52-15da7d2185be''::uuid))')
 ) AS v(table_name,constraint_name,definition) LOOP
 IF NOT EXISTS(SELECT 1 FROM pg_constraint c JOIN pg_class t ON t.oid=c.conrelid JOIN pg_namespace n ON n.oid=t.relnamespace WHERE n.nspname='schoolnet_private' AND t.relname=item.table_name AND c.conname=item.constraint_name AND c.contype='c' AND c.convalidated AND pg_get_constraintdef(c.oid)=item.definition)
 THEN RAISE EXCEPTION 'R25_PHYSICAL_CONSTRAINT_DRIFT:%',item.constraint_name;END IF;
 END LOOP;
END $guard$;
ALTER TABLE schoolnet_private.school_bulletin_r25_pedagogical_scopes ADD CONSTRAINT r25_ped_one_scope_per_student_period UNIQUE(school_id,school_year_id,class_id,period_id,student_id);
ALTER TABLE schoolnet_private.school_bulletin_v2_policy_versions ADD COLUMN r25_scope_id uuid REFERENCES schoolnet_private.school_bulletin_r25_pedagogical_scopes(id) ON DELETE RESTRICT;
CREATE INDEX r25_scope_policy_versions ON schoolnet_private.school_bulletin_v2_policy_versions(r25_scope_id) WHERE r25_scope_id IS NOT NULL;
ALTER TABLE schoolnet_private.school_bulletin_v2_snapshots ADD COLUMN r25_scope_id uuid REFERENCES schoolnet_private.school_bulletin_r25_pedagogical_scopes(id) ON DELETE RESTRICT;
CREATE INDEX r25_scope_snapshots ON schoolnet_private.school_bulletin_v2_snapshots(r25_scope_id) WHERE r25_scope_id IS NOT NULL;
ALTER TABLE schoolnet_private.school_bulletin_v2_cases ADD COLUMN r25_scope_id uuid REFERENCES schoolnet_private.school_bulletin_r25_pedagogical_scopes(id) ON DELETE RESTRICT;
CREATE INDEX r25_scope_cases ON schoolnet_private.school_bulletin_v2_cases(r25_scope_id) WHERE r25_scope_id IS NOT NULL;
ALTER TABLE schoolnet_private.school_bulletin_v2_events ADD COLUMN r25_scope_id uuid REFERENCES schoolnet_private.school_bulletin_r25_pedagogical_scopes(id) ON DELETE RESTRICT;
CREATE INDEX r25_scope_events ON schoolnet_private.school_bulletin_v2_events(r25_scope_id) WHERE r25_scope_id IS NOT NULL;
ALTER TABLE schoolnet_private.school_bulletin_v2_subject_visa_events ADD COLUMN r25_scope_id uuid REFERENCES schoolnet_private.school_bulletin_r25_pedagogical_scopes(id) ON DELETE RESTRICT;
CREATE INDEX r25_scope_subject_visa_events ON schoolnet_private.school_bulletin_v2_subject_visa_events(r25_scope_id) WHERE r25_scope_id IS NOT NULL;
ALTER TABLE schoolnet_private.school_bulletin_v2_council_events ADD COLUMN r25_scope_id uuid REFERENCES schoolnet_private.school_bulletin_r25_pedagogical_scopes(id) ON DELETE RESTRICT;
CREATE INDEX r25_scope_council_events ON schoolnet_private.school_bulletin_v2_council_events(r25_scope_id) WHERE r25_scope_id IS NOT NULL;
ALTER TABLE schoolnet_private.school_student_identity_events ADD COLUMN r25_scope_id uuid REFERENCES schoolnet_private.school_bulletin_r25_pedagogical_scopes(id) ON DELETE RESTRICT;
CREATE INDEX r25_scope_identity_events ON schoolnet_private.school_student_identity_events(r25_scope_id) WHERE r25_scope_id IS NOT NULL;
ALTER TABLE schoolnet_private.school_bulletin_v2_cases DROP CONSTRAINT s4g6a_case_pilot, ADD CONSTRAINT s4g6a_case_pilot CHECK ((r25_scope_id IS NULL AND (((school_id = '815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid) AND (school_year_id = '9583e1c8-528e-42f8-ac43-197da5a988d0'::uuid) AND (class_id = '87c9efab-0a3d-4926-b713-cea0e35c0e32'::uuid) AND (period_id = '1908827c-7349-442c-9ff8-8ff33835636e'::uuid) AND (student_id = '3610b265-040c-48b8-8a52-15da7d2185be'::uuid) AND (publication_authorizer_id IS NULL)))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_bulletin_v2_council_events DROP CONSTRAINT school_bulletin_v2_council_events_check, ADD CONSTRAINT school_bulletin_v2_council_events_check CHECK ((r25_scope_id IS NULL AND ((((action = 'proposed'::text) AND (actor_id = 'd93e36b4-c161-4855-a825-8978ecd7b744'::uuid)) OR ((action = ANY (ARRAY['confirmed'::text, 'returned'::text])) AND (actor_id = '616cd60a-5d06-4451-8e85-9fcc583f2774'::uuid))))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_bulletin_v2_council_events DROP CONSTRAINT school_bulletin_v2_council_events_class_id_check, ADD CONSTRAINT school_bulletin_v2_council_events_class_id_check CHECK ((r25_scope_id IS NULL AND ((class_id = '87c9efab-0a3d-4926-b713-cea0e35c0e32'::uuid))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_bulletin_v2_council_events DROP CONSTRAINT school_bulletin_v2_council_events_period_id_check, ADD CONSTRAINT school_bulletin_v2_council_events_period_id_check CHECK ((r25_scope_id IS NULL AND ((period_id = '1908827c-7349-442c-9ff8-8ff33835636e'::uuid))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_bulletin_v2_council_events DROP CONSTRAINT school_bulletin_v2_council_events_school_id_check, ADD CONSTRAINT school_bulletin_v2_council_events_school_id_check CHECK ((r25_scope_id IS NULL AND ((school_id = '815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_bulletin_v2_council_events DROP CONSTRAINT school_bulletin_v2_council_events_school_year_id_check, ADD CONSTRAINT school_bulletin_v2_council_events_school_year_id_check CHECK ((r25_scope_id IS NULL AND ((school_year_id = '9583e1c8-528e-42f8-ac43-197da5a988d0'::uuid))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_bulletin_v2_council_events DROP CONSTRAINT school_bulletin_v2_council_events_student_id_check, ADD CONSTRAINT school_bulletin_v2_council_events_student_id_check CHECK ((r25_scope_id IS NULL AND ((student_id = '3610b265-040c-48b8-8a52-15da7d2185be'::uuid))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_bulletin_v2_events DROP CONSTRAINT s4g6a_event_pilot, ADD CONSTRAINT s4g6a_event_pilot CHECK ((r25_scope_id IS NULL AND (((school_id = '815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid) AND (actor_id = ANY (ARRAY['d93e36b4-c161-4855-a825-8978ecd7b744'::uuid, '616cd60a-5d06-4451-8e85-9fcc583f2774'::uuid]))))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_bulletin_v2_policy_versions DROP CONSTRAINT s4g6a_policy_pilot, ADD CONSTRAINT s4g6a_policy_pilot CHECK ((r25_scope_id IS NULL AND (((school_id = '815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid) AND (school_year_id = '9583e1c8-528e-42f8-ac43-197da5a988d0'::uuid) AND (class_id = '87c9efab-0a3d-4926-b713-cea0e35c0e32'::uuid) AND (period_id = '1908827c-7349-442c-9ff8-8ff33835636e'::uuid) AND (required_fields = '["subject_appreciations", "general_appreciation"]'::jsonb)))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_bulletin_v2_snapshots DROP CONSTRAINT s4g6a_snapshot_pilot, ADD CONSTRAINT s4g6a_snapshot_pilot CHECK ((r25_scope_id IS NULL AND (((school_id = '815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid) AND (school_year_id = '9583e1c8-528e-42f8-ac43-197da5a988d0'::uuid) AND (class_id = '87c9efab-0a3d-4926-b713-cea0e35c0e32'::uuid) AND (period_id = '1908827c-7349-442c-9ff8-8ff33835636e'::uuid) AND (student_id = '3610b265-040c-48b8-8a52-15da7d2185be'::uuid)))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_bulletin_v2_subject_visa_events DROP CONSTRAINT school_bulletin_v2_subject_visa_events_class_id_check, ADD CONSTRAINT school_bulletin_v2_subject_visa_events_class_id_check CHECK ((r25_scope_id IS NULL AND ((class_id = '87c9efab-0a3d-4926-b713-cea0e35c0e32'::uuid))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_bulletin_v2_subject_visa_events DROP CONSTRAINT school_bulletin_v2_subject_visa_events_period_id_check, ADD CONSTRAINT school_bulletin_v2_subject_visa_events_period_id_check CHECK ((r25_scope_id IS NULL AND ((period_id = '1908827c-7349-442c-9ff8-8ff33835636e'::uuid))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_bulletin_v2_subject_visa_events DROP CONSTRAINT school_bulletin_v2_subject_visa_events_school_id_check, ADD CONSTRAINT school_bulletin_v2_subject_visa_events_school_id_check CHECK ((r25_scope_id IS NULL AND ((school_id = '815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_bulletin_v2_subject_visa_events DROP CONSTRAINT school_bulletin_v2_subject_visa_events_school_year_id_check, ADD CONSTRAINT school_bulletin_v2_subject_visa_events_school_year_id_check CHECK ((r25_scope_id IS NULL AND ((school_year_id = '9583e1c8-528e-42f8-ac43-197da5a988d0'::uuid))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_bulletin_v2_subject_visa_events DROP CONSTRAINT school_bulletin_v2_subject_visa_events_student_id_check, ADD CONSTRAINT school_bulletin_v2_subject_visa_events_student_id_check CHECK ((r25_scope_id IS NULL AND ((student_id = '3610b265-040c-48b8-8a52-15da7d2185be'::uuid))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_bulletin_v2_subject_visa_events DROP CONSTRAINT school_bulletin_v2_subject_visa_events_subject_id_check, ADD CONSTRAINT school_bulletin_v2_subject_visa_events_subject_id_check CHECK ((r25_scope_id IS NULL AND ((subject_id = ANY (ARRAY['b1b1bf50-7a05-4d24-b0f6-296d603703f8'::uuid, '4fd42dc1-7cfd-4a80-b20c-4b673a2dcf7d'::uuid])))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_bulletin_v2_subject_visa_events DROP CONSTRAINT school_bulletin_v2_subject_visa_events_teacher_id_check, ADD CONSTRAINT school_bulletin_v2_subject_visa_events_teacher_id_check CHECK ((r25_scope_id IS NULL AND ((teacher_id = 'd93e36b4-c161-4855-a825-8978ecd7b744'::uuid))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_student_identity_events DROP CONSTRAINT school_student_identity_events_actor_id_check, ADD CONSTRAINT school_student_identity_events_actor_id_check CHECK ((r25_scope_id IS NULL AND ((actor_id = '616cd60a-5d06-4451-8e85-9fcc583f2774'::uuid))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_student_identity_events DROP CONSTRAINT school_student_identity_events_class_id_check, ADD CONSTRAINT school_student_identity_events_class_id_check CHECK ((r25_scope_id IS NULL AND ((class_id = '87c9efab-0a3d-4926-b713-cea0e35c0e32'::uuid))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_student_identity_events DROP CONSTRAINT school_student_identity_events_school_id_check, ADD CONSTRAINT school_student_identity_events_school_id_check CHECK ((r25_scope_id IS NULL AND ((school_id = '815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_student_identity_events DROP CONSTRAINT school_student_identity_events_school_year_id_check, ADD CONSTRAINT school_student_identity_events_school_year_id_check CHECK ((r25_scope_id IS NULL AND ((school_year_id = '9583e1c8-528e-42f8-ac43-197da5a988d0'::uuid))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_student_identity_events DROP CONSTRAINT school_student_identity_events_student_id_check, ADD CONSTRAINT school_student_identity_events_student_id_check CHECK ((r25_scope_id IS NULL AND ((student_id = '3610b265-040c-48b8-8a52-15da7d2185be'::uuid))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
-- Unconditional invariants that were part of the original compound CHECK.
ALTER TABLE schoolnet_private.school_bulletin_v2_cases ADD CONSTRAINT r25_case_no_legacy_authorizer CHECK(publication_authorizer_id IS NULL);
ALTER TABLE schoolnet_private.school_bulletin_v2_policy_versions ADD CONSTRAINT r25_policy_required_fields CHECK(required_fields='["subject_appreciations","general_appreciation"]'::jsonb);

-- Enforce exact scope, actor and ancestry even for owner-side inserts. API
-- roles retain no table/column permissions. Immutable evidence remains immutable.
CREATE FUNCTION schoolnet_private.r25_ped_physical_guard()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; j jsonb:=to_jsonb(NEW); c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; a schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE; prior_scope uuid; prior_seq integer; expected uuid;
BEGIN
 IF TG_OP='UPDATE' AND NEW.r25_scope_id IS DISTINCT FROM OLD.r25_scope_id THEN RAISE EXCEPTION 'R25_PED_MARKER_IMMUTABLE' USING ERRCODE='42501';END IF;
 IF NEW.r25_scope_id IS NULL THEN RETURN NEW;END IF;
 SELECT * INTO s FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes WHERE id=NEW.r25_scope_id FOR SHARE;
 IF NOT FOUND OR NEW.school_id IS DISTINCT FROM s.school_id OR NOT schoolnet_private.r25_ped_valid(s) OR s.valid_until<=clock_timestamp() THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_SCOPE' USING ERRCODE='42501';END IF;
 IF j ? 'school_year_id' AND j->>'school_year_id' IS DISTINCT FROM s.school_year_id::text
 OR j ? 'class_id' AND j->>'class_id' IS DISTINCT FROM s.class_id::text
 OR j ? 'period_id' AND j->>'period_id' IS DISTINCT FROM s.period_id::text
 OR j ? 'student_id' AND j->>'student_id' IS DISTINCT FROM s.student_id::text THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_SCOPE' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 CASE TG_TABLE_NAME
 WHEN 'school_bulletin_v2_policy_versions' THEN
  IF auth.uid() IS DISTINCT FROM s.created_by OR public.get_my_role()::text IS DISTINCT FROM 'admin' OR NEW.status<>'approved' OR NEW.approved_at IS NULL THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_ACTOR' USING ERRCODE='42501';END IF;
 WHEN 'school_bulletin_v2_subject_visa_events' THEN
  IF NEW.teacher_id IS DISTINCT FROM s.teacher_id OR auth.uid() IS DISTINCT FROM s.teacher_id OR NOT (NEW.subject_id=ANY(s.subject_ids)) THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_ACTOR' USING ERRCODE='42501';END IF;
  IF NEW.previous_id IS NOT NULL THEN SELECT r25_scope_id,sequence_no INTO prior_scope,prior_seq FROM schoolnet_private.school_bulletin_v2_subject_visa_events WHERE id=NEW.previous_id AND subject_id=NEW.subject_id; IF NOT FOUND OR prior_scope IS DISTINCT FROM s.id OR prior_seq+1<>NEW.sequence_no THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_CHAIN' USING ERRCODE='42501';END IF;END IF;
 WHEN 'school_bulletin_v2_council_events' THEN
  expected:=CASE WHEN NEW.action='proposed' THEN s.teacher_id ELSE s.approver_id END;
  IF NEW.principal_mandate_id IS DISTINCT FROM s.principal_id OR NEW.actor_id IS DISTINCT FROM expected OR auth.uid() IS DISTINCT FROM expected THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_ACTOR' USING ERRCODE='42501';END IF;
  IF NEW.previous_id IS NOT NULL THEN SELECT r25_scope_id,sequence_no INTO prior_scope,prior_seq FROM schoolnet_private.school_bulletin_v2_council_events WHERE id=NEW.previous_id; IF NOT FOUND OR prior_scope IS DISTINCT FROM s.id OR prior_seq+1<>NEW.sequence_no THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_CHAIN' USING ERRCODE='42501';END IF;END IF;
 WHEN 'school_student_identity_events' THEN
  IF NEW.actor_id IS DISTINCT FROM s.approver_id OR auth.uid() IS DISTINCT FROM s.approver_id THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_ACTOR' USING ERRCODE='42501';END IF;
  IF NEW.previous_id IS NOT NULL THEN SELECT r25_scope_id,sequence_no INTO prior_scope,prior_seq FROM schoolnet_private.school_student_identity_events WHERE id=NEW.previous_id; IF NOT FOUND OR prior_scope IS DISTINCT FROM s.id OR prior_seq+1<>NEW.sequence_no THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_CHAIN' USING ERRCODE='42501';END IF;END IF;
 WHEN 'school_bulletin_v2_snapshots' THEN
  IF auth.uid() IS DISTINCT FROM s.teacher_id OR NEW.document_revision<>1 OR NEW.source_projection->>'principalMandateId' IS DISTINCT FROM s.principal_id::text OR NEW.source_projection->'professional'->>'format' IS DISTINCT FROM 'SCHOOLNET_PROFESSIONAL_A4_V1' OR NEW.source_digest IS DISTINCT FROM encode(sha256(convert_to(NEW.source_projection::text,'UTF8')),'hex') OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_policy_versions WHERE id=NEW.policy_id AND r25_scope_id=s.id AND status='approved') THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_SNAPSHOT' USING ERRCODE='42501';END IF;
 WHEN 'school_bulletin_v2_cases' THEN
  SELECT * INTO a FROM schoolnet_private.school_bulletin_v2_snapshots WHERE id=NEW.snapshot_id AND r25_scope_id=s.id;
  IF NOT FOUND OR NEW.requester_id IS DISTINCT FROM s.teacher_id OR NEW.document_revision<>1 OR NEW.publication_authorizer_id IS NOT NULL THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_CASE' USING ERRCODE='42501';END IF;
  IF TG_OP='INSERT' THEN
   IF auth.uid() IS DISTINCT FROM s.teacher_id OR NEW.state<>'submitted' OR NEW.row_version<>2 OR NEW.approver_id IS NOT NULL THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_CASE' USING ERRCODE='42501';END IF;
  ELSE
   IF auth.uid() IS DISTINCT FROM s.approver_id OR OLD.state<>'submitted' OR OLD.row_version<>2 OR NEW.state<>'approved' OR NEW.row_version<>3 OR NEW.approver_id IS DISTINCT FROM s.approver_id OR (to_jsonb(NEW)-ARRAY['state','row_version','approver_id','updated_at']) IS DISTINCT FROM (to_jsonb(OLD)-ARRAY['state','row_version','approver_id','updated_at']) THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_CASE' USING ERRCODE='42501';END IF;
  END IF;
 WHEN 'school_bulletin_v2_events' THEN
  SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=NEW.case_id AND r25_scope_id=s.id;
  IF NOT FOUND THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_CASE' USING ERRCODE='42501';END IF;
  expected:=CASE WHEN NEW.action='approval_granted' THEN s.approver_id ELSE s.teacher_id END;
  IF NEW.actor_id IS DISTINCT FROM expected OR auth.uid() IS DISTINCT FROM expected OR NEW.reason IS NOT NULL OR NOT (
   (NEW.action='case_opened' AND c.state='submitted' AND NEW.from_state='none' AND NEW.to_state='draft' AND NEW.from_version=0 AND NEW.to_version=1)
   OR (NEW.action='review_submitted' AND c.state='submitted' AND NEW.from_state='draft' AND NEW.to_state='submitted' AND NEW.from_version=1 AND NEW.to_version=2 AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND r25_scope_id=s.id AND action='case_opened' AND to_version=1))
   OR (NEW.action='approval_granted' AND c.state='approved' AND NEW.from_state='submitted' AND NEW.to_state='approved' AND NEW.from_version=2 AND NEW.to_version=3 AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND r25_scope_id=s.id AND action='review_submitted' AND to_version=2))
  ) THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_ACTOR' USING ERRCODE='42501';END IF;
 ELSE RAISE EXCEPTION 'R25_PED_PHYSICAL_SCOPE' USING ERRCODE='42501';
 END CASE;
 RETURN NEW;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_physical_guard() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER r25_ped_physical_guard BEFORE INSERT OR UPDATE ON schoolnet_private.school_bulletin_v2_policy_versions FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_ped_physical_guard();
CREATE TRIGGER r25_ped_physical_guard BEFORE INSERT OR UPDATE ON schoolnet_private.school_bulletin_v2_snapshots FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_ped_physical_guard();
CREATE TRIGGER r25_ped_physical_guard BEFORE INSERT OR UPDATE ON schoolnet_private.school_bulletin_v2_cases FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_ped_physical_guard();
CREATE TRIGGER r25_ped_physical_guard BEFORE INSERT OR UPDATE ON schoolnet_private.school_bulletin_v2_events FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_ped_physical_guard();
CREATE TRIGGER r25_ped_physical_guard BEFORE INSERT OR UPDATE ON schoolnet_private.school_bulletin_v2_subject_visa_events FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_ped_physical_guard();
CREATE TRIGGER r25_ped_physical_guard BEFORE INSERT OR UPDATE ON schoolnet_private.school_bulletin_v2_council_events FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_ped_physical_guard();
CREATE TRIGGER r25_ped_physical_guard BEFORE INSERT OR UPDATE ON schoolnet_private.school_student_identity_events FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_ped_physical_guard();
-- Conservative pre-binding fence. Future terminal/abandon integration must
-- replace this fence with a closed-chain rule; no configuration escape here.
CREATE FUNCTION schoolnet_private.r25_ped_config_fence()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $f$
BEGIN
 PERFORM 1 FROM public.schoolnet_schools WHERE id=NEW.school_id FOR UPDATE;
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes s WHERE s.school_id=NEW.school_id AND (s.valid_until>clock_timestamp() OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_cases c WHERE c.r25_scope_id=s.id))) THEN RAISE EXCEPTION 'R25_PED_ACTIVE_SCOPE' USING ERRCODE='PT409';END IF;
 RETURN NEW;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_config_fence() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER r25_ped_config_fence BEFORE INSERT ON schoolnet_private.school_bulletin_publication_config_versions FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_ped_config_fence();

-- Internal-only writer gate: same school lock as configuration/binding, plus
-- the original 29-table source barrier. No unsafe user metadata.
CREATE FUNCTION schoolnet_private.r25_ped_writer_scope(p_school uuid,p_period uuid,p_class uuid,p_student uuid,p_role text,p_preparation boolean)
RETURNS schoolnet_private.school_bulletin_r25_pedagogical_scopes LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' OR p_role IS NULL OR p_role NOT IN ('teacher','approver') OR p_preparation IS NULL THEN RAISE EXCEPTION 'R25_PED_WRITE_DENIED' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.s4g6b25_session(true);
 PERFORM 1 FROM public.schoolnet_schools WHERE id=p_school AND status='active' FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_PED_SCOPE_DENIED' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.s4g6b25_lock_sources();
 LOCK TABLE schoolnet_private.school_bulletin_r25_pedagogical_scopes,schoolnet_private.school_bulletin_publication_config_versions IN SHARE MODE NOWAIT;
 SELECT x.* INTO s FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes x WHERE x.school_id=p_school AND x.period_id=p_period AND x.class_id=p_class AND x.student_id=p_student AND auth.uid()=CASE p_role WHEN 'teacher' THEN x.teacher_id ELSE x.approver_id END;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_PED_WRITE_DENIED' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM auth.users WHERE id IN(s.teacher_id,s.approver_id) ORDER BY id FOR SHARE;
 IF NOT schoolnet_private.r25_ped_valid(s) OR s.valid_until<=clock_timestamp() THEN RAISE EXCEPTION 'R25_PED_SCOPE_DENIED' USING ERRCODE='42501';END IF;
 IF p_preparation AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_cases WHERE r25_scope_id=s.id) THEN RAISE EXCEPTION 'R25_PED_CASE_ALREADY_SUBMITTED' USING ERRCODE='PT409';END IF;
 RETURN s;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_writer_scope(uuid,uuid,uuid,uuid,text,boolean) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION schoolnet_private.r25_ped_writer_finish(s schoolnet_private.school_bulletin_r25_pedagogical_scopes)
RETURNS void LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
BEGIN
 PERFORM schoolnet_private.s4g6b25_session(false);
 IF NOT schoolnet_private.r25_ped_valid(s) OR s.valid_until<=clock_timestamp() THEN RAISE EXCEPTION 'R25_PED_SCOPE_DENIED' USING ERRCODE='42501';END IF;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_writer_finish(schoolnet_private.school_bulletin_r25_pedagogical_scopes) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_ped_activate_policy(p_school uuid,p_scope uuid)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; result uuid;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_config_scope(p_school,true,true);
 PERFORM schoolnet_private.s4g6b25_lock_sources();
 SELECT * INTO s FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes WHERE id=p_scope AND school_id=p_school AND created_by=auth.uid();
 IF NOT FOUND OR NOT schoolnet_private.r25_ped_valid(s) OR s.valid_until<=clock_timestamp() THEN RAISE EXCEPTION 'R25_PED_SCOPE_DENIED' USING ERRCODE='42501';END IF;
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_policy_versions WHERE r25_scope_id=s.id) THEN RAISE EXCEPTION 'R25_PED_POLICY_EXISTS' USING ERRCODE='PT409';END IF;
 INSERT INTO schoolnet_private.school_bulletin_v2_policy_versions(r25_scope_id,school_id,school_year_id,class_id,period_id,revision,required_fields,status,approved_at)
 VALUES(s.id,s.school_id,s.school_year_id,s.class_id,s.period_id,'R25 specimen professional v1','["subject_appreciations","general_appreciation"]','approved',clock_timestamp()) RETURNING id INTO result;
 PERFORM schoolnet_private.r25_ped_writer_finish(s);
 RETURN result;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_activate_policy(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_ped_subject_write(p_school uuid,p_period uuid,p_class uuid,p_student uuid,p_subject uuid,p_action text,p_digest text,p_previous uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE ps schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; actor uuid:=auth.uid(); claims jsonb:=auth.jwt(); sess uuid; expires bigint; a record; src jsonb; e schoolnet_private.school_bulletin_v2_subject_visa_events%ROWTYPE; new_event uuid;
BEGIN
 ps:=schoolnet_private.r25_ped_writer_scope(p_school,p_period,p_class,p_student,'teacher',true);
 IF actor IS DISTINCT FROM ps.teacher_id OR public.get_my_role()::text IS DISTINCT FROM 'teacher'
 OR p_subject IS NULL OR p_action IS NULL OR p_action NOT IN ('signed','revoked') OR p_digest IS NULL OR p_digest !~ '^[0-9a-f]{64}$'
 OR claims->>'sub' IS DISTINCT FROM actor::text OR claims->>'role' IS DISTINCT FROM 'authenticated'
 OR COALESCE(claims->>'session_id','') !~ '^[0-9a-fA-F-]{36}$' OR COALESCE(claims->>'exp','') !~ '^[0-9]{1,12}$'
 THEN RAISE EXCEPTION 'S4G6B22_WRITE_DENIED' USING ERRCODE='42501';END IF;
 sess:=(claims->>'session_id')::uuid;expires:=(claims->>'exp')::bigint;
 IF expires<=extract(epoch FROM clock_timestamp()) OR current_setting('transaction_isolation')<>'read committed'
 THEN RAISE EXCEPTION 'S4G6B22_SESSION_EXPIRED' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.r25_ped_scope(p_school,p_period,p_class,p_student);
 SELECT * INTO STRICT a FROM schoolnet_private.s4g4_draft_authority(p_school,p_period,p_class,p_student,p_subject);
 -- Same lock as saving this teacher's appreciation. No global locks.
 PERFORM pg_advisory_xact_lock(hashtextextended(p_school::text||':'||p_period::text||':'||p_class::text||':'||p_student::text||':'||p_subject::text||':'||actor::text,84004));
 PERFORM schoolnet_private.r25_ped_scope(p_school,p_period,p_class,p_student);
 SELECT * INTO STRICT a FROM schoolnet_private.s4g4_draft_authority(p_school,p_period,p_class,p_student,p_subject);
 PERFORM 1 FROM auth.sessions s JOIN auth.users u ON u.id=s.user_id WHERE s.id=sess AND s.user_id=actor
 AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) AND (u.banned_until IS NULL OR u.banned_until<clock_timestamp()) AND u.deleted_at IS NULL FOR SHARE OF s,u;
 IF NOT FOUND OR expires<=extract(epoch FROM clock_timestamp()) THEN RAISE EXCEPTION 'S4G6B22_SESSION_DENIED' USING ERRCODE='42501';END IF;
 src:=schoolnet_private.r25_ped_subject_source(p_school,p_period,p_class,p_student,p_subject);
 IF src->>'state' IS DISTINCT FROM 'ready' OR src->>'teacherId' IS DISTINCT FROM actor::text OR src->>'assignmentId' IS DISTINCT FROM a.assignment_id::text
 OR src->>'authorityStamp' IS DISTINCT FROM a.stamp THEN RAISE EXCEPTION 'S4G6B22_SOURCE_NOT_READY' USING ERRCODE='42501';END IF;
 IF src->>'digest' IS DISTINCT FROM p_digest THEN RAISE EXCEPTION 'S4G6B22_SOURCE_CHANGED' USING ERRCODE='PT409';END IF;
 SELECT * INTO e FROM schoolnet_private.school_bulletin_v2_subject_visa_events x
 WHERE x.school_id=p_school AND x.school_year_id=a.yr AND x.class_id=p_class AND x.period_id=p_period AND x.student_id=p_student AND x.subject_id=p_subject
 ORDER BY x.sequence_no DESC LIMIT 1;
 IF e.id IS DISTINCT FROM p_previous THEN RAISE EXCEPTION 'S4G6B22_EVENT_CHANGED' USING ERRCODE='PT409';END IF;
 IF p_action='signed' AND e.action='signed' AND e.source_digest=p_digest
 OR p_action='revoked' AND (e.id IS NULL OR e.action<>'signed' OR e.source_digest<>p_digest OR e.teacher_id<>actor)
 THEN RAISE EXCEPTION 'S4G6B22_TRANSITION' USING ERRCODE='PT409';END IF;
 INSERT INTO schoolnet_private.school_bulletin_v2_subject_visa_events(r25_scope_id,school_id,school_year_id,class_id,period_id,student_id,subject_id,teacher_id,teacher_assignment_id,
 draft_id,authority_stamp,source_digest,teacher_name,sequence_no,action,previous_id)
 VALUES(ps.id,p_school,a.yr,p_class,p_period,p_student,p_subject,actor,a.assignment_id,(src->>'draftId')::uuid,a.stamp,p_digest,src->'teachers'->>0,COALESCE(e.sequence_no,0)+1,p_action,e.id)
 RETURNING id INTO new_event;
 PERFORM schoolnet_private.r25_ped_writer_finish(ps);
 RETURN jsonb_build_object('eventId',new_event,'action',p_action);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_subject_write(uuid,uuid,uuid,uuid,uuid,text,text,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_ped_council_write(p_school uuid,p_period uuid,p_class uuid,p_student uuid,p_action text,p_expected_event uuid,p_expected_digest text,p_decision jsonb,p_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE ps schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; actor uuid:=auth.uid(); claims jsonb:=auth.jwt(); sess uuid; expires bigint; yr uuid; actor_name text;
 controls jsonb; e schoolnet_private.school_bulletin_v2_council_events%ROWTYPE; mandate uuid; digest text; decision jsonb; new_id uuid; date_value date;
BEGIN
 ps:=schoolnet_private.r25_ped_writer_scope(p_school,p_period,p_class,p_student,CASE WHEN p_action='proposed' THEN 'teacher' ELSE 'approver' END,true);
 PERFORM schoolnet_private.r25_ped_scope(p_school,p_period,p_class,p_student);
 yr:=schoolnet_private.s4g4_read_scope(p_school,p_period,p_class);
 IF p_action IS NULL OR p_action NOT IN ('proposed','confirmed','returned')
 OR (p_action='proposed' AND actor IS DISTINCT FROM ps.teacher_id)
 OR (p_action<>'proposed' AND actor IS DISTINCT FROM ps.approver_id)
 OR claims->>'sub' IS DISTINCT FROM actor::text OR claims->>'role' IS DISTINCT FROM 'authenticated'
 OR COALESCE(claims->>'session_id','') !~ '^[0-9a-fA-F-]{36}$' OR COALESCE(claims->>'exp','') !~ '^[0-9]{1,12}$'
 OR current_setting('transaction_isolation')<>'read committed'
 THEN RAISE EXCEPTION 'S4G6B23_WRITE_DENIED' USING ERRCODE='42501';END IF;
 sess:=(claims->>'session_id')::uuid;expires:=(claims->>'exp')::bigint;
 PERFORM pg_advisory_xact_lock(hashtextextended(p_school::text||':'||p_period::text||':'||p_class::text||':'||p_student::text,84623));
 PERFORM 1 FROM auth.sessions s JOIN auth.users u ON u.id=s.user_id WHERE s.id=sess AND s.user_id=actor
 AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) AND (u.banned_until IS NULL OR u.banned_until<clock_timestamp()) AND u.deleted_at IS NULL FOR SHARE OF s,u;
 IF NOT FOUND OR expires<=extract(epoch FROM clock_timestamp()) THEN RAISE EXCEPTION 'S4G6B23_SESSION_DENIED' USING ERRCODE='42501';END IF;
 controls:=schoolnet_private.r25_ped_council_read(p_school,p_period,p_class,p_student);
 SELECT * INTO e FROM schoolnet_private.school_bulletin_v2_council_events x WHERE x.school_id=p_school AND x.school_year_id=yr AND x.class_id=p_class AND x.period_id=p_period AND x.student_id=p_student ORDER BY x.sequence_no DESC LIMIT 1;
 IF e.id IS DISTINCT FROM p_expected_event THEN RAISE EXCEPTION 'S4G6B23_EVENT_CHANGED' USING ERRCODE='PT409';END IF;
 IF p_action='proposed' THEN
  IF controls->'canPropose' IS DISTINCT FROM 'true'::jsonb THEN RAISE EXCEPTION 'S4G6B23_PROPOSAL_DENIED' USING ERRCODE='42501';END IF;
  IF p_reason IS NOT NULL OR jsonb_typeof(p_decision) IS DISTINCT FROM 'object' OR NOT (p_decision ?& ARRAY['councilDate','reference','appreciation','distinction','workSanction','attendanceSanction'])
  OR (SELECT count(*) FROM jsonb_object_keys(p_decision))<>6
  OR EXISTS(SELECT 1 FROM jsonb_each(p_decision) j WHERE jsonb_typeof(j.value)<>'string')
  OR p_decision->>'councilDate' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
  OR char_length(btrim(p_decision->>'reference')) NOT BETWEEN 3 AND 120 OR char_length(btrim(p_decision->>'appreciation')) NOT BETWEEN 1 AND 1000
  OR p_decision->>'distinction' NOT IN ('none','honor_roll','honor_encouragement','honor_congratulations')
  OR p_decision->>'workSanction' NOT IN ('none','warning','reprimand') OR p_decision->>'attendanceSanction' NOT IN ('none','warning','reprimand')
  THEN RAISE EXCEPTION 'S4G6B23_INVALID_DECISION' USING ERRCODE='22023';END IF;
  date_value:=(p_decision->>'councilDate')::date;
  IF date_value<(SELECT starts_on FROM schoolnet_private.school_grading_periods WHERE id=p_period) OR date_value>current_date
  THEN RAISE EXCEPTION 'S4G6B23_INVALID_DATE' USING ERRCODE='22023';END IF;
  decision:=p_decision;
  SELECT a.mandate_id INTO STRICT mandate FROM schoolnet_private.s4g4_draft_authority(p_school,p_period,p_class,p_student,NULL) a;
  digest:=controls->>'expectedDigest';
 ELSIF p_action='confirmed' THEN
  IF controls->'canConfirm' IS DISTINCT FROM 'true'::jsonb THEN RAISE EXCEPTION 'S4G6B23_CONFIRMATION_DENIED' USING ERRCODE='42501';END IF;
  IF p_decision IS NOT NULL OR p_reason IS NOT NULL THEN RAISE EXCEPTION 'S4G6B23_INVALID_DECISION' USING ERRCODE='22023';END IF;
  decision:=controls->'decision';mandate:=e.principal_mandate_id;digest:=controls->>'expectedDigest';date_value:=e.council_date;
 ELSE
  IF controls->'canReturn' IS DISTINCT FROM 'true'::jsonb THEN RAISE EXCEPTION 'S4G6B23_RETURN_DENIED' USING ERRCODE='42501';END IF;
  IF p_decision IS NOT NULL OR p_expected_digest IS NOT NULL OR p_reason IS NULL OR char_length(btrim(p_reason)) NOT BETWEEN 5 AND 2000
  THEN RAISE EXCEPTION 'S4G6B23_RETURN_REASON' USING ERRCODE='22023';END IF;
  decision:=controls->'decision';mandate:=e.principal_mandate_id;digest:=e.source_digest;date_value:=e.council_date;
 END IF;
 IF p_action<>'returned' AND (digest IS NULL OR p_expected_digest IS DISTINCT FROM digest) THEN RAISE EXCEPTION 'S4G6B23_SOURCE_CHANGED' USING ERRCODE='PT409';END IF;
 SELECT NULLIF(btrim(full_name),'') INTO actor_name FROM public.profiles WHERE id=actor;
 IF actor_name IS NULL THEN RAISE EXCEPTION 'S4G6B23_ACTOR_NAME' USING ERRCODE='42501';END IF;
 INSERT INTO schoolnet_private.school_bulletin_v2_council_events(r25_scope_id,school_id,school_year_id,class_id,period_id,student_id,actor_id,actor_name,principal_mandate_id,
 sequence_no,action,previous_id,source_digest,council_date,reference,appreciation,distinction,work_sanction,attendance_sanction,reason)
 VALUES(ps.id,p_school,yr,p_class,p_period,p_student,actor,actor_name,mandate,COALESCE(e.sequence_no,0)+1,p_action,e.id,digest,date_value,
 btrim(decision->>'reference'),btrim(decision->>'appreciation'),decision->>'distinction',decision->>'workSanction',decision->>'attendanceSanction',btrim(p_reason))
 RETURNING id INTO new_id;
 PERFORM schoolnet_private.r25_ped_writer_finish(ps);
 RETURN jsonb_build_object('eventId',new_id,'action',p_action);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_council_write(uuid,uuid,uuid,uuid,text,uuid,text,jsonb,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_ped_identity_write(p_school uuid,p_period uuid,p_class uuid,p_student uuid,p_expected uuid,p_data jsonb,p_photo_action text,p_photo_base64 text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE ps schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; actor uuid:=auth.uid(); yr uuid; controls jsonb; e schoolnet_private.school_student_identity_events%ROWTYPE; birthday date; pic bytea; new_id uuid; next_version integer; claims jsonb:=auth.jwt();
BEGIN
 ps:=schoolnet_private.r25_ped_writer_scope(p_school,p_period,p_class,p_student,'approver',true);
 IF actor IS DISTINCT FROM ps.approver_id OR current_setting('transaction_isolation')<>'read committed'
 THEN RAISE EXCEPTION 'S4G6B24_IDENTITY_WRITE_DENIED' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.r25_ped_scope(p_school,p_period,p_class,p_student);
 yr:=schoolnet_private.s4g4_read_scope(p_school,p_period,p_class);
 PERFORM pg_advisory_xact_lock(hashtextextended(p_school::text||':'||yr::text||':'||p_student::text,84624));
 PERFORM 1 FROM auth.sessions s JOIN auth.users u ON u.id=s.user_id WHERE s.id::text=claims->>'session_id' AND s.user_id=actor
 AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) AND (u.banned_until IS NULL OR u.banned_until<clock_timestamp()) AND u.deleted_at IS NULL FOR SHARE OF s,u;
 IF NOT FOUND THEN RAISE EXCEPTION 'S4G6B24_SESSION_DENIED' USING ERRCODE='42501';END IF;
 controls:=schoolnet_private.r25_ped_identity_read(p_school,p_period,p_class,p_student);
 IF controls->'identity'->'canEdit' IS DISTINCT FROM 'true'::jsonb THEN RAISE EXCEPTION 'S4G6B24_IDENTITY_WRITE_DENIED' USING ERRCODE='42501';END IF;
 SELECT * INTO e FROM schoolnet_private.school_student_identity_events x WHERE x.school_id=p_school AND x.school_year_id=yr AND x.student_id=p_student ORDER BY x.sequence_no DESC LIMIT 1;
 IF e.id IS DISTINCT FROM p_expected THEN RAISE EXCEPTION 'S4G6B24_IDENTITY_CHANGED' USING ERRCODE='PT409';END IF;
 IF jsonb_typeof(p_data) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'S4G6B24_IDENTITY_FIELDS' USING ERRCODE='22023';END IF;
 IF NOT (p_data ?& ARRAY['officialName','nationalMatricule','birthDate','birthPlace','schoolGender','repeatingStatus','sourceReference','correctionReason'])
 OR (SELECT count(*) FROM jsonb_object_keys(p_data))<>8
 OR EXISTS(SELECT 1 FROM jsonb_each(p_data) j WHERE jsonb_typeof(j.value) NOT IN ('string','null') OR (jsonb_typeof(j.value)='string' AND (j.value#>>'{}' ~ '[[:cntrl:]]' OR btrim(j.value#>>'{}')='')))
 OR COALESCE(char_length(btrim(p_data->>'officialName')),0) NOT BETWEEN 1 AND 150
 OR COALESCE(char_length(btrim(p_data->>'sourceReference')),0) NOT BETWEEN 3 AND 120
 OR char_length(btrim(p_data->>'nationalMatricule'))>64 OR char_length(btrim(p_data->>'birthPlace'))>150
 OR COALESCE(p_data->>'schoolGender','female') NOT IN ('female','male') OR COALESCE(p_data->>'repeatingStatus','no') NOT IN ('yes','no')
 OR (e.id IS NULL AND p_data->>'correctionReason' IS NOT NULL)
 OR (e.id IS NOT NULL AND COALESCE(char_length(btrim(p_data->>'correctionReason')),0) NOT BETWEEN 5 AND 500)
 THEN RAISE EXCEPTION 'S4G6B24_IDENTITY_FIELDS' USING ERRCODE='22023';END IF;
 IF p_data->>'birthDate' IS NOT NULL THEN
  IF p_data->>'birthDate' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN RAISE EXCEPTION 'S4G6B24_BIRTH_DATE' USING ERRCODE='22023';END IF;
  BEGIN birthday:=(p_data->>'birthDate')::date;
  EXCEPTION WHEN datetime_field_overflow OR invalid_datetime_format THEN RAISE EXCEPTION 'S4G6B24_BIRTH_DATE' USING ERRCODE='22023';END;
  IF birthday<DATE '1900-01-01' OR birthday>current_date THEN RAISE EXCEPTION 'S4G6B24_BIRTH_DATE' USING ERRCODE='22023';END IF;
 END IF;
 IF p_photo_action IS NULL OR p_photo_action NOT IN ('keep','remove','replace') OR (p_photo_action<>'replace' AND p_photo_base64 IS NOT NULL) THEN RAISE EXCEPTION 'S4G6B24_PHOTO' USING ERRCODE='22023';END IF;
 IF p_photo_action='replace' THEN
  IF p_photo_base64 IS NULL OR char_length(p_photo_base64)>174764 OR p_photo_base64 !~ '^[A-Za-z0-9+/]+={0,2}$' THEN RAISE EXCEPTION 'S4G6B24_PHOTO' USING ERRCODE='22023';END IF;
  pic:=decode(p_photo_base64,'base64');
  IF octet_length(pic) NOT BETWEEN 64 AND 131072 OR substring(pic from 1 for 3)<>decode('ffd8ff','hex') OR substring(pic from octet_length(pic)-1 for 2)<>decode('ffd9','hex') THEN RAISE EXCEPTION 'S4G6B24_PHOTO' USING ERRCODE='22023';END IF;
 ELSIF p_photo_action='keep' THEN pic:=e.photo_bytes;
 END IF;
 next_version:=COALESCE(e.sequence_no,0)+1;
 IF next_version>100 THEN RAISE EXCEPTION 'S4G6B24_REVISION_LIMIT' USING ERRCODE='PT409';END IF;
 INSERT INTO schoolnet_private.school_student_identity_events(r25_scope_id,school_id,school_year_id,class_id,student_id,actor_id,sequence_no,previous_id,official_name,national_matricule,birth_date,birth_place,school_gender,repeating_status,source_reference,correction_reason,photo_bytes)
 VALUES(ps.id,p_school,yr,p_class,p_student,actor,next_version,e.id,btrim(p_data->>'officialName'),btrim(p_data->>'nationalMatricule'),birthday,btrim(p_data->>'birthPlace'),p_data->>'schoolGender',p_data->>'repeatingStatus',btrim(p_data->>'sourceReference'),btrim(p_data->>'correctionReason'),pic)
 RETURNING id INTO new_id;
 PERFORM schoolnet_private.r25_ped_writer_finish(ps);
 RETURN jsonb_build_object('eventId',new_id,'version',next_version);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_identity_write(uuid,uuid,uuid,uuid,uuid,jsonb,text,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION schoolnet_private.r25_ped_current_snapshot(c schoolnet_private.school_bulletin_v2_cases)
RETURNS schoolnet_private.school_bulletin_v2_snapshots
LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE s schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'S4G4B2_DENIED' USING ERRCODE='42501'; END IF;
 PERFORM schoolnet_private.r25_ped_scope(c.school_id,c.period_id,c.class_id,c.student_id);
 PERFORM schoolnet_private.s4g4_read_scope(c.school_id,c.period_id,c.class_id);
 SELECT x.* INTO s FROM schoolnet_private.school_bulletin_v2_snapshots x
 JOIN schoolnet_private.school_bulletin_v2_policy_versions p ON p.id=x.policy_id AND p.school_id=x.school_id
 WHERE c.r25_scope_id IS NOT NULL AND x.r25_scope_id=c.r25_scope_id AND p.r25_scope_id=c.r25_scope_id AND x.id=c.snapshot_id AND x.school_id=c.school_id AND x.school_year_id=c.school_year_id AND x.class_id=c.class_id
 AND x.period_id=c.period_id AND x.student_id=c.student_id AND x.document_revision=c.document_revision
 AND p.school_year_id=c.school_year_id AND p.class_id=c.class_id AND p.period_id=c.period_id AND p.status='approved'
 AND p.required_fields='["subject_appreciations","general_appreciation"]'::jsonb
 AND x.source_projection->>'projection'='schoolnet_v2_pedagogical_draft_v1'
 AND x.source_digest=encode(sha256(convert_to(x.source_projection::text,'UTF8')),'hex');
 IF NOT FOUND THEN RAISE EXCEPTION 'S4G4B2_POLICY_OR_SNAPSHOT_INVALID' USING ERRCODE='42501'; END IF;
 RETURN s;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_current_snapshot(schoolnet_private.school_bulletin_v2_cases) FROM PUBLIC,anon,authenticated,service_role;
CREATE OR REPLACE FUNCTION schoolnet_private.r25_ped_approved_source(p_case uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; s schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE; live jsonb;
BEGIN
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case;
 IF NOT FOUND OR c.r25_scope_id IS NULL OR c.state<>'approved' OR auth.uid() IS DISTINCT FROM c.approver_id
 OR c.requester_id IS NULL OR c.requester_id=c.approver_id OR public.get_my_role()::text IS DISTINCT FROM 'school_admin'
 THEN RAISE EXCEPTION 'S4G6B_APPROVAL_REQUIRED' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.c3c3_require_school_admin(c.school_id);
 IF NOT EXISTS(SELECT 1 FROM public.profiles pr
 JOIN public.schoolnet_school_memberships m ON m.user_id=pr.id AND m.school_id=c.school_id
 WHERE pr.id=c.approver_id AND pr.role::text='school_admin' AND m.member_role='school_admin'
 AND m.status='active' AND m.revoked_at IS NULL)
 OR NOT schoolnet_private.r25_ped_has_grant(c.school_id,c.approver_id,'decide')
 OR NOT schoolnet_private.r25_ped_has_grant(c.school_id,c.requester_id,'submit')
 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events e
 WHERE e.case_id=c.id AND e.school_id=c.school_id AND e.actor_id=c.approver_id AND e.r25_scope_id=c.r25_scope_id AND e.action='approval_granted' AND e.to_version=c.row_version)
 THEN RAISE EXCEPTION 'S4G6B_APPROVAL_REVOKED' USING ERRCODE='42501';END IF;
 s:=schoolnet_private.r25_ped_current_snapshot(c);
 IF c.document_revision<1 OR s.source_projection->'professional'->>'format' IS DISTINCT FROM 'SCHOOLNET_PROFESSIONAL_A4_V1' THEN RAISE EXCEPTION 'S4G6B25_FORMAT_REQUIRED' USING ERRCODE='42501';END IF;
 IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_class_principal_mandates d
 WHERE d.id::text=s.source_projection->>'principalMandateId' AND d.teacher_id=c.requester_id
 AND d.school_id=c.school_id AND d.class_id=c.class_id AND d.school_year_id=c.school_year_id
 AND schoolnet_private.s4g1_principal_effective(d.id))
 THEN RAISE EXCEPTION 'S4G6B_MANDATE_REVOKED' USING ERRCODE='42501';END IF;
 live:=schoolnet_private.r25_ped_package(c.school_id,c.period_id,c.class_id,c.student_id)->'source';
 IF encode(sha256(convert_to(live::text,'UTF8')),'hex') IS DISTINCT FROM s.source_digest
 THEN RAISE EXCEPTION 'S4G6B_OBSOLETE_SOURCE' USING ERRCODE='42501';END IF;
 RETURN jsonb_build_object('caseId',c.id,'schoolId',c.school_id,'schoolYearId',c.school_year_id,'classId',c.class_id,
 'periodId',c.period_id,'studentId',c.student_id,'snapshotId',s.id,'documentRevision',c.document_revision,
 'sourceDigest',s.source_digest,'projection',s.source_projection,'caseState',c.state);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_approved_source(uuid) FROM PUBLIC,anon,authenticated,service_role;
CREATE OR REPLACE FUNCTION schoolnet_private.r25_verify_approved_source(p_case uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; result jsonb;
BEGIN
 PERFORM schoolnet_private.s4g6b25_session(true);
 PERFORM schoolnet_private.s4g6b25_lock_sources();
 LOCK TABLE schoolnet_private.school_bulletin_r25_pedagogical_scopes,schoolnet_private.school_bulletin_publication_config_versions IN SHARE MODE NOWAIT;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case FOR SHARE;
 IF NOT FOUND OR c.approver_id IS DISTINCT FROM auth.uid() THEN RAISE EXCEPTION 'R25_PED_SCOPE_DENIED' USING ERRCODE='42501';END IF;
 SELECT x.* INTO s FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes x JOIN schoolnet_private.school_bulletin_publication_config_versions v ON v.id=x.configuration_id AND v.school_id=x.school_id WHERE x.id=c.r25_scope_id AND x.school_id=c.school_id AND x.school_year_id=c.school_year_id AND x.period_id=c.period_id AND x.class_id=c.class_id AND x.student_id=c.student_id AND x.teacher_id=c.requester_id AND x.approver_id=c.approver_id ORDER BY v.version DESC LIMIT 1;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_PED_SCOPE_DENIED' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM auth.users WHERE id IN(s.teacher_id,s.approver_id) ORDER BY id FOR SHARE;
 IF NOT schoolnet_private.r25_ped_valid(s) THEN RAISE EXCEPTION 'R25_PED_SCOPE_DENIED' USING ERRCODE='42501';END IF;
 result:=schoolnet_private.r25_ped_approved_source(c.id);
 IF result->'projection'->>'principalMandateId' IS DISTINCT FROM s.principal_id::text OR s.valid_until<=clock_timestamp() THEN RAISE EXCEPTION 'R25_PED_SCOPE_DENIED' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN result;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_verify_approved_source(uuid) FROM PUBLIC,anon,authenticated,service_role;

-- First professional dossier, revision 1, no fake previous revision.
-- Case snapshot and two causal events are one transaction. No JSON JS roundtrip.
CREATE FUNCTION schoolnet_private.r25_ped_submit(p_school uuid,p_period uuid,p_class uuid,p_student uuid,p_key text,p_expected_digest text,p_ack_unknown boolean)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; pol uuid; snap uuid; pkg jsonb; stamped timestamptz; k text;
BEGIN
 IF p_key IS NULL OR char_length(p_key) NOT BETWEEN 8 AND 100 OR p_expected_digest IS NULL OR p_expected_digest !~ '^[0-9a-f]{64}$' OR p_ack_unknown IS NULL THEN RAISE EXCEPTION 'R25_PED_SUBMIT_INVALID' USING ERRCODE='22023';END IF;
 s:=schoolnet_private.r25_ped_writer_scope(p_school,p_period,p_class,p_student,'teacher',false);
 SELECT id INTO pol FROM schoolnet_private.school_bulletin_v2_policy_versions WHERE r25_scope_id=s.id AND status='approved' AND required_fields='["subject_appreciations","general_appreciation"]'::jsonb;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_PED_POLICY_REQUIRED' USING ERRCODE='42501';END IF;
 pkg:=schoolnet_private.r25_ped_package(p_school,p_period,p_class,p_student);
 IF pkg->>'state' IS DISTINCT FROM 'ready' OR pkg->>'digest' IS DISTINCT FROM p_expected_digest OR pkg->'source'->>'principalMandateId' IS DISTINCT FROM s.principal_id::text THEN RAISE EXCEPTION 'R25_PED_SOURCE_CHANGED' USING ERRCODE='PT409';END IF;
 IF (pkg->'source'->'professional'->'attendance'->>'state'='no_sessions') IS DISTINCT FROM p_ack_unknown THEN RAISE EXCEPTION 'R25_PED_ATTENDANCE_ACK' USING ERRCODE='22023';END IF;
 k:='r25-open:'||p_key;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE r25_scope_id=s.id FOR UPDATE;
 IF FOUND THEN
  IF c.state='submitted' AND c.row_version=2 AND c.open_key=k AND c.requester_id=auth.uid() AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_snapshots WHERE id=c.snapshot_id AND r25_scope_id=s.id AND source_digest=p_expected_digest) AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND r25_scope_id=s.id AND action='review_submitted' AND idempotency_key='r25-submit:'||p_key AND to_version=2)
  THEN PERFORM schoolnet_private.r25_ped_writer_finish(s);RETURN jsonb_build_object('caseId',c.id,'state',c.state,'version',c.row_version,'replayed',true);END IF;
  RAISE EXCEPTION 'R25_PED_CASE_EXISTS' USING ERRCODE='PT409';
 END IF;
 INSERT INTO schoolnet_private.school_bulletin_v2_snapshots(r25_scope_id,school_id,school_year_id,class_id,period_id,student_id,policy_id,source_projection,source_digest,document_revision)
 VALUES(s.id,s.school_id,s.school_year_id,s.class_id,s.period_id,s.student_id,pol,pkg->'source',pkg->>'digest',1) RETURNING id INTO snap;
 INSERT INTO schoolnet_private.school_bulletin_v2_cases(r25_scope_id,school_id,school_year_id,class_id,period_id,student_id,snapshot_id,state,requester_id,row_version,open_key,document_revision)
 VALUES(s.id,s.school_id,s.school_year_id,s.class_id,s.period_id,s.student_id,snap,'submitted',s.teacher_id,2,k,1) RETURNING * INTO c;
 stamped:=clock_timestamp();
 INSERT INTO schoolnet_private.school_bulletin_v2_events(r25_scope_id,school_id,case_id,actor_id,action,from_state,to_state,from_version,to_version,idempotency_key,created_at)
 VALUES(s.id,s.school_id,c.id,s.teacher_id,'case_opened','none','draft',0,1,k,stamped),
 (s.id,s.school_id,c.id,s.teacher_id,'review_submitted','draft','submitted',1,2,'r25-submit:'||p_key,stamped+interval '1 microsecond');
 PERFORM schoolnet_private.r25_ped_writer_finish(s);
 RETURN jsonb_build_object('caseId',c.id,'state',c.state,'version',c.row_version,'replayed',false);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_submit(uuid,uuid,uuid,uuid,text,text,boolean) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_ped_approve(p_case uuid,p_version integer,p_key text,p_expected_digest text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; snap schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE; pkg jsonb; k text;
BEGIN
 IF p_version IS DISTINCT FROM 2 OR p_key IS NULL OR char_length(p_key) NOT BETWEEN 8 AND 100 OR p_expected_digest IS NULL OR p_expected_digest !~ '^[0-9a-f]{64}$' THEN RAISE EXCEPTION 'R25_PED_APPROVE_INVALID' USING ERRCODE='22023';END IF;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case AND r25_scope_id IS NOT NULL;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_PED_WRITE_DENIED' USING ERRCODE='42501';END IF;
 s:=schoolnet_private.r25_ped_writer_scope(c.school_id,c.period_id,c.class_id,c.student_id,'approver',false);
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case AND r25_scope_id=s.id FOR UPDATE;
 IF NOT FOUND OR c.requester_id IS DISTINCT FROM s.teacher_id OR c.requester_id=auth.uid() THEN RAISE EXCEPTION 'R25_PED_WRITE_DENIED' USING ERRCODE='42501';END IF;
 snap:=schoolnet_private.r25_ped_current_snapshot(c);
 pkg:=schoolnet_private.r25_ped_package(c.school_id,c.period_id,c.class_id,c.student_id);
 IF pkg->>'state' IS DISTINCT FROM 'ready' OR pkg->>'digest' IS DISTINCT FROM p_expected_digest OR snap.source_digest IS DISTINCT FROM p_expected_digest OR (pkg->'source') IS DISTINCT FROM snap.source_projection THEN RAISE EXCEPTION 'R25_PED_SOURCE_CHANGED' USING ERRCODE='PT409';END IF;
 k:='r25-approve:'||p_key;
 IF c.state='approved' AND c.row_version=3 AND c.approver_id=auth.uid() AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND r25_scope_id=s.id AND action='approval_granted' AND idempotency_key=k AND from_version=2 AND to_version=3) THEN PERFORM schoolnet_private.r25_ped_writer_finish(s);RETURN jsonb_build_object('caseId',c.id,'state',c.state,'version',c.row_version,'replayed',true);END IF;
 IF c.state<>'submitted' OR c.row_version<>p_version OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND r25_scope_id=s.id AND action='review_submitted' AND actor_id=s.teacher_id AND to_version=2) THEN RAISE EXCEPTION 'R25_PED_CASE_CHANGED' USING ERRCODE='PT409';END IF;
 UPDATE schoolnet_private.school_bulletin_v2_cases SET state='approved',approver_id=auth.uid(),row_version=3,updated_at=clock_timestamp() WHERE id=c.id;
 INSERT INTO schoolnet_private.school_bulletin_v2_events(r25_scope_id,school_id,case_id,actor_id,action,from_state,to_state,from_version,to_version,idempotency_key,created_at)
 VALUES(s.id,c.school_id,c.id,auth.uid(),'approval_granted','submitted','approved',2,3,k,GREATEST(clock_timestamp(),(SELECT max(created_at)+interval '1 microsecond' FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id)));
 PERFORM schoolnet_private.r25_ped_writer_finish(s);
 RETURN jsonb_build_object('caseId',c.id,'state','approved','version',3,'replayed',false);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_approve(uuid,integer,text,text) FROM PUBLIC,anon,authenticated,service_role;
-- G4: outer COMMIT


-- G4 CHECKPOINT 04 / 98fb3ee89432b0814a77384577355a1b349db29c / supabase/proposals/r25f1a_scope_admin_CANDIDATE_ONLY.sql
-- R2.5-F.1-A SCOPE ADMIN — CANDIDATE ONLY.
-- Install in dependency order. No hosted migration, grants, or UI activation.
-- G4: outer BEGIN
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';
-- Private helper for nominated Super Admin ONLY. Suspended schools remain
-- readable for supervision, emergency withdrawal and family revocation.
CREATE FUNCTION schoolnet_private.r25_admin_context(p_school uuid,p_active boolean,p_write boolean)
RETURNS void LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET lock_timeout='2s' AS $f$
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 IF auth.jwt()->>'role' IS DISTINCT FROM 'authenticated' OR current_setting('role',true) IS DISTINCT FROM 'authenticated' OR auth.uid() IS NULL OR p_school IS NULL OR p_active IS NULL OR p_write IS NULL THEN RAISE EXCEPTION 'R25_ADMIN_DENIED' USING ERRCODE='42501';END IF;
 IF p_active THEN
  PERFORM schoolnet_private.r25_config_scope(p_school,true,p_write);
 ELSE
  PERFORM schoolnet_private.s4g6b25_session(true);
  PERFORM 1 FROM auth.users WHERE id=auth.uid() AND email_confirmed_at IS NOT NULL AND NOT coalesce(is_anonymous,false) FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'R25_ADMIN_DENIED' USING ERRCODE='42501';END IF;
  PERFORM 1 FROM public.profiles WHERE id=auth.uid() AND role::text='admin' FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'R25_ADMIN_DENIED' USING ERRCODE='42501';END IF;
  IF p_write THEN PERFORM 1 FROM public.schoolnet_schools WHERE id=p_school FOR UPDATE;
  ELSE PERFORM 1 FROM public.schoolnet_schools WHERE id=p_school FOR SHARE;END IF;
  IF NOT FOUND THEN RAISE EXCEPTION 'R25_ADMIN_DENIED' USING ERRCODE='42501';END IF;
 END IF;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_admin_context(uuid,boolean,boolean) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_api_admin_open_scope(p_school uuid,p_period uuid,p_class uuid,p_student uuid,p_principal uuid,p_approver uuid,p_configuration_version integer,p_days integer,p_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE sid uuid; policy_id uuid; s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE;
BEGIN
 PERFORM schoolnet_private.r25_admin_context(p_school,true,true);
 -- Serialize scope and policy creation. Failure of either rolls back both.
 PERFORM schoolnet_private.s4g6b25_lock_sources();
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes existing JOIN schoolnet_private.school_bulletin_publication_config_versions v ON v.id=existing.configuration_id AND v.school_id=existing.school_id WHERE existing.school_id=p_school AND v.version=p_configuration_version) THEN RAISE EXCEPTION 'R25_ADMIN_SCOPE_EXISTS' USING ERRCODE='PT409';END IF;
 sid:=schoolnet_private.r25_register_ped_scope(p_school,p_period,p_class,p_student,p_principal,p_approver,p_configuration_version,p_days,p_reason);
 policy_id:=schoolnet_private.r25_ped_activate_policy(p_school,sid);
 SELECT * INTO STRICT s FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes WHERE id=sid AND school_id=p_school;
 RETURN jsonb_build_object('schoolId',p_school,'scopeId',sid,'policyId',policy_id,'configurationVersion',p_configuration_version,'validUntil',s.valid_until,'specimenOnly',true);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_admin_open_scope(uuid,uuid,uuid,uuid,uuid,uuid,integer,integer,text) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_admin_open_scope(p_school uuid,p_period uuid,p_class uuid,p_student uuid,p_principal uuid,p_approver uuid,p_configuration_version integer,p_days integer,p_reason text)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_admin_open_scope(p_school,p_period,p_class,p_student,p_principal,p_approver,p_configuration_version,p_days,p_reason);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_admin_open_scope(uuid,uuid,uuid,uuid,uuid,uuid,integer,integer,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_api_admin_scope_list(p_school uuid,p_after uuid,p_limit integer)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE result jsonb;
BEGIN
 PERFORM schoolnet_private.r25_admin_context(p_school,false,false);
 IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 50 THEN RAISE EXCEPTION 'R25_ADMIN_LIST_INVALID' USING ERRCODE='22023';END IF;
 SELECT coalesce(jsonb_agg(x.item ORDER BY x.id),'[]'::jsonb) INTO result FROM (
  SELECT s.id,jsonb_build_object('scopeId',s.id,'schoolId',s.school_id,'configurationId',v.id,'configurationVersion',v.version,'mode',v.mode,'schoolYearId',s.school_year_id,'classId',s.class_id,'periodId',s.period_id,'studentId',s.student_id,'principalId',s.principal_id,'teacherId',s.teacher_id,'approverId',s.approver_id,'studentName',student.full_name,'className',klass.name,'periodName',gp.name,'schoolYearName',yr.name,'validUntil',s.valid_until,'scopeValid',schoolnet_private.r25_ped_valid(s),'policyId',(SELECT id FROM schoolnet_private.school_bulletin_v2_policy_versions WHERE r25_scope_id=s.id),'caseId',c.id,'caseVersion',c.row_version,'caseState',c.state,'specimenOnly',true) AS item
  FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes s JOIN schoolnet_private.school_bulletin_publication_config_versions v ON v.id=s.configuration_id AND v.school_id=s.school_id
  JOIN public.profiles student ON student.id=s.student_id
  JOIN public.classes klass ON klass.id=s.class_id AND klass.school_id=s.school_id AND klass.school_year_id=s.school_year_id
  JOIN public.school_years yr ON yr.id=s.school_year_id
  JOIN schoolnet_private.school_grading_periods gp ON gp.id=s.period_id AND gp.school_id=s.school_id AND gp.school_year_id=s.school_year_id
  LEFT JOIN schoolnet_private.school_bulletin_v2_cases c ON c.r25_scope_id=s.id AND c.school_id=s.school_id
  WHERE s.school_id=p_school AND (p_after IS NULL OR s.id>p_after) ORDER BY s.id LIMIT p_limit
 ) x;
 RETURN result;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_admin_scope_list(uuid,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_admin_scope_list(p_school uuid,p_after uuid,p_limit integer)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_admin_scope_list(p_school,p_after,p_limit);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_admin_scope_list(uuid,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
-- G4: outer COMMIT


-- G4 CHECKPOINT 05 / 8d1c825628748fce58358597590e0c41dd274c64 / supabase/proposals/r25f1b1_scope_discovery_CANDIDATE_ONLY.sql
-- R2.5-F.1-B.1 CANDIDATE ONLY: bounded read-only eligibility discovery.
-- G4: outer BEGIN
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';

-- Shortlist only. The original opening transaction revalidates everything.
CREATE FUNCTION schoolnet_private.r25_admin_discovery_contexts(p_school uuid,p_configuration_version integer,p_curriculum uuid,p_after uuid,p_limit integer)
RETURNS TABLE(curriculum_id uuid,school_year_id uuid,class_id uuid,period_id uuid,principal_id uuid,teacher_id uuid,subject_count integer)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 WITH config AS MATERIALIZED (
 SELECT v.id,v.version FROM schoolnet_private.school_bulletin_publication_config_versions v WHERE v.school_id=p_school ORDER BY v.version DESC LIMIT 1
 ), contexts AS (
 SELECT cu.id AS curriculum_id,cu.school_year_id,cu.class_id,cu.period_id,d.id AS principal_id,d.teacher_id,
 (SELECT count(*)::integer FROM schoolnet_private.school_official_curriculum_subjects cs WHERE cs.curriculum_id=cu.id) AS subject_count
 FROM config cfg
 JOIN schoolnet_private.school_official_curricula cu ON cu.school_id=p_school AND cu.status='approved'
 JOIN public.classes k ON k.id=cu.class_id AND k.school_id=cu.school_id AND k.school_year_id=cu.school_year_id AND k.learning_context='school'
 JOIN schoolnet_private.school_grading_periods gp ON gp.id=cu.period_id AND gp.school_id=cu.school_id AND gp.school_year_id=cu.school_year_id
 JOIN schoolnet_private.school_class_principal_mandates d ON d.school_id=cu.school_id AND d.class_id=cu.class_id AND d.school_year_id=cu.school_year_id AND d.revoked_at IS NULL
 JOIN auth.users u ON u.id=d.teacher_id AND u.deleted_at IS NULL AND (u.banned_until IS NULL OR u.banned_until<statement_timestamp()) AND NOT coalesce(u.is_anonymous,false) AND u.email_confirmed_at IS NOT NULL
 WHERE cfg.version=p_configuration_version AND p_school<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid
 AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes ps WHERE ps.school_id=p_school AND ps.configuration_id=cfg.id)
 AND (p_curriculum IS NULL OR cu.id=p_curriculum) AND (p_after IS NULL OR cu.id>p_after)
 AND (SELECT count(*) FROM schoolnet_private.school_official_curricula c2 WHERE c2.school_id=cu.school_id AND c2.school_year_id=cu.school_year_id AND c2.class_id=cu.class_id AND c2.period_id=cu.period_id AND c2.status='approved')=1
 AND (SELECT count(*) FROM schoolnet_private.school_class_principal_mandates d2 WHERE d2.school_id=cu.school_id AND d2.class_id=cu.class_id AND d2.school_year_id=cu.school_year_id AND d2.revoked_at IS NULL)=1
 AND schoolnet_private.s4g1_principal_effective(d.id)
 AND NOT EXISTS (
 SELECT 1 FROM schoolnet_private.school_official_curriculum_subjects cs WHERE cs.curriculum_id=cu.id
 AND ((SELECT count(*) FROM public.schoolnet_school_teacher_subject_assignments a WHERE a.school_id=cu.school_id AND a.school_year_id=cu.school_year_id AND a.class_id=cu.class_id AND a.subject_id=cs.subject_id AND a.status='active' AND a.revoked_at IS NULL)<>1
 OR NOT EXISTS(SELECT 1 FROM public.schoolnet_school_teacher_subject_assignments a JOIN public.academic_subjects sub ON sub.id=a.subject_id AND sub.is_active AND (sub.school_id IS NULL OR sub.school_id=cu.school_id)
 WHERE a.school_id=cu.school_id AND a.school_year_id=cu.school_year_id AND a.class_id=cu.class_id AND a.subject_id=cs.subject_id AND a.teacher_id=d.teacher_id AND a.status='active' AND a.revoked_at IS NULL AND (d.assignment_snapshot->>a.id::text)::timestamptz=a.assigned_at))
 )
 )
 SELECT x.curriculum_id,x.school_year_id,x.class_id,x.period_id,x.principal_id,x.teacher_id,x.subject_count
 FROM contexts x WHERE x.subject_count BETWEEN 1 AND 2 ORDER BY x.curriculum_id LIMIT p_limit;
$f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_admin_discovery_contexts(uuid,integer,uuid,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION schoolnet_private.r25_api_admin_context_options(p_school uuid,p_configuration_version integer,p_after uuid,p_limit integer)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE result jsonb;
BEGIN
 PERFORM schoolnet_private.r25_admin_context(p_school,true,false);
 IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 50 THEN RAISE EXCEPTION 'R25_ADMIN_LIST_INVALID' USING ERRCODE='22023';END IF;
 IF p_configuration_version IS NULL OR p_configuration_version<1 THEN RAISE EXCEPTION 'R25_ADMIN_LIST_INVALID' USING ERRCODE='22023';END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('curriculumId',x.curriculum_id,'schoolId',p_school,'configurationVersion',p_configuration_version,'schoolYearId',x.school_year_id,'classId',x.class_id,'periodId',x.period_id,'principalId',x.principal_id,'teacherId',x.teacher_id,'teacherName',coalesce(nullif(btrim(pr.full_name),''),'Enseignant sans nom renseigné'),'schoolYearName',yr.name,'className',k.name,'periodName',gp.name,'subjectCount',x.subject_count,'specimenOnly',true) ORDER BY x.curriculum_id),'[]'::jsonb) INTO result
 FROM schoolnet_private.r25_admin_discovery_contexts(p_school,p_configuration_version,NULL,p_after,p_limit) x
 JOIN public.school_years yr ON yr.id=x.school_year_id JOIN public.classes k ON k.id=x.class_id
 JOIN schoolnet_private.school_grading_periods gp ON gp.id=x.period_id JOIN public.profiles pr ON pr.id=x.teacher_id;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN result;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_admin_context_options(uuid,integer,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_admin_context_options(p_school uuid,p_configuration_version integer,p_after uuid,p_limit integer)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_admin_context_options(p_school,p_configuration_version,p_after,p_limit);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_admin_context_options(uuid,integer,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION schoolnet_private.r25_api_admin_student_options(p_school uuid,p_configuration_version integer,p_curriculum uuid,p_principal uuid,p_after uuid,p_limit integer)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE result jsonb; ctx record;
BEGIN
 PERFORM schoolnet_private.r25_admin_context(p_school,true,false);
 IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 50 THEN RAISE EXCEPTION 'R25_ADMIN_LIST_INVALID' USING ERRCODE='22023';END IF;
 IF p_configuration_version IS NULL OR p_configuration_version<1 OR p_curriculum IS NULL OR p_principal IS NULL THEN RAISE EXCEPTION 'R25_ADMIN_LIST_INVALID' USING ERRCODE='22023';END IF;
 SELECT * INTO ctx FROM schoolnet_private.r25_admin_discovery_contexts(p_school,p_configuration_version,p_curriculum,NULL,1);
 IF NOT FOUND OR ctx.principal_id IS DISTINCT FROM p_principal THEN RAISE EXCEPTION 'R25_ADMIN_SCOPE_MISMATCH' USING ERRCODE='42501';END IF;
 SELECT coalesce(jsonb_agg(x.item ORDER BY x.id),'[]'::jsonb) INTO result FROM (
 SELECT pr.id,jsonb_build_object('studentId',pr.id,'schoolId',p_school,'curriculumId',p_curriculum,'principalId',p_principal,'studentName',coalesce(nullif(btrim(pr.full_name),''),'Élève sans nom renseigné'),'specimenOnly',true) AS item
 FROM public.profiles pr JOIN auth.users u ON u.id=pr.id AND u.deleted_at IS NULL AND (u.banned_until IS NULL OR u.banned_until<statement_timestamp()) AND NOT coalesce(u.is_anonymous,false) AND u.email_confirmed_at IS NOT NULL
 JOIN public.schoolnet_school_student_class_assignments a ON a.student_id=pr.id AND a.school_id=p_school AND a.school_year_id=ctx.school_year_id AND a.class_id=ctx.class_id AND a.status='active' AND a.revoked_at IS NULL
 WHERE pr.role::text='student' AND (p_after IS NULL OR pr.id>p_after) AND schoolnet_private.s4g4_student_current(p_school,ctx.class_id,ctx.school_year_id,pr.id)
 ORDER BY pr.id LIMIT p_limit
 ) x;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN result;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_admin_student_options(uuid,integer,uuid,uuid,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_admin_student_options(p_school uuid,p_configuration_version integer,p_curriculum uuid,p_principal uuid,p_after uuid,p_limit integer)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_admin_student_options(p_school,p_configuration_version,p_curriculum,p_principal,p_after,p_limit);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_admin_student_options(uuid,integer,uuid,uuid,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION schoolnet_private.r25_api_admin_staff_options(p_school uuid,p_after uuid,p_limit integer)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE result jsonb;
BEGIN
 PERFORM schoolnet_private.r25_admin_context(p_school,true,false);
 IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 50 THEN RAISE EXCEPTION 'R25_ADMIN_LIST_INVALID' USING ERRCODE='22023';END IF;
 SELECT coalesce(jsonb_agg(x.item ORDER BY x.id),'[]'::jsonb) INTO result FROM (
 SELECT pr.id,jsonb_build_object('userId',pr.id,'schoolId',p_school,'name',coalesce(nullif(btrim(pr.full_name),''),'Administrateur sans nom renseigné'),'specimenOnly',true) AS item
 FROM public.profiles pr JOIN auth.users u ON u.id=pr.id AND u.deleted_at IS NULL AND (u.banned_until IS NULL OR u.banned_until<statement_timestamp()) AND NOT coalesce(u.is_anonymous,false) AND u.email_confirmed_at IS NOT NULL
 JOIN public.schoolnet_school_memberships m ON m.user_id=pr.id AND m.school_id=p_school AND m.member_role='school_admin' AND m.status='active' AND m.revoked_at IS NULL AND m.assigned_at IS NOT NULL
 WHERE pr.role::text='school_admin' AND (p_after IS NULL OR pr.id>p_after)
 AND (SELECT count(*) FROM public.schoolnet_school_memberships m2 WHERE m2.user_id=pr.id AND m2.school_id=p_school AND m2.member_role='school_admin' AND m2.status='active' AND m2.revoked_at IS NULL)=1
 ORDER BY pr.id LIMIT p_limit
 ) x;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN result;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_admin_staff_options(uuid,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_admin_staff_options(p_school uuid,p_after uuid,p_limit integer)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_admin_staff_options(p_school,p_after,p_limit);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_admin_staff_options(uuid,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
-- G4: outer COMMIT


-- G4 CHECKPOINT 06 / dcf7c780ac58f98ece3320e787d51fe9f6ab536d / supabase/proposals/r25f2a_pedagogical_api_CANDIDATE_ONLY.sql
-- R2.5-F.2-A CANDIDATE ONLY: original-session pedagogical RPCs, initial revision.
-- Depends on R25B and R25C2B2A/B. Release after C2B2C (closure-aware validity).
-- No new tables, role grants, source formula, renderer, or legacy changes.
-- G4: outer BEGIN
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';

CREATE FUNCTION schoolnet_private.r25_ped_api_actor()
RETURNS text LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
DECLARE actor_role text;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' OR current_setting('role',true) IS DISTINCT FROM 'authenticated' OR auth.jwt()->>'role' IS DISTINCT FROM 'authenticated' OR auth.uid() IS NULL THEN RAISE EXCEPTION 'R25_PED_API_DENIED' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.s4g6b25_session(true);
 PERFORM 1 FROM auth.users u WHERE u.id=auth.uid() AND u.email_confirmed_at IS NOT NULL AND NOT coalesce(u.is_anonymous,false) FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_PED_API_DENIED' USING ERRCODE='42501';END IF;
 SELECT p.role::text INTO actor_role FROM public.profiles p WHERE p.id=auth.uid() FOR SHARE;
 IF actor_role IS NULL OR actor_role NOT IN ('teacher','school_admin') THEN RAISE EXCEPTION 'R25_PED_API_DENIED' USING ERRCODE='42501';END IF;
 RETURN CASE actor_role WHEN 'teacher' THEN 'teacher' ELSE 'approver' END;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_api_actor() FROM PUBLIC,anon,authenticated,service_role;

-- Resolve the exact scope by immutable ID and actual actor. All commands
-- derive the entire student/class/period tuple server-side, never a caller's
-- alleged actor, role, curriculum, or source projection.
CREATE FUNCTION schoolnet_private.r25_ped_api_scope(p_school uuid,p_scope uuid,p_required_role text,p_preparation boolean)
RETURNS schoolnet_private.school_bulletin_r25_pedagogical_scopes LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE actor_role text; s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; checked schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE;
BEGIN
 actor_role:=schoolnet_private.r25_ped_api_actor();
 IF p_school IS NULL OR p_scope IS NULL OR p_preparation IS NULL OR (p_required_role IS NOT NULL AND p_required_role IS DISTINCT FROM actor_role) THEN RAISE EXCEPTION 'R25_PED_API_DENIED' USING ERRCODE='42501';END IF;
 SELECT x.* INTO s FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes x WHERE x.id=p_scope AND x.school_id=p_school AND auth.uid()=CASE actor_role WHEN 'teacher' THEN x.teacher_id ELSE x.approver_id END;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_PED_API_DENIED' USING ERRCODE='42501';END IF;
 checked:=schoolnet_private.r25_ped_writer_scope(s.school_id,s.period_id,s.class_id,s.student_id,actor_role,p_preparation);
 IF checked.id IS DISTINCT FROM p_scope OR checked.configuration_id IS DISTINCT FROM s.configuration_id OR checked.school_year_id IS DISTINCT FROM s.school_year_id THEN RAISE EXCEPTION 'R25_PED_API_DENIED' USING ERRCODE='42501';END IF;
 RETURN checked;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_api_scope(uuid,uuid,text,boolean) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION schoolnet_private.r25_api_pedagogical_list(p_school uuid,p_after uuid,p_limit integer)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE actor_role text; result jsonb;
BEGIN
 actor_role:=schoolnet_private.r25_ped_api_actor();
 IF p_school IS NULL OR p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 50 THEN RAISE EXCEPTION 'R25_PED_API_INVALID' USING ERRCODE='22023';END IF;
 SELECT coalesce(jsonb_agg(x.item ORDER BY x.id),'[]'::jsonb) INTO result FROM (
 SELECT s.id,jsonb_build_object('scopeId',s.id,'schoolId',s.school_id,'schoolYearId',s.school_year_id,'classId',s.class_id,'periodId',s.period_id,'studentId',s.student_id,'studentName',coalesce(nullif(btrim(pr.full_name),''),'Nom non renseigné'),'className',k.name,'periodName',gp.name,'schoolYearName',yr.name,'actorRole',actor_role,'validUntil',s.valid_until,'caseId',c.id,'caseVersion',c.row_version,'caseState',c.state,'specimenOnly',true) AS item
 FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes s JOIN public.profiles pr ON pr.id=s.student_id
 JOIN public.classes k ON k.id=s.class_id AND k.school_id=s.school_id AND k.school_year_id=s.school_year_id
 JOIN public.school_years yr ON yr.id=s.school_year_id
 JOIN schoolnet_private.school_grading_periods gp ON gp.id=s.period_id AND gp.school_id=s.school_id AND gp.school_year_id=s.school_year_id
 LEFT JOIN schoolnet_private.school_bulletin_v2_cases c ON c.r25_scope_id=s.id AND c.school_id=s.school_id AND c.document_revision=1
 WHERE s.school_id=p_school AND auth.uid()=CASE actor_role WHEN 'teacher' THEN s.teacher_id ELSE s.approver_id END AND (p_after IS NULL OR s.id>p_after) AND schoolnet_private.r25_ped_valid(s) AND s.valid_until>clock_timestamp()
 ORDER BY s.id LIMIT p_limit
 ) x;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN result;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_pedagogical_list(uuid,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_pedagogical_list(p_school uuid,p_after uuid,p_limit integer)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_pedagogical_list(p_school,p_after,p_limit);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_pedagogical_list(uuid,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION schoolnet_private.r25_api_pedagogical_read(p_school uuid,p_scope uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; frozen schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE;
 actor_role text; identity jsonb; council jsonb; subjects jsonb:='[]'::jsonb; own_subject jsonb; sub uuid; pkg jsonb; preview jsonb; submitted_digest text; matches boolean; policy_ready boolean;
BEGIN
 s:=schoolnet_private.r25_ped_api_scope(p_school,p_scope,NULL,false);
 actor_role:=CASE WHEN auth.uid()=s.teacher_id THEN 'teacher' ELSE 'approver' END;
 SELECT x.* INTO c FROM schoolnet_private.school_bulletin_v2_cases x WHERE x.r25_scope_id=s.id AND x.school_id=s.school_id;
 IF FOUND AND (c.document_revision<>1 OR c.state NOT IN ('submitted','approved')) THEN RAISE EXCEPTION 'R25_PED_API_CASE' USING ERRCODE='PT409';END IF;
 identity:=schoolnet_private.r25_ped_identity_read(s.school_id,s.period_id,s.class_id,s.student_id);
 council:=schoolnet_private.r25_ped_council_read(s.school_id,s.period_id,s.class_id,s.student_id);
 IF actor_role='teacher' THEN
  FOREACH sub IN ARRAY s.subject_ids LOOP
   own_subject:=schoolnet_private.r25_ped_subject_read(s.school_id,s.period_id,s.class_id,s.student_id,sub);
   IF jsonb_array_length(own_subject->'subjects')<>1 THEN RAISE EXCEPTION 'R25_PED_API_CASE' USING ERRCODE='42501';END IF;
   subjects:=subjects||(own_subject->'subjects');
  END LOOP;
 ELSE
  subjects:=schoolnet_private.r25_ped_subject_read(s.school_id,s.period_id,s.class_id,s.student_id,NULL)->'subjects';
 END IF;
 IF jsonb_array_length(subjects) IS DISTINCT FROM cardinality(s.subject_ids) THEN RAISE EXCEPTION 'R25_PED_API_CASE' USING ERRCODE='42501';END IF;
 -- Read controls from the existing kernel, but disable all preparation
 -- actions once a case exists. Never let a stale preview imply edit rights.
 IF c.id IS NOT NULL THEN
  identity:=jsonb_set(identity,'{identity,canEdit}','false'::jsonb);
  council:=council||jsonb_build_object('canPropose',false,'canConfirm',false,'canReturn',false);
  SELECT coalesce(jsonb_agg(v.item||jsonb_build_object('canSign',false,'canRevoke',false) ORDER BY v.ordinality),'[]'::jsonb) INTO subjects FROM jsonb_array_elements(subjects) WITH ORDINALITY v(item,ordinality);
 END IF;
 pkg:=schoolnet_private.r25_ped_package(s.school_id,s.period_id,s.class_id,s.student_id);
 policy_ready:=EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_policy_versions p WHERE p.r25_scope_id=s.id AND p.school_id=s.school_id AND p.status='approved' AND p.required_fields='["subject_appreciations","general_appreciation"]'::jsonb);
 IF c.id IS NOT NULL THEN
  frozen:=schoolnet_private.r25_ped_current_snapshot(c);
  submitted_digest:=frozen.source_digest;
  matches:=coalesce(pkg->>'state'='ready' AND pkg->>'digest'=frozen.source_digest AND pkg->'source'=frozen.source_projection,false);
  preview:=frozen.source_projection;
 ELSE
  submitted_digest:=NULL;matches:=NULL;preview:=pkg->'source';
 END IF;
 -- The preview is the exact marked learner's projection, never raw
 -- attendance rows, classmate identities, photo bytes, or privileged paths.
 PERFORM schoolnet_private.r25_ped_writer_finish(s);
 RETURN jsonb_build_object('scopeId',s.id,'schoolId',s.school_id,'schoolYearId',s.school_year_id,'classId',s.class_id,'periodId',s.period_id,'studentId',s.student_id,'actorRole',actor_role,'validUntil',s.valid_until,'caseId',c.id,'caseVersion',c.row_version,'caseState',c.state,'packageState',pkg->>'state','liveDigest',pkg->>'digest','submittedDigest',submitted_digest,'sourceMatches',matches,'policyReady',policy_ready,'identity',identity,'subjects',subjects,'council',council,'preview',preview,'requiresAttendanceAck',coalesce(pkg->'source'->'professional'->'attendance'->>'state'='no_sessions',false),'canSubmit',coalesce(actor_role='teacher' AND c.id IS NULL AND policy_ready AND pkg->>'state'='ready',false),'canApprove',coalesce(actor_role='approver' AND c.state='submitted' AND c.row_version=2 AND policy_ready AND matches,false),'specimenOnly',true);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_pedagogical_read(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_pedagogical_read(p_school uuid,p_scope uuid)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_pedagogical_read(p_school,p_scope);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_pedagogical_read(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION schoolnet_private.r25_api_pedagogical_identity_write(p_school uuid,p_scope uuid,p_expected uuid,p_data jsonb,p_photo_action text,p_photo_base64 text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; result jsonb;
BEGIN
 s:=schoolnet_private.r25_ped_api_scope(p_school,p_scope,'approver',true);
 IF p_data IS NULL OR octet_length(convert_to(p_data::text,'UTF8'))>16384 OR (p_photo_base64 IS NOT NULL AND char_length(p_photo_base64)>174764) THEN RAISE EXCEPTION 'R25_PED_API_INVALID' USING ERRCODE='22023';END IF;
 result:=schoolnet_private.r25_ped_identity_write(s.school_id,s.period_id,s.class_id,s.student_id,p_expected,p_data,p_photo_action,p_photo_base64);
 RETURN result||jsonb_build_object('scopeId',s.id,'specimenOnly',true);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_pedagogical_identity_write(uuid,uuid,uuid,jsonb,text,text) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_pedagogical_identity_write(p_school uuid,p_scope uuid,p_expected uuid,p_data jsonb,p_photo_action text,p_photo_base64 text)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_pedagogical_identity_write(p_school,p_scope,p_expected,p_data,p_photo_action,p_photo_base64);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_pedagogical_identity_write(uuid,uuid,uuid,jsonb,text,text) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION schoolnet_private.r25_api_pedagogical_subject_write(p_school uuid,p_scope uuid,p_subject uuid,p_action text,p_digest text,p_previous uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; result jsonb;
BEGIN
 s:=schoolnet_private.r25_ped_api_scope(p_school,p_scope,'teacher',true);
 IF p_subject IS NULL OR NOT (p_subject=ANY(s.subject_ids)) THEN RAISE EXCEPTION 'R25_PED_API_DENIED' USING ERRCODE='42501';END IF;
 result:=schoolnet_private.r25_ped_subject_write(s.school_id,s.period_id,s.class_id,s.student_id,p_subject,p_action,p_digest,p_previous);
 RETURN result||jsonb_build_object('scopeId',s.id,'subjectId',p_subject,'specimenOnly',true);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_pedagogical_subject_write(uuid,uuid,uuid,text,text,uuid) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_pedagogical_subject_write(p_school uuid,p_scope uuid,p_subject uuid,p_action text,p_digest text,p_previous uuid)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_pedagogical_subject_write(p_school,p_scope,p_subject,p_action,p_digest,p_previous);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_pedagogical_subject_write(uuid,uuid,uuid,text,text,uuid) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION schoolnet_private.r25_api_pedagogical_council_write(p_school uuid,p_scope uuid,p_action text,p_expected_event uuid,p_expected_digest text,p_decision jsonb,p_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; result jsonb;
BEGIN
 IF p_action IS NULL OR p_action NOT IN ('proposed','confirmed','returned') OR (p_decision IS NOT NULL AND octet_length(convert_to(p_decision::text,'UTF8'))>16384) OR (p_reason IS NOT NULL AND char_length(p_reason)>2000) THEN RAISE EXCEPTION 'R25_PED_API_INVALID' USING ERRCODE='22023';END IF;
 s:=schoolnet_private.r25_ped_api_scope(p_school,p_scope,CASE p_action WHEN 'proposed' THEN 'teacher' ELSE 'approver' END,true);
 result:=schoolnet_private.r25_ped_council_write(s.school_id,s.period_id,s.class_id,s.student_id,p_action,p_expected_event,p_expected_digest,p_decision,p_reason);
 RETURN result||jsonb_build_object('scopeId',s.id,'specimenOnly',true);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_pedagogical_council_write(uuid,uuid,text,uuid,text,jsonb,text) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_pedagogical_council_write(p_school uuid,p_scope uuid,p_action text,p_expected_event uuid,p_expected_digest text,p_decision jsonb,p_reason text)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_pedagogical_council_write(p_school,p_scope,p_action,p_expected_event,p_expected_digest,p_decision,p_reason);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_pedagogical_council_write(uuid,uuid,text,uuid,text,jsonb,text) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION schoolnet_private.r25_api_pedagogical_submit(p_school uuid,p_scope uuid,p_key text,p_expected_digest text,p_ack_unknown boolean)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; result jsonb;
BEGIN
 s:=schoolnet_private.r25_ped_api_scope(p_school,p_scope,'teacher',false);
 result:=schoolnet_private.r25_ped_submit(s.school_id,s.period_id,s.class_id,s.student_id,p_key,p_expected_digest,p_ack_unknown);
 RETURN result||jsonb_build_object('scopeId',s.id,'specimenOnly',true);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_pedagogical_submit(uuid,uuid,text,text,boolean) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_pedagogical_submit(p_school uuid,p_scope uuid,p_key text,p_expected_digest text,p_ack_unknown boolean)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_pedagogical_submit(p_school,p_scope,p_key,p_expected_digest,p_ack_unknown);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_pedagogical_submit(uuid,uuid,text,text,boolean) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION schoolnet_private.r25_api_pedagogical_approve(p_school uuid,p_scope uuid,p_case uuid,p_version integer,p_key text,p_expected_digest text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; result jsonb;
BEGIN
 s:=schoolnet_private.r25_ped_api_scope(p_school,p_scope,'approver',false);
 IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_cases c WHERE c.id=p_case AND c.r25_scope_id=s.id AND c.school_id=s.school_id AND c.document_revision=1) THEN RAISE EXCEPTION 'R25_PED_API_DENIED' USING ERRCODE='42501';END IF;
 result:=schoolnet_private.r25_ped_approve(p_case,p_version,p_key,p_expected_digest);
 RETURN result||jsonb_build_object('scopeId',s.id,'specimenOnly',true);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_pedagogical_approve(uuid,uuid,uuid,integer,text,text) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_pedagogical_approve(p_school uuid,p_scope uuid,p_case uuid,p_version integer,p_key text,p_expected_digest text)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_pedagogical_approve(p_school,p_scope,p_case,p_version,p_key,p_expected_digest);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_pedagogical_approve(uuid,uuid,uuid,integer,text,text) FROM PUBLIC,anon,authenticated,service_role;
-- G4: outer COMMIT


-- G4 CHECKPOINT 07 / 746bf675b5c274b91529d22b1bd59716fd5811d5 / supabase/proposals/r25f2b2_appreciations_CANDIDATE_ONLY.sql
-- R2.5-F.2-B.2-A CANDIDATE ONLY: reuse the append-only appreciation register.
-- Install after F2A and closure-aware C2B2C for release; disposable recipe
-- exercises the pre-publication chain before installing the closure layer.
-- No table/API grants, data rewrite, calculations, or historical PDF changes.
-- G4: outer BEGIN
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='60s';

ALTER TABLE schoolnet_private.school_bulletin_pedagogical_draft_events
 ADD COLUMN r25_scope_id uuid REFERENCES schoolnet_private.school_bulletin_r25_pedagogical_scopes(id) ON DELETE RESTRICT;

-- Original events remain unmarked. Once a tuple has been enrolled in R25,
-- no legacy writer may append to it, including after expiry/closure.
-- The fixed R2 pilot school cannot have a R25 scope and is unaffected.
-- The SHARE lock conflicts with concurrent scope registration; NOWAIT
-- avoids an inversion with the source-lock/advisory-lock order.
CREATE FUNCTION schoolnet_private.r25_appreciation_insert_guard()
RETURNS trigger LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; a record; prior uuid;
BEGIN
 IF NEW.r25_scope_id IS NULL THEN
  IF NEW.school_id='815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid THEN RETURN NEW;END IF;
  LOCK TABLE schoolnet_private.school_bulletin_r25_pedagogical_scopes IN SHARE MODE NOWAIT;
  IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes x WHERE x.school_id=NEW.school_id AND x.school_year_id=NEW.school_year_id AND x.class_id=NEW.class_id AND x.period_id=NEW.period_id AND x.student_id=NEW.student_id)
  THEN RAISE EXCEPTION 'R25_APPRECIATION_LEGACY_BLOCKED' USING ERRCODE='42501';END IF;
  RETURN NEW;
 END IF;
 s:=schoolnet_private.r25_ped_api_scope(NEW.school_id,NEW.r25_scope_id,'teacher',true);
 IF NEW.school_year_id IS DISTINCT FROM s.school_year_id OR NEW.class_id IS DISTINCT FROM s.class_id OR NEW.period_id IS DISTINCT FROM s.period_id OR NEW.student_id IS DISTINCT FROM s.student_id OR NEW.actor_id IS DISTINCT FROM s.teacher_id
 OR (NEW.subject_id IS NOT NULL AND NOT NEW.subject_id=ANY(s.subject_ids))
 THEN RAISE EXCEPTION 'R25_APPRECIATION_SCOPE' USING ERRCODE='42501';END IF;
 SELECT * INTO STRICT a FROM schoolnet_private.s4g4_draft_authority(s.school_id,s.period_id,s.class_id,s.student_id,NEW.subject_id);
 IF a.yr IS DISTINCT FROM s.school_year_id OR NEW.authority_stamp IS DISTINCT FROM a.stamp OR NEW.teacher_assignment_id IS DISTINCT FROM a.assignment_id OR NEW.principal_mandate_id IS DISTINCT FROM a.mandate_id OR (NEW.subject_id IS NULL AND a.mandate_id IS DISTINCT FROM s.principal_id)
 THEN RAISE EXCEPTION 'R25_APPRECIATION_AUTHORITY' USING ERRCODE='42501';END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(s.school_id::text||':'||s.period_id::text||':'||s.class_id::text||':'||s.student_id::text||':'||coalesce(NEW.subject_id::text,'general')||':'||s.teacher_id::text,84004));
 SELECT e.id INTO prior FROM schoolnet_private.school_bulletin_pedagogical_draft_events e WHERE e.school_id=s.school_id AND e.school_year_id=s.school_year_id AND e.class_id=s.class_id AND e.period_id=s.period_id AND e.student_id=s.student_id AND e.actor_id=s.teacher_id AND e.subject_id IS NOT DISTINCT FROM NEW.subject_id AND e.authority_stamp=a.stamp ORDER BY e.created_at DESC,e.id DESC LIMIT 1;
 IF NEW.previous_id IS DISTINCT FROM prior THEN RAISE EXCEPTION 'R25_APPRECIATION_CHANGED' USING ERRCODE='PT409';END IF;
 IF NEW.body IS NULL OR char_length(NEW.body) NOT BETWEEN 1 AND 1000 OR NEW.body !~ '[^[:space:]]' OR octet_length(NEW.body)>4000 THEN RAISE EXCEPTION 'R25_APPRECIATION_TEXT' USING ERRCODE='22023';END IF;
 PERFORM schoolnet_private.r25_ped_writer_finish(s);
 RETURN NEW;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_appreciation_insert_guard() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER r25_appreciation_insert_guard BEFORE INSERT ON schoolnet_private.school_bulletin_pedagogical_draft_events FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_appreciation_insert_guard();

-- Read one exact contribution (NULL subject = general synthesis), including
-- its current authority's history. Cursor is a previously returned event.
-- Existing drafts are visible but unchanged; only the named teacher reads
-- and edits this preparation view. Approver reads the frozen F2A projection.
CREATE FUNCTION schoolnet_private.r25_api_pedagogical_appreciation_read(p_school uuid,p_scope uuid,p_subject uuid,p_before uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; a record; head schoolnet_private.school_bulletin_pedagogical_draft_events%ROWTYPE; cursor_event schoolnet_private.school_bulletin_pedagogical_draft_events%ROWTYPE; history jsonb; next_before uuid; can_write boolean;
BEGIN
 s:=schoolnet_private.r25_ped_api_scope(p_school,p_scope,'teacher',false);
 IF p_subject IS NOT NULL AND NOT p_subject=ANY(s.subject_ids) THEN RAISE EXCEPTION 'R25_APPRECIATION_SCOPE' USING ERRCODE='42501';END IF;
 SELECT * INTO STRICT a FROM schoolnet_private.s4g4_draft_authority(s.school_id,s.period_id,s.class_id,s.student_id,p_subject);
 IF a.yr IS DISTINCT FROM s.school_year_id OR (p_subject IS NULL AND a.mandate_id IS DISTINCT FROM s.principal_id) THEN RAISE EXCEPTION 'R25_APPRECIATION_AUTHORITY' USING ERRCODE='42501';END IF;
 SELECT e.* INTO head FROM schoolnet_private.school_bulletin_pedagogical_draft_events e WHERE e.school_id=s.school_id AND e.school_year_id=s.school_year_id AND e.class_id=s.class_id AND e.period_id=s.period_id AND e.student_id=s.student_id AND e.actor_id=s.teacher_id AND e.subject_id IS NOT DISTINCT FROM p_subject AND e.authority_stamp=a.stamp ORDER BY e.created_at DESC,e.id DESC LIMIT 1;
 IF p_before IS NOT NULL THEN
  SELECT e.* INTO cursor_event FROM schoolnet_private.school_bulletin_pedagogical_draft_events e WHERE e.id=p_before AND e.school_id=s.school_id AND e.school_year_id=s.school_year_id AND e.class_id=s.class_id AND e.period_id=s.period_id AND e.student_id=s.student_id AND e.actor_id=s.teacher_id AND e.subject_id IS NOT DISTINCT FROM p_subject AND e.authority_stamp=a.stamp;
  IF NOT FOUND THEN RAISE EXCEPTION 'R25_APPRECIATION_CURSOR' USING ERRCODE='42501';END IF;
 END IF;
 WITH latest AS (
  SELECT e.id,e.previous_id,e.body,e.created_at FROM schoolnet_private.school_bulletin_pedagogical_draft_events e WHERE e.school_id=s.school_id AND e.school_year_id=s.school_year_id AND e.class_id=s.class_id AND e.period_id=s.period_id AND e.student_id=s.student_id AND e.actor_id=s.teacher_id AND e.subject_id IS NOT DISTINCT FROM p_subject AND e.authority_stamp=a.stamp AND (p_before IS NULL OR (e.created_at,e.id)<(cursor_event.created_at,cursor_event.id)) ORDER BY e.created_at DESC,e.id DESC LIMIT 21
 ), numbered AS (
  SELECT *,row_number() OVER(ORDER BY created_at DESC,id DESC) rn FROM latest
 )
 SELECT coalesce(jsonb_agg(jsonb_build_object('eventId',id,'previousId',previous_id,'body',body,'createdAt',created_at) ORDER BY rn) FILTER(WHERE rn<=20),'[]'::jsonb),CASE WHEN count(*)>20 THEN (array_agg(id ORDER BY rn))[20] END INTO history,next_before FROM numbered;
 can_write:=NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_cases c WHERE c.r25_scope_id=s.id);
 PERFORM schoolnet_private.r25_ped_writer_finish(s);
 RETURN jsonb_build_object('schoolId',s.school_id,'scopeId',s.id,'subjectId',p_subject,'current',CASE WHEN head.id IS NULL THEN NULL ELSE jsonb_build_object('eventId',head.id,'previousId',head.previous_id,'body',head.body,'createdAt',head.created_at) END,'history',history,'nextBefore',next_before,'canWrite',can_write,'specimenOnly',true);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_pedagogical_appreciation_read(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_pedagogical_appreciation_read(p_school uuid,p_scope uuid,p_subject uuid,p_before uuid)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_pedagogical_appreciation_read(p_school,p_scope,p_subject,p_before);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_pedagogical_appreciation_read(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_api_pedagogical_appreciation_write(p_school uuid,p_scope uuid,p_subject uuid,p_expected uuid,p_body text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; a record; head schoolnet_private.school_bulletin_pedagogical_draft_events%ROWTYPE; saved uuid; clean_body text;
BEGIN
 s:=schoolnet_private.r25_ped_api_scope(p_school,p_scope,'teacher',true);
 IF p_subject IS NOT NULL AND NOT p_subject=ANY(s.subject_ids) THEN RAISE EXCEPTION 'R25_APPRECIATION_SCOPE' USING ERRCODE='42501';END IF;
 IF p_body IS NULL OR octet_length(p_body)>4000 OR char_length(p_body)>1000 OR p_body !~ '[^[:space:]]' THEN RAISE EXCEPTION 'R25_APPRECIATION_TEXT' USING ERRCODE='22023';END IF;
 clean_body:=btrim(p_body);
 SELECT * INTO STRICT a FROM schoolnet_private.s4g4_draft_authority(s.school_id,s.period_id,s.class_id,s.student_id,p_subject);
 IF a.yr IS DISTINCT FROM s.school_year_id OR (p_subject IS NULL AND a.mandate_id IS DISTINCT FROM s.principal_id) THEN RAISE EXCEPTION 'R25_APPRECIATION_AUTHORITY' USING ERRCODE='42501';END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(s.school_id::text||':'||s.period_id::text||':'||s.class_id::text||':'||s.student_id::text||':'||coalesce(p_subject::text,'general')||':'||s.teacher_id::text,84004));
 SELECT e.* INTO head FROM schoolnet_private.school_bulletin_pedagogical_draft_events e WHERE e.school_id=s.school_id AND e.school_year_id=s.school_year_id AND e.class_id=s.class_id AND e.period_id=s.period_id AND e.student_id=s.student_id AND e.actor_id=s.teacher_id AND e.subject_id IS NOT DISTINCT FROM p_subject AND e.authority_stamp=a.stamp ORDER BY e.created_at DESC,e.id DESC LIMIT 1;
 IF head.id IS DISTINCT FROM p_expected THEN RAISE EXCEPTION 'R25_APPRECIATION_CHANGED' USING ERRCODE='PT409';END IF;
 IF head.body IS NOT DISTINCT FROM clean_body THEN RAISE EXCEPTION 'R25_APPRECIATION_UNCHANGED' USING ERRCODE='PT409';END IF;
 INSERT INTO schoolnet_private.school_bulletin_pedagogical_draft_events(r25_scope_id,school_id,school_year_id,class_id,period_id,student_id,subject_id,actor_id,teacher_assignment_id,principal_mandate_id,authority_stamp,previous_id,body,created_at)
 VALUES(s.id,s.school_id,s.school_year_id,s.class_id,s.period_id,s.student_id,p_subject,s.teacher_id,a.assignment_id,a.mandate_id,a.stamp,head.id,clean_body,greatest(clock_timestamp(),head.created_at+interval '1 microsecond')) RETURNING id INTO saved;
 PERFORM schoolnet_private.r25_ped_writer_finish(s);
 RETURN jsonb_build_object('scopeId',s.id,'subjectId',p_subject,'eventId',saved,'specimenOnly',true);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_pedagogical_appreciation_write(uuid,uuid,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_pedagogical_appreciation_write(p_school uuid,p_scope uuid,p_subject uuid,p_expected uuid,p_body text)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_pedagogical_appreciation_write(p_school,p_scope,p_subject,p_expected,p_body);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_pedagogical_appreciation_write(uuid,uuid,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
-- G4: outer COMMIT


-- G4 CHECKPOINT 08 / 1dbb5e41415b09aef4d7b7d44d6e451204c5b16d / supabase/proposals/r25f2c1_revision_submission_CANDIDATE_ONLY.sql
-- R2.5-F.2-C.1 CANDIDATE ONLY — returned/refused submissions and revised submission.
-- Install after F2A/B2. No production ACLs, no revised approval or PDF/publication.
-- Use the existing case/snapshot/event ledgers; no rewrite of old snapshots.
-- G4: outer BEGIN
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='60s';

CREATE OR REPLACE FUNCTION schoolnet_private.r25_ped_physical_guard()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; j jsonb:=to_jsonb(NEW); c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; a schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE; prior_scope uuid; prior_seq integer; expected uuid; previous_snapshot schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE;
BEGIN
 IF TG_OP='UPDATE' AND NEW.r25_scope_id IS DISTINCT FROM OLD.r25_scope_id THEN RAISE EXCEPTION 'R25_PED_MARKER_IMMUTABLE' USING ERRCODE='42501';END IF;
 IF NEW.r25_scope_id IS NULL THEN RETURN NEW;END IF;
 SELECT * INTO s FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes WHERE id=NEW.r25_scope_id FOR SHARE;
 IF NOT FOUND OR NEW.school_id IS DISTINCT FROM s.school_id OR NOT schoolnet_private.r25_ped_valid(s) OR s.valid_until<=clock_timestamp() THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_SCOPE' USING ERRCODE='42501';END IF;
 IF j ? 'school_year_id' AND j->>'school_year_id' IS DISTINCT FROM s.school_year_id::text
 OR j ? 'class_id' AND j->>'class_id' IS DISTINCT FROM s.class_id::text
 OR j ? 'period_id' AND j->>'period_id' IS DISTINCT FROM s.period_id::text
 OR j ? 'student_id' AND j->>'student_id' IS DISTINCT FROM s.student_id::text THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_SCOPE' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 CASE TG_TABLE_NAME
 WHEN 'school_bulletin_v2_policy_versions' THEN
  IF auth.uid() IS DISTINCT FROM s.created_by OR public.get_my_role()::text IS DISTINCT FROM 'admin' OR NEW.status<>'approved' OR NEW.approved_at IS NULL THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_ACTOR' USING ERRCODE='42501';END IF;
 WHEN 'school_bulletin_v2_subject_visa_events' THEN
  IF NEW.teacher_id IS DISTINCT FROM s.teacher_id OR auth.uid() IS DISTINCT FROM s.teacher_id OR NOT (NEW.subject_id=ANY(s.subject_ids)) THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_ACTOR' USING ERRCODE='42501';END IF;
  IF NEW.previous_id IS NOT NULL THEN SELECT r25_scope_id,sequence_no INTO prior_scope,prior_seq FROM schoolnet_private.school_bulletin_v2_subject_visa_events WHERE id=NEW.previous_id AND subject_id=NEW.subject_id; IF NOT FOUND OR prior_scope IS DISTINCT FROM s.id OR prior_seq+1<>NEW.sequence_no THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_CHAIN' USING ERRCODE='42501';END IF;END IF;
 WHEN 'school_bulletin_v2_council_events' THEN
  expected:=CASE WHEN NEW.action='proposed' THEN s.teacher_id ELSE s.approver_id END;
  IF NEW.principal_mandate_id IS DISTINCT FROM s.principal_id OR NEW.actor_id IS DISTINCT FROM expected OR auth.uid() IS DISTINCT FROM expected THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_ACTOR' USING ERRCODE='42501';END IF;
  IF NEW.previous_id IS NOT NULL THEN SELECT r25_scope_id,sequence_no INTO prior_scope,prior_seq FROM schoolnet_private.school_bulletin_v2_council_events WHERE id=NEW.previous_id; IF NOT FOUND OR prior_scope IS DISTINCT FROM s.id OR prior_seq+1<>NEW.sequence_no THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_CHAIN' USING ERRCODE='42501';END IF;END IF;
 WHEN 'school_student_identity_events' THEN
  IF NEW.actor_id IS DISTINCT FROM s.approver_id OR auth.uid() IS DISTINCT FROM s.approver_id THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_ACTOR' USING ERRCODE='42501';END IF;
  IF NEW.previous_id IS NOT NULL THEN SELECT r25_scope_id,sequence_no INTO prior_scope,prior_seq FROM schoolnet_private.school_student_identity_events WHERE id=NEW.previous_id; IF NOT FOUND OR prior_scope IS DISTINCT FROM s.id OR prior_seq+1<>NEW.sequence_no THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_CHAIN' USING ERRCODE='42501';END IF;END IF;
 WHEN 'school_bulletin_v2_snapshots' THEN
  IF auth.uid() IS DISTINCT FROM s.teacher_id OR NEW.document_revision NOT BETWEEN 1 AND 50 OR NEW.source_projection->>'principalMandateId' IS DISTINCT FROM s.principal_id::text OR NEW.source_projection->'professional'->>'format' IS DISTINCT FROM 'SCHOOLNET_PROFESSIONAL_A4_V1' OR NEW.source_digest IS DISTINCT FROM encode(sha256(convert_to(NEW.source_projection::text,'UTF8')),'hex') OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_policy_versions WHERE id=NEW.policy_id AND r25_scope_id=s.id AND status='approved') THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_SNAPSHOT' USING ERRCODE='42501';END IF;
  IF NEW.document_revision>1 THEN
   SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE r25_scope_id=s.id FOR UPDATE;
   IF NOT FOUND OR c.state NOT IN ('correction_requested','refused') OR NEW.document_revision<>c.document_revision+1 THEN RAISE EXCEPTION 'R25_REV_SNAPSHOT_ORDER' USING ERRCODE='42501';END IF;
   SELECT * INTO previous_snapshot FROM schoolnet_private.school_bulletin_v2_snapshots WHERE id=c.snapshot_id AND r25_scope_id=s.id;
   IF NOT FOUND OR NEW.policy_id IS DISTINCT FROM previous_snapshot.policy_id OR NEW.source_digest IS NOT DISTINCT FROM previous_snapshot.source_digest THEN RAISE EXCEPTION 'R25_REV_SNAPSHOT_ORDER' USING ERRCODE='42501';END IF;
  END IF;
 WHEN 'school_bulletin_v2_cases' THEN
  SELECT * INTO a FROM schoolnet_private.school_bulletin_v2_snapshots WHERE id=NEW.snapshot_id AND r25_scope_id=s.id;
  IF NOT FOUND OR NEW.requester_id IS DISTINCT FROM s.teacher_id OR NEW.document_revision IS DISTINCT FROM a.document_revision OR NEW.publication_authorizer_id IS NOT NULL THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_CASE' USING ERRCODE='42501';END IF;
  IF TG_OP='INSERT' THEN
   IF auth.uid() IS DISTINCT FROM s.teacher_id OR NEW.state<>'submitted' OR NEW.row_version<>2 OR NEW.document_revision<>1 OR NEW.approver_id IS NOT NULL THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_CASE' USING ERRCODE='42501';END IF;
  ELSE
   IF OLD.state='submitted' AND NEW.state IN ('correction_requested','refused') THEN
    IF auth.uid() IS DISTINCT FROM s.approver_id OR OLD.approver_id IS NOT NULL OR NEW.approver_id IS NOT NULL OR NEW.row_version<>OLD.row_version+1 OR (to_jsonb(NEW)-ARRAY['state','row_version','updated_at']) IS DISTINCT FROM (to_jsonb(OLD)-ARRAY['state','row_version','updated_at'])
    OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=OLD.id AND r25_scope_id=s.id AND action='review_submitted' AND to_version=OLD.row_version)
    THEN RAISE EXCEPTION 'R25_REV_DECISION_TRANSITION' USING ERRCODE='42501';END IF;
   ELSIF OLD.state IN ('correction_requested','refused') AND NEW.state='submitted' THEN
    IF auth.uid() IS DISTINCT FROM s.teacher_id OR NEW.approver_id IS NOT NULL OR NEW.row_version<>OLD.row_version+2 OR NEW.document_revision<>OLD.document_revision+1 OR NEW.snapshot_id=OLD.snapshot_id OR (to_jsonb(NEW)-ARRAY['state','row_version','document_revision','snapshot_id','updated_at']) IS DISTINCT FROM (to_jsonb(OLD)-ARRAY['state','row_version','document_revision','snapshot_id','updated_at'])
    OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=OLD.id AND r25_scope_id=s.id AND action IN ('correction_requested','approval_refused') AND to_version=OLD.row_version)
    THEN RAISE EXCEPTION 'R25_REV_RESUBMIT_TRANSITION' USING ERRCODE='42501';END IF;
   ELSE
    -- Preserve the original R1 approval guard. Revised approval is a later lot.
    IF auth.uid() IS DISTINCT FROM s.approver_id OR OLD.state<>'submitted' OR OLD.row_version<>2 OR OLD.document_revision<>1 OR NEW.state<>'approved' OR NEW.row_version<>3 OR NEW.approver_id IS DISTINCT FROM s.approver_id OR (to_jsonb(NEW)-ARRAY['state','row_version','approver_id','updated_at']) IS DISTINCT FROM (to_jsonb(OLD)-ARRAY['state','row_version','approver_id','updated_at']) THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_CASE' USING ERRCODE='42501';END IF;
   END IF;
  END IF;
 WHEN 'school_bulletin_v2_events' THEN
  SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=NEW.case_id AND r25_scope_id=s.id;
  IF NOT FOUND THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_CASE' USING ERRCODE='42501';END IF;
  expected:=CASE WHEN NEW.action IN ('approval_granted','correction_requested','approval_refused') THEN s.approver_id ELSE s.teacher_id END;
  IF NEW.actor_id IS DISTINCT FROM expected OR auth.uid() IS DISTINCT FROM expected OR (CASE WHEN NEW.action IN ('correction_requested','approval_refused') THEN NEW.reason IS NULL OR char_length(btrim(NEW.reason)) NOT BETWEEN 5 AND 2000 ELSE NEW.reason IS NOT NULL END) OR NOT (
   (NEW.action='case_opened' AND c.state='submitted' AND NEW.from_state='none' AND NEW.to_state='draft' AND NEW.from_version=0 AND NEW.to_version=1)
   OR (NEW.action='review_submitted' AND c.state='submitted' AND NEW.from_state='draft' AND NEW.to_state='submitted' AND NEW.from_version=1 AND NEW.to_version=2 AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND r25_scope_id=s.id AND action='case_opened' AND to_version=1))
   OR (NEW.action='approval_granted' AND c.state='approved' AND NEW.from_state='submitted' AND NEW.to_state='approved' AND NEW.from_version=2 AND NEW.to_version=3 AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND r25_scope_id=s.id AND action='review_submitted' AND to_version=2))
   OR (NEW.action IN ('correction_requested','approval_refused') AND c.state=CASE NEW.action WHEN 'correction_requested' THEN 'correction_requested' ELSE 'refused' END AND NEW.from_state='submitted' AND NEW.to_state=c.state AND NEW.to_version=c.row_version AND NEW.from_version+1=NEW.to_version AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND r25_scope_id=s.id AND action='review_submitted' AND to_version=NEW.from_version))
   OR (NEW.action='revision_started' AND c.state='submitted' AND c.document_revision>1 AND NEW.from_state IN ('correction_requested','refused') AND NEW.to_state='draft' AND NEW.to_version=c.row_version-1 AND NEW.from_version+1=NEW.to_version AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND r25_scope_id=s.id AND action IN ('correction_requested','approval_refused') AND to_state=NEW.from_state AND to_version=NEW.from_version))
   OR (NEW.action='review_submitted' AND c.state='submitted' AND c.document_revision>1 AND NEW.from_state='draft' AND NEW.to_state='submitted' AND NEW.to_version=c.row_version AND NEW.from_version+1=NEW.to_version AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND r25_scope_id=s.id AND action='revision_started' AND to_version=NEW.from_version))
  ) THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_ACTOR' USING ERRCODE='42501';END IF;
 ELSE RAISE EXCEPTION 'R25_PED_PHYSICAL_SCOPE' USING ERRCODE='42501';
 END CASE;
 RETURN NEW;
END $f$;
CREATE OR REPLACE FUNCTION schoolnet_private.r25_ped_writer_scope(p_school uuid,p_period uuid,p_class uuid,p_student uuid,p_role text,p_preparation boolean)
RETURNS schoolnet_private.school_bulletin_r25_pedagogical_scopes LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' OR p_role IS NULL OR p_role NOT IN ('teacher','approver') OR p_preparation IS NULL THEN RAISE EXCEPTION 'R25_PED_WRITE_DENIED' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.s4g6b25_session(true);
 PERFORM 1 FROM public.schoolnet_schools WHERE id=p_school AND status='active' FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_PED_SCOPE_DENIED' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.s4g6b25_lock_sources();
 LOCK TABLE schoolnet_private.school_bulletin_r25_pedagogical_scopes,schoolnet_private.school_bulletin_publication_config_versions IN SHARE MODE NOWAIT;
 SELECT x.* INTO s FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes x WHERE x.school_id=p_school AND x.period_id=p_period AND x.class_id=p_class AND x.student_id=p_student AND auth.uid()=CASE p_role WHEN 'teacher' THEN x.teacher_id ELSE x.approver_id END;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_PED_WRITE_DENIED' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM auth.users WHERE id IN(s.teacher_id,s.approver_id) ORDER BY id FOR SHARE;
 IF NOT schoolnet_private.r25_ped_valid(s) OR s.valid_until<=clock_timestamp() THEN RAISE EXCEPTION 'R25_PED_SCOPE_DENIED' USING ERRCODE='42501';END IF;
 IF p_preparation AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_cases WHERE r25_scope_id=s.id AND (state NOT IN ('correction_requested','refused') OR document_revision>=50)) THEN RAISE EXCEPTION 'R25_PED_CASE_ALREADY_SUBMITTED' USING ERRCODE='PT409';END IF;
 RETURN s;
END $f$;
CREATE OR REPLACE FUNCTION schoolnet_private.r25_api_pedagogical_appreciation_read(p_school uuid,p_scope uuid,p_subject uuid,p_before uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; a record; head schoolnet_private.school_bulletin_pedagogical_draft_events%ROWTYPE; cursor_event schoolnet_private.school_bulletin_pedagogical_draft_events%ROWTYPE; history jsonb; next_before uuid; can_write boolean;
BEGIN
 s:=schoolnet_private.r25_ped_api_scope(p_school,p_scope,'teacher',false);
 IF p_subject IS NOT NULL AND NOT p_subject=ANY(s.subject_ids) THEN RAISE EXCEPTION 'R25_APPRECIATION_SCOPE' USING ERRCODE='42501';END IF;
 SELECT * INTO STRICT a FROM schoolnet_private.s4g4_draft_authority(s.school_id,s.period_id,s.class_id,s.student_id,p_subject);
 IF a.yr IS DISTINCT FROM s.school_year_id OR (p_subject IS NULL AND a.mandate_id IS DISTINCT FROM s.principal_id) THEN RAISE EXCEPTION 'R25_APPRECIATION_AUTHORITY' USING ERRCODE='42501';END IF;
 SELECT e.* INTO head FROM schoolnet_private.school_bulletin_pedagogical_draft_events e WHERE e.school_id=s.school_id AND e.school_year_id=s.school_year_id AND e.class_id=s.class_id AND e.period_id=s.period_id AND e.student_id=s.student_id AND e.actor_id=s.teacher_id AND e.subject_id IS NOT DISTINCT FROM p_subject AND e.authority_stamp=a.stamp ORDER BY e.created_at DESC,e.id DESC LIMIT 1;
 IF p_before IS NOT NULL THEN
  SELECT e.* INTO cursor_event FROM schoolnet_private.school_bulletin_pedagogical_draft_events e WHERE e.id=p_before AND e.school_id=s.school_id AND e.school_year_id=s.school_year_id AND e.class_id=s.class_id AND e.period_id=s.period_id AND e.student_id=s.student_id AND e.actor_id=s.teacher_id AND e.subject_id IS NOT DISTINCT FROM p_subject AND e.authority_stamp=a.stamp;
  IF NOT FOUND THEN RAISE EXCEPTION 'R25_APPRECIATION_CURSOR' USING ERRCODE='42501';END IF;
 END IF;
 WITH latest AS (
  SELECT e.id,e.previous_id,e.body,e.created_at FROM schoolnet_private.school_bulletin_pedagogical_draft_events e WHERE e.school_id=s.school_id AND e.school_year_id=s.school_year_id AND e.class_id=s.class_id AND e.period_id=s.period_id AND e.student_id=s.student_id AND e.actor_id=s.teacher_id AND e.subject_id IS NOT DISTINCT FROM p_subject AND e.authority_stamp=a.stamp AND (p_before IS NULL OR (e.created_at,e.id)<(cursor_event.created_at,cursor_event.id)) ORDER BY e.created_at DESC,e.id DESC LIMIT 21
 ), numbered AS (
  SELECT *,row_number() OVER(ORDER BY created_at DESC,id DESC) rn FROM latest
 )
 SELECT coalesce(jsonb_agg(jsonb_build_object('eventId',id,'previousId',previous_id,'body',body,'createdAt',created_at) ORDER BY rn) FILTER(WHERE rn<=20),'[]'::jsonb),CASE WHEN count(*)>20 THEN (array_agg(id ORDER BY rn))[20] END INTO history,next_before FROM numbered;
 can_write:=NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_cases c WHERE c.r25_scope_id=s.id AND (c.state NOT IN ('correction_requested','refused') OR c.document_revision>=50));
 PERFORM schoolnet_private.r25_ped_writer_finish(s);
 RETURN jsonb_build_object('schoolId',s.school_id,'scopeId',s.id,'subjectId',p_subject,'current',CASE WHEN head.id IS NULL THEN NULL ELSE jsonb_build_object('eventId',head.id,'previousId',head.previous_id,'body',head.body,'createdAt',head.created_at) END,'history',history,'nextBefore',next_before,'canWrite',can_write,'specimenOnly',true);
END $f$;
-- Keep the old listing honest: a revised case must not appear as a new case.
-- Older clients reject unsupported states/versions; C.2 must update the UI.
CREATE OR REPLACE FUNCTION schoolnet_private.r25_api_pedagogical_list(p_school uuid,p_after uuid,p_limit integer)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE actor_role text; result jsonb;
BEGIN
 actor_role:=schoolnet_private.r25_ped_api_actor();
 IF p_school IS NULL OR p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 50 THEN RAISE EXCEPTION 'R25_PED_API_INVALID' USING ERRCODE='22023';END IF;
 SELECT coalesce(jsonb_agg(x.item ORDER BY x.id),'[]'::jsonb) INTO result FROM (
 SELECT s.id,jsonb_build_object('scopeId',s.id,'schoolId',s.school_id,'schoolYearId',s.school_year_id,'classId',s.class_id,'periodId',s.period_id,'studentId',s.student_id,'studentName',coalesce(nullif(btrim(pr.full_name),''),'Nom non renseigné'),'className',k.name,'periodName',gp.name,'schoolYearName',yr.name,'actorRole',actor_role,'validUntil',s.valid_until,'caseId',c.id,'caseVersion',c.row_version,'caseState',c.state,'specimenOnly',true) AS item
 FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes s JOIN public.profiles pr ON pr.id=s.student_id
 JOIN public.classes k ON k.id=s.class_id AND k.school_id=s.school_id AND k.school_year_id=s.school_year_id
 JOIN public.school_years yr ON yr.id=s.school_year_id
 JOIN schoolnet_private.school_grading_periods gp ON gp.id=s.period_id AND gp.school_id=s.school_id AND gp.school_year_id=s.school_year_id
 LEFT JOIN schoolnet_private.school_bulletin_v2_cases c ON c.r25_scope_id=s.id AND c.school_id=s.school_id 
 WHERE s.school_id=p_school AND auth.uid()=CASE actor_role WHEN 'teacher' THEN s.teacher_id ELSE s.approver_id END AND (p_after IS NULL OR s.id>p_after) AND schoolnet_private.r25_ped_valid(s) AND s.valid_until>clock_timestamp()
 ORDER BY s.id LIMIT p_limit
 ) x;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN result;
END $f$;

-- Require the decision/resubmission event in the same transaction as the case
-- state change, including owner-side transitions; no orphan new case state.
CREATE FUNCTION schoolnet_private.r25_revision_transition_complete()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $f$
BEGIN
 IF NEW.r25_scope_id IS NULL THEN RETURN NULL;END IF;
 IF OLD.state='submitted' AND NEW.state IN ('correction_requested','refused') THEN
  IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events e WHERE e.case_id=NEW.id AND e.r25_scope_id=NEW.r25_scope_id AND e.from_version=OLD.row_version AND e.to_version=NEW.row_version AND e.from_state=OLD.state AND e.to_state=NEW.state AND e.action=CASE NEW.state WHEN 'refused' THEN 'approval_refused' ELSE 'correction_requested' END) THEN RAISE EXCEPTION 'R25_REV_EVENT_REQUIRED' USING ERRCODE='42501';END IF;
 ELSIF OLD.state IN ('correction_requested','refused') AND NEW.state='submitted' THEN
  IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events e JOIN schoolnet_private.school_bulletin_v2_events n ON n.case_id=e.case_id AND n.r25_scope_id=e.r25_scope_id AND n.from_version=e.to_version AND n.to_version=NEW.row_version AND n.action='review_submitted' AND n.from_state='draft' AND n.to_state='submitted' WHERE e.case_id=NEW.id AND e.r25_scope_id=NEW.r25_scope_id AND e.action='revision_started' AND e.from_state=OLD.state AND e.to_state='draft' AND e.from_version=OLD.row_version AND e.to_version=OLD.row_version+1) THEN RAISE EXCEPTION 'R25_REV_EVENT_REQUIRED' USING ERRCODE='42501';END IF;
 END IF;
 RETURN NULL;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_revision_transition_complete() FROM PUBLIC,anon,authenticated,service_role;
CREATE CONSTRAINT TRIGGER r25_revision_transition_complete AFTER UPDATE ON schoolnet_private.school_bulletin_v2_cases DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_revision_transition_complete();

-- Read the selected immutable version, plus current source controls and
-- bounded causal history (maximum 50 revisions, <= 150 events in this lot).
CREATE FUNCTION schoolnet_private.r25_api_pedagogical_revision_read(p_school uuid,p_scope uuid,p_revision integer)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; snap schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE; selected schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE; pkg jsonb; events jsonb; versions jsonb; actor_role text; editable boolean; ack boolean; identity jsonb; council jsonb; subjects jsonb:='[]'::jsonb; sub uuid;
BEGIN
 s:=schoolnet_private.r25_ped_api_scope(p_school,p_scope,NULL,false);
 actor_role:=CASE WHEN auth.uid()=s.teacher_id THEN 'teacher' ELSE 'approver' END;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE r25_scope_id=s.id AND school_id=s.school_id FOR SHARE;
 IF NOT FOUND OR c.state NOT IN ('submitted','correction_requested','refused','approved') THEN RAISE EXCEPTION 'R25_REV_CASE' USING ERRCODE='PT409';END IF;
 snap:=schoolnet_private.r25_ped_current_snapshot(c);
 IF p_revision IS NULL THEN p_revision:=c.document_revision;END IF;
 IF p_revision NOT BETWEEN 1 AND c.document_revision THEN RAISE EXCEPTION 'R25_REV_NUMBER' USING ERRCODE='22023';END IF;
 SELECT * INTO selected FROM schoolnet_private.school_bulletin_v2_snapshots x WHERE x.r25_scope_id=s.id AND x.school_id=s.school_id AND x.school_year_id=s.school_year_id AND x.class_id=s.class_id AND x.period_id=s.period_id AND x.student_id=s.student_id AND x.document_revision=p_revision AND x.policy_id=snap.policy_id AND x.source_digest=encode(sha256(convert_to(x.source_projection::text,'UTF8')),'hex');
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_REV_SNAPSHOT' USING ERRCODE='42501';END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('eventId',e.id,'action',e.action,'fromState',e.from_state,'toState',e.to_state,'fromVersion',e.from_version,'toVersion',e.to_version,'reason',e.reason,'actorName',coalesce(nullif(btrim(p.full_name),''),'Compte scolaire'),'createdAt',e.created_at) ORDER BY e.to_version),'[]'::jsonb) INTO events FROM schoolnet_private.school_bulletin_v2_events e JOIN public.profiles p ON p.id=e.actor_id WHERE e.case_id=c.id AND e.r25_scope_id=s.id AND e.school_id=s.school_id;
 SELECT coalesce(jsonb_agg(jsonb_build_object('revision',x.document_revision,'digest',x.source_digest,'capturedAt',x.captured_at) ORDER BY x.document_revision),'[]'::jsonb) INTO versions FROM schoolnet_private.school_bulletin_v2_snapshots x WHERE x.r25_scope_id=s.id AND x.school_id=s.school_id;
 IF jsonb_array_length(versions)<>c.document_revision OR jsonb_array_length(events)<>c.row_version OR c.row_version>150 THEN RAISE EXCEPTION 'R25_REV_CHAIN' USING ERRCODE='42501';END IF;
 editable:=c.state IN ('correction_requested','refused') AND c.document_revision<50;
 pkg:=schoolnet_private.r25_ped_package(s.school_id,s.period_id,s.class_id,s.student_id);
 ack:=coalesce(pkg->'source'->'professional'->'attendance'->>'state'='no_sessions',false);
 IF editable THEN
  identity:=schoolnet_private.r25_ped_identity_read(s.school_id,s.period_id,s.class_id,s.student_id);
  council:=schoolnet_private.r25_ped_council_read(s.school_id,s.period_id,s.class_id,s.student_id);
  IF actor_role='teacher' THEN
   FOREACH sub IN ARRAY s.subject_ids LOOP
    subjects:=subjects||(schoolnet_private.r25_ped_subject_read(s.school_id,s.period_id,s.class_id,s.student_id,sub)->'subjects');
   END LOOP;
  ELSE
   subjects:=schoolnet_private.r25_ped_subject_read(s.school_id,s.period_id,s.class_id,s.student_id,NULL)->'subjects';
  END IF;
 END IF;
 PERFORM schoolnet_private.r25_ped_writer_finish(s);
 RETURN jsonb_build_object('schoolId',s.school_id,'scopeId',s.id,'caseId',c.id,'actorRole',actor_role,'caseState',c.state,'caseVersion',c.row_version,'documentRevision',c.document_revision,'selectedRevision',p_revision,'submittedDigest',snap.source_digest,'selectedDigest',selected.source_digest,'frozenPreview',selected.source_projection,'liveState',pkg->>'state','liveDigest',pkg->>'digest','livePreview',CASE WHEN editable THEN pkg->'source' ELSE NULL END,'sourceMatches',coalesce(pkg->>'state'='ready' AND pkg->>'digest'=snap.source_digest AND pkg->'source'=snap.source_projection,false),'canPrepare',editable,'canDecide',actor_role='approver' AND c.state='submitted','canResubmit',coalesce(actor_role='teacher' AND editable AND pkg->>'state'='ready' AND pkg->>'digest'<>snap.source_digest,false),'requiresAttendanceAck',ack,'identity',identity,'subjects',subjects,'council',council,'events',events,'revisions',versions,'specimenOnly',true);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_pedagogical_revision_read(uuid,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_pedagogical_revision_read(p_school uuid,p_scope uuid,p_revision integer)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_pedagogical_revision_read(p_school,p_scope,p_revision);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_pedagogical_revision_read(uuid,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_api_pedagogical_revision_decide(p_school uuid,p_scope uuid,p_case uuid,p_version integer,p_digest text,p_action text,p_key text,p_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; snap schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE; prior schoolnet_private.school_bulletin_v2_events%ROWTYPE; why text:=btrim(p_reason); k text; next_state text;
BEGIN
 s:=schoolnet_private.r25_ped_api_scope(p_school,p_scope,'approver',false);
 IF p_action IS NULL OR p_action NOT IN ('correction_requested','approval_refused') OR p_version IS NULL OR p_version<2 OR p_digest IS NULL OR p_digest!~'^[0-9a-f]{64}$' OR p_key IS NULL OR char_length(p_key) NOT BETWEEN 8 AND 100 OR why IS NULL OR char_length(why) NOT BETWEEN 5 AND 2000 OR why!~'[^[:space:]]' THEN RAISE EXCEPTION 'R25_REV_DECISION_INVALID' USING ERRCODE='22023';END IF;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case AND r25_scope_id=s.id AND school_id=s.school_id FOR UPDATE;
 IF NOT FOUND OR c.requester_id IS DISTINCT FROM s.teacher_id OR c.requester_id=auth.uid() THEN RAISE EXCEPTION 'R25_REV_DENIED' USING ERRCODE='42501';END IF;
 snap:=schoolnet_private.r25_ped_current_snapshot(c);
 k:='r25-revision-decision:'||p_key;
 next_state:=CASE p_action WHEN 'approval_refused' THEN 'refused' ELSE 'correction_requested' END;
 SELECT * INTO prior FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND idempotency_key=k;
 IF FOUND THEN
  IF c.state IS DISTINCT FROM next_state OR c.row_version<>p_version+1 OR prior.actor_id IS DISTINCT FROM auth.uid() OR prior.action IS DISTINCT FROM p_action OR prior.from_version<>p_version OR prior.to_version<>c.row_version OR prior.reason IS DISTINCT FROM why OR snap.source_digest IS DISTINCT FROM p_digest THEN RAISE EXCEPTION 'R25_REV_KEY_CONFLICT' USING ERRCODE='PT409';END IF;
  PERFORM schoolnet_private.r25_ped_writer_finish(s);
  RETURN jsonb_build_object('scopeId',s.id,'caseId',c.id,'state',c.state,'version',c.row_version,'documentRevision',c.document_revision,'replayed',true,'specimenOnly',true);
 END IF;
 IF c.state<>'submitted' OR c.row_version<>p_version OR snap.source_digest IS DISTINCT FROM p_digest THEN RAISE EXCEPTION 'R25_REV_CHANGED' USING ERRCODE='PT409';END IF;
 -- A decision may reject an obsolete source, but never silently approve it.
 UPDATE schoolnet_private.school_bulletin_v2_cases SET state=next_state,row_version=row_version+1,updated_at=clock_timestamp() WHERE id=c.id;
 INSERT INTO schoolnet_private.school_bulletin_v2_events(r25_scope_id,school_id,case_id,actor_id,action,from_state,to_state,from_version,to_version,idempotency_key,reason,created_at)
 VALUES(s.id,s.school_id,c.id,auth.uid(),p_action,'submitted',next_state,c.row_version,c.row_version+1,k,why,greatest(clock_timestamp(),(SELECT max(created_at)+interval '1 microsecond' FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id)));
 PERFORM schoolnet_private.r25_ped_writer_finish(s);
 RETURN jsonb_build_object('scopeId',s.id,'caseId',c.id,'state',next_state,'version',c.row_version+1,'documentRevision',c.document_revision,'replayed',false,'specimenOnly',true);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_pedagogical_revision_decide(uuid,uuid,uuid,integer,text,text,text,text) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_pedagogical_revision_decide(p_school uuid,p_scope uuid,p_case uuid,p_version integer,p_digest text,p_action text,p_key text,p_reason text)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_pedagogical_revision_decide(p_school,p_scope,p_case,p_version,p_digest,p_action,p_key,p_reason);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_pedagogical_revision_decide(uuid,uuid,uuid,integer,text,text,text,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_api_pedagogical_revision_submit(p_school uuid,p_scope uuid,p_case uuid,p_version integer,p_previous_digest text,p_live_digest text,p_key text,p_ack_unknown boolean)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; old_snap schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE; prior schoolnet_private.school_bulletin_v2_events%ROWTYPE; new_snap uuid; pkg jsonb; k text; stamped timestamptz;
BEGIN
 s:=schoolnet_private.r25_ped_api_scope(p_school,p_scope,'teacher',false);
 IF p_version IS NULL OR p_version<3 OR p_previous_digest IS NULL OR p_previous_digest!~'^[0-9a-f]{64}$' OR p_live_digest IS NULL OR p_live_digest!~'^[0-9a-f]{64}$' OR p_key IS NULL OR char_length(p_key) NOT BETWEEN 8 AND 100 OR p_ack_unknown IS NULL THEN RAISE EXCEPTION 'R25_REV_SUBMIT_INVALID' USING ERRCODE='22023';END IF;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case AND r25_scope_id=s.id AND school_id=s.school_id FOR UPDATE;
 IF NOT FOUND OR c.requester_id IS DISTINCT FROM auth.uid() THEN RAISE EXCEPTION 'R25_REV_DENIED' USING ERRCODE='42501';END IF;
 old_snap:=schoolnet_private.r25_ped_current_snapshot(c);
 k:='r25-revision-submit:'||p_key;
 SELECT * INTO prior FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND idempotency_key=k;
 IF FOUND THEN
  IF c.state<>'submitted' OR c.row_version<>p_version+2 OR prior.action<>'review_submitted' OR prior.actor_id IS DISTINCT FROM auth.uid() OR prior.from_version<>p_version+1 OR prior.to_version<>c.row_version OR old_snap.source_digest IS DISTINCT FROM p_live_digest OR c.document_revision<2 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_snapshots WHERE r25_scope_id=s.id AND document_revision=c.document_revision-1 AND source_digest=p_previous_digest) OR (old_snap.source_projection->'professional'->'attendance'->>'state'='no_sessions') IS DISTINCT FROM p_ack_unknown THEN RAISE EXCEPTION 'R25_REV_KEY_CONFLICT' USING ERRCODE='PT409';END IF;
  PERFORM schoolnet_private.r25_ped_writer_finish(s);
  RETURN jsonb_build_object('scopeId',s.id,'caseId',c.id,'state',c.state,'version',c.row_version,'documentRevision',c.document_revision,'replayed',true,'specimenOnly',true);
 END IF;
 IF c.state NOT IN ('correction_requested','refused') OR c.document_revision>=50 OR c.row_version<>p_version OR old_snap.source_digest IS DISTINCT FROM p_previous_digest THEN RAISE EXCEPTION 'R25_REV_CHANGED' USING ERRCODE='PT409';END IF;
 pkg:=schoolnet_private.r25_ped_package(s.school_id,s.period_id,s.class_id,s.student_id);
 IF pkg->>'state' IS DISTINCT FROM 'ready' OR pkg->>'digest' IS DISTINCT FROM p_live_digest OR pkg->'source'->>'principalMandateId' IS DISTINCT FROM s.principal_id::text OR p_live_digest IS NOT DISTINCT FROM old_snap.source_digest THEN RAISE EXCEPTION 'R25_REV_SOURCE_REQUIRED' USING ERRCODE='PT409';END IF;
 IF (pkg->'source'->'professional'->'attendance'->>'state'='no_sessions') IS DISTINCT FROM p_ack_unknown THEN RAISE EXCEPTION 'R25_PED_ATTENDANCE_ACK' USING ERRCODE='22023';END IF;
 INSERT INTO schoolnet_private.school_bulletin_v2_snapshots(r25_scope_id,school_id,school_year_id,class_id,period_id,student_id,policy_id,source_projection,source_digest,document_revision)
 VALUES(s.id,s.school_id,s.school_year_id,s.class_id,s.period_id,s.student_id,old_snap.policy_id,pkg->'source',p_live_digest,c.document_revision+1) RETURNING id INTO new_snap;
 UPDATE schoolnet_private.school_bulletin_v2_cases SET snapshot_id=new_snap,document_revision=document_revision+1,state='submitted',row_version=row_version+2,updated_at=clock_timestamp() WHERE id=c.id;
 stamped:=greatest(clock_timestamp(),(SELECT max(created_at)+interval '1 microsecond' FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id));
 INSERT INTO schoolnet_private.school_bulletin_v2_events(r25_scope_id,school_id,case_id,actor_id,action,from_state,to_state,from_version,to_version,idempotency_key,created_at)
 VALUES(s.id,s.school_id,c.id,auth.uid(),'revision_started',c.state,'draft',c.row_version,c.row_version+1,'r25-revision-start:'||p_key,stamped),
 (s.id,s.school_id,c.id,auth.uid(),'review_submitted','draft','submitted',c.row_version+1,c.row_version+2,k,stamped+interval '1 microsecond');
 PERFORM schoolnet_private.r25_ped_writer_finish(s);
 RETURN jsonb_build_object('scopeId',s.id,'caseId',c.id,'state','submitted','version',c.row_version+2,'documentRevision',c.document_revision+1,'replayed',false,'specimenOnly',true);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_pedagogical_revision_submit(uuid,uuid,uuid,integer,text,text,text,boolean) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_pedagogical_revision_submit(p_school uuid,p_scope uuid,p_case uuid,p_version integer,p_previous_digest text,p_live_digest text,p_key text,p_ack_unknown boolean)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_pedagogical_revision_submit(p_school,p_scope,p_case,p_version,p_previous_digest,p_live_digest,p_key,p_ack_unknown);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_pedagogical_revision_submit(uuid,uuid,uuid,integer,text,text,text,boolean) FROM PUBLIC,anon,authenticated,service_role;
-- G4: outer COMMIT


-- G4 CHECKPOINT 09 / 820c6ca03fd74cbac84bb9c8622075ecb7a61d63 / supabase/proposals/r25f2c2a_revision_approval_CANDIDATE_ONLY.sql
-- R2.5-F.2-C.2-A CANDIDATE ONLY. Approve revised submissions without opening publication.
-- Depends on F2C1. Original approval RPC remains R1-only.
-- G4: outer BEGIN
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='60s';
CREATE OR REPLACE FUNCTION schoolnet_private.r25_ped_physical_guard()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; j jsonb:=to_jsonb(NEW); c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; a schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE; prior_scope uuid; prior_seq integer; expected uuid; previous_snapshot schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE;
BEGIN
 IF TG_OP='UPDATE' AND NEW.r25_scope_id IS DISTINCT FROM OLD.r25_scope_id THEN RAISE EXCEPTION 'R25_PED_MARKER_IMMUTABLE' USING ERRCODE='42501';END IF;
 IF NEW.r25_scope_id IS NULL THEN RETURN NEW;END IF;
 SELECT * INTO s FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes WHERE id=NEW.r25_scope_id FOR SHARE;
 IF NOT FOUND OR NEW.school_id IS DISTINCT FROM s.school_id OR NOT schoolnet_private.r25_ped_valid(s) OR s.valid_until<=clock_timestamp() THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_SCOPE' USING ERRCODE='42501';END IF;
 IF j ? 'school_year_id' AND j->>'school_year_id' IS DISTINCT FROM s.school_year_id::text
 OR j ? 'class_id' AND j->>'class_id' IS DISTINCT FROM s.class_id::text
 OR j ? 'period_id' AND j->>'period_id' IS DISTINCT FROM s.period_id::text
 OR j ? 'student_id' AND j->>'student_id' IS DISTINCT FROM s.student_id::text THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_SCOPE' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 CASE TG_TABLE_NAME
 WHEN 'school_bulletin_v2_policy_versions' THEN
  IF auth.uid() IS DISTINCT FROM s.created_by OR public.get_my_role()::text IS DISTINCT FROM 'admin' OR NEW.status<>'approved' OR NEW.approved_at IS NULL THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_ACTOR' USING ERRCODE='42501';END IF;
 WHEN 'school_bulletin_v2_subject_visa_events' THEN
  IF NEW.teacher_id IS DISTINCT FROM s.teacher_id OR auth.uid() IS DISTINCT FROM s.teacher_id OR NOT (NEW.subject_id=ANY(s.subject_ids)) THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_ACTOR' USING ERRCODE='42501';END IF;
  IF NEW.previous_id IS NOT NULL THEN SELECT r25_scope_id,sequence_no INTO prior_scope,prior_seq FROM schoolnet_private.school_bulletin_v2_subject_visa_events WHERE id=NEW.previous_id AND subject_id=NEW.subject_id; IF NOT FOUND OR prior_scope IS DISTINCT FROM s.id OR prior_seq+1<>NEW.sequence_no THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_CHAIN' USING ERRCODE='42501';END IF;END IF;
 WHEN 'school_bulletin_v2_council_events' THEN
  expected:=CASE WHEN NEW.action='proposed' THEN s.teacher_id ELSE s.approver_id END;
  IF NEW.principal_mandate_id IS DISTINCT FROM s.principal_id OR NEW.actor_id IS DISTINCT FROM expected OR auth.uid() IS DISTINCT FROM expected THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_ACTOR' USING ERRCODE='42501';END IF;
  IF NEW.previous_id IS NOT NULL THEN SELECT r25_scope_id,sequence_no INTO prior_scope,prior_seq FROM schoolnet_private.school_bulletin_v2_council_events WHERE id=NEW.previous_id; IF NOT FOUND OR prior_scope IS DISTINCT FROM s.id OR prior_seq+1<>NEW.sequence_no THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_CHAIN' USING ERRCODE='42501';END IF;END IF;
 WHEN 'school_student_identity_events' THEN
  IF NEW.actor_id IS DISTINCT FROM s.approver_id OR auth.uid() IS DISTINCT FROM s.approver_id THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_ACTOR' USING ERRCODE='42501';END IF;
  IF NEW.previous_id IS NOT NULL THEN SELECT r25_scope_id,sequence_no INTO prior_scope,prior_seq FROM schoolnet_private.school_student_identity_events WHERE id=NEW.previous_id; IF NOT FOUND OR prior_scope IS DISTINCT FROM s.id OR prior_seq+1<>NEW.sequence_no THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_CHAIN' USING ERRCODE='42501';END IF;END IF;
 WHEN 'school_bulletin_v2_snapshots' THEN
  IF auth.uid() IS DISTINCT FROM s.teacher_id OR NEW.document_revision NOT BETWEEN 1 AND 50 OR NEW.source_projection->>'principalMandateId' IS DISTINCT FROM s.principal_id::text OR NEW.source_projection->'professional'->>'format' IS DISTINCT FROM 'SCHOOLNET_PROFESSIONAL_A4_V1' OR NEW.source_digest IS DISTINCT FROM encode(sha256(convert_to(NEW.source_projection::text,'UTF8')),'hex') OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_policy_versions WHERE id=NEW.policy_id AND r25_scope_id=s.id AND status='approved') THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_SNAPSHOT' USING ERRCODE='42501';END IF;
  IF NEW.document_revision>1 THEN
   SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE r25_scope_id=s.id FOR UPDATE;
   IF NOT FOUND OR c.state NOT IN ('correction_requested','refused') OR NEW.document_revision<>c.document_revision+1 THEN RAISE EXCEPTION 'R25_REV_SNAPSHOT_ORDER' USING ERRCODE='42501';END IF;
   SELECT * INTO previous_snapshot FROM schoolnet_private.school_bulletin_v2_snapshots WHERE id=c.snapshot_id AND r25_scope_id=s.id;
   IF NOT FOUND OR NEW.policy_id IS DISTINCT FROM previous_snapshot.policy_id OR NEW.source_digest IS NOT DISTINCT FROM previous_snapshot.source_digest THEN RAISE EXCEPTION 'R25_REV_SNAPSHOT_ORDER' USING ERRCODE='42501';END IF;
  END IF;
 WHEN 'school_bulletin_v2_cases' THEN
  SELECT * INTO a FROM schoolnet_private.school_bulletin_v2_snapshots WHERE id=NEW.snapshot_id AND r25_scope_id=s.id;
  IF NOT FOUND OR NEW.requester_id IS DISTINCT FROM s.teacher_id OR NEW.document_revision IS DISTINCT FROM a.document_revision OR NEW.publication_authorizer_id IS NOT NULL THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_CASE' USING ERRCODE='42501';END IF;
  IF TG_OP='INSERT' THEN
   IF auth.uid() IS DISTINCT FROM s.teacher_id OR NEW.state<>'submitted' OR NEW.row_version<>2 OR NEW.document_revision<>1 OR NEW.approver_id IS NOT NULL THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_CASE' USING ERRCODE='42501';END IF;
  ELSE
   IF OLD.state='submitted' AND NEW.state IN ('correction_requested','refused') THEN
    IF auth.uid() IS DISTINCT FROM s.approver_id OR OLD.approver_id IS NOT NULL OR NEW.approver_id IS NOT NULL OR NEW.row_version<>OLD.row_version+1 OR (to_jsonb(NEW)-ARRAY['state','row_version','updated_at']) IS DISTINCT FROM (to_jsonb(OLD)-ARRAY['state','row_version','updated_at'])
    OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=OLD.id AND r25_scope_id=s.id AND action='review_submitted' AND to_version=OLD.row_version)
    THEN RAISE EXCEPTION 'R25_REV_DECISION_TRANSITION' USING ERRCODE='42501';END IF;
   ELSIF OLD.state IN ('correction_requested','refused') AND NEW.state='submitted' THEN
    IF auth.uid() IS DISTINCT FROM s.teacher_id OR NEW.approver_id IS NOT NULL OR NEW.row_version<>OLD.row_version+2 OR NEW.document_revision<>OLD.document_revision+1 OR NEW.snapshot_id=OLD.snapshot_id OR (to_jsonb(NEW)-ARRAY['state','row_version','document_revision','snapshot_id','updated_at']) IS DISTINCT FROM (to_jsonb(OLD)-ARRAY['state','row_version','document_revision','snapshot_id','updated_at'])
    OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=OLD.id AND r25_scope_id=s.id AND action IN ('correction_requested','approval_refused') AND to_version=OLD.row_version)
    THEN RAISE EXCEPTION 'R25_REV_RESUBMIT_TRANSITION' USING ERRCODE='42501';END IF;
   ELSE
    -- Approval concerns only the exact currently submitted revision and its causal event.
    IF auth.uid() IS DISTINCT FROM s.approver_id OR OLD.state<>'submitted' OR OLD.row_version<2 OR NEW.state<>'approved' OR NEW.row_version<>OLD.row_version+1 OR NEW.approver_id IS DISTINCT FROM s.approver_id OR (to_jsonb(NEW)-ARRAY['state','row_version','approver_id','updated_at']) IS DISTINCT FROM (to_jsonb(OLD)-ARRAY['state','row_version','approver_id','updated_at']) OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=OLD.id AND r25_scope_id=s.id AND action='review_submitted' AND actor_id=s.teacher_id AND to_version=OLD.row_version) THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_CASE' USING ERRCODE='42501';END IF;
   END IF;
  END IF;
 WHEN 'school_bulletin_v2_events' THEN
  SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=NEW.case_id AND r25_scope_id=s.id;
  IF NOT FOUND THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_CASE' USING ERRCODE='42501';END IF;
  expected:=CASE WHEN NEW.action IN ('approval_granted','correction_requested','approval_refused') THEN s.approver_id ELSE s.teacher_id END;
  IF NEW.actor_id IS DISTINCT FROM expected OR auth.uid() IS DISTINCT FROM expected OR (CASE WHEN NEW.action IN ('correction_requested','approval_refused') THEN NEW.reason IS NULL OR char_length(btrim(NEW.reason)) NOT BETWEEN 5 AND 2000 ELSE NEW.reason IS NOT NULL END) OR NOT (
   (NEW.action='case_opened' AND c.state='submitted' AND NEW.from_state='none' AND NEW.to_state='draft' AND NEW.from_version=0 AND NEW.to_version=1)
   OR (NEW.action='review_submitted' AND c.state='submitted' AND NEW.from_state='draft' AND NEW.to_state='submitted' AND NEW.from_version=1 AND NEW.to_version=2 AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND r25_scope_id=s.id AND action='case_opened' AND to_version=1))
   OR (NEW.action='approval_granted' AND c.state='approved' AND NEW.from_state='submitted' AND NEW.to_state='approved' AND NEW.to_version=c.row_version AND NEW.from_version+1=NEW.to_version AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND r25_scope_id=s.id AND action='review_submitted' AND actor_id=s.teacher_id AND to_version=NEW.from_version))
   OR (NEW.action IN ('correction_requested','approval_refused') AND c.state=CASE NEW.action WHEN 'correction_requested' THEN 'correction_requested' ELSE 'refused' END AND NEW.from_state='submitted' AND NEW.to_state=c.state AND NEW.to_version=c.row_version AND NEW.from_version+1=NEW.to_version AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND r25_scope_id=s.id AND action='review_submitted' AND to_version=NEW.from_version))
   OR (NEW.action='revision_started' AND c.state='submitted' AND c.document_revision>1 AND NEW.from_state IN ('correction_requested','refused') AND NEW.to_state='draft' AND NEW.to_version=c.row_version-1 AND NEW.from_version+1=NEW.to_version AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND r25_scope_id=s.id AND action IN ('correction_requested','approval_refused') AND to_state=NEW.from_state AND to_version=NEW.from_version))
   OR (NEW.action='review_submitted' AND c.state='submitted' AND c.document_revision>1 AND NEW.from_state='draft' AND NEW.to_state='submitted' AND NEW.to_version=c.row_version AND NEW.from_version+1=NEW.to_version AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND r25_scope_id=s.id AND action='revision_started' AND to_version=NEW.from_version))
  ) THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_ACTOR' USING ERRCODE='42501';END IF;
 ELSE RAISE EXCEPTION 'R25_PED_PHYSICAL_SCOPE' USING ERRCODE='42501';
 END CASE;
 RETURN NEW;
END $f$;
CREATE OR REPLACE FUNCTION schoolnet_private.r25_revision_transition_complete()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $f$
BEGIN
 IF NEW.r25_scope_id IS NULL THEN RETURN NULL;END IF;
 IF OLD.state='submitted' AND NEW.state='approved' THEN
  IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events e WHERE e.case_id=NEW.id AND e.r25_scope_id=NEW.r25_scope_id AND e.from_version=OLD.row_version AND e.to_version=NEW.row_version AND e.from_state=OLD.state AND e.to_state=NEW.state AND e.actor_id=NEW.approver_id AND e.action='approval_granted' AND e.reason IS NULL) THEN RAISE EXCEPTION 'R25_REV_EVENT_REQUIRED' USING ERRCODE='42501';END IF;
 ELSIF OLD.state='submitted' AND NEW.state IN ('correction_requested','refused') THEN
  IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events e WHERE e.case_id=NEW.id AND e.r25_scope_id=NEW.r25_scope_id AND e.from_version=OLD.row_version AND e.to_version=NEW.row_version AND e.from_state=OLD.state AND e.to_state=NEW.state AND e.action=CASE NEW.state WHEN 'refused' THEN 'approval_refused' ELSE 'correction_requested' END) THEN RAISE EXCEPTION 'R25_REV_EVENT_REQUIRED' USING ERRCODE='42501';END IF;
 ELSIF OLD.state IN ('correction_requested','refused') AND NEW.state='submitted' THEN
  IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events e JOIN schoolnet_private.school_bulletin_v2_events n ON n.case_id=e.case_id AND n.r25_scope_id=e.r25_scope_id AND n.from_version=e.to_version AND n.to_version=NEW.row_version AND n.action='review_submitted' AND n.from_state='draft' AND n.to_state='submitted' WHERE e.case_id=NEW.id AND e.r25_scope_id=NEW.r25_scope_id AND e.action='revision_started' AND e.from_state=OLD.state AND e.to_state='draft' AND e.from_version=OLD.row_version AND e.to_version=OLD.row_version+1) THEN RAISE EXCEPTION 'R25_REV_EVENT_REQUIRED' USING ERRCODE='42501';END IF;
 END IF;
 RETURN NULL;
END $f$;
CREATE OR REPLACE FUNCTION schoolnet_private.r25_api_pedagogical_revision_read(p_school uuid,p_scope uuid,p_revision integer)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; snap schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE; selected schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE; pkg jsonb; events jsonb; versions jsonb; actor_role text; editable boolean; ack boolean; identity jsonb; council jsonb; subjects jsonb:='[]'::jsonb; sub uuid;
BEGIN
 s:=schoolnet_private.r25_ped_api_scope(p_school,p_scope,NULL,false);
 actor_role:=CASE WHEN auth.uid()=s.teacher_id THEN 'teacher' ELSE 'approver' END;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE r25_scope_id=s.id AND school_id=s.school_id FOR SHARE;
 IF NOT FOUND OR c.state NOT IN ('submitted','correction_requested','refused','approved') THEN RAISE EXCEPTION 'R25_REV_CASE' USING ERRCODE='PT409';END IF;
 snap:=schoolnet_private.r25_ped_current_snapshot(c);
 IF p_revision IS NULL THEN p_revision:=c.document_revision;END IF;
 IF p_revision NOT BETWEEN 1 AND c.document_revision THEN RAISE EXCEPTION 'R25_REV_NUMBER' USING ERRCODE='22023';END IF;
 SELECT * INTO selected FROM schoolnet_private.school_bulletin_v2_snapshots x WHERE x.r25_scope_id=s.id AND x.school_id=s.school_id AND x.school_year_id=s.school_year_id AND x.class_id=s.class_id AND x.period_id=s.period_id AND x.student_id=s.student_id AND x.document_revision=p_revision AND x.policy_id=snap.policy_id AND x.source_digest=encode(sha256(convert_to(x.source_projection::text,'UTF8')),'hex');
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_REV_SNAPSHOT' USING ERRCODE='42501';END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('eventId',e.id,'action',e.action,'fromState',e.from_state,'toState',e.to_state,'fromVersion',e.from_version,'toVersion',e.to_version,'reason',e.reason,'actorName',coalesce(nullif(btrim(p.full_name),''),'Compte scolaire'),'createdAt',e.created_at) ORDER BY e.to_version),'[]'::jsonb) INTO events FROM schoolnet_private.school_bulletin_v2_events e JOIN public.profiles p ON p.id=e.actor_id WHERE e.case_id=c.id AND e.r25_scope_id=s.id AND e.school_id=s.school_id;
 SELECT coalesce(jsonb_agg(jsonb_build_object('revision',x.document_revision,'digest',x.source_digest,'capturedAt',x.captured_at) ORDER BY x.document_revision),'[]'::jsonb) INTO versions FROM schoolnet_private.school_bulletin_v2_snapshots x WHERE x.r25_scope_id=s.id AND x.school_id=s.school_id;
 IF jsonb_array_length(versions)<>c.document_revision OR jsonb_array_length(events)<>c.row_version OR c.row_version>150 THEN RAISE EXCEPTION 'R25_REV_CHAIN' USING ERRCODE='42501';END IF;
 editable:=c.state IN ('correction_requested','refused') AND c.document_revision<50;
 pkg:=schoolnet_private.r25_ped_package(s.school_id,s.period_id,s.class_id,s.student_id);
 ack:=coalesce(pkg->'source'->'professional'->'attendance'->>'state'='no_sessions',false);
 IF editable THEN
  identity:=schoolnet_private.r25_ped_identity_read(s.school_id,s.period_id,s.class_id,s.student_id);
  council:=schoolnet_private.r25_ped_council_read(s.school_id,s.period_id,s.class_id,s.student_id);
  IF actor_role='teacher' THEN
   FOREACH sub IN ARRAY s.subject_ids LOOP
    subjects:=subjects||(schoolnet_private.r25_ped_subject_read(s.school_id,s.period_id,s.class_id,s.student_id,sub)->'subjects');
   END LOOP;
  ELSE
   subjects:=schoolnet_private.r25_ped_subject_read(s.school_id,s.period_id,s.class_id,s.student_id,NULL)->'subjects';
  END IF;
 END IF;
 PERFORM schoolnet_private.r25_ped_writer_finish(s);
 RETURN jsonb_build_object('schoolId',s.school_id,'scopeId',s.id,'caseId',c.id,'actorRole',actor_role,'caseState',c.state,'caseVersion',c.row_version,'documentRevision',c.document_revision,'selectedRevision',p_revision,'submittedDigest',snap.source_digest,'selectedDigest',selected.source_digest,'frozenPreview',selected.source_projection,'liveState',pkg->>'state','liveDigest',pkg->>'digest','livePreview',CASE WHEN editable THEN pkg->'source' ELSE NULL END,'sourceMatches',coalesce(pkg->>'state'='ready' AND pkg->>'digest'=snap.source_digest AND pkg->'source'=snap.source_projection,false),'canPrepare',editable,'canDecide',actor_role='approver' AND c.state='submitted','canApprove',coalesce(actor_role='approver' AND c.state='submitted' AND c.document_revision>1 AND p_revision=c.document_revision AND pkg->>'state'='ready' AND pkg->>'digest'=snap.source_digest AND pkg->'source'=snap.source_projection,false),'canResubmit',coalesce(actor_role='teacher' AND editable AND pkg->>'state'='ready' AND pkg->>'digest'<>snap.source_digest,false),'requiresAttendanceAck',ack,'identity',identity,'subjects',subjects,'council',council,'events',events,'revisions',versions,'specimenOnly',true);
END $f$;
CREATE FUNCTION schoolnet_private.r25_api_pedagogical_revision_approve(p_school uuid,p_scope uuid,p_case uuid,p_revision integer,p_version integer,p_key text,p_expected_digest text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; snap schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE; pkg jsonb; k text; prior schoolnet_private.school_bulletin_v2_events%ROWTYPE; replayed boolean:=false;
BEGIN
 s:=schoolnet_private.r25_ped_api_scope(p_school,p_scope,'approver',false);
 IF p_revision IS NULL OR p_revision NOT BETWEEN 2 AND 50 OR p_version IS NULL OR p_version NOT BETWEEN 5 AND 149 OR p_key IS NULL OR char_length(p_key) NOT BETWEEN 8 AND 100 OR p_expected_digest IS NULL OR p_expected_digest!~'^[0-9a-f]{64}$' THEN RAISE EXCEPTION 'R25_REV_APPROVE_INVALID' USING ERRCODE='22023';END IF;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case AND school_id=s.school_id AND r25_scope_id=s.id FOR UPDATE;
 IF NOT FOUND OR c.requester_id IS DISTINCT FROM s.teacher_id OR c.requester_id=auth.uid() THEN RAISE EXCEPTION 'R25_REV_DENIED' USING ERRCODE='42501';END IF;
 IF c.document_revision IS DISTINCT FROM p_revision THEN RAISE EXCEPTION 'R25_REV_CHANGED' USING ERRCODE='PT409';END IF;
 snap:=schoolnet_private.r25_ped_current_snapshot(c);
 pkg:=schoolnet_private.r25_ped_package(s.school_id,s.period_id,s.class_id,s.student_id);
 IF pkg->>'state' IS DISTINCT FROM 'ready' OR pkg->>'digest' IS DISTINCT FROM p_expected_digest OR snap.source_digest IS DISTINCT FROM p_expected_digest OR pkg->'source' IS DISTINCT FROM snap.source_projection OR pkg->'source'->>'principalMandateId' IS DISTINCT FROM s.principal_id::text THEN RAISE EXCEPTION 'R25_PED_SOURCE_CHANGED' USING ERRCODE='PT409';END IF;
 k:='r25-revision-approve:'||p_key;
 SELECT * INTO prior FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND idempotency_key=k;
 IF FOUND THEN
  IF c.state<>'approved' OR c.row_version<>p_version+1 OR c.approver_id IS DISTINCT FROM auth.uid() OR prior.actor_id IS DISTINCT FROM auth.uid() OR prior.action<>'approval_granted' OR prior.from_version<>p_version OR prior.to_version<>c.row_version THEN RAISE EXCEPTION 'R25_REV_KEY_CONFLICT' USING ERRCODE='PT409';END IF;
  replayed:=true;
 ELSE
  IF c.state<>'submitted' OR c.row_version<>p_version OR c.approver_id IS NOT NULL OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND r25_scope_id=s.id AND action='review_submitted' AND actor_id=s.teacher_id AND to_version=p_version) THEN RAISE EXCEPTION 'R25_REV_CHANGED' USING ERRCODE='PT409';END IF;
  UPDATE schoolnet_private.school_bulletin_v2_cases SET state='approved',approver_id=auth.uid(),row_version=row_version+1,updated_at=clock_timestamp() WHERE id=c.id RETURNING * INTO c;
  INSERT INTO schoolnet_private.school_bulletin_v2_events(r25_scope_id,school_id,case_id,actor_id,action,from_state,to_state,from_version,to_version,idempotency_key,created_at)
  VALUES(s.id,s.school_id,c.id,auth.uid(),'approval_granted','submitted','approved',p_version,c.row_version,k,greatest(clock_timestamp(),(SELECT max(created_at)+interval '1 microsecond' FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id)));
 END IF;
 PERFORM schoolnet_private.r25_ped_writer_finish(s);
 RETURN jsonb_build_object('scopeId',s.id,'caseId',c.id,'state',c.state,'version',c.row_version,'documentRevision',c.document_revision,'replayed',replayed,'specimenOnly',true);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_pedagogical_revision_approve(uuid,uuid,uuid,integer,integer,text,text) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_pedagogical_revision_approve(p_school uuid,p_scope uuid,p_case uuid,p_revision integer,p_version integer,p_key text,p_expected_digest text)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_pedagogical_revision_approve(p_school,p_scope,p_case,p_revision,p_version,p_key,p_expected_digest);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_pedagogical_revision_approve(uuid,uuid,uuid,integer,integer,text,text) FROM PUBLIC,anon,authenticated,service_role;
-- G4: outer COMMIT


-- G4 CHECKPOINT 10 / 09ac8259660d48d517191a4679cd122e5bf87418 / supabase/proposals/r25f2c2b_revision_ui_CANDIDATE_ONLY.sql
-- F2C2B candidate: allow existing preparation read controls for explicitly returned/refused cases.
-- No writes or grants. Install after F2C2A; approval and PDF gates remain separate.
-- G4: outer BEGIN
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';
CREATE OR REPLACE FUNCTION schoolnet_private.r25_api_pedagogical_read(p_school uuid,p_scope uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; frozen schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE;
 actor_role text; identity jsonb; council jsonb; subjects jsonb:='[]'::jsonb; own_subject jsonb; sub uuid; pkg jsonb; preview jsonb; submitted_digest text; matches boolean; policy_ready boolean;
BEGIN
 s:=schoolnet_private.r25_ped_api_scope(p_school,p_scope,NULL,false);
 actor_role:=CASE WHEN auth.uid()=s.teacher_id THEN 'teacher' ELSE 'approver' END;
 SELECT x.* INTO c FROM schoolnet_private.school_bulletin_v2_cases x WHERE x.r25_scope_id=s.id AND x.school_id=s.school_id;
 IF FOUND AND (c.document_revision NOT BETWEEN 1 AND 50 OR c.state NOT IN ('submitted','approved','correction_requested','refused')) THEN RAISE EXCEPTION 'R25_PED_API_CASE' USING ERRCODE='PT409';END IF;
 identity:=schoolnet_private.r25_ped_identity_read(s.school_id,s.period_id,s.class_id,s.student_id);
 council:=schoolnet_private.r25_ped_council_read(s.school_id,s.period_id,s.class_id,s.student_id);
 IF actor_role='teacher' THEN
  FOREACH sub IN ARRAY s.subject_ids LOOP
   own_subject:=schoolnet_private.r25_ped_subject_read(s.school_id,s.period_id,s.class_id,s.student_id,sub);
   IF jsonb_array_length(own_subject->'subjects')<>1 THEN RAISE EXCEPTION 'R25_PED_API_CASE' USING ERRCODE='42501';END IF;
   subjects:=subjects||(own_subject->'subjects');
  END LOOP;
 ELSE
  subjects:=schoolnet_private.r25_ped_subject_read(s.school_id,s.period_id,s.class_id,s.student_id,NULL)->'subjects';
 END IF;
 IF jsonb_array_length(subjects) IS DISTINCT FROM cardinality(s.subject_ids) THEN RAISE EXCEPTION 'R25_PED_API_CASE' USING ERRCODE='42501';END IF;
 -- Read controls from the existing kernel, but disable all preparation
 -- actions once a case exists. Never let a stale preview imply edit rights.
 IF c.id IS NOT NULL AND (c.state NOT IN ('correction_requested','refused') OR c.document_revision>=50) THEN
  identity:=jsonb_set(identity,'{identity,canEdit}','false'::jsonb);
  council:=council||jsonb_build_object('canPropose',false,'canConfirm',false,'canReturn',false);
  SELECT coalesce(jsonb_agg(v.item||jsonb_build_object('canSign',false,'canRevoke',false) ORDER BY v.ordinality),'[]'::jsonb) INTO subjects FROM jsonb_array_elements(subjects) WITH ORDINALITY v(item,ordinality);
 END IF;
 pkg:=schoolnet_private.r25_ped_package(s.school_id,s.period_id,s.class_id,s.student_id);
 policy_ready:=EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_policy_versions p WHERE p.r25_scope_id=s.id AND p.school_id=s.school_id AND p.status='approved' AND p.required_fields='["subject_appreciations","general_appreciation"]'::jsonb);
 IF c.id IS NOT NULL THEN
  frozen:=schoolnet_private.r25_ped_current_snapshot(c);
  submitted_digest:=frozen.source_digest;
  matches:=coalesce(pkg->>'state'='ready' AND pkg->>'digest'=frozen.source_digest AND pkg->'source'=frozen.source_projection,false);
  preview:=frozen.source_projection;
 ELSE
  submitted_digest:=NULL;matches:=NULL;preview:=pkg->'source';
 END IF;
 -- The preview is the exact marked learner's projection, never raw
 -- attendance rows, classmate identities, photo bytes, or privileged paths.
 PERFORM schoolnet_private.r25_ped_writer_finish(s);
 RETURN jsonb_build_object('scopeId',s.id,'schoolId',s.school_id,'schoolYearId',s.school_year_id,'classId',s.class_id,'periodId',s.period_id,'studentId',s.student_id,'actorRole',actor_role,'validUntil',s.valid_until,'caseId',c.id,'caseVersion',c.row_version,'caseState',c.state,'packageState',pkg->>'state','liveDigest',pkg->>'digest','submittedDigest',submitted_digest,'sourceMatches',matches,'policyReady',policy_ready,'identity',identity,'subjects',subjects,'council',council,'preview',preview,'requiresAttendanceAck',coalesce(pkg->'source'->'professional'->'attendance'->>'state'='no_sessions',false),'canSubmit',coalesce(actor_role='teacher' AND c.id IS NULL AND policy_ready AND pkg->>'state'='ready',false),'canApprove',coalesce(actor_role='approver' AND c.state='submitted' AND c.row_version=2 AND policy_ready AND matches,false),'specimenOnly',true);
END $f$;
-- G4: outer COMMIT


-- G4 CHECKPOINT 11 / 81dc59ebe42649595730a8549b07fb64bf4f5956 / supabase/proposals/r25c1_publication_binding_CANDIDATE_ONLY.sql
-- R2.5-C.1 CANDIDATE ONLY: immutable binding and actor policy.
-- Internal kernel only; no API or publication transition. Requires R2.5-B.
-- R2's fixed-scope tables and functions remain untouched. Do not install on hosted DB.
-- G4: outer BEGIN
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';
CREATE TABLE schoolnet_private.school_bulletin_publication_bindings (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 school_id uuid NOT NULL,
 case_id uuid NOT NULL,
 configuration_id uuid NOT NULL,
 document_revision integer NOT NULL CHECK(document_revision>0),
 case_version integer NOT NULL CHECK(case_version>0),
 snapshot_id uuid NOT NULL,
 requester_id uuid NOT NULL REFERENCES public.profiles(id),
 approver_id uuid NOT NULL REFERENCES public.profiles(id),
 authorizer_id uuid NOT NULL REFERENCES public.profiles(id),
 publisher_id uuid NOT NULL REFERENCES public.profiles(id),
 approver_membership_id uuid NOT NULL REFERENCES public.schoolnet_school_memberships(id),
 approver_assigned_at timestamptz NOT NULL,
 authorizer_membership_id uuid NOT NULL REFERENCES public.schoolnet_school_memberships(id),
 authorizer_assigned_at timestamptz NOT NULL,
 publisher_membership_id uuid NOT NULL REFERENCES public.schoolnet_school_memberships(id),
 publisher_assigned_at timestamptz NOT NULL,
 created_by uuid NOT NULL REFERENCES public.profiles(id),
 decision_reference text NOT NULL CHECK(char_length(btrim(decision_reference)) BETWEEN 5 AND 500),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(case_id,document_revision),
 FOREIGN KEY(school_id,case_id) REFERENCES schoolnet_private.school_bulletin_v2_cases(school_id,id),
 FOREIGN KEY(school_id,snapshot_id) REFERENCES schoolnet_private.school_bulletin_v2_snapshots(school_id,id),
 FOREIGN KEY(school_id,configuration_id) REFERENCES schoolnet_private.school_bulletin_publication_config_versions(school_id,id),
 CHECK(requester_id NOT IN (approver_id,authorizer_id,publisher_id))
);
CREATE INDEX r25_binding_school ON schoolnet_private.school_bulletin_publication_bindings(school_id);
ALTER TABLE schoolnet_private.school_bulletin_publication_bindings ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE schoolnet_private.school_bulletin_publication_bindings FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER r25_binding_immutable_rows BEFORE UPDATE OR DELETE ON schoolnet_private.school_bulletin_publication_bindings
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_config_immutable();
CREATE TRIGGER r25_binding_immutable_truncate BEFORE TRUNCATE ON schoolnet_private.school_bulletin_publication_bindings
 FOR EACH STATEMENT EXECUTE FUNCTION schoolnet_private.r25_config_immutable();

-- A single rule for all future write/read paths. Nulls and unknown modes fail closed.
CREATE FUNCTION schoolnet_private.r25_actor_matrix(p_mode text,p_requester uuid,p_approver uuid,p_authorizer uuid,p_publisher uuid)
RETURNS boolean LANGUAGE sql IMMUTABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT coalesce(p_requester IS NOT NULL AND p_approver IS NOT NULL AND p_authorizer IS NOT NULL AND p_publisher IS NOT NULL
  AND p_requester NOT IN (p_approver,p_authorizer,p_publisher)
  AND CASE p_mode
   WHEN 'simplified' THEN p_approver=p_authorizer AND p_approver=p_publisher
   WHEN 'advanced' THEN p_approver<>p_authorizer AND p_approver<>p_publisher AND p_authorizer<>p_publisher
   ELSE false END,false);
$f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_actor_matrix(text,uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Match the real account and exact membership incarnation, never caller JWT metadata.
CREATE FUNCTION schoolnet_private.r25_membership(p_school uuid,p_actor uuid,p_membership uuid,p_assigned_at timestamptz)
RETURNS public.schoolnet_school_memberships LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
DECLARE m public.schoolnet_school_memberships%ROWTYPE;
BEGIN
 SELECT sm.* INTO STRICT m FROM public.schoolnet_school_memberships sm
 JOIN public.profiles pr ON pr.id=sm.user_id AND pr.role::text='school_admin'
 JOIN auth.users u ON u.id=sm.user_id AND u.deleted_at IS NULL
  AND (u.banned_until IS NULL OR u.banned_until<clock_timestamp())
  AND NOT coalesce(u.is_anonymous,false) AND u.email_confirmed_at IS NOT NULL
 WHERE sm.school_id=p_school AND sm.user_id=p_actor AND sm.member_role='school_admin' AND sm.status='active' AND sm.revoked_at IS NULL
 AND (p_membership IS NULL OR sm.id=p_membership)
 AND (p_assigned_at IS NULL OR sm.assigned_at=p_assigned_at)
 FOR SHARE OF sm,pr,u;
 IF m.assigned_at IS NULL THEN RAISE EXCEPTION 'R25_BINDING_MEMBERSHIP' USING ERRCODE='42501';END IF;
 RETURN m;
EXCEPTION WHEN no_data_found OR too_many_rows THEN
 RAISE EXCEPTION 'R25_BINDING_MEMBERSHIP' USING ERRCODE='42501';
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_membership(uuid,uuid,uuid,timestamptz) FROM PUBLIC,anon,authenticated,service_role;

-- Keep the old pilot exclusively on its original pathway. Never bind old
-- authorizations, requests, receipts, mandates, family grants or publications.
CREATE FUNCTION schoolnet_private.r25_binding_no_legacy(p_case uuid)
RETURNS void LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
BEGIN
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_publication_mandates WHERE case_id=p_case)
 OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_publication_authorization_events WHERE case_id=p_case)
 OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_publication_requests WHERE case_id=p_case)
 OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_publication_events WHERE case_id=p_case)
 OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_publication_file_receipts WHERE case_id=p_case)
 OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_publication_receipt_uses WHERE case_id=p_case)
 OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_family_test_access WHERE case_id=p_case)
 THEN RAISE EXCEPTION 'R25_BINDING_LEGACY_CASE' USING ERRCODE='PT409';END IF;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_binding_no_legacy(uuid) FROM PUBLIC,anon,authenticated,service_role;

-- While C.1 has no closing transition, ALL bindings conservatively block
-- configuration changes. C.2 must supply an immutable terminal event, with
-- a reviewed guard for correction, cancellation, withdrawal and historical use.
-- Use the same school row lock as R2.5-B even for owner-side inserts.
CREATE FUNCTION schoolnet_private.r25_config_binding_fence()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $f$
BEGIN
 PERFORM 1 FROM public.schoolnet_schools WHERE id=NEW.school_id FOR UPDATE;
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_bindings b WHERE b.school_id=NEW.school_id)
 THEN RAISE EXCEPTION 'R25_CONFIG_BOUND_CIRCUIT' USING ERRCODE='PT409';END IF;
 RETURN NEW;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_config_binding_fence() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER r25_config_binding_fence BEFORE INSERT ON schoolnet_private.school_bulletin_publication_config_versions
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_config_binding_fence();

-- Owner-only internal kernel: the actor must still be a real Super Admin.
-- It binds the approved dossier to a current configuration + nominated actors.
-- Does NOT grant approval, publication or family access.
CREATE FUNCTION schoolnet_private.r25_bind_case(p_school uuid,p_case uuid,p_expected_case_version integer,p_expected_config_version integer,p_authorizer uuid,p_publisher uuid,p_reason text)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET lock_timeout='2s' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE;
 cfg schoolnet_private.school_bulletin_publication_config_versions%ROWTYPE;
 am public.schoolnet_school_memberships%ROWTYPE; zm public.schoolnet_school_memberships%ROWTYPE; pm public.schoolnet_school_memberships%ROWTYPE;
 result uuid; why text:=btrim(p_reason);
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_config_scope(p_school,true,true);
 IF p_case IS NULL OR p_expected_case_version IS NULL OR p_expected_case_version<1 OR p_expected_config_version IS NULL OR p_expected_config_version<1
 OR why IS NULL OR char_length(why) NOT BETWEEN 5 AND 500 THEN RAISE EXCEPTION 'R25_BINDING_INVALID' USING ERRCODE='22023';END IF;
 SELECT * INTO cfg FROM schoolnet_private.school_bulletin_publication_config_versions WHERE school_id=p_school ORDER BY version DESC LIMIT 1;
 IF NOT FOUND OR cfg.version IS DISTINCT FROM p_expected_config_version THEN RAISE EXCEPTION 'R25_BINDING_CONFIG' USING ERRCODE='PT409';END IF;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case AND school_id=p_school FOR UPDATE;
 IF NOT FOUND OR c.state IS DISTINCT FROM 'approved' OR c.row_version IS DISTINCT FROM p_expected_case_version OR c.document_revision<1
 THEN RAISE EXCEPTION 'R25_BINDING_CASE' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_binding_no_legacy(c.id);
 IF NOT schoolnet_private.r25_actor_matrix(cfg.mode,c.requester_id,c.approver_id,p_authorizer,p_publisher)
 THEN RAISE EXCEPTION 'R25_BINDING_SEPARATION' USING ERRCODE='42501';END IF;
 IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events e WHERE e.school_id=c.school_id AND e.case_id=c.id AND e.actor_id=c.approver_id AND e.action='approval_granted' AND e.to_version=c.row_version)
 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_snapshots s WHERE s.school_id=c.school_id AND s.id=c.snapshot_id AND s.document_revision=c.document_revision AND s.school_year_id=c.school_year_id AND s.class_id=c.class_id AND s.period_id=c.period_id AND s.student_id=c.student_id)
 THEN RAISE EXCEPTION 'R25_BINDING_APPROVAL' USING ERRCODE='42501';END IF;
 am:=schoolnet_private.r25_membership(c.school_id,c.approver_id,NULL,NULL);
 zm:=schoolnet_private.r25_membership(c.school_id,p_authorizer,NULL,NULL);
 pm:=schoolnet_private.r25_membership(c.school_id,p_publisher,NULL,NULL);
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_bindings b WHERE b.case_id=c.id AND b.document_revision=c.document_revision)
 THEN RAISE EXCEPTION 'R25_BINDING_EXISTS' USING ERRCODE='PT409';END IF;
 INSERT INTO schoolnet_private.school_bulletin_publication_bindings(school_id,case_id,configuration_id,document_revision,case_version,snapshot_id,requester_id,approver_id,authorizer_id,publisher_id,approver_membership_id,approver_assigned_at,authorizer_membership_id,authorizer_assigned_at,publisher_membership_id,publisher_assigned_at,created_by,decision_reference)
 VALUES(c.school_id,c.id,cfg.id,c.document_revision,c.row_version,c.snapshot_id,c.requester_id,c.approver_id,p_authorizer,p_publisher,am.id,am.assigned_at,zm.id,zm.assigned_at,pm.id,pm.assigned_at,auth.uid(),why) RETURNING id INTO result;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN result;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_bind_case(uuid,uuid,integer,integer,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;

-- Authorization predicate for future transitions. Must be called in the same
-- transaction as the real transition, before live evidence, mandates, sequence,
-- idempotency, byte proof and storage checks. It is NOT a publication permit.
-- Deliberately fail closed on a changed case or any revoked/replaced membership.
CREATE FUNCTION schoolnet_private.r25_require_binding_actor(p_school uuid,p_case uuid,p_binding uuid,p_action text)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET lock_timeout='2s' AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE;
 c schoolnet_private.school_bulletin_v2_cases%ROWTYPE;
 cfg schoolnet_private.school_bulletin_publication_config_versions%ROWTYPE;
 expected uuid; role_name text;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 role_name:=schoolnet_private.r25_config_scope(p_school,false,true);
 IF role_name IS DISTINCT FROM 'school_admin' THEN RAISE EXCEPTION 'R25_BINDING_ACTOR' USING ERRCODE='42501';END IF;
 SELECT * INTO b FROM schoolnet_private.school_bulletin_publication_bindings x WHERE x.id=p_binding AND x.school_id=p_school AND x.case_id=p_case;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_BINDING_ACTOR' USING ERRCODE='42501';END IF;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases x WHERE x.id=b.case_id AND x.school_id=b.school_id FOR UPDATE;
 IF NOT FOUND OR c.state IS DISTINCT FROM 'approved' OR c.row_version IS DISTINCT FROM b.case_version
 OR c.document_revision IS DISTINCT FROM b.document_revision OR c.snapshot_id IS DISTINCT FROM b.snapshot_id
 OR c.approver_id IS DISTINCT FROM b.approver_id OR c.requester_id IS DISTINCT FROM b.requester_id
 THEN RAISE EXCEPTION 'R25_BINDING_STALE' USING ERRCODE='PT409';END IF;
 SELECT * INTO cfg FROM schoolnet_private.school_bulletin_publication_config_versions x WHERE x.id=b.configuration_id AND x.school_id=b.school_id;
 IF NOT FOUND OR NOT schoolnet_private.r25_actor_matrix(cfg.mode,b.requester_id,b.approver_id,b.authorizer_id,b.publisher_id)
 THEN RAISE EXCEPTION 'R25_BINDING_SEPARATION' USING ERRCODE='42501';END IF;
 expected:=CASE p_action WHEN 'authorize' THEN b.authorizer_id WHEN 'cancel' THEN b.authorizer_id WHEN 'request' THEN b.publisher_id WHEN 'finalize' THEN b.approver_id WHEN 'withdraw' THEN b.publisher_id ELSE NULL END;
 IF expected IS NULL OR expected IS DISTINCT FROM auth.uid() THEN RAISE EXCEPTION 'R25_BINDING_ACTOR' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.r25_membership(b.school_id,b.approver_id,b.approver_membership_id,b.approver_assigned_at);
 PERFORM schoolnet_private.r25_membership(b.school_id,b.authorizer_id,b.authorizer_membership_id,b.authorizer_assigned_at);
 PERFORM schoolnet_private.r25_membership(b.school_id,b.publisher_id,b.publisher_membership_id,b.publisher_assigned_at);
 PERFORM schoolnet_private.r25_binding_no_legacy(c.id);
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN b.id;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_require_binding_actor(uuid,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
-- G4: outer COMMIT


-- G4 CHECKPOINT 12 / 4ddf140e63f05d4ecca42c2e617ab71372c00407 / supabase/proposals/r25c2a_pending_publication_CANDIDATE_ONLY.sql
-- R2.5-C.2-A CANDIDATE ONLY. Pending publication lifecycle, not a release.
-- Requires B and C.1. No public RPC, GRANT, published event or family reader.
-- G4: outer BEGIN
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';

-- Explicit owner-approved, bounded authority for the frozen roster.
CREATE TABLE schoolnet_private.school_bulletin_publication_windows (
 binding_id uuid PRIMARY KEY REFERENCES schoolnet_private.school_bulletin_publication_bindings(id),
 actor_id uuid NOT NULL REFERENCES public.profiles(id),
 valid_from timestamptz NOT NULL,
 valid_until timestamptz NOT NULL,
 reason text NOT NULL CHECK(char_length(btrim(reason)) BETWEEN 5 AND 500),
 CHECK(valid_until>valid_from AND valid_until<=valid_from+interval '7 days')
);

-- One chain per immutable binding. A pending event is never publication proof.
CREATE TABLE schoolnet_private.school_bulletin_publication_pending_events (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 binding_id uuid NOT NULL REFERENCES schoolnet_private.school_bulletin_publication_bindings(id),
 sequence_no integer NOT NULL CHECK(sequence_no>0),
 previous_event_id uuid,
 operation_key uuid NOT NULL,
 actor_id uuid NOT NULL REFERENCES public.profiles(id),
 action text NOT NULL CHECK(action IN ('authorize','request','cancel','abandon')),
 reason text,
 artifact_id uuid REFERENCES schoolnet_private.school_bulletin_v2_pdf_artifacts(id),
 visa_id uuid REFERENCES schoolnet_private.school_bulletin_v2_pilot_visas(id),
 pdf_sha256 text CHECK(pdf_sha256 ~ '^[0-9a-f]{64}$'),
 source_digest text CHECK(source_digest ~ '^[0-9a-f]{64}$'),
 object_fingerprint text CHECK(object_fingerprint ~ '^[0-9a-f]{64}$'),
 bytes integer CHECK(bytes BETWEEN 500 AND 1048576),
 created_at timestamptz NOT NULL,
 expires_at timestamptz,
 UNIQUE(binding_id,id),
 UNIQUE(binding_id,sequence_no),
 UNIQUE(binding_id,operation_key),
 FOREIGN KEY(binding_id,previous_event_id) REFERENCES schoolnet_private.school_bulletin_publication_pending_events(binding_id,id),
 CHECK((sequence_no=1 AND previous_event_id IS NULL) OR (sequence_no>1 AND previous_event_id IS NOT NULL)),
 CHECK((action IN ('authorize','request') AND artifact_id IS NOT NULL AND visa_id IS NOT NULL AND pdf_sha256 IS NOT NULL AND source_digest IS NOT NULL AND object_fingerprint IS NOT NULL AND bytes IS NOT NULL AND expires_at IS NOT NULL AND expires_at>created_at AND expires_at<=created_at+interval '7 days' AND reason IS NULL)
 OR (action IN ('cancel','abandon') AND artifact_id IS NULL AND visa_id IS NULL AND pdf_sha256 IS NULL AND source_digest IS NULL AND object_fingerprint IS NULL AND bytes IS NULL AND expires_at IS NULL AND reason IS NOT NULL AND char_length(btrim(reason)) BETWEEN 5 AND 500))
);
ALTER TABLE schoolnet_private.school_bulletin_publication_windows ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE schoolnet_private.school_bulletin_publication_windows FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER r25_windows_immutable_rows BEFORE UPDATE OR DELETE ON schoolnet_private.school_bulletin_publication_windows FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_config_immutable();
CREATE TRIGGER r25_windows_immutable_truncate BEFORE TRUNCATE ON schoolnet_private.school_bulletin_publication_windows FOR EACH STATEMENT EXECUTE FUNCTION schoolnet_private.r25_config_immutable();
ALTER TABLE schoolnet_private.school_bulletin_publication_pending_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE schoolnet_private.school_bulletin_publication_pending_events FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER r25_pending_events_immutable_rows BEFORE UPDATE OR DELETE ON schoolnet_private.school_bulletin_publication_pending_events FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_config_immutable();
CREATE TRIGGER r25_pending_events_immutable_truncate BEFORE TRUNCATE ON schoolnet_private.school_bulletin_publication_pending_events FOR EACH STATEMENT EXECUTE FUNCTION schoolnet_private.r25_config_immutable();

-- Reciprocal fence: serialize against r25_bind_case's case lock. Existing
-- R2 rows remain intact; updates/revocations of old mandates stay possible.
CREATE FUNCTION schoolnet_private.r25_legacy_insert_fence()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog SET lock_timeout='2s' AS $f$
BEGIN
 PERFORM 1 FROM schoolnet_private.school_bulletin_v2_cases WHERE id=NEW.case_id FOR UPDATE;
 IF NOT FOUND OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_bindings WHERE case_id=NEW.case_id)
 THEN RAISE EXCEPTION 'R25_LEGACY_BOUND_CASE' USING ERRCODE='PT409';END IF;
 RETURN NEW;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_legacy_insert_fence() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER r25_legacy_insert_fence BEFORE INSERT ON schoolnet_private.school_bulletin_v2_publication_mandates FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_legacy_insert_fence();
CREATE TRIGGER r25_legacy_insert_fence BEFORE INSERT ON schoolnet_private.school_bulletin_v2_publication_authorization_events FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_legacy_insert_fence();
CREATE TRIGGER r25_legacy_insert_fence BEFORE INSERT ON schoolnet_private.school_bulletin_v2_publication_requests FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_legacy_insert_fence();
CREATE TRIGGER r25_legacy_insert_fence BEFORE INSERT ON schoolnet_private.school_bulletin_v2_publication_events FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_legacy_insert_fence();
CREATE TRIGGER r25_legacy_insert_fence BEFORE INSERT ON schoolnet_private.school_bulletin_v2_publication_file_receipts FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_legacy_insert_fence();
CREATE TRIGGER r25_legacy_insert_fence BEFORE INSERT ON schoolnet_private.school_bulletin_v2_publication_receipt_uses FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_legacy_insert_fence();
CREATE TRIGGER r25_legacy_insert_fence BEFORE INSERT ON schoolnet_private.school_bulletin_v2_family_test_access FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_legacy_insert_fence();

-- Closed pre-publication chains no longer prevent configuration changes.
-- Any future publish/withdraw path must retain this invariant and must not
-- permit abandon after publication. C.2-A has no such publish transition.
CREATE OR REPLACE FUNCTION schoolnet_private.r25_config_binding_fence()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $f$
BEGIN
 PERFORM 1 FROM public.schoolnet_schools WHERE id=NEW.school_id FOR UPDATE;
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_bindings b
 WHERE b.school_id=NEW.school_id AND NOT EXISTS(
 SELECT 1 FROM schoolnet_private.school_bulletin_publication_pending_events e WHERE e.binding_id=b.id AND e.action='abandon'))
 THEN RAISE EXCEPTION 'R25_CONFIG_BOUND_CIRCUIT' USING ERRCODE='PT409';END IF;
 RETURN NEW;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_config_binding_fence() FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_open_publication_window(p_school uuid,p_binding uuid,p_days integer,p_reason text)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET lock_timeout='2s' AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; stamped timestamptz;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_config_scope(p_school,true,true);
 IF p_days IS NULL OR p_days NOT BETWEEN 1 AND 7 OR p_reason IS NULL OR char_length(btrim(p_reason)) NOT BETWEEN 5 AND 500
 THEN RAISE EXCEPTION 'R25_WINDOW_INVALID' USING ERRCODE='22023';END IF;
 SELECT * INTO b FROM schoolnet_private.school_bulletin_publication_bindings WHERE id=p_binding AND school_id=p_school;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_WINDOW_DENIED' USING ERRCODE='42501';END IF;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=b.case_id AND school_id=b.school_id FOR UPDATE;
 IF NOT FOUND OR c.state IS DISTINCT FROM 'approved' OR c.row_version IS DISTINCT FROM b.case_version OR c.document_revision IS DISTINCT FROM b.document_revision OR c.snapshot_id IS DISTINCT FROM b.snapshot_id OR c.requester_id IS DISTINCT FROM b.requester_id OR c.approver_id IS DISTINCT FROM b.approver_id THEN RAISE EXCEPTION 'R25_BINDING_STALE' USING ERRCODE='PT409';END IF;
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_pending_events WHERE binding_id=b.id AND action='abandon')
 OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_windows WHERE binding_id=b.id)
 THEN RAISE EXCEPTION 'R25_WINDOW_CLOSED_OR_EXISTS' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_binding_no_legacy(c.id);
 PERFORM schoolnet_private.r25_membership(b.school_id,b.approver_id,b.approver_membership_id,b.approver_assigned_at);
 PERFORM schoolnet_private.r25_membership(b.school_id,b.authorizer_id,b.authorizer_membership_id,b.authorizer_assigned_at);
 PERFORM schoolnet_private.r25_membership(b.school_id,b.publisher_id,b.publisher_membership_id,b.publisher_assigned_at);
 stamped:=clock_timestamp();
 INSERT INTO schoolnet_private.school_bulletin_publication_windows VALUES(b.id,auth.uid(),stamped,stamped+make_interval(days=>p_days),btrim(p_reason));
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN b.id;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_open_publication_window(uuid,uuid,integer,text) FROM PUBLIC,anon,authenticated,service_role;

-- Frozen evidence only. Final live pedagogical recomputation, trusted file
-- receipt, byte verification and publication event belong to C.2-B.
-- Reuse the existing pilot private-bucket fingerprint; no broadening scope.
CREATE FUNCTION schoolnet_private.r25_pending_evidence(p_binding uuid,p_sha text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; a schoolnet_private.school_bulletin_v2_pdf_artifacts%ROWTYPE; v schoolnet_private.school_bulletin_v2_pilot_visas%ROWTYPE;
BEGIN
 SELECT * INTO STRICT b FROM schoolnet_private.school_bulletin_publication_bindings WHERE id=p_binding;
 IF p_sha IS NULL OR p_sha !~ '^[0-9a-f]{64}$' THEN RAISE EXCEPTION 'R25_EVIDENCE_DENIED' USING ERRCODE='42501';END IF;
 SELECT f.* INTO STRICT a FROM schoolnet_private.school_bulletin_v2_pdf_artifacts f JOIN schoolnet_private.school_bulletin_v2_snapshots s ON s.id=b.snapshot_id AND s.school_id=b.school_id AND s.document_revision=b.document_revision
 WHERE f.school_id=b.school_id AND f.case_id=b.case_id AND f.snapshot_id=b.snapshot_id AND f.document_revision=b.document_revision AND f.prepared_case_version=b.case_version AND f.prepared_by=b.approver_id AND f.status='prepared' AND f.bucket_id='schoolnet-v2-pilot-private-pdf' AND f.pdf_sha256=p_sha AND f.bytes BETWEEN 500 AND 1048576 AND f.source_digest=s.source_digest AND s.source_digest=encode(sha256(convert_to(s.source_projection::text,'UTF8')),'hex') FOR SHARE OF f,s;
 SELECT * INTO STRICT v FROM schoolnet_private.school_bulletin_v2_pilot_visas x WHERE x.artifact_id=a.id AND x.actor_id=b.approver_id AND x.case_version=b.case_version AND x.pdf_sha256=a.pdf_sha256 FOR SHARE;
 PERFORM 1 FROM storage.objects o JOIN storage.buckets k ON k.id=o.bucket_id AND NOT k.public WHERE o.bucket_id=a.bucket_id AND o.name=a.object_path FOR SHARE OF o,k;
 IF NOT FOUND OR a.object_fingerprint IS NULL OR schoolnet_private.s4g6b_object_fingerprint(a.object_path,a.bytes) IS DISTINCT FROM a.object_fingerprint THEN RAISE EXCEPTION 'R25_EVIDENCE_DENIED' USING ERRCODE='42501';END IF;
 RETURN jsonb_build_object('artifactId',a.id,'visaId',v.id,'sha256',a.pdf_sha256,'sourceDigest',a.source_digest,'fingerprint',a.object_fingerprint,'bytes',a.bytes);
EXCEPTION WHEN no_data_found OR too_many_rows THEN RAISE EXCEPTION 'R25_EVIDENCE_DENIED' USING ERRCODE='42501';
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_pending_evidence(uuid,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_pending_transition(p_school uuid,p_case uuid,p_binding uuid,p_action text,p_previous uuid,p_key uuid,p_sha text,p_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; w schoolnet_private.school_bulletin_publication_windows%ROWTYPE;
 prior schoolnet_private.school_bulletin_publication_pending_events%ROWTYPE; replay schoolnet_private.school_bulletin_publication_pending_events%ROWTYPE;
 result schoolnet_private.school_bulletin_publication_pending_events%ROWTYPE; proof jsonb; why text:=nullif(btrim(p_reason),''); stamped timestamptz; deadline timestamptz; is_replay boolean:=false;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 IF p_key IS NULL OR p_action IS NULL OR p_action NOT IN ('authorize','request','cancel','abandon')
 OR (p_action IN ('authorize','request') AND (p_sha IS NULL OR p_sha !~ '^[0-9a-f]{64}$' OR why IS NOT NULL))
 OR (p_action IN ('cancel','abandon') AND (p_sha IS NOT NULL OR why IS NULL OR char_length(why) NOT BETWEEN 5 AND 500))
 THEN RAISE EXCEPTION 'R25_TRANSITION_INVALID' USING ERRCODE='22023';END IF;
 IF p_action='abandon' THEN
  -- Super Admin can close a stale/expired/revoked pending circuit. No publication exists in this kernel.
  PERFORM schoolnet_private.r25_config_scope(p_school,true,true);
 ELSE
  PERFORM schoolnet_private.r25_require_binding_actor(p_school,p_case,p_binding,p_action);
 END IF;
 SELECT * INTO b FROM schoolnet_private.school_bulletin_publication_bindings WHERE id=p_binding AND case_id=p_case AND school_id=p_school;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_BINDING_ACTOR' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM schoolnet_private.school_bulletin_v2_cases WHERE id=b.case_id AND school_id=b.school_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_BINDING_STALE' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_binding_no_legacy(b.case_id);
 SELECT * INTO prior FROM schoolnet_private.school_bulletin_publication_pending_events WHERE binding_id=b.id ORDER BY sequence_no DESC LIMIT 1;
 SELECT * INTO replay FROM schoolnet_private.school_bulletin_publication_pending_events WHERE binding_id=b.id AND operation_key=p_key;
 IF FOUND THEN
  IF replay.id IS DISTINCT FROM prior.id OR replay.actor_id IS DISTINCT FROM auth.uid() OR replay.action IS DISTINCT FROM p_action OR replay.previous_event_id IS DISTINCT FROM p_previous OR replay.pdf_sha256 IS DISTINCT FROM p_sha OR replay.reason IS DISTINCT FROM why
  THEN RAISE EXCEPTION 'R25_TRANSITION_REPLAY_CONFLICT' USING ERRCODE='PT409';END IF;
  result:=replay;is_replay:=true;
 ELSE
  IF prior.id IS DISTINCT FROM p_previous OR prior.action='abandon' THEN RAISE EXCEPTION 'R25_TRANSITION_CHANGED' USING ERRCODE='PT409';END IF;
  IF p_action='authorize' AND prior.id IS NOT NULL AND prior.action<>'cancel' OR p_action='request' AND prior.action IS DISTINCT FROM 'authorize' OR p_action='cancel' AND (prior.action IS NULL OR prior.action NOT IN ('authorize','request')) THEN RAISE EXCEPTION 'R25_TRANSITION_ORDER' USING ERRCODE='PT409';END IF;
 END IF;
 IF p_action<>'abandon' THEN
  SELECT * INTO w FROM schoolnet_private.school_bulletin_publication_windows WHERE binding_id=b.id AND valid_from<=clock_timestamp() AND valid_until>clock_timestamp();
  IF NOT FOUND THEN RAISE EXCEPTION 'R25_WINDOW_REQUIRED' USING ERRCODE='42501';END IF;
 END IF;
 IF p_action IN ('authorize','request') THEN
  proof:=schoolnet_private.r25_pending_evidence(b.id,p_sha);
  IF NOT is_replay AND p_action='request' AND (prior.expires_at<=clock_timestamp() OR prior.pdf_sha256 IS DISTINCT FROM p_sha OR prior.artifact_id::text IS DISTINCT FROM proof->>'artifactId' OR prior.visa_id::text IS DISTINCT FROM proof->>'visaId' OR prior.source_digest IS DISTINCT FROM proof->>'sourceDigest' OR prior.object_fingerprint IS DISTINCT FROM proof->>'fingerprint' OR prior.bytes IS DISTINCT FROM (proof->>'bytes')::integer) THEN RAISE EXCEPTION 'R25_EVIDENCE_CHANGED' USING ERRCODE='PT409';END IF;
  IF is_replay AND (result.expires_at<=clock_timestamp() OR result.artifact_id::text IS DISTINCT FROM proof->>'artifactId' OR result.visa_id::text IS DISTINCT FROM proof->>'visaId' OR result.source_digest IS DISTINCT FROM proof->>'sourceDigest' OR result.object_fingerprint IS DISTINCT FROM proof->>'fingerprint' OR result.bytes IS DISTINCT FROM (proof->>'bytes')::integer) THEN RAISE EXCEPTION 'R25_EVIDENCE_CHANGED' USING ERRCODE='PT409';END IF;
 END IF;
 IF NOT is_replay THEN
  stamped:=clock_timestamp();
  IF p_action='authorize' THEN deadline:=w.valid_until;
  ELSIF p_action='request' THEN deadline:=least(w.valid_until,prior.expires_at,stamped+interval '24 hours');END IF;
  IF deadline IS NOT NULL AND deadline<=stamped THEN RAISE EXCEPTION 'R25_WINDOW_REQUIRED' USING ERRCODE='42501';END IF;
  INSERT INTO schoolnet_private.school_bulletin_publication_pending_events(binding_id,sequence_no,previous_event_id,operation_key,actor_id,action,reason,artifact_id,visa_id,pdf_sha256,source_digest,object_fingerprint,bytes,created_at,expires_at)
  VALUES(b.id,coalesce(prior.sequence_no,0)+1,prior.id,p_key,auth.uid(),p_action,why,(proof->>'artifactId')::uuid,(proof->>'visaId')::uuid,proof->>'sha256',proof->>'sourceDigest',proof->>'fingerprint',(proof->>'bytes')::integer,stamped,deadline) RETURNING * INTO result;
 END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 IF p_action<>'abandon' AND w.valid_until<=clock_timestamp() THEN RAISE EXCEPTION 'R25_WINDOW_REQUIRED' USING ERRCODE='42501';END IF;
 RETURN jsonb_build_object('eventId',result.id,'bindingId',b.id,'sequence',result.sequence_no,'action',result.action,'expiresAt',result.expires_at,'replayed',is_replay,'publicationEnabled',false);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_pending_transition(uuid,uuid,uuid,text,uuid,uuid,text,text) FROM PUBLIC,anon,authenticated,service_role;
-- G4: outer COMMIT


-- G4 CHECKPOINT 13 / c3f3f1b3a840a40717e069ded5c126a6a3f89f32 / supabase/proposals/r25c2b1_final_publication_CANDIDATE_ONLY.sql
-- R2.5-C.2-B.1 CANDIDATE ONLY: internal publication/withdrawal kernel.
-- No API grants, hosted installation or generalization. Existing approved-source
-- guard deliberately remains fixed-scope; C.2-B.2 must qualify a new scope.
-- G4: outer BEGIN
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';
CREATE TABLE schoolnet_private.school_bulletin_publication_receipts (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 binding_id uuid NOT NULL REFERENCES schoolnet_private.school_bulletin_publication_bindings(id),
 request_id uuid NOT NULL,
 actor_id uuid NOT NULL REFERENCES public.profiles(id),
 session_id uuid NOT NULL,
 operation_key uuid NOT NULL,
 pdf_sha256 text NOT NULL CHECK(pdf_sha256 ~ '^[0-9a-f]{64}$'),
 bytes integer NOT NULL CHECK(bytes BETWEEN 500 AND 1048576),
 created_at timestamptz NOT NULL,
 expires_at timestamptz NOT NULL CHECK(expires_at>created_at AND expires_at<=created_at+interval '90 seconds'),
 UNIQUE(binding_id,id),
 FOREIGN KEY(binding_id,request_id) REFERENCES schoolnet_private.school_bulletin_publication_pending_events(binding_id,id)
);
CREATE TABLE schoolnet_private.school_bulletin_publication_final_events (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 binding_id uuid NOT NULL REFERENCES schoolnet_private.school_bulletin_publication_bindings(id),
 request_id uuid NOT NULL,
 receipt_id uuid,
 previous_event_id uuid,
 operation_key uuid NOT NULL,
 actor_id uuid NOT NULL REFERENCES public.profiles(id),
 action text NOT NULL CHECK(action IN ('published','withdrawn')),
 reason text,
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(binding_id,id), UNIQUE(binding_id,action), UNIQUE(binding_id,operation_key), UNIQUE(receipt_id),
 FOREIGN KEY(binding_id,request_id) REFERENCES schoolnet_private.school_bulletin_publication_pending_events(binding_id,id),
 FOREIGN KEY(binding_id,receipt_id) REFERENCES schoolnet_private.school_bulletin_publication_receipts(binding_id,id),
 FOREIGN KEY(binding_id,previous_event_id) REFERENCES schoolnet_private.school_bulletin_publication_final_events(binding_id,id),
 CHECK((action='published' AND receipt_id IS NOT NULL AND previous_event_id IS NULL AND reason IS NULL)
 OR (action='withdrawn' AND receipt_id IS NULL AND previous_event_id IS NOT NULL AND reason IS NOT NULL AND char_length(btrim(reason)) BETWEEN 5 AND 500))
);
ALTER TABLE schoolnet_private.school_bulletin_publication_receipts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE schoolnet_private.school_bulletin_publication_receipts FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER r25_receipts_immutable_rows BEFORE UPDATE OR DELETE ON schoolnet_private.school_bulletin_publication_receipts FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_config_immutable();
CREATE TRIGGER r25_receipts_immutable_truncate BEFORE TRUNCATE ON schoolnet_private.school_bulletin_publication_receipts FOR EACH STATEMENT EXECUTE FUNCTION schoolnet_private.r25_config_immutable();
ALTER TABLE schoolnet_private.school_bulletin_publication_final_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE schoolnet_private.school_bulletin_publication_final_events FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER r25_final_events_immutable_rows BEFORE UPDATE OR DELETE ON schoolnet_private.school_bulletin_publication_final_events FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_config_immutable();
CREATE TRIGGER r25_final_events_immutable_truncate BEFORE TRUNCATE ON schoolnet_private.school_bulletin_publication_final_events FOR EACH STATEMENT EXECUTE FUNCTION schoolnet_private.r25_config_immutable();

CREATE FUNCTION schoolnet_private.r25_pending_final_fence()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $f$
BEGIN
 PERFORM 1 FROM schoolnet_private.school_bulletin_v2_cases c JOIN schoolnet_private.school_bulletin_publication_bindings b ON b.case_id=c.id WHERE b.id=NEW.binding_id FOR UPDATE OF c;
 IF NOT FOUND OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events WHERE binding_id=NEW.binding_id) THEN RAISE EXCEPTION 'R25_FINAL_TERMINAL' USING ERRCODE='PT409'; END IF;
 RETURN NEW;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_pending_final_fence() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER r25_pending_final_fence BEFORE INSERT ON schoolnet_private.school_bulletin_publication_pending_events FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_pending_final_fence();

-- Preserve published evidence and conservative policy: mode change only after
-- a pre-publication abandonment or the withdrawal of an actual publication.
CREATE OR REPLACE FUNCTION schoolnet_private.r25_config_binding_fence()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $f$
BEGIN
 PERFORM 1 FROM public.schoolnet_schools WHERE id=NEW.school_id FOR UPDATE;
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_bindings b WHERE b.school_id=NEW.school_id
 AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_pending_events p WHERE p.binding_id=b.id AND p.action='abandon')
 AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events e WHERE e.binding_id=b.id AND e.action='withdrawn'))
 THEN RAISE EXCEPTION 'R25_CONFIG_BOUND_CIRCUIT' USING ERRCODE='PT409';END IF;
 RETURN NEW;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_config_binding_fence() FROM PUBLIC,anon,authenticated,service_role;

-- Caller must hold school and case locks; checks exact current evidence, not
-- user-provided flags or a preflight result.
CREATE FUNCTION schoolnet_private.r25_final_request(p_binding uuid,p_request uuid)
RETURNS schoolnet_private.school_bulletin_publication_pending_events LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE;
 p schoolnet_private.school_bulletin_publication_pending_events%ROWTYPE; a schoolnet_private.school_bulletin_publication_pending_events%ROWTYPE; proof jsonb;
BEGIN
 SELECT * INTO STRICT b FROM schoolnet_private.school_bulletin_publication_bindings WHERE id=p_binding;
 SELECT * INTO STRICT c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=b.case_id AND school_id=b.school_id FOR UPDATE;
 IF c.state IS DISTINCT FROM 'approved' OR c.row_version IS DISTINCT FROM b.case_version OR c.document_revision IS DISTINCT FROM b.document_revision OR c.snapshot_id IS DISTINCT FROM b.snapshot_id OR c.requester_id IS DISTINCT FROM b.requester_id OR c.approver_id IS DISTINCT FROM b.approver_id THEN RAISE EXCEPTION 'R25_BINDING_STALE' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_binding_no_legacy(b.case_id);
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events WHERE binding_id=b.id) THEN RAISE EXCEPTION 'R25_FINAL_TERMINAL' USING ERRCODE='PT409';END IF;
 SELECT * INTO p FROM schoolnet_private.school_bulletin_publication_pending_events WHERE binding_id=b.id ORDER BY sequence_no DESC LIMIT 1;
 IF NOT FOUND OR p.id IS DISTINCT FROM p_request OR p.action<>'request' OR p.actor_id IS DISTINCT FROM b.publisher_id OR p.expires_at<=clock_timestamp()
 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_windows w WHERE w.binding_id=b.id AND w.valid_from<=clock_timestamp() AND w.valid_until>clock_timestamp()) THEN RAISE EXCEPTION 'R25_FINAL_REQUEST' USING ERRCODE='PT409';END IF;
 SELECT * INTO a FROM schoolnet_private.school_bulletin_publication_pending_events WHERE binding_id=b.id AND id=p.previous_event_id;
 IF NOT FOUND OR a.action<>'authorize' OR a.actor_id IS DISTINCT FROM b.authorizer_id OR a.sequence_no+1<>p.sequence_no OR a.expires_at<=clock_timestamp() OR (a.artifact_id,a.visa_id,a.pdf_sha256,a.source_digest,a.object_fingerprint,a.bytes) IS DISTINCT FROM (p.artifact_id,p.visa_id,p.pdf_sha256,p.source_digest,p.object_fingerprint,p.bytes) THEN RAISE EXCEPTION 'R25_FINAL_REQUEST' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_membership(b.school_id,b.approver_id,b.approver_membership_id,b.approver_assigned_at);
 PERFORM schoolnet_private.r25_membership(b.school_id,b.authorizer_id,b.authorizer_membership_id,b.authorizer_assigned_at);
 PERFORM schoolnet_private.r25_membership(b.school_id,b.publisher_id,b.publisher_membership_id,b.publisher_assigned_at);
 proof:=schoolnet_private.r25_pending_evidence(b.id,p.pdf_sha256);
 IF (p.artifact_id::text,p.visa_id::text,p.pdf_sha256,p.source_digest,p.object_fingerprint,p.bytes) IS DISTINCT FROM (proof->>'artifactId',proof->>'visaId',proof->>'sha256',proof->>'sourceDigest',proof->>'fingerprint',(proof->>'bytes')::integer) THEN RAISE EXCEPTION 'R25_EVIDENCE_CHANGED' USING ERRCODE='PT409';END IF;
 RETURN p;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_final_request(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Worker-only internal contract. The future Edge worker must authenticate
-- the approver, fetch the private object itself and pass the retrieved bytes.
-- No public wrapper or EXECUTE permission for service_role in this candidate.
CREATE FUNCTION schoolnet_private.r25_issue_receipt(p_school uuid,p_binding uuid,p_request uuid,p_actor uuid,p_session uuid,p_exp bigint,p_key uuid,p_content bytea)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; p schoolnet_private.school_bulletin_publication_pending_events%ROWTYPE; deadline timestamptz; stamped timestamptz; sess_end timestamptz; receipt uuid;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 IF auth.jwt()->>'role' IS DISTINCT FROM 'service_role' OR p_key IS NULL OR p_actor IS NULL OR p_session IS NULL OR p_exp IS NULL OR p_exp<=extract(epoch FROM clock_timestamp()) OR p_exp>extract(epoch FROM clock_timestamp()+interval '24 hours') OR p_content IS NULL OR octet_length(p_content) NOT BETWEEN 500 AND 1048576 THEN RAISE EXCEPTION 'R25_RECEIPT_DENIED' USING ERRCODE='42501';END IF;
 SELECT s.not_after INTO sess_end FROM auth.sessions s JOIN auth.users u ON u.id=s.user_id WHERE s.id=p_session AND s.user_id=p_actor AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) AND u.deleted_at IS NULL AND (u.banned_until IS NULL OR u.banned_until<clock_timestamp()) AND NOT coalesce(u.is_anonymous,false) AND u.email_confirmed_at IS NOT NULL FOR SHARE OF s,u;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_RECEIPT_DENIED' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM public.schoolnet_schools WHERE id=p_school AND status='active' FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_RECEIPT_DENIED' USING ERRCODE='42501';END IF;
 SELECT * INTO b FROM schoolnet_private.school_bulletin_publication_bindings WHERE id=p_binding AND school_id=p_school AND approver_id=p_actor;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_RECEIPT_DENIED' USING ERRCODE='42501';END IF;
 p:=schoolnet_private.r25_final_request(b.id,p_request);
 IF NOT schoolnet_private.s4g6c_verify_pdf_bytes(p_content,p.bytes,p.pdf_sha256) THEN RAISE EXCEPTION 'R25_FILE_MISMATCH' USING ERRCODE='PT409';END IF;
 stamped:=clock_timestamp();deadline:=least(stamped+interval '90 seconds',p.expires_at,to_timestamp(p_exp),coalesce(sess_end,stamped+interval '90 seconds'));
 IF deadline<=stamped THEN RAISE EXCEPTION 'R25_RECEIPT_DENIED' USING ERRCODE='42501';END IF;
 INSERT INTO schoolnet_private.school_bulletin_publication_receipts(binding_id,request_id,actor_id,session_id,operation_key,pdf_sha256,bytes,created_at,expires_at)
 VALUES(b.id,p.id,p_actor,p_session,p_key,p.pdf_sha256,p.bytes,stamped,deadline) RETURNING id INTO receipt;
 RETURN receipt;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_issue_receipt(uuid,uuid,uuid,uuid,uuid,bigint,uuid,bytea) FROM PUBLIC,anon,authenticated,service_role;

-- Mandatory live source check, using the real fixed-scope R2 helper.
-- This deliberately denies unqualified new scopes. Do not replace with
-- a client claim, cached digest, or a QA stub in a hosted release.
CREATE FUNCTION schoolnet_private.r25_live_source_check(p_binding uuid,p_request uuid)
RETURNS void LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; p schoolnet_private.school_bulletin_publication_pending_events%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; live jsonb;
BEGIN
 SELECT * INTO STRICT b FROM schoolnet_private.school_bulletin_publication_bindings WHERE id=p_binding;
 SELECT * INTO STRICT p FROM schoolnet_private.school_bulletin_publication_pending_events WHERE id=p_request AND binding_id=b.id;
 SELECT * INTO STRICT c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=b.case_id AND school_id=b.school_id;
 PERFORM schoolnet_private.s4g6b25_lock_sources();
 live:=schoolnet_private.s4g6b25_approved_source(c.id);
 IF live->>'caseId' IS DISTINCT FROM c.id::text OR live->>'schoolId' IS DISTINCT FROM c.school_id::text OR live->>'schoolYearId' IS DISTINCT FROM c.school_year_id::text OR live->>'classId' IS DISTINCT FROM c.class_id::text OR live->>'periodId' IS DISTINCT FROM c.period_id::text OR live->>'studentId' IS DISTINCT FROM c.student_id::text OR live->>'snapshotId' IS DISTINCT FROM b.snapshot_id::text OR live->>'documentRevision' IS DISTINCT FROM b.document_revision::text OR live->>'caseState' IS DISTINCT FROM 'approved' OR live->>'sourceDigest' IS DISTINCT FROM p.source_digest OR encode(sha256(convert_to((live->'projection')::text,'UTF8')),'hex') IS DISTINCT FROM p.source_digest THEN RAISE EXCEPTION 'R25_LIVE_SOURCE_CHANGED' USING ERRCODE='PT409';END IF;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_live_source_check(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_finalize(p_school uuid,p_case uuid,p_binding uuid,p_receipt uuid,p_key uuid,p_content bytea)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE r schoolnet_private.school_bulletin_publication_receipts%ROWTYPE; p schoolnet_private.school_bulletin_publication_pending_events%ROWTYPE; e schoolnet_private.school_bulletin_publication_final_events%ROWTYPE;
BEGIN
 IF p_receipt IS NULL OR p_key IS NULL OR p_content IS NULL OR octet_length(p_content) NOT BETWEEN 500 AND 1048576 THEN RAISE EXCEPTION 'R25_RECEIPT_DENIED' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.r25_require_binding_actor(p_school,p_case,p_binding,'finalize');
 SELECT * INTO r FROM schoolnet_private.school_bulletin_publication_receipts WHERE id=p_receipt AND binding_id=p_binding AND actor_id=auth.uid() AND session_id::text=auth.jwt()->>'session_id' AND operation_key=p_key AND expires_at>clock_timestamp() FOR UPDATE;
 IF NOT FOUND OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events WHERE receipt_id=p_receipt) THEN RAISE EXCEPTION 'R25_RECEIPT_DENIED' USING ERRCODE='42501';END IF;
 p:=schoolnet_private.r25_final_request(p_binding,r.request_id);
 IF (r.pdf_sha256,r.bytes) IS DISTINCT FROM (p.pdf_sha256,p.bytes) OR NOT schoolnet_private.s4g6c_verify_pdf_bytes(p_content,r.bytes,r.pdf_sha256) THEN RAISE EXCEPTION 'R25_FILE_MISMATCH' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_live_source_check(p_binding,p.id);
 PERFORM schoolnet_private.s4g6b25_session(false);
 IF r.expires_at<=clock_timestamp() OR p.expires_at<=clock_timestamp() OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_windows WHERE binding_id=p_binding AND valid_until>clock_timestamp()) THEN RAISE EXCEPTION 'R25_RECEIPT_DENIED' USING ERRCODE='42501';END IF;
 INSERT INTO schoolnet_private.school_bulletin_publication_final_events(binding_id,request_id,receipt_id,operation_key,actor_id,action) VALUES(p_binding,p.id,r.id,p_key,auth.uid(),'published') RETURNING * INTO e;
 RETURN jsonb_build_object('eventId',e.id,'action',e.action,'familyAccessEnabled',false);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_finalize(uuid,uuid,uuid,uuid,uuid,bytea) FROM PUBLIC,anon,authenticated,service_role;

-- Withdrawal remains possible after expiry, stale case or revoked other
-- actors: active nominated publisher, or confirmed Super Admin for emergency.
-- Never grant publication authority through this path.
CREATE FUNCTION schoolnet_private.r25_withdraw(p_school uuid,p_case uuid,p_binding uuid,p_expected uuid,p_key uuid,p_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET lock_timeout='2s' AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; e schoolnet_private.school_bulletin_publication_final_events%ROWTYPE; prev schoolnet_private.school_bulletin_publication_final_events%ROWTYPE; who text; why text:=btrim(p_reason); school_status text;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 IF p_key IS NULL OR p_expected IS NULL OR why IS NULL OR char_length(why) NOT BETWEEN 5 AND 500 THEN RAISE EXCEPTION 'R25_WITHDRAW_INVALID' USING ERRCODE='22023';END IF;
 PERFORM schoolnet_private.s4g6b25_session(true);
 PERFORM 1 FROM auth.users WHERE id=auth.uid() AND NOT coalesce(is_anonymous,false) AND email_confirmed_at IS NOT NULL FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_WITHDRAW_DENIED' USING ERRCODE='42501';END IF;
 SELECT role::text INTO who FROM public.profiles WHERE id=auth.uid() FOR SHARE;
 IF who IS NULL OR who NOT IN ('admin','school_admin') THEN RAISE EXCEPTION 'R25_WITHDRAW_DENIED' USING ERRCODE='42501';END IF;
 SELECT status INTO school_status FROM public.schoolnet_schools WHERE id=p_school FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_WITHDRAW_DENIED' USING ERRCODE='42501';END IF;
 SELECT * INTO b FROM schoolnet_private.school_bulletin_publication_bindings WHERE id=p_binding AND school_id=p_school AND case_id=p_case;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_WITHDRAW_DENIED' USING ERRCODE='42501';END IF;
 IF who='school_admin' THEN
  IF school_status IS DISTINCT FROM 'active' OR b.publisher_id IS DISTINCT FROM auth.uid() THEN RAISE EXCEPTION 'R25_WITHDRAW_DENIED' USING ERRCODE='42501';END IF;
  PERFORM schoolnet_private.r25_membership(b.school_id,b.publisher_id,b.publisher_membership_id,b.publisher_assigned_at);
 END IF;
 PERFORM 1 FROM schoolnet_private.school_bulletin_v2_cases WHERE id=b.case_id AND school_id=b.school_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_WITHDRAW_DENIED' USING ERRCODE='42501';END IF;
 SELECT * INTO prev FROM schoolnet_private.school_bulletin_publication_final_events WHERE binding_id=b.id AND action='published';
 IF NOT FOUND OR prev.id IS DISTINCT FROM p_expected THEN RAISE EXCEPTION 'R25_WITHDRAW_CHANGED' USING ERRCODE='PT409';END IF;
 SELECT * INTO e FROM schoolnet_private.school_bulletin_publication_final_events WHERE binding_id=b.id AND action='withdrawn';
 IF FOUND THEN
  IF e.operation_key IS DISTINCT FROM p_key OR e.actor_id IS DISTINCT FROM auth.uid() OR e.reason IS DISTINCT FROM why THEN RAISE EXCEPTION 'R25_FINAL_TERMINAL' USING ERRCODE='PT409';END IF;
  RETURN jsonb_build_object('eventId',e.id,'action',e.action,'replayed',true);
 END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 INSERT INTO schoolnet_private.school_bulletin_publication_final_events(binding_id,request_id,previous_event_id,operation_key,actor_id,action,reason) VALUES(b.id,prev.request_id,prev.id,p_key,auth.uid(),'withdrawn',why) RETURNING * INTO e;
 RETURN jsonb_build_object('eventId',e.id,'action',e.action,'replayed',false);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_withdraw(uuid,uuid,uuid,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
-- G4: outer COMMIT


-- G4 CHECKPOINT 14 / 432d25a1cab3fb817b27e50dda44b953bcb09547 / supabase/proposals/r25c2b2c_scoped_pdf_publication_CANDIDATE_ONLY.sql
-- R2.5-C.2-B.2-C CANDIDATE ONLY. End-to-end internal publication.
-- No hosted migration, API permissions, Edge deployment, or real student data.
-- G4: outer BEGIN
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='60s';
DO $guard$
DECLARE item record;
BEGIN
 FOR item IN SELECT * FROM (VALUES
 ('school_bulletin_v2_pdf_artifacts','school_bulletin_v2_pdf_artifacts_prepared_by_check','CHECK ((prepared_by = ''616cd60a-5d06-4451-8e85-9fcc583f2774''::uuid))'),
 ('school_bulletin_v2_pdf_artifacts','school_bulletin_v2_pdf_artifacts_school_id_check','CHECK ((school_id = ''815e981c-b28a-4007-8f1a-7c5d53b7923e''::uuid))'),
 ('school_bulletin_v2_pilot_visas','school_bulletin_v2_pilot_visas_actor_id_check','CHECK ((actor_id = ''616cd60a-5d06-4451-8e85-9fcc583f2774''::uuid))')
 ) AS v(table_name,constraint_name,definition) LOOP
 IF NOT EXISTS(SELECT 1 FROM pg_constraint k JOIN pg_class c ON c.oid=k.conrelid JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='schoolnet_private' AND c.relname=item.table_name AND k.conname=item.constraint_name AND k.contype='c' AND k.convalidated AND pg_get_constraintdef(k.oid)=item.definition)
 THEN RAISE EXCEPTION 'R25_PDF_CONSTRAINT_DRIFT:%',item.constraint_name;END IF;
 END LOOP;
END $guard$;

ALTER TABLE schoolnet_private.school_bulletin_v2_pdf_artifacts ADD COLUMN r25_scope_id uuid REFERENCES schoolnet_private.school_bulletin_r25_pedagogical_scopes(id) ON DELETE RESTRICT;
ALTER TABLE schoolnet_private.school_bulletin_v2_pilot_visas ADD COLUMN r25_scope_id uuid REFERENCES schoolnet_private.school_bulletin_r25_pedagogical_scopes(id) ON DELETE RESTRICT;
ALTER TABLE schoolnet_private.school_bulletin_v2_pdf_artifacts DROP CONSTRAINT school_bulletin_v2_pdf_artifacts_prepared_by_check, ADD CONSTRAINT school_bulletin_v2_pdf_artifacts_prepared_by_check CHECK ((r25_scope_id IS NULL AND ((prepared_by = '616cd60a-5d06-4451-8e85-9fcc583f2774'::uuid))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_bulletin_v2_pdf_artifacts DROP CONSTRAINT school_bulletin_v2_pdf_artifacts_school_id_check, ADD CONSTRAINT school_bulletin_v2_pdf_artifacts_school_id_check CHECK ((r25_scope_id IS NULL AND ((school_id = '815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_bulletin_v2_pilot_visas DROP CONSTRAINT school_bulletin_v2_pilot_visas_actor_id_check, ADD CONSTRAINT school_bulletin_v2_pilot_visas_actor_id_check CHECK ((r25_scope_id IS NULL AND ((actor_id = '616cd60a-5d06-4451-8e85-9fcc583f2774'::uuid))) OR (r25_scope_id IS NOT NULL));
CREATE TABLE schoolnet_private.school_bulletin_r25_scope_closures (
 scope_id uuid PRIMARY KEY REFERENCES schoolnet_private.school_bulletin_r25_pedagogical_scopes(id),
 actor_id uuid NOT NULL REFERENCES public.profiles(id),
 reason text NOT NULL CHECK(char_length(btrim(reason)) BETWEEN 5 AND 500),
 closed_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
ALTER TABLE schoolnet_private.school_bulletin_r25_scope_closures ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE schoolnet_private.school_bulletin_r25_scope_closures FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER r25_scope_closure_immutable BEFORE UPDATE OR DELETE ON schoolnet_private.school_bulletin_r25_scope_closures FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_config_immutable();
CREATE TRIGGER r25_scope_closure_truncate BEFORE TRUNCATE ON schoolnet_private.school_bulletin_r25_scope_closures FOR EACH STATEMENT EXECUTE FUNCTION schoolnet_private.r25_config_immutable();

CREATE OR REPLACE FUNCTION schoolnet_private.r25_ped_valid(s schoolnet_private.school_bulletin_r25_pedagogical_scopes)
RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT coalesce(s.id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_r25_scope_closures z WHERE z.scope_id=s.id) AND s.valid_from<=statement_timestamp() AND s.valid_until>statement_timestamp()
 AND s.configuration_id=(SELECT x.id FROM schoolnet_private.school_bulletin_publication_config_versions x WHERE x.school_id=s.school_id ORDER BY x.version DESC LIMIT 1)
 AND EXISTS(SELECT 1 FROM public.schoolnet_schools k JOIN public.classes c ON c.school_id=k.id JOIN schoolnet_private.school_grading_periods p ON p.school_id=k.id AND p.school_year_id=c.school_year_id WHERE k.id=s.school_id AND k.status='active' AND c.id=s.class_id AND c.school_year_id=s.school_year_id AND c.learning_context='school' AND p.id=s.period_id)
 AND schoolnet_private.s4g4_student_current(s.school_id,s.class_id,s.school_year_id,s.student_id)
 AND EXISTS(SELECT 1 FROM public.schoolnet_school_memberships m JOIN public.profiles p ON p.id=m.user_id AND p.role::text='teacher' JOIN auth.users u ON u.id=m.user_id AND u.deleted_at IS NULL AND (u.banned_until IS NULL OR u.banned_until<statement_timestamp()) AND NOT coalesce(u.is_anonymous,false) AND u.email_confirmed_at IS NOT NULL WHERE m.id=s.teacher_membership_id AND m.school_id=s.school_id AND m.user_id=s.teacher_id AND m.assigned_at=s.teacher_assigned_at AND m.status='active' AND m.revoked_at IS NULL AND m.member_role='teacher')
 AND EXISTS(SELECT 1 FROM public.schoolnet_school_memberships m JOIN public.profiles p ON p.id=m.user_id AND p.role::text='school_admin' JOIN auth.users u ON u.id=m.user_id AND u.deleted_at IS NULL AND (u.banned_until IS NULL OR u.banned_until<statement_timestamp()) AND NOT coalesce(u.is_anonymous,false) AND u.email_confirmed_at IS NOT NULL WHERE m.id=s.approver_membership_id AND m.school_id=s.school_id AND m.user_id=s.approver_id AND m.assigned_at=s.approver_assigned_at AND m.status='active' AND m.revoked_at IS NULL AND m.member_role='school_admin')
 AND EXISTS(SELECT 1 FROM schoolnet_private.school_class_principal_mandates d WHERE d.id=s.principal_id AND d.school_id=s.school_id AND d.class_id=s.class_id AND d.school_year_id=s.school_year_id AND d.teacher_id=s.teacher_id AND d.membership_id=s.teacher_membership_id AND d.membership_assigned_at=s.teacher_assigned_at AND schoolnet_private.s4g1_principal_effective(d.id))
 AND s.subject_ids=(SELECT array_agg(cs.subject_id ORDER BY cs.subject_id) FROM schoolnet_private.school_official_curricula cu JOIN schoolnet_private.school_official_curriculum_subjects cs ON cs.curriculum_id=cu.id WHERE cu.school_id=s.school_id AND cu.school_year_id=s.school_year_id AND cu.class_id=s.class_id AND cu.period_id=s.period_id AND cu.status='approved')
 AND NOT EXISTS(SELECT 1 FROM unnest(s.subject_ids) sub WHERE (SELECT count(*) FROM public.schoolnet_school_teacher_subject_assignments a WHERE a.school_id=s.school_id AND a.school_year_id=s.school_year_id AND a.class_id=s.class_id AND a.subject_id=sub AND a.status='active' AND a.revoked_at IS NULL)<>1 OR NOT EXISTS(SELECT 1 FROM public.schoolnet_school_teacher_subject_assignments a JOIN schoolnet_private.school_class_principal_mandates d ON d.id=s.principal_id JOIN public.academic_subjects x ON x.id=a.subject_id AND x.is_active AND (x.school_id IS NULL OR x.school_id=s.school_id) WHERE a.school_id=s.school_id AND a.school_year_id=s.school_year_id AND a.class_id=s.class_id AND a.subject_id=sub AND a.teacher_id=s.teacher_id AND a.status='active' AND a.revoked_at IS NULL AND (d.assignment_snapshot->>a.id::text)::timestamptz=a.assigned_at))
 ,false);
$f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_valid(schoolnet_private.school_bulletin_r25_pedagogical_scopes) FROM PUBLIC,anon,authenticated,service_role;


-- All publication paths require a marked case, the SAME frozen configuration,
-- current principal/subjects/accounts, and the exact scope and snapshot.
-- Internal INVOKER only; supports the trusted worker without user impersonation.
CREATE FUNCTION schoolnet_private.r25_scope_for_case(p_case uuid,p_config uuid)
RETURNS schoolnet_private.school_bulletin_r25_pedagogical_scopes LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE;
BEGIN
 PERFORM schoolnet_private.s4g6b25_lock_sources();
 LOCK TABLE schoolnet_private.school_bulletin_r25_pedagogical_scopes,schoolnet_private.school_bulletin_publication_config_versions,schoolnet_private.school_bulletin_r25_scope_closures IN SHARE MODE NOWAIT;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case FOR SHARE;
 IF NOT FOUND OR c.r25_scope_id IS NULL OR c.state IS DISTINCT FROM 'approved' THEN RAISE EXCEPTION 'R25_PUBLICATION_SCOPE' USING ERRCODE='42501';END IF;
 SELECT * INTO s FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes WHERE id=c.r25_scope_id AND school_id=c.school_id AND school_year_id=c.school_year_id AND class_id=c.class_id AND period_id=c.period_id AND student_id=c.student_id AND teacher_id=c.requester_id AND approver_id=c.approver_id AND configuration_id=p_config;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_PUBLICATION_SCOPE' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM auth.users WHERE id IN(s.teacher_id,s.approver_id) ORDER BY id FOR SHARE;
 IF NOT schoolnet_private.r25_ped_valid(s) OR s.valid_until<=clock_timestamp()
 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_snapshots x WHERE x.id=c.snapshot_id AND x.r25_scope_id=s.id AND x.document_revision=c.document_revision)
 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events e WHERE e.case_id=c.id AND e.r25_scope_id=s.id AND e.actor_id=s.approver_id AND e.action='approval_granted' AND e.to_version=c.row_version)
 THEN RAISE EXCEPTION 'R25_PUBLICATION_SCOPE' USING ERRCODE='42501';END IF;
 RETURN s;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_scope_for_case(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_pdf_path(c schoolnet_private.school_bulletin_v2_cases,p_digest text,p_sha text)
RETURNS text LANGUAGE sql IMMUTABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT CASE WHEN c.r25_scope_id IS NOT NULL AND p_digest~'^[0-9a-f]{64}$' AND p_sha~'^[0-9a-f]{64}$' THEN concat_ws('/', 'r25',c.school_id,c.school_year_id,c.class_id,c.period_id,c.id,'revision-'||c.document_revision||'-'||p_digest||'-'||p_sha||'.pdf') ELSE NULL END;
$f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_pdf_path(schoolnet_private.school_bulletin_v2_cases,text,text) FROM PUBLIC,anon,authenticated,service_role;

-- Physical identity/ancestry checks preserve all old NULL-marker rules.
-- No direct API table permissions. Raw bytes are checked in the writer.
CREATE FUNCTION schoolnet_private.r25_pdf_physical_guard()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; a schoolnet_private.school_bulletin_v2_pdf_artifacts%ROWTYPE; snap schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE;
BEGIN
 IF TG_TABLE_NAME='school_bulletin_v2_pdf_artifacts' THEN
  SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=NEW.case_id AND school_id=NEW.school_id FOR SHARE;
  IF NOT FOUND OR c.r25_scope_id IS DISTINCT FROM NEW.r25_scope_id THEN RAISE EXCEPTION 'R25_PDF_MARKER' USING ERRCODE='42501';END IF;
  IF NEW.r25_scope_id IS NULL THEN RETURN NEW;END IF;
  SELECT * INTO a FROM schoolnet_private.school_bulletin_v2_pdf_artifacts WHERE id=NEW.id; -- no pre-existing manifest replacement
  IF FOUND THEN RAISE EXCEPTION 'R25_PDF_MANIFEST_EXISTS' USING ERRCODE='PT409';END IF;
  SELECT * INTO snap FROM schoolnet_private.school_bulletin_v2_snapshots WHERE id=c.snapshot_id AND r25_scope_id=c.r25_scope_id;
  IF NOT FOUND OR NEW.snapshot_id IS DISTINCT FROM c.snapshot_id OR NEW.document_revision IS DISTINCT FROM c.document_revision OR NEW.source_digest IS DISTINCT FROM snap.source_digest OR NEW.prepared_case_version IS DISTINCT FROM c.row_version OR NEW.prepared_by IS DISTINCT FROM c.approver_id OR NEW.object_path IS DISTINCT FROM schoolnet_private.r25_pdf_path(c,NEW.source_digest,NEW.pdf_sha256)
  OR schoolnet_private.s4g6b_object_fingerprint(NEW.object_path,NEW.bytes) IS DISTINCT FROM NEW.object_fingerprint THEN RAISE EXCEPTION 'R25_PDF_PHYSICAL' USING ERRCODE='42501';END IF;
 ELSE
  SELECT * INTO a FROM schoolnet_private.school_bulletin_v2_pdf_artifacts WHERE id=NEW.artifact_id FOR SHARE;
  IF NOT FOUND OR a.r25_scope_id IS DISTINCT FROM NEW.r25_scope_id THEN RAISE EXCEPTION 'R25_PDF_MARKER' USING ERRCODE='42501';END IF;
  IF NEW.r25_scope_id IS NULL THEN RETURN NEW;END IF;
  SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=a.case_id AND r25_scope_id=a.r25_scope_id FOR SHARE;
  IF NOT FOUND OR NEW.actor_id IS DISTINCT FROM c.approver_id OR NEW.case_version IS DISTINCT FROM c.row_version OR NEW.pdf_sha256 IS DISTINCT FROM a.pdf_sha256 OR a.snapshot_id IS DISTINCT FROM c.snapshot_id OR a.prepared_case_version IS DISTINCT FROM c.row_version OR schoolnet_private.s4g6b_object_fingerprint(a.object_path,a.bytes) IS DISTINCT FROM a.object_fingerprint THEN RAISE EXCEPTION 'R25_PDF_PHYSICAL' USING ERRCODE='42501';END IF;
 END IF;
 SELECT * INTO s FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes WHERE id=c.r25_scope_id;
 IF NOT FOUND OR auth.uid() IS DISTINCT FROM s.approver_id OR c.approver_id IS DISTINCT FROM s.approver_id OR c.state IS DISTINCT FROM 'approved' OR NOT schoolnet_private.r25_ped_valid(s) OR s.valid_until<=clock_timestamp() THEN RAISE EXCEPTION 'R25_PDF_ACTOR' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN NEW;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_pdf_physical_guard() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER r25_pdf_physical_guard BEFORE INSERT ON schoolnet_private.school_bulletin_v2_pdf_artifacts FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_pdf_physical_guard();
CREATE TRIGGER r25_pdf_physical_guard BEFORE INSERT ON schoolnet_private.school_bulletin_v2_pilot_visas FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_pdf_physical_guard();

-- Internal worker contract only. The future trusted Edge handler must render
-- the approved source, upload no-upsert to the derived private path, obtain the
-- fingerprint, read those actual bytes, and call this under the verified user
-- context. Never expose this function or accept bytes from a browser directly.
CREATE FUNCTION schoolnet_private.r25_pdf_write(p_case uuid,p_version integer,p_action text,p_sha text,p_fingerprint text,p_content bytea)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; a schoolnet_private.school_bulletin_v2_pdf_artifacts%ROWTYPE; v schoolnet_private.school_bulletin_v2_pilot_visas%ROWTYPE; src jsonb; path text; fp text; n integer; created boolean:=false;
BEGIN
 IF p_action IS NULL OR p_action NOT IN ('register','visa') OR p_version IS NULL OR p_version<1 OR p_fingerprint IS NULL OR p_fingerprint!~'^[0-9a-f]{64}$' OR NOT schoolnet_private.s4g6c_verify_pdf_bytes(p_content,octet_length(p_content),p_sha) THEN RAISE EXCEPTION 'R25_PDF_INVALID' USING ERRCODE='22023';END IF;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case AND r25_scope_id IS NOT NULL;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_PDF_ACTOR' USING ERRCODE='42501';END IF;
 s:=schoolnet_private.r25_ped_writer_scope(c.school_id,c.period_id,c.class_id,c.student_id,'approver',false);
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case AND r25_scope_id=s.id FOR UPDATE;
 IF NOT FOUND OR c.row_version IS DISTINCT FROM p_version OR c.state IS DISTINCT FROM 'approved' OR c.approver_id IS DISTINCT FROM auth.uid() THEN RAISE EXCEPTION 'R25_PDF_VERSION' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_scope_for_case(c.id,s.configuration_id);
 src:=schoolnet_private.r25_verify_approved_source(c.id);
 path:=schoolnet_private.r25_pdf_path(c,src->>'sourceDigest',p_sha); n:=octet_length(p_content);
 PERFORM 1 FROM storage.objects o JOIN storage.buckets k ON k.id=o.bucket_id AND NOT k.public WHERE o.bucket_id='schoolnet-v2-pilot-private-pdf' AND o.name=path FOR SHARE OF o,k;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_PDF_PRIVATE_OBJECT' USING ERRCODE='42501';END IF;
 fp:=schoolnet_private.s4g6b_object_fingerprint(path,n);
 IF fp IS NULL OR fp IS DISTINCT FROM p_fingerprint THEN RAISE EXCEPTION 'R25_PDF_OBJECT_CHANGED' USING ERRCODE='PT409';END IF;
 SELECT * INTO a FROM schoolnet_private.school_bulletin_v2_pdf_artifacts WHERE case_id=c.id AND school_id=c.school_id AND document_revision=c.document_revision;
 IF FOUND AND (a.r25_scope_id,a.snapshot_id,a.prepared_case_version,a.prepared_by,a.object_path,a.source_digest,a.pdf_sha256,a.bytes,a.object_fingerprint) IS DISTINCT FROM (s.id,c.snapshot_id,c.row_version,auth.uid(),path,src->>'sourceDigest',p_sha,n,fp) THEN RAISE EXCEPTION 'R25_PDF_MANIFEST_MISMATCH' USING ERRCODE='PT409';END IF;
 IF p_action='register' THEN
  IF a.id IS NULL THEN
   INSERT INTO schoolnet_private.school_bulletin_v2_pdf_artifacts(r25_scope_id,school_id,case_id,snapshot_id,document_revision,bucket_id,object_path,pdf_sha256,source_digest,bytes,object_fingerprint,prepared_by,prepared_case_version)
   VALUES(s.id,c.school_id,c.id,c.snapshot_id,c.document_revision,'schoolnet-v2-pilot-private-pdf',path,p_sha,src->>'sourceDigest',n,fp,auth.uid(),c.row_version) RETURNING * INTO a;
   created:=true;
  END IF;
 ELSE
  IF a.id IS NULL THEN RAISE EXCEPTION 'R25_PDF_MANIFEST_REQUIRED' USING ERRCODE='42501';END IF;
  SELECT * INTO v FROM schoolnet_private.school_bulletin_v2_pilot_visas WHERE artifact_id=a.id;
  IF FOUND THEN
   IF (v.r25_scope_id,v.actor_id,v.case_version,v.pdf_sha256) IS DISTINCT FROM (s.id,auth.uid(),c.row_version,p_sha) THEN RAISE EXCEPTION 'R25_PDF_VISA_MISMATCH' USING ERRCODE='PT409';END IF;
  ELSE
   INSERT INTO schoolnet_private.school_bulletin_v2_pilot_visas(r25_scope_id,artifact_id,actor_id,case_version,pdf_sha256) VALUES(s.id,a.id,auth.uid(),c.row_version,p_sha) RETURNING * INTO v;
   created:=true;
  END IF;
 END IF;
 PERFORM schoolnet_private.r25_ped_writer_finish(s);
 RETURN jsonb_build_object('artifactId',a.id,'visaId',v.id,'sha256',a.pdf_sha256,'bytes',a.bytes,'action',p_action,'replayed',NOT created);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_pdf_write(uuid,integer,text,text,text,bytea) FROM PUBLIC,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION schoolnet_private.r25_bind_case(p_school uuid,p_case uuid,p_expected_case_version integer,p_expected_config_version integer,p_authorizer uuid,p_publisher uuid,p_reason text)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET lock_timeout='2s' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE;
 cfg schoolnet_private.school_bulletin_publication_config_versions%ROWTYPE;
 am public.schoolnet_school_memberships%ROWTYPE; zm public.schoolnet_school_memberships%ROWTYPE; pm public.schoolnet_school_memberships%ROWTYPE;
 result uuid; why text:=btrim(p_reason);
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_config_scope(p_school,true,true);
 IF p_case IS NULL OR p_expected_case_version IS NULL OR p_expected_case_version<1 OR p_expected_config_version IS NULL OR p_expected_config_version<1
 OR why IS NULL OR char_length(why) NOT BETWEEN 5 AND 500 THEN RAISE EXCEPTION 'R25_BINDING_INVALID' USING ERRCODE='22023';END IF;
 SELECT * INTO cfg FROM schoolnet_private.school_bulletin_publication_config_versions WHERE school_id=p_school ORDER BY version DESC LIMIT 1;
 IF NOT FOUND OR cfg.version IS DISTINCT FROM p_expected_config_version THEN RAISE EXCEPTION 'R25_BINDING_CONFIG' USING ERRCODE='PT409';END IF;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case AND school_id=p_school FOR UPDATE;
 IF NOT FOUND OR c.state IS DISTINCT FROM 'approved' OR c.row_version IS DISTINCT FROM p_expected_case_version OR c.document_revision<1
 THEN RAISE EXCEPTION 'R25_BINDING_CASE' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_scope_for_case(c.id,cfg.id);
 PERFORM schoolnet_private.r25_binding_no_legacy(c.id);
 IF NOT schoolnet_private.r25_actor_matrix(cfg.mode,c.requester_id,c.approver_id,p_authorizer,p_publisher)
 THEN RAISE EXCEPTION 'R25_BINDING_SEPARATION' USING ERRCODE='42501';END IF;
 IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events e WHERE e.school_id=c.school_id AND e.case_id=c.id AND e.actor_id=c.approver_id AND e.action='approval_granted' AND e.to_version=c.row_version)
 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_snapshots s WHERE s.school_id=c.school_id AND s.id=c.snapshot_id AND s.document_revision=c.document_revision AND s.school_year_id=c.school_year_id AND s.class_id=c.class_id AND s.period_id=c.period_id AND s.student_id=c.student_id)
 THEN RAISE EXCEPTION 'R25_BINDING_APPROVAL' USING ERRCODE='42501';END IF;
 am:=schoolnet_private.r25_membership(c.school_id,c.approver_id,NULL,NULL);
 zm:=schoolnet_private.r25_membership(c.school_id,p_authorizer,NULL,NULL);
 pm:=schoolnet_private.r25_membership(c.school_id,p_publisher,NULL,NULL);
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_bindings b WHERE b.case_id=c.id AND b.document_revision=c.document_revision)
 THEN RAISE EXCEPTION 'R25_BINDING_EXISTS' USING ERRCODE='PT409';END IF;
 INSERT INTO schoolnet_private.school_bulletin_publication_bindings(school_id,case_id,configuration_id,document_revision,case_version,snapshot_id,requester_id,approver_id,authorizer_id,publisher_id,approver_membership_id,approver_assigned_at,authorizer_membership_id,authorizer_assigned_at,publisher_membership_id,publisher_assigned_at,created_by,decision_reference)
 VALUES(c.school_id,c.id,cfg.id,c.document_revision,c.row_version,c.snapshot_id,c.requester_id,c.approver_id,p_authorizer,p_publisher,am.id,am.assigned_at,zm.id,zm.assigned_at,pm.id,pm.assigned_at,auth.uid(),why) RETURNING id INTO result;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN result;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_bind_case(uuid,uuid,integer,integer,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION schoolnet_private.r25_require_binding_actor(p_school uuid,p_case uuid,p_binding uuid,p_action text)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET lock_timeout='2s' AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE;
 c schoolnet_private.school_bulletin_v2_cases%ROWTYPE;
 cfg schoolnet_private.school_bulletin_publication_config_versions%ROWTYPE;
 expected uuid; role_name text;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 role_name:=schoolnet_private.r25_config_scope(p_school,false,true);
 IF role_name IS DISTINCT FROM 'school_admin' THEN RAISE EXCEPTION 'R25_BINDING_ACTOR' USING ERRCODE='42501';END IF;
 SELECT * INTO b FROM schoolnet_private.school_bulletin_publication_bindings x WHERE x.id=p_binding AND x.school_id=p_school AND x.case_id=p_case;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_BINDING_ACTOR' USING ERRCODE='42501';END IF;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases x WHERE x.id=b.case_id AND x.school_id=b.school_id FOR UPDATE;
 IF NOT FOUND OR c.state IS DISTINCT FROM 'approved' OR c.row_version IS DISTINCT FROM b.case_version
 OR c.document_revision IS DISTINCT FROM b.document_revision OR c.snapshot_id IS DISTINCT FROM b.snapshot_id
 OR c.approver_id IS DISTINCT FROM b.approver_id OR c.requester_id IS DISTINCT FROM b.requester_id
 THEN RAISE EXCEPTION 'R25_BINDING_STALE' USING ERRCODE='PT409';END IF;
 SELECT * INTO cfg FROM schoolnet_private.school_bulletin_publication_config_versions x WHERE x.id=b.configuration_id AND x.school_id=b.school_id;
 IF NOT FOUND OR NOT schoolnet_private.r25_actor_matrix(cfg.mode,b.requester_id,b.approver_id,b.authorizer_id,b.publisher_id)
 THEN RAISE EXCEPTION 'R25_BINDING_SEPARATION' USING ERRCODE='42501';END IF;
 expected:=CASE p_action WHEN 'authorize' THEN b.authorizer_id WHEN 'cancel' THEN b.authorizer_id WHEN 'request' THEN b.publisher_id WHEN 'finalize' THEN b.approver_id WHEN 'withdraw' THEN b.publisher_id ELSE NULL END;
 IF expected IS NULL OR expected IS DISTINCT FROM auth.uid() THEN RAISE EXCEPTION 'R25_BINDING_ACTOR' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.r25_membership(b.school_id,b.approver_id,b.approver_membership_id,b.approver_assigned_at);
 PERFORM schoolnet_private.r25_membership(b.school_id,b.authorizer_id,b.authorizer_membership_id,b.authorizer_assigned_at);
 PERFORM schoolnet_private.r25_membership(b.school_id,b.publisher_id,b.publisher_membership_id,b.publisher_assigned_at);
 PERFORM schoolnet_private.r25_scope_for_case(c.id,b.configuration_id);
 PERFORM schoolnet_private.r25_binding_no_legacy(c.id);
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN b.id;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_require_binding_actor(uuid,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION schoolnet_private.r25_legacy_insert_fence()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog SET lock_timeout='2s' AS $f$
BEGIN
 PERFORM 1 FROM schoolnet_private.school_bulletin_v2_cases WHERE id=NEW.case_id FOR UPDATE;
 IF NOT FOUND OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_cases WHERE id=NEW.case_id AND r25_scope_id IS NOT NULL) OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_bindings WHERE case_id=NEW.case_id)
 THEN RAISE EXCEPTION 'R25_LEGACY_BOUND_CASE' USING ERRCODE='PT409';END IF;
 RETURN NEW;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_legacy_insert_fence() FROM PUBLIC,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION schoolnet_private.r25_open_publication_window(p_school uuid,p_binding uuid,p_days integer,p_reason text)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET lock_timeout='2s' AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; stamped timestamptz; s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_config_scope(p_school,true,true);
 IF p_days IS NULL OR p_days NOT BETWEEN 1 AND 7 OR p_reason IS NULL OR char_length(btrim(p_reason)) NOT BETWEEN 5 AND 500
 THEN RAISE EXCEPTION 'R25_WINDOW_INVALID' USING ERRCODE='22023';END IF;
 SELECT * INTO b FROM schoolnet_private.school_bulletin_publication_bindings WHERE id=p_binding AND school_id=p_school;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_WINDOW_DENIED' USING ERRCODE='42501';END IF;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=b.case_id AND school_id=b.school_id FOR UPDATE;
 IF NOT FOUND OR c.state IS DISTINCT FROM 'approved' OR c.row_version IS DISTINCT FROM b.case_version OR c.document_revision IS DISTINCT FROM b.document_revision OR c.snapshot_id IS DISTINCT FROM b.snapshot_id OR c.requester_id IS DISTINCT FROM b.requester_id OR c.approver_id IS DISTINCT FROM b.approver_id THEN RAISE EXCEPTION 'R25_BINDING_STALE' USING ERRCODE='PT409';END IF;
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_pending_events WHERE binding_id=b.id AND action='abandon')
 OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_windows WHERE binding_id=b.id)
 THEN RAISE EXCEPTION 'R25_WINDOW_CLOSED_OR_EXISTS' USING ERRCODE='PT409';END IF;
 s:=schoolnet_private.r25_scope_for_case(c.id,b.configuration_id);
 PERFORM schoolnet_private.r25_binding_no_legacy(c.id);
 PERFORM schoolnet_private.r25_membership(b.school_id,b.approver_id,b.approver_membership_id,b.approver_assigned_at);
 PERFORM schoolnet_private.r25_membership(b.school_id,b.authorizer_id,b.authorizer_membership_id,b.authorizer_assigned_at);
 PERFORM schoolnet_private.r25_membership(b.school_id,b.publisher_id,b.publisher_membership_id,b.publisher_assigned_at);
 stamped:=clock_timestamp();
 INSERT INTO schoolnet_private.school_bulletin_publication_windows VALUES(b.id,auth.uid(),stamped,least(stamped+make_interval(days=>p_days),s.valid_until),btrim(p_reason));
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN b.id;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_open_publication_window(uuid,uuid,integer,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION schoolnet_private.r25_pending_evidence(p_binding uuid,p_sha text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; a schoolnet_private.school_bulletin_v2_pdf_artifacts%ROWTYPE; v schoolnet_private.school_bulletin_v2_pilot_visas%ROWTYPE; ps schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE;
BEGIN
 SELECT * INTO STRICT b FROM schoolnet_private.school_bulletin_publication_bindings WHERE id=p_binding;
 ps:=schoolnet_private.r25_scope_for_case(b.case_id,b.configuration_id);
 IF p_sha IS NULL OR p_sha !~ '^[0-9a-f]{64}$' THEN RAISE EXCEPTION 'R25_EVIDENCE_DENIED' USING ERRCODE='42501';END IF;
 SELECT f.* INTO STRICT a FROM schoolnet_private.school_bulletin_v2_pdf_artifacts f JOIN schoolnet_private.school_bulletin_v2_snapshots s ON s.id=b.snapshot_id AND s.school_id=b.school_id AND s.document_revision=b.document_revision
 WHERE f.r25_scope_id=ps.id AND s.r25_scope_id=ps.id AND f.school_id=b.school_id AND f.case_id=b.case_id AND f.snapshot_id=b.snapshot_id AND f.document_revision=b.document_revision AND f.prepared_case_version=b.case_version AND f.prepared_by=b.approver_id AND f.status='prepared' AND f.bucket_id='schoolnet-v2-pilot-private-pdf' AND f.pdf_sha256=p_sha AND f.bytes BETWEEN 500 AND 1048576 AND f.source_digest=s.source_digest AND s.source_digest=encode(sha256(convert_to(s.source_projection::text,'UTF8')),'hex') FOR SHARE OF f,s;
 SELECT * INTO STRICT v FROM schoolnet_private.school_bulletin_v2_pilot_visas x WHERE x.r25_scope_id=ps.id AND x.artifact_id=a.id AND x.actor_id=b.approver_id AND x.case_version=b.case_version AND x.pdf_sha256=a.pdf_sha256 FOR SHARE;
 PERFORM 1 FROM storage.objects o JOIN storage.buckets k ON k.id=o.bucket_id AND NOT k.public WHERE o.bucket_id=a.bucket_id AND o.name=a.object_path FOR SHARE OF o,k;
 IF NOT FOUND OR a.object_fingerprint IS NULL OR schoolnet_private.s4g6b_object_fingerprint(a.object_path,a.bytes) IS DISTINCT FROM a.object_fingerprint THEN RAISE EXCEPTION 'R25_EVIDENCE_DENIED' USING ERRCODE='42501';END IF;
 RETURN jsonb_build_object('artifactId',a.id,'visaId',v.id,'sha256',a.pdf_sha256,'sourceDigest',a.source_digest,'fingerprint',a.object_fingerprint,'bytes',a.bytes);
EXCEPTION WHEN no_data_found OR too_many_rows THEN RAISE EXCEPTION 'R25_EVIDENCE_DENIED' USING ERRCODE='42501';
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_pending_evidence(uuid,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION schoolnet_private.r25_pending_transition(p_school uuid,p_case uuid,p_binding uuid,p_action text,p_previous uuid,p_key uuid,p_sha text,p_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; w schoolnet_private.school_bulletin_publication_windows%ROWTYPE;
 prior schoolnet_private.school_bulletin_publication_pending_events%ROWTYPE; replay schoolnet_private.school_bulletin_publication_pending_events%ROWTYPE;
 result schoolnet_private.school_bulletin_publication_pending_events%ROWTYPE; proof jsonb; why text:=nullif(btrim(p_reason),''); stamped timestamptz; deadline timestamptz; is_replay boolean:=false;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 IF p_key IS NULL OR p_action IS NULL OR p_action NOT IN ('authorize','request','cancel','abandon')
 OR (p_action IN ('authorize','request') AND (p_sha IS NULL OR p_sha !~ '^[0-9a-f]{64}$' OR why IS NOT NULL))
 OR (p_action IN ('cancel','abandon') AND (p_sha IS NOT NULL OR why IS NULL OR char_length(why) NOT BETWEEN 5 AND 500))
 THEN RAISE EXCEPTION 'R25_TRANSITION_INVALID' USING ERRCODE='22023';END IF;
 IF p_action='abandon' THEN
  -- Super Admin can close a stale/expired/revoked pending circuit. No publication exists in this kernel.
  PERFORM schoolnet_private.r25_config_scope(p_school,true,true);
 ELSE
  PERFORM schoolnet_private.r25_require_binding_actor(p_school,p_case,p_binding,p_action);
 END IF;
 SELECT * INTO b FROM schoolnet_private.school_bulletin_publication_bindings WHERE id=p_binding AND case_id=p_case AND school_id=p_school;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_BINDING_ACTOR' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM schoolnet_private.school_bulletin_v2_cases WHERE id=b.case_id AND school_id=b.school_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_BINDING_STALE' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_binding_no_legacy(b.case_id);
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events WHERE binding_id=b.id) OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_cases c JOIN schoolnet_private.school_bulletin_r25_scope_closures z ON z.scope_id=c.r25_scope_id WHERE c.id=b.case_id) THEN RAISE EXCEPTION 'R25_FINAL_TERMINAL' USING ERRCODE='PT409';END IF;
 SELECT * INTO prior FROM schoolnet_private.school_bulletin_publication_pending_events WHERE binding_id=b.id ORDER BY sequence_no DESC LIMIT 1;
 SELECT * INTO replay FROM schoolnet_private.school_bulletin_publication_pending_events WHERE binding_id=b.id AND operation_key=p_key;
 IF FOUND THEN
  IF replay.id IS DISTINCT FROM prior.id OR replay.actor_id IS DISTINCT FROM auth.uid() OR replay.action IS DISTINCT FROM p_action OR replay.previous_event_id IS DISTINCT FROM p_previous OR replay.pdf_sha256 IS DISTINCT FROM p_sha OR replay.reason IS DISTINCT FROM why
  THEN RAISE EXCEPTION 'R25_TRANSITION_REPLAY_CONFLICT' USING ERRCODE='PT409';END IF;
  result:=replay;is_replay:=true;
 ELSE
  IF prior.id IS DISTINCT FROM p_previous OR prior.action='abandon' THEN RAISE EXCEPTION 'R25_TRANSITION_CHANGED' USING ERRCODE='PT409';END IF;
  IF p_action='authorize' AND prior.id IS NOT NULL AND prior.action<>'cancel' OR p_action='request' AND prior.action IS DISTINCT FROM 'authorize' OR p_action='cancel' AND (prior.action IS NULL OR prior.action NOT IN ('authorize','request')) THEN RAISE EXCEPTION 'R25_TRANSITION_ORDER' USING ERRCODE='PT409';END IF;
 END IF;
 IF p_action<>'abandon' THEN
  SELECT * INTO w FROM schoolnet_private.school_bulletin_publication_windows WHERE binding_id=b.id AND valid_from<=clock_timestamp() AND valid_until>clock_timestamp();
  IF NOT FOUND THEN RAISE EXCEPTION 'R25_WINDOW_REQUIRED' USING ERRCODE='42501';END IF;
 END IF;
 IF p_action IN ('authorize','request') THEN
  proof:=schoolnet_private.r25_pending_evidence(b.id,p_sha);
  IF NOT is_replay AND p_action='request' AND (prior.expires_at<=clock_timestamp() OR prior.pdf_sha256 IS DISTINCT FROM p_sha OR prior.artifact_id::text IS DISTINCT FROM proof->>'artifactId' OR prior.visa_id::text IS DISTINCT FROM proof->>'visaId' OR prior.source_digest IS DISTINCT FROM proof->>'sourceDigest' OR prior.object_fingerprint IS DISTINCT FROM proof->>'fingerprint' OR prior.bytes IS DISTINCT FROM (proof->>'bytes')::integer) THEN RAISE EXCEPTION 'R25_EVIDENCE_CHANGED' USING ERRCODE='PT409';END IF;
  IF is_replay AND (result.expires_at<=clock_timestamp() OR result.artifact_id::text IS DISTINCT FROM proof->>'artifactId' OR result.visa_id::text IS DISTINCT FROM proof->>'visaId' OR result.source_digest IS DISTINCT FROM proof->>'sourceDigest' OR result.object_fingerprint IS DISTINCT FROM proof->>'fingerprint' OR result.bytes IS DISTINCT FROM (proof->>'bytes')::integer) THEN RAISE EXCEPTION 'R25_EVIDENCE_CHANGED' USING ERRCODE='PT409';END IF;
 END IF;
 IF NOT is_replay THEN
  stamped:=clock_timestamp();
  IF p_action='authorize' THEN deadline:=w.valid_until;
  ELSIF p_action='request' THEN deadline:=least(w.valid_until,prior.expires_at,stamped+interval '24 hours');END IF;
  IF deadline IS NOT NULL AND deadline<=stamped THEN RAISE EXCEPTION 'R25_WINDOW_REQUIRED' USING ERRCODE='42501';END IF;
  INSERT INTO schoolnet_private.school_bulletin_publication_pending_events(binding_id,sequence_no,previous_event_id,operation_key,actor_id,action,reason,artifact_id,visa_id,pdf_sha256,source_digest,object_fingerprint,bytes,created_at,expires_at)
  VALUES(b.id,coalesce(prior.sequence_no,0)+1,prior.id,p_key,auth.uid(),p_action,why,(proof->>'artifactId')::uuid,(proof->>'visaId')::uuid,proof->>'sha256',proof->>'sourceDigest',proof->>'fingerprint',(proof->>'bytes')::integer,stamped,deadline) RETURNING * INTO result;
 END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 IF p_action<>'abandon' AND w.valid_until<=clock_timestamp() THEN RAISE EXCEPTION 'R25_WINDOW_REQUIRED' USING ERRCODE='42501';END IF;
 RETURN jsonb_build_object('eventId',result.id,'bindingId',b.id,'sequence',result.sequence_no,'action',result.action,'expiresAt',result.expires_at,'replayed',is_replay,'publicationEnabled',false);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_pending_transition(uuid,uuid,uuid,text,uuid,uuid,text,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION schoolnet_private.r25_final_request(p_binding uuid,p_request uuid)
RETURNS schoolnet_private.school_bulletin_publication_pending_events LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE;
 p schoolnet_private.school_bulletin_publication_pending_events%ROWTYPE; a schoolnet_private.school_bulletin_publication_pending_events%ROWTYPE; proof jsonb;
BEGIN
 SELECT * INTO STRICT b FROM schoolnet_private.school_bulletin_publication_bindings WHERE id=p_binding;
 SELECT * INTO STRICT c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=b.case_id AND school_id=b.school_id FOR UPDATE;
 IF c.state IS DISTINCT FROM 'approved' OR c.row_version IS DISTINCT FROM b.case_version OR c.document_revision IS DISTINCT FROM b.document_revision OR c.snapshot_id IS DISTINCT FROM b.snapshot_id OR c.requester_id IS DISTINCT FROM b.requester_id OR c.approver_id IS DISTINCT FROM b.approver_id THEN RAISE EXCEPTION 'R25_BINDING_STALE' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_scope_for_case(b.case_id,b.configuration_id);
 PERFORM schoolnet_private.r25_binding_no_legacy(b.case_id);
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events WHERE binding_id=b.id) THEN RAISE EXCEPTION 'R25_FINAL_TERMINAL' USING ERRCODE='PT409';END IF;
 SELECT * INTO p FROM schoolnet_private.school_bulletin_publication_pending_events WHERE binding_id=b.id ORDER BY sequence_no DESC LIMIT 1;
 IF NOT FOUND OR p.id IS DISTINCT FROM p_request OR p.action<>'request' OR p.actor_id IS DISTINCT FROM b.publisher_id OR p.expires_at<=clock_timestamp()
 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_windows w WHERE w.binding_id=b.id AND w.valid_from<=clock_timestamp() AND w.valid_until>clock_timestamp()) THEN RAISE EXCEPTION 'R25_FINAL_REQUEST' USING ERRCODE='PT409';END IF;
 SELECT * INTO a FROM schoolnet_private.school_bulletin_publication_pending_events WHERE binding_id=b.id AND id=p.previous_event_id;
 IF NOT FOUND OR a.action<>'authorize' OR a.actor_id IS DISTINCT FROM b.authorizer_id OR a.sequence_no+1<>p.sequence_no OR a.expires_at<=clock_timestamp() OR (a.artifact_id,a.visa_id,a.pdf_sha256,a.source_digest,a.object_fingerprint,a.bytes) IS DISTINCT FROM (p.artifact_id,p.visa_id,p.pdf_sha256,p.source_digest,p.object_fingerprint,p.bytes) THEN RAISE EXCEPTION 'R25_FINAL_REQUEST' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_membership(b.school_id,b.approver_id,b.approver_membership_id,b.approver_assigned_at);
 PERFORM schoolnet_private.r25_membership(b.school_id,b.authorizer_id,b.authorizer_membership_id,b.authorizer_assigned_at);
 PERFORM schoolnet_private.r25_membership(b.school_id,b.publisher_id,b.publisher_membership_id,b.publisher_assigned_at);
 proof:=schoolnet_private.r25_pending_evidence(b.id,p.pdf_sha256);
 IF (p.artifact_id::text,p.visa_id::text,p.pdf_sha256,p.source_digest,p.object_fingerprint,p.bytes) IS DISTINCT FROM (proof->>'artifactId',proof->>'visaId',proof->>'sha256',proof->>'sourceDigest',proof->>'fingerprint',(proof->>'bytes')::integer) THEN RAISE EXCEPTION 'R25_EVIDENCE_CHANGED' USING ERRCODE='PT409';END IF;
 RETURN p;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_final_request(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION schoolnet_private.r25_live_source_check(p_binding uuid,p_request uuid)
RETURNS void LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; p schoolnet_private.school_bulletin_publication_pending_events%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; live jsonb;
BEGIN
 SELECT * INTO STRICT b FROM schoolnet_private.school_bulletin_publication_bindings WHERE id=p_binding;
 SELECT * INTO STRICT p FROM schoolnet_private.school_bulletin_publication_pending_events WHERE id=p_request AND binding_id=b.id;
 SELECT * INTO STRICT c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=b.case_id AND school_id=b.school_id;
 PERFORM schoolnet_private.r25_scope_for_case(c.id,b.configuration_id);
 live:=schoolnet_private.r25_verify_approved_source(c.id);
 IF live->>'caseId' IS DISTINCT FROM c.id::text OR live->>'schoolId' IS DISTINCT FROM c.school_id::text OR live->>'schoolYearId' IS DISTINCT FROM c.school_year_id::text OR live->>'classId' IS DISTINCT FROM c.class_id::text OR live->>'periodId' IS DISTINCT FROM c.period_id::text OR live->>'studentId' IS DISTINCT FROM c.student_id::text OR live->>'snapshotId' IS DISTINCT FROM b.snapshot_id::text OR live->>'documentRevision' IS DISTINCT FROM b.document_revision::text OR live->>'caseState' IS DISTINCT FROM 'approved' OR live->>'sourceDigest' IS DISTINCT FROM p.source_digest OR encode(sha256(convert_to((live->'projection')::text,'UTF8')),'hex') IS DISTINCT FROM p.source_digest THEN RAISE EXCEPTION 'R25_LIVE_SOURCE_CHANGED' USING ERRCODE='PT409';END IF;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_live_source_check(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;


-- Explicit terminal scope closure. It never withdraws implicitly or removes
-- any records. A published binding must already be withdrawn; a pending
-- binding must be abandoned. Closed scopes cannot be reused or re-opened.
CREATE FUNCTION schoolnet_private.r25_close_ped_scope(p_school uuid,p_scope uuid,p_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; z schoolnet_private.school_bulletin_r25_scope_closures%ROWTYPE; why text:=btrim(p_reason);
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_config_scope(p_school,true,true);
 IF why IS NULL OR char_length(why) NOT BETWEEN 5 AND 500 THEN RAISE EXCEPTION 'R25_SCOPE_CLOSE_INVALID' USING ERRCODE='22023';END IF;
 SELECT * INTO s FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes WHERE id=p_scope AND school_id=p_school FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_SCOPE_CLOSE_DENIED' USING ERRCODE='42501';END IF;
 SELECT * INTO z FROM schoolnet_private.school_bulletin_r25_scope_closures WHERE scope_id=s.id;
 IF FOUND THEN
  IF z.actor_id IS DISTINCT FROM auth.uid() OR z.reason IS DISTINCT FROM why THEN RAISE EXCEPTION 'R25_SCOPE_CLOSED' USING ERRCODE='PT409';END IF;
  RETURN jsonb_build_object('closed',true,'replayed',true);
 END IF;
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_cases c JOIN schoolnet_private.school_bulletin_publication_bindings b ON b.case_id=c.id WHERE c.r25_scope_id=s.id
 AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events e WHERE e.binding_id=b.id AND e.action='withdrawn')
 AND (EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events e WHERE e.binding_id=b.id AND e.action='published') OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_pending_events e WHERE e.binding_id=b.id AND e.action='abandon')))
 THEN RAISE EXCEPTION 'R25_SCOPE_ACTIVE_PUBLICATION' USING ERRCODE='PT409';END IF;
 INSERT INTO schoolnet_private.school_bulletin_r25_scope_closures(scope_id,actor_id,reason) VALUES(s.id,auth.uid(),why);
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN jsonb_build_object('closed',true,'replayed',false);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_close_ped_scope(uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
CREATE OR REPLACE FUNCTION schoolnet_private.r25_ped_config_fence()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $f$
BEGIN
 PERFORM 1 FROM public.schoolnet_schools WHERE id=NEW.school_id FOR UPDATE;
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes s WHERE s.school_id=NEW.school_id AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_r25_scope_closures z WHERE z.scope_id=s.id)) THEN RAISE EXCEPTION 'R25_PED_ACTIVE_SCOPE' USING ERRCODE='PT409';END IF;
 RETURN NEW;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_config_fence() FROM PUBLIC,anon,authenticated,service_role;

-- G4: outer COMMIT


-- G4 CHECKPOINT 15 / f60f9c561616ff9e07aa8d73f093594a03b8bfbd / supabase/proposals/r25f2c2a_revision_publication_fence_CANDIDATE_ONLY.sql
-- F2C2A companion fence: install AFTER C2B2C and BEFORE any revised approval grants.
-- G4: outer BEGIN
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';
CREATE OR REPLACE FUNCTION schoolnet_private.r25_scope_for_case(p_case uuid,p_config uuid)
RETURNS schoolnet_private.school_bulletin_r25_pedagogical_scopes LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE;
BEGIN
 PERFORM schoolnet_private.s4g6b25_lock_sources();
 LOCK TABLE schoolnet_private.school_bulletin_r25_pedagogical_scopes,schoolnet_private.school_bulletin_publication_config_versions,schoolnet_private.school_bulletin_r25_scope_closures IN SHARE MODE NOWAIT;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case FOR SHARE;
 IF NOT FOUND OR c.r25_scope_id IS NULL OR c.state IS DISTINCT FROM 'approved' THEN RAISE EXCEPTION 'R25_PUBLICATION_SCOPE' USING ERRCODE='42501';END IF;
 IF c.document_revision<>1 THEN RAISE EXCEPTION 'R25_REVISED_PUBLICATION_DISABLED' USING ERRCODE='PT409';END IF;
 SELECT * INTO s FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes WHERE id=c.r25_scope_id AND school_id=c.school_id AND school_year_id=c.school_year_id AND class_id=c.class_id AND period_id=c.period_id AND student_id=c.student_id AND teacher_id=c.requester_id AND approver_id=c.approver_id AND configuration_id=p_config;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_PUBLICATION_SCOPE' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM auth.users WHERE id IN(s.teacher_id,s.approver_id) ORDER BY id FOR SHARE;
 IF NOT schoolnet_private.r25_ped_valid(s) OR s.valid_until<=clock_timestamp()
 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_snapshots x WHERE x.id=c.snapshot_id AND x.r25_scope_id=s.id AND x.document_revision=c.document_revision)
 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events e WHERE e.case_id=c.id AND e.r25_scope_id=s.id AND e.actor_id=s.approver_id AND e.action='approval_granted' AND e.to_version=c.row_version)
 THEN RAISE EXCEPTION 'R25_PUBLICATION_SCOPE' USING ERRCODE='42501';END IF;
 RETURN s;
END $f$;
CREATE OR REPLACE FUNCTION schoolnet_private.r25_pdf_physical_guard()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; a schoolnet_private.school_bulletin_v2_pdf_artifacts%ROWTYPE; snap schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE;
BEGIN
 IF TG_TABLE_NAME='school_bulletin_v2_pdf_artifacts' THEN
  SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=NEW.case_id AND school_id=NEW.school_id FOR SHARE;
  IF NOT FOUND OR c.r25_scope_id IS DISTINCT FROM NEW.r25_scope_id THEN RAISE EXCEPTION 'R25_PDF_MARKER' USING ERRCODE='42501';END IF;
  IF NEW.r25_scope_id IS NULL THEN RETURN NEW;END IF;
  SELECT * INTO a FROM schoolnet_private.school_bulletin_v2_pdf_artifacts WHERE id=NEW.id; -- no pre-existing manifest replacement
  IF FOUND THEN RAISE EXCEPTION 'R25_PDF_MANIFEST_EXISTS' USING ERRCODE='PT409';END IF;
  SELECT * INTO snap FROM schoolnet_private.school_bulletin_v2_snapshots WHERE id=c.snapshot_id AND r25_scope_id=c.r25_scope_id;
  IF NOT FOUND OR NEW.snapshot_id IS DISTINCT FROM c.snapshot_id OR NEW.document_revision IS DISTINCT FROM c.document_revision OR NEW.source_digest IS DISTINCT FROM snap.source_digest OR NEW.prepared_case_version IS DISTINCT FROM c.row_version OR NEW.prepared_by IS DISTINCT FROM c.approver_id OR NEW.object_path IS DISTINCT FROM schoolnet_private.r25_pdf_path(c,NEW.source_digest,NEW.pdf_sha256)
  OR schoolnet_private.s4g6b_object_fingerprint(NEW.object_path,NEW.bytes) IS DISTINCT FROM NEW.object_fingerprint THEN RAISE EXCEPTION 'R25_PDF_PHYSICAL' USING ERRCODE='42501';END IF;
 ELSE
  SELECT * INTO a FROM schoolnet_private.school_bulletin_v2_pdf_artifacts WHERE id=NEW.artifact_id FOR SHARE;
  IF NOT FOUND OR a.r25_scope_id IS DISTINCT FROM NEW.r25_scope_id THEN RAISE EXCEPTION 'R25_PDF_MARKER' USING ERRCODE='42501';END IF;
  IF NEW.r25_scope_id IS NULL THEN RETURN NEW;END IF;
  SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=a.case_id AND r25_scope_id=a.r25_scope_id FOR SHARE;
  IF NOT FOUND OR NEW.actor_id IS DISTINCT FROM c.approver_id OR NEW.case_version IS DISTINCT FROM c.row_version OR NEW.pdf_sha256 IS DISTINCT FROM a.pdf_sha256 OR a.snapshot_id IS DISTINCT FROM c.snapshot_id OR a.prepared_case_version IS DISTINCT FROM c.row_version OR schoolnet_private.s4g6b_object_fingerprint(a.object_path,a.bytes) IS DISTINCT FROM a.object_fingerprint THEN RAISE EXCEPTION 'R25_PDF_PHYSICAL' USING ERRCODE='42501';END IF;
 END IF;
 IF c.document_revision<>1 THEN RAISE EXCEPTION 'R25_REVISED_PUBLICATION_DISABLED' USING ERRCODE='PT409';END IF;
 SELECT * INTO s FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes WHERE id=c.r25_scope_id;
 IF NOT FOUND OR auth.uid() IS DISTINCT FROM s.approver_id OR c.approver_id IS DISTINCT FROM s.approver_id OR c.state IS DISTINCT FROM 'approved' OR NOT schoolnet_private.r25_ped_valid(s) OR s.valid_until<=clock_timestamp() THEN RAISE EXCEPTION 'R25_PDF_ACTOR' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN NEW;
END $f$;
CREATE FUNCTION schoolnet_private.r25_revision_binding_fence()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $f$
BEGIN
 IF NEW.document_revision<>1 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_cases c WHERE c.id=NEW.case_id AND c.school_id=NEW.school_id AND c.document_revision=1 AND c.snapshot_id=NEW.snapshot_id AND c.row_version=NEW.case_version AND c.state='approved') THEN RAISE EXCEPTION 'R25_REVISED_PUBLICATION_DISABLED' USING ERRCODE='PT409';END IF;
 RETURN NEW;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_revision_binding_fence() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER r25_revision_binding_fence BEFORE INSERT ON schoolnet_private.school_bulletin_publication_bindings FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_revision_binding_fence();
-- G4: outer COMMIT


-- G4 CHECKPOINT 16 / c448aeb4a39cea70c9528ff8021fd5390555e4e7 / supabase/proposals/r25e2a_pdf_worker_CANDIDATE_ONLY.sql
-- R2.5-E.2-A CANDIDATE ONLY. Service-only preparation/visa contract.
-- No migration or hosted grants. Reserve before uploading, no overwrite,
-- exact approved source and immutable same-revision file. Original R2
-- renderer, API and legacy artifact history remain unchanged.
-- G4: outer BEGIN
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';
CREATE TABLE schoolnet_private.school_bulletin_r25_pdf_reservations(
 case_id uuid PRIMARY KEY REFERENCES schoolnet_private.school_bulletin_v2_cases(id) ON DELETE RESTRICT,
 school_id uuid NOT NULL REFERENCES public.schoolnet_schools(id),
 scope_id uuid NOT NULL REFERENCES schoolnet_private.school_bulletin_r25_pedagogical_scopes(id),
 snapshot_id uuid NOT NULL UNIQUE REFERENCES schoolnet_private.school_bulletin_v2_snapshots(id),
 case_version integer NOT NULL CHECK(case_version>0),
 actor_id uuid NOT NULL REFERENCES public.profiles(id),
 source_digest text NOT NULL CHECK(source_digest~'^[a-f0-9]{64}$'),
 pdf_sha256 text NOT NULL CHECK(pdf_sha256~'^[a-f0-9]{64}$'),
 bytes integer NOT NULL CHECK(bytes BETWEEN 500 AND 1048576),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
ALTER TABLE schoolnet_private.school_bulletin_r25_pdf_reservations ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE schoolnet_private.school_bulletin_r25_pdf_reservations FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER r25_pdf_reservation_immutable BEFORE UPDATE OR DELETE ON schoolnet_private.school_bulletin_r25_pdf_reservations FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_config_immutable();
CREATE TRIGGER r25_pdf_reservation_no_truncate BEFORE TRUNCATE ON schoolnet_private.school_bulletin_r25_pdf_reservations FOR EACH STATEMENT EXECUTE FUNCTION schoolnet_private.r25_config_immutable();

-- Only the future trusted Edge server may invoke this bridge. Verify the
-- original JWT with GoTrue first, derive actor/session/exp from that verified
-- token, NEVER accept them (or raw source/bytes) from the browser.
-- We deliberately keep one narrow private SECURITY DEFINER gate and a
-- public INVOKER wrapper with no grants. The actual authenticated session,
-- approved case, live source and Storage metadata are checked inside SQL.
CREATE FUNCTION schoolnet_private.r25_api_pdf_worker(p_school uuid,p_case uuid,p_version integer,p_action text,p_actor uuid,p_session uuid,p_exp bigint,p_sha text,p_bytes integer,p_fingerprint text,p_content bytea)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE original text:=current_setting('request.jwt.claims',true);
 c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; ss schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE;
 a schoolnet_private.school_bulletin_v2_pdf_artifacts%ROWTYPE; v schoolnet_private.school_bulletin_v2_pilot_visas%ROWTYPE; reservation schoolnet_private.school_bulletin_r25_pdf_reservations%ROWTYPE;
 src jsonb; expected jsonb; result jsonb; digest text; path text; fp text; photo bytea; photo_id uuid;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' OR auth.jwt()->>'role' IS DISTINCT FROM 'service_role' OR current_setting('role',true) IS DISTINCT FROM 'service_role'
 OR p_school IS NULL OR p_case IS NULL OR p_version IS NULL OR p_version<1 OR p_actor IS NULL OR p_session IS NULL OR p_exp IS NULL OR p_exp<=extract(epoch FROM clock_timestamp()) OR p_exp>extract(epoch FROM clock_timestamp()+interval '24 hours') THEN RAISE EXCEPTION 'R25_PDF_WORKER_DENIED' USING ERRCODE='42501';END IF;
 IF p_action IS NULL OR p_action NOT IN ('source','reserve','inspect','register','visa')
 OR (p_action='source' AND (p_sha IS NOT NULL OR p_bytes IS NOT NULL OR p_fingerprint IS NOT NULL OR p_content IS NOT NULL))
 OR (p_action<>'source' AND (p_sha IS NULL OR p_sha!~'^[a-f0-9]{64}$' OR p_bytes IS NULL OR p_bytes NOT BETWEEN 500 AND 1048576))
 OR (p_action IN ('reserve','inspect') AND (p_fingerprint IS NOT NULL OR p_content IS NOT NULL))
 OR (p_action IN ('register','visa') AND (p_fingerprint IS NULL OR p_fingerprint!~'^[a-f0-9]{64}$' OR p_content IS NULL OR NOT schoolnet_private.s4g6c_verify_pdf_bytes(p_content,p_bytes,p_sha)))
 THEN RAISE EXCEPTION 'R25_PDF_WORKER_INVALID' USING ERRCODE='22023';END IF;
 BEGIN
  PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',p_actor,'role','authenticated','session_id',p_session,'exp',p_exp)::text,true);
  IF auth.uid() IS DISTINCT FROM p_actor THEN RAISE EXCEPTION 'R25_PDF_WORKER_DENIED' USING ERRCODE='42501';END IF;
  PERFORM schoolnet_private.s4g6b25_session(true);
  SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases x WHERE x.id=p_case AND x.school_id=p_school AND x.r25_scope_id IS NOT NULL AND x.approver_id=auth.uid();
  IF NOT FOUND THEN RAISE EXCEPTION 'R25_PDF_WORKER_DENIED' USING ERRCODE='42501';END IF;
  s:=schoolnet_private.r25_ped_writer_scope(c.school_id,c.period_id,c.class_id,c.student_id,'approver',false);
  SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases x WHERE x.id=p_case AND x.school_id=p_school AND x.r25_scope_id=s.id FOR UPDATE;
  IF NOT FOUND OR c.state IS DISTINCT FROM 'approved' OR c.row_version IS DISTINCT FROM p_version OR c.document_revision<>1 OR c.approver_id IS DISTINCT FROM p_actor THEN RAISE EXCEPTION 'R25_PDF_VERSION' USING ERRCODE='PT409';END IF;
  PERFORM schoolnet_private.r25_scope_for_case(c.id,s.configuration_id);
  IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_bindings b WHERE b.case_id=c.id AND b.school_id=c.school_id AND (EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events f WHERE f.binding_id=b.id) OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_pending_events p WHERE p.binding_id=b.id AND p.action='abandon'))) THEN RAISE EXCEPTION 'R25_PDF_TERMINAL' USING ERRCODE='PT409';END IF;
  src:=schoolnet_private.r25_verify_approved_source(c.id);
  SELECT * INTO STRICT ss FROM schoolnet_private.school_bulletin_v2_snapshots x WHERE x.id=c.snapshot_id AND x.r25_scope_id=s.id AND x.school_id=c.school_id AND x.document_revision=c.document_revision;
  digest:=ss.source_digest;
  IF digest IS DISTINCT FROM src->>'sourceDigest' OR digest IS DISTINCT FROM encode(sha256(convert_to(ss.source_projection::text,'UTF8')),'hex') OR src->'projection' IS DISTINCT FROM ss.source_projection OR octet_length(convert_to(ss.source_projection::text,'UTF8'))>2097152 THEN RAISE EXCEPTION 'R25_PDF_SOURCE_CHANGED' USING ERRCODE='PT409';END IF;
  SELECT * INTO reservation FROM schoolnet_private.school_bulletin_r25_pdf_reservations x WHERE x.case_id=c.id;
  IF FOUND AND (reservation.school_id,reservation.scope_id,reservation.snapshot_id,reservation.case_version,reservation.actor_id,reservation.source_digest) IS DISTINCT FROM (c.school_id,s.id,c.snapshot_id,c.row_version,p_actor,digest) THEN RAISE EXCEPTION 'R25_PDF_RESERVATION_CHANGED' USING ERRCODE='PT409';END IF;
  SELECT * INTO a FROM schoolnet_private.school_bulletin_v2_pdf_artifacts x WHERE x.case_id=c.id AND x.school_id=c.school_id AND x.document_revision=c.document_revision;
  IF FOUND THEN
   IF reservation.case_id IS NULL OR (a.r25_scope_id,a.snapshot_id,a.prepared_case_version,a.prepared_by,a.source_digest,a.pdf_sha256,a.bytes,a.object_path) IS DISTINCT FROM (s.id,c.snapshot_id,c.row_version,p_actor,digest,reservation.pdf_sha256,reservation.bytes,schoolnet_private.r25_pdf_path(c,digest,reservation.pdf_sha256)) THEN RAISE EXCEPTION 'R25_PDF_MANIFEST_MISMATCH' USING ERRCODE='PT409';END IF;
   SELECT * INTO v FROM schoolnet_private.school_bulletin_v2_pilot_visas x WHERE x.artifact_id=a.id;
   IF FOUND AND (v.r25_scope_id,v.actor_id,v.case_version,v.pdf_sha256) IS DISTINCT FROM (s.id,p_actor,c.row_version,a.pdf_sha256) THEN RAISE EXCEPTION 'R25_PDF_VISA_MISMATCH' USING ERRCODE='PT409';END IF;
  END IF;
  IF p_action='source' THEN
   IF src->'projection'->'professional'->'identity'->>'photoState'='recorded' THEN
    photo_id:=(src->'projection'->'professional'->'identity'->>'recordId')::uuid;
    SELECT x.photo_bytes INTO photo FROM schoolnet_private.school_student_identity_events x WHERE x.id=photo_id AND x.r25_scope_id=s.id AND x.school_id=c.school_id AND x.school_year_id=c.school_year_id AND x.class_id=c.class_id AND x.student_id=c.student_id;
    IF NOT FOUND OR photo IS NULL OR octet_length(photo) NOT BETWEEN 64 AND 131072 OR encode(sha256(photo),'hex') IS DISTINCT FROM src->'projection'->'professional'->'identity'->>'photoSha256' THEN RAISE EXCEPTION 'R25_PDF_PHOTO_CHANGED' USING ERRCODE='PT409';END IF;
    src:=src||jsonb_build_object('photoBase64',replace(encode(photo,'base64'),chr(10),''));
   END IF;
   expected:=jsonb_build_object('caseId',c.id,'schoolId',c.school_id,'schoolYearId',c.school_year_id,'classId',c.class_id,'periodId',c.period_id,'studentId',c.student_id,'snapshotId',ss.id,'sourceDigest',digest,'documentRevision',c.document_revision);
   result:=jsonb_build_object('caseId',c.id,'caseVersion',c.row_version,'source',src,'expected',expected,'sourceText',ss.source_projection::text,'reservationSha256',reservation.pdf_sha256,'reservationBytes',reservation.bytes,'artifactId',a.id,'visaId',v.id,'specimenOnly',true);
  ELSE
   path:=schoolnet_private.r25_pdf_path(c,digest,p_sha);
   IF reservation.case_id IS NULL AND p_action='reserve' THEN
    INSERT INTO schoolnet_private.school_bulletin_r25_pdf_reservations(case_id,school_id,scope_id,snapshot_id,case_version,actor_id,source_digest,pdf_sha256,bytes) VALUES(c.id,c.school_id,s.id,ss.id,c.row_version,p_actor,digest,p_sha,p_bytes) RETURNING * INTO reservation;
   END IF;
   IF reservation.case_id IS NULL OR reservation.pdf_sha256 IS DISTINCT FROM p_sha OR reservation.bytes IS DISTINCT FROM p_bytes THEN RAISE EXCEPTION 'R25_PDF_RESERVATION_CHANGED' USING ERRCODE='PT409';END IF;
   IF p_action='reserve' THEN
    result:=jsonb_build_object('caseId',c.id,'caseVersion',c.row_version,'sha256',p_sha,'bytes',p_bytes,'path',path,'reserved',true);
   ELSE
    PERFORM 1 FROM storage.objects o JOIN storage.buckets k ON k.id=o.bucket_id AND NOT k.public WHERE o.bucket_id='schoolnet-v2-pilot-private-pdf' AND o.name=path FOR SHARE OF o,k;
    IF NOT FOUND THEN RAISE EXCEPTION 'R25_PDF_PRIVATE_OBJECT' USING ERRCODE='42501';END IF;
    fp:=schoolnet_private.s4g6b_object_fingerprint(path,p_bytes);
    IF fp IS NULL OR (a.id IS NOT NULL AND a.object_fingerprint IS DISTINCT FROM fp) THEN RAISE EXCEPTION 'R25_PDF_OBJECT_CHANGED' USING ERRCODE='PT409';END IF;
    IF p_action='inspect' THEN
     result:=jsonb_build_object('caseId',c.id,'caseVersion',c.row_version,'sha256',p_sha,'bytes',p_bytes,'path',path,'fingerprint',fp,'artifactId',a.id,'visaId',v.id);
    ELSE
     IF fp IS DISTINCT FROM p_fingerprint THEN RAISE EXCEPTION 'R25_PDF_OBJECT_CHANGED' USING ERRCODE='PT409';END IF;
     result:=schoolnet_private.r25_pdf_write(c.id,c.row_version,p_action,p_sha,fp,p_content);
     result:=result||jsonb_build_object('caseId',c.id,'caseVersion',c.row_version,'specimenOnly',true);
    END IF;
   END IF;
  END IF;
  PERFORM schoolnet_private.r25_ped_writer_finish(s);
  PERFORM set_config('request.jwt.claims',coalesce(original,''),true);
 EXCEPTION WHEN OTHERS THEN
  PERFORM set_config('request.jwt.claims',coalesce(original,''),true);
  RAISE;
 END;
 RETURN result;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_pdf_worker(uuid,uuid,integer,text,uuid,uuid,bigint,text,integer,text,bytea) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_pdf_worker(p_school uuid,p_case uuid,p_version integer,p_action text,p_actor uuid,p_session uuid,p_exp bigint,p_sha text,p_bytes integer,p_fingerprint text,p_content bytea)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_pdf_worker(p_school,p_case,p_version,p_action,p_actor,p_session,p_exp,p_sha,p_bytes,p_fingerprint,p_content);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_pdf_worker(uuid,uuid,integer,text,uuid,uuid,bigint,text,integer,text,bytea) FROM PUBLIC,anon,authenticated,service_role;
-- G4: outer COMMIT


-- G4 CHECKPOINT 17 / e6ea44f2177c164aa0078c644e97dcb40242f15c / supabase/proposals/r25f2c2c1_revision_pdf_foundations_CANDIDATE_ONLY.sql
-- R2.5-F.2-C.2-C.1 CANDIDATE ONLY: revision-aware PDF reservation identity.
-- Install after E2A, C2A approval and C2B UI. No R2 worker/publication enablement.
-- Existing R1 reservations keep their identifiers, digests and bytes.
-- G4: outer BEGIN
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';
ALTER TABLE schoolnet_private.school_bulletin_r25_pdf_reservations
 ADD COLUMN document_revision integer NOT NULL DEFAULT 1
 CHECK(document_revision BETWEEN 1 AND 50);
-- Do not silently reinterpret an existing reservation from another revision.
DO $verify$
BEGIN
 IF EXISTS(
  SELECT 1 FROM schoolnet_private.school_bulletin_r25_pdf_reservations r
  LEFT JOIN schoolnet_private.school_bulletin_v2_snapshots x ON x.id=r.snapshot_id
  WHERE x.id IS NULL OR x.document_revision IS DISTINCT FROM 1
  OR x.school_id IS DISTINCT FROM r.school_id OR x.r25_scope_id IS DISTINCT FROM r.scope_id
  OR x.source_digest IS DISTINCT FROM r.source_digest
 ) THEN RAISE EXCEPTION 'R25_PDF_RESERVATION_MIGRATION_MISMATCH' USING ERRCODE='42501';END IF;
END $verify$;
ALTER TABLE schoolnet_private.school_bulletin_r25_pdf_reservations
 DROP CONSTRAINT school_bulletin_r25_pdf_reservations_pkey,
 ADD PRIMARY KEY(case_id,document_revision),
 ALTER COLUMN document_revision DROP DEFAULT;
-- New reservations must bind to the exact currently approved snapshot and
-- original named approver. Existing immutable/ACL/RLS guards remain in place.
CREATE FUNCTION schoolnet_private.r25_pdf_reservation_revision_guard()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; x schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE; s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE;
BEGIN
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=NEW.case_id AND school_id=NEW.school_id AND r25_scope_id=NEW.scope_id FOR SHARE;
 IF NOT FOUND OR c.state IS DISTINCT FROM 'approved'
 OR c.document_revision IS DISTINCT FROM NEW.document_revision
 OR c.snapshot_id IS DISTINCT FROM NEW.snapshot_id OR c.row_version IS DISTINCT FROM NEW.case_version
 OR c.approver_id IS DISTINCT FROM NEW.actor_id OR auth.uid() IS DISTINCT FROM NEW.actor_id
 THEN RAISE EXCEPTION 'R25_PDF_RESERVATION_REVISION' USING ERRCODE='42501';END IF;
 SELECT * INTO x FROM schoolnet_private.school_bulletin_v2_snapshots WHERE id=NEW.snapshot_id AND school_id=NEW.school_id AND r25_scope_id=NEW.scope_id FOR SHARE;
 IF NOT FOUND OR x.document_revision IS DISTINCT FROM NEW.document_revision
 OR x.school_year_id IS DISTINCT FROM c.school_year_id OR x.class_id IS DISTINCT FROM c.class_id OR x.period_id IS DISTINCT FROM c.period_id OR x.student_id IS DISTINCT FROM c.student_id
 OR x.source_digest IS DISTINCT FROM NEW.source_digest OR x.source_digest IS DISTINCT FROM encode(sha256(convert_to(x.source_projection::text,'UTF8')),'hex')
 THEN RAISE EXCEPTION 'R25_PDF_RESERVATION_REVISION' USING ERRCODE='42501';END IF;
 s:=schoolnet_private.r25_scope_for_case(c.id,(SELECT configuration_id FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes WHERE id=c.r25_scope_id));
 IF s.id IS DISTINCT FROM NEW.scope_id THEN RAISE EXCEPTION 'R25_PDF_RESERVATION_REVISION' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN NEW;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_pdf_reservation_revision_guard() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER r25_pdf_reservation_revision_guard BEFORE INSERT ON schoolnet_private.school_bulletin_r25_pdf_reservations FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_pdf_reservation_revision_guard();

CREATE OR REPLACE FUNCTION schoolnet_private.r25_api_pdf_worker(p_school uuid,p_case uuid,p_version integer,p_action text,p_actor uuid,p_session uuid,p_exp bigint,p_sha text,p_bytes integer,p_fingerprint text,p_content bytea)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE original text:=current_setting('request.jwt.claims',true);
 c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; ss schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE;
 a schoolnet_private.school_bulletin_v2_pdf_artifacts%ROWTYPE; v schoolnet_private.school_bulletin_v2_pilot_visas%ROWTYPE; reservation schoolnet_private.school_bulletin_r25_pdf_reservations%ROWTYPE;
 src jsonb; expected jsonb; result jsonb; digest text; path text; fp text; photo bytea; photo_id uuid;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' OR auth.jwt()->>'role' IS DISTINCT FROM 'service_role' OR current_setting('role',true) IS DISTINCT FROM 'service_role'
 OR p_school IS NULL OR p_case IS NULL OR p_version IS NULL OR p_version<1 OR p_actor IS NULL OR p_session IS NULL OR p_exp IS NULL OR p_exp<=extract(epoch FROM clock_timestamp()) OR p_exp>extract(epoch FROM clock_timestamp()+interval '24 hours') THEN RAISE EXCEPTION 'R25_PDF_WORKER_DENIED' USING ERRCODE='42501';END IF;
 IF p_action IS NULL OR p_action NOT IN ('source','reserve','inspect','register','visa')
 OR (p_action='source' AND (p_sha IS NOT NULL OR p_bytes IS NOT NULL OR p_fingerprint IS NOT NULL OR p_content IS NOT NULL))
 OR (p_action<>'source' AND (p_sha IS NULL OR p_sha!~'^[a-f0-9]{64}$' OR p_bytes IS NULL OR p_bytes NOT BETWEEN 500 AND 1048576))
 OR (p_action IN ('reserve','inspect') AND (p_fingerprint IS NOT NULL OR p_content IS NOT NULL))
 OR (p_action IN ('register','visa') AND (p_fingerprint IS NULL OR p_fingerprint!~'^[a-f0-9]{64}$' OR p_content IS NULL OR NOT schoolnet_private.s4g6c_verify_pdf_bytes(p_content,p_bytes,p_sha)))
 THEN RAISE EXCEPTION 'R25_PDF_WORKER_INVALID' USING ERRCODE='22023';END IF;
 BEGIN
  PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',p_actor,'role','authenticated','session_id',p_session,'exp',p_exp)::text,true);
  IF auth.uid() IS DISTINCT FROM p_actor THEN RAISE EXCEPTION 'R25_PDF_WORKER_DENIED' USING ERRCODE='42501';END IF;
  PERFORM schoolnet_private.s4g6b25_session(true);
  SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases x WHERE x.id=p_case AND x.school_id=p_school AND x.r25_scope_id IS NOT NULL AND x.approver_id=auth.uid();
  IF NOT FOUND THEN RAISE EXCEPTION 'R25_PDF_WORKER_DENIED' USING ERRCODE='42501';END IF;
  s:=schoolnet_private.r25_ped_writer_scope(c.school_id,c.period_id,c.class_id,c.student_id,'approver',false);
  SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases x WHERE x.id=p_case AND x.school_id=p_school AND x.r25_scope_id=s.id FOR UPDATE;
  IF NOT FOUND OR c.state IS DISTINCT FROM 'approved' OR c.row_version IS DISTINCT FROM p_version OR c.document_revision<>1 OR c.approver_id IS DISTINCT FROM p_actor THEN RAISE EXCEPTION 'R25_PDF_VERSION' USING ERRCODE='PT409';END IF;
  PERFORM schoolnet_private.r25_scope_for_case(c.id,s.configuration_id);
  IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_bindings b WHERE b.case_id=c.id AND b.school_id=c.school_id AND (EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events f WHERE f.binding_id=b.id) OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_pending_events p WHERE p.binding_id=b.id AND p.action='abandon'))) THEN RAISE EXCEPTION 'R25_PDF_TERMINAL' USING ERRCODE='PT409';END IF;
  src:=schoolnet_private.r25_verify_approved_source(c.id);
  SELECT * INTO STRICT ss FROM schoolnet_private.school_bulletin_v2_snapshots x WHERE x.id=c.snapshot_id AND x.r25_scope_id=s.id AND x.school_id=c.school_id AND x.document_revision=c.document_revision;
  digest:=ss.source_digest;
  IF digest IS DISTINCT FROM src->>'sourceDigest' OR digest IS DISTINCT FROM encode(sha256(convert_to(ss.source_projection::text,'UTF8')),'hex') OR src->'projection' IS DISTINCT FROM ss.source_projection OR octet_length(convert_to(ss.source_projection::text,'UTF8'))>2097152 THEN RAISE EXCEPTION 'R25_PDF_SOURCE_CHANGED' USING ERRCODE='PT409';END IF;
  SELECT * INTO reservation FROM schoolnet_private.school_bulletin_r25_pdf_reservations x WHERE x.case_id=c.id AND x.document_revision=c.document_revision;
  IF FOUND AND (reservation.school_id,reservation.scope_id,reservation.snapshot_id,reservation.case_version,reservation.actor_id,reservation.source_digest) IS DISTINCT FROM (c.school_id,s.id,c.snapshot_id,c.row_version,p_actor,digest) THEN RAISE EXCEPTION 'R25_PDF_RESERVATION_CHANGED' USING ERRCODE='PT409';END IF;
  SELECT * INTO a FROM schoolnet_private.school_bulletin_v2_pdf_artifacts x WHERE x.case_id=c.id AND x.school_id=c.school_id AND x.document_revision=c.document_revision;
  IF FOUND THEN
   IF reservation.case_id IS NULL OR (a.r25_scope_id,a.snapshot_id,a.prepared_case_version,a.prepared_by,a.source_digest,a.pdf_sha256,a.bytes,a.object_path) IS DISTINCT FROM (s.id,c.snapshot_id,c.row_version,p_actor,digest,reservation.pdf_sha256,reservation.bytes,schoolnet_private.r25_pdf_path(c,digest,reservation.pdf_sha256)) THEN RAISE EXCEPTION 'R25_PDF_MANIFEST_MISMATCH' USING ERRCODE='PT409';END IF;
   SELECT * INTO v FROM schoolnet_private.school_bulletin_v2_pilot_visas x WHERE x.artifact_id=a.id;
   IF FOUND AND (v.r25_scope_id,v.actor_id,v.case_version,v.pdf_sha256) IS DISTINCT FROM (s.id,p_actor,c.row_version,a.pdf_sha256) THEN RAISE EXCEPTION 'R25_PDF_VISA_MISMATCH' USING ERRCODE='PT409';END IF;
  END IF;
  IF p_action='source' THEN
   IF src->'projection'->'professional'->'identity'->>'photoState'='recorded' THEN
    photo_id:=(src->'projection'->'professional'->'identity'->>'recordId')::uuid;
    SELECT x.photo_bytes INTO photo FROM schoolnet_private.school_student_identity_events x WHERE x.id=photo_id AND x.r25_scope_id=s.id AND x.school_id=c.school_id AND x.school_year_id=c.school_year_id AND x.class_id=c.class_id AND x.student_id=c.student_id;
    IF NOT FOUND OR photo IS NULL OR octet_length(photo) NOT BETWEEN 64 AND 131072 OR encode(sha256(photo),'hex') IS DISTINCT FROM src->'projection'->'professional'->'identity'->>'photoSha256' THEN RAISE EXCEPTION 'R25_PDF_PHOTO_CHANGED' USING ERRCODE='PT409';END IF;
    src:=src||jsonb_build_object('photoBase64',replace(encode(photo,'base64'),chr(10),''));
   END IF;
   expected:=jsonb_build_object('caseId',c.id,'schoolId',c.school_id,'schoolYearId',c.school_year_id,'classId',c.class_id,'periodId',c.period_id,'studentId',c.student_id,'snapshotId',ss.id,'sourceDigest',digest,'documentRevision',c.document_revision);
   result:=jsonb_build_object('caseId',c.id,'caseVersion',c.row_version,'source',src,'expected',expected,'sourceText',ss.source_projection::text,'reservationSha256',reservation.pdf_sha256,'reservationBytes',reservation.bytes,'artifactId',a.id,'visaId',v.id,'specimenOnly',true);
  ELSE
   path:=schoolnet_private.r25_pdf_path(c,digest,p_sha);
   IF reservation.case_id IS NULL AND p_action='reserve' THEN
    INSERT INTO schoolnet_private.school_bulletin_r25_pdf_reservations(case_id,document_revision,school_id,scope_id,snapshot_id,case_version,actor_id,source_digest,pdf_sha256,bytes) VALUES(c.id,c.document_revision,c.school_id,s.id,ss.id,c.row_version,p_actor,digest,p_sha,p_bytes) RETURNING * INTO reservation;
   END IF;
   IF reservation.case_id IS NULL OR reservation.pdf_sha256 IS DISTINCT FROM p_sha OR reservation.bytes IS DISTINCT FROM p_bytes THEN RAISE EXCEPTION 'R25_PDF_RESERVATION_CHANGED' USING ERRCODE='PT409';END IF;
   IF p_action='reserve' THEN
    result:=jsonb_build_object('caseId',c.id,'caseVersion',c.row_version,'sha256',p_sha,'bytes',p_bytes,'path',path,'reserved',true);
   ELSE
    PERFORM 1 FROM storage.objects o JOIN storage.buckets k ON k.id=o.bucket_id AND NOT k.public WHERE o.bucket_id='schoolnet-v2-pilot-private-pdf' AND o.name=path FOR SHARE OF o,k;
    IF NOT FOUND THEN RAISE EXCEPTION 'R25_PDF_PRIVATE_OBJECT' USING ERRCODE='42501';END IF;
    fp:=schoolnet_private.s4g6b_object_fingerprint(path,p_bytes);
    IF fp IS NULL OR (a.id IS NOT NULL AND a.object_fingerprint IS DISTINCT FROM fp) THEN RAISE EXCEPTION 'R25_PDF_OBJECT_CHANGED' USING ERRCODE='PT409';END IF;
    IF p_action='inspect' THEN
     result:=jsonb_build_object('caseId',c.id,'caseVersion',c.row_version,'sha256',p_sha,'bytes',p_bytes,'path',path,'fingerprint',fp,'artifactId',a.id,'visaId',v.id);
    ELSE
     IF fp IS DISTINCT FROM p_fingerprint THEN RAISE EXCEPTION 'R25_PDF_OBJECT_CHANGED' USING ERRCODE='PT409';END IF;
     result:=schoolnet_private.r25_pdf_write(c.id,c.row_version,p_action,p_sha,fp,p_content);
     result:=result||jsonb_build_object('caseId',c.id,'caseVersion',c.row_version,'specimenOnly',true);
    END IF;
   END IF;
  END IF;
  PERFORM schoolnet_private.r25_ped_writer_finish(s);
  PERFORM set_config('request.jwt.claims',coalesce(original,''),true);
 EXCEPTION WHEN OTHERS THEN
  PERFORM set_config('request.jwt.claims',coalesce(original,''),true);
  RAISE;
 END;
 RETURN result;
END $f$;
-- CREATE OR REPLACE keeps the existing closed ACL. Assert it explicitly.
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_pdf_worker(uuid,uuid,integer,text,uuid,uuid,bigint,text,integer,text,bytea) FROM PUBLIC,anon,authenticated,service_role;
-- G4: outer COMMIT


-- G4 CHECKPOINT 18 / ed7324d985d5fa1c8888364ff77349bbc421c2e5 / supabase/proposals/r25f2c2c2_revision_pdf_service_CANDIDATE_ONLY.sql
-- R2.5-F.2-C.2-C.2-A CANDIDATE ONLY. Revised preparation/visa, no publication.
-- Apply after E2A, F2C2A fence and F2C2C1 reservations. No hosted grants.
-- G4: outer BEGIN
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';
CREATE FUNCTION schoolnet_private.r25_pdf_scope_for_case(p_case uuid,p_config uuid)
RETURNS schoolnet_private.school_bulletin_r25_pedagogical_scopes LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE;
BEGIN
 PERFORM schoolnet_private.s4g6b25_lock_sources();
 LOCK TABLE schoolnet_private.school_bulletin_r25_pedagogical_scopes,schoolnet_private.school_bulletin_publication_config_versions,schoolnet_private.school_bulletin_r25_scope_closures IN SHARE MODE NOWAIT;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case FOR SHARE;
 IF NOT FOUND OR c.r25_scope_id IS NULL OR c.state IS DISTINCT FROM 'approved' THEN RAISE EXCEPTION 'R25_PUBLICATION_SCOPE' USING ERRCODE='42501';END IF;
 IF c.document_revision NOT BETWEEN 1 AND 50 OR c.row_version<>3*c.document_revision THEN RAISE EXCEPTION 'R25_PDF_VERSION' USING ERRCODE='PT409';END IF;
 SELECT * INTO s FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes WHERE id=c.r25_scope_id AND school_id=c.school_id AND school_year_id=c.school_year_id AND class_id=c.class_id AND period_id=c.period_id AND student_id=c.student_id AND teacher_id=c.requester_id AND approver_id=c.approver_id AND configuration_id=p_config;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_PUBLICATION_SCOPE' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM auth.users WHERE id IN(s.teacher_id,s.approver_id) ORDER BY id FOR SHARE;
 IF NOT schoolnet_private.r25_ped_valid(s) OR s.valid_until<=clock_timestamp()
 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_snapshots x WHERE x.id=c.snapshot_id AND x.r25_scope_id=s.id AND x.document_revision=c.document_revision)
 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events e WHERE e.case_id=c.id AND e.r25_scope_id=s.id AND e.actor_id=s.approver_id AND e.action='approval_granted' AND e.from_version=c.row_version-1 AND e.to_version=c.row_version)
 THEN RAISE EXCEPTION 'R25_PUBLICATION_SCOPE' USING ERRCODE='42501';END IF;
 RETURN s;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_pdf_scope_for_case(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
CREATE OR REPLACE FUNCTION schoolnet_private.r25_pdf_reservation_revision_guard()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; x schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE; s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE;
BEGIN
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=NEW.case_id AND school_id=NEW.school_id AND r25_scope_id=NEW.scope_id FOR SHARE;
 IF NOT FOUND OR c.state IS DISTINCT FROM 'approved'
 OR c.document_revision IS DISTINCT FROM NEW.document_revision
 OR c.snapshot_id IS DISTINCT FROM NEW.snapshot_id OR c.row_version IS DISTINCT FROM NEW.case_version
 OR c.approver_id IS DISTINCT FROM NEW.actor_id OR auth.uid() IS DISTINCT FROM NEW.actor_id
 THEN RAISE EXCEPTION 'R25_PDF_RESERVATION_REVISION' USING ERRCODE='42501';END IF;
 SELECT * INTO x FROM schoolnet_private.school_bulletin_v2_snapshots WHERE id=NEW.snapshot_id AND school_id=NEW.school_id AND r25_scope_id=NEW.scope_id FOR SHARE;
 IF NOT FOUND OR x.document_revision IS DISTINCT FROM NEW.document_revision
 OR x.school_year_id IS DISTINCT FROM c.school_year_id OR x.class_id IS DISTINCT FROM c.class_id OR x.period_id IS DISTINCT FROM c.period_id OR x.student_id IS DISTINCT FROM c.student_id
 OR x.source_digest IS DISTINCT FROM NEW.source_digest OR x.source_digest IS DISTINCT FROM encode(sha256(convert_to(x.source_projection::text,'UTF8')),'hex')
 THEN RAISE EXCEPTION 'R25_PDF_RESERVATION_REVISION' USING ERRCODE='42501';END IF;
 s:=schoolnet_private.r25_pdf_scope_for_case(c.id,(SELECT configuration_id FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes WHERE id=c.r25_scope_id));
 IF s.id IS DISTINCT FROM NEW.scope_id THEN RAISE EXCEPTION 'R25_PDF_RESERVATION_REVISION' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN NEW;
END $f$;
CREATE OR REPLACE FUNCTION schoolnet_private.r25_pdf_physical_guard()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; a schoolnet_private.school_bulletin_v2_pdf_artifacts%ROWTYPE; snap schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE;
BEGIN
 IF TG_TABLE_NAME='school_bulletin_v2_pdf_artifacts' THEN
  SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=NEW.case_id AND school_id=NEW.school_id FOR SHARE;
  IF NOT FOUND OR c.r25_scope_id IS DISTINCT FROM NEW.r25_scope_id THEN RAISE EXCEPTION 'R25_PDF_MARKER' USING ERRCODE='42501';END IF;
  IF NEW.r25_scope_id IS NULL THEN RETURN NEW;END IF;
  SELECT * INTO a FROM schoolnet_private.school_bulletin_v2_pdf_artifacts WHERE id=NEW.id; -- no pre-existing manifest replacement
  IF FOUND THEN RAISE EXCEPTION 'R25_PDF_MANIFEST_EXISTS' USING ERRCODE='PT409';END IF;
  SELECT * INTO snap FROM schoolnet_private.school_bulletin_v2_snapshots WHERE id=c.snapshot_id AND r25_scope_id=c.r25_scope_id;
  IF NOT FOUND OR NEW.snapshot_id IS DISTINCT FROM c.snapshot_id OR NEW.document_revision IS DISTINCT FROM c.document_revision OR NEW.source_digest IS DISTINCT FROM snap.source_digest OR NEW.prepared_case_version IS DISTINCT FROM c.row_version OR NEW.prepared_by IS DISTINCT FROM c.approver_id OR NEW.object_path IS DISTINCT FROM schoolnet_private.r25_pdf_path(c,NEW.source_digest,NEW.pdf_sha256)
  OR schoolnet_private.s4g6b_object_fingerprint(NEW.object_path,NEW.bytes) IS DISTINCT FROM NEW.object_fingerprint THEN RAISE EXCEPTION 'R25_PDF_PHYSICAL' USING ERRCODE='42501';END IF;
 ELSE
  SELECT * INTO a FROM schoolnet_private.school_bulletin_v2_pdf_artifacts WHERE id=NEW.artifact_id FOR SHARE;
  IF NOT FOUND OR a.r25_scope_id IS DISTINCT FROM NEW.r25_scope_id THEN RAISE EXCEPTION 'R25_PDF_MARKER' USING ERRCODE='42501';END IF;
  IF NEW.r25_scope_id IS NULL THEN RETURN NEW;END IF;
  SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=a.case_id AND r25_scope_id=a.r25_scope_id FOR SHARE;
  IF NOT FOUND OR a.document_revision IS DISTINCT FROM c.document_revision OR NEW.actor_id IS DISTINCT FROM c.approver_id OR NEW.case_version IS DISTINCT FROM c.row_version OR NEW.pdf_sha256 IS DISTINCT FROM a.pdf_sha256 OR a.snapshot_id IS DISTINCT FROM c.snapshot_id OR a.prepared_case_version IS DISTINCT FROM c.row_version OR schoolnet_private.s4g6b_object_fingerprint(a.object_path,a.bytes) IS DISTINCT FROM a.object_fingerprint THEN RAISE EXCEPTION 'R25_PDF_PHYSICAL' USING ERRCODE='42501';END IF;
 END IF;
 IF c.document_revision NOT BETWEEN 1 AND 50 OR c.row_version<>3*c.document_revision THEN RAISE EXCEPTION 'R25_PDF_VERSION' USING ERRCODE='PT409';END IF;
 SELECT * INTO s FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes WHERE id=c.r25_scope_id;
 IF NOT FOUND OR auth.uid() IS DISTINCT FROM s.approver_id OR c.approver_id IS DISTINCT FROM s.approver_id OR c.state IS DISTINCT FROM 'approved' OR NOT schoolnet_private.r25_ped_valid(s) OR s.valid_until<=clock_timestamp() THEN RAISE EXCEPTION 'R25_PDF_ACTOR' USING ERRCODE='42501';END IF;
 -- For R2+, require an exact immutable reservation even on the physical
 -- insert path. R1 owner-only compatibility fixtures are unchanged.
 IF c.document_revision>1 AND NOT EXISTS(
  SELECT 1 FROM schoolnet_private.school_bulletin_r25_pdf_reservations r
  WHERE r.case_id=c.id AND r.document_revision=c.document_revision AND r.scope_id=s.id AND r.school_id=c.school_id AND r.snapshot_id=c.snapshot_id AND r.case_version=c.row_version AND r.actor_id=c.approver_id
  AND r.pdf_sha256=NEW.pdf_sha256
  AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_snapshots x WHERE x.id=r.snapshot_id AND x.source_digest=r.source_digest)
  AND CASE WHEN TG_TABLE_NAME='school_bulletin_v2_pdf_artifacts' THEN r.bytes=(to_jsonb(NEW)->>'bytes')::integer ELSE r.bytes=a.bytes END
 ) THEN RAISE EXCEPTION 'R25_PDF_RESERVATION_REVISION' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.r25_pdf_scope_for_case(c.id,s.configuration_id);
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN NEW;
END $f$;
CREATE OR REPLACE FUNCTION schoolnet_private.r25_pdf_write(p_case uuid,p_version integer,p_action text,p_sha text,p_fingerprint text,p_content bytea)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; a schoolnet_private.school_bulletin_v2_pdf_artifacts%ROWTYPE; v schoolnet_private.school_bulletin_v2_pilot_visas%ROWTYPE; src jsonb; path text; fp text; n integer; created boolean:=false;
BEGIN
 IF p_action IS NULL OR p_action NOT IN ('register','visa') OR p_version IS NULL OR p_version<1 OR p_fingerprint IS NULL OR p_fingerprint!~'^[0-9a-f]{64}$' OR NOT schoolnet_private.s4g6c_verify_pdf_bytes(p_content,octet_length(p_content),p_sha) THEN RAISE EXCEPTION 'R25_PDF_INVALID' USING ERRCODE='22023';END IF;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case AND r25_scope_id IS NOT NULL;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_PDF_ACTOR' USING ERRCODE='42501';END IF;
 s:=schoolnet_private.r25_ped_writer_scope(c.school_id,c.period_id,c.class_id,c.student_id,'approver',false);
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case AND r25_scope_id=s.id FOR UPDATE;
 IF NOT FOUND OR c.row_version IS DISTINCT FROM p_version OR c.state IS DISTINCT FROM 'approved' OR c.approver_id IS DISTINCT FROM auth.uid() THEN RAISE EXCEPTION 'R25_PDF_VERSION' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_pdf_scope_for_case(c.id,s.configuration_id);
 src:=schoolnet_private.r25_verify_approved_source(c.id);
 path:=schoolnet_private.r25_pdf_path(c,src->>'sourceDigest',p_sha); n:=octet_length(p_content);
 IF c.document_revision>1 AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_r25_pdf_reservations r WHERE r.case_id=c.id AND r.document_revision=c.document_revision AND r.school_id=c.school_id AND r.scope_id=s.id AND r.snapshot_id=c.snapshot_id AND r.case_version=c.row_version AND r.actor_id=auth.uid() AND r.source_digest=src->>'sourceDigest' AND r.pdf_sha256=p_sha AND r.bytes=n) THEN RAISE EXCEPTION 'R25_PDF_RESERVATION_REVISION' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM storage.objects o JOIN storage.buckets k ON k.id=o.bucket_id AND NOT k.public WHERE o.bucket_id='schoolnet-v2-pilot-private-pdf' AND o.name=path FOR SHARE OF o,k;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_PDF_PRIVATE_OBJECT' USING ERRCODE='42501';END IF;
 fp:=schoolnet_private.s4g6b_object_fingerprint(path,n);
 IF fp IS NULL OR fp IS DISTINCT FROM p_fingerprint THEN RAISE EXCEPTION 'R25_PDF_OBJECT_CHANGED' USING ERRCODE='PT409';END IF;
 SELECT * INTO a FROM schoolnet_private.school_bulletin_v2_pdf_artifacts WHERE case_id=c.id AND school_id=c.school_id AND document_revision=c.document_revision;
 IF FOUND AND (a.r25_scope_id,a.snapshot_id,a.prepared_case_version,a.prepared_by,a.object_path,a.source_digest,a.pdf_sha256,a.bytes,a.object_fingerprint) IS DISTINCT FROM (s.id,c.snapshot_id,c.row_version,auth.uid(),path,src->>'sourceDigest',p_sha,n,fp) THEN RAISE EXCEPTION 'R25_PDF_MANIFEST_MISMATCH' USING ERRCODE='PT409';END IF;
 IF p_action='register' THEN
  IF a.id IS NULL THEN
   INSERT INTO schoolnet_private.school_bulletin_v2_pdf_artifacts(r25_scope_id,school_id,case_id,snapshot_id,document_revision,bucket_id,object_path,pdf_sha256,source_digest,bytes,object_fingerprint,prepared_by,prepared_case_version)
   VALUES(s.id,c.school_id,c.id,c.snapshot_id,c.document_revision,'schoolnet-v2-pilot-private-pdf',path,p_sha,src->>'sourceDigest',n,fp,auth.uid(),c.row_version) RETURNING * INTO a;
   created:=true;
  END IF;
 ELSE
  IF a.id IS NULL THEN RAISE EXCEPTION 'R25_PDF_MANIFEST_REQUIRED' USING ERRCODE='42501';END IF;
  SELECT * INTO v FROM schoolnet_private.school_bulletin_v2_pilot_visas WHERE artifact_id=a.id;
  IF FOUND THEN
   IF (v.r25_scope_id,v.actor_id,v.case_version,v.pdf_sha256) IS DISTINCT FROM (s.id,auth.uid(),c.row_version,p_sha) THEN RAISE EXCEPTION 'R25_PDF_VISA_MISMATCH' USING ERRCODE='PT409';END IF;
  ELSE
   INSERT INTO schoolnet_private.school_bulletin_v2_pilot_visas(r25_scope_id,artifact_id,actor_id,case_version,pdf_sha256) VALUES(s.id,a.id,auth.uid(),c.row_version,p_sha) RETURNING * INTO v;
   created:=true;
  END IF;
 END IF;
 PERFORM schoolnet_private.r25_ped_writer_finish(s);
 RETURN jsonb_build_object('artifactId',a.id,'visaId',v.id,'sha256',a.pdf_sha256,'bytes',a.bytes,'action',p_action,'replayed',NOT created);
END $f$;
CREATE OR REPLACE FUNCTION schoolnet_private.r25_api_pdf_worker(p_school uuid,p_case uuid,p_version integer,p_action text,p_actor uuid,p_session uuid,p_exp bigint,p_sha text,p_bytes integer,p_fingerprint text,p_content bytea)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE original text:=current_setting('request.jwt.claims',true);
 c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; ss schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE;
 a schoolnet_private.school_bulletin_v2_pdf_artifacts%ROWTYPE; v schoolnet_private.school_bulletin_v2_pilot_visas%ROWTYPE; reservation schoolnet_private.school_bulletin_r25_pdf_reservations%ROWTYPE;
 src jsonb; expected jsonb; result jsonb; digest text; path text; fp text; photo bytea; photo_id uuid;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' OR auth.jwt()->>'role' IS DISTINCT FROM 'service_role' OR current_setting('role',true) IS DISTINCT FROM 'service_role'
 OR p_school IS NULL OR p_case IS NULL OR p_version IS NULL OR p_version<1 OR p_actor IS NULL OR p_session IS NULL OR p_exp IS NULL OR p_exp<=extract(epoch FROM clock_timestamp()) OR p_exp>extract(epoch FROM clock_timestamp()+interval '24 hours') THEN RAISE EXCEPTION 'R25_PDF_WORKER_DENIED' USING ERRCODE='42501';END IF;
 IF p_action IS NULL OR p_action NOT IN ('source','reserve','inspect','register','visa')
 OR (p_action='source' AND (p_sha IS NOT NULL OR p_bytes IS NOT NULL OR p_fingerprint IS NOT NULL OR p_content IS NOT NULL))
 OR (p_action<>'source' AND (p_sha IS NULL OR p_sha!~'^[a-f0-9]{64}$' OR p_bytes IS NULL OR p_bytes NOT BETWEEN 500 AND 1048576))
 OR (p_action IN ('reserve','inspect') AND (p_fingerprint IS NOT NULL OR p_content IS NOT NULL))
 OR (p_action IN ('register','visa') AND (p_fingerprint IS NULL OR p_fingerprint!~'^[a-f0-9]{64}$' OR p_content IS NULL OR NOT schoolnet_private.s4g6c_verify_pdf_bytes(p_content,p_bytes,p_sha)))
 THEN RAISE EXCEPTION 'R25_PDF_WORKER_INVALID' USING ERRCODE='22023';END IF;
 BEGIN
  PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',p_actor,'role','authenticated','session_id',p_session,'exp',p_exp)::text,true);
  IF auth.uid() IS DISTINCT FROM p_actor THEN RAISE EXCEPTION 'R25_PDF_WORKER_DENIED' USING ERRCODE='42501';END IF;
  PERFORM schoolnet_private.s4g6b25_session(true);
  SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases x WHERE x.id=p_case AND x.school_id=p_school AND x.r25_scope_id IS NOT NULL AND x.approver_id=auth.uid();
  IF NOT FOUND THEN RAISE EXCEPTION 'R25_PDF_WORKER_DENIED' USING ERRCODE='42501';END IF;
  s:=schoolnet_private.r25_ped_writer_scope(c.school_id,c.period_id,c.class_id,c.student_id,'approver',false);
  SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases x WHERE x.id=p_case AND x.school_id=p_school AND x.r25_scope_id=s.id FOR UPDATE;
  IF NOT FOUND OR c.state IS DISTINCT FROM 'approved' OR c.row_version IS DISTINCT FROM p_version OR c.document_revision NOT BETWEEN 1 AND 50 OR c.row_version<>3*c.document_revision OR c.approver_id IS DISTINCT FROM p_actor THEN RAISE EXCEPTION 'R25_PDF_VERSION' USING ERRCODE='PT409';END IF;
  PERFORM schoolnet_private.r25_pdf_scope_for_case(c.id,s.configuration_id);
  IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_bindings b WHERE b.case_id=c.id AND b.school_id=c.school_id AND (EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events f WHERE f.binding_id=b.id) OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_pending_events p WHERE p.binding_id=b.id AND p.action='abandon'))) THEN RAISE EXCEPTION 'R25_PDF_TERMINAL' USING ERRCODE='PT409';END IF;
  src:=schoolnet_private.r25_verify_approved_source(c.id);
  SELECT * INTO STRICT ss FROM schoolnet_private.school_bulletin_v2_snapshots x WHERE x.id=c.snapshot_id AND x.r25_scope_id=s.id AND x.school_id=c.school_id AND x.document_revision=c.document_revision;
  digest:=ss.source_digest;
  IF digest IS DISTINCT FROM src->>'sourceDigest' OR digest IS DISTINCT FROM encode(sha256(convert_to(ss.source_projection::text,'UTF8')),'hex') OR src->'projection' IS DISTINCT FROM ss.source_projection OR octet_length(convert_to(ss.source_projection::text,'UTF8'))>2097152 THEN RAISE EXCEPTION 'R25_PDF_SOURCE_CHANGED' USING ERRCODE='PT409';END IF;
  SELECT * INTO reservation FROM schoolnet_private.school_bulletin_r25_pdf_reservations x WHERE x.case_id=c.id AND x.document_revision=c.document_revision;
  IF FOUND AND (reservation.school_id,reservation.scope_id,reservation.snapshot_id,reservation.case_version,reservation.actor_id,reservation.source_digest) IS DISTINCT FROM (c.school_id,s.id,c.snapshot_id,c.row_version,p_actor,digest) THEN RAISE EXCEPTION 'R25_PDF_RESERVATION_CHANGED' USING ERRCODE='PT409';END IF;
  SELECT * INTO a FROM schoolnet_private.school_bulletin_v2_pdf_artifacts x WHERE x.case_id=c.id AND x.school_id=c.school_id AND x.document_revision=c.document_revision;
  IF FOUND THEN
   IF reservation.case_id IS NULL OR (a.r25_scope_id,a.snapshot_id,a.prepared_case_version,a.prepared_by,a.source_digest,a.pdf_sha256,a.bytes,a.object_path) IS DISTINCT FROM (s.id,c.snapshot_id,c.row_version,p_actor,digest,reservation.pdf_sha256,reservation.bytes,schoolnet_private.r25_pdf_path(c,digest,reservation.pdf_sha256)) THEN RAISE EXCEPTION 'R25_PDF_MANIFEST_MISMATCH' USING ERRCODE='PT409';END IF;
   SELECT * INTO v FROM schoolnet_private.school_bulletin_v2_pilot_visas x WHERE x.artifact_id=a.id;
   IF FOUND AND (v.r25_scope_id,v.actor_id,v.case_version,v.pdf_sha256) IS DISTINCT FROM (s.id,p_actor,c.row_version,a.pdf_sha256) THEN RAISE EXCEPTION 'R25_PDF_VISA_MISMATCH' USING ERRCODE='PT409';END IF;
  END IF;
  IF p_action='source' THEN
   IF src->'projection'->'professional'->'identity'->>'photoState'='recorded' THEN
    photo_id:=(src->'projection'->'professional'->'identity'->>'recordId')::uuid;
    SELECT x.photo_bytes INTO photo FROM schoolnet_private.school_student_identity_events x WHERE x.id=photo_id AND x.r25_scope_id=s.id AND x.school_id=c.school_id AND x.school_year_id=c.school_year_id AND x.class_id=c.class_id AND x.student_id=c.student_id;
    IF NOT FOUND OR photo IS NULL OR octet_length(photo) NOT BETWEEN 64 AND 131072 OR encode(sha256(photo),'hex') IS DISTINCT FROM src->'projection'->'professional'->'identity'->>'photoSha256' THEN RAISE EXCEPTION 'R25_PDF_PHOTO_CHANGED' USING ERRCODE='PT409';END IF;
    src:=src||jsonb_build_object('photoBase64',replace(encode(photo,'base64'),chr(10),''));
   END IF;
   expected:=jsonb_build_object('caseId',c.id,'schoolId',c.school_id,'schoolYearId',c.school_year_id,'classId',c.class_id,'periodId',c.period_id,'studentId',c.student_id,'snapshotId',ss.id,'sourceDigest',digest,'documentRevision',c.document_revision);
   result:=jsonb_build_object('caseId',c.id,'caseVersion',c.row_version,'source',src,'expected',expected,'sourceText',ss.source_projection::text,'reservationSha256',reservation.pdf_sha256,'reservationBytes',reservation.bytes,'artifactId',a.id,'visaId',v.id,'specimenOnly',true);
  ELSE
   path:=schoolnet_private.r25_pdf_path(c,digest,p_sha);
   IF reservation.case_id IS NULL AND p_action='reserve' THEN
    INSERT INTO schoolnet_private.school_bulletin_r25_pdf_reservations(case_id,document_revision,school_id,scope_id,snapshot_id,case_version,actor_id,source_digest,pdf_sha256,bytes) VALUES(c.id,c.document_revision,c.school_id,s.id,ss.id,c.row_version,p_actor,digest,p_sha,p_bytes) RETURNING * INTO reservation;
   END IF;
   IF reservation.case_id IS NULL OR reservation.pdf_sha256 IS DISTINCT FROM p_sha OR reservation.bytes IS DISTINCT FROM p_bytes THEN RAISE EXCEPTION 'R25_PDF_RESERVATION_CHANGED' USING ERRCODE='PT409';END IF;
   IF p_action='reserve' THEN
    result:=jsonb_build_object('caseId',c.id,'caseVersion',c.row_version,'sha256',p_sha,'bytes',p_bytes,'path',path,'reserved',true);
   ELSE
    PERFORM 1 FROM storage.objects o JOIN storage.buckets k ON k.id=o.bucket_id AND NOT k.public WHERE o.bucket_id='schoolnet-v2-pilot-private-pdf' AND o.name=path FOR SHARE OF o,k;
    IF NOT FOUND THEN RAISE EXCEPTION 'R25_PDF_PRIVATE_OBJECT' USING ERRCODE='42501';END IF;
    fp:=schoolnet_private.s4g6b_object_fingerprint(path,p_bytes);
    IF fp IS NULL OR (a.id IS NOT NULL AND a.object_fingerprint IS DISTINCT FROM fp) THEN RAISE EXCEPTION 'R25_PDF_OBJECT_CHANGED' USING ERRCODE='PT409';END IF;
    IF p_action='inspect' THEN
     result:=jsonb_build_object('caseId',c.id,'caseVersion',c.row_version,'sha256',p_sha,'bytes',p_bytes,'path',path,'fingerprint',fp,'artifactId',a.id,'visaId',v.id);
    ELSE
     IF fp IS DISTINCT FROM p_fingerprint THEN RAISE EXCEPTION 'R25_PDF_OBJECT_CHANGED' USING ERRCODE='PT409';END IF;
     result:=schoolnet_private.r25_pdf_write(c.id,c.row_version,p_action,p_sha,fp,p_content);
     result:=result||jsonb_build_object('caseId',c.id,'caseVersion',c.row_version,'specimenOnly',true);
    END IF;
   END IF;
  END IF;
  PERFORM schoolnet_private.r25_ped_writer_finish(s);
  PERFORM set_config('request.jwt.claims',coalesce(original,''),true);
 EXCEPTION WHEN OTHERS THEN
  PERFORM set_config('request.jwt.claims',coalesce(original,''),true);
  RAISE;
 END;
 RETURN result;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_pdf_reservation_revision_guard(),schoolnet_private.r25_pdf_physical_guard(),schoolnet_private.r25_pdf_write(uuid,integer,text,text,text,bytea),schoolnet_private.r25_api_pdf_worker(uuid,uuid,integer,text,uuid,uuid,bigint,text,integer,text,bytea),public.schoolnet_bulletin_r25_pdf_worker(uuid,uuid,integer,text,uuid,uuid,bigint,text,integer,text,bytea) FROM PUBLIC,anon,authenticated,service_role;
-- Do not replace r25_scope_for_case or r25_revision_binding_fence.
-- G4: outer COMMIT


-- G4 CHECKPOINT 19 / a07a1e8656240157f4aaf5323d5da1a044958093 / supabase/proposals/r25f2c2c3a_revision_publication_kernel_CANDIDATE_ONLY.sql
-- R2.5-F.2-C.2-C.3-A candidate. Closed internal publication kernel only.
-- Install after F2C2A and F2C2C2. Never grant these functions to clients.
-- The old r25_scope_for_case stays R1-only for family/admin/legacy consumers.
-- G4: outer BEGIN
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='60s';

CREATE FUNCTION schoolnet_private.r25_revision_publication_scope(p_case uuid,p_config uuid)
RETURNS schoolnet_private.school_bulletin_r25_pedagogical_scopes
LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE;
 s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE;
BEGIN
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_PUBLICATION_SCOPE' USING ERRCODE='42501';END IF;
 IF c.document_revision=1 THEN RETURN schoolnet_private.r25_scope_for_case(p_case,p_config);END IF;
 s:=schoolnet_private.r25_pdf_scope_for_case(p_case,p_config);
 -- Refresh under the locks acquired by the scope helper.
 SELECT * INTO STRICT c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case;
 IF c.document_revision NOT BETWEEN 2 AND 50 OR c.row_version<>3*c.document_revision OR c.state<>'approved' OR c.r25_scope_id IS DISTINCT FROM s.id THEN RAISE EXCEPTION 'R25_BINDING_REVISION_MISMATCH' USING ERRCODE='42501';END IF;
 -- Evidence must predate the roster and remain exact at every transition.
 -- No client bytes, storage path, revision number or actor supplied to this guard.
 PERFORM 1
 FROM schoolnet_private.school_bulletin_v2_snapshots x
 JOIN schoolnet_private.school_bulletin_v2_pdf_artifacts a ON a.case_id=c.id AND a.school_id=c.school_id AND a.r25_scope_id=s.id AND a.snapshot_id=x.id AND a.document_revision=c.document_revision AND a.prepared_case_version=c.row_version AND a.prepared_by=c.approver_id AND a.status='prepared' AND a.bucket_id='schoolnet-v2-pilot-private-pdf' AND a.source_digest=x.source_digest
 JOIN schoolnet_private.school_bulletin_r25_pdf_reservations r ON r.case_id=c.id AND r.document_revision=c.document_revision AND r.school_id=c.school_id AND r.scope_id=s.id AND r.snapshot_id=x.id AND r.case_version=c.row_version AND r.actor_id=c.approver_id AND r.source_digest=x.source_digest AND r.pdf_sha256=a.pdf_sha256 AND r.bytes=a.bytes
 JOIN schoolnet_private.school_bulletin_v2_pilot_visas v ON v.artifact_id=a.id AND v.r25_scope_id=s.id AND v.actor_id=c.approver_id AND v.case_version=c.row_version AND v.pdf_sha256=a.pdf_sha256
 JOIN storage.objects o ON o.bucket_id=a.bucket_id AND o.name=a.object_path
 JOIN storage.buckets k ON k.id=o.bucket_id AND NOT k.public
 WHERE x.id=c.snapshot_id AND x.school_id=c.school_id AND x.r25_scope_id=s.id AND x.document_revision=c.document_revision AND x.school_year_id=c.school_year_id AND x.class_id=c.class_id AND x.period_id=c.period_id AND x.student_id=c.student_id
 AND x.source_digest=encode(sha256(convert_to(x.source_projection::text,'UTF8')),'hex')
 AND a.object_path=schoolnet_private.r25_pdf_path(c,x.source_digest,a.pdf_sha256)
 AND a.bytes BETWEEN 500 AND 1048576 AND a.object_fingerprint IS NOT NULL
 AND schoolnet_private.s4g6b_object_fingerprint(a.object_path,a.bytes)=a.object_fingerprint
 FOR SHARE OF x,a,r,v,o,k;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_REV_PUBLICATION_EVIDENCE' USING ERRCODE='42501';END IF;
 RETURN s;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_revision_publication_scope(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION schoolnet_private.r25_revision_binding_fence()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $f$
BEGIN
 IF NEW.document_revision NOT BETWEEN 1 AND 50 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_cases c WHERE c.id=NEW.case_id AND c.school_id=NEW.school_id AND c.document_revision=NEW.document_revision AND c.snapshot_id=NEW.snapshot_id AND c.requester_id=NEW.requester_id AND c.approver_id=NEW.approver_id AND c.row_version=NEW.case_version AND c.state='approved') THEN RAISE EXCEPTION 'R25_BINDING_REVISION_MISMATCH' USING ERRCODE='PT409';END IF;
 IF NEW.document_revision>1 THEN
  PERFORM schoolnet_private.r25_revision_publication_scope(NEW.case_id,NEW.configuration_id);
 END IF;
 RETURN NEW;
END $f$;
CREATE OR REPLACE FUNCTION schoolnet_private.r25_bind_case(p_school uuid,p_case uuid,p_expected_case_version integer,p_expected_config_version integer,p_authorizer uuid,p_publisher uuid,p_reason text)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET lock_timeout='2s' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE;
 cfg schoolnet_private.school_bulletin_publication_config_versions%ROWTYPE;
 am public.schoolnet_school_memberships%ROWTYPE; zm public.schoolnet_school_memberships%ROWTYPE; pm public.schoolnet_school_memberships%ROWTYPE;
 result uuid; why text:=btrim(p_reason);
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_config_scope(p_school,true,true);
 IF p_case IS NULL OR p_expected_case_version IS NULL OR p_expected_case_version<1 OR p_expected_config_version IS NULL OR p_expected_config_version<1
 OR why IS NULL OR char_length(why) NOT BETWEEN 5 AND 500 THEN RAISE EXCEPTION 'R25_BINDING_INVALID' USING ERRCODE='22023';END IF;
 SELECT * INTO cfg FROM schoolnet_private.school_bulletin_publication_config_versions WHERE school_id=p_school ORDER BY version DESC LIMIT 1;
 IF NOT FOUND OR cfg.version IS DISTINCT FROM p_expected_config_version THEN RAISE EXCEPTION 'R25_BINDING_CONFIG' USING ERRCODE='PT409';END IF;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case AND school_id=p_school FOR UPDATE;
 IF NOT FOUND OR c.state IS DISTINCT FROM 'approved' OR c.row_version IS DISTINCT FROM p_expected_case_version OR c.document_revision<1
 THEN RAISE EXCEPTION 'R25_BINDING_CASE' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_revision_publication_scope(c.id,cfg.id);
 PERFORM schoolnet_private.r25_binding_no_legacy(c.id);
 IF NOT schoolnet_private.r25_actor_matrix(cfg.mode,c.requester_id,c.approver_id,p_authorizer,p_publisher)
 THEN RAISE EXCEPTION 'R25_BINDING_SEPARATION' USING ERRCODE='42501';END IF;
 IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events e WHERE e.school_id=c.school_id AND e.case_id=c.id AND e.actor_id=c.approver_id AND e.action='approval_granted' AND e.to_version=c.row_version)
 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_snapshots s WHERE s.school_id=c.school_id AND s.id=c.snapshot_id AND s.document_revision=c.document_revision AND s.school_year_id=c.school_year_id AND s.class_id=c.class_id AND s.period_id=c.period_id AND s.student_id=c.student_id)
 THEN RAISE EXCEPTION 'R25_BINDING_APPROVAL' USING ERRCODE='42501';END IF;
 am:=schoolnet_private.r25_membership(c.school_id,c.approver_id,NULL,NULL);
 zm:=schoolnet_private.r25_membership(c.school_id,p_authorizer,NULL,NULL);
 pm:=schoolnet_private.r25_membership(c.school_id,p_publisher,NULL,NULL);
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_bindings b WHERE b.case_id=c.id AND b.document_revision=c.document_revision)
 THEN RAISE EXCEPTION 'R25_BINDING_EXISTS' USING ERRCODE='PT409';END IF;
 INSERT INTO schoolnet_private.school_bulletin_publication_bindings(school_id,case_id,configuration_id,document_revision,case_version,snapshot_id,requester_id,approver_id,authorizer_id,publisher_id,approver_membership_id,approver_assigned_at,authorizer_membership_id,authorizer_assigned_at,publisher_membership_id,publisher_assigned_at,created_by,decision_reference)
 VALUES(c.school_id,c.id,cfg.id,c.document_revision,c.row_version,c.snapshot_id,c.requester_id,c.approver_id,p_authorizer,p_publisher,am.id,am.assigned_at,zm.id,zm.assigned_at,pm.id,pm.assigned_at,auth.uid(),why) RETURNING id INTO result;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN result;
END $f$;

CREATE OR REPLACE FUNCTION schoolnet_private.r25_require_binding_actor(p_school uuid,p_case uuid,p_binding uuid,p_action text)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET lock_timeout='2s' AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE;
 c schoolnet_private.school_bulletin_v2_cases%ROWTYPE;
 cfg schoolnet_private.school_bulletin_publication_config_versions%ROWTYPE;
 expected uuid; role_name text;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 role_name:=schoolnet_private.r25_config_scope(p_school,false,true);
 IF role_name IS DISTINCT FROM 'school_admin' THEN RAISE EXCEPTION 'R25_BINDING_ACTOR' USING ERRCODE='42501';END IF;
 SELECT * INTO b FROM schoolnet_private.school_bulletin_publication_bindings x WHERE x.id=p_binding AND x.school_id=p_school AND x.case_id=p_case;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_BINDING_ACTOR' USING ERRCODE='42501';END IF;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases x WHERE x.id=b.case_id AND x.school_id=b.school_id FOR UPDATE;
 IF NOT FOUND OR c.state IS DISTINCT FROM 'approved' OR c.row_version IS DISTINCT FROM b.case_version
 OR c.document_revision IS DISTINCT FROM b.document_revision OR c.snapshot_id IS DISTINCT FROM b.snapshot_id
 OR c.approver_id IS DISTINCT FROM b.approver_id OR c.requester_id IS DISTINCT FROM b.requester_id
 THEN RAISE EXCEPTION 'R25_BINDING_STALE' USING ERRCODE='PT409';END IF;
 SELECT * INTO cfg FROM schoolnet_private.school_bulletin_publication_config_versions x WHERE x.id=b.configuration_id AND x.school_id=b.school_id;
 IF NOT FOUND OR NOT schoolnet_private.r25_actor_matrix(cfg.mode,b.requester_id,b.approver_id,b.authorizer_id,b.publisher_id)
 THEN RAISE EXCEPTION 'R25_BINDING_SEPARATION' USING ERRCODE='42501';END IF;
 expected:=CASE p_action WHEN 'authorize' THEN b.authorizer_id WHEN 'cancel' THEN b.authorizer_id WHEN 'request' THEN b.publisher_id WHEN 'finalize' THEN b.approver_id WHEN 'withdraw' THEN b.publisher_id ELSE NULL END;
 IF expected IS NULL OR expected IS DISTINCT FROM auth.uid() THEN RAISE EXCEPTION 'R25_BINDING_ACTOR' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.r25_membership(b.school_id,b.approver_id,b.approver_membership_id,b.approver_assigned_at);
 PERFORM schoolnet_private.r25_membership(b.school_id,b.authorizer_id,b.authorizer_membership_id,b.authorizer_assigned_at);
 PERFORM schoolnet_private.r25_membership(b.school_id,b.publisher_id,b.publisher_membership_id,b.publisher_assigned_at);
 PERFORM schoolnet_private.r25_revision_publication_scope(c.id,b.configuration_id);
 PERFORM schoolnet_private.r25_binding_no_legacy(c.id);
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN b.id;
END $f$;

CREATE OR REPLACE FUNCTION schoolnet_private.r25_open_publication_window(p_school uuid,p_binding uuid,p_days integer,p_reason text)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET lock_timeout='2s' AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; stamped timestamptz; s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_config_scope(p_school,true,true);
 IF p_days IS NULL OR p_days NOT BETWEEN 1 AND 7 OR p_reason IS NULL OR char_length(btrim(p_reason)) NOT BETWEEN 5 AND 500
 THEN RAISE EXCEPTION 'R25_WINDOW_INVALID' USING ERRCODE='22023';END IF;
 SELECT * INTO b FROM schoolnet_private.school_bulletin_publication_bindings WHERE id=p_binding AND school_id=p_school;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_WINDOW_DENIED' USING ERRCODE='42501';END IF;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=b.case_id AND school_id=b.school_id FOR UPDATE;
 IF NOT FOUND OR c.state IS DISTINCT FROM 'approved' OR c.row_version IS DISTINCT FROM b.case_version OR c.document_revision IS DISTINCT FROM b.document_revision OR c.snapshot_id IS DISTINCT FROM b.snapshot_id OR c.requester_id IS DISTINCT FROM b.requester_id OR c.approver_id IS DISTINCT FROM b.approver_id THEN RAISE EXCEPTION 'R25_BINDING_STALE' USING ERRCODE='PT409';END IF;
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_pending_events WHERE binding_id=b.id AND action='abandon')
 OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_windows WHERE binding_id=b.id)
 THEN RAISE EXCEPTION 'R25_WINDOW_CLOSED_OR_EXISTS' USING ERRCODE='PT409';END IF;
 s:=schoolnet_private.r25_revision_publication_scope(c.id,b.configuration_id);
 PERFORM schoolnet_private.r25_binding_no_legacy(c.id);
 PERFORM schoolnet_private.r25_membership(b.school_id,b.approver_id,b.approver_membership_id,b.approver_assigned_at);
 PERFORM schoolnet_private.r25_membership(b.school_id,b.authorizer_id,b.authorizer_membership_id,b.authorizer_assigned_at);
 PERFORM schoolnet_private.r25_membership(b.school_id,b.publisher_id,b.publisher_membership_id,b.publisher_assigned_at);
 stamped:=clock_timestamp();
 INSERT INTO schoolnet_private.school_bulletin_publication_windows VALUES(b.id,auth.uid(),stamped,least(stamped+make_interval(days=>p_days),s.valid_until),btrim(p_reason));
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN b.id;
END $f$;

CREATE OR REPLACE FUNCTION schoolnet_private.r25_pending_evidence(p_binding uuid,p_sha text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; a schoolnet_private.school_bulletin_v2_pdf_artifacts%ROWTYPE; v schoolnet_private.school_bulletin_v2_pilot_visas%ROWTYPE; ps schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE;
BEGIN
 SELECT * INTO STRICT b FROM schoolnet_private.school_bulletin_publication_bindings WHERE id=p_binding;
 ps:=schoolnet_private.r25_revision_publication_scope(b.case_id,b.configuration_id);
 IF p_sha IS NULL OR p_sha !~ '^[0-9a-f]{64}$' THEN RAISE EXCEPTION 'R25_EVIDENCE_DENIED' USING ERRCODE='42501';END IF;
 SELECT f.* INTO STRICT a FROM schoolnet_private.school_bulletin_v2_pdf_artifacts f JOIN schoolnet_private.school_bulletin_v2_snapshots s ON s.id=b.snapshot_id AND s.school_id=b.school_id AND s.document_revision=b.document_revision
 WHERE f.r25_scope_id=ps.id AND s.r25_scope_id=ps.id AND f.school_id=b.school_id AND f.case_id=b.case_id AND f.snapshot_id=b.snapshot_id AND f.document_revision=b.document_revision AND f.prepared_case_version=b.case_version AND f.prepared_by=b.approver_id AND f.status='prepared' AND f.bucket_id='schoolnet-v2-pilot-private-pdf' AND f.pdf_sha256=p_sha AND f.bytes BETWEEN 500 AND 1048576 AND f.source_digest=s.source_digest AND s.source_digest=encode(sha256(convert_to(s.source_projection::text,'UTF8')),'hex') FOR SHARE OF f,s;
 SELECT * INTO STRICT v FROM schoolnet_private.school_bulletin_v2_pilot_visas x WHERE x.r25_scope_id=ps.id AND x.artifact_id=a.id AND x.actor_id=b.approver_id AND x.case_version=b.case_version AND x.pdf_sha256=a.pdf_sha256 FOR SHARE;
 PERFORM 1 FROM storage.objects o JOIN storage.buckets k ON k.id=o.bucket_id AND NOT k.public WHERE o.bucket_id=a.bucket_id AND o.name=a.object_path FOR SHARE OF o,k;
 IF NOT FOUND OR a.object_fingerprint IS NULL OR schoolnet_private.s4g6b_object_fingerprint(a.object_path,a.bytes) IS DISTINCT FROM a.object_fingerprint THEN RAISE EXCEPTION 'R25_EVIDENCE_DENIED' USING ERRCODE='42501';END IF;
 RETURN jsonb_build_object('artifactId',a.id,'visaId',v.id,'sha256',a.pdf_sha256,'sourceDigest',a.source_digest,'fingerprint',a.object_fingerprint,'bytes',a.bytes);
EXCEPTION WHEN no_data_found OR too_many_rows THEN RAISE EXCEPTION 'R25_EVIDENCE_DENIED' USING ERRCODE='42501';
END $f$;

CREATE OR REPLACE FUNCTION schoolnet_private.r25_final_request(p_binding uuid,p_request uuid)
RETURNS schoolnet_private.school_bulletin_publication_pending_events LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE;
 p schoolnet_private.school_bulletin_publication_pending_events%ROWTYPE; a schoolnet_private.school_bulletin_publication_pending_events%ROWTYPE; proof jsonb;
BEGIN
 SELECT * INTO STRICT b FROM schoolnet_private.school_bulletin_publication_bindings WHERE id=p_binding;
 SELECT * INTO STRICT c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=b.case_id AND school_id=b.school_id FOR UPDATE;
 IF c.state IS DISTINCT FROM 'approved' OR c.row_version IS DISTINCT FROM b.case_version OR c.document_revision IS DISTINCT FROM b.document_revision OR c.snapshot_id IS DISTINCT FROM b.snapshot_id OR c.requester_id IS DISTINCT FROM b.requester_id OR c.approver_id IS DISTINCT FROM b.approver_id THEN RAISE EXCEPTION 'R25_BINDING_STALE' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_revision_publication_scope(b.case_id,b.configuration_id);
 PERFORM schoolnet_private.r25_binding_no_legacy(b.case_id);
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events WHERE binding_id=b.id) THEN RAISE EXCEPTION 'R25_FINAL_TERMINAL' USING ERRCODE='PT409';END IF;
 SELECT * INTO p FROM schoolnet_private.school_bulletin_publication_pending_events WHERE binding_id=b.id ORDER BY sequence_no DESC LIMIT 1;
 IF NOT FOUND OR p.id IS DISTINCT FROM p_request OR p.action<>'request' OR p.actor_id IS DISTINCT FROM b.publisher_id OR p.expires_at<=clock_timestamp()
 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_windows w WHERE w.binding_id=b.id AND w.valid_from<=clock_timestamp() AND w.valid_until>clock_timestamp()) THEN RAISE EXCEPTION 'R25_FINAL_REQUEST' USING ERRCODE='PT409';END IF;
 SELECT * INTO a FROM schoolnet_private.school_bulletin_publication_pending_events WHERE binding_id=b.id AND id=p.previous_event_id;
 IF NOT FOUND OR a.action<>'authorize' OR a.actor_id IS DISTINCT FROM b.authorizer_id OR a.sequence_no+1<>p.sequence_no OR a.expires_at<=clock_timestamp() OR (a.artifact_id,a.visa_id,a.pdf_sha256,a.source_digest,a.object_fingerprint,a.bytes) IS DISTINCT FROM (p.artifact_id,p.visa_id,p.pdf_sha256,p.source_digest,p.object_fingerprint,p.bytes) THEN RAISE EXCEPTION 'R25_FINAL_REQUEST' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_membership(b.school_id,b.approver_id,b.approver_membership_id,b.approver_assigned_at);
 PERFORM schoolnet_private.r25_membership(b.school_id,b.authorizer_id,b.authorizer_membership_id,b.authorizer_assigned_at);
 PERFORM schoolnet_private.r25_membership(b.school_id,b.publisher_id,b.publisher_membership_id,b.publisher_assigned_at);
 proof:=schoolnet_private.r25_pending_evidence(b.id,p.pdf_sha256);
 IF (p.artifact_id::text,p.visa_id::text,p.pdf_sha256,p.source_digest,p.object_fingerprint,p.bytes) IS DISTINCT FROM (proof->>'artifactId',proof->>'visaId',proof->>'sha256',proof->>'sourceDigest',proof->>'fingerprint',(proof->>'bytes')::integer) THEN RAISE EXCEPTION 'R25_EVIDENCE_CHANGED' USING ERRCODE='PT409';END IF;
 RETURN p;
END $f$;

CREATE OR REPLACE FUNCTION schoolnet_private.r25_live_source_check(p_binding uuid,p_request uuid)
RETURNS void LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; p schoolnet_private.school_bulletin_publication_pending_events%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; live jsonb;
BEGIN
 SELECT * INTO STRICT b FROM schoolnet_private.school_bulletin_publication_bindings WHERE id=p_binding;
 SELECT * INTO STRICT p FROM schoolnet_private.school_bulletin_publication_pending_events WHERE id=p_request AND binding_id=b.id;
 SELECT * INTO STRICT c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=b.case_id AND school_id=b.school_id;
 PERFORM schoolnet_private.r25_revision_publication_scope(c.id,b.configuration_id);
 live:=schoolnet_private.r25_verify_approved_source(c.id);
 IF live->>'caseId' IS DISTINCT FROM c.id::text OR live->>'schoolId' IS DISTINCT FROM c.school_id::text OR live->>'schoolYearId' IS DISTINCT FROM c.school_year_id::text OR live->>'classId' IS DISTINCT FROM c.class_id::text OR live->>'periodId' IS DISTINCT FROM c.period_id::text OR live->>'studentId' IS DISTINCT FROM c.student_id::text OR live->>'snapshotId' IS DISTINCT FROM b.snapshot_id::text OR live->>'documentRevision' IS DISTINCT FROM b.document_revision::text OR live->>'caseState' IS DISTINCT FROM 'approved' OR live->>'sourceDigest' IS DISTINCT FROM p.source_digest OR encode(sha256(convert_to((live->'projection')::text,'UTF8')),'hex') IS DISTINCT FROM p.source_digest THEN RAISE EXCEPTION 'R25_LIVE_SOURCE_CHANGED' USING ERRCODE='PT409';END IF;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_revision_binding_fence(),schoolnet_private.r25_bind_case(uuid,uuid,integer,integer,uuid,uuid,text),schoolnet_private.r25_require_binding_actor(uuid,uuid,uuid,text),schoolnet_private.r25_open_publication_window(uuid,uuid,integer,text),schoolnet_private.r25_pending_evidence(uuid,text),schoolnet_private.r25_final_request(uuid,uuid),schoolnet_private.r25_live_source_check(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
-- G4: outer COMMIT


-- G4 CHECKPOINT 20 / e0b434112f8dd0d0332d5b624ecb83ce8f8aed74 / supabase/proposals/r25f2c3a_post_approval_reopen_CANDIDATE_ONLY.sql
-- R2.5-F.2-C.3-A CANDIDATE ONLY: immutable reopening authorization.
-- Install after the revised PDF service and publication kernel, before any
-- activation. Does NOT permit editing or resubmission yet. No hosted grants.
-- G4: outer BEGIN
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='60s';

CREATE TABLE schoolnet_private.school_bulletin_r25_approval_reopenings(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 school_id uuid NOT NULL,
 scope_id uuid NOT NULL REFERENCES schoolnet_private.school_bulletin_r25_pedagogical_scopes(id),
 case_id uuid NOT NULL,
 document_revision integer NOT NULL CHECK(document_revision BETWEEN 1 AND 49),
 case_version integer NOT NULL CHECK(case_version=3*document_revision),
 snapshot_id uuid NOT NULL,
 source_digest text NOT NULL CHECK(source_digest~'^[0-9a-f]{64}$'),
 actor_id uuid NOT NULL REFERENCES public.profiles(id),
 operation_key uuid NOT NULL,
 binding_id uuid REFERENCES schoolnet_private.school_bulletin_publication_bindings(id),
 abandoned_event_id uuid,
 withdrawn_event_id uuid,
 reason text NOT NULL CHECK(char_length(btrim(reason)) BETWEEN 5 AND 2000 AND reason~'[^[:space:]]'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(case_id,document_revision),
 UNIQUE(case_id,operation_key),
 FOREIGN KEY(school_id,case_id) REFERENCES schoolnet_private.school_bulletin_v2_cases(school_id,id),
 FOREIGN KEY(school_id,snapshot_id) REFERENCES schoolnet_private.school_bulletin_v2_snapshots(school_id,id),
 FOREIGN KEY(binding_id,abandoned_event_id) REFERENCES schoolnet_private.school_bulletin_publication_pending_events(binding_id,id),
 FOREIGN KEY(binding_id,withdrawn_event_id) REFERENCES schoolnet_private.school_bulletin_publication_final_events(binding_id,id),
 CHECK((binding_id IS NULL AND abandoned_event_id IS NULL AND withdrawn_event_id IS NULL)
 OR (binding_id IS NOT NULL AND ((abandoned_event_id IS NOT NULL AND withdrawn_event_id IS NULL) OR (withdrawn_event_id IS NOT NULL AND abandoned_event_id IS NULL))))
);
ALTER TABLE schoolnet_private.school_bulletin_r25_approval_reopenings ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE schoolnet_private.school_bulletin_r25_approval_reopenings FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER r25_approval_reopenings_immutable_rows BEFORE UPDATE OR DELETE ON schoolnet_private.school_bulletin_r25_approval_reopenings FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_config_immutable();
CREATE TRIGGER r25_approval_reopenings_immutable_truncate BEFORE TRUNCATE ON schoolnet_private.school_bulletin_r25_approval_reopenings FOR EACH STATEMENT EXECUTE FUNCTION schoolnet_private.r25_config_immutable();

-- Acquires the existing original-session, school and source locks, then the
-- case row lock. All callers of this guard use the authenticated original JWT.
-- A withdrawn/abandoned circuit is necessary; expiry alone is not enough.
CREATE FUNCTION schoolnet_private.r25_reopen_context(p_school uuid,p_scope uuid,p_case uuid,p_version integer,p_digest text,p_binding uuid,p_abandoned uuid,p_withdrawn uuid)
RETURNS schoolnet_private.school_bulletin_v2_cases
LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE;
 c schoolnet_private.school_bulletin_v2_cases%ROWTYPE;
 b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE;
 f schoolnet_private.school_bulletin_publication_final_events%ROWTYPE;
 p schoolnet_private.school_bulletin_publication_pending_events%ROWTYPE;
BEGIN
 s:=schoolnet_private.r25_ped_api_scope(p_school,p_scope,'approver',false);
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case AND school_id=s.school_id AND r25_scope_id=s.id FOR UPDATE;
 IF NOT FOUND OR c.state<>'approved' OR c.document_revision NOT BETWEEN 1 AND 49 OR c.row_version<>3*c.document_revision OR c.row_version IS DISTINCT FROM p_version OR c.approver_id IS DISTINCT FROM auth.uid() OR c.requester_id IS DISTINCT FROM s.teacher_id THEN RAISE EXCEPTION 'R25_REOPEN_CASE_CHANGED' USING ERRCODE='PT409';END IF;
 PERFORM 1 FROM schoolnet_private.school_bulletin_v2_snapshots x WHERE x.id=c.snapshot_id AND x.school_id=c.school_id AND x.r25_scope_id=s.id AND x.document_revision=c.document_revision AND x.school_year_id=c.school_year_id AND x.class_id=c.class_id AND x.period_id=c.period_id AND x.student_id=c.student_id AND x.source_digest=p_digest AND x.source_digest=encode(sha256(convert_to(x.source_projection::text,'UTF8')),'hex') FOR SHARE;
 IF NOT FOUND OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events e WHERE e.case_id=c.id AND e.r25_scope_id=s.id AND e.action='approval_granted' AND e.actor_id=auth.uid() AND e.from_version=c.row_version-1 AND e.to_version=c.row_version) THEN RAISE EXCEPTION 'R25_REOPEN_SOURCE_CHANGED' USING ERRCODE='PT409';END IF;
 SELECT * INTO b FROM schoolnet_private.school_bulletin_publication_bindings WHERE case_id=c.id AND document_revision=c.document_revision FOR SHARE;
 IF NOT FOUND THEN
  IF p_binding IS NOT NULL OR p_abandoned IS NOT NULL OR p_withdrawn IS NOT NULL THEN RAISE EXCEPTION 'R25_REOPEN_CIRCUIT_CHANGED' USING ERRCODE='PT409';END IF;
 ELSE
  IF b.id IS DISTINCT FROM p_binding OR b.school_id<>c.school_id OR b.snapshot_id<>c.snapshot_id OR b.case_version<>c.row_version OR b.configuration_id<>s.configuration_id OR b.approver_id<>c.approver_id OR b.requester_id<>c.requester_id THEN RAISE EXCEPTION 'R25_REOPEN_CIRCUIT_CHANGED' USING ERRCODE='PT409';END IF;
  SELECT * INTO f FROM schoolnet_private.school_bulletin_publication_final_events WHERE binding_id=b.id ORDER BY CASE action WHEN 'withdrawn' THEN 1 ELSE 0 END DESC LIMIT 1;
  IF f.id IS NOT NULL THEN
   IF f.action<>'withdrawn' THEN RAISE EXCEPTION 'R25_REOPEN_WITHDRAW_REQUIRED' USING ERRCODE='PT409';END IF;
   IF f.id IS DISTINCT FROM p_withdrawn OR p_abandoned IS NOT NULL THEN RAISE EXCEPTION 'R25_REOPEN_CIRCUIT_CHANGED' USING ERRCODE='PT409';END IF;
  ELSE
   SELECT * INTO p FROM schoolnet_private.school_bulletin_publication_pending_events WHERE binding_id=b.id ORDER BY sequence_no DESC LIMIT 1;
   IF NOT FOUND OR p.action<>'abandon' THEN RAISE EXCEPTION 'R25_REOPEN_ABANDON_REQUIRED' USING ERRCODE='PT409';END IF;
   IF p.id IS DISTINCT FROM p_abandoned OR p_withdrawn IS NOT NULL THEN RAISE EXCEPTION 'R25_REOPEN_CIRCUIT_CHANGED' USING ERRCODE='PT409';END IF;
  END IF;
 END IF;
 -- Defense in depth: never reopen while another revision still has live
 -- publication or a nonterminal circuit; the family grant is never copied.
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_bindings x WHERE x.case_id=c.id AND x.document_revision<>c.document_revision
 AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events e WHERE e.binding_id=x.id AND e.action='withdrawn')
 AND (EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events e WHERE e.binding_id=x.id AND e.action='published')
 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_pending_events e WHERE e.binding_id=x.id AND e.action='abandon')))
 THEN RAISE EXCEPTION 'R25_REOPEN_PRIOR_ACTIVE' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_ped_writer_finish(s);
 RETURN c;
END $f$;

CREATE FUNCTION schoolnet_private.r25_reopen_insert_guard()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE;
BEGIN
 c:=schoolnet_private.r25_reopen_context(NEW.school_id,NEW.scope_id,NEW.case_id,NEW.case_version,NEW.source_digest,NEW.binding_id,NEW.abandoned_event_id,NEW.withdrawn_event_id);
 IF NEW.actor_id IS DISTINCT FROM auth.uid() OR NEW.document_revision IS DISTINCT FROM c.document_revision OR NEW.snapshot_id IS DISTINCT FROM c.snapshot_id THEN RAISE EXCEPTION 'R25_REOPEN_PHYSICAL' USING ERRCODE='42501';END IF;
 NEW.reason:=btrim(NEW.reason);
 NEW.created_at:=clock_timestamp();
 RETURN NEW;
END $f$;
CREATE TRIGGER r25_reopen_insert_guard BEFORE INSERT ON schoolnet_private.school_bulletin_r25_approval_reopenings FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_reopen_insert_guard();

CREATE FUNCTION schoolnet_private.r25_api_pedagogical_approval_reopen(p_school uuid,p_scope uuid,p_case uuid,p_version integer,p_digest text,p_binding uuid,p_abandoned uuid,p_withdrawn uuid,p_key uuid,p_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE;
 r schoolnet_private.school_bulletin_r25_approval_reopenings%ROWTYPE;
 why text:=btrim(p_reason); replayed boolean:=false;
BEGIN
 IF p_key IS NULL OR p_digest IS NULL OR p_digest!~'^[0-9a-f]{64}$' OR why IS NULL OR char_length(why) NOT BETWEEN 5 AND 2000 OR why!~'[^[:space:]]' THEN RAISE EXCEPTION 'R25_REOPEN_INVALID' USING ERRCODE='22023';END IF;
 c:=schoolnet_private.r25_reopen_context(p_school,p_scope,p_case,p_version,p_digest,p_binding,p_abandoned,p_withdrawn);
 SELECT * INTO r FROM schoolnet_private.school_bulletin_r25_approval_reopenings WHERE case_id=c.id AND (document_revision=c.document_revision OR operation_key=p_key) ORDER BY document_revision DESC LIMIT 1;
 IF FOUND THEN
  IF r.document_revision<>c.document_revision OR r.case_version<>p_version OR r.operation_key<>p_key OR r.actor_id IS DISTINCT FROM auth.uid() OR r.source_digest<>p_digest OR r.binding_id IS DISTINCT FROM p_binding OR r.abandoned_event_id IS DISTINCT FROM p_abandoned OR r.withdrawn_event_id IS DISTINCT FROM p_withdrawn OR r.reason<>why THEN RAISE EXCEPTION 'R25_REOPEN_KEY_CONFLICT' USING ERRCODE='PT409';END IF;
  replayed:=true;
 ELSE
  INSERT INTO schoolnet_private.school_bulletin_r25_approval_reopenings(school_id,scope_id,case_id,document_revision,case_version,snapshot_id,source_digest,actor_id,operation_key,binding_id,abandoned_event_id,withdrawn_event_id,reason)
  VALUES(c.school_id,c.r25_scope_id,c.id,c.document_revision,c.row_version,c.snapshot_id,p_digest,auth.uid(),p_key,p_binding,p_abandoned,p_withdrawn,why) RETURNING * INTO r;
 END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN jsonb_build_object('scopeId',r.scope_id,'caseId',r.case_id,'documentRevision',r.document_revision,'caseVersion',r.case_version,'authorizationId',r.id,'publicationState',CASE WHEN r.binding_id IS NULL THEN 'unbound' WHEN r.withdrawn_event_id IS NOT NULL THEN 'withdrawn' ELSE 'abandoned' END,'replayed',replayed,'specimenOnly',true);
END $f$;
CREATE FUNCTION public.schoolnet_bulletin_r25_pedagogical_approval_reopen(p_school uuid,p_scope uuid,p_case uuid,p_version integer,p_digest text,p_binding uuid,p_abandoned uuid,p_withdrawn uuid,p_key uuid,p_reason text)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_pedagogical_approval_reopen(p_school,p_scope,p_case,p_version,p_digest,p_binding,p_abandoned,p_withdrawn,p_key,p_reason);
$f$;

-- Freeze the superseded approved revision immediately. The case and snapshot
-- are still approved, with all historical evidence intact. Only a later
-- explicitly qualified revision writer may consume this authorization.
CREATE FUNCTION schoolnet_private.r25_assert_approval_not_reopened(p_case uuid,p_revision integer)
RETURNS void LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_r25_approval_reopenings WHERE case_id=p_case AND document_revision=p_revision)
 THEN RAISE EXCEPTION 'R25_APPROVAL_REOPENED' USING ERRCODE='PT409';END IF;
END $f$;

CREATE OR REPLACE FUNCTION schoolnet_private.r25_scope_for_case(p_case uuid,p_config uuid)
RETURNS schoolnet_private.school_bulletin_r25_pedagogical_scopes LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE;
BEGIN
 PERFORM schoolnet_private.s4g6b25_lock_sources();
 LOCK TABLE schoolnet_private.school_bulletin_r25_pedagogical_scopes,schoolnet_private.school_bulletin_publication_config_versions,schoolnet_private.school_bulletin_r25_scope_closures IN SHARE MODE NOWAIT;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case FOR SHARE;
 IF NOT FOUND OR c.r25_scope_id IS NULL OR c.state IS DISTINCT FROM 'approved' THEN RAISE EXCEPTION 'R25_PUBLICATION_SCOPE' USING ERRCODE='42501';END IF;
 IF c.document_revision<>1 THEN RAISE EXCEPTION 'R25_REVISED_PUBLICATION_DISABLED' USING ERRCODE='PT409';END IF;
 SELECT * INTO s FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes WHERE id=c.r25_scope_id AND school_id=c.school_id AND school_year_id=c.school_year_id AND class_id=c.class_id AND period_id=c.period_id AND student_id=c.student_id AND teacher_id=c.requester_id AND approver_id=c.approver_id AND configuration_id=p_config;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_PUBLICATION_SCOPE' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM auth.users WHERE id IN(s.teacher_id,s.approver_id) ORDER BY id FOR SHARE;
 IF NOT schoolnet_private.r25_ped_valid(s) OR s.valid_until<=clock_timestamp()
 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_snapshots x WHERE x.id=c.snapshot_id AND x.r25_scope_id=s.id AND x.document_revision=c.document_revision)
 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events e WHERE e.case_id=c.id AND e.r25_scope_id=s.id AND e.actor_id=s.approver_id AND e.action='approval_granted' AND e.to_version=c.row_version)
 THEN RAISE EXCEPTION 'R25_PUBLICATION_SCOPE' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.r25_assert_approval_not_reopened(c.id,c.document_revision);
 RETURN s;
END $f$;

CREATE OR REPLACE FUNCTION schoolnet_private.r25_pdf_scope_for_case(p_case uuid,p_config uuid)
RETURNS schoolnet_private.school_bulletin_r25_pedagogical_scopes LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE;
BEGIN
 PERFORM schoolnet_private.s4g6b25_lock_sources();
 LOCK TABLE schoolnet_private.school_bulletin_r25_pedagogical_scopes,schoolnet_private.school_bulletin_publication_config_versions,schoolnet_private.school_bulletin_r25_scope_closures IN SHARE MODE NOWAIT;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case FOR SHARE;
 IF NOT FOUND OR c.r25_scope_id IS NULL OR c.state IS DISTINCT FROM 'approved' THEN RAISE EXCEPTION 'R25_PUBLICATION_SCOPE' USING ERRCODE='42501';END IF;
 IF c.document_revision NOT BETWEEN 1 AND 50 OR c.row_version<>3*c.document_revision THEN RAISE EXCEPTION 'R25_PDF_VERSION' USING ERRCODE='PT409';END IF;
 SELECT * INTO s FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes WHERE id=c.r25_scope_id AND school_id=c.school_id AND school_year_id=c.school_year_id AND class_id=c.class_id AND period_id=c.period_id AND student_id=c.student_id AND teacher_id=c.requester_id AND approver_id=c.approver_id AND configuration_id=p_config;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_PUBLICATION_SCOPE' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM auth.users WHERE id IN(s.teacher_id,s.approver_id) ORDER BY id FOR SHARE;
 IF NOT schoolnet_private.r25_ped_valid(s) OR s.valid_until<=clock_timestamp()
 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_snapshots x WHERE x.id=c.snapshot_id AND x.r25_scope_id=s.id AND x.document_revision=c.document_revision)
 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events e WHERE e.case_id=c.id AND e.r25_scope_id=s.id AND e.actor_id=s.approver_id AND e.action='approval_granted' AND e.from_version=c.row_version-1 AND e.to_version=c.row_version)
 THEN RAISE EXCEPTION 'R25_PUBLICATION_SCOPE' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.r25_assert_approval_not_reopened(c.id,c.document_revision);
 RETURN s;
END $f$;

CREATE OR REPLACE FUNCTION schoolnet_private.r25_revision_binding_fence()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $f$
BEGIN
 PERFORM 1 FROM schoolnet_private.school_bulletin_v2_cases WHERE id=NEW.case_id AND school_id=NEW.school_id FOR SHARE;
 PERFORM schoolnet_private.r25_assert_approval_not_reopened(NEW.case_id,NEW.document_revision);
 IF NEW.document_revision NOT BETWEEN 1 AND 50 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_cases c WHERE c.id=NEW.case_id AND c.school_id=NEW.school_id AND c.document_revision=NEW.document_revision AND c.snapshot_id=NEW.snapshot_id AND c.requester_id=NEW.requester_id AND c.approver_id=NEW.approver_id AND c.row_version=NEW.case_version AND c.state='approved') THEN RAISE EXCEPTION 'R25_BINDING_REVISION_MISMATCH' USING ERRCODE='PT409';END IF;
 IF NEW.document_revision>1 THEN
  PERFORM schoolnet_private.r25_revision_publication_scope(NEW.case_id,NEW.configuration_id);
 END IF;
 RETURN NEW;
END $f$;

REVOKE ALL ON FUNCTION schoolnet_private.r25_reopen_context(uuid,uuid,uuid,integer,text,uuid,uuid,uuid),schoolnet_private.r25_reopen_insert_guard(),schoolnet_private.r25_api_pedagogical_approval_reopen(uuid,uuid,uuid,integer,text,uuid,uuid,uuid,uuid,text),public.schoolnet_bulletin_r25_pedagogical_approval_reopen(uuid,uuid,uuid,integer,text,uuid,uuid,uuid,uuid,text),schoolnet_private.r25_assert_approval_not_reopened(uuid,integer),schoolnet_private.r25_scope_for_case(uuid,uuid),schoolnet_private.r25_pdf_scope_for_case(uuid,uuid),schoolnet_private.r25_revision_binding_fence() FROM PUBLIC,anon,authenticated,service_role;
-- G4: outer COMMIT


-- G4 CHECKPOINT 21 / 71a705d3f0b18fba80b06fc296a14eaf779c1732 / supabase/proposals/r25f2c3b_post_approval_resubmit_CANDIDATE_ONLY.sql
-- R2.5-F.2-C.3-B CANDIDATE ONLY: consume a previously recorded reopening.
-- Install after F2C3A and F2C2B. Frontend contract extension is F2C3C.
-- No hosted migration, grants or activation.
-- G4: outer BEGIN
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='60s';

-- Exact immutable proof. Does not depend on the current caller's identity:
-- it is used both before resubmission and while checking historical events.
-- All actual writers separately require the nominated user's live session.
CREATE FUNCTION schoolnet_private.r25_reopening_proof(p_case uuid,p_scope uuid,p_revision integer,p_version integer,p_snapshot uuid,p_approver uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT coalesce(EXISTS(
  SELECT 1 FROM schoolnet_private.school_bulletin_r25_approval_reopenings r
  JOIN schoolnet_private.school_bulletin_v2_snapshots x ON x.id=r.snapshot_id AND x.r25_scope_id=r.scope_id AND x.school_id=r.school_id AND x.document_revision=r.document_revision AND x.source_digest=r.source_digest
  JOIN schoolnet_private.school_bulletin_v2_events a ON a.case_id=r.case_id AND a.r25_scope_id=r.scope_id AND a.school_id=r.school_id AND a.actor_id=r.actor_id AND a.action='approval_granted' AND a.from_state='submitted' AND a.to_state='approved' AND a.from_version=r.case_version-1 AND a.to_version=r.case_version
  WHERE r.case_id=p_case AND r.scope_id=p_scope AND r.document_revision=p_revision AND r.case_version=p_version AND r.snapshot_id=p_snapshot AND r.actor_id=p_approver
  AND x.source_digest=encode(sha256(convert_to(x.source_projection::text,'UTF8')),'hex')
  AND ((r.binding_id IS NULL AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_bindings b WHERE b.case_id=r.case_id AND b.document_revision=r.document_revision))
   OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_bindings b WHERE b.id=r.binding_id AND b.case_id=r.case_id AND b.school_id=r.school_id AND b.document_revision=r.document_revision AND b.case_version=r.case_version AND b.snapshot_id=r.snapshot_id AND b.approver_id=r.actor_id
    AND ((r.withdrawn_event_id IS NOT NULL AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events f JOIN schoolnet_private.school_bulletin_publication_final_events pub ON pub.binding_id=f.binding_id AND pub.id=f.previous_event_id AND pub.action='published' WHERE f.binding_id=b.id AND f.id=r.withdrawn_event_id AND f.action='withdrawn' AND f.request_id=pub.request_id))
    OR (r.abandoned_event_id IS NOT NULL AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_pending_events p WHERE p.binding_id=b.id AND p.id=r.abandoned_event_id AND p.action='abandon' AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_pending_events later WHERE later.binding_id=b.id AND later.sequence_no>p.sequence_no)) AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events f WHERE f.binding_id=b.id)))))
 ),false)
$f$;

CREATE FUNCTION schoolnet_private.r25_revision_editable(c schoolnet_private.school_bulletin_v2_cases)
RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT coalesce(c.r25_scope_id IS NOT NULL AND c.document_revision BETWEEN 1 AND 49 AND c.row_version=3*c.document_revision
 AND (c.state IN ('correction_requested','refused') OR (c.state='approved' AND c.approver_id IS NOT NULL
 AND schoolnet_private.r25_reopening_proof(c.id,c.r25_scope_id,c.document_revision,c.row_version,c.snapshot_id,c.approver_id))),false)
$f$;

CREATE OR REPLACE FUNCTION schoolnet_private.r25_ped_writer_scope(p_school uuid,p_period uuid,p_class uuid,p_student uuid,p_role text,p_preparation boolean)
RETURNS schoolnet_private.school_bulletin_r25_pedagogical_scopes LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' OR p_role IS NULL OR p_role NOT IN ('teacher','approver') OR p_preparation IS NULL THEN RAISE EXCEPTION 'R25_PED_WRITE_DENIED' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.s4g6b25_session(true);
 PERFORM 1 FROM public.schoolnet_schools WHERE id=p_school AND status='active' FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_PED_SCOPE_DENIED' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.s4g6b25_lock_sources();
 LOCK TABLE schoolnet_private.school_bulletin_r25_pedagogical_scopes,schoolnet_private.school_bulletin_publication_config_versions,schoolnet_private.school_bulletin_r25_scope_closures IN SHARE MODE NOWAIT;
 SELECT x.* INTO s FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes x WHERE x.school_id=p_school AND x.period_id=p_period AND x.class_id=p_class AND x.student_id=p_student AND auth.uid()=CASE p_role WHEN 'teacher' THEN x.teacher_id ELSE x.approver_id END;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_PED_WRITE_DENIED' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM auth.users WHERE id IN(s.teacher_id,s.approver_id) ORDER BY id FOR SHARE;
 IF NOT schoolnet_private.r25_ped_valid(s) OR s.valid_until<=clock_timestamp() THEN RAISE EXCEPTION 'R25_PED_SCOPE_DENIED' USING ERRCODE='42501';END IF;
 IF p_preparation AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_cases c WHERE c.r25_scope_id=s.id AND NOT schoolnet_private.r25_revision_editable(c)) THEN RAISE EXCEPTION 'R25_PED_CASE_ALREADY_SUBMITTED' USING ERRCODE='PT409';END IF;
 RETURN s;
END $f$;

CREATE OR REPLACE FUNCTION schoolnet_private.r25_ped_physical_guard()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; j jsonb:=to_jsonb(NEW); c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; a schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE; prior_scope uuid; prior_seq integer; expected uuid; previous_snapshot schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE;
BEGIN
 IF TG_OP='UPDATE' AND NEW.r25_scope_id IS DISTINCT FROM OLD.r25_scope_id THEN RAISE EXCEPTION 'R25_PED_MARKER_IMMUTABLE' USING ERRCODE='42501';END IF;
 IF NEW.r25_scope_id IS NULL THEN RETURN NEW;END IF;
 SELECT * INTO s FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes WHERE id=NEW.r25_scope_id FOR SHARE;
 IF NOT FOUND OR NEW.school_id IS DISTINCT FROM s.school_id OR NOT schoolnet_private.r25_ped_valid(s) OR s.valid_until<=clock_timestamp() THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_SCOPE' USING ERRCODE='42501';END IF;
 IF j ? 'school_year_id' AND j->>'school_year_id' IS DISTINCT FROM s.school_year_id::text
 OR j ? 'class_id' AND j->>'class_id' IS DISTINCT FROM s.class_id::text
 OR j ? 'period_id' AND j->>'period_id' IS DISTINCT FROM s.period_id::text
 OR j ? 'student_id' AND j->>'student_id' IS DISTINCT FROM s.student_id::text THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_SCOPE' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 -- Marked preparation events must also obey the current case state at
 -- the physical write boundary, not only the public API.
 IF TG_TABLE_NAME IN ('school_bulletin_v2_subject_visa_events','school_bulletin_v2_council_events','school_student_identity_events') THEN
  SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE r25_scope_id=s.id FOR UPDATE;
  IF FOUND AND NOT schoolnet_private.r25_revision_editable(c) THEN RAISE EXCEPTION 'R25_PED_CASE_ALREADY_SUBMITTED' USING ERRCODE='PT409';END IF;
 END IF;
 CASE TG_TABLE_NAME
 WHEN 'school_bulletin_v2_policy_versions' THEN
  IF auth.uid() IS DISTINCT FROM s.created_by OR public.get_my_role()::text IS DISTINCT FROM 'admin' OR NEW.status<>'approved' OR NEW.approved_at IS NULL THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_ACTOR' USING ERRCODE='42501';END IF;
 WHEN 'school_bulletin_v2_subject_visa_events' THEN
  IF NEW.teacher_id IS DISTINCT FROM s.teacher_id OR auth.uid() IS DISTINCT FROM s.teacher_id OR NOT (NEW.subject_id=ANY(s.subject_ids)) THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_ACTOR' USING ERRCODE='42501';END IF;
  IF NEW.previous_id IS NOT NULL THEN SELECT r25_scope_id,sequence_no INTO prior_scope,prior_seq FROM schoolnet_private.school_bulletin_v2_subject_visa_events WHERE id=NEW.previous_id AND subject_id=NEW.subject_id; IF NOT FOUND OR prior_scope IS DISTINCT FROM s.id OR prior_seq+1<>NEW.sequence_no THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_CHAIN' USING ERRCODE='42501';END IF;END IF;
 WHEN 'school_bulletin_v2_council_events' THEN
  expected:=CASE WHEN NEW.action='proposed' THEN s.teacher_id ELSE s.approver_id END;
  IF NEW.principal_mandate_id IS DISTINCT FROM s.principal_id OR NEW.actor_id IS DISTINCT FROM expected OR auth.uid() IS DISTINCT FROM expected THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_ACTOR' USING ERRCODE='42501';END IF;
  IF NEW.previous_id IS NOT NULL THEN SELECT r25_scope_id,sequence_no INTO prior_scope,prior_seq FROM schoolnet_private.school_bulletin_v2_council_events WHERE id=NEW.previous_id; IF NOT FOUND OR prior_scope IS DISTINCT FROM s.id OR prior_seq+1<>NEW.sequence_no THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_CHAIN' USING ERRCODE='42501';END IF;END IF;
 WHEN 'school_student_identity_events' THEN
  IF NEW.actor_id IS DISTINCT FROM s.approver_id OR auth.uid() IS DISTINCT FROM s.approver_id THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_ACTOR' USING ERRCODE='42501';END IF;
  IF NEW.previous_id IS NOT NULL THEN SELECT r25_scope_id,sequence_no INTO prior_scope,prior_seq FROM schoolnet_private.school_student_identity_events WHERE id=NEW.previous_id; IF NOT FOUND OR prior_scope IS DISTINCT FROM s.id OR prior_seq+1<>NEW.sequence_no THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_CHAIN' USING ERRCODE='42501';END IF;END IF;
 WHEN 'school_bulletin_v2_snapshots' THEN
  IF auth.uid() IS DISTINCT FROM s.teacher_id OR NEW.document_revision NOT BETWEEN 1 AND 50 OR NEW.source_projection->>'principalMandateId' IS DISTINCT FROM s.principal_id::text OR NEW.source_projection->'professional'->>'format' IS DISTINCT FROM 'SCHOOLNET_PROFESSIONAL_A4_V1' OR NEW.source_digest IS DISTINCT FROM encode(sha256(convert_to(NEW.source_projection::text,'UTF8')),'hex') OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_policy_versions WHERE id=NEW.policy_id AND r25_scope_id=s.id AND status='approved') THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_SNAPSHOT' USING ERRCODE='42501';END IF;
  IF NEW.document_revision>1 THEN
   SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE r25_scope_id=s.id FOR UPDATE;
   IF NOT FOUND OR NOT schoolnet_private.r25_revision_editable(c) OR NEW.document_revision<>c.document_revision+1 THEN RAISE EXCEPTION 'R25_REV_SNAPSHOT_ORDER' USING ERRCODE='42501';END IF;
   SELECT * INTO previous_snapshot FROM schoolnet_private.school_bulletin_v2_snapshots WHERE id=c.snapshot_id AND r25_scope_id=s.id;
   IF NOT FOUND OR NEW.policy_id IS DISTINCT FROM previous_snapshot.policy_id OR NEW.source_digest IS NOT DISTINCT FROM previous_snapshot.source_digest THEN RAISE EXCEPTION 'R25_REV_SNAPSHOT_ORDER' USING ERRCODE='42501';END IF;
  END IF;
 WHEN 'school_bulletin_v2_cases' THEN
  SELECT * INTO a FROM schoolnet_private.school_bulletin_v2_snapshots WHERE id=NEW.snapshot_id AND r25_scope_id=s.id;
  IF NOT FOUND OR NEW.requester_id IS DISTINCT FROM s.teacher_id OR NEW.document_revision IS DISTINCT FROM a.document_revision OR NEW.publication_authorizer_id IS NOT NULL THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_CASE' USING ERRCODE='42501';END IF;
  IF TG_OP='INSERT' THEN
   IF auth.uid() IS DISTINCT FROM s.teacher_id OR NEW.state<>'submitted' OR NEW.row_version<>2 OR NEW.document_revision<>1 OR NEW.approver_id IS NOT NULL THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_CASE' USING ERRCODE='42501';END IF;
  ELSE
   IF OLD.state='submitted' AND NEW.state IN ('correction_requested','refused') THEN
    IF auth.uid() IS DISTINCT FROM s.approver_id OR OLD.approver_id IS NOT NULL OR NEW.approver_id IS NOT NULL OR NEW.row_version<>OLD.row_version+1 OR (to_jsonb(NEW)-ARRAY['state','row_version','updated_at']) IS DISTINCT FROM (to_jsonb(OLD)-ARRAY['state','row_version','updated_at'])
    OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=OLD.id AND r25_scope_id=s.id AND action='review_submitted' AND to_version=OLD.row_version)
    THEN RAISE EXCEPTION 'R25_REV_DECISION_TRANSITION' USING ERRCODE='42501';END IF;
   ELSIF OLD.state='approved' AND NEW.state='submitted' THEN
    IF auth.uid() IS DISTINCT FROM s.teacher_id OR OLD.approver_id IS DISTINCT FROM s.approver_id OR NEW.approver_id IS NOT NULL OR NEW.row_version<>OLD.row_version+2 OR NEW.document_revision<>OLD.document_revision+1 OR NEW.snapshot_id=OLD.snapshot_id OR NOT schoolnet_private.r25_revision_editable(OLD) OR (to_jsonb(NEW)-ARRAY['state','row_version','document_revision','snapshot_id','approver_id','updated_at']) IS DISTINCT FROM (to_jsonb(OLD)-ARRAY['state','row_version','document_revision','snapshot_id','approver_id','updated_at']) THEN RAISE EXCEPTION 'R25_REOPEN_RESUBMIT_TRANSITION' USING ERRCODE='42501';END IF;
   ELSIF OLD.state IN ('correction_requested','refused') AND NEW.state='submitted' THEN
    IF auth.uid() IS DISTINCT FROM s.teacher_id OR NEW.approver_id IS NOT NULL OR NEW.row_version<>OLD.row_version+2 OR NEW.document_revision<>OLD.document_revision+1 OR NEW.snapshot_id=OLD.snapshot_id OR (to_jsonb(NEW)-ARRAY['state','row_version','document_revision','snapshot_id','updated_at']) IS DISTINCT FROM (to_jsonb(OLD)-ARRAY['state','row_version','document_revision','snapshot_id','updated_at'])
    OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=OLD.id AND r25_scope_id=s.id AND action IN ('correction_requested','approval_refused') AND to_version=OLD.row_version)
    THEN RAISE EXCEPTION 'R25_REV_RESUBMIT_TRANSITION' USING ERRCODE='42501';END IF;
   ELSE
    -- Approval concerns only the exact currently submitted revision and its causal event.
    IF auth.uid() IS DISTINCT FROM s.approver_id OR OLD.state<>'submitted' OR OLD.row_version<2 OR NEW.state<>'approved' OR NEW.row_version<>OLD.row_version+1 OR NEW.approver_id IS DISTINCT FROM s.approver_id OR (to_jsonb(NEW)-ARRAY['state','row_version','approver_id','updated_at']) IS DISTINCT FROM (to_jsonb(OLD)-ARRAY['state','row_version','approver_id','updated_at']) OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=OLD.id AND r25_scope_id=s.id AND action='review_submitted' AND actor_id=s.teacher_id AND to_version=OLD.row_version) THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_CASE' USING ERRCODE='42501';END IF;
   END IF;
  END IF;
 WHEN 'school_bulletin_v2_events' THEN
  SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=NEW.case_id AND r25_scope_id=s.id;
  IF NOT FOUND THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_CASE' USING ERRCODE='42501';END IF;
  expected:=CASE WHEN NEW.action IN ('approval_granted','correction_requested','approval_refused') THEN s.approver_id ELSE s.teacher_id END;
  IF NEW.actor_id IS DISTINCT FROM expected OR auth.uid() IS DISTINCT FROM expected OR (CASE WHEN NEW.action IN ('correction_requested','approval_refused') THEN NEW.reason IS NULL OR char_length(btrim(NEW.reason)) NOT BETWEEN 5 AND 2000 ELSE NEW.reason IS NOT NULL END) OR NOT (
   (NEW.action='case_opened' AND c.state='submitted' AND NEW.from_state='none' AND NEW.to_state='draft' AND NEW.from_version=0 AND NEW.to_version=1)
   OR (NEW.action='review_submitted' AND c.state='submitted' AND NEW.from_state='draft' AND NEW.to_state='submitted' AND NEW.from_version=1 AND NEW.to_version=2 AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND r25_scope_id=s.id AND action='case_opened' AND to_version=1))
   OR (NEW.action='approval_granted' AND c.state='approved' AND NEW.from_state='submitted' AND NEW.to_state='approved' AND NEW.to_version=c.row_version AND NEW.from_version+1=NEW.to_version AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND r25_scope_id=s.id AND action='review_submitted' AND actor_id=s.teacher_id AND to_version=NEW.from_version))
   OR (NEW.action IN ('correction_requested','approval_refused') AND c.state=CASE NEW.action WHEN 'correction_requested' THEN 'correction_requested' ELSE 'refused' END AND NEW.from_state='submitted' AND NEW.to_state=c.state AND NEW.to_version=c.row_version AND NEW.from_version+1=NEW.to_version AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND r25_scope_id=s.id AND action='review_submitted' AND to_version=NEW.from_version))
   OR (NEW.action='revision_started' AND c.state='submitted' AND c.document_revision>1 AND NEW.from_state IN ('correction_requested','refused') AND NEW.to_state='draft' AND NEW.to_version=c.row_version-1 AND NEW.from_version+1=NEW.to_version AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND r25_scope_id=s.id AND action IN ('correction_requested','approval_refused') AND to_state=NEW.from_state AND to_version=NEW.from_version))
   OR (NEW.action='revision_started' AND c.state='submitted' AND c.document_revision>1 AND NEW.from_state='approved' AND NEW.to_state='draft' AND NEW.to_version=c.row_version-1 AND NEW.from_version+1=NEW.to_version AND EXISTS(
    SELECT 1 FROM schoolnet_private.school_bulletin_v2_snapshots x WHERE x.r25_scope_id=s.id AND x.document_revision=c.document_revision-1
    AND schoolnet_private.r25_reopening_proof(c.id,s.id,c.document_revision-1,NEW.from_version,x.id,s.approver_id)))
   OR (NEW.action='review_submitted' AND c.state='submitted' AND c.document_revision>1 AND NEW.from_state='draft' AND NEW.to_state='submitted' AND NEW.to_version=c.row_version AND NEW.from_version+1=NEW.to_version AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND r25_scope_id=s.id AND action='revision_started' AND to_version=NEW.from_version))
  ) THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_ACTOR' USING ERRCODE='42501';END IF;
 ELSE RAISE EXCEPTION 'R25_PED_PHYSICAL_SCOPE' USING ERRCODE='42501';
 END CASE;
 RETURN NEW;
END $f$;

CREATE OR REPLACE FUNCTION schoolnet_private.r25_revision_transition_complete()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $f$
BEGIN
 IF NEW.r25_scope_id IS NULL THEN RETURN NULL;END IF;
 IF OLD.state='submitted' AND NEW.state='approved' THEN
  IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events e WHERE e.case_id=NEW.id AND e.r25_scope_id=NEW.r25_scope_id AND e.from_version=OLD.row_version AND e.to_version=NEW.row_version AND e.from_state=OLD.state AND e.to_state=NEW.state AND e.actor_id=NEW.approver_id AND e.action='approval_granted' AND e.reason IS NULL) THEN RAISE EXCEPTION 'R25_REV_EVENT_REQUIRED' USING ERRCODE='42501';END IF;
 ELSIF OLD.state='submitted' AND NEW.state IN ('correction_requested','refused') THEN
  IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events e WHERE e.case_id=NEW.id AND e.r25_scope_id=NEW.r25_scope_id AND e.from_version=OLD.row_version AND e.to_version=NEW.row_version AND e.from_state=OLD.state AND e.to_state=NEW.state AND e.action=CASE NEW.state WHEN 'refused' THEN 'approval_refused' ELSE 'correction_requested' END) THEN RAISE EXCEPTION 'R25_REV_EVENT_REQUIRED' USING ERRCODE='42501';END IF;
 ELSIF OLD.state='approved' AND NEW.state='submitted' THEN
  IF NOT schoolnet_private.r25_revision_editable(OLD) OR NOT EXISTS(
   SELECT 1 FROM schoolnet_private.school_bulletin_v2_events e JOIN schoolnet_private.school_bulletin_v2_events n ON n.case_id=e.case_id AND n.r25_scope_id=e.r25_scope_id AND n.from_version=e.to_version AND n.to_version=NEW.row_version AND n.action='review_submitted' AND n.from_state='draft' AND n.to_state='submitted' AND n.actor_id=NEW.requester_id
   WHERE e.case_id=NEW.id AND e.r25_scope_id=NEW.r25_scope_id AND e.action='revision_started' AND e.from_state='approved' AND e.to_state='draft' AND e.actor_id=NEW.requester_id AND e.from_version=OLD.row_version AND e.to_version=OLD.row_version+1)
  THEN RAISE EXCEPTION 'R25_REV_EVENT_REQUIRED' USING ERRCODE='42501';END IF;
 ELSIF OLD.state IN ('correction_requested','refused') AND NEW.state='submitted' THEN
  IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events e JOIN schoolnet_private.school_bulletin_v2_events n ON n.case_id=e.case_id AND n.r25_scope_id=e.r25_scope_id AND n.from_version=e.to_version AND n.to_version=NEW.row_version AND n.action='review_submitted' AND n.from_state='draft' AND n.to_state='submitted' WHERE e.case_id=NEW.id AND e.r25_scope_id=NEW.r25_scope_id AND e.action='revision_started' AND e.from_state=OLD.state AND e.to_state='draft' AND e.from_version=OLD.row_version AND e.to_version=OLD.row_version+1) THEN RAISE EXCEPTION 'R25_REV_EVENT_REQUIRED' USING ERRCODE='42501';END IF;
 END IF;
 RETURN NULL;
END $f$;

CREATE OR REPLACE FUNCTION schoolnet_private.r25_api_pedagogical_revision_submit(p_school uuid,p_scope uuid,p_case uuid,p_version integer,p_previous_digest text,p_live_digest text,p_key text,p_ack_unknown boolean)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; old_snap schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE; prior schoolnet_private.school_bulletin_v2_events%ROWTYPE; new_snap uuid; pkg jsonb; k text; stamped timestamptz;
BEGIN
 s:=schoolnet_private.r25_ped_api_scope(p_school,p_scope,'teacher',false);
 IF p_version IS NULL OR p_version<3 OR p_previous_digest IS NULL OR p_previous_digest!~'^[0-9a-f]{64}$' OR p_live_digest IS NULL OR p_live_digest!~'^[0-9a-f]{64}$' OR p_key IS NULL OR char_length(p_key) NOT BETWEEN 8 AND 100 OR p_ack_unknown IS NULL THEN RAISE EXCEPTION 'R25_REV_SUBMIT_INVALID' USING ERRCODE='22023';END IF;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case AND r25_scope_id=s.id AND school_id=s.school_id FOR UPDATE;
 IF NOT FOUND OR c.requester_id IS DISTINCT FROM auth.uid() THEN RAISE EXCEPTION 'R25_REV_DENIED' USING ERRCODE='42501';END IF;
 old_snap:=schoolnet_private.r25_ped_current_snapshot(c);
 k:='r25-revision-submit:'||p_key;
 SELECT * INTO prior FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND idempotency_key=k;
 IF FOUND THEN
  IF c.state<>'submitted' OR c.row_version<>p_version+2 OR prior.action<>'review_submitted' OR prior.actor_id IS DISTINCT FROM auth.uid() OR prior.from_version<>p_version+1 OR prior.to_version<>c.row_version OR old_snap.source_digest IS DISTINCT FROM p_live_digest OR c.document_revision<2 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_snapshots WHERE r25_scope_id=s.id AND document_revision=c.document_revision-1 AND source_digest=p_previous_digest) OR (old_snap.source_projection->'professional'->'attendance'->>'state'='no_sessions') IS DISTINCT FROM p_ack_unknown THEN RAISE EXCEPTION 'R25_REV_KEY_CONFLICT' USING ERRCODE='PT409';END IF;
  PERFORM schoolnet_private.r25_ped_writer_finish(s);
  RETURN jsonb_build_object('scopeId',s.id,'caseId',c.id,'state',c.state,'version',c.row_version,'documentRevision',c.document_revision,'replayed',true,'specimenOnly',true);
 END IF;
 IF NOT schoolnet_private.r25_revision_editable(c) OR c.row_version<>p_version OR old_snap.source_digest IS DISTINCT FROM p_previous_digest THEN RAISE EXCEPTION 'R25_REV_CHANGED' USING ERRCODE='PT409';END IF;
 pkg:=schoolnet_private.r25_ped_package(s.school_id,s.period_id,s.class_id,s.student_id);
 IF pkg->>'state' IS DISTINCT FROM 'ready' OR pkg->>'digest' IS DISTINCT FROM p_live_digest OR pkg->'source'->>'principalMandateId' IS DISTINCT FROM s.principal_id::text OR p_live_digest IS NOT DISTINCT FROM old_snap.source_digest THEN RAISE EXCEPTION 'R25_REV_SOURCE_REQUIRED' USING ERRCODE='PT409';END IF;
 IF (pkg->'source'->'professional'->'attendance'->>'state'='no_sessions') IS DISTINCT FROM p_ack_unknown THEN RAISE EXCEPTION 'R25_PED_ATTENDANCE_ACK' USING ERRCODE='22023';END IF;
 INSERT INTO schoolnet_private.school_bulletin_v2_snapshots(r25_scope_id,school_id,school_year_id,class_id,period_id,student_id,policy_id,source_projection,source_digest,document_revision)
 VALUES(s.id,s.school_id,s.school_year_id,s.class_id,s.period_id,s.student_id,old_snap.policy_id,pkg->'source',p_live_digest,c.document_revision+1) RETURNING id INTO new_snap;
 UPDATE schoolnet_private.school_bulletin_v2_cases SET snapshot_id=new_snap,document_revision=document_revision+1,state='submitted',approver_id=NULL,row_version=row_version+2,updated_at=clock_timestamp() WHERE id=c.id;
 stamped:=greatest(clock_timestamp(),(SELECT max(created_at)+interval '1 microsecond' FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id));
 INSERT INTO schoolnet_private.school_bulletin_v2_events(r25_scope_id,school_id,case_id,actor_id,action,from_state,to_state,from_version,to_version,idempotency_key,created_at)
 VALUES(s.id,s.school_id,c.id,auth.uid(),'revision_started',c.state,'draft',c.row_version,c.row_version+1,'r25-revision-start:'||p_key,stamped),
 (s.id,s.school_id,c.id,auth.uid(),'review_submitted','draft','submitted',c.row_version+1,c.row_version+2,k,stamped+interval '1 microsecond');
 PERFORM schoolnet_private.r25_ped_writer_finish(s);
 RETURN jsonb_build_object('scopeId',s.id,'caseId',c.id,'state','submitted','version',c.row_version+2,'documentRevision',c.document_revision+1,'replayed',false,'specimenOnly',true);
END $f$;

CREATE OR REPLACE FUNCTION schoolnet_private.r25_api_pedagogical_appreciation_read(p_school uuid,p_scope uuid,p_subject uuid,p_before uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; a record; head schoolnet_private.school_bulletin_pedagogical_draft_events%ROWTYPE; cursor_event schoolnet_private.school_bulletin_pedagogical_draft_events%ROWTYPE; history jsonb; next_before uuid; can_write boolean;
BEGIN
 s:=schoolnet_private.r25_ped_api_scope(p_school,p_scope,'teacher',false);
 IF p_subject IS NOT NULL AND NOT p_subject=ANY(s.subject_ids) THEN RAISE EXCEPTION 'R25_APPRECIATION_SCOPE' USING ERRCODE='42501';END IF;
 SELECT * INTO STRICT a FROM schoolnet_private.s4g4_draft_authority(s.school_id,s.period_id,s.class_id,s.student_id,p_subject);
 IF a.yr IS DISTINCT FROM s.school_year_id OR (p_subject IS NULL AND a.mandate_id IS DISTINCT FROM s.principal_id) THEN RAISE EXCEPTION 'R25_APPRECIATION_AUTHORITY' USING ERRCODE='42501';END IF;
 SELECT e.* INTO head FROM schoolnet_private.school_bulletin_pedagogical_draft_events e WHERE e.school_id=s.school_id AND e.school_year_id=s.school_year_id AND e.class_id=s.class_id AND e.period_id=s.period_id AND e.student_id=s.student_id AND e.actor_id=s.teacher_id AND e.subject_id IS NOT DISTINCT FROM p_subject AND e.authority_stamp=a.stamp ORDER BY e.created_at DESC,e.id DESC LIMIT 1;
 IF p_before IS NOT NULL THEN
  SELECT e.* INTO cursor_event FROM schoolnet_private.school_bulletin_pedagogical_draft_events e WHERE e.id=p_before AND e.school_id=s.school_id AND e.school_year_id=s.school_year_id AND e.class_id=s.class_id AND e.period_id=s.period_id AND e.student_id=s.student_id AND e.actor_id=s.teacher_id AND e.subject_id IS NOT DISTINCT FROM p_subject AND e.authority_stamp=a.stamp;
  IF NOT FOUND THEN RAISE EXCEPTION 'R25_APPRECIATION_CURSOR' USING ERRCODE='42501';END IF;
 END IF;
 WITH latest AS (
  SELECT e.id,e.previous_id,e.body,e.created_at FROM schoolnet_private.school_bulletin_pedagogical_draft_events e WHERE e.school_id=s.school_id AND e.school_year_id=s.school_year_id AND e.class_id=s.class_id AND e.period_id=s.period_id AND e.student_id=s.student_id AND e.actor_id=s.teacher_id AND e.subject_id IS NOT DISTINCT FROM p_subject AND e.authority_stamp=a.stamp AND (p_before IS NULL OR (e.created_at,e.id)<(cursor_event.created_at,cursor_event.id)) ORDER BY e.created_at DESC,e.id DESC LIMIT 21
 ), numbered AS (
  SELECT *,row_number() OVER(ORDER BY created_at DESC,id DESC) rn FROM latest
 )
 SELECT coalesce(jsonb_agg(jsonb_build_object('eventId',id,'previousId',previous_id,'body',body,'createdAt',created_at) ORDER BY rn) FILTER(WHERE rn<=20),'[]'::jsonb),CASE WHEN count(*)>20 THEN (array_agg(id ORDER BY rn))[20] END INTO history,next_before FROM numbered;
 can_write:=NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_cases c WHERE c.r25_scope_id=s.id AND NOT schoolnet_private.r25_revision_editable(c));
 PERFORM schoolnet_private.r25_ped_writer_finish(s);
 RETURN jsonb_build_object('schoolId',s.school_id,'scopeId',s.id,'subjectId',p_subject,'current',CASE WHEN head.id IS NULL THEN NULL ELSE jsonb_build_object('eventId',head.id,'previousId',head.previous_id,'body',head.body,'createdAt',head.created_at) END,'history',history,'nextBefore',next_before,'canWrite',can_write,'specimenOnly',true);
END $f$;

CREATE OR REPLACE FUNCTION schoolnet_private.r25_api_pedagogical_read(p_school uuid,p_scope uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; frozen schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE;
 actor_role text; identity jsonb; council jsonb; subjects jsonb:='[]'::jsonb; own_subject jsonb; sub uuid; pkg jsonb; preview jsonb; submitted_digest text; matches boolean; policy_ready boolean;
BEGIN
 s:=schoolnet_private.r25_ped_api_scope(p_school,p_scope,NULL,false);
 actor_role:=CASE WHEN auth.uid()=s.teacher_id THEN 'teacher' ELSE 'approver' END;
 SELECT x.* INTO c FROM schoolnet_private.school_bulletin_v2_cases x WHERE x.r25_scope_id=s.id AND x.school_id=s.school_id;
 IF FOUND AND (c.document_revision NOT BETWEEN 1 AND 50 OR c.state NOT IN ('submitted','approved','correction_requested','refused')) THEN RAISE EXCEPTION 'R25_PED_API_CASE' USING ERRCODE='PT409';END IF;
 identity:=schoolnet_private.r25_ped_identity_read(s.school_id,s.period_id,s.class_id,s.student_id);
 council:=schoolnet_private.r25_ped_council_read(s.school_id,s.period_id,s.class_id,s.student_id);
 IF actor_role='teacher' THEN
  FOREACH sub IN ARRAY s.subject_ids LOOP
   own_subject:=schoolnet_private.r25_ped_subject_read(s.school_id,s.period_id,s.class_id,s.student_id,sub);
   IF jsonb_array_length(own_subject->'subjects')<>1 THEN RAISE EXCEPTION 'R25_PED_API_CASE' USING ERRCODE='42501';END IF;
   subjects:=subjects||(own_subject->'subjects');
  END LOOP;
 ELSE
  subjects:=schoolnet_private.r25_ped_subject_read(s.school_id,s.period_id,s.class_id,s.student_id,NULL)->'subjects';
 END IF;
 IF jsonb_array_length(subjects) IS DISTINCT FROM cardinality(s.subject_ids) THEN RAISE EXCEPTION 'R25_PED_API_CASE' USING ERRCODE='42501';END IF;
 -- Read controls from the existing kernel, but disable all preparation
 -- actions once a case exists. Never let a stale preview imply edit rights.
 IF c.id IS NOT NULL AND NOT schoolnet_private.r25_revision_editable(c) THEN
  identity:=jsonb_set(identity,'{identity,canEdit}','false'::jsonb);
  council:=council||jsonb_build_object('canPropose',false,'canConfirm',false,'canReturn',false);
  SELECT coalesce(jsonb_agg(v.item||jsonb_build_object('canSign',false,'canRevoke',false) ORDER BY v.ordinality),'[]'::jsonb) INTO subjects FROM jsonb_array_elements(subjects) WITH ORDINALITY v(item,ordinality);
 END IF;
 pkg:=schoolnet_private.r25_ped_package(s.school_id,s.period_id,s.class_id,s.student_id);
 policy_ready:=EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_policy_versions p WHERE p.r25_scope_id=s.id AND p.school_id=s.school_id AND p.status='approved' AND p.required_fields='["subject_appreciations","general_appreciation"]'::jsonb);
 IF c.id IS NOT NULL THEN
  frozen:=schoolnet_private.r25_ped_current_snapshot(c);
  submitted_digest:=frozen.source_digest;
  matches:=coalesce(pkg->>'state'='ready' AND pkg->>'digest'=frozen.source_digest AND pkg->'source'=frozen.source_projection,false);
  preview:=frozen.source_projection;
 ELSE
  submitted_digest:=NULL;matches:=NULL;preview:=pkg->'source';
 END IF;
 -- The preview is the exact marked learner's projection, never raw
 -- attendance rows, classmate identities, photo bytes, or privileged paths.
 PERFORM schoolnet_private.r25_ped_writer_finish(s);
 RETURN jsonb_build_object('scopeId',s.id,'schoolId',s.school_id,'schoolYearId',s.school_year_id,'classId',s.class_id,'periodId',s.period_id,'studentId',s.student_id,'actorRole',actor_role,'validUntil',s.valid_until,'caseId',c.id,'caseVersion',c.row_version,'caseState',c.state,'packageState',pkg->>'state','liveDigest',pkg->>'digest','submittedDigest',submitted_digest,'sourceMatches',matches,'policyReady',policy_ready,'identity',identity,'subjects',subjects,'council',council,'preview',preview,'requiresAttendanceAck',coalesce(pkg->'source'->'professional'->'attendance'->>'state'='no_sessions',false),'canSubmit',coalesce(actor_role='teacher' AND c.id IS NULL AND policy_ready AND pkg->>'state'='ready',false),'canApprove',coalesce(actor_role='approver' AND c.state='submitted' AND c.row_version=2 AND policy_ready AND matches,false),'specimenOnly',true);
END $f$;

CREATE OR REPLACE FUNCTION schoolnet_private.r25_api_pedagogical_revision_read(p_school uuid,p_scope uuid,p_revision integer)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; snap schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE; selected schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE; pkg jsonb; events jsonb; versions jsonb; actor_role text; editable boolean; ack boolean; identity jsonb; council jsonb; subjects jsonb:='[]'::jsonb; sub uuid;
BEGIN
 s:=schoolnet_private.r25_ped_api_scope(p_school,p_scope,NULL,false);
 actor_role:=CASE WHEN auth.uid()=s.teacher_id THEN 'teacher' ELSE 'approver' END;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE r25_scope_id=s.id AND school_id=s.school_id FOR SHARE;
 IF NOT FOUND OR c.state NOT IN ('submitted','correction_requested','refused','approved') THEN RAISE EXCEPTION 'R25_REV_CASE' USING ERRCODE='PT409';END IF;
 snap:=schoolnet_private.r25_ped_current_snapshot(c);
 IF p_revision IS NULL THEN p_revision:=c.document_revision;END IF;
 IF p_revision NOT BETWEEN 1 AND c.document_revision THEN RAISE EXCEPTION 'R25_REV_NUMBER' USING ERRCODE='22023';END IF;
 SELECT * INTO selected FROM schoolnet_private.school_bulletin_v2_snapshots x WHERE x.r25_scope_id=s.id AND x.school_id=s.school_id AND x.school_year_id=s.school_year_id AND x.class_id=s.class_id AND x.period_id=s.period_id AND x.student_id=s.student_id AND x.document_revision=p_revision AND x.policy_id=snap.policy_id AND x.source_digest=encode(sha256(convert_to(x.source_projection::text,'UTF8')),'hex');
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_REV_SNAPSHOT' USING ERRCODE='42501';END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('eventId',e.id,'action',e.action,'fromState',e.from_state,'toState',e.to_state,'fromVersion',e.from_version,'toVersion',e.to_version,'reason',e.reason,'actorName',coalesce(nullif(btrim(p.full_name),''),'Compte scolaire'),'createdAt',e.created_at) ORDER BY e.to_version),'[]'::jsonb) INTO events FROM schoolnet_private.school_bulletin_v2_events e JOIN public.profiles p ON p.id=e.actor_id WHERE e.case_id=c.id AND e.r25_scope_id=s.id AND e.school_id=s.school_id;
 SELECT coalesce(jsonb_agg(jsonb_build_object('revision',x.document_revision,'digest',x.source_digest,'capturedAt',x.captured_at) ORDER BY x.document_revision),'[]'::jsonb) INTO versions FROM schoolnet_private.school_bulletin_v2_snapshots x WHERE x.r25_scope_id=s.id AND x.school_id=s.school_id;
 IF jsonb_array_length(versions)<>c.document_revision OR jsonb_array_length(events)<>c.row_version OR c.row_version>150 THEN RAISE EXCEPTION 'R25_REV_CHAIN' USING ERRCODE='42501';END IF;
 editable:=schoolnet_private.r25_revision_editable(c);
 pkg:=schoolnet_private.r25_ped_package(s.school_id,s.period_id,s.class_id,s.student_id);
 ack:=coalesce(pkg->'source'->'professional'->'attendance'->>'state'='no_sessions',false);
 IF editable THEN
  identity:=schoolnet_private.r25_ped_identity_read(s.school_id,s.period_id,s.class_id,s.student_id);
  council:=schoolnet_private.r25_ped_council_read(s.school_id,s.period_id,s.class_id,s.student_id);
  IF actor_role='teacher' THEN
   FOREACH sub IN ARRAY s.subject_ids LOOP
    subjects:=subjects||(schoolnet_private.r25_ped_subject_read(s.school_id,s.period_id,s.class_id,s.student_id,sub)->'subjects');
   END LOOP;
  ELSE
   subjects:=schoolnet_private.r25_ped_subject_read(s.school_id,s.period_id,s.class_id,s.student_id,NULL)->'subjects';
  END IF;
 END IF;
 PERFORM schoolnet_private.r25_ped_writer_finish(s);
 RETURN jsonb_build_object('schoolId',s.school_id,'scopeId',s.id,'caseId',c.id,'actorRole',actor_role,'caseState',c.state,'caseVersion',c.row_version,'documentRevision',c.document_revision,'selectedRevision',p_revision,'submittedDigest',snap.source_digest,'selectedDigest',selected.source_digest,'frozenPreview',selected.source_projection,'liveState',pkg->>'state','liveDigest',pkg->>'digest','livePreview',CASE WHEN editable THEN pkg->'source' ELSE NULL END,'sourceMatches',coalesce(pkg->>'state'='ready' AND pkg->>'digest'=snap.source_digest AND pkg->'source'=snap.source_projection,false),'canPrepare',editable,'canDecide',actor_role='approver' AND c.state='submitted','canApprove',coalesce(actor_role='approver' AND c.state='submitted' AND c.document_revision>1 AND p_revision=c.document_revision AND pkg->>'state'='ready' AND pkg->>'digest'=snap.source_digest AND pkg->'source'=snap.source_projection,false),'canResubmit',coalesce(actor_role='teacher' AND editable AND pkg->>'state'='ready' AND pkg->>'digest'<>snap.source_digest,false),'requiresAttendanceAck',ack,'identity',identity,'subjects',subjects,'council',council,'events',events,'revisions',versions,'specimenOnly',true);
END $f$;

REVOKE ALL ON FUNCTION schoolnet_private.r25_reopening_proof(uuid,uuid,integer,integer,uuid,uuid),schoolnet_private.r25_revision_editable(schoolnet_private.school_bulletin_v2_cases),schoolnet_private.r25_ped_writer_scope(uuid,uuid,uuid,uuid,text,boolean),schoolnet_private.r25_ped_physical_guard(),schoolnet_private.r25_revision_transition_complete(),schoolnet_private.r25_api_pedagogical_revision_submit(uuid,uuid,uuid,integer,text,text,text,boolean),schoolnet_private.r25_api_pedagogical_appreciation_read(uuid,uuid,uuid,uuid),schoolnet_private.r25_api_pedagogical_read(uuid,uuid),schoolnet_private.r25_api_pedagogical_revision_read(uuid,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
-- G4: outer COMMIT


-- G4 CHECKPOINT 22 / 2e7bab45b227427cacc8ffd816230fb67af734e4 / supabase/proposals/r25f2c3c_reopening_api_CANDIDATE_ONLY.sql
-- R2.5-F.2-C.3-C CANDIDATE ONLY: no hosted grants, migrations or activation.
-- G4: outer BEGIN
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='60s';
CREATE FUNCTION schoolnet_private.r25_api_pedagogical_revision_reopen_read(p_school uuid,p_scope uuid,p_revision integer)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE base jsonb; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE;
 b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE;
 f schoolnet_private.school_bulletin_publication_final_events%ROWTYPE;
 p schoolnet_private.school_bulletin_publication_pending_events%ROWTYPE;
 r schoolnet_private.school_bulletin_r25_approval_reopenings%ROWTYPE;
 history jsonb; state text:='not_approved'; binding uuid; abandoned uuid; withdrawn uuid; allowed boolean:=false;
BEGIN
 -- Reuse original nominated actor, live scope, session, snapshot and case
 -- share locks. The mutation still runs the stronger exclusive write guard.
 base:=schoolnet_private.r25_api_pedagogical_revision_read(p_school,p_scope,p_revision);
 SELECT * INTO STRICT c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=(base->>'caseId')::uuid AND school_id=p_school AND r25_scope_id=p_scope FOR SHARE;
 SELECT coalesce(jsonb_agg(jsonb_build_object('authorizationId',h.id,'revision',h.document_revision,'caseVersion',h.case_version,'digest',h.source_digest,'reason',h.reason,'actorName',coalesce(nullif(btrim(pr.full_name),''),'Compte scolaire'),'createdAt',h.created_at,'publicationState',CASE WHEN h.binding_id IS NULL THEN 'unbound' WHEN h.withdrawn_event_id IS NOT NULL THEN 'withdrawn' ELSE 'abandoned' END) ORDER BY h.document_revision),'[]'::jsonb)
 INTO history FROM schoolnet_private.school_bulletin_r25_approval_reopenings h JOIN public.profiles pr ON pr.id=h.actor_id WHERE h.school_id=p_school AND h.scope_id=p_scope AND h.case_id=c.id;
 IF c.state='approved' THEN
  SELECT * INTO r FROM schoolnet_private.school_bulletin_r25_approval_reopenings WHERE case_id=c.id AND document_revision=c.document_revision AND school_id=p_school AND scope_id=p_scope;
  IF FOUND THEN
   IF NOT schoolnet_private.r25_reopening_proof(c.id,p_scope,c.document_revision,c.row_version,c.snapshot_id,c.approver_id) THEN RAISE EXCEPTION 'R25_REOPEN_PROOF' USING ERRCODE='42501';END IF;
   state:='authorized'; binding:=r.binding_id; abandoned:=r.abandoned_event_id; withdrawn:=r.withdrawn_event_id;
  ELSIF c.document_revision>=50 THEN state:='limit';
  ELSE
   SELECT * INTO b FROM schoolnet_private.school_bulletin_publication_bindings WHERE case_id=c.id AND document_revision=c.document_revision FOR SHARE;
   IF NOT FOUND THEN state:='unbound';
   ELSE
    binding:=b.id;
    SELECT * INTO f FROM schoolnet_private.school_bulletin_publication_final_events WHERE binding_id=b.id ORDER BY CASE action WHEN 'withdrawn' THEN 1 ELSE 0 END DESC LIMIT 1;
    IF FOUND THEN
     IF f.action='withdrawn' THEN state:='withdrawn';withdrawn:=f.id;
     ELSE state:='withdraw_required';END IF;
    ELSE
     SELECT * INTO p FROM schoolnet_private.school_bulletin_publication_pending_events WHERE binding_id=b.id ORDER BY sequence_no DESC LIMIT 1;
     IF FOUND AND p.action='abandon' THEN state:='abandoned';abandoned:=p.id;
     ELSE state:='abandon_required';END IF;
    END IF;
   END IF;
   IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_bindings x WHERE x.case_id=c.id AND x.document_revision<>c.document_revision
     AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events e WHERE e.binding_id=x.id AND e.action='withdrawn')
     AND (EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events e WHERE e.binding_id=x.id AND e.action='published')
      OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_pending_events e WHERE e.binding_id=x.id AND e.action='abandon'))) THEN
    state:='blocked';binding:=NULL;abandoned:=NULL;withdrawn:=NULL;
   END IF;
   allowed:=base->>'actorRole'='approver' AND (base->>'selectedRevision')::integer=c.document_revision AND state IN ('unbound','abandoned','withdrawn');
  END IF;
 END IF;
 IF c.state='approved' AND (base->>'canPrepare')::boolean IS DISTINCT FROM (state='authorized') THEN RAISE EXCEPTION 'R25_REOPEN_PROOF' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN base||jsonb_build_object('reopening',jsonb_build_object('state',state,'bindingId',binding,'abandonedEventId',abandoned,'withdrawnEventId',withdrawn,'canReopen',allowed,'history',history));
END $f$;
CREATE FUNCTION public.schoolnet_bulletin_r25_pedagogical_revision_reopen_read(p_school uuid,p_scope uuid,p_revision integer)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_pedagogical_revision_reopen_read(p_school,p_scope,p_revision);
$f$;

-- Super Admin supervises; cannot authorize a pedagogical reopening.
CREATE FUNCTION schoolnet_private.r25_api_admin_circuit_reopen_read(p_school uuid,p_scope uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE base jsonb; current_r integer; total integer; last_r integer;
BEGIN
 PERFORM schoolnet_private.r25_admin_context(p_school,false,false);
 PERFORM 1 FROM schoolnet_private.school_bulletin_v2_cases WHERE school_id=p_school AND r25_scope_id=p_scope FOR SHARE;
 base:=schoolnet_private.r25_api_admin_circuit_read(p_school,p_scope);
 SELECT count(*)::integer,max(document_revision) INTO total,last_r
 FROM schoolnet_private.school_bulletin_r25_approval_reopenings
 WHERE school_id=p_school AND scope_id=p_scope AND case_id=(base->>'caseId')::uuid;
 IF base->>'caseState'='approved' AND last_r=(base->>'caseVersion')::integer/3 THEN current_r:=last_r;END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN base||jsonb_build_object('reopeningCount',total,'reopenedRevision',current_r);
END $f$;
CREATE FUNCTION public.schoolnet_bulletin_r25_admin_circuit_reopen_read(p_school uuid,p_scope uuid)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_admin_circuit_reopen_read(p_school,p_scope);
$f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_pedagogical_revision_reopen_read(uuid,uuid,integer),public.schoolnet_bulletin_r25_pedagogical_revision_reopen_read(uuid,uuid,integer),schoolnet_private.r25_api_admin_circuit_reopen_read(uuid,uuid),public.schoolnet_bulletin_r25_admin_circuit_reopen_read(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
-- G4: outer COMMIT


-- G4 CHECKPOINT 23 / 7a243f7d5775e03df1407902fccd02150a6a0b6a / supabase/proposals/r25f3a_republication_pdf_fence_CANDIDATE_ONLY.sql
-- R2.5-F.3-A CANDIDATE ONLY. Install after F2C3C. Same worker,
-- exact same session/actor/source/reservation/storage/visa checks. Only the
-- terminal publication fence becomes revision-aware. No hosted grants.
-- G4: outer BEGIN
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='60s';
CREATE OR REPLACE FUNCTION schoolnet_private.r25_api_pdf_worker(p_school uuid,p_case uuid,p_version integer,p_action text,p_actor uuid,p_session uuid,p_exp bigint,p_sha text,p_bytes integer,p_fingerprint text,p_content bytea)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE original text:=current_setting('request.jwt.claims',true);
 c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; ss schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE;
 a schoolnet_private.school_bulletin_v2_pdf_artifacts%ROWTYPE; v schoolnet_private.school_bulletin_v2_pilot_visas%ROWTYPE; reservation schoolnet_private.school_bulletin_r25_pdf_reservations%ROWTYPE;
 src jsonb; expected jsonb; result jsonb; digest text; path text; fp text; photo bytea; photo_id uuid;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' OR auth.jwt()->>'role' IS DISTINCT FROM 'service_role' OR current_setting('role',true) IS DISTINCT FROM 'service_role'
 OR p_school IS NULL OR p_case IS NULL OR p_version IS NULL OR p_version<1 OR p_actor IS NULL OR p_session IS NULL OR p_exp IS NULL OR p_exp<=extract(epoch FROM clock_timestamp()) OR p_exp>extract(epoch FROM clock_timestamp()+interval '24 hours') THEN RAISE EXCEPTION 'R25_PDF_WORKER_DENIED' USING ERRCODE='42501';END IF;
 IF p_action IS NULL OR p_action NOT IN ('source','reserve','inspect','register','visa')
 OR (p_action='source' AND (p_sha IS NOT NULL OR p_bytes IS NOT NULL OR p_fingerprint IS NOT NULL OR p_content IS NOT NULL))
 OR (p_action<>'source' AND (p_sha IS NULL OR p_sha!~'^[a-f0-9]{64}$' OR p_bytes IS NULL OR p_bytes NOT BETWEEN 500 AND 1048576))
 OR (p_action IN ('reserve','inspect') AND (p_fingerprint IS NOT NULL OR p_content IS NOT NULL))
 OR (p_action IN ('register','visa') AND (p_fingerprint IS NULL OR p_fingerprint!~'^[a-f0-9]{64}$' OR p_content IS NULL OR NOT schoolnet_private.s4g6c_verify_pdf_bytes(p_content,p_bytes,p_sha)))
 THEN RAISE EXCEPTION 'R25_PDF_WORKER_INVALID' USING ERRCODE='22023';END IF;
 BEGIN
  PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',p_actor,'role','authenticated','session_id',p_session,'exp',p_exp)::text,true);
  IF auth.uid() IS DISTINCT FROM p_actor THEN RAISE EXCEPTION 'R25_PDF_WORKER_DENIED' USING ERRCODE='42501';END IF;
  PERFORM schoolnet_private.s4g6b25_session(true);
  SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases x WHERE x.id=p_case AND x.school_id=p_school AND x.r25_scope_id IS NOT NULL AND x.approver_id=auth.uid();
  IF NOT FOUND THEN RAISE EXCEPTION 'R25_PDF_WORKER_DENIED' USING ERRCODE='42501';END IF;
  s:=schoolnet_private.r25_ped_writer_scope(c.school_id,c.period_id,c.class_id,c.student_id,'approver',false);
  SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases x WHERE x.id=p_case AND x.school_id=p_school AND x.r25_scope_id=s.id FOR UPDATE;
  IF NOT FOUND OR c.state IS DISTINCT FROM 'approved' OR c.row_version IS DISTINCT FROM p_version OR c.document_revision NOT BETWEEN 1 AND 50 OR c.row_version<>3*c.document_revision OR c.approver_id IS DISTINCT FROM p_actor THEN RAISE EXCEPTION 'R25_PDF_VERSION' USING ERRCODE='PT409';END IF;
  PERFORM schoolnet_private.r25_pdf_scope_for_case(c.id,s.configuration_id);
  -- Current revision keeps the original terminal fence. Older revisions
  -- may coexist ONLY after their explicit withdrawal or abandonment.
  IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_bindings b
   WHERE b.case_id=c.id AND b.school_id=c.school_id AND (
    (b.document_revision=c.document_revision AND
     (EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events f WHERE f.binding_id=b.id)
      OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_pending_events p WHERE p.binding_id=b.id AND p.action='abandon')))
    OR b.document_revision>c.document_revision
    OR (b.document_revision<c.document_revision
     AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events f WHERE f.binding_id=b.id AND f.action='withdrawn')
     AND (EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events f WHERE f.binding_id=b.id AND f.action='published')
      OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_pending_events p WHERE p.binding_id=b.id AND p.action='abandon')))
   )) THEN RAISE EXCEPTION 'R25_PDF_TERMINAL' USING ERRCODE='PT409';END IF;
  src:=schoolnet_private.r25_verify_approved_source(c.id);
  SELECT * INTO STRICT ss FROM schoolnet_private.school_bulletin_v2_snapshots x WHERE x.id=c.snapshot_id AND x.r25_scope_id=s.id AND x.school_id=c.school_id AND x.document_revision=c.document_revision;
  digest:=ss.source_digest;
  IF digest IS DISTINCT FROM src->>'sourceDigest' OR digest IS DISTINCT FROM encode(sha256(convert_to(ss.source_projection::text,'UTF8')),'hex') OR src->'projection' IS DISTINCT FROM ss.source_projection OR octet_length(convert_to(ss.source_projection::text,'UTF8'))>2097152 THEN RAISE EXCEPTION 'R25_PDF_SOURCE_CHANGED' USING ERRCODE='PT409';END IF;
  SELECT * INTO reservation FROM schoolnet_private.school_bulletin_r25_pdf_reservations x WHERE x.case_id=c.id AND x.document_revision=c.document_revision;
  IF FOUND AND (reservation.school_id,reservation.scope_id,reservation.snapshot_id,reservation.case_version,reservation.actor_id,reservation.source_digest) IS DISTINCT FROM (c.school_id,s.id,c.snapshot_id,c.row_version,p_actor,digest) THEN RAISE EXCEPTION 'R25_PDF_RESERVATION_CHANGED' USING ERRCODE='PT409';END IF;
  SELECT * INTO a FROM schoolnet_private.school_bulletin_v2_pdf_artifacts x WHERE x.case_id=c.id AND x.school_id=c.school_id AND x.document_revision=c.document_revision;
  IF FOUND THEN
   IF reservation.case_id IS NULL OR (a.r25_scope_id,a.snapshot_id,a.prepared_case_version,a.prepared_by,a.source_digest,a.pdf_sha256,a.bytes,a.object_path) IS DISTINCT FROM (s.id,c.snapshot_id,c.row_version,p_actor,digest,reservation.pdf_sha256,reservation.bytes,schoolnet_private.r25_pdf_path(c,digest,reservation.pdf_sha256)) THEN RAISE EXCEPTION 'R25_PDF_MANIFEST_MISMATCH' USING ERRCODE='PT409';END IF;
   SELECT * INTO v FROM schoolnet_private.school_bulletin_v2_pilot_visas x WHERE x.artifact_id=a.id;
   IF FOUND AND (v.r25_scope_id,v.actor_id,v.case_version,v.pdf_sha256) IS DISTINCT FROM (s.id,p_actor,c.row_version,a.pdf_sha256) THEN RAISE EXCEPTION 'R25_PDF_VISA_MISMATCH' USING ERRCODE='PT409';END IF;
  END IF;
  IF p_action='source' THEN
   IF src->'projection'->'professional'->'identity'->>'photoState'='recorded' THEN
    photo_id:=(src->'projection'->'professional'->'identity'->>'recordId')::uuid;
    SELECT x.photo_bytes INTO photo FROM schoolnet_private.school_student_identity_events x WHERE x.id=photo_id AND x.r25_scope_id=s.id AND x.school_id=c.school_id AND x.school_year_id=c.school_year_id AND x.class_id=c.class_id AND x.student_id=c.student_id;
    IF NOT FOUND OR photo IS NULL OR octet_length(photo) NOT BETWEEN 64 AND 131072 OR encode(sha256(photo),'hex') IS DISTINCT FROM src->'projection'->'professional'->'identity'->>'photoSha256' THEN RAISE EXCEPTION 'R25_PDF_PHOTO_CHANGED' USING ERRCODE='PT409';END IF;
    src:=src||jsonb_build_object('photoBase64',replace(encode(photo,'base64'),chr(10),''));
   END IF;
   expected:=jsonb_build_object('caseId',c.id,'schoolId',c.school_id,'schoolYearId',c.school_year_id,'classId',c.class_id,'periodId',c.period_id,'studentId',c.student_id,'snapshotId',ss.id,'sourceDigest',digest,'documentRevision',c.document_revision);
   result:=jsonb_build_object('caseId',c.id,'caseVersion',c.row_version,'source',src,'expected',expected,'sourceText',ss.source_projection::text,'reservationSha256',reservation.pdf_sha256,'reservationBytes',reservation.bytes,'artifactId',a.id,'visaId',v.id,'specimenOnly',true);
  ELSE
   path:=schoolnet_private.r25_pdf_path(c,digest,p_sha);
   IF reservation.case_id IS NULL AND p_action='reserve' THEN
    INSERT INTO schoolnet_private.school_bulletin_r25_pdf_reservations(case_id,document_revision,school_id,scope_id,snapshot_id,case_version,actor_id,source_digest,pdf_sha256,bytes) VALUES(c.id,c.document_revision,c.school_id,s.id,ss.id,c.row_version,p_actor,digest,p_sha,p_bytes) RETURNING * INTO reservation;
   END IF;
   IF reservation.case_id IS NULL OR reservation.pdf_sha256 IS DISTINCT FROM p_sha OR reservation.bytes IS DISTINCT FROM p_bytes THEN RAISE EXCEPTION 'R25_PDF_RESERVATION_CHANGED' USING ERRCODE='PT409';END IF;
   IF p_action='reserve' THEN
    result:=jsonb_build_object('caseId',c.id,'caseVersion',c.row_version,'sha256',p_sha,'bytes',p_bytes,'path',path,'reserved',true);
   ELSE
    PERFORM 1 FROM storage.objects o JOIN storage.buckets k ON k.id=o.bucket_id AND NOT k.public WHERE o.bucket_id='schoolnet-v2-pilot-private-pdf' AND o.name=path FOR SHARE OF o,k;
    IF NOT FOUND THEN RAISE EXCEPTION 'R25_PDF_PRIVATE_OBJECT' USING ERRCODE='42501';END IF;
    fp:=schoolnet_private.s4g6b_object_fingerprint(path,p_bytes);
    IF fp IS NULL OR (a.id IS NOT NULL AND a.object_fingerprint IS DISTINCT FROM fp) THEN RAISE EXCEPTION 'R25_PDF_OBJECT_CHANGED' USING ERRCODE='PT409';END IF;
    IF p_action='inspect' THEN
     result:=jsonb_build_object('caseId',c.id,'caseVersion',c.row_version,'sha256',p_sha,'bytes',p_bytes,'path',path,'fingerprint',fp,'artifactId',a.id,'visaId',v.id);
    ELSE
     IF fp IS DISTINCT FROM p_fingerprint THEN RAISE EXCEPTION 'R25_PDF_OBJECT_CHANGED' USING ERRCODE='PT409';END IF;
     result:=schoolnet_private.r25_pdf_write(c.id,c.row_version,p_action,p_sha,fp,p_content);
     result:=result||jsonb_build_object('caseId',c.id,'caseVersion',c.row_version,'specimenOnly',true);
    END IF;
   END IF;
  END IF;
  PERFORM schoolnet_private.r25_ped_writer_finish(s);
  PERFORM set_config('request.jwt.claims',coalesce(original,''),true);
 EXCEPTION WHEN OTHERS THEN
  PERFORM set_config('request.jwt.claims',coalesce(original,''),true);
  RAISE;
 END;
 RETURN result;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_pdf_worker(uuid,uuid,integer,text,uuid,uuid,bigint,text,integer,text,bytea),public.schoolnet_bulletin_r25_pdf_worker(uuid,uuid,integer,text,uuid,uuid,bigint,text,integer,text,bytea) FROM PUBLIC,anon,authenticated,service_role;
-- G4: outer COMMIT


-- G4 CHECKPOINT 24 / 97677da2dffc4b29a5680c4f41936a544a6e17fd / supabase/proposals/r25f1a_circuit_admin_CANDIDATE_ONLY.sql
-- R2.5-F.1-A CIRCUIT ADMIN — CANDIDATE ONLY.
-- Install in dependency order. No hosted migration, grants, or UI activation.
-- G4: outer BEGIN
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';

CREATE FUNCTION schoolnet_private.r25_api_admin_bind_open(p_school uuid,p_scope uuid,p_case uuid,p_case_version integer,p_configuration_version integer,p_authorizer uuid,p_publisher uuid,p_days integer,p_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE bid uuid; win schoolnet_private.school_bulletin_publication_windows%ROWTYPE;
BEGIN
 PERFORM schoolnet_private.r25_admin_context(p_school,true,true);
 IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_cases c JOIN schoolnet_private.school_bulletin_r25_pedagogical_scopes s ON s.id=c.r25_scope_id AND s.school_id=c.school_id JOIN schoolnet_private.school_bulletin_publication_config_versions v ON v.id=s.configuration_id AND v.school_id=s.school_id WHERE c.id=p_case AND c.school_id=p_school AND s.id=p_scope AND c.document_revision=1 AND v.version=p_configuration_version) THEN RAISE EXCEPTION 'R25_ADMIN_SCOPE_MISMATCH' USING ERRCODE='42501';END IF;
 -- Opening the window is in the same transaction as the exact roster.
 bid:=schoolnet_private.r25_bind_case(p_school,p_case,p_case_version,p_configuration_version,p_authorizer,p_publisher,p_reason);
 PERFORM schoolnet_private.r25_open_publication_window(p_school,bid,p_days,p_reason);
 SELECT * INTO STRICT win FROM schoolnet_private.school_bulletin_publication_windows WHERE binding_id=bid;
 RETURN jsonb_build_object('schoolId',p_school,'scopeId',p_scope,'caseId',p_case,'bindingId',bid,'caseVersion',p_case_version,'configurationVersion',p_configuration_version,'windowUntil',win.valid_until,'specimenOnly',true);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_admin_bind_open(uuid,uuid,uuid,integer,integer,uuid,uuid,integer,text) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_admin_bind_open(p_school uuid,p_scope uuid,p_case uuid,p_case_version integer,p_configuration_version integer,p_authorizer uuid,p_publisher uuid,p_days integer,p_reason text)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_admin_bind_open(p_school,p_scope,p_case,p_case_version,p_configuration_version,p_authorizer,p_publisher,p_days,p_reason);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_admin_bind_open(uuid,uuid,uuid,integer,integer,uuid,uuid,integer,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_api_admin_circuit_read(p_school uuid,p_scope uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; v schoolnet_private.school_bulletin_publication_config_versions%ROWTYPE; c0 schoolnet_private.school_bulletin_v2_cases%ROWTYPE; b0 schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; win schoolnet_private.school_bulletin_publication_windows%ROWTYPE; pend schoolnet_private.school_bulletin_publication_pending_events%ROWTYPE; fin schoolnet_private.school_bulletin_publication_final_events%ROWTYPE;
BEGIN
 PERFORM schoolnet_private.r25_admin_context(p_school,false,false);
 SELECT * INTO s FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes WHERE id=p_scope AND school_id=p_school;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_ADMIN_SCOPE_MISMATCH' USING ERRCODE='42501';END IF;
 SELECT * INTO STRICT v FROM schoolnet_private.school_bulletin_publication_config_versions WHERE id=s.configuration_id AND school_id=s.school_id;
 SELECT * INTO c0 FROM schoolnet_private.school_bulletin_v2_cases WHERE r25_scope_id=s.id AND school_id=s.school_id;
 SELECT * INTO b0 FROM schoolnet_private.school_bulletin_publication_bindings WHERE case_id=c0.id AND school_id=s.school_id AND document_revision=c0.document_revision;
 SELECT * INTO win FROM schoolnet_private.school_bulletin_publication_windows WHERE binding_id=b0.id;
 SELECT * INTO pend FROM schoolnet_private.school_bulletin_publication_pending_events WHERE binding_id=b0.id ORDER BY sequence_no DESC LIMIT 1;
 SELECT * INTO fin FROM schoolnet_private.school_bulletin_publication_final_events WHERE binding_id=b0.id ORDER BY CASE action WHEN 'withdrawn' THEN 1 ELSE 0 END DESC LIMIT 1;
 RETURN jsonb_build_object('schoolId',s.school_id,'scopeId',s.id,'configurationVersion',v.version,'mode',v.mode,'scopeValid',schoolnet_private.r25_ped_valid(s),'closed',EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_r25_scope_closures WHERE scope_id=s.id),'validUntil',s.valid_until,'studentId',s.student_id,'approverId',s.approver_id,'caseId',c0.id,'caseVersion',c0.row_version,'caseState',c0.state,'bindingId',b0.id,'authorizerId',b0.authorizer_id,'publisherId',b0.publisher_id,'windowUntil',win.valid_until,'latestPendingId',pend.id,'latestPendingAction',pend.action,'latestFinalId',fin.id,'latestFinalAction',fin.action,'specimenOnly',true);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_admin_circuit_read(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_admin_circuit_read(p_school uuid,p_scope uuid)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_admin_circuit_read(p_school,p_scope);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_admin_circuit_read(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_api_admin_abandon(p_school uuid,p_case uuid,p_binding uuid,p_expected uuid,p_key uuid,p_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE result jsonb;
BEGIN
 PERFORM schoolnet_private.r25_admin_context(p_school,true,true);
 result:=schoolnet_private.r25_pending_transition(p_school,p_case,p_binding,'abandon',p_expected,p_key,NULL,p_reason);
 RETURN jsonb_build_object('bindingId',p_binding,'caseId',p_case,'eventId',result->>'eventId','action',result->>'action','replayed',(result->>'replayed')::boolean);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_admin_abandon(uuid,uuid,uuid,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_admin_abandon(p_school uuid,p_case uuid,p_binding uuid,p_expected uuid,p_key uuid,p_reason text)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_admin_abandon(p_school,p_case,p_binding,p_expected,p_key,p_reason);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_admin_abandon(uuid,uuid,uuid,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_api_admin_close_scope(p_school uuid,p_scope uuid,p_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE result jsonb;
BEGIN
 PERFORM schoolnet_private.r25_admin_context(p_school,true,true);
 result:=schoolnet_private.r25_close_ped_scope(p_school,p_scope,p_reason);
 RETURN result||jsonb_build_object('scopeId',p_scope);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_admin_close_scope(uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_admin_close_scope(p_school uuid,p_scope uuid,p_reason text)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_admin_close_scope(p_school,p_scope,p_reason);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_admin_close_scope(uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_api_admin_emergency_withdraw(p_school uuid,p_case uuid,p_binding uuid,p_expected uuid,p_key uuid,p_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE result jsonb;
BEGIN
 PERFORM schoolnet_private.r25_admin_context(p_school,false,true);
 result:=schoolnet_private.r25_withdraw(p_school,p_case,p_binding,p_expected,p_key,p_reason);
 RETURN result||jsonb_build_object('bindingId',p_binding,'caseId',p_case);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_admin_emergency_withdraw(uuid,uuid,uuid,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_admin_emergency_withdraw(p_school uuid,p_case uuid,p_binding uuid,p_expected uuid,p_key uuid,p_reason text)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_admin_emergency_withdraw(p_school,p_case,p_binding,p_expected,p_key,p_reason);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_admin_emergency_withdraw(uuid,uuid,uuid,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
-- G4: outer COMMIT


-- G4 CHECKPOINT 25 / 9e51660a790cf42a22a45ee6176df1edabfed4e7 / supabase/proposals/r25f2c2c3b_revision_admin_circuit_CANDIDATE_ONLY.sql
-- R2.5-F.2-C.2-C.3-B CANDIDATE ONLY. After F1A circuit admin and C3A kernel; exact approved revision.
-- No hosted grants, migrations or activation.
-- G4: outer BEGIN
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='60s';
CREATE OR REPLACE FUNCTION schoolnet_private.r25_api_admin_bind_open(p_school uuid,p_scope uuid,p_case uuid,p_case_version integer,p_configuration_version integer,p_authorizer uuid,p_publisher uuid,p_days integer,p_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE bid uuid; win schoolnet_private.school_bulletin_publication_windows%ROWTYPE;
BEGIN
 PERFORM schoolnet_private.r25_admin_context(p_school,true,true);
 IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_cases c JOIN schoolnet_private.school_bulletin_r25_pedagogical_scopes s ON s.id=c.r25_scope_id AND s.school_id=c.school_id JOIN schoolnet_private.school_bulletin_publication_config_versions v ON v.id=s.configuration_id AND v.school_id=s.school_id WHERE c.id=p_case AND c.school_id=p_school AND s.id=p_scope AND c.document_revision BETWEEN 1 AND 50 AND c.row_version=3*c.document_revision AND c.row_version=p_case_version AND c.state='approved' AND v.version=p_configuration_version) THEN RAISE EXCEPTION 'R25_ADMIN_SCOPE_MISMATCH' USING ERRCODE='42501';END IF;
 -- Opening the window is in the same transaction as the exact roster.
 bid:=schoolnet_private.r25_bind_case(p_school,p_case,p_case_version,p_configuration_version,p_authorizer,p_publisher,p_reason);
 PERFORM schoolnet_private.r25_open_publication_window(p_school,bid,p_days,p_reason);
 SELECT * INTO STRICT win FROM schoolnet_private.school_bulletin_publication_windows WHERE binding_id=bid;
 RETURN jsonb_build_object('schoolId',p_school,'scopeId',p_scope,'caseId',p_case,'bindingId',bid,'caseVersion',p_case_version,'configurationVersion',p_configuration_version,'windowUntil',win.valid_until,'specimenOnly',true);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_admin_bind_open(uuid,uuid,uuid,integer,integer,uuid,uuid,integer,text) FROM PUBLIC,anon,authenticated,service_role;
-- G4: outer COMMIT


-- G4 CHECKPOINT 26 / 9ba187f980fed78ff31ea441d08c907a0758c221 / supabase/proposals/r25c3a_family_access_CANDIDATE_ONLY.sql
-- R2.5-C.3-A CANDIDATE ONLY. Bounded family reader and download proof.
-- Internal INVOKER functions only; no hosted migration, RPC, grants or Edge.
-- Requires scoped pedagogical, PDF and publication candidates.
-- G4: outer BEGIN
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';
CREATE TABLE schoolnet_private.school_bulletin_r25_family_grants (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 binding_id uuid NOT NULL REFERENCES schoolnet_private.school_bulletin_publication_bindings(id) ON DELETE RESTRICT,
 recipient_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 recipient_role text NOT NULL CHECK(recipient_role IN ('parent','student')),
 parent_link_id uuid,
 actor_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 reason text NOT NULL CHECK(char_length(btrim(reason)) BETWEEN 5 AND 500),
 valid_from timestamptz NOT NULL,
 valid_until timestamptz NOT NULL CHECK(valid_until>valid_from AND valid_until<=valid_from+interval '7 days'),
 UNIQUE(binding_id,recipient_id),
 CHECK((recipient_role='parent' AND parent_link_id IS NOT NULL) OR (recipient_role='student' AND parent_link_id IS NULL))
 -- Deliberately no FK on parent_link_id: a family relation can be removed.
);
CREATE TABLE schoolnet_private.school_bulletin_r25_family_revocations (
 grant_id uuid PRIMARY KEY REFERENCES schoolnet_private.school_bulletin_r25_family_grants(id) ON DELETE RESTRICT,
 actor_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 reason text NOT NULL CHECK(char_length(btrim(reason)) BETWEEN 5 AND 500),
 revoked_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
ALTER TABLE schoolnet_private.school_bulletin_r25_family_grants ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE schoolnet_private.school_bulletin_r25_family_grants FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER r25_family_grants_immutable BEFORE UPDATE OR DELETE ON schoolnet_private.school_bulletin_r25_family_grants FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_config_immutable();
CREATE TRIGGER r25_family_grants_no_truncate BEFORE TRUNCATE ON schoolnet_private.school_bulletin_r25_family_grants FOR EACH STATEMENT EXECUTE FUNCTION schoolnet_private.r25_config_immutable();
ALTER TABLE schoolnet_private.school_bulletin_r25_family_revocations ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE schoolnet_private.school_bulletin_r25_family_revocations FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER r25_family_revocations_immutable BEFORE UPDATE OR DELETE ON schoolnet_private.school_bulletin_r25_family_revocations FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_config_immutable();
CREATE TRIGGER r25_family_revocations_no_truncate BEFORE TRUNCATE ON schoolnet_private.school_bulletin_r25_family_revocations FOR EACH STATEMENT EXECUTE FUNCTION schoolnet_private.r25_config_immutable();
CREATE INDEX r25_family_grants_recipient ON schoolnet_private.school_bulletin_r25_family_grants(recipient_id,binding_id);

-- Validate real roles, active accounts and the live enrollment/parent link.
-- No role, relationship or child list taken from user-editable JWT metadata.
-- The no-email student lifecycle is checked for both parent and student.
CREATE FUNCTION schoolnet_private.r25_family_recipient_current(p_school uuid,p_year uuid,p_class uuid,p_student uuid,p_recipient uuid,p_role text,p_link uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT coalesce(p_student IS NOT NULL AND p_recipient IS NOT NULL AND p_role IN ('parent','student')
 AND EXISTS(SELECT 1 FROM public.profiles p JOIN auth.users u ON u.id=p.id
 WHERE p.id=p_recipient AND p.role::text=p_role AND u.deleted_at IS NULL AND (u.banned_until IS NULL OR u.banned_until<statement_timestamp()) AND NOT coalesce(u.is_anonymous,false) AND u.email_confirmed_at IS NOT NULL)
 AND EXISTS(SELECT 1 FROM auth.users child WHERE child.id=p_student AND child.deleted_at IS NULL AND (child.banned_until IS NULL OR child.banned_until<statement_timestamp()) AND NOT coalesce(child.is_anonymous,false) AND child.email_confirmed_at IS NOT NULL
 AND (coalesce(child.raw_app_meta_data->'schoolnet_no_email_student','false'::jsonb)<>'true'::jsonb OR EXISTS(SELECT 1 FROM public.schoolnet_student_no_email_requests i WHERE i.student_auth_user_id=child.id AND i.status='enabled' AND i.activated_at IS NOT NULL)))
 AND schoolnet_private.s4g4_student_current(p_school,p_class,p_year,p_student)
 AND ((p_role='student' AND p_recipient=p_student AND p_link IS NULL) OR (p_role='parent' AND p_recipient<>p_student AND p_link IS NOT NULL AND EXISTS(SELECT 1 FROM public.parent_links l WHERE l.id=p_link AND l.parent_id=p_recipient AND l.student_id=p_student))),false);
$f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_family_recipient_current(uuid,uuid,uuid,uuid,uuid,text,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Owner-only explicit, bounded pilot grants. An allowlist entry is never
-- sufficient without the live relationship and an actual final publication.
CREATE FUNCTION schoolnet_private.r25_family_grant(p_school uuid,p_binding uuid,p_recipient uuid,p_role text,p_link uuid,p_days integer,p_reason text)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; ps schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; stamp timestamptz; deadline timestamptz; result uuid; why text:=btrim(p_reason);
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_config_scope(p_school,true,true);
 IF p_days IS NULL OR p_days NOT BETWEEN 1 AND 7 OR why IS NULL OR char_length(why) NOT BETWEEN 5 AND 500 OR p_recipient IS NULL OR p_role IS NULL OR p_role NOT IN ('parent','student') THEN RAISE EXCEPTION 'R25_FAMILY_GRANT_INVALID' USING ERRCODE='22023';END IF;
 SELECT * INTO b FROM schoolnet_private.school_bulletin_publication_bindings x WHERE x.id=p_binding AND x.school_id=p_school;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases x WHERE x.id=b.case_id AND x.school_id=b.school_id FOR UPDATE;
 IF NOT FOUND OR c.row_version IS DISTINCT FROM b.case_version OR c.document_revision IS DISTINCT FROM b.document_revision OR c.snapshot_id IS DISTINCT FROM b.snapshot_id THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 ps:=schoolnet_private.r25_scope_for_case(c.id,b.configuration_id);
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_pending_events x WHERE x.binding_id=b.id AND x.action='abandon') OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events x WHERE x.binding_id=b.id AND x.action='withdrawn') THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM auth.users WHERE id IN(p_recipient,c.student_id) ORDER BY id FOR SHARE;
 IF p_role='parent' THEN
  PERFORM 1 FROM public.parent_links WHERE id=p_link AND parent_id=p_recipient AND student_id=c.student_id FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 END IF;
 IF NOT schoolnet_private.r25_family_recipient_current(c.school_id,c.school_year_id,c.class_id,c.student_id,p_recipient,p_role,p_link) THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_r25_family_grants g WHERE g.binding_id=b.id AND g.recipient_id=p_recipient) THEN RAISE EXCEPTION 'R25_FAMILY_GRANT_EXISTS' USING ERRCODE='PT409';END IF;
 stamp:=clock_timestamp(); deadline:=least(stamp+make_interval(days=>p_days),ps.valid_until);
 IF deadline<=stamp THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 INSERT INTO schoolnet_private.school_bulletin_r25_family_grants(binding_id,recipient_id,recipient_role,parent_link_id,actor_id,reason,valid_from,valid_until)
 VALUES(b.id,p_recipient,p_role,p_link,auth.uid(),why,stamp,deadline) RETURNING id INTO result;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN result;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_family_grant(uuid,uuid,uuid,text,uuid,integer,text) FROM PUBLIC,anon,authenticated,service_role;

-- Revocation is independent of expiry, roster changes, and document state.
-- Permit emergency revocation even for an inactive school. No grant is renewed
-- or overwritten. A new specimen/explicit decision is required for regrant.
CREATE FUNCTION schoolnet_private.r25_family_revoke(p_school uuid,p_grant uuid,p_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET lock_timeout='2s' AS $f$
DECLARE g schoolnet_private.school_bulletin_r25_family_grants%ROWTYPE; z schoolnet_private.school_bulletin_r25_family_revocations%ROWTYPE; why text:=btrim(p_reason);
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.s4g6b25_session(true);
 PERFORM 1 FROM auth.users WHERE id=auth.uid() AND email_confirmed_at IS NOT NULL AND NOT coalesce(is_anonymous,false) FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM public.profiles WHERE id=auth.uid() AND role::text='admin' FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 IF why IS NULL OR char_length(why) NOT BETWEEN 5 AND 500 THEN RAISE EXCEPTION 'R25_FAMILY_GRANT_INVALID' USING ERRCODE='22023';END IF;
 PERFORM 1 FROM public.schoolnet_schools WHERE id=p_school FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 SELECT g0.* INTO g FROM schoolnet_private.school_bulletin_r25_family_grants g0 JOIN schoolnet_private.school_bulletin_publication_bindings b0 ON b0.id=g0.binding_id WHERE g0.id=p_grant AND b0.school_id=p_school;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 SELECT * INTO z FROM schoolnet_private.school_bulletin_r25_family_revocations WHERE grant_id=g.id;
 IF FOUND THEN
  IF z.actor_id IS DISTINCT FROM auth.uid() OR z.reason IS DISTINCT FROM why THEN RAISE EXCEPTION 'R25_FAMILY_REVOKED' USING ERRCODE='PT409';END IF;
  RETURN jsonb_build_object('revoked',true,'replayed',true);
 END IF;
 INSERT INTO schoolnet_private.school_bulletin_r25_family_revocations(grant_id,actor_id,reason) VALUES(g.id,auth.uid(),why);
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN jsonb_build_object('revoked',true,'replayed',false);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_family_revoke(uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;

-- One statement snapshot for publication, immutable evidence, account, school,
-- recipient link, enrollment, grant and Storage metadata. Only auth.uid().
-- Published evidence stays frozen; no recomputation as the family and no
-- dependence on a teacher's continuing appointment after publication.
-- Expiration/closure of the bounded specimen, suspension, withdrawal, removal
-- of recipient rights or link and changed storage all fail closed.
-- The point lookup joins 17 relations by immutable IDs. Preserve explicit
-- join order starting at the requested case; prevent expensive planner search
-- and JIT compilation for this small, security-sensitive read. Function-local
-- settings only: do not raise statement_timeout or change database defaults.
CREATE FUNCTION schoolnet_private.r25_family_manifest(p_case uuid,p_publication uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET join_collapse_limit=1 SET from_collapse_limit=1 SET jit=off AS $f$
 SELECT jsonb_build_object('caseId',c.id,'publicationId',e.id,'revision',b.document_revision,
 'schoolId',c.school_id,'schoolYearId',c.school_year_id,'classId',c.class_id,'periodId',c.period_id,
 'sourceDigest',p.source_digest,'sha256',p.pdf_sha256,'bytes',p.bytes,'fingerprint',p.object_fingerprint,
 'schoolName',school.name,'schoolYearName',yr.name,'className',klass.name,'periodName',gp.name,
 'studentName',child.full_name,'publishedAt',e.created_at,'specimenOnly',true)
 FROM schoolnet_private.school_bulletin_v2_cases c
 JOIN schoolnet_private.school_bulletin_publication_bindings b ON b.case_id=c.id AND b.school_id=c.school_id AND b.case_version=c.row_version AND b.document_revision=c.document_revision AND b.snapshot_id=c.snapshot_id AND b.requester_id=c.requester_id AND b.approver_id=c.approver_id
 JOIN schoolnet_private.school_bulletin_r25_pedagogical_scopes ps ON ps.id=c.r25_scope_id AND ps.school_id=c.school_id AND ps.configuration_id=b.configuration_id AND ps.school_year_id=c.school_year_id AND ps.class_id=c.class_id AND ps.period_id=c.period_id AND ps.student_id=c.student_id AND ps.teacher_id=c.requester_id AND ps.approver_id=c.approver_id AND ps.valid_from<=statement_timestamp() AND ps.valid_until>statement_timestamp()
 JOIN schoolnet_private.school_bulletin_publication_config_versions cv ON cv.id=b.configuration_id AND cv.school_id=b.school_id AND schoolnet_private.r25_actor_matrix(cv.mode,b.requester_id,b.approver_id,b.authorizer_id,b.publisher_id)
 JOIN schoolnet_private.school_bulletin_r25_family_grants g ON g.binding_id=b.id AND g.recipient_id=auth.uid() AND g.valid_from<=statement_timestamp() AND g.valid_until>statement_timestamp() AND g.valid_until<=ps.valid_until
 JOIN public.schoolnet_schools school ON school.id=c.school_id AND school.status='active'
 JOIN public.school_years yr ON yr.id=c.school_year_id
 JOIN public.classes klass ON klass.id=c.class_id AND klass.school_id=c.school_id AND klass.school_year_id=c.school_year_id AND klass.learning_context='school'
 JOIN schoolnet_private.school_grading_periods gp ON gp.id=c.period_id AND gp.school_id=c.school_id AND gp.school_year_id=c.school_year_id
 JOIN public.profiles child ON child.id=c.student_id AND child.role::text='student'
 JOIN schoolnet_private.school_bulletin_publication_final_events e ON e.binding_id=b.id AND e.id=p_publication AND e.action='published' AND e.actor_id=b.approver_id
 JOIN schoolnet_private.school_bulletin_publication_pending_events p ON p.id=e.request_id AND p.binding_id=b.id AND p.action='request' AND p.actor_id=b.publisher_id
 JOIN schoolnet_private.school_bulletin_publication_pending_events au ON au.id=p.previous_event_id AND au.binding_id=b.id AND au.action='authorize' AND au.actor_id=b.authorizer_id AND au.sequence_no+1=p.sequence_no AND (au.artifact_id,au.visa_id,au.pdf_sha256,au.bytes,au.source_digest,au.object_fingerprint)=(p.artifact_id,p.visa_id,p.pdf_sha256,p.bytes,p.source_digest,p.object_fingerprint)
 JOIN schoolnet_private.school_bulletin_publication_windows win ON win.binding_id=b.id AND p.created_at>=win.valid_from AND e.created_at<=win.valid_until AND win.valid_until<=ps.valid_until
 JOIN schoolnet_private.school_bulletin_publication_receipts rr ON rr.id=e.receipt_id AND rr.binding_id=b.id AND rr.request_id=p.id AND rr.actor_id=e.actor_id AND rr.operation_key=e.operation_key AND rr.pdf_sha256=p.pdf_sha256 AND rr.bytes=p.bytes AND rr.created_at>=p.created_at AND e.created_at>=rr.created_at AND e.created_at<=rr.expires_at AND e.created_at<=p.expires_at
 JOIN schoolnet_private.school_bulletin_v2_snapshots snap ON snap.id=c.snapshot_id AND snap.school_id=c.school_id AND snap.r25_scope_id=ps.id AND snap.school_year_id=c.school_year_id AND snap.class_id=c.class_id AND snap.period_id=c.period_id AND snap.student_id=c.student_id AND snap.document_revision=b.document_revision AND snap.source_digest=p.source_digest AND snap.source_digest=encode(sha256(convert_to(snap.source_projection::text,'UTF8')),'hex') AND snap.source_projection->'professional'->>'format'='SCHOOLNET_PROFESSIONAL_A4_V1' AND snap.source_projection->'professional'->'pilotOnly'='true'::jsonb
 JOIN schoolnet_private.school_bulletin_v2_pdf_artifacts a ON a.id=p.artifact_id AND a.r25_scope_id=ps.id AND a.case_id=c.id AND a.school_id=c.school_id AND a.snapshot_id=snap.id AND a.document_revision=b.document_revision AND a.prepared_case_version=b.case_version AND a.prepared_by=b.approver_id AND a.status='prepared' AND a.bucket_id='schoolnet-v2-pilot-private-pdf' AND (a.pdf_sha256,a.bytes,a.source_digest,a.object_fingerprint)=(p.pdf_sha256,p.bytes,p.source_digest,p.object_fingerprint)
 JOIN schoolnet_private.school_bulletin_v2_pilot_visas v ON v.id=p.visa_id AND v.r25_scope_id=ps.id AND v.artifact_id=a.id AND v.actor_id=b.approver_id AND v.case_version=b.case_version AND v.pdf_sha256=p.pdf_sha256
 WHERE c.id=p_case AND c.state='approved'
 AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_r25_family_revocations z WHERE z.grant_id=g.id)
 AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_r25_scope_closures z WHERE z.scope_id=ps.id)
 AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events x WHERE x.binding_id=b.id AND x.action='withdrawn')
 AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_pending_events x WHERE x.binding_id=b.id AND x.sequence_no>p.sequence_no)
 AND cv.id=(SELECT x.id FROM schoolnet_private.school_bulletin_publication_config_versions x WHERE x.school_id=c.school_id ORDER BY x.version DESC LIMIT 1)
 AND schoolnet_private.r25_family_recipient_current(c.school_id,c.school_year_id,c.class_id,c.student_id,g.recipient_id,g.recipient_role,g.parent_link_id)
 AND a.object_path=schoolnet_private.r25_pdf_path(c,p.source_digest,p.pdf_sha256)
 AND schoolnet_private.s4g6b_object_fingerprint(a.object_path,a.bytes)=p.object_fingerprint;
$f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_family_manifest(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- The eventual gateway calls this with the ORIGINAL caller JWT, both before
-- and after object I/O. No URL or Storage path returned to the client.
CREATE FUNCTION schoolnet_private.r25_family_download_proof(p_case uuid,p_publication uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE proof jsonb;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 proof:=schoolnet_private.r25_family_manifest(p_case,p_publication);
 IF proof IS NULL THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN proof-ARRAY['schoolName','schoolYearName','className','periodName','studentName','publishedAt'];
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_family_download_proof(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_family_list()
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE result jsonb; who uuid:=auth.uid();
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 IF NOT EXISTS(SELECT 1 FROM public.profiles p JOIN auth.users u ON u.id=p.id WHERE p.id=who AND p.role::text IN ('parent','student') AND u.deleted_at IS NULL AND (u.banned_until IS NULL OR u.banned_until<clock_timestamp()) AND NOT coalesce(u.is_anonymous,false) AND u.email_confirmed_at IS NOT NULL) THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 -- A materialized result prevents expansion of the expensive manifest call
 -- into the NULL filter, aggregate sort keys and aggregate argument. Exactly
 -- the same caller-specific candidates and predicates; one proof per row.
 WITH manifests AS MATERIALIZED (
  SELECT schoolnet_private.r25_family_manifest(b.case_id,e.id) AS j
  FROM schoolnet_private.school_bulletin_r25_family_grants g
  JOIN schoolnet_private.school_bulletin_publication_bindings b ON b.id=g.binding_id
  JOIN schoolnet_private.school_bulletin_publication_final_events e ON e.binding_id=b.id AND e.action='published'
  WHERE g.recipient_id=who AND g.valid_until>statement_timestamp()
  AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_r25_family_revocations z WHERE z.grant_id=g.id)
 )
 SELECT coalesce(jsonb_agg(j ORDER BY j->>'publishedAt' DESC,j->>'caseId'),'[]'::jsonb) INTO result
 FROM manifests WHERE j IS NOT NULL;
 PERFORM schoolnet_private.s4g6b25_session(false);
 -- Family screen only needs safe labels and document reference, not digests or scope identifiers.
 RETURN coalesce((SELECT jsonb_agg(j-ARRAY['schoolId','schoolYearId','classId','periodId','sourceDigest','sha256','fingerprint'] ORDER BY j->>'publishedAt' DESC,j->>'caseId') FROM jsonb_array_elements(result) j),'[]'::jsonb);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_family_list() FROM PUBLIC,anon,authenticated,service_role;

-- Internal post-I/O check. Gateway must compare with its pre-I/O proof,
-- verify bytes itself, then respond private/no-store; never return bytes
-- from SQL or expose the service key. No API or Edge is installed here.
CREATE FUNCTION schoolnet_private.r25_family_verify_bytes(p_case uuid,p_publication uuid,p_before jsonb,p_content bytea)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE current_proof jsonb;
BEGIN
 current_proof:=schoolnet_private.r25_family_download_proof(p_case,p_publication);
 IF p_before IS DISTINCT FROM current_proof OR NOT schoolnet_private.s4g6c_verify_pdf_bytes(p_content,(current_proof->>'bytes')::integer,current_proof->>'sha256') THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 RETURN current_proof;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_family_verify_bytes(uuid,uuid,jsonb,bytea) FROM PUBLIC,anon,authenticated,service_role;
-- G4: outer COMMIT


-- G4 CHECKPOINT 27 / 26aae9f8bbe8081209a5f136a3408d2c7fd7d9dc / supabase/proposals/r25d2a_operator_command_CANDIDATE_ONLY.sql
-- R2.5-D.2-A CANDIDATE ONLY. Atomic simplified publication and operator controls.
-- No public RPC, hosted grant or deployable worker.
-- G4: outer BEGIN
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';
-- Preserve the original receipt checks. The shared implementation has no
-- EXECUTE grants; the original service-only entrypoint retains its guard.
CREATE FUNCTION schoolnet_private.r25_issue_receipt_core(p_school uuid,p_binding uuid,p_request uuid,p_actor uuid,p_session uuid,p_exp bigint,p_key uuid,p_content bytea)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; p schoolnet_private.school_bulletin_publication_pending_events%ROWTYPE; deadline timestamptz; stamped timestamptz; sess_end timestamptz; receipt uuid;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 IF p_key IS NULL OR p_actor IS NULL OR p_session IS NULL OR p_exp IS NULL OR p_exp<=extract(epoch FROM clock_timestamp()) OR p_exp>extract(epoch FROM clock_timestamp()+interval '24 hours') OR p_content IS NULL OR octet_length(p_content) NOT BETWEEN 500 AND 1048576 THEN RAISE EXCEPTION 'R25_RECEIPT_DENIED' USING ERRCODE='42501';END IF;
 SELECT s.not_after INTO sess_end FROM auth.sessions s JOIN auth.users u ON u.id=s.user_id WHERE s.id=p_session AND s.user_id=p_actor AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) AND u.deleted_at IS NULL AND (u.banned_until IS NULL OR u.banned_until<clock_timestamp()) AND NOT coalesce(u.is_anonymous,false) AND u.email_confirmed_at IS NOT NULL FOR SHARE OF s,u;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_RECEIPT_DENIED' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM public.schoolnet_schools WHERE id=p_school AND status='active' FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_RECEIPT_DENIED' USING ERRCODE='42501';END IF;
 SELECT * INTO b FROM schoolnet_private.school_bulletin_publication_bindings WHERE id=p_binding AND school_id=p_school AND approver_id=p_actor;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_RECEIPT_DENIED' USING ERRCODE='42501';END IF;
 p:=schoolnet_private.r25_final_request(b.id,p_request);
 IF NOT schoolnet_private.s4g6c_verify_pdf_bytes(p_content,p.bytes,p.pdf_sha256) THEN RAISE EXCEPTION 'R25_FILE_MISMATCH' USING ERRCODE='PT409';END IF;
 stamped:=clock_timestamp();deadline:=least(stamped+interval '90 seconds',p.expires_at,to_timestamp(p_exp),coalesce(sess_end,stamped+interval '90 seconds'));
 IF deadline<=stamped THEN RAISE EXCEPTION 'R25_RECEIPT_DENIED' USING ERRCODE='42501';END IF;
 INSERT INTO schoolnet_private.school_bulletin_publication_receipts(binding_id,request_id,actor_id,session_id,operation_key,pdf_sha256,bytes,created_at,expires_at)
 VALUES(b.id,p.id,p_actor,p_session,p_key,p.pdf_sha256,p.bytes,stamped,deadline) RETURNING id INTO receipt;
 RETURN receipt;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_issue_receipt_core(uuid,uuid,uuid,uuid,uuid,bigint,uuid,bytea) FROM PUBLIC,anon,authenticated,service_role;
CREATE OR REPLACE FUNCTION schoolnet_private.r25_issue_receipt(p_school uuid,p_binding uuid,p_request uuid,p_actor uuid,p_session uuid,p_exp bigint,p_key uuid,p_content bytea)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 IF auth.jwt()->>'role' IS DISTINCT FROM 'service_role' THEN RAISE EXCEPTION 'R25_RECEIPT_DENIED' USING ERRCODE='42501';END IF;
 RETURN schoolnet_private.r25_issue_receipt_core(p_school,p_binding,p_request,p_actor,p_session,p_exp,p_key,p_content);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_issue_receipt(uuid,uuid,uuid,uuid,uuid,bigint,uuid,bytea) FROM PUBLIC,anon,authenticated,service_role;

CREATE TABLE schoolnet_private.school_bulletin_r25_simplified_commands (
 binding_id uuid PRIMARY KEY REFERENCES schoolnet_private.school_bulletin_publication_bindings(id) ON DELETE RESTRICT,
 operation_key uuid NOT NULL,
 actor_id uuid NOT NULL REFERENCES public.profiles(id),
 session_id uuid NOT NULL,
 expected_previous uuid,
 pdf_sha256 text NOT NULL CHECK(pdf_sha256~'^[0-9a-f]{64}$'),
 publication_id uuid NOT NULL UNIQUE,
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 FOREIGN KEY(binding_id,expected_previous) REFERENCES schoolnet_private.school_bulletin_publication_pending_events(binding_id,id),
 FOREIGN KEY(binding_id,publication_id) REFERENCES schoolnet_private.school_bulletin_publication_final_events(binding_id,id)
);
ALTER TABLE schoolnet_private.school_bulletin_r25_simplified_commands ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE schoolnet_private.school_bulletin_r25_simplified_commands FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER r25_simplified_immutable BEFORE UPDATE OR DELETE ON schoolnet_private.school_bulletin_r25_simplified_commands FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_config_immutable();
CREATE TRIGGER r25_simplified_no_truncate BEFORE TRUNCATE ON schoolnet_private.school_bulletin_r25_simplified_commands FOR EACH STATEMENT EXECUTE FUNCTION schoolnet_private.r25_config_immutable();

-- Future trusted worker only: actual Storage bytes and independently verified
-- original JWT. Never expose this byte-taking function as a browser RPC.
CREATE FUNCTION schoolnet_private.r25_publish_simplified(p_school uuid,p_case uuid,p_binding uuid,p_previous uuid,p_sha text,p_key uuid,p_content bytea)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; prev schoolnet_private.school_bulletin_publication_pending_events%ROWTYPE; published schoolnet_private.school_bulletin_publication_final_events%ROWTYPE; saved schoolnet_private.school_bulletin_r25_simplified_commands%ROWTYPE;
 config_mode text; proof jsonb; result jsonb; receipt uuid; request_id uuid; predecessor uuid; sid uuid; token_exp bigint; auth_key uuid; req_key uuid;
BEGIN
 IF p_key IS NULL OR p_sha IS NULL OR p_sha!~'^[0-9a-f]{64}$' OR p_content IS NULL OR octet_length(p_content) NOT BETWEEN 500 AND 1048576 THEN RAISE EXCEPTION 'R25_SIMPLE_INVALID' USING ERRCODE='22023';END IF;
 PERFORM schoolnet_private.r25_require_binding_actor(p_school,p_case,p_binding,'finalize');
 SELECT * INTO STRICT b FROM schoolnet_private.school_bulletin_publication_bindings WHERE id=p_binding;
 SELECT mode INTO config_mode FROM schoolnet_private.school_bulletin_publication_config_versions WHERE id=b.configuration_id AND school_id=b.school_id;
 IF config_mode IS DISTINCT FROM 'simplified' OR b.document_revision<>1 OR b.approver_id IS DISTINCT FROM b.authorizer_id OR b.approver_id IS DISTINCT FROM b.publisher_id THEN RAISE EXCEPTION 'R25_SIMPLE_MODE_DENIED' USING ERRCODE='42501';END IF;
 sid:=(auth.jwt()->>'session_id')::uuid;token_exp:=(auth.jwt()->>'exp')::bigint;
 proof:=schoolnet_private.r25_pending_evidence(b.id,p_sha);
 IF NOT schoolnet_private.s4g6c_verify_pdf_bytes(p_content,(proof->>'bytes')::integer,p_sha) THEN RAISE EXCEPTION 'R25_FILE_MISMATCH' USING ERRCODE='PT409';END IF;
 SELECT * INTO saved FROM schoolnet_private.school_bulletin_r25_simplified_commands x WHERE x.binding_id=b.id;
 IF FOUND THEN
  IF saved.operation_key IS DISTINCT FROM p_key OR saved.actor_id IS DISTINCT FROM auth.uid() OR saved.session_id IS DISTINCT FROM sid OR saved.expected_previous IS DISTINCT FROM p_previous OR saved.pdf_sha256 IS DISTINCT FROM p_sha OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events x WHERE x.binding_id=b.id AND x.action='withdrawn') THEN RAISE EXCEPTION 'R25_SIMPLE_REPLAY_CONFLICT' USING ERRCODE='PT409';END IF;
  SELECT * INTO published FROM schoolnet_private.school_bulletin_publication_final_events x WHERE x.id=saved.publication_id AND x.binding_id=b.id AND x.action='published' AND x.actor_id=auth.uid() AND x.operation_key=p_key;
  IF NOT FOUND THEN RAISE EXCEPTION 'R25_SIMPLE_REPLAY_CONFLICT' USING ERRCODE='PT409';END IF;
  PERFORM schoolnet_private.r25_live_source_check(b.id,published.request_id);
  PERFORM schoolnet_private.s4g6b25_session(false);
  RETURN jsonb_build_object('bindingId',b.id,'caseId',b.case_id,'eventId',published.id,'action','published','replayed',true);
 END IF;
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events x WHERE x.binding_id=b.id) THEN RAISE EXCEPTION 'R25_FINAL_TERMINAL' USING ERRCODE='PT409';END IF;
 SELECT * INTO prev FROM schoolnet_private.school_bulletin_publication_pending_events x WHERE x.binding_id=b.id ORDER BY sequence_no DESC LIMIT 1;
 IF prev.id IS DISTINCT FROM p_previous OR prev.action='abandon' THEN RAISE EXCEPTION 'R25_TRANSITION_CHANGED' USING ERRCODE='PT409';END IF;
 auth_key:=md5('SCHOOLNET:R25:authorize:'||p_key::text)::uuid;
 req_key:=md5('SCHOOLNET:R25:request:'||p_key::text)::uuid;
 IF auth_key=p_key OR req_key=p_key OR auth_key=req_key THEN RAISE EXCEPTION 'R25_SIMPLE_INVALID' USING ERRCODE='22023';END IF;
 predecessor:=prev.id;
 IF prev.id IS NULL OR prev.action='cancel' THEN
  result:=schoolnet_private.r25_pending_transition(p_school,p_case,b.id,'authorize',predecessor,auth_key,p_sha,NULL);
  predecessor:=(result->>'eventId')::uuid;
 END IF;
 IF prev.id IS NULL OR prev.action IN ('cancel','authorize') THEN
  result:=schoolnet_private.r25_pending_transition(p_school,p_case,b.id,'request',predecessor,req_key,p_sha,NULL);
  request_id:=(result->>'eventId')::uuid;
 ELSIF prev.action='request' THEN
  IF prev.pdf_sha256 IS DISTINCT FROM p_sha THEN RAISE EXCEPTION 'R25_EVIDENCE_CHANGED' USING ERRCODE='PT409';END IF;
  request_id:=prev.id;
 ELSE RAISE EXCEPTION 'R25_TRANSITION_ORDER' USING ERRCODE='PT409';END IF;
 receipt:=schoolnet_private.r25_issue_receipt_core(p_school,b.id,request_id,auth.uid(),sid,token_exp,p_key,p_content);
 result:=schoolnet_private.r25_finalize(p_school,p_case,b.id,receipt,p_key,p_content);
 INSERT INTO schoolnet_private.school_bulletin_r25_simplified_commands(binding_id,operation_key,actor_id,session_id,expected_previous,pdf_sha256,publication_id)
 VALUES(b.id,p_key,auth.uid(),sid,p_previous,p_sha,(result->>'eventId')::uuid);
 RETURN jsonb_build_object('bindingId',b.id,'caseId',b.case_id,'eventId',result->>'eventId','action','published','replayed',false);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_publish_simplified(uuid,uuid,uuid,uuid,text,uuid,bytea) FROM PUBLIC,anon,authenticated,service_role;

-- Operator snapshot for one exact nominated binding. No raw dossier or path.
-- Read uses the same school lock order as writes. Finalization independently
-- recomputes the live source; this snapshot never represents a final decision.
CREATE FUNCTION schoolnet_private.r25_operator_controls(p_school uuid,p_case uuid,p_binding uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; cv schoolnet_private.school_bulletin_publication_config_versions%ROWTYPE; prev schoolnet_private.school_bulletin_publication_pending_events%ROWTYPE; final_event schoolnet_private.school_bulletin_publication_final_events%ROWTYPE; win schoolnet_private.school_bulletin_publication_windows%ROWTYPE;
 a schoolnet_private.school_bulletin_v2_pdf_artifacts%ROWTYPE; proof jsonb; role_action text; who uuid:=auth.uid(); guard_ok boolean:=false; window_ok boolean:=false; pending_ok boolean:=false;
 state text; can_publish boolean:=false; can_authorize boolean:=false; can_request boolean:=false; can_finalize boolean:=false; can_cancel boolean:=false; can_withdraw boolean:=false;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 IF schoolnet_private.r25_config_scope(p_school,false,true) IS DISTINCT FROM 'school_admin' THEN RAISE EXCEPTION 'R25_OPERATOR_DENIED' USING ERRCODE='42501';END IF;
 SELECT * INTO b FROM schoolnet_private.school_bulletin_publication_bindings x WHERE x.id=p_binding AND x.school_id=p_school AND x.case_id=p_case AND who IN(x.approver_id,x.authorizer_id,x.publisher_id) AND x.document_revision=1;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_OPERATOR_DENIED' USING ERRCODE='42501';END IF;
 IF who=b.approver_id THEN PERFORM schoolnet_private.r25_membership(b.school_id,who,b.approver_membership_id,b.approver_assigned_at);role_action:='finalize';
 ELSIF who=b.authorizer_id THEN PERFORM schoolnet_private.r25_membership(b.school_id,who,b.authorizer_membership_id,b.authorizer_assigned_at);role_action:='authorize';
 ELSE PERFORM schoolnet_private.r25_membership(b.school_id,who,b.publisher_membership_id,b.publisher_assigned_at);role_action:='request';END IF;
 SELECT * INTO STRICT c FROM schoolnet_private.school_bulletin_v2_cases x WHERE x.id=b.case_id AND x.school_id=b.school_id AND x.r25_scope_id IS NOT NULL FOR UPDATE;
 SELECT * INTO STRICT cv FROM schoolnet_private.school_bulletin_publication_config_versions x WHERE x.id=b.configuration_id AND x.school_id=b.school_id;
 IF NOT schoolnet_private.r25_actor_matrix(cv.mode,b.requester_id,b.approver_id,b.authorizer_id,b.publisher_id) THEN RAISE EXCEPTION 'R25_OPERATOR_DENIED' USING ERRCODE='42501';END IF;
 SELECT * INTO prev FROM schoolnet_private.school_bulletin_publication_pending_events x WHERE x.binding_id=b.id ORDER BY sequence_no DESC LIMIT 1;
 SELECT * INTO final_event FROM schoolnet_private.school_bulletin_publication_final_events x WHERE x.binding_id=b.id ORDER BY CASE x.action WHEN 'withdrawn' THEN 1 ELSE 0 END DESC LIMIT 1;
 SELECT * INTO win FROM schoolnet_private.school_bulletin_publication_windows x WHERE x.binding_id=b.id;
 state:=CASE WHEN final_event.id IS NOT NULL THEN final_event.action WHEN prev.action='abandon' THEN 'abandoned' WHEN prev.action='request' THEN 'requested' WHEN prev.action='authorize' THEN 'authorized' WHEN prev.action='cancel' THEN 'cancelled' ELSE 'ready' END;
 IF final_event.action='published' AND who=b.publisher_id THEN
  PERFORM schoolnet_private.r25_membership(b.school_id,who,b.publisher_membership_id,b.publisher_assigned_at);can_withdraw:=true;
 END IF;
 IF final_event.id IS NULL AND state<>'abandoned' THEN
  BEGIN
   PERFORM schoolnet_private.r25_require_binding_actor(p_school,p_case,b.id,role_action);guard_ok:=true;
  EXCEPTION WHEN insufficient_privilege OR SQLSTATE 'PT409' THEN guard_ok:=false;
  END;
  window_ok:=coalesce(win.valid_from<=clock_timestamp() AND win.valid_until>clock_timestamp(),false);
  pending_ok:=coalesce(prev.expires_at>clock_timestamp(),false);
  IF guard_ok AND window_ok THEN
   SELECT * INTO a FROM schoolnet_private.school_bulletin_v2_pdf_artifacts x WHERE x.case_id=b.case_id AND x.school_id=b.school_id AND x.snapshot_id=b.snapshot_id AND x.document_revision=b.document_revision AND x.r25_scope_id=c.r25_scope_id;
   IF FOUND THEN
    BEGIN proof:=schoolnet_private.r25_pending_evidence(b.id,a.pdf_sha256);
    EXCEPTION WHEN insufficient_privilege OR SQLSTATE 'PT409' THEN proof:=NULL;
    END;
   END IF;
   can_cancel:=who=b.authorizer_id AND state IN ('authorized','requested');
   IF proof IS NOT NULL THEN
    can_authorize:=cv.mode='advanced' AND who=b.authorizer_id AND state IN ('ready','cancelled');
    can_request:=cv.mode='advanced' AND who=b.publisher_id AND state='authorized' AND pending_ok AND prev.pdf_sha256=proof->>'sha256';
    can_finalize:=cv.mode='advanced' AND who=b.approver_id AND state='requested' AND pending_ok AND prev.pdf_sha256=proof->>'sha256';
    can_publish:=cv.mode='simplified' AND who=b.approver_id AND (state IN ('ready','cancelled') OR (state IN ('authorized','requested') AND pending_ok AND prev.pdf_sha256=proof->>'sha256'));
   END IF;
  END IF;
 END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN jsonb_build_object('schoolId',b.school_id,'caseId',b.case_id,'bindingId',b.id,'configurationId',cv.id,'configurationVersion',cv.version,'caseVersion',b.case_version,'revision',b.document_revision,'mode',cv.mode,'status',state,'latestPendingId',prev.id,'publicationId',final_event.id,'windowUntil',win.valid_until,'pendingUntil',prev.expires_at,'sha256',proof->>'sha256','bytes',(proof->>'bytes')::integer,'specimenOnly',true,'capabilities',jsonb_build_object('publish',can_publish,'authorize',can_authorize,'request',can_request,'finalize',can_finalize,'cancel',can_cancel,'withdraw',can_withdraw));
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_operator_controls(uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
-- G4: outer COMMIT


-- G4 CHECKPOINT 28 / 8383ae923bfb25adecde013e18902e73b4d12d0c / supabase/proposals/r25f2c2c3a_revision_publication_controls_CANDIDATE_ONLY.sql
-- Companion: install after D2A and C3A. Core R2 publication can be exercised
-- internally, but family reads and existing operator/API/Edge remain R1 only.
-- G4: outer BEGIN
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='60s';
CREATE OR REPLACE FUNCTION schoolnet_private.r25_publish_simplified(p_school uuid,p_case uuid,p_binding uuid,p_previous uuid,p_sha text,p_key uuid,p_content bytea)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; prev schoolnet_private.school_bulletin_publication_pending_events%ROWTYPE; published schoolnet_private.school_bulletin_publication_final_events%ROWTYPE; saved schoolnet_private.school_bulletin_r25_simplified_commands%ROWTYPE;
 config_mode text; proof jsonb; result jsonb; receipt uuid; request_id uuid; predecessor uuid; sid uuid; token_exp bigint; auth_key uuid; req_key uuid;
BEGIN
 IF p_key IS NULL OR p_sha IS NULL OR p_sha!~'^[0-9a-f]{64}$' OR p_content IS NULL OR octet_length(p_content) NOT BETWEEN 500 AND 1048576 THEN RAISE EXCEPTION 'R25_SIMPLE_INVALID' USING ERRCODE='22023';END IF;
 PERFORM schoolnet_private.r25_require_binding_actor(p_school,p_case,p_binding,'finalize');
 SELECT * INTO STRICT b FROM schoolnet_private.school_bulletin_publication_bindings WHERE id=p_binding;
 SELECT mode INTO config_mode FROM schoolnet_private.school_bulletin_publication_config_versions WHERE id=b.configuration_id AND school_id=b.school_id;
 IF config_mode IS DISTINCT FROM 'simplified' OR b.document_revision NOT BETWEEN 1 AND 50 OR b.approver_id IS DISTINCT FROM b.authorizer_id OR b.approver_id IS DISTINCT FROM b.publisher_id THEN RAISE EXCEPTION 'R25_SIMPLE_MODE_DENIED' USING ERRCODE='42501';END IF;
 sid:=(auth.jwt()->>'session_id')::uuid;token_exp:=(auth.jwt()->>'exp')::bigint;
 proof:=schoolnet_private.r25_pending_evidence(b.id,p_sha);
 IF NOT schoolnet_private.s4g6c_verify_pdf_bytes(p_content,(proof->>'bytes')::integer,p_sha) THEN RAISE EXCEPTION 'R25_FILE_MISMATCH' USING ERRCODE='PT409';END IF;
 SELECT * INTO saved FROM schoolnet_private.school_bulletin_r25_simplified_commands x WHERE x.binding_id=b.id;
 IF FOUND THEN
  IF saved.operation_key IS DISTINCT FROM p_key OR saved.actor_id IS DISTINCT FROM auth.uid() OR saved.session_id IS DISTINCT FROM sid OR saved.expected_previous IS DISTINCT FROM p_previous OR saved.pdf_sha256 IS DISTINCT FROM p_sha OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events x WHERE x.binding_id=b.id AND x.action='withdrawn') THEN RAISE EXCEPTION 'R25_SIMPLE_REPLAY_CONFLICT' USING ERRCODE='PT409';END IF;
  SELECT * INTO published FROM schoolnet_private.school_bulletin_publication_final_events x WHERE x.id=saved.publication_id AND x.binding_id=b.id AND x.action='published' AND x.actor_id=auth.uid() AND x.operation_key=p_key;
  IF NOT FOUND THEN RAISE EXCEPTION 'R25_SIMPLE_REPLAY_CONFLICT' USING ERRCODE='PT409';END IF;
  PERFORM schoolnet_private.r25_live_source_check(b.id,published.request_id);
  PERFORM schoolnet_private.s4g6b25_session(false);
  RETURN jsonb_build_object('bindingId',b.id,'caseId',b.case_id,'eventId',published.id,'action','published','replayed',true);
 END IF;
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events x WHERE x.binding_id=b.id) THEN RAISE EXCEPTION 'R25_FINAL_TERMINAL' USING ERRCODE='PT409';END IF;
 SELECT * INTO prev FROM schoolnet_private.school_bulletin_publication_pending_events x WHERE x.binding_id=b.id ORDER BY sequence_no DESC LIMIT 1;
 IF prev.id IS DISTINCT FROM p_previous OR prev.action='abandon' THEN RAISE EXCEPTION 'R25_TRANSITION_CHANGED' USING ERRCODE='PT409';END IF;
 auth_key:=md5('SCHOOLNET:R25:authorize:'||p_key::text)::uuid;
 req_key:=md5('SCHOOLNET:R25:request:'||p_key::text)::uuid;
 IF auth_key=p_key OR req_key=p_key OR auth_key=req_key THEN RAISE EXCEPTION 'R25_SIMPLE_INVALID' USING ERRCODE='22023';END IF;
 predecessor:=prev.id;
 IF prev.id IS NULL OR prev.action='cancel' THEN
  result:=schoolnet_private.r25_pending_transition(p_school,p_case,b.id,'authorize',predecessor,auth_key,p_sha,NULL);
  predecessor:=(result->>'eventId')::uuid;
 END IF;
 IF prev.id IS NULL OR prev.action IN ('cancel','authorize') THEN
  result:=schoolnet_private.r25_pending_transition(p_school,p_case,b.id,'request',predecessor,req_key,p_sha,NULL);
  request_id:=(result->>'eventId')::uuid;
 ELSIF prev.action='request' THEN
  IF prev.pdf_sha256 IS DISTINCT FROM p_sha THEN RAISE EXCEPTION 'R25_EVIDENCE_CHANGED' USING ERRCODE='PT409';END IF;
  request_id:=prev.id;
 ELSE RAISE EXCEPTION 'R25_TRANSITION_ORDER' USING ERRCODE='PT409';END IF;
 receipt:=schoolnet_private.r25_issue_receipt_core(p_school,b.id,request_id,auth.uid(),sid,token_exp,p_key,p_content);
 result:=schoolnet_private.r25_finalize(p_school,p_case,b.id,receipt,p_key,p_content);
 INSERT INTO schoolnet_private.school_bulletin_r25_simplified_commands(binding_id,operation_key,actor_id,session_id,expected_previous,pdf_sha256,publication_id)
 VALUES(b.id,p_key,auth.uid(),sid,p_previous,p_sha,(result->>'eventId')::uuid);
 RETURN jsonb_build_object('bindingId',b.id,'caseId',b.case_id,'eventId',result->>'eventId','action','published','replayed',false);
END $f$;
CREATE OR REPLACE FUNCTION schoolnet_private.r25_family_manifest(p_case uuid,p_publication uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET join_collapse_limit=1 SET from_collapse_limit=1 SET jit=off AS $f$
 SELECT jsonb_build_object('caseId',c.id,'publicationId',e.id,'revision',b.document_revision,
 'schoolId',c.school_id,'schoolYearId',c.school_year_id,'classId',c.class_id,'periodId',c.period_id,
 'sourceDigest',p.source_digest,'sha256',p.pdf_sha256,'bytes',p.bytes,'fingerprint',p.object_fingerprint,
 'schoolName',school.name,'schoolYearName',yr.name,'className',klass.name,'periodName',gp.name,
 'studentName',child.full_name,'publishedAt',e.created_at,'specimenOnly',true)
 FROM schoolnet_private.school_bulletin_v2_cases c
 JOIN schoolnet_private.school_bulletin_publication_bindings b ON b.case_id=c.id AND b.school_id=c.school_id AND b.case_version=c.row_version AND b.document_revision=c.document_revision AND b.snapshot_id=c.snapshot_id AND b.requester_id=c.requester_id AND b.approver_id=c.approver_id
 JOIN schoolnet_private.school_bulletin_r25_pedagogical_scopes ps ON ps.id=c.r25_scope_id AND ps.school_id=c.school_id AND ps.configuration_id=b.configuration_id AND ps.school_year_id=c.school_year_id AND ps.class_id=c.class_id AND ps.period_id=c.period_id AND ps.student_id=c.student_id AND ps.teacher_id=c.requester_id AND ps.approver_id=c.approver_id AND ps.valid_from<=statement_timestamp() AND ps.valid_until>statement_timestamp()
 JOIN schoolnet_private.school_bulletin_publication_config_versions cv ON cv.id=b.configuration_id AND cv.school_id=b.school_id AND schoolnet_private.r25_actor_matrix(cv.mode,b.requester_id,b.approver_id,b.authorizer_id,b.publisher_id)
 JOIN schoolnet_private.school_bulletin_r25_family_grants g ON g.binding_id=b.id AND g.recipient_id=auth.uid() AND g.valid_from<=statement_timestamp() AND g.valid_until>statement_timestamp() AND g.valid_until<=ps.valid_until
 JOIN public.schoolnet_schools school ON school.id=c.school_id AND school.status='active'
 JOIN public.school_years yr ON yr.id=c.school_year_id
 JOIN public.classes klass ON klass.id=c.class_id AND klass.school_id=c.school_id AND klass.school_year_id=c.school_year_id AND klass.learning_context='school'
 JOIN schoolnet_private.school_grading_periods gp ON gp.id=c.period_id AND gp.school_id=c.school_id AND gp.school_year_id=c.school_year_id
 JOIN public.profiles child ON child.id=c.student_id AND child.role::text='student'
 JOIN schoolnet_private.school_bulletin_publication_final_events e ON e.binding_id=b.id AND e.id=p_publication AND e.action='published' AND e.actor_id=b.approver_id
 JOIN schoolnet_private.school_bulletin_publication_pending_events p ON p.id=e.request_id AND p.binding_id=b.id AND p.action='request' AND p.actor_id=b.publisher_id
 JOIN schoolnet_private.school_bulletin_publication_pending_events au ON au.id=p.previous_event_id AND au.binding_id=b.id AND au.action='authorize' AND au.actor_id=b.authorizer_id AND au.sequence_no+1=p.sequence_no AND (au.artifact_id,au.visa_id,au.pdf_sha256,au.bytes,au.source_digest,au.object_fingerprint)=(p.artifact_id,p.visa_id,p.pdf_sha256,p.bytes,p.source_digest,p.object_fingerprint)
 JOIN schoolnet_private.school_bulletin_publication_windows win ON win.binding_id=b.id AND p.created_at>=win.valid_from AND e.created_at<=win.valid_until AND win.valid_until<=ps.valid_until
 JOIN schoolnet_private.school_bulletin_publication_receipts rr ON rr.id=e.receipt_id AND rr.binding_id=b.id AND rr.request_id=p.id AND rr.actor_id=e.actor_id AND rr.operation_key=e.operation_key AND rr.pdf_sha256=p.pdf_sha256 AND rr.bytes=p.bytes AND rr.created_at>=p.created_at AND e.created_at>=rr.created_at AND e.created_at<=rr.expires_at AND e.created_at<=p.expires_at
 JOIN schoolnet_private.school_bulletin_v2_snapshots snap ON snap.id=c.snapshot_id AND snap.school_id=c.school_id AND snap.r25_scope_id=ps.id AND snap.school_year_id=c.school_year_id AND snap.class_id=c.class_id AND snap.period_id=c.period_id AND snap.student_id=c.student_id AND snap.document_revision=b.document_revision AND snap.source_digest=p.source_digest AND snap.source_digest=encode(sha256(convert_to(snap.source_projection::text,'UTF8')),'hex') AND snap.source_projection->'professional'->>'format'='SCHOOLNET_PROFESSIONAL_A4_V1' AND snap.source_projection->'professional'->'pilotOnly'='true'::jsonb
 JOIN schoolnet_private.school_bulletin_v2_pdf_artifacts a ON a.id=p.artifact_id AND a.r25_scope_id=ps.id AND a.case_id=c.id AND a.school_id=c.school_id AND a.snapshot_id=snap.id AND a.document_revision=b.document_revision AND a.prepared_case_version=b.case_version AND a.prepared_by=b.approver_id AND a.status='prepared' AND a.bucket_id='schoolnet-v2-pilot-private-pdf' AND (a.pdf_sha256,a.bytes,a.source_digest,a.object_fingerprint)=(p.pdf_sha256,p.bytes,p.source_digest,p.object_fingerprint)
 JOIN schoolnet_private.school_bulletin_v2_pilot_visas v ON v.id=p.visa_id AND v.r25_scope_id=ps.id AND v.artifact_id=a.id AND v.actor_id=b.approver_id AND v.case_version=b.case_version AND v.pdf_sha256=p.pdf_sha256
 WHERE c.id=p_case AND c.state='approved' AND b.document_revision=1
 AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_r25_family_revocations z WHERE z.grant_id=g.id)
 AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_r25_scope_closures z WHERE z.scope_id=ps.id)
 AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events x WHERE x.binding_id=b.id AND x.action='withdrawn')
 AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_pending_events x WHERE x.binding_id=b.id AND x.sequence_no>p.sequence_no)
 AND cv.id=(SELECT x.id FROM schoolnet_private.school_bulletin_publication_config_versions x WHERE x.school_id=c.school_id ORDER BY x.version DESC LIMIT 1)
 AND schoolnet_private.r25_family_recipient_current(c.school_id,c.school_year_id,c.class_id,c.student_id,g.recipient_id,g.recipient_role,g.parent_link_id)
 AND a.object_path=schoolnet_private.r25_pdf_path(c,p.source_digest,p.pdf_sha256)
 AND schoolnet_private.s4g6b_object_fingerprint(a.object_path,a.bytes)=p.object_fingerprint;
$f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_publish_simplified(uuid,uuid,uuid,uuid,text,uuid,bytea),schoolnet_private.r25_family_manifest(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
-- G4: outer COMMIT


-- G4 CHECKPOINT 29 / 9df0c934cf97eb5063344f32c5760b4353b4b68d / supabase/proposals/r25f2c2c3b_revision_operator_controls_CANDIDATE_ONLY.sql
-- R2.5-F.2-C.2-C.3-B CANDIDATE ONLY. After C3A kernel/companion and D2A; exact nominated revision controls.
-- No hosted grants, migrations or activation.
-- G4: outer BEGIN
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='60s';
CREATE OR REPLACE FUNCTION schoolnet_private.r25_operator_controls(p_school uuid,p_case uuid,p_binding uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; cv schoolnet_private.school_bulletin_publication_config_versions%ROWTYPE; prev schoolnet_private.school_bulletin_publication_pending_events%ROWTYPE; final_event schoolnet_private.school_bulletin_publication_final_events%ROWTYPE; win schoolnet_private.school_bulletin_publication_windows%ROWTYPE;
 a schoolnet_private.school_bulletin_v2_pdf_artifacts%ROWTYPE; proof jsonb; role_action text; who uuid:=auth.uid(); guard_ok boolean:=false; window_ok boolean:=false; pending_ok boolean:=false;
 state text; can_publish boolean:=false; can_authorize boolean:=false; can_request boolean:=false; can_finalize boolean:=false; can_cancel boolean:=false; can_withdraw boolean:=false;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 IF schoolnet_private.r25_config_scope(p_school,false,true) IS DISTINCT FROM 'school_admin' THEN RAISE EXCEPTION 'R25_OPERATOR_DENIED' USING ERRCODE='42501';END IF;
 SELECT * INTO b FROM schoolnet_private.school_bulletin_publication_bindings x WHERE x.id=p_binding AND x.school_id=p_school AND x.case_id=p_case AND who IN(x.approver_id,x.authorizer_id,x.publisher_id) AND x.document_revision BETWEEN 1 AND 50 AND x.case_version=3*x.document_revision;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_OPERATOR_DENIED' USING ERRCODE='42501';END IF;
 IF who=b.approver_id THEN PERFORM schoolnet_private.r25_membership(b.school_id,who,b.approver_membership_id,b.approver_assigned_at);role_action:='finalize';
 ELSIF who=b.authorizer_id THEN PERFORM schoolnet_private.r25_membership(b.school_id,who,b.authorizer_membership_id,b.authorizer_assigned_at);role_action:='authorize';
 ELSE PERFORM schoolnet_private.r25_membership(b.school_id,who,b.publisher_membership_id,b.publisher_assigned_at);role_action:='request';END IF;
 SELECT * INTO STRICT c FROM schoolnet_private.school_bulletin_v2_cases x WHERE x.id=b.case_id AND x.school_id=b.school_id AND x.r25_scope_id IS NOT NULL FOR UPDATE;
 SELECT * INTO STRICT cv FROM schoolnet_private.school_bulletin_publication_config_versions x WHERE x.id=b.configuration_id AND x.school_id=b.school_id;
 IF NOT schoolnet_private.r25_actor_matrix(cv.mode,b.requester_id,b.approver_id,b.authorizer_id,b.publisher_id) THEN RAISE EXCEPTION 'R25_OPERATOR_DENIED' USING ERRCODE='42501';END IF;
 SELECT * INTO prev FROM schoolnet_private.school_bulletin_publication_pending_events x WHERE x.binding_id=b.id ORDER BY sequence_no DESC LIMIT 1;
 SELECT * INTO final_event FROM schoolnet_private.school_bulletin_publication_final_events x WHERE x.binding_id=b.id ORDER BY CASE x.action WHEN 'withdrawn' THEN 1 ELSE 0 END DESC LIMIT 1;
 SELECT * INTO win FROM schoolnet_private.school_bulletin_publication_windows x WHERE x.binding_id=b.id;
 state:=CASE WHEN final_event.id IS NOT NULL THEN final_event.action WHEN prev.action='abandon' THEN 'abandoned' WHEN prev.action='request' THEN 'requested' WHEN prev.action='authorize' THEN 'authorized' WHEN prev.action='cancel' THEN 'cancelled' ELSE 'ready' END;
 IF final_event.action='published' AND who=b.publisher_id THEN
  PERFORM schoolnet_private.r25_membership(b.school_id,who,b.publisher_membership_id,b.publisher_assigned_at);can_withdraw:=true;
 END IF;
 IF final_event.id IS NULL AND state<>'abandoned' THEN
  BEGIN
   PERFORM schoolnet_private.r25_require_binding_actor(p_school,p_case,b.id,role_action);guard_ok:=true;
  EXCEPTION WHEN insufficient_privilege OR SQLSTATE 'PT409' THEN guard_ok:=false;
  END;
  window_ok:=coalesce(win.valid_from<=clock_timestamp() AND win.valid_until>clock_timestamp(),false);
  pending_ok:=coalesce(prev.expires_at>clock_timestamp(),false);
  IF guard_ok AND window_ok THEN
   SELECT * INTO a FROM schoolnet_private.school_bulletin_v2_pdf_artifacts x WHERE x.case_id=b.case_id AND x.school_id=b.school_id AND x.snapshot_id=b.snapshot_id AND x.document_revision=b.document_revision AND x.r25_scope_id=c.r25_scope_id;
   IF FOUND THEN
    BEGIN proof:=schoolnet_private.r25_pending_evidence(b.id,a.pdf_sha256);
    EXCEPTION WHEN insufficient_privilege OR SQLSTATE 'PT409' THEN proof:=NULL;
    END;
   END IF;
   can_cancel:=who=b.authorizer_id AND state IN ('authorized','requested');
   IF proof IS NOT NULL THEN
    can_authorize:=cv.mode='advanced' AND who=b.authorizer_id AND state IN ('ready','cancelled');
    can_request:=cv.mode='advanced' AND who=b.publisher_id AND state='authorized' AND pending_ok AND prev.pdf_sha256=proof->>'sha256';
    can_finalize:=cv.mode='advanced' AND who=b.approver_id AND state='requested' AND pending_ok AND prev.pdf_sha256=proof->>'sha256';
    can_publish:=cv.mode='simplified' AND who=b.approver_id AND (state IN ('ready','cancelled') OR (state IN ('authorized','requested') AND pending_ok AND prev.pdf_sha256=proof->>'sha256'));
   END IF;
  END IF;
 END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN jsonb_build_object('schoolId',b.school_id,'caseId',b.case_id,'bindingId',b.id,'configurationId',cv.id,'configurationVersion',cv.version,'caseVersion',b.case_version,'revision',b.document_revision,'mode',cv.mode,'status',state,'latestPendingId',prev.id,'publicationId',final_event.id,'windowUntil',win.valid_until,'pendingUntil',prev.expires_at,'sha256',proof->>'sha256','bytes',(proof->>'bytes')::integer,'specimenOnly',true,'capabilities',jsonb_build_object('publish',can_publish,'authorize',can_authorize,'request',can_request,'finalize',can_finalize,'cancel',can_cancel,'withdraw',can_withdraw));
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_operator_controls(uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
-- G4: outer COMMIT


-- G4 CHECKPOINT 30 / 91ed272abd44363a67cb6e45d84521b4a3549fad / supabase/proposals/r25f2c2c3b_revision_family_access_CANDIDATE_ONLY.sql
-- R2.5-F.2-C.2-C.3-B CANDIDATE ONLY. After C3A family and C3A revision companion; only current published revision and exact grant.
-- No hosted grants, migrations or activation.
-- G4: outer BEGIN
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='60s';
CREATE OR REPLACE FUNCTION schoolnet_private.r25_family_grant(p_school uuid,p_binding uuid,p_recipient uuid,p_role text,p_link uuid,p_days integer,p_reason text)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; ps schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; stamp timestamptz; deadline timestamptz; result uuid; why text:=btrim(p_reason);
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_config_scope(p_school,true,true);
 IF p_days IS NULL OR p_days NOT BETWEEN 1 AND 7 OR why IS NULL OR char_length(why) NOT BETWEEN 5 AND 500 OR p_recipient IS NULL OR p_role IS NULL OR p_role NOT IN ('parent','student') THEN RAISE EXCEPTION 'R25_FAMILY_GRANT_INVALID' USING ERRCODE='22023';END IF;
 SELECT * INTO b FROM schoolnet_private.school_bulletin_publication_bindings x WHERE x.id=p_binding AND x.school_id=p_school;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases x WHERE x.id=b.case_id AND x.school_id=b.school_id FOR UPDATE;
 IF NOT FOUND OR c.row_version IS DISTINCT FROM b.case_version OR c.document_revision IS DISTINCT FROM b.document_revision OR c.snapshot_id IS DISTINCT FROM b.snapshot_id THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 ps:=schoolnet_private.r25_revision_publication_scope(c.id,b.configuration_id);
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_pending_events x WHERE x.binding_id=b.id AND x.action='abandon') OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events x WHERE x.binding_id=b.id AND x.action='withdrawn') THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM auth.users WHERE id IN(p_recipient,c.student_id) ORDER BY id FOR SHARE;
 IF p_role='parent' THEN
  PERFORM 1 FROM public.parent_links WHERE id=p_link AND parent_id=p_recipient AND student_id=c.student_id FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 END IF;
 IF NOT schoolnet_private.r25_family_recipient_current(c.school_id,c.school_year_id,c.class_id,c.student_id,p_recipient,p_role,p_link) THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_r25_family_grants g WHERE g.binding_id=b.id AND g.recipient_id=p_recipient) THEN RAISE EXCEPTION 'R25_FAMILY_GRANT_EXISTS' USING ERRCODE='PT409';END IF;
 stamp:=clock_timestamp(); deadline:=least(stamp+make_interval(days=>p_days),ps.valid_until);
 IF deadline<=stamp THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 INSERT INTO schoolnet_private.school_bulletin_r25_family_grants(binding_id,recipient_id,recipient_role,parent_link_id,actor_id,reason,valid_from,valid_until)
 VALUES(b.id,p_recipient,p_role,p_link,auth.uid(),why,stamp,deadline) RETURNING id INTO result;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN result;
END $f$;

CREATE OR REPLACE FUNCTION schoolnet_private.r25_family_manifest(p_case uuid,p_publication uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET join_collapse_limit=1 SET from_collapse_limit=1 SET jit=off AS $f$
 SELECT jsonb_build_object('caseId',c.id,'publicationId',e.id,'revision',b.document_revision,
 'schoolId',c.school_id,'schoolYearId',c.school_year_id,'classId',c.class_id,'periodId',c.period_id,
 'sourceDigest',p.source_digest,'sha256',p.pdf_sha256,'bytes',p.bytes,'fingerprint',p.object_fingerprint,
 'schoolName',school.name,'schoolYearName',yr.name,'className',klass.name,'periodName',gp.name,
 'studentName',child.full_name,'publishedAt',e.created_at,'specimenOnly',true)
 FROM schoolnet_private.school_bulletin_v2_cases c
 JOIN schoolnet_private.school_bulletin_publication_bindings b ON b.case_id=c.id AND b.school_id=c.school_id AND b.case_version=c.row_version AND b.document_revision=c.document_revision AND b.snapshot_id=c.snapshot_id AND b.requester_id=c.requester_id AND b.approver_id=c.approver_id
 JOIN schoolnet_private.school_bulletin_r25_pedagogical_scopes ps ON ps.id=c.r25_scope_id AND ps.school_id=c.school_id AND ps.configuration_id=b.configuration_id AND ps.school_year_id=c.school_year_id AND ps.class_id=c.class_id AND ps.period_id=c.period_id AND ps.student_id=c.student_id AND ps.teacher_id=c.requester_id AND ps.approver_id=c.approver_id AND ps.valid_from<=statement_timestamp() AND ps.valid_until>statement_timestamp()
 JOIN schoolnet_private.school_bulletin_publication_config_versions cv ON cv.id=b.configuration_id AND cv.school_id=b.school_id AND schoolnet_private.r25_actor_matrix(cv.mode,b.requester_id,b.approver_id,b.authorizer_id,b.publisher_id)
 JOIN schoolnet_private.school_bulletin_r25_family_grants g ON g.binding_id=b.id AND g.recipient_id=auth.uid() AND g.valid_from<=statement_timestamp() AND g.valid_until>statement_timestamp() AND g.valid_until<=ps.valid_until
 JOIN public.schoolnet_schools school ON school.id=c.school_id AND school.status='active'
 JOIN public.school_years yr ON yr.id=c.school_year_id
 JOIN public.classes klass ON klass.id=c.class_id AND klass.school_id=c.school_id AND klass.school_year_id=c.school_year_id AND klass.learning_context='school'
 JOIN schoolnet_private.school_grading_periods gp ON gp.id=c.period_id AND gp.school_id=c.school_id AND gp.school_year_id=c.school_year_id
 JOIN public.profiles child ON child.id=c.student_id AND child.role::text='student'
 JOIN schoolnet_private.school_bulletin_publication_final_events e ON e.binding_id=b.id AND e.id=p_publication AND e.action='published' AND e.actor_id=b.approver_id
 JOIN schoolnet_private.school_bulletin_publication_pending_events p ON p.id=e.request_id AND p.binding_id=b.id AND p.action='request' AND p.actor_id=b.publisher_id
 JOIN schoolnet_private.school_bulletin_publication_pending_events au ON au.id=p.previous_event_id AND au.binding_id=b.id AND au.action='authorize' AND au.actor_id=b.authorizer_id AND au.sequence_no+1=p.sequence_no AND (au.artifact_id,au.visa_id,au.pdf_sha256,au.bytes,au.source_digest,au.object_fingerprint)=(p.artifact_id,p.visa_id,p.pdf_sha256,p.bytes,p.source_digest,p.object_fingerprint)
 JOIN schoolnet_private.school_bulletin_publication_windows win ON win.binding_id=b.id AND p.created_at>=win.valid_from AND e.created_at<=win.valid_until AND win.valid_until<=ps.valid_until
 JOIN schoolnet_private.school_bulletin_publication_receipts rr ON rr.id=e.receipt_id AND rr.binding_id=b.id AND rr.request_id=p.id AND rr.actor_id=e.actor_id AND rr.operation_key=e.operation_key AND rr.pdf_sha256=p.pdf_sha256 AND rr.bytes=p.bytes AND rr.created_at>=p.created_at AND e.created_at>=rr.created_at AND e.created_at<=rr.expires_at AND e.created_at<=p.expires_at
 JOIN schoolnet_private.school_bulletin_v2_snapshots snap ON snap.id=c.snapshot_id AND snap.school_id=c.school_id AND snap.r25_scope_id=ps.id AND snap.school_year_id=c.school_year_id AND snap.class_id=c.class_id AND snap.period_id=c.period_id AND snap.student_id=c.student_id AND snap.document_revision=b.document_revision AND snap.source_digest=p.source_digest AND snap.source_digest=encode(sha256(convert_to(snap.source_projection::text,'UTF8')),'hex') AND snap.source_projection->'professional'->>'format'='SCHOOLNET_PROFESSIONAL_A4_V1' AND snap.source_projection->'professional'->'pilotOnly'='true'::jsonb
 JOIN schoolnet_private.school_bulletin_v2_pdf_artifacts a ON a.id=p.artifact_id AND a.r25_scope_id=ps.id AND a.case_id=c.id AND a.school_id=c.school_id AND a.snapshot_id=snap.id AND a.document_revision=b.document_revision AND a.prepared_case_version=b.case_version AND a.prepared_by=b.approver_id AND a.status='prepared' AND a.bucket_id='schoolnet-v2-pilot-private-pdf' AND (a.pdf_sha256,a.bytes,a.source_digest,a.object_fingerprint)=(p.pdf_sha256,p.bytes,p.source_digest,p.object_fingerprint)
 JOIN schoolnet_private.school_bulletin_v2_pilot_visas v ON v.id=p.visa_id AND v.r25_scope_id=ps.id AND v.artifact_id=a.id AND v.actor_id=b.approver_id AND v.case_version=b.case_version AND v.pdf_sha256=p.pdf_sha256
 WHERE c.id=p_case AND c.state='approved' AND b.document_revision BETWEEN 1 AND 50 AND b.case_version=3*b.document_revision
 AND (b.document_revision=1 OR EXISTS(
  SELECT 1 FROM schoolnet_private.school_bulletin_r25_pdf_reservations res
  WHERE res.case_id=b.case_id AND res.document_revision=b.document_revision AND res.school_id=b.school_id AND res.scope_id=ps.id
  AND res.snapshot_id=b.snapshot_id AND res.case_version=b.case_version AND res.actor_id=b.approver_id
  AND res.source_digest=p.source_digest AND res.pdf_sha256=p.pdf_sha256 AND res.bytes=p.bytes
 ))
 AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_r25_family_revocations z WHERE z.grant_id=g.id)
 AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_r25_scope_closures z WHERE z.scope_id=ps.id)
 AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events x WHERE x.binding_id=b.id AND x.action='withdrawn')
 AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_pending_events x WHERE x.binding_id=b.id AND x.sequence_no>p.sequence_no)
 AND cv.id=(SELECT x.id FROM schoolnet_private.school_bulletin_publication_config_versions x WHERE x.school_id=c.school_id ORDER BY x.version DESC LIMIT 1)
 AND schoolnet_private.r25_family_recipient_current(c.school_id,c.school_year_id,c.class_id,c.student_id,g.recipient_id,g.recipient_role,g.parent_link_id)
 AND a.object_path=schoolnet_private.r25_pdf_path(c,p.source_digest,p.pdf_sha256)
 AND schoolnet_private.s4g6b_object_fingerprint(a.object_path,a.bytes)=p.object_fingerprint;
$f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_family_grant(uuid,uuid,uuid,text,uuid,integer,text),schoolnet_private.r25_family_manifest(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
-- G4: outer COMMIT


-- G4 CHECKPOINT 31 / feecdba884d3529b8f1f65e528889201cb29e5f3 / supabase/proposals/r25c3b1_family_api_CANDIDATE_ONLY.sql
-- R2.5-C.3-B.1 CANDIDATE ONLY: narrow family API boundary.
-- Requires C.3-A. No activation, no grants, no schema exposure change.
-- G4: outer BEGIN
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';
-- Private SECURITY DEFINER boundaries are needed for the read-only lookup
-- of protected tables; actual caller identity/session is checked by the
-- closed INVOKER kernels. No definer in the exposed public schema.
CREATE FUNCTION schoolnet_private.r25_family_api_list()
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 RETURN schoolnet_private.r25_family_list();
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_family_api_list() FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION schoolnet_private.r25_family_api_proof(p_case uuid,p_publication uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
BEGIN
 IF auth.uid() IS NULL OR p_case IS NULL OR p_publication IS NULL THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 RETURN schoolnet_private.r25_family_download_proof(p_case,p_publication);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_family_api_proof(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_family_list()
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_family_api_list();
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_family_list() FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_family_download_proof(p_case uuid,p_publication uuid)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_family_api_proof(p_case,p_publication);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_family_download_proof(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
-- Any future activation must be separately reviewed and grant EXECUTE only
-- on these four functions to authenticated; never on tables, lower-level
-- kernels, admin grant functions or service_role.
-- G4: outer COMMIT


-- G4 CHECKPOINT 32 / de76e12da412eb513f4a48c03a92da077f45fb31 / supabase/proposals/r25f1a_family_admin_CANDIDATE_ONLY.sql
-- R2.5-F.1-A FAMILY ADMIN — CANDIDATE ONLY.
-- Install in dependency order. No hosted migration, grants, or UI activation.
-- G4: outer BEGIN
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';

CREATE FUNCTION schoolnet_private.r25_api_admin_family_grant(p_school uuid,p_binding uuid,p_recipient uuid,p_role text,p_link uuid,p_days integer,p_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE gid uuid; grant_row schoolnet_private.school_bulletin_r25_family_grants%ROWTYPE;
BEGIN
 PERFORM schoolnet_private.r25_admin_context(p_school,true,true);
 gid:=schoolnet_private.r25_family_grant(p_school,p_binding,p_recipient,p_role,p_link,p_days,p_reason);
 SELECT * INTO STRICT grant_row FROM schoolnet_private.school_bulletin_r25_family_grants WHERE id=gid AND binding_id=p_binding;
 RETURN jsonb_build_object('grantId',gid,'bindingId',p_binding,'recipientId',p_recipient,'role',grant_row.recipient_role,'validUntil',grant_row.valid_until,'specimenOnly',true);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_admin_family_grant(uuid,uuid,uuid,text,uuid,integer,text) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_admin_family_grant(p_school uuid,p_binding uuid,p_recipient uuid,p_role text,p_link uuid,p_days integer,p_reason text)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_admin_family_grant(p_school,p_binding,p_recipient,p_role,p_link,p_days,p_reason);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_admin_family_grant(uuid,uuid,uuid,text,uuid,integer,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_api_admin_family_revoke(p_school uuid,p_grant uuid,p_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE result jsonb;
BEGIN
 PERFORM schoolnet_private.r25_admin_context(p_school,false,true);
 result:=schoolnet_private.r25_family_revoke(p_school,p_grant,p_reason);
 RETURN result||jsonb_build_object('grantId',p_grant);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_admin_family_revoke(uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_admin_family_revoke(p_school uuid,p_grant uuid,p_reason text)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_admin_family_revoke(p_school,p_grant,p_reason);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_admin_family_revoke(uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_api_admin_family_list(p_school uuid,p_binding uuid,p_after uuid,p_limit integer)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE result jsonb;
BEGIN
 PERFORM schoolnet_private.r25_admin_context(p_school,false,false);
 IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 50 THEN RAISE EXCEPTION 'R25_ADMIN_LIST_INVALID' USING ERRCODE='22023';END IF;
 IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_bindings WHERE id=p_binding AND school_id=p_school) THEN RAISE EXCEPTION 'R25_ADMIN_SCOPE_MISMATCH' USING ERRCODE='42501';END IF;
 SELECT coalesce(jsonb_agg(x.item ORDER BY x.id),'[]'::jsonb) INTO result FROM (
 SELECT g.id,jsonb_build_object('grantId',g.id,'bindingId',g.binding_id,'recipientId',g.recipient_id,'recipientName',pr.full_name,'role',g.recipient_role,'parentLinkId',g.parent_link_id,'validUntil',g.valid_until,'revokedAt',z.revoked_at,'specimenOnly',true) AS item
 FROM schoolnet_private.school_bulletin_r25_family_grants g JOIN public.profiles pr ON pr.id=g.recipient_id LEFT JOIN schoolnet_private.school_bulletin_r25_family_revocations z ON z.grant_id=g.id
 WHERE g.binding_id=p_binding AND (p_after IS NULL OR g.id>p_after) ORDER BY g.id LIMIT p_limit
 ) x;
 -- Recorded grants, not effective download proof. The family proof still
 -- requires publication, current relation/session and intact file.
 RETURN result;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_admin_family_list(uuid,uuid,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_admin_family_list(p_school uuid,p_binding uuid,p_after uuid,p_limit integer)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_admin_family_list(p_school,p_binding,p_after,p_limit);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_admin_family_list(uuid,uuid,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
-- G4: outer COMMIT


-- G4 CHECKPOINT 33 / 27ae8de12a44fb9e7c728f5b0de1d5299a90904f / supabase/proposals/r25f1b1_family_discovery_CANDIDATE_ONLY.sql
-- R2.5-F.1-B.1 CANDIDATE ONLY: bounded read-only eligibility discovery.
-- G4: outer BEGIN
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';
CREATE FUNCTION schoolnet_private.r25_api_admin_recipient_options(p_school uuid,p_binding uuid,p_after uuid,p_limit integer)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE result jsonb; b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE;
BEGIN
 PERFORM schoolnet_private.r25_admin_context(p_school,true,false);
 IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 50 THEN RAISE EXCEPTION 'R25_ADMIN_LIST_INVALID' USING ERRCODE='22023';END IF;
 SELECT * INTO b FROM schoolnet_private.school_bulletin_publication_bindings b0 WHERE b0.id=p_binding AND b0.school_id=p_school;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_ADMIN_SCOPE_MISMATCH' USING ERRCODE='42501';END IF;
 s:=schoolnet_private.r25_scope_for_case(b.case_id,b.configuration_id);
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_pending_events x WHERE x.binding_id=b.id AND x.action='abandon') OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events x WHERE x.binding_id=b.id AND x.action='withdrawn') THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 WITH possible AS (
 SELECT s.student_id AS recipient_id,'student'::text AS recipient_role,NULL::uuid AS parent_link_id
 UNION ALL
 SELECT l.parent_id,'parent'::text,l.id FROM public.parent_links l WHERE l.student_id=s.student_id AND (SELECT count(*) FROM public.parent_links l2 WHERE l2.parent_id=l.parent_id AND l2.student_id=l.student_id)=1
 )
 SELECT coalesce(jsonb_agg(x.item ORDER BY x.id),'[]'::jsonb) INTO result FROM (
 SELECT p.recipient_id AS id,jsonb_build_object('recipientId',p.recipient_id,'schoolId',p_school,'bindingId',p_binding,'role',p.recipient_role,'parentLinkId',p.parent_link_id,'recipientName',coalesce(nullif(btrim(pr.full_name),''),'Compte sans nom renseigné'),'specimenOnly',true) AS item
 FROM possible p JOIN public.profiles pr ON pr.id=p.recipient_id
 WHERE (p_after IS NULL OR p.recipient_id>p_after) AND schoolnet_private.r25_family_recipient_current(s.school_id,s.school_year_id,s.class_id,s.student_id,p.recipient_id,p.recipient_role,p.parent_link_id)
 AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_r25_family_grants g WHERE g.binding_id=b.id AND g.recipient_id=p.recipient_id)
 ORDER BY p.recipient_id LIMIT p_limit
 ) x;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN result;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_admin_recipient_options(uuid,uuid,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_admin_recipient_options(p_school uuid,p_binding uuid,p_after uuid,p_limit integer)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_admin_recipient_options(p_school,p_binding,p_after,p_limit);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_admin_recipient_options(uuid,uuid,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
-- G4: outer COMMIT


-- G4 CHECKPOINT 34 / e30cdad4c0f0004db854305cfafe9aa1f38fe788 / supabase/proposals/r25f2c2c3b_revision_family_discovery_CANDIDATE_ONLY.sql
-- R2.5-F.2-C.2-C.3-B CANDIDATE ONLY. After F1B1 family discovery and revised family access.
-- No hosted grants, migrations or activation.
-- G4: outer BEGIN
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='60s';
CREATE OR REPLACE FUNCTION schoolnet_private.r25_api_admin_recipient_options(p_school uuid,p_binding uuid,p_after uuid,p_limit integer)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE result jsonb; b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE;
BEGIN
 PERFORM schoolnet_private.r25_admin_context(p_school,true,false);
 IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 50 THEN RAISE EXCEPTION 'R25_ADMIN_LIST_INVALID' USING ERRCODE='22023';END IF;
 SELECT * INTO b FROM schoolnet_private.school_bulletin_publication_bindings b0 WHERE b0.id=p_binding AND b0.school_id=p_school;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_ADMIN_SCOPE_MISMATCH' USING ERRCODE='42501';END IF;
 s:=schoolnet_private.r25_revision_publication_scope(b.case_id,b.configuration_id);
 IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_cases c WHERE c.id=b.case_id AND c.school_id=b.school_id AND c.r25_scope_id=s.id AND c.document_revision=b.document_revision AND c.row_version=b.case_version AND c.snapshot_id=b.snapshot_id AND c.state='approved') THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_pending_events x WHERE x.binding_id=b.id AND x.action='abandon') OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events x WHERE x.binding_id=b.id AND x.action='withdrawn') THEN RAISE EXCEPTION 'R25_FAMILY_UNAVAILABLE' USING ERRCODE='42501';END IF;
 WITH possible AS (
 SELECT s.student_id AS recipient_id,'student'::text AS recipient_role,NULL::uuid AS parent_link_id
 UNION ALL
 SELECT l.parent_id,'parent'::text,l.id FROM public.parent_links l WHERE l.student_id=s.student_id AND (SELECT count(*) FROM public.parent_links l2 WHERE l2.parent_id=l.parent_id AND l2.student_id=l.student_id)=1
 )
 SELECT coalesce(jsonb_agg(x.item ORDER BY x.id),'[]'::jsonb) INTO result FROM (
 SELECT p.recipient_id AS id,jsonb_build_object('recipientId',p.recipient_id,'schoolId',p_school,'bindingId',p_binding,'role',p.recipient_role,'parentLinkId',p.parent_link_id,'recipientName',coalesce(nullif(btrim(pr.full_name),''),'Compte sans nom renseigné'),'specimenOnly',true) AS item
 FROM possible p JOIN public.profiles pr ON pr.id=p.recipient_id
 WHERE (p_after IS NULL OR p.recipient_id>p_after) AND schoolnet_private.r25_family_recipient_current(s.school_id,s.school_year_id,s.class_id,s.student_id,p.recipient_id,p.recipient_role,p.parent_link_id)
 AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_r25_family_grants g WHERE g.binding_id=b.id AND g.recipient_id=p.recipient_id)
 ORDER BY p.recipient_id LIMIT p_limit
 ) x;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN result;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_admin_recipient_options(uuid,uuid,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
-- G4: outer COMMIT


-- G4 CHECKPOINT 35 / f51fcd2fc7ae9e8d3208c795f908e3285895f48f / supabase/proposals/r25d2b1_operator_api_CANDIDATE_ONLY.sql
-- R2.5-D.2-B.1 CANDIDATE ONLY: narrow operator API and trusted worker contract.
-- No activation, no hosted migration, no exposed private schema or direct ACLs.
-- G4: outer BEGIN
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';

-- Bounded, paginated discovery. Exact current roster membership is required,
-- not just the school_admin role. No document bytes or storage path returned.
CREATE FUNCTION schoolnet_private.r25_operator_list(p_school uuid,p_after uuid,p_limit integer)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE who uuid:=auth.uid(); result jsonb;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 IF schoolnet_private.r25_config_scope(p_school,false,false) IS DISTINCT FROM 'school_admin' THEN RAISE EXCEPTION 'R25_OPERATOR_DENIED' USING ERRCODE='42501';END IF;
 IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 50 THEN RAISE EXCEPTION 'R25_OPERATOR_LIST_INVALID' USING ERRCODE='22023';END IF;
 SELECT coalesce(jsonb_agg(x.j ORDER BY x.id),'[]'::jsonb) INTO result FROM (
 SELECT b.id,jsonb_build_object('schoolId',b.school_id,'caseId',b.case_id,'bindingId',b.id,'mode',cv.mode,'configurationVersion',cv.version,'caseVersion',b.case_version,'revision',b.document_revision,'studentName',student.full_name,'className',klass.name,'schoolYearName',yr.name,'periodName',gp.name,'specimenOnly',true) AS j
 FROM schoolnet_private.school_bulletin_publication_bindings b
 JOIN schoolnet_private.school_bulletin_v2_cases c ON c.id=b.case_id AND c.school_id=b.school_id AND c.r25_scope_id IS NOT NULL
 JOIN schoolnet_private.school_bulletin_r25_pedagogical_scopes sc ON sc.id=c.r25_scope_id AND sc.school_id=c.school_id AND sc.configuration_id=b.configuration_id AND sc.school_year_id=c.school_year_id AND sc.class_id=c.class_id AND sc.period_id=c.period_id AND sc.student_id=c.student_id
 JOIN schoolnet_private.school_bulletin_publication_config_versions cv ON cv.id=b.configuration_id AND cv.school_id=b.school_id
 JOIN public.schoolnet_school_memberships m ON m.school_id=b.school_id AND m.user_id=who AND m.member_role='school_admin' AND m.status='active' AND m.revoked_at IS NULL
 AND ((b.approver_id=who AND b.approver_membership_id=m.id AND b.approver_assigned_at=m.assigned_at)
 OR (b.authorizer_id=who AND b.authorizer_membership_id=m.id AND b.authorizer_assigned_at=m.assigned_at)
 OR (b.publisher_id=who AND b.publisher_membership_id=m.id AND b.publisher_assigned_at=m.assigned_at))
 JOIN public.profiles student ON student.id=c.student_id AND student.role::text='student'
 JOIN public.classes klass ON klass.id=c.class_id AND klass.school_id=c.school_id AND klass.school_year_id=c.school_year_id AND klass.learning_context='school'
 JOIN public.school_years yr ON yr.id=c.school_year_id
 JOIN schoolnet_private.school_grading_periods gp ON gp.id=c.period_id AND gp.school_id=c.school_id AND gp.school_year_id=c.school_year_id
 WHERE b.school_id=p_school AND b.document_revision=1 AND (p_after IS NULL OR b.id>p_after)
 AND schoolnet_private.r25_actor_matrix(cv.mode,b.requester_id,b.approver_id,b.authorizer_id,b.publisher_id)
 ORDER BY b.id LIMIT p_limit
 ) x;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN result;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_operator_list(uuid,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;

-- All state-sensitive commands use exact versions and the expected event.
-- Browser actions never receive the byte-taking kernels. No blind replay:
-- an uncertain normal transition must be refreshed from the server.
CREATE FUNCTION schoolnet_private.r25_operator_transition(p_school uuid,p_case uuid,p_binding uuid,p_action text,p_configuration_version integer,p_case_version integer,p_expected uuid,p_sha text,p_key uuid,p_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE ctl jsonb; result jsonb; expected uuid; why text:=nullif(btrim(p_reason),'');
BEGIN
 IF p_action IS NULL OR p_action NOT IN ('authorize','request','cancel','withdraw') OR p_key IS NULL OR p_configuration_version IS NULL OR p_case_version IS NULL
 OR (p_action IN ('authorize','request') AND (p_sha IS NULL OR p_sha!~'^[0-9a-f]{64}$' OR why IS NOT NULL))
 OR (p_action IN ('cancel','withdraw') AND (p_sha IS NOT NULL OR why IS NULL OR char_length(why) NOT BETWEEN 5 AND 500))
 THEN RAISE EXCEPTION 'R25_OPERATOR_COMMAND_INVALID' USING ERRCODE='22023';END IF;
 ctl:=schoolnet_private.r25_operator_controls(p_school,p_case,p_binding);
 IF (ctl->>'configurationVersion')::integer IS DISTINCT FROM p_configuration_version OR (ctl->>'caseVersion')::integer IS DISTINCT FROM p_case_version THEN RAISE EXCEPTION 'R25_OPERATOR_CHANGED' USING ERRCODE='PT409';END IF;
 expected:=(CASE WHEN p_action='withdraw' THEN ctl->>'publicationId' ELSE ctl->>'latestPendingId' END)::uuid;
 IF expected IS DISTINCT FROM p_expected THEN RAISE EXCEPTION 'R25_OPERATOR_CHANGED' USING ERRCODE='PT409';END IF;
 IF (ctl->'capabilities'->>p_action)::boolean IS DISTINCT FROM true THEN RAISE EXCEPTION 'R25_OPERATOR_ACTION_DENIED' USING ERRCODE='42501';END IF;
 IF p_action IN ('authorize','request') AND ctl->>'sha256' IS DISTINCT FROM p_sha THEN RAISE EXCEPTION 'R25_OPERATOR_CHANGED' USING ERRCODE='PT409';END IF;
 IF p_action='withdraw' THEN result:=schoolnet_private.r25_withdraw(p_school,p_case,p_binding,p_expected,p_key,why);
 ELSE result:=schoolnet_private.r25_pending_transition(p_school,p_case,p_binding,p_action,p_expected,p_key,p_sha,why);END IF;
 RETURN jsonb_build_object('bindingId',p_binding,'caseId',p_case,'eventId',result->>'eventId','action',result->>'action','replayed',coalesce((result->>'replayed')::boolean,false));
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_operator_transition(uuid,uuid,uuid,text,integer,integer,uuid,text,uuid,text) FROM PUBLIC,anon,authenticated,service_role;

-- Preflight with ORIGINAL authenticated JWT: only the actual approver can
-- request this manifest. The worker derives the private path from these IDs.
-- Exact simplified retries are permitted; advanced uncertain results require
-- refresh. No storage path, service key or PDF bytes in this response.
CREATE FUNCTION schoolnet_private.r25_operator_file_proof(p_school uuid,p_case uuid,p_binding uuid,p_action text,p_configuration_version integer,p_case_version integer,p_expected uuid,p_sha text,p_key uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE ctl jsonb; proof jsonb; b schoolnet_private.school_bulletin_publication_bindings%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; saved schoolnet_private.school_bulletin_r25_simplified_commands%ROWTYPE; retry boolean:=false;
BEGIN
 IF p_action IS NULL OR p_action NOT IN ('publish','finalize') OR p_key IS NULL OR p_sha IS NULL OR p_sha!~'^[0-9a-f]{64}$' OR p_configuration_version IS NULL OR p_case_version IS NULL THEN RAISE EXCEPTION 'R25_OPERATOR_COMMAND_INVALID' USING ERRCODE='22023';END IF;
 ctl:=schoolnet_private.r25_operator_controls(p_school,p_case,p_binding);
 IF (ctl->>'configurationVersion')::integer IS DISTINCT FROM p_configuration_version OR (ctl->>'caseVersion')::integer IS DISTINCT FROM p_case_version THEN RAISE EXCEPTION 'R25_OPERATOR_CHANGED' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_require_binding_actor(p_school,p_case,p_binding,'finalize');
 IF (p_action='publish' AND ctl->>'mode'<>'simplified') OR (p_action='finalize' AND ctl->>'mode'<>'advanced') THEN RAISE EXCEPTION 'R25_OPERATOR_ACTION_DENIED' USING ERRCODE='42501';END IF;
 IF p_action='publish' AND ctl->>'status'='published' THEN
  SELECT * INTO saved FROM schoolnet_private.school_bulletin_r25_simplified_commands x WHERE x.binding_id=p_binding AND x.operation_key=p_key AND x.actor_id=auth.uid() AND x.session_id::text=auth.jwt()->>'session_id' AND x.expected_previous IS NOT DISTINCT FROM p_expected AND x.pdf_sha256=p_sha AND x.publication_id::text=ctl->>'publicationId';
  IF NOT FOUND THEN RAISE EXCEPTION 'R25_SIMPLE_REPLAY_CONFLICT' USING ERRCODE='PT409';END IF;
  retry:=true;
 ELSE
  IF (ctl->>'latestPendingId')::uuid IS DISTINCT FROM p_expected OR ctl->>'sha256' IS DISTINCT FROM p_sha THEN RAISE EXCEPTION 'R25_OPERATOR_CHANGED' USING ERRCODE='PT409';END IF;
  IF (ctl->'capabilities'->>p_action)::boolean IS DISTINCT FROM true THEN RAISE EXCEPTION 'R25_OPERATOR_ACTION_DENIED' USING ERRCODE='42501';END IF;
 END IF;
 proof:=schoolnet_private.r25_pending_evidence(p_binding,p_sha);
 SELECT * INTO STRICT b FROM schoolnet_private.school_bulletin_publication_bindings WHERE id=p_binding;
 SELECT * INTO STRICT c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=b.case_id AND school_id=b.school_id;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN jsonb_build_object('schoolId',b.school_id,'schoolYearId',c.school_year_id,'classId',c.class_id,'periodId',c.period_id,'caseId',b.case_id,'bindingId',b.id,'revision',b.document_revision,'configurationVersion',p_configuration_version,'caseVersion',p_case_version,'action',p_action,'expectedEventId',p_expected,'operationKey',p_key,'sha256',proof->>'sha256','sourceDigest',proof->>'sourceDigest','fingerprint',proof->>'fingerprint','bytes',(proof->>'bytes')::integer,'replayed',retry,'specimenOnly',true);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_operator_file_proof(uuid,uuid,uuid,text,integer,integer,uuid,text,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Worker-only trust boundary: service credential + authenticated identity
-- independently verified by GoTrue from the original bearer token. The
-- worker MUST NOT accept actor/session/exp or file bytes from browser input.
-- SQL independently checks actual session/account, original roster, version,
-- evidence and exact bytes. The temporary claims context is scoped to this
-- transaction and restored on success and error. The role itself is not
-- changed. No browser grant to this gate or any byte-taking kernel.
CREATE FUNCTION schoolnet_private.r25_operator_worker_commit(p_school uuid,p_case uuid,p_binding uuid,p_action text,p_configuration_version integer,p_case_version integer,p_expected uuid,p_sha text,p_key uuid,p_actor uuid,p_session uuid,p_exp bigint,p_content bytea)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE original text:=current_setting('request.jwt.claims',true); proof jsonb; result jsonb; receipt uuid;
BEGIN
 IF auth.jwt()->>'role' IS DISTINCT FROM 'service_role' OR current_setting('role',true) IS DISTINCT FROM 'service_role' OR p_actor IS NULL OR p_session IS NULL OR p_exp IS NULL OR p_exp<=extract(epoch FROM clock_timestamp()) OR p_exp>extract(epoch FROM clock_timestamp()+interval '24 hours') OR p_content IS NULL OR octet_length(p_content) NOT BETWEEN 500 AND 1048576 THEN RAISE EXCEPTION 'R25_WORKER_DENIED' USING ERRCODE='42501';END IF;
 BEGIN
  PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',p_actor,'role','authenticated','session_id',p_session,'exp',p_exp)::text,true);
  IF auth.uid() IS DISTINCT FROM p_actor THEN RAISE EXCEPTION 'R25_WORKER_DENIED' USING ERRCODE='42501';END IF;
  PERFORM schoolnet_private.s4g6b25_session(true);
  proof:=schoolnet_private.r25_operator_file_proof(p_school,p_case,p_binding,p_action,p_configuration_version,p_case_version,p_expected,p_sha,p_key);
  IF NOT schoolnet_private.s4g6c_verify_pdf_bytes(p_content,(proof->>'bytes')::integer,proof->>'sha256') THEN RAISE EXCEPTION 'R25_FILE_MISMATCH' USING ERRCODE='PT409';END IF;
  IF p_action='publish' THEN
   result:=schoolnet_private.r25_publish_simplified(p_school,p_case,p_binding,p_expected,p_sha,p_key,p_content);
  ELSE
   receipt:=schoolnet_private.r25_issue_receipt_core(p_school,p_binding,p_expected,p_actor,p_session,p_exp,p_key,p_content);
   result:=schoolnet_private.r25_finalize(p_school,p_case,p_binding,receipt,p_key,p_content);
   result:=jsonb_build_object('bindingId',p_binding,'caseId',p_case,'eventId',result->>'eventId','action','published','replayed',false);
  END IF;
  PERFORM set_config('request.jwt.claims',coalesce(original,''),true);
 EXCEPTION WHEN OTHERS THEN
  PERFORM set_config('request.jwt.claims',coalesce(original,''),true);
  RAISE;
 END;
 RETURN result;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_operator_worker_commit(uuid,uuid,uuid,text,integer,integer,uuid,text,uuid,uuid,uuid,bigint,bytea) FROM PUBLIC,anon,authenticated,service_role;

-- Exposed schema only INVOKER wrappers; private definer gates have exact
-- signatures, fixed search path, independent identity checks and no grants.
CREATE FUNCTION schoolnet_private.r25_api_operator_list(p_school uuid,p_after uuid,p_limit integer)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
BEGIN
 IF auth.jwt()->>'role' IS DISTINCT FROM 'authenticated' OR auth.uid() IS NULL THEN RAISE EXCEPTION 'R25_OPERATOR_DENIED' USING ERRCODE='42501';END IF;
 RETURN schoolnet_private.r25_operator_list(p_school,p_after,p_limit);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_operator_list(uuid,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_operator_list(p_school uuid,p_after uuid,p_limit integer)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_operator_list(p_school,p_after,p_limit);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_operator_list(uuid,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_api_operator_controls(p_school uuid,p_case uuid,p_binding uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
BEGIN
 IF auth.jwt()->>'role' IS DISTINCT FROM 'authenticated' OR auth.uid() IS NULL THEN RAISE EXCEPTION 'R25_OPERATOR_DENIED' USING ERRCODE='42501';END IF;
 RETURN schoolnet_private.r25_operator_controls(p_school,p_case,p_binding);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_operator_controls(uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_operator_controls(p_school uuid,p_case uuid,p_binding uuid)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_operator_controls(p_school,p_case,p_binding);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_operator_controls(uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_api_operator_transition(p_school uuid,p_case uuid,p_binding uuid,p_action text,p_configuration_version integer,p_case_version integer,p_expected uuid,p_sha text,p_key uuid,p_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
BEGIN
 IF auth.jwt()->>'role' IS DISTINCT FROM 'authenticated' OR auth.uid() IS NULL THEN RAISE EXCEPTION 'R25_OPERATOR_DENIED' USING ERRCODE='42501';END IF;
 RETURN schoolnet_private.r25_operator_transition(p_school,p_case,p_binding,p_action,p_configuration_version,p_case_version,p_expected,p_sha,p_key,p_reason);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_operator_transition(uuid,uuid,uuid,text,integer,integer,uuid,text,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_operator_transition(p_school uuid,p_case uuid,p_binding uuid,p_action text,p_configuration_version integer,p_case_version integer,p_expected uuid,p_sha text,p_key uuid,p_reason text)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_operator_transition(p_school,p_case,p_binding,p_action,p_configuration_version,p_case_version,p_expected,p_sha,p_key,p_reason);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_operator_transition(uuid,uuid,uuid,text,integer,integer,uuid,text,uuid,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_api_operator_file_proof(p_school uuid,p_case uuid,p_binding uuid,p_action text,p_configuration_version integer,p_case_version integer,p_expected uuid,p_sha text,p_key uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
BEGIN
 IF auth.jwt()->>'role' IS DISTINCT FROM 'authenticated' OR auth.uid() IS NULL THEN RAISE EXCEPTION 'R25_OPERATOR_DENIED' USING ERRCODE='42501';END IF;
 RETURN schoolnet_private.r25_operator_file_proof(p_school,p_case,p_binding,p_action,p_configuration_version,p_case_version,p_expected,p_sha,p_key);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_operator_file_proof(uuid,uuid,uuid,text,integer,integer,uuid,text,uuid) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_operator_file_proof(p_school uuid,p_case uuid,p_binding uuid,p_action text,p_configuration_version integer,p_case_version integer,p_expected uuid,p_sha text,p_key uuid)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_operator_file_proof(p_school,p_case,p_binding,p_action,p_configuration_version,p_case_version,p_expected,p_sha,p_key);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_operator_file_proof(uuid,uuid,uuid,text,integer,integer,uuid,text,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_api_operator_worker_commit(p_school uuid,p_case uuid,p_binding uuid,p_action text,p_configuration_version integer,p_case_version integer,p_expected uuid,p_sha text,p_key uuid,p_actor uuid,p_session uuid,p_exp bigint,p_content bytea)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
BEGIN
 IF auth.jwt()->>'role' IS DISTINCT FROM 'service_role' OR current_setting('role',true) IS DISTINCT FROM 'service_role' THEN RAISE EXCEPTION 'R25_OPERATOR_DENIED' USING ERRCODE='42501';END IF;
 RETURN schoolnet_private.r25_operator_worker_commit(p_school,p_case,p_binding,p_action,p_configuration_version,p_case_version,p_expected,p_sha,p_key,p_actor,p_session,p_exp,p_content);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_operator_worker_commit(uuid,uuid,uuid,text,integer,integer,uuid,text,uuid,uuid,uuid,bigint,bytea) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_r25_operator_worker_commit(p_school uuid,p_case uuid,p_binding uuid,p_action text,p_configuration_version integer,p_case_version integer,p_expected uuid,p_sha text,p_key uuid,p_actor uuid,p_session uuid,p_exp bigint,p_content bytea)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_api_operator_worker_commit(p_school,p_case,p_binding,p_action,p_configuration_version,p_case_version,p_expected,p_sha,p_key,p_actor,p_session,p_exp,p_content);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_r25_operator_worker_commit(uuid,uuid,uuid,text,integer,integer,uuid,text,uuid,uuid,uuid,bigint,bytea) FROM PUBLIC,anon,authenticated,service_role;
-- G4: outer COMMIT


-- G4 CHECKPOINT 36 / 6b104a7900ea22ec422d1d93d62c16edc4516d56 / supabase/proposals/r25f2c2c3b_revision_operator_api_CANDIDATE_ONLY.sql
-- R2.5-F.2-C.2-C.3-B CANDIDATE ONLY. After D2B1 and revised operator controls; bounded roster discovery.
-- No hosted grants, migrations or activation.
-- G4: outer BEGIN
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='60s';
CREATE OR REPLACE FUNCTION schoolnet_private.r25_operator_list(p_school uuid,p_after uuid,p_limit integer)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE who uuid:=auth.uid(); result jsonb;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 IF schoolnet_private.r25_config_scope(p_school,false,false) IS DISTINCT FROM 'school_admin' THEN RAISE EXCEPTION 'R25_OPERATOR_DENIED' USING ERRCODE='42501';END IF;
 IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 50 THEN RAISE EXCEPTION 'R25_OPERATOR_LIST_INVALID' USING ERRCODE='22023';END IF;
 SELECT coalesce(jsonb_agg(x.j ORDER BY x.id),'[]'::jsonb) INTO result FROM (
 SELECT b.id,jsonb_build_object('schoolId',b.school_id,'caseId',b.case_id,'bindingId',b.id,'mode',cv.mode,'configurationVersion',cv.version,'caseVersion',b.case_version,'revision',b.document_revision,'studentName',student.full_name,'className',klass.name,'schoolYearName',yr.name,'periodName',gp.name,'specimenOnly',true) AS j
 FROM schoolnet_private.school_bulletin_publication_bindings b
 JOIN schoolnet_private.school_bulletin_v2_cases c ON c.id=b.case_id AND c.school_id=b.school_id AND c.r25_scope_id IS NOT NULL
 JOIN schoolnet_private.school_bulletin_r25_pedagogical_scopes sc ON sc.id=c.r25_scope_id AND sc.school_id=c.school_id AND sc.configuration_id=b.configuration_id AND sc.school_year_id=c.school_year_id AND sc.class_id=c.class_id AND sc.period_id=c.period_id AND sc.student_id=c.student_id
 JOIN schoolnet_private.school_bulletin_publication_config_versions cv ON cv.id=b.configuration_id AND cv.school_id=b.school_id
 JOIN public.schoolnet_school_memberships m ON m.school_id=b.school_id AND m.user_id=who AND m.member_role='school_admin' AND m.status='active' AND m.revoked_at IS NULL
 AND ((b.approver_id=who AND b.approver_membership_id=m.id AND b.approver_assigned_at=m.assigned_at)
 OR (b.authorizer_id=who AND b.authorizer_membership_id=m.id AND b.authorizer_assigned_at=m.assigned_at)
 OR (b.publisher_id=who AND b.publisher_membership_id=m.id AND b.publisher_assigned_at=m.assigned_at))
 JOIN public.profiles student ON student.id=c.student_id AND student.role::text='student'
 JOIN public.classes klass ON klass.id=c.class_id AND klass.school_id=c.school_id AND klass.school_year_id=c.school_year_id AND klass.learning_context='school'
 JOIN public.school_years yr ON yr.id=c.school_year_id
 JOIN schoolnet_private.school_grading_periods gp ON gp.id=c.period_id AND gp.school_id=c.school_id AND gp.school_year_id=c.school_year_id
 WHERE b.school_id=p_school AND b.document_revision BETWEEN 1 AND 50 AND b.case_version=3*b.document_revision AND (p_after IS NULL OR b.id>p_after)
 AND schoolnet_private.r25_actor_matrix(cv.mode,b.requester_id,b.approver_id,b.authorizer_id,b.publisher_id)
 ORDER BY b.id LIMIT p_limit
 ) x;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN result;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_operator_list(uuid,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
-- G4: outer COMMIT

DO $g4_preserve$ DECLARE b record; nr bigint; dg text; BEGIN
 FOR b IN SELECT * FROM pg_temp.r25_g4_legacy_before LOOP
 EXECUTE format('SELECT count(*), encode(sha256(convert_to(coalesce(string_agg(to_jsonb(t)::text, chr(10) ORDER BY to_jsonb(t)::text),''''),''UTF8'')),''hex'') FROM (SELECT %s FROM %s) t',b.cols,b.relation::regclass) INTO nr,dg;
 IF nr<>b.row_count OR dg<>b.row_digest THEN RAISE EXCEPTION 'R25_G4_LEGACY_DATA_CHANGED %',b.relation; END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_class WHERE oid=to_regclass(b.relation) AND relacl::text IS NOT DISTINCT FROM b.acl AND relrowsecurity=b.rls AND relforcerowsecurity=b.force_rls) THEN RAISE EXCEPTION 'R25_G4_LEGACY_ACL_CHANGED %',b.relation; END IF;
 END LOOP; END $g4_preserve$;
DO $g4_postflight$ DECLARE x text; r text; f record; t record; used boolean; BEGIN
 FOREACH x IN ARRAY ARRAY['schoolnet_private.school_bulletin_publication_config_versions','schoolnet_private.school_bulletin_r25_pedagogical_scopes','schoolnet_private.school_bulletin_publication_bindings','schoolnet_private.school_bulletin_publication_windows','schoolnet_private.school_bulletin_publication_pending_events','schoolnet_private.school_bulletin_publication_receipts','schoolnet_private.school_bulletin_publication_final_events','schoolnet_private.school_bulletin_r25_scope_closures','schoolnet_private.school_bulletin_r25_pdf_reservations','schoolnet_private.school_bulletin_r25_approval_reopenings','schoolnet_private.school_bulletin_r25_family_grants','schoolnet_private.school_bulletin_r25_family_revocations','schoolnet_private.school_bulletin_r25_simplified_commands']::text[] LOOP
 SELECT c.* INTO t FROM pg_class c WHERE c.oid=to_regclass(x) AND c.relkind='r';
 IF NOT FOUND OR NOT t.relrowsecurity THEN RAISE EXCEPTION 'R25_G4_TABLE_RLS %',x; END IF;
 IF EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid=t.oid AND NOT convalidated) THEN RAISE EXCEPTION 'R25_G4_UNVALIDATED_CONSTRAINT %',x; END IF;
 FOREACH r IN ARRAY ARRAY['anon','authenticated','service_role']::text[] LOOP IF has_table_privilege(r,t.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') OR has_any_column_privilege(r,t.oid,'SELECT,INSERT,UPDATE,REFERENCES') THEN RAISE EXCEPTION 'R25_G4_TABLE_ACL % %',x,r; END IF; END LOOP;
 IF EXISTS(SELECT 1 FROM aclexplode(coalesce(t.relacl,acldefault('r',t.relowner))) a WHERE a.grantee<>t.relowner) OR EXISTS(SELECT 1 FROM pg_attribute att CROSS JOIN LATERAL aclexplode(att.attacl) a WHERE att.attrelid=t.oid AND a.grantee<>t.relowner) THEN RAISE EXCEPTION 'R25_G4_UNEXPECTED_TABLE_GRANT %',x; END IF;
 EXECUTE format('SELECT EXISTS(SELECT 1 FROM %s)',x::regclass) INTO used; IF used THEN RAISE EXCEPTION 'R25_G4_NONEMPTY_NEW_TABLE %',x; END IF;
 END LOOP;
 FOREACH x IN ARRAY ARRAY['schoolnet_private.r25_config_immutable','schoolnet_private.r25_config_scope','schoolnet_private.r25_config_get','schoolnet_private.r25_config_set','schoolnet_private.r25_config_history','public.schoolnet_bulletin_publication_configuration','public.schoolnet_bulletin_publication_configure','public.schoolnet_bulletin_publication_config_history','schoolnet_private.r25_ped_valid','schoolnet_private.r25_register_ped_scope','schoolnet_private.r25_ped_scope','schoolnet_private.r25_ped_has_grant','schoolnet_private.r25_ped_subject_allowed','schoolnet_private.r25_ped_live_source','schoolnet_private.r25_ped_current_snapshot','schoolnet_private.r25_ped_ranking','schoolnet_private.r25_ped_subject_source','schoolnet_private.r25_ped_subject_read','schoolnet_private.r25_ped_identity_read','schoolnet_private.r25_ped_council_source','schoolnet_private.r25_ped_council_read','schoolnet_private.r25_ped_package','schoolnet_private.r25_ped_approved_source','schoolnet_private.r25_verify_approved_source','schoolnet_private.r25_ped_physical_guard','schoolnet_private.r25_ped_config_fence','schoolnet_private.r25_ped_writer_scope','schoolnet_private.r25_ped_writer_finish','schoolnet_private.r25_ped_activate_policy','schoolnet_private.r25_ped_subject_write','schoolnet_private.r25_ped_council_write','schoolnet_private.r25_ped_identity_write','schoolnet_private.r25_ped_submit','schoolnet_private.r25_ped_approve','schoolnet_private.r25_admin_context','schoolnet_private.r25_api_admin_open_scope','public.schoolnet_bulletin_r25_admin_open_scope','schoolnet_private.r25_api_admin_scope_list','public.schoolnet_bulletin_r25_admin_scope_list','schoolnet_private.r25_admin_discovery_contexts','schoolnet_private.r25_api_admin_context_options','public.schoolnet_bulletin_r25_admin_context_options','schoolnet_private.r25_api_admin_student_options','public.schoolnet_bulletin_r25_admin_student_options','schoolnet_private.r25_api_admin_staff_options','public.schoolnet_bulletin_r25_admin_staff_options','schoolnet_private.r25_ped_api_actor','schoolnet_private.r25_ped_api_scope','schoolnet_private.r25_api_pedagogical_list','public.schoolnet_bulletin_r25_pedagogical_list','schoolnet_private.r25_api_pedagogical_read','public.schoolnet_bulletin_r25_pedagogical_read','schoolnet_private.r25_api_pedagogical_identity_write','public.schoolnet_bulletin_r25_pedagogical_identity_write','schoolnet_private.r25_api_pedagogical_subject_write','public.schoolnet_bulletin_r25_pedagogical_subject_write','schoolnet_private.r25_api_pedagogical_council_write','public.schoolnet_bulletin_r25_pedagogical_council_write','schoolnet_private.r25_api_pedagogical_submit','public.schoolnet_bulletin_r25_pedagogical_submit','schoolnet_private.r25_api_pedagogical_approve','public.schoolnet_bulletin_r25_pedagogical_approve','schoolnet_private.r25_appreciation_insert_guard','schoolnet_private.r25_api_pedagogical_appreciation_read','public.schoolnet_bulletin_r25_pedagogical_appreciation_read','schoolnet_private.r25_api_pedagogical_appreciation_write','public.schoolnet_bulletin_r25_pedagogical_appreciation_write','schoolnet_private.r25_revision_transition_complete','schoolnet_private.r25_api_pedagogical_revision_read','public.schoolnet_bulletin_r25_pedagogical_revision_read','schoolnet_private.r25_api_pedagogical_revision_decide','public.schoolnet_bulletin_r25_pedagogical_revision_decide','schoolnet_private.r25_api_pedagogical_revision_submit','public.schoolnet_bulletin_r25_pedagogical_revision_submit','schoolnet_private.r25_api_pedagogical_revision_approve','public.schoolnet_bulletin_r25_pedagogical_revision_approve','schoolnet_private.r25_actor_matrix','schoolnet_private.r25_membership','schoolnet_private.r25_binding_no_legacy','schoolnet_private.r25_config_binding_fence','schoolnet_private.r25_bind_case','schoolnet_private.r25_require_binding_actor','schoolnet_private.r25_legacy_insert_fence','schoolnet_private.r25_open_publication_window','schoolnet_private.r25_pending_evidence','schoolnet_private.r25_pending_transition','schoolnet_private.r25_pending_final_fence','schoolnet_private.r25_final_request','schoolnet_private.r25_issue_receipt','schoolnet_private.r25_live_source_check','schoolnet_private.r25_finalize','schoolnet_private.r25_withdraw','schoolnet_private.r25_scope_for_case','schoolnet_private.r25_pdf_path','schoolnet_private.r25_pdf_physical_guard','schoolnet_private.r25_pdf_write','schoolnet_private.r25_close_ped_scope','schoolnet_private.r25_revision_binding_fence','schoolnet_private.r25_api_pdf_worker','public.schoolnet_bulletin_r25_pdf_worker','schoolnet_private.r25_pdf_reservation_revision_guard','schoolnet_private.r25_pdf_scope_for_case','schoolnet_private.r25_revision_publication_scope','schoolnet_private.r25_reopen_context','schoolnet_private.r25_reopen_insert_guard','schoolnet_private.r25_api_pedagogical_approval_reopen','public.schoolnet_bulletin_r25_pedagogical_approval_reopen','schoolnet_private.r25_assert_approval_not_reopened','schoolnet_private.r25_reopening_proof','schoolnet_private.r25_revision_editable','schoolnet_private.r25_api_pedagogical_revision_reopen_read','public.schoolnet_bulletin_r25_pedagogical_revision_reopen_read','schoolnet_private.r25_api_admin_circuit_reopen_read','public.schoolnet_bulletin_r25_admin_circuit_reopen_read','schoolnet_private.r25_api_admin_bind_open','public.schoolnet_bulletin_r25_admin_bind_open','schoolnet_private.r25_api_admin_circuit_read','public.schoolnet_bulletin_r25_admin_circuit_read','schoolnet_private.r25_api_admin_abandon','public.schoolnet_bulletin_r25_admin_abandon','schoolnet_private.r25_api_admin_close_scope','public.schoolnet_bulletin_r25_admin_close_scope','schoolnet_private.r25_api_admin_emergency_withdraw','public.schoolnet_bulletin_r25_admin_emergency_withdraw','schoolnet_private.r25_family_recipient_current','schoolnet_private.r25_family_grant','schoolnet_private.r25_family_revoke','schoolnet_private.r25_family_manifest','schoolnet_private.r25_family_download_proof','schoolnet_private.r25_family_list','schoolnet_private.r25_family_verify_bytes','schoolnet_private.r25_issue_receipt_core','schoolnet_private.r25_publish_simplified','schoolnet_private.r25_operator_controls','schoolnet_private.r25_family_api_list','schoolnet_private.r25_family_api_proof','public.schoolnet_bulletin_r25_family_list','public.schoolnet_bulletin_r25_family_download_proof','schoolnet_private.r25_api_admin_family_grant','public.schoolnet_bulletin_r25_admin_family_grant','schoolnet_private.r25_api_admin_family_revoke','public.schoolnet_bulletin_r25_admin_family_revoke','schoolnet_private.r25_api_admin_family_list','public.schoolnet_bulletin_r25_admin_family_list','schoolnet_private.r25_api_admin_recipient_options','public.schoolnet_bulletin_r25_admin_recipient_options','schoolnet_private.r25_operator_list','schoolnet_private.r25_operator_transition','schoolnet_private.r25_operator_file_proof','schoolnet_private.r25_operator_worker_commit','schoolnet_private.r25_api_operator_list','public.schoolnet_bulletin_r25_operator_list','schoolnet_private.r25_api_operator_controls','public.schoolnet_bulletin_r25_operator_controls','schoolnet_private.r25_api_operator_transition','public.schoolnet_bulletin_r25_operator_transition','schoolnet_private.r25_api_operator_file_proof','public.schoolnet_bulletin_r25_operator_file_proof','schoolnet_private.r25_api_operator_worker_commit','public.schoolnet_bulletin_r25_operator_worker_commit']::text[] LOOP
 IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname||'.'||p.proname=x)<>1 THEN RAISE EXCEPTION 'R25_G4_FUNCTION_MISSING_OR_AMBIGUOUS %',x; END IF;
 SELECT p.*,n.nspname INTO f FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname||'.'||p.proname=x;
 FOREACH r IN ARRAY ARRAY['anon','authenticated','service_role']::text[] LOOP IF has_function_privilege(r,f.oid,'EXECUTE') THEN RAISE EXCEPTION 'R25_G4_FUNCTION_ACL % %',x,r; END IF; END LOOP;
 IF EXISTS(SELECT 1 FROM aclexplode(coalesce(f.proacl,acldefault('f',f.proowner))) a WHERE a.grantee<>f.proowner AND a.privilege_type='EXECUTE') THEN RAISE EXCEPTION 'R25_G4_UNEXPECTED_EXECUTE %',x; END IF;
 IF f.prosecdef AND (f.nspname='public' OR array_position(f.proconfig,'search_path=pg_catalog') IS NULL) THEN RAISE EXCEPTION 'R25_G4_DEFINER_FENCE %',x; END IF;
 END LOOP; END $g4_postflight$;
-- G4 FINAL CHECKPOINT: all assertions passed, one commit follows.
$r25_g5_sql$;
END $r25_g5_atomic$;
