-- S4-G.5-B: visa / authorization of the EXACT prepared PDF in the disposable lab.
-- Administrative audit event, not a digital signature and not publication.
DO $guard$
BEGIN
 IF to_regprocedure('schoolnet_private.s4g5a_approved_source(uuid)') IS NULL
 OR to_regclass('schoolnet_private.school_bulletin_v2_pdf_artifacts') IS NULL
 OR (SELECT count(*) FROM public.schoolnet_schools)<>2
 OR NOT EXISTS(SELECT 1 FROM public.schoolnet_schools WHERE id='00000000-0000-4000-8000-000000000010')
 OR NOT EXISTS(SELECT 1 FROM public.schoolnet_schools WHERE id='00000000-0000-4000-8000-000000000011')
 OR (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_cases)<>0
 OR to_regprocedure('public.schoolnet_v8_s4d7_publication_transition(uuid,text,integer,text,text)') IS NOT NULL
 THEN RAISE EXCEPTION 'S4G5B_FRESH_PEDAGOGICAL_LAB_ONLY';END IF;
END $guard$;

-- The immutable D6 manifest identifies the bytes. Never return object paths.
CREATE FUNCTION schoolnet_private.s4g5b_current_pdf(c schoolnet_private.school_bulletin_v2_cases)
RETURNS schoolnet_private.school_bulletin_v2_pdf_artifacts
LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
DECLARE a schoolnet_private.school_bulletin_v2_pdf_artifacts%ROWTYPE;
BEGIN
 SELECT x.* INTO a FROM schoolnet_private.school_bulletin_v2_pdf_artifacts x
 JOIN schoolnet_private.school_bulletin_v2_snapshots s ON s.id=x.snapshot_id AND s.school_id=x.school_id
 JOIN storage.buckets b ON b.id=x.bucket_id AND b.public=false
 JOIN storage.objects o ON o.bucket_id=b.id AND o.name=x.object_path
 WHERE x.school_id=c.school_id AND x.case_id=c.id AND x.snapshot_id=c.snapshot_id
 AND x.document_revision=c.document_revision AND x.status='prepared'
 AND s.source_digest=x.source_digest AND s.document_revision=c.document_revision
 AND x.bucket_id='schoolnet-v8-s4d6-private-lab';
 IF NOT FOUND THEN RAISE EXCEPTION 'S4G5B_PRIVATE_PDF_REQUIRED' USING ERRCODE='42501';END IF;
 RETURN a;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g5b_current_pdf(schoolnet_private.school_bulletin_v2_cases) FROM PUBLIC,anon,authenticated,service_role;

