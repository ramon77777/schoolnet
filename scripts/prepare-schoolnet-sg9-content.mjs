// Build the reviewed CMS seed from the editorial packet and the existing offer models.
// Does not connect to any service. Written files belong to this Git repository.
import { readFileSync } from 'node:fs';
import { schoolnetOfferProposals } from '../src/features/admin/lib/schoolnetOfferProposals.ts';

export function buildContentSeed(packet, proposals = schoolnetOfferProposals) {
  const drafts = proposals.filter(p => p.amount !== null && p.amount > 0);
  const payload = JSON.stringify({ ...packet, drafts });
  if (['$sg9_packet$', '$sg9_apply$'].some(delimiter => payload.includes(delimiter))) throw new Error('Unsafe content delimiter');
  return `-- SG-9: reviewed public copy and three hidden offer drafts. No enrollment writes.
-- A changed public text aborts the transaction; existing offer drafts are preserved.
BEGIN;
DO $sg9_apply$
DECLARE
 packet jsonb := $sg9_packet$${payload}$sg9_packet$::jsonb;
 item jsonb; current_copy jsonb;
BEGIN
 FOR item IN SELECT value FROM jsonb_array_elements(packet->'pages') LOOP
  SELECT jsonb_build_object('nav_title',nav_title,'eyebrow',eyebrow,'title',title,'intro',intro,'body',body)
   INTO current_copy FROM public.public_pages WHERE slug=item->>'slug' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Page absente : %',item->>'slug' USING ERRCODE='40001'; END IF;
  IF current_copy=item->'after' THEN CONTINUE; END IF;
  IF current_copy IS DISTINCT FROM item->'before' THEN RAISE EXCEPTION 'Texte modifié depuis la préparation : %',item->>'slug' USING ERRCODE='40001'; END IF;
  UPDATE public.public_pages SET nav_title=item->'after'->>'nav_title',eyebrow=item->'after'->>'eyebrow',
   title=item->'after'->>'title',intro=item->'after'->>'intro',body=item->'after'->>'body' WHERE slug=item->>'slug';
 END LOOP;
 FOR item IN SELECT value FROM jsonb_array_elements(packet->'offers') LOOP
  SELECT jsonb_build_object('name',name,'eyebrow',eyebrow,'description',description,'features',features,
   'cta_label',cta_label,'cta_path',cta_path,'audience',audience,'billing_period',billing_period)
   INTO current_copy FROM public.public_pricing_plans WHERE slug=item->>'slug' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Offre absente : %',item->>'slug' USING ERRCODE='40001'; END IF;
  IF current_copy=item->'after' THEN CONTINUE; END IF;
  IF current_copy IS DISTINCT FROM item->'before' THEN RAISE EXCEPTION 'Offre modifiée depuis la préparation : %',item->>'slug' USING ERRCODE='40001'; END IF;
  UPDATE public.public_pricing_plans SET name=item->'after'->>'name',eyebrow=item->'after'->>'eyebrow',
   description=item->'after'->>'description',features=ARRAY(SELECT jsonb_array_elements_text(item->'after'->'features')),
   cta_label=item->'after'->>'cta_label',cta_path=item->'after'->>'cta_path',audience=item->'after'->>'audience',
   billing_period=item->'after'->>'billing_period' WHERE slug=item->>'slug';
 END LOOP;
 FOR item IN SELECT value FROM jsonb_array_elements(packet->'drafts') LOOP
  INSERT INTO public.public_pricing_plans(name,slug,eyebrow,description,price_amount,currency,billing_period,features,
   cta_label,cta_path,audience,max_learners,billing_months,is_featured,sort_order,is_visible)
  VALUES(item->>'name',item->>'slug','Accompagnement SCHOOLNET',item->>'description',(item->>'amount')::numeric,'XOF',
   item->>'period',ARRAY(SELECT jsonb_array_elements_text(item->'features')),item->>'ctaLabel',item->>'ctaPath',
   item->>'audience',(item->>'maxLearners')::integer,(item->>'months')::integer,false,
   CASE item->>'slug' WHEN 'apprenant-essentiel' THEN 40 WHEN 'classe-accompagnee' THEN 50 ELSE 60 END,false)
  ON CONFLICT(slug) DO NOTHING;
 END LOOP;
END $sg9_apply$;
COMMIT;
`;
}

if (process.argv[1] && import.meta.url === new URL(process.argv[1], 'file:').href) {
  const packet = JSON.parse(readFileSync(new URL('../content/schoolnet-opening-sg9.json', import.meta.url), 'utf8'));
  process.stdout.write(buildContentSeed(packet));
}
