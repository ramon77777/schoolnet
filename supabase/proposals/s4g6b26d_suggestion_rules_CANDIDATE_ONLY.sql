-- B2.6-D CANDIDATE ONLY. Advisory templates, independent of approved bulletin policies.
BEGIN;
SET LOCAL lock_timeout='4s';
SET LOCAL statement_timeout='45s';
CREATE TABLE schoolnet_private.school_bulletin_v2_suggestion_versions(
 school_id uuid NOT NULL, school_year_id uuid NOT NULL, class_id uuid NOT NULL, period_id uuid NOT NULL,
 version integer NOT NULL CHECK(version>0), policy jsonb NOT NULL CHECK(jsonb_typeof(policy)='object'),
 actor_id uuid NOT NULL, created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(school_id,school_year_id,class_id,period_id,version)
);
ALTER TABLE schoolnet_private.school_bulletin_v2_suggestion_versions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE schoolnet_private.school_bulletin_v2_suggestion_versions FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER s4g6b26_suggestions_immutable BEFORE UPDATE OR DELETE ON schoolnet_private.school_bulletin_v2_suggestion_versions FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4d3k_immutable();
CREATE FUNCTION schoolnet_private.s4g6b26_validate_suggestions(v jsonb)
RETURNS boolean LANGUAGE plpgsql IMMUTABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
DECLARE b jsonb; d jsonb; n numeric; previous numeric:=-1; i integer:=0; a numeric; e numeric; c numeric;
BEGIN
 IF jsonb_typeof(v) IS DISTINCT FROM 'object' THEN RETURN false;END IF;
 IF NOT(v ?& ARRAY['bands','distinctions']) OR (SELECT count(*) FROM jsonb_object_keys(v))<>2 OR jsonb_typeof(v->'bands') IS DISTINCT FROM 'array' OR jsonb_typeof(v->'distinctions') IS DISTINCT FROM 'object' THEN RETURN false;END IF;
 IF jsonb_array_length(v->'bands')<>6 OR octet_length(v::text)>12000 THEN RETURN false;END IF;
 FOR b IN SELECT value FROM jsonb_array_elements(v->'bands') LOOP
  IF jsonb_typeof(b) IS DISTINCT FROM 'object' THEN RETURN false;END IF;
  IF NOT(b ?& ARRAY['min','text']) OR (SELECT count(*) FROM jsonb_object_keys(b))<>2 OR jsonb_typeof(b->'min') IS DISTINCT FROM 'number' OR jsonb_typeof(b->'text') IS DISTINCT FROM 'string' THEN RETURN false;END IF;
  n:=(b->>'min')::numeric;
  IF n<0 OR n>20 OR n<>round(n,2) OR (i=0 AND n<>0) OR n<=previous OR char_length(b->>'text')>300 OR (b->>'text') !~ '[^[:space:]]' THEN RETURN false;END IF;
  previous:=n;i:=i+1;
 END LOOP;
 d:=v->'distinctions';
 IF NOT(d ?& ARRAY['enabled','honorRoll','encouragement','congratulations']) OR (SELECT count(*) FROM jsonb_object_keys(d))<>4 OR jsonb_typeof(d->'enabled') IS DISTINCT FROM 'boolean' OR jsonb_typeof(d->'honorRoll') IS DISTINCT FROM 'number' OR jsonb_typeof(d->'encouragement') IS DISTINCT FROM 'number' OR jsonb_typeof(d->'congratulations') IS DISTINCT FROM 'number' THEN RETURN false;END IF;
 a:=(d->>'honorRoll')::numeric;e:=(d->>'encouragement')::numeric;c:=(d->>'congratulations')::numeric;
 RETURN a>0 AND a<e AND e<c AND c<=20 AND a=round(a,2) AND e=round(e,2) AND c=round(c,2);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g6b26_validate_suggestions(jsonb) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION schoolnet_private.s4g6b26_suggestions(p_school uuid,p_period uuid,p_class uuid,p_student uuid,p_action text,p_expected integer,p_policy jsonb)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET lock_timeout='2s' AS $f$
