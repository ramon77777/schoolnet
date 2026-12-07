-- B2.6-A: additive candidate, NOT installed. Existing B2.5 and R1/R2 unchanged.
-- Exact references derived from stable existing primary keys, no counter or new table.
BEGIN;
SET LOCAL lock_timeout='4s';
SET LOCAL statement_timeout='30s';
CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_identity_save_auto(
 p_school_id uuid,p_period_id uuid,p_class_id uuid,p_student_id uuid,p_expected_event_id uuid,p_identity jsonb,p_photo_action text,p_photo_base64 text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
DECLARE current_data jsonb; ref text;
BEGIN
 -- Existing read checks the live authenticated session, scope and grant.
 current_data:=public.schoolnet_bulletin_v2_pilot_identity_attendance(p_school_id,p_period_id,p_class_id,p_student_id);
 IF current_data->'identity'->'canEdit' IS DISTINCT FROM 'true'::jsonb THEN RAISE EXCEPTION 'B26_IDENTITY_DENIED' USING ERRCODE='42501';END IF;
 IF current_data->'identity'->>'recordId' IS DISTINCT FROM p_expected_event_id::text THEN RAISE EXCEPTION 'B26_IDENTITY_CHANGED' USING ERRCODE='PT409';END IF;
 IF jsonb_typeof(p_identity) IS DISTINCT FROM 'object' OR NOT(p_identity ? 'sourceReference') THEN RAISE EXCEPTION 'B26_IDENTITY_FIELDS' USING ERRCODE='22023';END IF;
 IF p_identity->>'sourceReference'='AUTO' THEN
  -- Keep a verified earlier documentary reference. Otherwise issue an internal
  -- annual dossier identifier, not a national matricule or proof of the document.
  ref:=COALESCE(current_data->'identity'->>'sourceReference','SN-DOS-'||replace(p_school_id::text,'-','')||'-'||replace(current_data->>'schoolYearId','-','')||'-'||replace(p_student_id::text,'-',''));
  p_identity:=jsonb_set(p_identity,'{sourceReference}',to_jsonb(ref));
 END IF;
 -- All original field, actor, session, expected version and photo checks remain.
 RETURN public.schoolnet_bulletin_v2_pilot_identity_save(p_school_id,p_period_id,p_class_id,p_student_id,p_expected_event_id,p_identity,p_photo_action,p_photo_base64);
END $f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_v2_pilot_identity_save_auto(uuid,uuid,uuid,uuid,uuid,jsonb,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.schoolnet_bulletin_v2_pilot_identity_save_auto(uuid,uuid,uuid,uuid,uuid,jsonb,text,text) TO authenticated;

CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_council_action_auto(
 p_school_id uuid,p_period_id uuid,p_class_id uuid,p_student_id uuid,p_action text,p_expected_event_id uuid,p_expected_digest text,p_decision jsonb,p_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
DECLARE current_data jsonb; ref text; council_day text;
BEGIN
 IF p_action='proposed' THEN
  current_data:=public.schoolnet_bulletin_v2_pilot_council(p_school_id,p_period_id,p_class_id,p_student_id);
  IF current_data->'canPropose' IS DISTINCT FROM 'true'::jsonb THEN RAISE EXCEPTION 'B26_COUNCIL_DENIED' USING ERRCODE='42501';END IF;
  IF jsonb_typeof(p_decision) IS DISTINCT FROM 'object' OR NOT(p_decision ? 'reference') OR p_decision->>'reference' IS DISTINCT FROM 'AUTO' THEN RAISE EXCEPTION 'B26_COUNCIL_FIELDS' USING ERRCODE='22023';END IF;
  council_day:=p_decision->>'councilDate';
  IF council_day IS NULL OR council_day !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN RAISE EXCEPTION 'B26_COUNCIL_DATE' USING ERRCODE='22023';END IF;
  -- Same class, grading period and actual council date = same internal PV identifier.
  -- Class and period UUIDs are already unique primary keys. No truncation/collision.
  ref:='SN-PV-'||replace(p_class_id::text,'-','')||'-'||replace(p_period_id::text,'-','')||'-'||replace(council_day,'-','');
  p_decision:=jsonb_set(p_decision,'{reference}',to_jsonb(ref));
 END IF;
 RETURN public.schoolnet_bulletin_v2_pilot_council_action(p_school_id,p_period_id,p_class_id,p_student_id,p_action,p_expected_event_id,p_expected_digest,p_decision,p_reason);
END $f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_v2_pilot_council_action_auto(uuid,uuid,uuid,uuid,text,uuid,text,jsonb,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.schoolnet_bulletin_v2_pilot_council_action_auto(uuid,uuid,uuid,uuid,text,uuid,text,jsonb,text) TO authenticated;
NOTIFY pgrst,'reload schema';
COMMIT;
