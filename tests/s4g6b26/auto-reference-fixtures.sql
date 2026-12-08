-- Disposable PostgreSQL only. Synthetic originals exercise the actual new wrappers.
CREATE ROLE anon NOLOGIN;
CREATE ROLE authenticated NOLOGIN;
CREATE ROLE service_role NOLOGIN;
CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_identity_attendance(uuid,uuid,uuid,uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER AS $f$
BEGIN
 IF $1 IS DISTINCT FROM '00000000-0000-4000-8000-000000000001'::uuid OR current_setting('qa.actor',true) NOT IN ('admin','teacher') THEN RAISE EXCEPTION 'DENIED' USING ERRCODE='42501';END IF;
 RETURN jsonb_build_object('schoolYearId','00000000-0000-4000-8000-000000000002','identity',jsonb_build_object('canEdit',current_setting('qa.actor',true)='admin','recordId',NULLIF(current_setting('qa.record',true),''),'sourceReference',NULLIF(current_setting('qa.ref',true),'')));
END $f$;
CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_identity_save(uuid,uuid,uuid,uuid,uuid,jsonb,text,text)
RETURNS jsonb LANGUAGE plpgsql SECURITY INVOKER AS $f$
BEGIN
 IF current_setting('qa.actor',true)<>'admin' OR $6->>'sourceReference' IS NULL OR $6->>'sourceReference'='AUTO' THEN RAISE EXCEPTION 'ORIGINAL_DENIED' USING ERRCODE='42501';END IF;
 RETURN jsonb_build_object('identity',$6,'expected',$5,'photo',$7,'base64',$8);
END $f$;
CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_council(uuid,uuid,uuid,uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER AS $f$
BEGIN
 IF $1 IS DISTINCT FROM '00000000-0000-4000-8000-000000000001'::uuid THEN RAISE EXCEPTION 'DENIED' USING ERRCODE='42501';END IF;
 RETURN jsonb_build_object('canPropose',current_setting('qa.actor',true)='teacher');
END $f$;
CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_council_action(uuid,uuid,uuid,uuid,text,uuid,text,jsonb,text)
RETURNS jsonb LANGUAGE plpgsql SECURITY INVOKER AS $f$
BEGIN
 IF $5='proposed' AND (current_setting('qa.actor',true)<>'teacher' OR $8->>'reference' IS NULL OR $8->>'reference'='AUTO') THEN RAISE EXCEPTION 'ORIGINAL_DENIED' USING ERRCODE='42501';END IF;
 IF $5<>'proposed' AND current_setting('qa.actor',true)<>'admin' THEN RAISE EXCEPTION 'ORIGINAL_DENIED' USING ERRCODE='42501';END IF;
 RETURN jsonb_build_object('action',$5,'decision',$8,'expected',$6,'digest',$7,'reason',$9);
END $f$;
