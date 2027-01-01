-- SCHOOLNET Général SG-2/SG-3. Additive: no historical backfill.
BEGIN;
ALTER TABLE public.classes ADD COLUMN max_students integer;
ALTER TABLE public.classes ADD CONSTRAINT sg_free_capacity_check CHECK (
 (learning_context='free_group' AND school_year_id IS NOT NULL AND max_students BETWEEN 1 AND 100 AND max_students IS NOT NULL)
 OR (learning_context<>'free_group' AND max_students IS NULL)
);
CREATE UNIQUE INDEX sg_free_group_name_year_idx ON public.classes(school_year_id,lower(name))
 WHERE learning_context='free_group';
CREATE INDEX sg_free_group_level_year_idx ON public.classes(school_year_id,level_id)
 WHERE learning_context='free_group';

-- Private transactional authorization prevents old generic enrollment RPCs and
-- direct roster writes from bypassing the verified admission workflow.
CREATE TABLE schoolnet_private.sg_admission_intents (
 transaction_id bigint PRIMARY KEY,
 request_id uuid NOT NULL,
 student_id uuid NOT NULL,
 class_id uuid NOT NULL
);
ALTER TABLE schoolnet_private.sg_admission_intents ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON schoolnet_private.sg_admission_intents FROM PUBLIC, anon, authenticated;

CREATE FUNCTION schoolnet_private.sg_guard_class() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF (OLD.learning_context='free_group' OR NEW.learning_context='free_group') AND
    (OLD.learning_context,OLD.id,OLD.level_id,OLD.school_year_id,OLD.school_year,OLD.school_id)
    IS DISTINCT FROM (NEW.learning_context,NEW.id,NEW.level_id,NEW.school_year_id,NEW.school_year,NEW.school_id) THEN
   RAISE EXCEPTION 'Le contexte, niveau et année d’une classe libre sont immuables.';
 END IF;
 IF NEW.learning_context='free_group' AND NEW.max_students IS DISTINCT FROM OLD.max_students
    AND NEW.max_students < (SELECT count(*) FROM public.student_enrollments e WHERE e.class_id=OLD.id AND e.status::text IN ('active','draft')) THEN
   RAISE EXCEPTION 'Capacité inférieure aux places déjà occupées.';
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER sg_guard_class BEFORE UPDATE ON public.classes
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.sg_guard_class();

CREATE FUNCTION schoolnet_private.sg_guard_enrollment() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE c public.classes%ROWTYPE; old_ctx text;
BEGIN
 SELECT * INTO c FROM public.classes WHERE id=NEW.class_id;
 IF TG_OP='UPDATE' THEN
   SELECT learning_context INTO old_ctx FROM public.classes WHERE id=OLD.class_id;
   IF (old_ctx='free_group' OR c.learning_context='free_group') AND
      (OLD.class_id,OLD.student_id,OLD.school_year_id) IS DISTINCT FROM (NEW.class_id,NEW.student_id,NEW.school_year_id) THEN
     RAISE EXCEPTION 'Aucun transfert vers ou depuis les classes libres par le registre générique.';
   END IF;
 END IF;
 IF c.learning_context IS DISTINCT FROM 'free_group' THEN RETURN NEW; END IF;
 -- Serialize admissions and capacity edits on the actual class row.
 SELECT * INTO c FROM public.classes WHERE id=NEW.class_id FOR UPDATE;
 IF TG_OP='INSERT' AND NOT EXISTS (
   SELECT 1 FROM schoolnet_private.sg_admission_intents i
   WHERE i.transaction_id=txid_current() AND i.student_id=NEW.student_id AND i.class_id=NEW.class_id
 ) THEN RAISE EXCEPTION 'Utilisez la finalisation vérifiée d’une demande SCHOOLNET Général.' USING ERRCODE='42501'; END IF;
 IF TG_OP='INSERT' AND (NEW.status::text<>'active' OR NOT EXISTS(
   SELECT 1 FROM public.school_years y WHERE y.id=c.school_year_id AND y.is_current
 )) THEN RAISE EXCEPTION 'Une admission libre doit concerner l’année courante.'; END IF;
 IF NEW.status::text IN ('active','draft') AND
    (SELECT count(*) FROM public.student_enrollments e WHERE e.class_id=c.id AND e.id IS DISTINCT FROM NEW.id AND e.status::text IN ('active','draft'))>=c.max_students THEN
   RAISE EXCEPTION 'Classe complète : actualisez la proposition.';
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER sg_guard_enrollment BEFORE INSERT OR UPDATE ON public.student_enrollments
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.sg_guard_enrollment();

