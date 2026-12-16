-- R2.5-B CANDIDATE ONLY. Never apply to hosted databases at this stage.
-- Additive, dormant configuration ledger; deliberately does not alter the R2
-- pilot, confer publication rights, or change an existing case or PDF.
BEGIN;
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';
CREATE TABLE schoolnet_private.school_bulletin_publication_config_versions (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 school_id uuid NOT NULL REFERENCES public.schoolnet_schools(id) ON DELETE RESTRICT,
 version integer NOT NULL CHECK(version>0),
 previous_version integer GENERATED ALWAYS AS (CASE WHEN version>1 THEN version-1 ELSE NULL END) STORED,
 mode text NOT NULL CHECK(mode IN ('simplified','advanced')),
 actor_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 reason text NOT NULL CHECK(char_length(btrim(reason)) BETWEEN 5 AND 500),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(school_id,version),
 UNIQUE(school_id,id),
 FOREIGN KEY(school_id,previous_version) REFERENCES schoolnet_private.school_bulletin_publication_config_versions(school_id,version)
);
ALTER TABLE schoolnet_private.school_bulletin_publication_config_versions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE schoolnet_private.school_bulletin_publication_config_versions FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_config_immutable()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $f$
BEGIN
 RAISE EXCEPTION 'R25_CONFIG_IMMUTABLE' USING ERRCODE='42501';
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_config_immutable() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER r25_config_immutable_rows BEFORE UPDATE OR DELETE ON schoolnet_private.school_bulletin_publication_config_versions
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_config_immutable();
CREATE TRIGGER r25_config_immutable_truncate BEFORE TRUNCATE ON schoolnet_private.school_bulletin_publication_config_versions
 FOR EACH STATEMENT EXECUTE FUNCTION schoolnet_private.r25_config_immutable();

