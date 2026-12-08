-- Local disposable UI controls only; reuse G5C1 emission and D7 withdrawal.
DO $guard$
BEGIN
 IF to_regprocedure('schoolnet_private.s4g5c_commit_verified_pdf(uuid,integer,text,text,uuid,bigint,text)') IS NULL
 OR (SELECT count(*) FROM public.schoolnet_schools)<>2
 OR NOT EXISTS(SELECT 1 FROM public.schoolnet_schools WHERE id='00000000-0000-4000-8000-000000000010')
 OR NOT EXISTS(SELECT 1 FROM public.schoolnet_schools WHERE id='00000000-0000-4000-8000-000000000011')
 OR (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_cases)<>0
 THEN RAISE EXCEPTION 'S4G5C2_FRESH_DISPOSABLE_ONLY';END IF;
END $guard$;
CREATE FUNCTION schoolnet_private.s4g5c2_admin_controls(p_case uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE actor uuid:=auth.uid(); c schoolnet_private.school_bulletin_v2_cases%ROWTYPE;
 a schoolnet_private.school_bulletin_v2_pdf_artifacts%ROWTYPE; pub schoolnet_private.school_bulletin_v2_publications%ROWTYPE;
 ready boolean:=false; visa_valid boolean:=false; decide boolean; visa_grant boolean; execute_grant boolean; withdraw_grant boolean;
 pdf jsonb:=NULL;
BEGIN
 IF actor IS NULL THEN RAISE EXCEPTION 'S4G5C2_DENIED' USING ERRCODE='42501';END IF;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case;
 IF NOT FOUND THEN RAISE EXCEPTION 'S4G5C2_DENIED' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.c3c3_require_school_admin(c.school_id);
 IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_snapshots s
 WHERE s.id=c.snapshot_id AND s.school_id=c.school_id AND s.document_revision=c.document_revision
 AND s.source_projection->>'projection'='schoolnet_v2_pedagogical_draft_v1'
 AND s.source_digest=encode(sha256(convert_to(s.source_projection::text,'UTF8')),'hex'))
 THEN RAISE EXCEPTION 'S4G5C2_PEDAGOGICAL_CASE_REQUIRED' USING ERRCODE='42501';END IF;
 decide:=schoolnet_private.s4g4b_has_grant(c.school_id,actor,'decide');
 visa_grant:=schoolnet_private.s4g4b_has_grant(c.school_id,actor,'authorize_publication');
 execute_grant:=schoolnet_private.s4g4b_has_grant(c.school_id,actor,'execute_publication');
 withdraw_grant:=schoolnet_private.s4g4b_has_grant(c.school_id,actor,'withdraw');
 IF c.state IN ('approved','authorized_for_publication') THEN
  BEGIN PERFORM schoolnet_private.s4g5a_approved_source(c.id);ready:=true;
  EXCEPTION WHEN insufficient_privilege OR invalid_parameter_value THEN ready:=false;END;
 END IF;
 IF c.state IN ('approved','authorized_for_publication','published','withdrawn') THEN
  BEGIN a:=schoolnet_private.s4g5b_current_pdf(c);
   pdf:=jsonb_build_object('sha256',a.pdf_sha256,'bytes',a.bytes,'preparedAt',a.prepared_at);
  EXCEPTION WHEN insufficient_privilege THEN pdf:=NULL;END;
 END IF;
 SELECT * INTO pub FROM schoolnet_private.school_bulletin_v2_publications x WHERE x.case_id=c.id AND x.school_id=c.school_id;
 IF c.state='authorized_for_publication' AND ready AND pdf IS NOT NULL THEN
  visa_valid:=EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events e JOIN public.profiles p ON p.id=e.actor_id
   JOIN public.schoolnet_school_memberships m ON m.user_id=p.id AND m.school_id=c.school_id
   WHERE e.case_id=c.id AND e.school_id=c.school_id AND e.actor_id=c.publication_authorizer_id AND e.action='publication_authorized'
   AND e.to_version=c.row_version AND e.reason=schoolnet_private.s4g5b_visa_binding(c.snapshot_id,a.pdf_sha256)
   AND p.role::text='school_admin' AND m.member_role='school_admin' AND m.status='active' AND m.revoked_at IS NULL)
   AND schoolnet_private.s4g4b_has_grant(c.school_id,c.publication_authorizer_id,'authorize_publication')
   AND c.publication_authorizer_id IS DISTINCT FROM c.approver_id AND c.publication_authorizer_id IS DISTINCT FROM c.requester_id;
 END IF;
 RETURN jsonb_build_object('caseId',c.id,'version',c.row_version,'documentRevision',c.document_revision,'state',c.state,'pdf',pdf,
 'canPrepare',ready AND c.state='approved' AND decide AND actor IS NOT DISTINCT FROM c.approver_id AND pdf IS NULL,
 'canPreview',COALESCE(pdf IS NOT NULL AND (decide OR visa_grant OR execute_grant OR withdraw_grant)
 AND ((ready AND c.state IN ('approved','authorized_for_publication')) OR
 (c.state='published' AND pub.withdrawn_at IS NULL AND pub.artifact_digest=a.pdf_sha256 AND pub.artifact_ref=a.object_path)),false),
 'canPublish',visa_valid AND execute_grant AND actor IS DISTINCT FROM c.requester_id AND actor IS DISTINCT FROM c.approver_id
 AND actor IS DISTINCT FROM c.publication_authorizer_id AND pub.id IS NULL,
 'canWithdraw',withdraw_grant AND c.state='published' AND pub.id IS NOT NULL AND pub.withdrawn_at IS NULL,
 'publishedAt',pub.published_at,'withdrawnAt',pub.withdrawn_at);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g5c2_admin_controls(uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4g5c2_admin_controls(uuid) TO authenticated;
CREATE FUNCTION public.schoolnet_bulletin_v2_prototype_emission_controls(p_case_id uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g5c2_admin_controls(p_case_id);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_v2_prototype_emission_controls(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.schoolnet_bulletin_v2_prototype_emission_controls(uuid) TO authenticated;
SELECT 'S4G5C2_ADMIN_CONTROLS_READY' AS verdict;
