-- SG-6: existing public catalogue + private administrative subscriptions.
-- No public offer, enrollment, payment or pedagogical access is changed here.
BEGIN;
ALTER TABLE public.public_pricing_plans
 ADD COLUMN audience text NOT NULL DEFAULT 'general' CHECK(audience IN('general','discovery','learner','family','school')),
 ADD COLUMN max_learners integer NOT NULL DEFAULT 1 CHECK(max_learners BETWEEN 1 AND 10),
 ADD COLUMN billing_months integer NOT NULL DEFAULT 1 CHECK(billing_months BETWEEN 1 AND 12);
ALTER TABLE public.public_pricing_plans ADD CONSTRAINT sg6_pricing_amount CHECK(price_amount IS NULL OR (price_amount>=0 AND price_amount<1000000000));
ALTER TABLE public.public_pricing_plans ADD CONSTRAINT sg6_pricing_scope CHECK(audience<>'learner' OR max_learners=1);

CREATE TABLE schoolnet_private.sg_subscriptions (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), operation_id uuid NOT NULL UNIQUE,
 request jsonb NOT NULL, owner_id uuid NOT NULL REFERENCES public.profiles(id),
 plan_id uuid NOT NULL REFERENCES public.public_pricing_plans(id) ON DELETE RESTRICT,
 plan_snapshot jsonb NOT NULL, beneficiaries uuid[] NOT NULL CHECK(cardinality(beneficiaries) BETWEEN 1 AND 10),
 starts_on date NOT NULL, ends_on date NOT NULL CHECK(ends_on>=starts_on),
 state text NOT NULL DEFAULT 'planned' CHECK(state IN('planned','active','paused','cancelled')),
 revision integer NOT NULL DEFAULT 1, created_by uuid NOT NULL, created_at timestamptz NOT NULL DEFAULT now(),
 updated_by uuid NOT NULL, updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX sg_subscriptions_owner ON schoolnet_private.sg_subscriptions(owner_id,starts_on);
CREATE INDEX sg_subscriptions_beneficiaries ON schoolnet_private.sg_subscriptions USING gin(beneficiaries);
CREATE TABLE schoolnet_private.sg_subscription_events (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), subscription_id uuid NOT NULL REFERENCES schoolnet_private.sg_subscriptions(id),
 action text NOT NULL, revision integer NOT NULL, reason text NOT NULL,
 actor_id uuid NOT NULL, created_at timestamptz NOT NULL DEFAULT now(), UNIQUE(subscription_id,revision)
);
ALTER TABLE schoolnet_private.sg_subscriptions ENABLE ROW LEVEL SECURITY;
ALTER TABLE schoolnet_private.sg_subscription_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON schoolnet_private.sg_subscriptions,schoolnet_private.sg_subscription_events FROM PUBLIC,anon,authenticated;

CREATE FUNCTION schoolnet_private.sg6_admin() RETURNS void
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN IF auth.uid() IS NULL OR NOT coalesce(public.is_admin(),false) THEN
 RAISE EXCEPTION 'Accès réservé au Super Administrateur.' USING ERRCODE='42501'; END IF; END $$;
