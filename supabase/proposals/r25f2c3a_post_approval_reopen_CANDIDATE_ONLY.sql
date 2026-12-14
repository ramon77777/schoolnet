-- R2.5-F.2-C.3-A CANDIDATE ONLY: immutable reopening authorization.
-- Install after the revised PDF service and publication kernel, before any
-- activation. Does NOT permit editing or resubmission yet. No hosted grants.
BEGIN;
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
COMMIT;
