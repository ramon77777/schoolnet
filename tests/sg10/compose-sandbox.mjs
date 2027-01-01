// Only on schoolnet-auth-sandbox. Reuses the existing CMS fixture; all work rolls back.
import { readFileSync } from 'node:fs';
import { buildOperatingPoliciesSeed } from '../../scripts/prepare-schoolnet-sg10-policies.mjs';
const read = p => readFileSync(new URL('../../' + p, import.meta.url), 'utf8');
const packet = JSON.parse(read('content/schoolnet-operating-policies-sg10.json'));
const literal = x => '$sg10_fixture$' + JSON.stringify(x) + '$sg10_fixture$::jsonb';
const core = buildOperatingPoliciesSeed(packet).replace(/^BEGIN;$/m,'').replace(/^COMMIT;$/m,'');
console.log(`BEGIN;
${read('tests/sg8/cms-fixture.sql')}
CREATE TEMP TABLE sg10_checks(label text);
CREATE FUNCTION pg_temp.sg10_ok(ok boolean,label text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN IF ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'SG10 failed: %',label; END IF;
INSERT INTO pg_temp.sg10_checks VALUES(label); END $$;
DO $fixture$
DECLARE item jsonb;
BEGIN
 FOR item IN SELECT value FROM jsonb_array_elements(${literal(packet.pages)}) LOOP
  INSERT INTO public.public_pages(slug,nav_title,eyebrow,title,intro,body,is_visible)
  VALUES(item->>'slug',item->'before'->>'nav_title',item->'before'->>'eyebrow',item->'before'->>'title',item->'before'->>'intro',item->'before'->>'body',true);
 END LOOP;
END $fixture$;
-- Pricing table exists solely to detect accidental draft or legacy offer writes.
CREATE TABLE public.public_pricing_plans (id uuid DEFAULT gen_random_uuid(),slug text,name text,eyebrow text,description text,features text[],cta_label text,cta_path text,audience text,billing_period text);
INSERT INTO public.public_pricing_plans(slug,name,description) VALUES ('protected-offer','Protected','Do not modify');
INSERT INTO public.public_pages(slug,title,body,is_visible) VALUES ('contact','Contact','EXAMPLE CONTACTS UNCHANGED',true);
INSERT INTO public.public_contact_items(item_key,item_type,value) VALUES ('email','email','assistance@schoolnet.example'),('phone','phone','+225 00 00 00 00 00');
CREATE TEMP TABLE sg10_protected AS SELECT
 (SELECT jsonb_agg(to_jsonb(t)) FROM public.public_pricing_plans t) offers,
 (SELECT jsonb_agg(to_jsonb(t) ORDER BY item_key) FROM public.public_contact_items t) contacts;
${core}
SELECT pg_temp.sg10_ok((SELECT count(*)=5 FROM public.public_pages),'four existing pages revised without adding pages');
SELECT pg_temp.sg10_ok((SELECT body LIKE '%Mobile Money%' AND body LIKE '%remboursement intégral%' FROM public.public_pages WHERE slug='conditions-utilisation'),'payment and cancellation proposals installed');
SELECT pg_temp.sg10_ok((SELECT body LIKE '%6 mois%' AND body LIKE '%90 jours%' AND body LIKE '%24 mois%' FROM public.public_pages WHERE slug='confidentialite'),'retention targets installed');
SELECT pg_temp.sg10_ok((SELECT intro LIKE '%cibles sont à valider%' FROM public.public_pages WHERE slug='confidentialite'),'draft policy status remains visible');
SELECT pg_temp.sg10_ok((SELECT body='EXAMPLE CONTACTS UNCHANGED' FROM public.public_pages WHERE slug='contact'),'out-of-scope public page preserved');
SELECT pg_temp.sg10_ok((SELECT offers=(SELECT jsonb_agg(to_jsonb(t)) FROM public.public_pricing_plans t) AND contacts=(SELECT jsonb_agg(to_jsonb(t) ORDER BY item_key) FROM public.public_contact_items t) FROM sg10_protected),'offers and example contacts preserved');
ALTER TABLE public.public_pages ENABLE ROW LEVEL SECURITY;
GRANT SELECT ON public.public_pages TO anon;
CREATE POLICY public_pages_public_read ON public.public_pages FOR SELECT TO anon USING(is_visible=true);
GRANT INSERT ON pg_temp.sg10_checks TO anon;
GRANT EXECUTE ON FUNCTION pg_temp.sg10_ok(boolean,text) TO anon;
SET LOCAL ROLE anon;
SELECT pg_temp.sg10_ok((SELECT count(*)=2 FROM public.public_pages WHERE slug IN ('conditions-utilisation','confidentialite')),'anonymous visitors can read the proposed policy texts');
RESET ROLE;
UPDATE public.public_pages SET is_visible=false WHERE slug='confidentialite';
CREATE TEMP TABLE sg10_snapshot AS SELECT jsonb_agg(to_jsonb(t) ORDER BY slug) pages FROM public.public_pages t;
${core}
SELECT pg_temp.sg10_ok((SELECT pages=(SELECT jsonb_agg(to_jsonb(t) ORDER BY slug) FROM public.public_pages t) FROM sg10_snapshot),'replay is idempotent and preserves administrator visibility');
SET LOCAL ROLE anon;
SELECT pg_temp.sg10_ok((SELECT count(*)=0 FROM public.public_pages WHERE slug='confidentialite'),'administrator can hide a policy page');
RESET ROLE;
CREATE FUNCTION pg_temp.sg10_conflict() RETURNS boolean LANGUAGE plpgsql AS $conflict$
BEGIN EXECUTE $sg10_dynamic$${core}$sg10_dynamic$; RETURN false;
EXCEPTION WHEN serialization_failure THEN RETURN true; END $conflict$;
UPDATE public.public_pages SET body=${literal(packet.pages[0].before.body)} #>> '{}' WHERE slug=${literal(packet.pages[0].slug)} #>> '{}';
UPDATE public.public_pages SET body='CUSTOM ADMIN POLICY' WHERE slug='tarifs';
SELECT pg_temp.sg10_ok(pg_temp.sg10_conflict(),'stale installation refuses to overwrite administrator policy edits');
SELECT pg_temp.sg10_ok((SELECT body='CUSTOM ADMIN POLICY' FROM public.public_pages WHERE slug='tarifs'),'custom policy edit preserved');
SELECT pg_temp.sg10_ok((SELECT body=${literal(packet.pages[0].before.body)} #>> '{}' FROM public.public_pages WHERE slug=${literal(packet.pages[0].slug)} #>> '{}'),'earlier changes roll back after a later conflict');
SELECT jsonb_build_object('checks',count(*),'passed',jsonb_agg(label)) result FROM pg_temp.sg10_checks;
ROLLBACK;
`);
