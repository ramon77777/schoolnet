-- R2.5-C.2-B.2-C CANDIDATE ONLY. End-to-end internal publication.
-- No hosted migration, API permissions, Edge deployment, or real student data.
BEGIN;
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

COMMIT;