CREATE FUNCTION schoolnet_private.sg_guard_roster() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF TG_OP<>'INSERT' AND EXISTS(SELECT 1 FROM public.classes c WHERE c.id=OLD.class_id AND c.learning_context='free_group')
   AND (TG_OP='DELETE' OR (OLD.class_id,OLD.student_id) IS DISTINCT FROM (NEW.class_id,NEW.student_id))
   AND EXISTS(SELECT 1 FROM public.student_enrollments e WHERE e.class_id=OLD.class_id AND e.student_id=OLD.student_id AND e.status::text IN ('active','draft')) THEN
   RAISE EXCEPTION 'Retirez d’abord l’inscription active via le registre officiel.';
 END IF;
 IF TG_OP='DELETE' THEN RETURN OLD; END IF;
 IF EXISTS(SELECT 1 FROM public.classes c WHERE c.id=NEW.class_id AND c.learning_context='free_group')
    AND NOT EXISTS(SELECT 1 FROM public.student_enrollments e WHERE e.class_id=NEW.class_id AND e.student_id=NEW.student_id AND e.status::text IN ('active','completed')) THEN
   RAISE EXCEPTION 'Une inscription libre vérifiée est requise.' USING ERRCODE='42501';
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER sg_guard_roster BEFORE INSERT OR UPDATE OR DELETE ON public.class_students
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.sg_guard_roster();

-- Only the enrolled learner and linked family may read the new class label.
CREATE POLICY sg_free_class_own_family ON public.classes FOR SELECT TO authenticated
 USING (learning_context='free_group' AND EXISTS(
 SELECT 1 FROM public.class_students cs WHERE cs.class_id=classes.id
 AND (cs.student_id=(SELECT auth.uid()) OR public.is_linked_parent_of(cs.student_id))
 ));

CREATE FUNCTION schoolnet_private.sg_next_name(p_year uuid,p_level bigint) RETURNS text
LANGUAGE plpgsql STABLE SET search_path=pg_catalog AS $$
DECLARE label text; yname text; i integer; n integer; suffix text; candidate text;
BEGIN
 SELECT l.name INTO STRICT label FROM public.levels l WHERE l.id=p_level;
 SELECT y.name INTO STRICT yname FROM public.school_years y WHERE y.id=p_year;
 FOR i IN 1..702 LOOP
   n:=i; suffix:='';
   WHILE n>0 LOOP
      n:=n-1; suffix:=chr(65+n%26)||suffix; n:=n/26;
   END LOOP;
   candidate:=label||' '||suffix;
   IF NOT EXISTS(SELECT 1 FROM public.classes c WHERE c.learning_context IN ('free_group','legacy_unclassified')
     AND (c.school_year_id=p_year OR (c.school_year_id IS NULL AND c.school_year=yname))
     AND lower(c.name)=lower(candidate)) THEN RETURN candidate; END IF;
 END LOOP;
 RAISE EXCEPTION 'Aucun nom de classe disponible pour ce niveau.';
END $$;

CREATE FUNCTION public.admin_sg_groups() RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF auth.uid() IS NULL OR NOT public.is_admin() THEN RAISE EXCEPTION 'Accès réservé au Super Administrateur.' USING ERRCODE='42501'; END IF;
 RETURN jsonb_build_object(
   'years', (SELECT coalesce(jsonb_agg(jsonb_build_object('id',y.id,'name',y.name,'is_current',y.is_current) ORDER BY y.starts_on DESC),'[]') FROM public.school_years y),
   'levels',(SELECT coalesce(jsonb_agg(jsonb_build_object('id',l.id,'name',l.name) ORDER BY l.order_index),'[]') FROM public.levels l),
   'groups',(SELECT coalesce(jsonb_agg(to_jsonb(g) ORDER BY g.school_year DESC,g.level_id,g.name),'[]') FROM (
     SELECT c.id,c.name,c.level_id,l.name level_name,c.school_year_id,c.school_year,c.max_students,
       (SELECT count(*) FROM public.student_enrollments e WHERE e.class_id=c.id AND e.status::text IN ('active','draft')) occupied
     FROM public.classes c JOIN public.levels l ON l.id=c.level_id WHERE c.learning_context='free_group'
   ) g),
   'existing',(SELECT coalesce(jsonb_agg(to_jsonb(g) ORDER BY g.school_year DESC,g.name),'[]') FROM (
     SELECT c.id,c.name,c.school_year,l.name level_name,c.learning_context,
       (SELECT count(*) FROM public.student_enrollments e WHERE e.class_id=c.id AND e.status::text IN ('active','draft')) occupied
     FROM public.classes c JOIN public.levels l ON l.id=c.level_id WHERE c.learning_context<>'free_group'
   ) g));
