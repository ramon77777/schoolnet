-- R2.5-F.1-A FAMILY ADMIN — CANDIDATE ONLY.
-- Install in dependency order. No hosted migration, grants, or UI activation.
BEGIN;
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
COMMIT;