DECLARE actor uuid:=auth.uid(); claims jsonb:=auth.jwt(); sess uuid; expires bigint; yr uuid; controls jsonb; editable boolean; current_row schoolnet_private.school_bulletin_v2_suggestion_versions%ROWTYPE;
BEGIN
 PERFORM schoolnet_private.s4g6a_scope(p_school,p_period,p_class,p_student);
 IF actor IS NULL OR p_action IS NULL OR p_action NOT IN ('read','save') OR claims->>'sub' IS DISTINCT FROM actor::text OR claims->>'role' IS DISTINCT FROM 'authenticated'
 OR COALESCE(claims->>'session_id','') !~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$' OR COALESCE(claims->>'exp','') !~ '^[0-9]{1,12}$' OR current_setting('transaction_isolation')<>'read committed' THEN RAISE EXCEPTION 'B26_SUGGESTIONS_DENIED' USING ERRCODE='42501';END IF;
 sess:=(claims->>'session_id')::uuid;expires:=(claims->>'exp')::bigint;
 PERFORM 1 FROM auth.sessions s JOIN auth.users u ON u.id=s.user_id WHERE s.id=sess AND s.user_id=actor AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) AND (u.banned_until IS NULL OR u.banned_until<clock_timestamp()) AND u.deleted_at IS NULL FOR SHARE OF s,u;
 IF NOT FOUND OR expires<=extract(epoch FROM clock_timestamp()) THEN RAISE EXCEPTION 'B26_SUGGESTIONS_SESSION_DENIED' USING ERRCODE='42501';END IF;
 IF p_action='save' THEN
  PERFORM pg_advisory_xact_lock(hashtextextended(p_school::text||':'||p_class::text||':'||p_period::text,84626));
 END IF;
 yr:=schoolnet_private.s4g4_read_scope(p_school,p_period,p_class);
 controls:=schoolnet_private.s4g4b_case_read(p_school,p_period,p_class,p_student);
 editable:=COALESCE(controls->'canDecide'='true'::jsonb AND public.get_my_role()::text='school_admin' AND schoolnet_private.s4g4b_has_grant(p_school,actor,'decide'),false);
 IF NOT editable AND NOT COALESCE(controls->'canSubmit'='true'::jsonb AND schoolnet_private.s4g4b_has_grant(p_school,actor,'submit'),false) THEN RAISE EXCEPTION 'B26_SUGGESTIONS_DENIED' USING ERRCODE='42501';END IF;
 SELECT * INTO current_row FROM schoolnet_private.school_bulletin_v2_suggestion_versions x WHERE x.school_id=p_school AND x.school_year_id=yr AND x.class_id=p_class AND x.period_id=p_period ORDER BY x.version DESC LIMIT 1;
 IF p_action='read' THEN
  IF p_expected IS NOT NULL OR p_policy IS NOT NULL THEN RAISE EXCEPTION 'B26_SUGGESTIONS_FIELDS' USING ERRCODE='22023';END IF;
 ELSE
  IF NOT editable THEN RAISE EXCEPTION 'B26_SUGGESTIONS_DENIED' USING ERRCODE='42501';END IF;
  IF p_expected IS DISTINCT FROM COALESCE(current_row.version,0) THEN RAISE EXCEPTION 'B26_SUGGESTIONS_CHANGED' USING ERRCODE='PT409';END IF;
  IF NOT schoolnet_private.s4g6b26_validate_suggestions(p_policy) THEN RAISE EXCEPTION 'B26_SUGGESTIONS_FIELDS' USING ERRCODE='22023';END IF;
  IF current_row.policy IS NOT DISTINCT FROM p_policy THEN RAISE EXCEPTION 'B26_SUGGESTIONS_UNCHANGED' USING ERRCODE='PT422';END IF;
  INSERT INTO schoolnet_private.school_bulletin_v2_suggestion_versions(school_id,school_year_id,class_id,period_id,version,policy,actor_id)
  VALUES(p_school,yr,p_class,p_period,COALESCE(current_row.version,0)+1,p_policy,actor) RETURNING * INTO current_row;
 END IF;
 RETURN jsonb_build_object('schoolId',p_school,'schoolYearId',yr,'classId',p_class,'periodId',p_period,'version',COALESCE(current_row.version,0),'policy',current_row.policy,'updatedAt',current_row.created_at,'canEdit',editable);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g6b26_suggestions(uuid,uuid,uuid,uuid,text,integer,jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4g6b26_suggestions(uuid,uuid,uuid,uuid,text,integer,jsonb) TO authenticated;
CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_suggestion_rules(p_school_id uuid,p_period_id uuid,p_class_id uuid,p_student_id uuid,p_action text,p_expected_version integer,p_policy jsonb)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g6b26_suggestions(p_school_id,p_period_id,p_class_id,p_student_id,p_action,p_expected_version,p_policy);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_v2_pilot_suggestion_rules(uuid,uuid,uuid,uuid,text,integer,jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.schoolnet_bulletin_v2_pilot_suggestion_rules(uuid,uuid,uuid,uuid,text,integer,jsonb) TO authenticated;
NOTIFY pgrst,'reload schema';
COMMIT;