END $$;

CREATE FUNCTION public.admin_sg_create_group(p_level_id bigint,p_capacity integer DEFAULT 15) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE y public.school_years%ROWTYPE; c public.classes%ROWTYPE;
BEGIN
 IF auth.uid() IS NULL OR NOT public.is_admin() THEN RAISE EXCEPTION 'Accès réservé au Super Administrateur.' USING ERRCODE='42501'; END IF;
 IF p_capacity IS NULL OR p_capacity NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'Capacité : 1 à 100 apprenants.'; END IF;
 SELECT * INTO STRICT y FROM public.school_years WHERE is_current;
 PERFORM pg_advisory_xact_lock(hashtextextended('sg-group:'||y.id::text||':'||p_level_id::text,0));
 INSERT INTO public.classes(name,level_id,school_year_id,school_year,learning_context,school_id,max_students)
 VALUES(schoolnet_private.sg_next_name(y.id,p_level_id),p_level_id,y.id,y.name,'free_group',NULL,p_capacity)
 RETURNING * INTO c;
 RETURN jsonb_build_object('id',c.id,'name',c.name,'capacity',c.max_students);
END $$;

CREATE FUNCTION public.admin_sg_set_capacity(p_class_id uuid,p_capacity integer) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF auth.uid() IS NULL OR NOT public.is_admin() THEN RAISE EXCEPTION 'Accès réservé au Super Administrateur.' USING ERRCODE='42501'; END IF;
 IF p_capacity IS NULL OR p_capacity NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'Capacité : 1 à 100 apprenants.'; END IF;
 UPDATE public.classes c SET max_students=p_capacity WHERE c.id=p_class_id AND c.learning_context='free_group'
 AND EXISTS(SELECT 1 FROM public.school_years y WHERE y.id=c.school_year_id AND y.is_current);
 IF NOT FOUND THEN RAISE EXCEPTION 'Classe libre courante introuvable.'; END IF;
END $$;

-- Determine identities by verified account e-mail or the existing enabled
-- no-email access record. A similar name is never sufficient.
CREATE FUNCTION public.admin_sg_admission_preview(p_request_id uuid) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE r public.public_enrollment_requests%ROWTYPE;
 y public.school_years%ROWTYPE; l public.levels%ROWTYPE; noemail_parent_id uuid;
 v_parent_id uuid; v_student_id uuid; access_mode text; reason text; candidates jsonb; proposal jsonb;