CREATE FUNCTION schoolnet_private.sg6_free_learner(p_student uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT EXISTS(SELECT 1 FROM public.student_enrollments e JOIN public.classes c ON c.id=e.class_id AND c.school_year_id=e.school_year_id
 JOIN public.class_students cs ON cs.student_id=e.student_id AND cs.class_id=e.class_id
 JOIN public.profiles p ON p.id=e.student_id AND p.role::text='student'
 JOIN public.school_years y ON y.id=e.school_year_id AND y.is_current
 WHERE e.student_id=p_student AND e.status::text='active' AND c.learning_context='free_group' AND c.school_id IS NULL);
$$;
CREATE FUNCTION schoolnet_private.sg6_check_people(p_owner uuid,p_audience text,p_people uuid[],p_cap integer) RETURNS void
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF p_people IS NULL OR cardinality(p_people) NOT BETWEEN 1 AND p_cap
 OR EXISTS(SELECT 1 FROM unnest(p_people) p WHERE p IS NULL)
 OR (SELECT count(DISTINCT p) FROM unnest(p_people) p)<>cardinality(p_people)
 OR EXISTS(SELECT 1 FROM unnest(p_people) p WHERE NOT schoolnet_private.sg6_free_learner(p)) THEN
  RAISE EXCEPTION 'Choisissez des apprenants libres inscrits, sans doublon, dans la limite de l’offre.' USING ERRCODE='22023'; END IF;
 IF p_audience='learner' THEN
  IF cardinality(p_people)<>1 OR p_people[1] IS DISTINCT FROM p_owner THEN RAISE EXCEPTION 'Une offre apprenant concerne son seul titulaire.' USING ERRCODE='22023'; END IF;
 ELSIF p_audience='family' THEN
  IF NOT EXISTS(SELECT 1 FROM public.profiles WHERE id=p_owner AND role::text='parent')
  OR EXISTS(SELECT 1 FROM unnest(p_people) p WHERE NOT EXISTS(SELECT 1 FROM public.parent_links pl WHERE pl.parent_id=p_owner AND pl.student_id=p)) THEN
   RAISE EXCEPTION 'Chaque bénéficiaire doit être rattaché à ce parent.' USING ERRCODE='22023'; END IF;
 ELSE RAISE EXCEPTION 'Offre apprenant ou famille requise.' USING ERRCODE='22023'; END IF;
END $$;
CREATE FUNCTION schoolnet_private.sg6_context() RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 PERFORM schoolnet_private.sg6_admin();
 RETURN jsonb_build_object('plans',coalesce((SELECT jsonb_agg(to_jsonb(p) ORDER BY p.sort_order,p.name) FROM public.public_pricing_plans p
 WHERE p.is_visible AND p.audience IN('learner','family') AND p.price_amount IS NOT NULL),'[]'),
 'students',coalesce((SELECT jsonb_agg(jsonb_build_object('id',p.id,'name',p.full_name) ORDER BY p.full_name,p.id) FROM public.profiles p WHERE schoolnet_private.sg6_free_learner(p.id)),'[]'),
 'parents',coalesce((SELECT jsonb_agg(jsonb_build_object('id',p.id,'name',p.full_name,'children',
 (SELECT jsonb_agg(pl.student_id ORDER BY pl.student_id) FROM public.parent_links pl WHERE pl.parent_id=p.id AND schoolnet_private.sg6_free_learner(pl.student_id))) ORDER BY p.full_name,p.id)
 FROM public.profiles p WHERE p.role::text='parent' AND EXISTS(SELECT 1 FROM public.parent_links pl WHERE pl.parent_id=p.id AND schoolnet_private.sg6_free_learner(pl.student_id))),'[]'));
END $$;
CREATE FUNCTION schoolnet_private.sg6_list(p_offset integer,p_limit integer) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 PERFORM schoolnet_private.sg6_admin();
 IF p_offset IS NULL OR p_offset<0 OR p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'Pagination invalide.' USING ERRCODE='22023'; END IF;
 RETURN jsonb_build_object('total',(SELECT count(*) FROM schoolnet_private.sg_subscriptions),
 'rows',coalesce((SELECT jsonb_agg(to_jsonb(s)-'request'-'operation_id'||jsonb_build_object('owner_name',p.full_name,'beneficiary_names',
  (SELECT jsonb_agg(q.full_name ORDER BY q.full_name) FROM public.profiles q WHERE q.id=ANY(s.beneficiaries)),
  'effective_state',CASE WHEN s.state='cancelled' THEN 'cancelled' WHEN s.ends_on<current_date THEN 'expired' WHEN s.starts_on>current_date THEN 'upcoming' ELSE s.state END)
 ORDER BY s.created_at DESC,s.id) FROM (SELECT * FROM schoolnet_private.sg_subscriptions ORDER BY created_at DESC,id LIMIT p_limit OFFSET p_offset)s
 JOIN public.profiles p ON p.id=s.owner_id),'[]'));
END $$;
CREATE FUNCTION schoolnet_private.sg6_create(p_operation uuid,p_plan uuid,p_plan_updated timestamptz,p_owner uuid,p_people uuid[],p_start date,p_reason text) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE p public.public_pricing_plans%ROWTYPE; s schoolnet_private.sg_subscriptions%ROWTYPE; req jsonb; ending date; people uuid[];
BEGIN
 PERFORM schoolnet_private.sg6_admin();
 IF p_operation IS NULL OR p_owner IS NULL OR p_start IS NULL OR NOT isfinite(p_start) OR p_start<current_date-366 OR p_start>current_date+366
 OR p_reason IS NULL OR char_length(btrim(p_reason)) NOT BETWEEN 3 AND 500 THEN RAISE EXCEPTION 'Titulaire, date, opération et motif de 3 à 500 caractères requis.' USING ERRCODE='22023'; END IF;
 SELECT array_agg(x ORDER BY x) INTO people FROM unnest(p_people) x;
 req:=jsonb_build_object('plan',p_plan,'version',p_plan_updated,'owner',p_owner,'people',people,'start',p_start,'reason',btrim(p_reason));
 PERFORM pg_advisory_xact_lock(810006,1);
 SELECT * INTO s FROM schoolnet_private.sg_subscriptions WHERE operation_id=p_operation;
 IF FOUND THEN
  IF s.request IS DISTINCT FROM req THEN RAISE EXCEPTION 'Opération déjà utilisée pour une autre demande.' USING ERRCODE='23505'; END IF;
  RETURN s.id;
 END IF;
 SELECT * INTO p FROM public.public_pricing_plans WHERE id=p_plan FOR SHARE;
 IF NOT FOUND OR p.updated_at IS DISTINCT FROM p_plan_updated THEN RAISE EXCEPTION 'L’offre a changé ; actualisez.' USING ERRCODE='40001'; END IF;
 IF NOT p.is_visible OR p.price_amount IS NULL OR p.audience NOT IN('learner','family') THEN RAISE EXCEPTION 'Publiez une offre apprenant ou famille avec un tarif défini.' USING ERRCODE='22023'; END IF;
 PERFORM schoolnet_private.sg6_check_people(p_owner,p.audience,people,p.max_learners);
 ending:=(p_start+make_interval(months=>p.billing_months)-interval '1 day')::date;
 IF EXISTS(SELECT 1 FROM schoolnet_private.sg_subscriptions a WHERE a.state<>'cancelled' AND a.beneficiaries&&people
 AND daterange(a.starts_on,a.ends_on,'[]')&&daterange(p_start,ending,'[]')) THEN
  RAISE EXCEPTION 'Un bénéficiaire possède déjà un abonnement sur cette période.' USING ERRCODE='23P01'; END IF;
 INSERT INTO schoolnet_private.sg_subscriptions(operation_id,request,owner_id,plan_id,plan_snapshot,beneficiaries,starts_on,ends_on,created_by,updated_by)
 VALUES(p_operation,req,p_owner,p.id,to_jsonb(p),people,p_start,ending,auth.uid(),auth.uid()) RETURNING * INTO s;
 INSERT INTO schoolnet_private.sg_subscription_events(subscription_id,action,revision,reason,actor_id) VALUES(s.id,'created',1,btrim(p_reason),auth.uid());
 RETURN s.id;
END $$;
CREATE FUNCTION schoolnet_private.sg6_state(p_id uuid,p_revision integer,p_state text,p_reason text) RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE s schoolnet_private.sg_subscriptions%ROWTYPE;
BEGIN
 PERFORM schoolnet_private.sg6_admin();
 IF p_state IS NULL OR p_state NOT IN('active','paused','cancelled') OR p_reason IS NULL OR char_length(btrim(p_reason)) NOT BETWEEN 3 AND 500 THEN RAISE EXCEPTION 'État et motif de 3 à 500 caractères requis.' USING ERRCODE='22023'; END IF;
 PERFORM pg_advisory_xact_lock(810006,1);
 SELECT * INTO s FROM schoolnet_private.sg_subscriptions WHERE id=p_id FOR UPDATE;
 IF NOT FOUND OR p_revision IS DISTINCT FROM s.revision THEN RAISE EXCEPTION 'Abonnement modifié ; actualisez.' USING ERRCODE='40001'; END IF;
 IF s.state='cancelled' OR s.state=p_state OR (p_state='paused' AND s.state<>'active') OR (p_state='active' AND s.ends_on<current_date) THEN
  RAISE EXCEPTION 'Transition indisponible pour cet abonnement.' USING ERRCODE='22023'; END IF;
 IF p_state='active' THEN PERFORM schoolnet_private.sg6_check_people(s.owner_id,s.plan_snapshot->>'audience',s.beneficiaries,(s.plan_snapshot->>'max_learners')::int); END IF;
 UPDATE schoolnet_private.sg_subscriptions SET state=p_state,revision=revision+1,updated_by=auth.uid(),updated_at=now() WHERE id=s.id RETURNING revision INTO p_revision;
 INSERT INTO schoolnet_private.sg_subscription_events(subscription_id,action,revision,reason,actor_id) VALUES(s.id,p_state,p_revision,btrim(p_reason),auth.uid());
 RETURN p_revision;
END $$;
CREATE FUNCTION public.admin_sg_subscription_context() RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $$ SELECT schoolnet_private.sg6_context(); $$;
CREATE FUNCTION public.admin_sg_subscriptions(p_offset integer DEFAULT 0,p_limit integer DEFAULT 20) RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $$ SELECT schoolnet_private.sg6_list(p_offset,p_limit); $$;
CREATE FUNCTION public.admin_sg_subscription_create(p_operation uuid,p_plan uuid,p_plan_updated timestamptz,p_owner uuid,p_people uuid[],p_start date,p_reason text) RETURNS uuid LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $$ SELECT schoolnet_private.sg6_create(p_operation,p_plan,p_plan_updated,p_owner,p_people,p_start,p_reason); $$;
CREATE FUNCTION public.admin_sg_subscription_state(p_id uuid,p_revision integer,p_state text,p_reason text) RETURNS integer LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $$ SELECT schoolnet_private.sg6_state(p_id,p_revision,p_state,p_reason); $$;
REVOKE ALL ON FUNCTION schoolnet_private.sg6_admin(),schoolnet_private.sg6_free_learner(uuid),schoolnet_private.sg6_check_people(uuid,text,uuid[],integer),schoolnet_private.sg6_context(),schoolnet_private.sg6_list(integer,integer),schoolnet_private.sg6_create(uuid,uuid,timestamptz,uuid,uuid[],date,text),schoolnet_private.sg6_state(uuid,integer,text,text),public.admin_sg_subscription_context(),public.admin_sg_subscriptions(integer,integer),public.admin_sg_subscription_create(uuid,uuid,timestamptz,uuid,uuid[],date,text),public.admin_sg_subscription_state(uuid,integer,text,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION schoolnet_private.sg6_context(),schoolnet_private.sg6_list(integer,integer),schoolnet_private.sg6_create(uuid,uuid,timestamptz,uuid,uuid[],date,text),schoolnet_private.sg6_state(uuid,integer,text,text),public.admin_sg_subscription_context(),public.admin_sg_subscriptions(integer,integer),public.admin_sg_subscription_create(uuid,uuid,timestamptz,uuid,uuid[],date,text),public.admin_sg_subscription_state(uuid,integer,text,text) TO authenticated;
COMMIT;
