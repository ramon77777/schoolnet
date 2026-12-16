-- F2C2A companion fence: install AFTER C2B2C and BEFORE any revised approval grants.
BEGIN;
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
COMMIT;
