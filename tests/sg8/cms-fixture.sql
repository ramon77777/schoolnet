-- Disposable tables, only inside a ROLLBACK transaction on schoolnet-auth-sandbox.
CREATE TABLE public.public_pages (slug text PRIMARY KEY,nav_title text,eyebrow text,title text,intro text,body text,is_visible boolean DEFAULT true);
CREATE TABLE public.public_contact_items (id uuid PRIMARY KEY DEFAULT gen_random_uuid(),item_key text UNIQUE,item_type text,label text,value text,href text);
CREATE TABLE public.public_footer_links (id uuid PRIMARY KEY DEFAULT gen_random_uuid(),group_key text,group_title text,label text,path text,group_sort_order int,link_sort_order int,is_visible boolean DEFAULT true);
