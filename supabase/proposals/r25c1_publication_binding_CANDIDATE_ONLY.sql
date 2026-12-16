-- R2.5-C.1 CANDIDATE ONLY: immutable binding and actor policy.
-- Internal kernel only; no API or publication transition. Requires R2.5-B.
-- R2's fixed-scope tables and functions remain untouched. Do not install on hosted DB.
BEGIN;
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
COMMIT;
