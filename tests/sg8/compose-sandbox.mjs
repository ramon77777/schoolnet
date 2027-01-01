// Disposable CMS fixture only. Execute on schoolnet-auth-sandbox; always rolls back.
import { readFileSync } from 'node:fs';
const read = p => readFileSync(new URL('../../' + p, import.meta.url), 'utf8');
const seed = read('supabase/seeds/sg8_public_opening.sql').replace(/^BEGIN;$/m, '').replace(/^COMMIT;$/m, '');
console.log(`BEGIN;
CREATE TABLE public.public_pages (slug text PRIMARY KEY,nav_title text,eyebrow text,title text,intro text,body text,is_visible boolean DEFAULT true);
CREATE TABLE public.public_contact_items (id uuid PRIMARY KEY DEFAULT gen_random_uuid(),item_key text UNIQUE,item_type text,label text,value text,href text);
CREATE TABLE public.public_footer_links (id uuid PRIMARY KEY DEFAULT gen_random_uuid(),group_key text,group_title text,label text,path text,group_sort_order int,link_sort_order int,is_visible boolean DEFAULT true);
CREATE TEMP TABLE sg8_checks(label text);
CREATE FUNCTION pg_temp.sg8_ok(ok boolean,label text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN IF ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'SG8 failed: %',label; END IF;
INSERT INTO pg_temp.sg8_checks VALUES(label); END $$;
INSERT INTO public.public_pages(slug,title,body,is_visible) VALUES ('a-propos','Page existante','NE PAS MODIFIER',true);
INSERT INTO public.public_contact_items(item_key,item_type,value) VALUES('email','email','À renseigner'),('phone','phone','À renseigner'),('other','email','existing@schoolnet.test');
INSERT INTO public.public_footer_links(group_key,path,label,is_visible) VALUES('schoolnet','/contact','Contact existant',true);
${seed}
SELECT pg_temp.sg8_ok((SELECT count(*)=4 FROM public.public_pages),'three information pages added');
SELECT pg_temp.sg8_ok((SELECT count(*)=3 FROM public.public_pages WHERE slug<>'a-propos' AND is_visible AND body LIKE '%## %'),'new pages published with structured plain text');
SELECT pg_temp.sg8_ok((SELECT body='NE PAS MODIFIER' FROM public.public_pages WHERE slug='a-propos'),'existing page unchanged');
SELECT pg_temp.sg8_ok((SELECT value='assistance@schoolnet.example' AND href IS NULL FROM public.public_contact_items WHERE item_key='email'),'safe email example installed without explicit action');
SELECT pg_temp.sg8_ok((SELECT value='+225 00 00 00 00 00' AND href IS NULL FROM public.public_contact_items WHERE item_key='phone'),'phone example installed without explicit action');
SELECT pg_temp.sg8_ok((SELECT value='existing@schoolnet.test' FROM public.public_contact_items WHERE item_key='other'),'other contacts preserved');
SELECT pg_temp.sg8_ok((SELECT count(*)=4 FROM public.public_footer_links),'three footer links reuse existing footer group');
SELECT pg_temp.sg8_ok((SELECT label='Contact existant' FROM public.public_footer_links WHERE path='/contact'),'existing footer link preserved');
CREATE TEMP TABLE sg8_snapshot AS SELECT
 (SELECT jsonb_agg(to_jsonb(t) ORDER BY slug) FROM public.public_pages t) pages,
 (SELECT jsonb_agg(to_jsonb(t) ORDER BY item_key) FROM public.public_contact_items t) contacts,
 (SELECT jsonb_agg(to_jsonb(t) ORDER BY path) FROM public.public_footer_links t) footer;
${seed}
SELECT pg_temp.sg8_ok((SELECT pages=(SELECT jsonb_agg(to_jsonb(t) ORDER BY slug) FROM public.public_pages t) AND contacts=(SELECT jsonb_agg(to_jsonb(t) ORDER BY item_key) FROM public.public_contact_items t) AND footer=(SELECT jsonb_agg(to_jsonb(t) ORDER BY path) FROM public.public_footer_links t) FROM sg8_snapshot),'replay leaves all existing row identities and content untouched');
UPDATE public.public_pages SET body='Texte relu par admin',is_visible=false WHERE slug='confidentialite';
UPDATE public.public_contact_items SET value='official@schoolnet.test',href='mailto:official@schoolnet.test' WHERE item_key='email';
UPDATE public.public_contact_items SET value='+225 01 23 45 67 89',href='tel:+2250123456789' WHERE item_key='phone';
UPDATE public.public_footer_links SET label='Libellé personnalisé',is_visible=false WHERE path='/confidentialite';
${seed}
SELECT pg_temp.sg8_ok((SELECT body='Texte relu par admin' AND NOT is_visible FROM public.public_pages WHERE slug='confidentialite'),'replay preserves edited hidden draft');
SELECT pg_temp.sg8_ok((SELECT value='official@schoolnet.test' AND href='mailto:official@schoolnet.test' FROM public.public_contact_items WHERE item_key='email'),'replay never overwrites configured email');
SELECT pg_temp.sg8_ok((SELECT value='+225 01 23 45 67 89' AND href='tel:+2250123456789' FROM public.public_contact_items WHERE item_key='phone'),'replay never overwrites configured phone');
SELECT pg_temp.sg8_ok((SELECT label='Libellé personnalisé' AND NOT is_visible FROM public.public_footer_links WHERE path='/confidentialite'),'replay preserves hidden custom footer link');
SELECT jsonb_build_object('checks',count(*),'passed',jsonb_agg(label)) result FROM pg_temp.sg8_checks;
ROLLBACK;
`);
