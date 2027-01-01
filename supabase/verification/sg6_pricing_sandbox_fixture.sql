-- Sandbox only, after sg45_pedagogy_sandbox_fixture.sql, all inside ROLLBACK.
CREATE TABLE public.public_pricing_plans (id uuid DEFAULT gen_random_uuid() NOT NULL,name text NOT NULL,slug text NOT NULL,eyebrow text,description text,price_amount numeric(12,2),currency text DEFAULT 'XOF'::text NOT NULL,billing_period text,features text[] DEFAULT '{}'::text[] NOT NULL,cta_label text DEFAULT 'Choisir cette offre'::text NOT NULL,cta_path text DEFAULT '/contact'::text NOT NULL,is_featured boolean DEFAULT false NOT NULL,sort_order integer DEFAULT 0 NOT NULL,is_visible boolean DEFAULT true NOT NULL,created_at timestamp with time zone DEFAULT now() NOT NULL,updated_at timestamp with time zone DEFAULT now() NOT NULL,created_by uuid,updated_by uuid, PRIMARY KEY(id), UNIQUE(slug));
CREATE OR REPLACE FUNCTION public.touch_public_content()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
begin
  new.updated_at = now();

  if auth.uid() is not null then
    new.updated_by = auth.uid();

    if tg_op = 'INSERT' and new.created_by is null then
      new.created_by = auth.uid();
    end if;
  end if;

  return new;
end;
$function$
;
CREATE TRIGGER trg_public_pricing_plans_touch BEFORE INSERT OR UPDATE ON public.public_pricing_plans FOR EACH ROW EXECUTE FUNCTION public.touch_public_content();
ALTER TABLE public.public_pricing_plans ENABLE ROW LEVEL SECURITY;
GRANT SELECT ON public.public_pricing_plans TO anon,authenticated;
GRANT INSERT,UPDATE,DELETE ON public.public_pricing_plans TO authenticated;
CREATE POLICY fixture_pricing_admin ON public.public_pricing_plans FOR ALL TO authenticated USING(public.is_admin()) WITH CHECK(public.is_admin());
CREATE POLICY fixture_pricing_visible ON public.public_pricing_plans FOR SELECT TO anon,authenticated USING(is_visible);
