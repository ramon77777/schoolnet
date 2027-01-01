-- Extend the existing minimal Lot 5.D fixture with only the V9 catalog
-- columns used by the private structural review. No production data.
\set ON_ERROR_STOP on
DO $$ BEGIN
 IF current_database()<>'schoolnet_lot5d_ci' THEN RAISE EXCEPTION 'Recette jetable uniquement'; END IF;
END $$;
CREATE TABLE public.levels(id bigint PRIMARY KEY,name text NOT NULL,order_index integer NOT NULL);
INSERT INTO public.levels VALUES(6,'6e',100),(7,'5e',110);
CREATE TABLE public.schoolnet_schools(id uuid PRIMARY KEY,status text NOT NULL);
CREATE TABLE public.schoolnet_school_memberships(school_id uuid NOT NULL,user_id uuid NOT NULL,member_role text NOT NULL,status text NOT NULL,revoked_at timestamptz);
ALTER TABLE public.schoolnet_school_student_class_assignments ADD COLUMN revoked_at timestamptz;
