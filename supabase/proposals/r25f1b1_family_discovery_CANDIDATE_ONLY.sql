-- R2.5-F.1-B.1 CANDIDATE ONLY: bounded read-only eligibility discovery.
BEGIN;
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
COMMIT;
