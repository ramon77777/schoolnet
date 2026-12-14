-- R2.5-F.2-C.3-C CANDIDATE ONLY: no hosted grants, migrations or activation.
BEGIN;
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
COMMIT;