-- Invoker helper, accessible only through owner-executed private functions.
-- Reuse the real session guard; no caller-provided actor or editable JWT metadata.
-- Stable lock order: session/account, profile, school, membership. School row
-- serializes configuration writes, including concurrent first configurations.
CREATE FUNCTION schoolnet_private.r25_config_scope(p_school uuid,p_admin_only boolean,p_write boolean)
RETURNS text LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
DECLARE actor uuid:=auth.uid(); actor_role text; school_status text;
BEGIN
 IF actor IS NULL OR p_school IS NULL OR p_admin_only IS NULL OR p_write IS NULL
 THEN RAISE EXCEPTION 'R25_CONFIG_DENIED' USING ERRCODE='42501'; END IF;
 PERFORM schoolnet_private.s4g6b25_session(true);
 PERFORM 1 FROM auth.users u WHERE u.id=actor AND NOT coalesce(u.is_anonymous,false) AND u.email_confirmed_at IS NOT NULL FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_CONFIG_DENIED' USING ERRCODE='42501'; END IF;
 SELECT p.role::text INTO actor_role FROM public.profiles p WHERE p.id=actor FOR SHARE;
 IF actor_role IS NULL OR (p_admin_only AND actor_role<>'admin') OR actor_role NOT IN ('admin','school_admin')
 THEN RAISE EXCEPTION 'R25_CONFIG_DENIED' USING ERRCODE='42501'; END IF;
 IF p_write THEN
  SELECT s.status INTO school_status FROM public.schoolnet_schools s WHERE s.id=p_school FOR UPDATE;
 ELSE
  SELECT s.status INTO school_status FROM public.schoolnet_schools s WHERE s.id=p_school FOR SHARE;
 END IF;
 IF school_status IS DISTINCT FROM 'active' THEN RAISE EXCEPTION 'R25_CONFIG_DENIED' USING ERRCODE='42501'; END IF;
 IF actor_role='school_admin' THEN
  PERFORM 1 FROM public.schoolnet_school_memberships m WHERE m.school_id=p_school AND m.user_id=actor
   AND m.member_role='school_admin' AND m.status='active' AND m.revoked_at IS NULL FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'R25_CONFIG_DENIED' USING ERRCODE='42501'; END IF;
 END IF;
 RETURN actor_role;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_config_scope(uuid,boolean,boolean) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_config_get(p_school uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE actor_role text; c schoolnet_private.school_bulletin_publication_config_versions%ROWTYPE;
BEGIN
 actor_role:=schoolnet_private.r25_config_scope(p_school,false,false);
 SELECT * INTO c FROM schoolnet_private.school_bulletin_publication_config_versions x
 WHERE x.school_id=p_school ORDER BY x.version DESC LIMIT 1;
 RETURN jsonb_build_object('schoolId',p_school,'configured',c.id IS NOT NULL,
  'configurationId',c.id,'version',coalesce(c.version,0),'mode',c.mode,'configuredAt',c.created_at,
  'canConfigure',actor_role='admin');
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_config_get(uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_config_set(p_school uuid,p_expected_version integer,p_mode text,p_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE actor uuid:=auth.uid(); old_version integer; old_mode text; why text:=btrim(p_reason);
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed'
 THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409'; END IF;
 PERFORM schoolnet_private.r25_config_scope(p_school,true,true);
 IF p_expected_version IS NULL OR p_expected_version<0 OR p_expected_version>=2147483647
 OR p_mode IS NULL OR p_mode NOT IN ('simplified','advanced') OR why IS NULL OR char_length(why) NOT BETWEEN 5 AND 500
 THEN RAISE EXCEPTION 'R25_CONFIG_INVALID' USING ERRCODE='22023'; END IF;
 SELECT x.version,x.mode INTO old_version,old_mode FROM schoolnet_private.school_bulletin_publication_config_versions x
 WHERE x.school_id=p_school ORDER BY x.version DESC LIMIT 1;
 IF coalesce(old_version,0) IS DISTINCT FROM p_expected_version THEN RAISE EXCEPTION 'R25_CONFIG_VERSION_CONFLICT' USING ERRCODE='PT409'; END IF;
 IF old_mode IS NOT DISTINCT FROM p_mode THEN RAISE EXCEPTION 'R25_CONFIG_UNCHANGED' USING ERRCODE='PT409'; END IF;
 -- R2.5-C must share this school lock and bind future cases to an immutable
 -- configuration version. This registry alone is NOT a workflow transition.
 INSERT INTO schoolnet_private.school_bulletin_publication_config_versions(school_id,version,mode,actor_id,reason)
 VALUES(p_school,p_expected_version+1,p_mode,actor,why);
 RETURN schoolnet_private.r25_config_get(p_school);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_config_set(uuid,integer,text,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_config_history(p_school uuid,p_before_version integer,p_limit integer)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
BEGIN
 PERFORM schoolnet_private.r25_config_scope(p_school,true,false);
 IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100 OR (p_before_version IS NOT NULL AND p_before_version<1)
 THEN RAISE EXCEPTION 'R25_CONFIG_INVALID' USING ERRCODE='22023'; END IF;
 RETURN coalesce((SELECT jsonb_agg(jsonb_build_object('configurationId',x.id,'version',x.version,
  'mode',x.mode,'actorId',x.actor_id,'reason',x.reason,'createdAt',x.created_at) ORDER BY x.version DESC)
 FROM (SELECT * FROM schoolnet_private.school_bulletin_publication_config_versions c WHERE c.school_id=p_school
 AND (p_before_version IS NULL OR c.version<p_before_version) ORDER BY c.version DESC LIMIT p_limit) x),'[]'::jsonb);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_config_history(uuid,integer,integer) FROM PUBLIC,anon,authenticated,service_role;

-- Public wrappers are INVOKER. All six entrypoints (and helpers) are dormant;
-- later release review must authorize only these specific configuration grants.
CREATE FUNCTION public.schoolnet_bulletin_publication_configuration(p_school uuid)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_config_get(p_school);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_publication_configuration(uuid) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_publication_configure(p_school uuid,p_expected_version integer,p_mode text,p_reason text)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_config_set(p_school,p_expected_version,p_mode,p_reason);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_publication_configure(uuid,integer,text,text) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.schoolnet_bulletin_publication_config_history(p_school uuid,p_before_version integer,p_limit integer)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.r25_config_history(p_school,p_before_version,p_limit);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_publication_config_history(uuid,integer,integer) FROM PUBLIC,anon,authenticated,service_role;
COMMIT;
