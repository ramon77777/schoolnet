-- Extend disconnected E.1 fixture only. No real users.
ALTER TABLE auth.users ADD COLUMN raw_app_meta_data jsonb NOT NULL DEFAULT '{}'::jsonb;
ALTER TABLE public.schoolnet_schools ADD COLUMN name text NOT NULL DEFAULT 'École fictive';
UPDATE public.schoolnet_schools SET name=CASE id WHEN public.qa_id(101) THEN 'Établissement A' ELSE 'Établissement B' END;
CREATE TABLE public.schoolnet_student_no_email_requests(request_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),student_auth_user_id uuid REFERENCES auth.users,status text NOT NULL,activated_at timestamptz);
CREATE TABLE public.schoolnet_school_student_class_assignments(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),school_id uuid REFERENCES public.schoolnet_schools,class_id uuid REFERENCES public.classes,
 school_year_id uuid REFERENCES public.school_years,student_id uuid REFERENCES public.profiles,status text NOT NULL,revoked_at timestamptz
);
INSERT INTO auth.users(id) VALUES(public.qa_id(8)),(public.qa_id(9)),(public.qa_id(10)),(public.qa_id(11));
INSERT INTO public.profiles VALUES(public.qa_id(8),'student','Apprenant B'),(public.qa_id(9),'parent','Parent B'),(public.qa_id(10),'student','Apprenant sans e-mail'),(public.qa_id(11),'parent','Parent témoin');
INSERT INTO auth.sessions VALUES(public.qa_id(18),public.qa_id(8),NULL),(public.qa_id(19),public.qa_id(9),NULL),(public.qa_id(20),public.qa_id(10),NULL),(public.qa_id(21),public.qa_id(11),NULL);
INSERT INTO public.schoolnet_school_memberships(school_id,user_id,member_role,status) VALUES
 (public.qa_id(101),public.qa_id(5),'student','active'),(public.qa_id(102),public.qa_id(8),'student','active'),(public.qa_id(101),public.qa_id(10),'student','active');
INSERT INTO public.schoolnet_school_student_class_assignments(school_id,class_id,school_year_id,student_id,status) VALUES
 (public.qa_id(101),public.qa_id(302),public.qa_id(201),public.qa_id(5),'active'),
 (public.qa_id(102),public.qa_id(303),public.qa_id(201),public.qa_id(8),'active'),
 (public.qa_id(101),public.qa_id(302),public.qa_id(201),public.qa_id(10),'active');
INSERT INTO public.parent_links VALUES(public.qa_id(6),public.qa_id(8)),(public.qa_id(9),public.qa_id(8)),(public.qa_id(6),public.qa_id(10));
UPDATE auth.users SET raw_app_meta_data='{"schoolnet_no_email_student":true}' WHERE id=public.qa_id(10);
INSERT INTO public.schoolnet_student_no_email_requests(student_auth_user_id,status) VALUES(public.qa_id(10),'sent');
CREATE FUNCTION public.qa_claim(n integer,s integer DEFAULT NULL) RETURNS text LANGUAGE sql AS $f$ SELECT set_config('request.jwt.claims',jsonb_build_object('sub',public.qa_id(n),'role','authenticated','session_id',public.qa_id(coalesce(s,n+10)))::text,false) $f$;
CREATE FUNCTION public.qa_assert(ok boolean,label text) RETURNS void LANGUAGE plpgsql AS $f$ BEGIN IF ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'FAIL: %',label; END IF; RAISE NOTICE 'PASS: %',label; END $f$;
CREATE FUNCTION public.qa_denied(q text,expected text) RETURNS void LANGUAGE plpgsql AS $f$ BEGIN BEGIN EXECUTE q; EXCEPTION WHEN OTHERS THEN IF SQLSTATE=expected THEN RETURN; END IF; RAISE; END; RAISE EXCEPTION 'unexpected success'; END $f$;