BEGIN
 IF auth.uid() IS NULL OR NOT public.is_admin() THEN RAISE EXCEPTION 'Accès réservé au Super Administrateur.' USING ERRCODE='42501'; END IF;
 SELECT * INTO STRICT r FROM public.public_enrollment_requests WHERE id=p_request_id;
 IF r.request_type<>'student_enrollment' OR r.status NOT IN ('new','contacted') THEN
   RETURN jsonb_build_object('ready',false,'reason','Demande non admissible ou déjà traitée.'); END IF;
 SELECT * INTO STRICT y FROM public.school_years WHERE is_current;
 SELECT * INTO l FROM public.levels WHERE lower(btrim(name))=lower(btrim(r.requested_level));
 IF l.id IS NULL THEN RETURN jsonb_build_object('ready',false,'reason','Niveau demandé non reconnu.'); END IF;
 IF nullif(btrim(r.student_email),'') IS NOT NULL THEN
   SELECT CASE WHEN count(*)=1 THEN (array_agg(u.id))[1] END INTO v_student_id FROM auth.users u JOIN public.profiles p ON p.id=u.id
     WHERE lower(u.email)=lower(btrim(r.student_email)) AND p.role::text='student'
       AND u.email_confirmed_at IS NOT NULL AND u.last_sign_in_at IS NOT NULL AND coalesce(u.banned_until,'-infinity')<=now();
   access_mode:='email';
 ELSE
   SELECT n.student_auth_user_id,n.parent_id INTO v_student_id,noemail_parent_id FROM public.schoolnet_student_no_email_requests n
    JOIN auth.users u ON u.id=n.student_auth_user_id JOIN public.profiles p ON p.id=u.id
    WHERE n.request_id=r.id AND n.status='enabled' AND n.activated_at IS NOT NULL AND p.role::text='student'
    AND coalesce(u.banned_until,'-infinity')<=now();
    access_mode:='no_email';
 END IF;
 IF nullif(btrim(r.guardian_email),'') IS NOT NULL THEN
   SELECT CASE WHEN count(*)=1 THEN (array_agg(u.id))[1] END INTO v_parent_id FROM auth.users u JOIN public.profiles p ON p.id=u.id
    WHERE lower(u.email)=lower(btrim(r.guardian_email)) AND p.role::text='parent'
      AND u.email_confirmed_at IS NOT NULL AND u.last_sign_in_at IS NOT NULL AND coalesce(u.banned_until,'-infinity')<=now();
 ELSIF access_mode='no_email' THEN
   SELECT u.id INTO v_parent_id FROM auth.users u JOIN public.profiles p ON p.id=u.id
    WHERE u.id=noemail_parent_id AND p.role::text='parent' AND u.last_sign_in_at IS NOT NULL AND coalesce(u.banned_until,'-infinity')<=now();
 END IF;
 IF access_mode='no_email' AND v_student_id IS NOT NULL AND v_parent_id IS DISTINCT FROM noemail_parent_id THEN
   reason:='Le parent ne correspond pas au dispositif sans e-mail vérifié.';
 ELSIF v_parent_id IS NULL OR v_student_id IS NULL THEN reason:='Activer les deux comptes correspondants avant de finaliser.';
 ELSIF EXISTS(SELECT 1 FROM public.student_enrollments e WHERE e.student_id=v_student_id AND e.school_year_id=y.id)
   OR EXISTS(SELECT 1 FROM public.class_students cs JOIN public.classes c ON c.id=cs.class_id WHERE cs.student_id=v_student_id
      AND (c.school_year_id=y.id OR (c.school_year_id IS NULL AND c.school_year=y.name))) THEN
   reason:='Un dossier ou une affectation existe déjà cette année : aucune modification automatique.';
 ELSIF EXISTS(SELECT 1 FROM public.public_enrollment_request_resolutions x WHERE x.request_id=r.id) THEN
   reason:='Cette demande est déjà finalisée.';
 END IF;
 SELECT coalesce(jsonb_agg(to_jsonb(g) ORDER BY g.occupied DESC,g.name),'[]') INTO candidates FROM (
   SELECT c.id,c.name,c.max_students,
      (SELECT count(*) FROM public.student_enrollments e WHERE e.class_id=c.id AND e.status::text IN ('active','draft')) occupied
   FROM public.classes c WHERE c.learning_context='free_group' AND c.level_id=l.id AND c.school_year_id=y.id
 ) g WHERE g.occupied<g.max_students;
 IF jsonb_array_length(candidates)>0 THEN proposal:=candidates->0;
 ELSE proposal:=jsonb_build_object('id',NULL,'name',schoolnet_private.sg_next_name(y.id,l.id),'max_students',15,'occupied',0); END IF;
 RETURN jsonb_build_object('ready',reason IS NULL,'reason',reason,'parent_id',v_parent_id,'student_id',v_student_id,
    'access_mode',access_mode,'level_id',l.id,'level',l.name,'year_id',y.id,'year',y.name,'groups',candidates,'proposal',proposal);
END $$;

