-- Disposable schema additions only; never apply to a hosted project.
ALTER TABLE auth.users ADD COLUMN raw_app_meta_data jsonb NOT NULL DEFAULT '{}'::jsonb;
CREATE TABLE public.parent_links(id uuid PRIMARY KEY,parent_id uuid NOT NULL REFERENCES public.profiles(id),student_id uuid NOT NULL REFERENCES public.profiles(id),UNIQUE(parent_id,student_id));
CREATE TABLE public.schoolnet_student_no_email_requests(student_auth_user_id uuid PRIMARY KEY REFERENCES auth.users(id),status text NOT NULL,activated_at timestamptz);
ALTER TABLE public.parent_links ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.parent_links FROM PUBLIC,anon,authenticated,service_role;
