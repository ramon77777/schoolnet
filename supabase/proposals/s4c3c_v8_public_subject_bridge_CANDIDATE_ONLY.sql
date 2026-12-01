-- S4-C.3-C: one editorial catalogue, stable internal academic identities.
-- Source data and existing academic/grade/assignment records are not rewritten.
BEGIN;
SET LOCAL lock_timeout='10s';
SET LOCAL statement_timeout='90s';

CREATE FUNCTION schoolnet_private.c3c_public_subject_key(p_name text)
RETURNS text LANGUAGE sql IMMUTABLE STRICT SET search_path=pg_catalog AS $fn$
 SELECT regexp_replace(translate(lower(btrim(p_name)),
 'àáâãäåçèéêëìíîïñòóôõöùúûüýÿ',
 'aaaaaaceeeeiiiinooooouuuuyy'),'[[:space:]]+',' ','g');
$fn$;
REVOKE ALL ON FUNCTION schoolnet_private.c3c_public_subject_key(text) FROM PUBLIC,anon,authenticated;

CREATE TABLE schoolnet_private.academic_subject_public_map (
 public_subject_id uuid PRIMARY KEY REFERENCES public.public_subjects(id) ON DELETE CASCADE,
 subject_id uuid NOT NULL UNIQUE REFERENCES public.academic_subjects(id) DEFERRABLE INITIALLY DEFERRED,
 linked_by uuid REFERENCES auth.users(id),
 linked_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE schoolnet_private.academic_subject_public_map ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON schoolnet_private.academic_subject_public_map FROM PUBLIC,anon,authenticated;

-- Match unambiguous existing common subjects without changing a name, code or UUID.
INSERT INTO schoolnet_private.academic_subject_public_map(public_subject_id,subject_id)
 SELECT p.id,a.id FROM public.public_subjects p
 JOIN public.academic_subjects a ON a.school_id IS NULL
 AND schoolnet_private.c3c_public_subject_key(a.name)=schoolnet_private.c3c_public_subject_key(p.name)
 WHERE (SELECT count(*) FROM public.public_subjects other
 WHERE schoolnet_private.c3c_public_subject_key(other.name)=schoolnet_private.c3c_public_subject_key(p.name))=1
 AND (SELECT count(*) FROM public.academic_subjects other
 WHERE other.school_id IS NULL AND schoolnet_private.c3c_public_subject_key(other.name)=schoolnet_private.c3c_public_subject_key(a.name))=1;

-- A school cannot create arbitrary common subjects. The only new school-admin
-- common insert must correspond to a server-owned mapping to a visible public source.
-- The existing global INSERT RLS remains platform-admin only.
DO $patch$
DECLARE def text; old_fragment text:='IF public.is_admin() IS DISTINCT FROM true THEN';
BEGIN
 SELECT pg_get_functiondef('schoolnet_private.c3c_local_subject_write_guard()'::regprocedure) INTO def;
 IF (length(def)-length(replace(def,old_fragment,'')))<>length(old_fragment) THEN
  RAISE EXCEPTION 'C3C_PUBLIC_BRIDGE_GUARD_CHANGED';
 END IF;
 def:=replace(def,old_fragment,$body$
 IF public.is_admin() IS DISTINCT FROM true AND NOT (
   TG_OP='INSERT' AND v_user IS NOT NULL
   AND NEW.created_by=v_user AND NEW.updated_by=v_user
   AND EXISTS (SELECT 1 FROM schoolnet_private.academic_subject_public_map m
    JOIN public.public_subjects p ON p.id=m.public_subject_id
    WHERE m.subject_id=NEW.id AND m.linked_by=v_user AND p.is_visible
    AND NEW.name=btrim(p.name))
   AND EXISTS (SELECT 1 FROM public.schoolnet_school_memberships m
    WHERE m.user_id=v_user AND schoolnet_private.c3c_catalog_admin(m.school_id))
 ) THEN
 $body$);
 old_fragment:='  IF NEW.code IS NULL OR NEW.code !~';
 IF (length(def)-length(replace(def,old_fragment,'')))<>length(old_fragment) THEN
  RAISE EXCEPTION 'C3C_PUBLIC_BRIDGE_VALIDATION_CHANGED';
 END IF;
 EXECUTE replace(def,old_fragment,$body$
  IF TG_OP='INSERT' OR NEW.name IS DISTINCT FROM OLD.name THEN
   PERFORM pg_advisory_xact_lock(hashtextextended(schoolnet_private.c3c_public_subject_key(NEW.name),830318));
   IF NEW.school_id IS NOT NULL AND EXISTS(SELECT 1 FROM public.public_subjects p
     WHERE p.is_visible AND schoolnet_private.c3c_public_subject_key(p.name)=schoolnet_private.c3c_public_subject_key(NEW.name))
   THEN RAISE EXCEPTION 'C3C_PUBLIC_SUBJECT_ALREADY_AVAILABLE' USING ERRCODE='23505'; END IF;
  END IF;
  IF NEW.code IS NULL OR NEW.code !~
 $body$);
END $patch$;

-- Only the authorized server RPC can select/materialize public subjects now.
REVOKE INSERT ON public.schoolnet_school_academic_catalog FROM PUBLIC,anon,authenticated;

CREATE FUNCTION schoolnet_private.c3c_school_public_subject_options(p_school uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $fn$
BEGIN
 IF NOT schoolnet_private.c3c_catalog_admin(p_school) THEN
  RAISE EXCEPTION 'C3C_PUBLIC_CATALOG_ACCESS_DENIED' USING ERRCODE='42501';
 END IF;
 RETURN COALESCE((
 SELECT jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,
   'selected',EXISTS(SELECT 1 FROM public.schoolnet_school_academic_catalog c
     WHERE c.school_id=p_school AND c.subject_id=m.subject_id),
   'available', CASE WHEN m.subject_id IS NOT NULL THEN COALESCE(a.is_active,false)
     ELSE length(btrim(p.name)) BETWEEN 2 AND 100
       AND NOT EXISTS(SELECT 1 FROM public.academic_subjects l
         WHERE l.school_id IS NOT NULL AND schoolnet_private.c3c_public_subject_key(l.name)=schoolnet_private.c3c_public_subject_key(p.name))
       AND NOT EXISTS(SELECT 1 FROM public.public_subjects other WHERE other.id<>p.id AND other.is_visible
         AND schoolnet_private.c3c_public_subject_key(other.name)=schoolnet_private.c3c_public_subject_key(p.name))
     END) ORDER BY p.name,p.id)
 FROM public.public_subjects p
 LEFT JOIN schoolnet_private.academic_subject_public_map m ON m.public_subject_id=p.id
 LEFT JOIN public.academic_subjects a ON a.id=m.subject_id AND a.school_id IS NULL
 WHERE p.is_visible
 ),'[]'::jsonb);