CREATE FUNCTION public.admin_sg_admit(p_request_id uuid,p_parent_id uuid,p_student_id uuid,p_class_id uuid,p_new_name text,p_verified boolean,p_note text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE v jsonb; c public.classes%ROWTYPE; y uuid; l bigint; existing jsonb; result jsonb; new_enrollment_id uuid; new_enrollment_number text;
BEGIN
 IF auth.uid() IS NULL OR NOT public.is_admin() THEN RAISE EXCEPTION 'Accès réservé au Super Administrateur.' USING ERRCODE='42501'; END IF;
 IF p_verified IS DISTINCT FROM true OR char_length(btrim(coalesce(p_note,''))) NOT BETWEEN 10 AND 1000 THEN
   RAISE EXCEPTION 'Confirmez la vérification familiale et documentez-la (10 à 1000 caractères).'; END IF;
 PERFORM 1 FROM public.public_enrollment_requests WHERE id=p_request_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Demande introuvable.'; END IF;
 SELECT jsonb_build_object('request_id',r.request_id,'parent_id',r.parent_id,'student_id',r.student_id,'enrollment_id',r.enrollment_id,'verified_at',r.verified_at,'status','processed','already_finalized',true)
 INTO existing FROM public.public_enrollment_request_resolutions r JOIN public.student_enrollments e ON e.id=r.enrollment_id
 JOIN public.classes g ON g.id=e.class_id AND g.learning_context='free_group'
 WHERE r.request_id=p_request_id AND r.parent_id=p_parent_id AND r.student_id=p_student_id;
 IF existing IS NOT NULL THEN RETURN existing; END IF;
 v:=public.admin_sg_admission_preview(p_request_id);
 IF NOT coalesce((v->>'ready')::boolean,false) THEN RAISE EXCEPTION '%',v->>'reason'; END IF;
 IF p_parent_id IS DISTINCT FROM (v->>'parent_id')::uuid OR p_student_id IS DISTINCT FROM (v->>'student_id')::uuid THEN
   RAISE EXCEPTION 'Les comptes choisis ne correspondent pas aux accès activés de la demande.'; END IF;
 y:=(v->>'year_id')::uuid; l:=(v->>'level_id')::bigint;
 PERFORM pg_advisory_xact_lock(hashtextextended('sg-group:'||y::text||':'||l::text,0));
 PERFORM 1 FROM public.profiles WHERE id=p_student_id FOR UPDATE;
 v:=public.admin_sg_admission_preview(p_request_id);
 IF NOT coalesce((v->>'ready')::boolean,false) OR (v->>'year_id')::uuid IS DISTINCT FROM y OR
   (v->>'student_id')::uuid IS DISTINCT FROM p_student_id OR (v->>'parent_id')::uuid IS DISTINCT FROM p_parent_id THEN
    RAISE EXCEPTION 'Dossier modifié : actualisez la proposition.'; END IF;
 IF p_class_id IS NULL THEN
    IF v->'proposal'->>'id' IS NOT NULL OR p_new_name IS DISTINCT FROM v->'proposal'->>'name' THEN
      RAISE EXCEPTION 'La proposition a changé : actualisez avant de créer une classe.'; END IF;
    INSERT INTO public.classes(name,level_id,school_year_id,school_year,learning_context,max_students)
    VALUES(p_new_name,l,y,v->>'year','free_group',15) RETURNING * INTO c;
 ELSE
    SELECT * INTO c FROM public.classes WHERE id=p_class_id AND learning_context='free_group' AND level_id=l AND school_year_id=y FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Classe libre de ce niveau et de cette année introuvable.'; END IF;
 END IF;
 INSERT INTO schoolnet_private.sg_admission_intents(transaction_id,request_id,student_id,class_id)
 VALUES(txid_current(),p_request_id,p_student_id,c.id);
 -- Use the existing official table triggers for numbering and audit. INSERT
 -- (never UPSERT) ensures a concurrent annual registration cannot be modified.
 INSERT INTO public.student_enrollments(student_id,school_year_id,class_id,status,enrolled_on,admission_type)
 VALUES(p_student_id,y,c.id,'active',current_date,'new')
 RETURNING id,enrollment_number INTO new_enrollment_id,new_enrollment_number;
 INSERT INTO public.class_students(class_id,student_id) VALUES(c.id,p_student_id);
 UPDATE public.profiles SET class_name=c.name WHERE id=p_student_id AND role::text='student';
 result:=public.admin_finalize_public_enrollment_request(p_request_id,p_parent_id,p_student_id,new_enrollment_id,true,p_note);
 DELETE FROM schoolnet_private.sg_admission_intents WHERE transaction_id=txid_current();
 RETURN result||jsonb_build_object('class_id',c.id,'class_name',c.name,'enrollment_number',new_enrollment_number);
END $$;

REVOKE ALL ON FUNCTION schoolnet_private.sg_guard_class(),schoolnet_private.sg_guard_enrollment(),schoolnet_private.sg_guard_roster(),schoolnet_private.sg_next_name(uuid,bigint) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.admin_sg_groups(),public.admin_sg_create_group(bigint,integer),public.admin_sg_set_capacity(uuid,integer),public.admin_sg_admission_preview(uuid),public.admin_sg_admit(uuid,uuid,uuid,uuid,text,boolean,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.admin_sg_groups(),public.admin_sg_create_group(bigint,integer),public.admin_sg_set_capacity(uuid,integer),public.admin_sg_admission_preview(uuid),public.admin_sg_admit(uuid,uuid,uuid,uuid,text,boolean,text) TO authenticated;
COMMIT;
