// Only schoolnet-auth-sandbox. Reuses SG-8 CMS and SG-6 pricing fixtures, always ROLLBACK.
import { readFileSync } from 'node:fs';
import { buildContentSeed } from '../../scripts/prepare-schoolnet-sg9-content.mjs';
const read = p => readFileSync(new URL('../../' + p, import.meta.url), 'utf8');
const packet = JSON.parse(read('content/schoolnet-opening-sg9.json'));
const literal = x => '$sg9_fixture$' + JSON.stringify(x) + '$sg9_fixture$::jsonb';
const seed = buildContentSeed(packet).replace(/^BEGIN;$/m,'').replace(/^COMMIT;$/m,'');
const table = read('supabase/verification/sg6_pricing_sandbox_fixture.sql').split('\n').find(line => line.startsWith('CREATE TABLE'));
if (!table) throw new Error('SG-6 pricing fixture unavailable');
console.log(`BEGIN;
${read('tests/sg8/cms-fixture.sql')}
${table}
ALTER TABLE public.public_pricing_plans ADD COLUMN audience text NOT NULL DEFAULT 'general',ADD COLUMN max_learners int NOT NULL DEFAULT 1,ADD COLUMN billing_months int NOT NULL DEFAULT 1;
ALTER TABLE public.public_pricing_plans ENABLE ROW LEVEL SECURITY;
GRANT SELECT ON public.public_pricing_plans TO anon,authenticated;
CREATE POLICY "Public read visible pricing" ON public.public_pricing_plans FOR SELECT TO anon,authenticated USING(is_visible=true);
DO $fixture$
DECLARE item jsonb;
BEGIN
 FOR item IN SELECT value FROM jsonb_array_elements(${literal(packet.pages)}) LOOP
  INSERT INTO public.public_pages(slug,nav_title,eyebrow,title,intro,body,is_visible)
  VALUES(item->>'slug',item->'before'->>'nav_title',item->'before'->>'eyebrow',item->'before'->>'title',item->'before'->>'intro',item->'before'->>'body',true);
 END LOOP;
 FOR item IN SELECT value FROM jsonb_array_elements(${literal(packet.offers)}) LOOP
  INSERT INTO public.public_pricing_plans(name,slug,eyebrow,description,price_amount,billing_period,features,cta_label,cta_path,audience)
  VALUES(item->'before'->>'name',item->>'slug',item->'before'->>'eyebrow',item->'before'->>'description',CASE WHEN item->>'slug'='decouverte' THEN 0 ELSE NULL END,item->'before'->>'billing_period',ARRAY(SELECT jsonb_array_elements_text(item->'before'->'features')),item->'before'->>'cta_label',item->'before'->>'cta_path',item->'before'->>'audience');
 END LOOP;
END $fixture$;
CREATE TEMP TABLE sg9_checks(label text);
CREATE FUNCTION pg_temp.sg9_ok(ok boolean,label text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN IF ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'SG9 failed: %',label; END IF;
INSERT INTO pg_temp.sg9_checks VALUES(label); END $$;
${seed}
SELECT pg_temp.sg9_ok((SELECT count(*)=6 FROM public.public_pricing_plans),'three real drafts added to existing catalog');
SELECT pg_temp.sg9_ok((SELECT count(*)=3 FROM public.public_pricing_plans WHERE is_visible),'public offer count unchanged');
SELECT pg_temp.sg9_ok((SELECT array_agg(price_amount ORDER BY price_amount)=ARRAY[5000,10000,25000]::numeric[] FROM public.public_pricing_plans WHERE NOT is_visible),'all proposed paid prices remain hidden');
SELECT pg_temp.sg9_ok((SELECT count(*)=2 FROM public.public_pricing_plans WHERE audience='learner' AND max_learners=1 AND billing_months=1),'individual draft scope preserved');
SELECT pg_temp.sg9_ok((SELECT max_learners=3 AND billing_months=1 AND audience='family' FROM public.public_pricing_plans WHERE slug='famille-accompagnee'),'family draft allows up to three linked children');
SELECT pg_temp.sg9_ok((SELECT count(*)=5 FROM public.public_pages WHERE body IS NOT NULL AND intro IS NOT NULL),'five public texts revised');
SELECT pg_temp.sg9_ok((SELECT price_amount=0 FROM public.public_pricing_plans WHERE slug='decouverte'),'discovery remains free');
SELECT pg_temp.sg9_ok((SELECT count(*)=2 FROM public.public_pricing_plans WHERE slug IN ('famille','etablissement') AND price_amount IS NULL),'unpriced legacy plans remain unpriced');
GRANT INSERT ON pg_temp.sg9_checks TO anon;
GRANT EXECUTE ON FUNCTION pg_temp.sg9_ok(boolean,text) TO anon;
SET LOCAL ROLE anon;
SELECT pg_temp.sg9_ok((SELECT count(*)=3 FROM public.public_pricing_plans),'anonymous readers see only the three visible plans');
SELECT pg_temp.sg9_ok((SELECT count(*)=0 FROM public.public_pricing_plans WHERE price_amount>0),'anonymous readers cannot retrieve hidden prices');
RESET ROLE;
CREATE TEMP TABLE sg9_snapshot AS SELECT (SELECT jsonb_agg(to_jsonb(t) ORDER BY slug) FROM public.public_pages t) pages,(SELECT jsonb_agg(to_jsonb(t) ORDER BY slug) FROM public.public_pricing_plans t) offers;
${seed}
SELECT pg_temp.sg9_ok((SELECT pages=(SELECT jsonb_agg(to_jsonb(t) ORDER BY slug) FROM public.public_pages t) AND offers=(SELECT jsonb_agg(to_jsonb(t) ORDER BY slug) FROM public.public_pricing_plans t) FROM sg9_snapshot),'replay changes no row or generated id');
UPDATE public.public_pricing_plans SET price_amount=7000,description='ADMIN EDIT',is_visible=true WHERE slug='apprenant-essentiel';
UPDATE public.public_pages SET is_visible=false WHERE slug='contact';
${seed}
SELECT pg_temp.sg9_ok((SELECT price_amount=7000 AND description='ADMIN EDIT' AND is_visible FROM public.public_pricing_plans WHERE slug='apprenant-essentiel'),'replay preserves administrator draft edits and publication choice');
SELECT pg_temp.sg9_ok((SELECT NOT is_visible FROM public.public_pages WHERE slug='contact'),'replay preserves page visibility');
CREATE FUNCTION pg_temp.sg9_conflict() RETURNS boolean LANGUAGE plpgsql AS $conflict$
BEGIN EXECUTE $sg9_dynamic$${seed}$sg9_dynamic$; RETURN false;
EXCEPTION WHEN serialization_failure THEN RETURN true; END $conflict$;
UPDATE public.public_pages SET body=${literal(packet.pages.find(p=>p.slug==='aide-inscription').before.body)} #>> '{}' WHERE slug='aide-inscription';
UPDATE public.public_pages SET body='CONCURRENT ADMIN EDIT' WHERE slug='tarifs';
SELECT pg_temp.sg9_ok(pg_temp.sg9_conflict(),'changed public text rejects stale packet');
SELECT pg_temp.sg9_ok((SELECT body='CONCURRENT ADMIN EDIT' FROM public.public_pages WHERE slug='tarifs'),'concurrent public edit is preserved');
SELECT pg_temp.sg9_ok((SELECT body=${literal(packet.pages.find(p=>p.slug==='aide-inscription').before.body)} #>> '{}' FROM public.public_pages WHERE slug='aide-inscription'),'earlier copy updates roll back on a later conflict');
SELECT jsonb_build_object('checks',count(*),'passed',jsonb_agg(label)) result FROM pg_temp.sg9_checks;
ROLLBACK;
`);