-- Bind the visa to the exact snapshot + PDF via an immutable existing event.
CREATE FUNCTION schoolnet_private.s4g5b_visa_binding(p_snapshot uuid,p_sha text)
RETURNS text LANGUAGE sql IMMUTABLE STRICT SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT 'VISA_LAB snapshot='||p_snapshot::text||' pdf_sha256='||p_sha;
$f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g5b_visa_binding(uuid,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.s4g5b_authorize(p_case uuid,p_version integer,p_sha text,p_key text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE actor uuid:=auth.uid(); c schoolnet_private.school_bulletin_v2_cases%ROWTYPE;
 a schoolnet_private.school_bulletin_v2_pdf_artifacts%ROWTYPE; e schoolnet_private.school_bulletin_v2_events%ROWTYPE;
 k text; binding text;
BEGIN
 IF actor IS NULL OR public.get_my_role()::text IS DISTINCT FROM 'school_admin'
 OR p_case IS NULL OR p_version IS NULL OR p_version<1 OR p_sha IS NULL OR p_sha !~ '^[0-9a-f]{64}$'
 OR p_key IS NULL OR length(p_key) NOT BETWEEN 8 AND 100
 THEN RAISE EXCEPTION 'S4G5B_VISA_DENIED' USING ERRCODE='42501';END IF;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case;
 IF NOT FOUND THEN RAISE EXCEPTION 'S4G5B_VISA_DENIED' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.c3c3_require_school_admin(c.school_id);
 IF NOT schoolnet_private.s4g4b_has_grant(c.school_id,actor,'authorize_publication')
 THEN RAISE EXCEPTION 'S4G5B_VISA_MANDATE_REQUIRED' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM public.classes WHERE id=c.class_id FOR UPDATE;
 SELECT * INTO STRICT c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case FOR UPDATE;
 PERFORM schoolnet_private.c3c3_require_school_admin(c.school_id);
 IF NOT schoolnet_private.s4g4b_has_grant(c.school_id,actor,'authorize_publication')
 OR actor IS NOT DISTINCT FROM c.requester_id OR actor IS NOT DISTINCT FROM c.approver_id
 OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_publications x WHERE x.case_id=c.id)
 THEN RAISE EXCEPTION 'S4G5B_SEPARATION_OR_MANDATE' USING ERRCODE='42501';END IF;
 k:='pedagogical-visa:'||p_key;
 binding:=schoolnet_private.s4g5b_visa_binding(c.snapshot_id,p_sha);
 SELECT * INTO e FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND idempotency_key=k;
 IF FOUND THEN
  IF e.actor_id<>actor OR e.action<>'publication_authorized' OR e.from_version<>p_version
  OR e.reason IS DISTINCT FROM binding OR c.state<>'authorized_for_publication'
  OR c.row_version<>e.to_version OR c.publication_authorizer_id IS DISTINCT FROM actor
  THEN RAISE EXCEPTION 'S4G5B_REPLAY_CONFLICT' USING ERRCODE='PT409';END IF;
  a:=schoolnet_private.s4g5b_current_pdf(c);
  IF a.pdf_sha256 IS DISTINCT FROM p_sha THEN RAISE EXCEPTION 'S4G5B_PDF_CHANGED' USING ERRCODE='PT409';END IF;
  -- Replay confirms the historical event, not a new authorization/freshness.
  RETURN jsonb_build_object('caseId',c.id,'state',c.state,'version',c.row_version,'replayed',true);
 END IF;
 IF c.row_version<>p_version THEN RAISE EXCEPTION 'S4G5B_STALE_VERSION' USING ERRCODE='PT409';END IF;
 IF c.state<>'approved' THEN RAISE EXCEPTION 'S4G5B_APPROVAL_REQUIRED' USING ERRCODE='42501';END IF;
 -- This uses the actual caller's identity and validates the original
 -- approver, submitter, policy and live source. No actor substitution.
 PERFORM schoolnet_private.s4g5a_approved_source(c.id);
 a:=schoolnet_private.s4g5b_current_pdf(c);
 IF a.pdf_sha256 IS DISTINCT FROM p_sha THEN RAISE EXCEPTION 'S4G5B_PDF_CHANGED' USING ERRCODE='PT409';END IF;
 UPDATE schoolnet_private.school_bulletin_v2_cases SET state='authorized_for_publication',
 publication_authorizer_id=actor,row_version=row_version+1,updated_at=clock_timestamp() WHERE id=c.id;
 INSERT INTO schoolnet_private.school_bulletin_v2_events(school_id,case_id,actor_id,action,from_state,to_state,from_version,to_version,idempotency_key,reason,created_at)
 VALUES(c.school_id,c.id,actor,'publication_authorized',c.state,'authorized_for_publication',c.row_version,c.row_version+1,k,binding,
 GREATEST(clock_timestamp(),(SELECT max(x.created_at)+interval '1 microsecond' FROM schoolnet_private.school_bulletin_v2_events x WHERE x.case_id=c.id)));
 RETURN jsonb_build_object('caseId',c.id,'state','authorized_for_publication','version',c.row_version+1,'replayed',false);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g5b_authorize(uuid,integer,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4g5b_authorize(uuid,integer,text,text) TO authenticated;
CREATE FUNCTION public.schoolnet_bulletin_v2_prototype_authorize_visa(p_case_id uuid,p_expected_version integer,p_pdf_sha256 text,p_idempotency_key text)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g5b_authorize(p_case_id,p_expected_version,p_pdf_sha256,p_idempotency_key);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_v2_prototype_authorize_visa(uuid,integer,text,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.schoolnet_bulletin_v2_prototype_authorize_visa(uuid,integer,text,text) TO authenticated;

CREATE FUNCTION schoolnet_private.s4g5b_visa_controls(p_case uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE actor uuid:=auth.uid(); c schoolnet_private.school_bulletin_v2_cases%ROWTYPE;
 a schoolnet_private.school_bulletin_v2_pdf_artifacts%ROWTYPE; can_authorize boolean:=false; ready boolean:=false; pdf jsonb:=NULL;
BEGIN
 IF actor IS NULL OR public.get_my_role()::text IS DISTINCT FROM 'school_admin'
 THEN RAISE EXCEPTION 'S4G5B_VISA_DENIED' USING ERRCODE='42501';END IF;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case;
 IF NOT FOUND THEN RAISE EXCEPTION 'S4G5B_VISA_DENIED' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.c3c3_require_school_admin(c.school_id);
 PERFORM schoolnet_private.s4g4b_current_snapshot(c);
 IF c.state IN ('approved','authorized_for_publication') THEN
  BEGIN
   a:=schoolnet_private.s4g5b_current_pdf(c);
   pdf:=jsonb_build_object('sha256',a.pdf_sha256,'bytes',a.bytes,'preparedAt',a.prepared_at);
  EXCEPTION WHEN insufficient_privilege THEN pdf:=NULL;END;
 END IF;
 IF c.state='approved' AND pdf IS NOT NULL THEN
  BEGIN PERFORM schoolnet_private.s4g5a_approved_source(c.id);ready:=true;
  EXCEPTION WHEN insufficient_privilege THEN ready:=false;END;
 END IF;
 can_authorize:=ready AND schoolnet_private.s4g4b_has_grant(c.school_id,actor,'authorize_publication')
 AND actor IS DISTINCT FROM c.requester_id AND actor IS DISTINCT FROM c.approver_id;
 RETURN jsonb_build_object('caseId',c.id,'version',c.row_version,'documentRevision',c.document_revision,
 'state',c.state,'canAuthorize',can_authorize,'sourceReady',ready,'pdf',pdf);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g5b_visa_controls(uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4g5b_visa_controls(uuid) TO authenticated;
CREATE FUNCTION public.schoolnet_bulletin_v2_prototype_visa_controls(p_case_id uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g5b_visa_controls(p_case_id);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_v2_prototype_visa_controls(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.schoolnet_bulletin_v2_prototype_visa_controls(uuid) TO authenticated;
SELECT 'S4G5B_VISA_LAB_READY' AS verdict;