END $fn$;
REVOKE ALL ON FUNCTION schoolnet_private.c3c_school_public_subject_options(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION schoolnet_private.c3c_school_public_subject_options(uuid) TO authenticated;

CREATE FUNCTION public.schoolnet_school_public_subject_options(p_school_id uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $fn$
 SELECT schoolnet_private.c3c_school_public_subject_options(p_school_id);
$fn$;
REVOKE ALL ON FUNCTION public.schoolnet_school_public_subject_options(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.schoolnet_school_public_subject_options(uuid) TO authenticated;

CREATE FUNCTION schoolnet_private.c3c_select_public_subject(p_school uuid,p_public uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $fn$
DECLARE v_user uuid:=auth.uid(); v_name text; v_key text; v_order integer; v_subject uuid; v_count integer;
BEGIN
 IF NOT schoolnet_private.c3c_catalog_admin(p_school) THEN
  RAISE EXCEPTION 'C3C_PUBLIC_CATALOG_ACCESS_DENIED' USING ERRCODE='42501';
 END IF;
 IF current_setting('transaction_isolation') <> 'read committed' THEN
  RAISE EXCEPTION 'C3C_PUBLIC_RETRY_TRANSACTION' USING ERRCODE='40001';
 END IF;
 SELECT btrim(p.name),p.sort_order INTO v_name,v_order FROM public.public_subjects p
 WHERE p.id=p_public AND p.is_visible FOR SHARE;
 IF NOT FOUND OR length(v_name) NOT BETWEEN 2 AND 100 THEN
  RAISE EXCEPTION 'C3C_PUBLIC_SUBJECT_UNAVAILABLE' USING ERRCODE='22023';
 END IF;
 v_key:=schoolnet_private.c3c_public_subject_key(v_name);
 PERFORM pg_advisory_xact_lock(hashtextextended(p_public::text,830319));
 PERFORM pg_advisory_xact_lock(hashtextextended(v_key,830318));
 SELECT m.subject_id INTO v_subject FROM schoolnet_private.academic_subject_public_map m WHERE m.public_subject_id=p_public;
 IF NOT FOUND THEN
  IF EXISTS(SELECT 1 FROM public.public_subjects p WHERE p.id<>p_public AND p.is_visible AND schoolnet_private.c3c_public_subject_key(p.name)=v_key)
   OR EXISTS(SELECT 1 FROM public.academic_subjects a WHERE a.school_id IS NOT NULL AND schoolnet_private.c3c_public_subject_key(a.name)=v_key) THEN
   RAISE EXCEPTION 'C3C_PUBLIC_SUBJECT_NAME_CONFLICT' USING ERRCODE='23505';
  END IF;
  SELECT count(*) INTO v_count FROM public.academic_subjects a WHERE a.school_id IS NULL AND schoolnet_private.c3c_public_subject_key(a.name)=v_key;
  IF v_count>1 THEN RAISE EXCEPTION 'C3C_PUBLIC_SUBJECT_NAME_CONFLICT' USING ERRCODE='23505'; END IF;
  IF v_count=1 THEN
   SELECT a.id INTO v_subject FROM public.academic_subjects a WHERE a.school_id IS NULL AND schoolnet_private.c3c_public_subject_key(a.name)=v_key;
   IF EXISTS(SELECT 1 FROM schoolnet_private.academic_subject_public_map m WHERE m.subject_id=v_subject) THEN
    RAISE EXCEPTION 'C3C_PUBLIC_SUBJECT_NAME_CONFLICT' USING ERRCODE='23505';
   END IF;
   INSERT INTO schoolnet_private.academic_subject_public_map(public_subject_id,subject_id,linked_by)
    VALUES(p_public,v_subject,v_user);
  ELSE
   v_subject:=gen_random_uuid();
   INSERT INTO schoolnet_private.academic_subject_public_map(public_subject_id,subject_id,linked_by)
    VALUES(p_public,v_subject,v_user);
   INSERT INTO public.academic_subjects(id,name,school_id,sort_order,created_by,updated_by,is_active)
    VALUES(v_subject,v_name,NULL,COALESCE(v_order,0),v_user,v_user,true);
  END IF;
 END IF;
 PERFORM 1 FROM public.academic_subjects a WHERE a.id=v_subject AND a.school_id IS NULL AND a.is_active FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'C3C_PUBLIC_SUBJECT_UNAVAILABLE' USING ERRCODE='22023'; END IF;
 INSERT INTO public.schoolnet_school_academic_catalog(school_id,subject_id,selected_by)
 VALUES(p_school,v_subject,v_user) ON CONFLICT(school_id,subject_id) DO NOTHING;
 RETURN v_subject;
END $fn$;
REVOKE ALL ON FUNCTION schoolnet_private.c3c_select_public_subject(uuid,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION schoolnet_private.c3c_select_public_subject(uuid,uuid) TO authenticated;

CREATE FUNCTION public.schoolnet_school_select_public_subject(p_school_id uuid,p_public_subject_id uuid)
RETURNS uuid LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $fn$
 SELECT schoolnet_private.c3c_select_public_subject(p_school_id,p_public_subject_id);
$fn$;
REVOKE ALL ON FUNCTION public.schoolnet_school_select_public_subject(uuid,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.schoolnet_school_select_public_subject(uuid,uuid) TO authenticated;

NOTIFY pgrst, 'reload schema';
COMMIT;
