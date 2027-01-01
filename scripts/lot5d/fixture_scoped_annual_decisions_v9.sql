-- Minimal contracts of existing Auth + Lot 5.C relationships; synthetic only.
\set ON_ERROR_STOP on
DO $$ BEGIN
 IF current_database()<>'schoolnet_lot5d_ci' THEN RAISE EXCEPTION 'Recette jetable uniquement'; END IF;
END $$;
CREATE TABLE IF NOT EXISTS auth.users(id uuid PRIMARY KEY, email_confirmed_at timestamptz, last_sign_in_at timestamptz, banned_until timestamptz, deleted_at timestamptz, is_anonymous boolean NOT NULL DEFAULT false);
CREATE TABLE public.parent_links(parent_id uuid NOT NULL REFERENCES public.profiles(id),student_id uuid NOT NULL REFERENCES public.profiles(id),relation_type text NOT NULL,PRIMARY KEY(parent_id,student_id));
CREATE TABLE public.public_enrollment_request_resolutions(request_id uuid PRIMARY KEY,request_type text NOT NULL,parent_id uuid NOT NULL REFERENCES public.profiles(id),student_id uuid NOT NULL REFERENCES public.profiles(id),enrollment_id uuid REFERENCES public.student_enrollments(id),verification_note text NOT NULL,verified_by uuid NOT NULL REFERENCES public.profiles(id),verified_at timestamptz NOT NULL);
