\set ON_ERROR_STOP on
DO $$ BEGIN
  IF current_database()<>'schoolnet_lot5d_recovery_ci' THEN RAISE EXCEPTION 'Wrong database'; END IF;
END $$;
CREATE TABLE public.levels(id bigint PRIMARY KEY,name text NOT NULL UNIQUE,order_index integer NOT NULL UNIQUE);
INSERT INTO public.levels VALUES (6,'6e',100),(7,'5e',110),(8,'4e',120);
ALTER TABLE public.classes ADD FOREIGN KEY(level_id) REFERENCES public.levels(id);
UPDATE public.school_years SET is_current=false WHERE is_current;
UPDATE public.school_years SET is_current=true, starts_on='2026-09-15',ends_on='2027-06-15' WHERE name='2026-2027';
-- Le calendrier observé est conservé lorsque la recette est exécutée pendant cette année.
-- Sinon, déplacer uniquement les dates relatives de la fixture pour rendre les essais reproductibles.
DO $$
BEGIN
 IF current_date NOT BETWEEN DATE '2026-09-15' AND DATE '2027-06-15' THEN
   UPDATE public.school_years SET starts_on=current_date-500,ends_on=current_date-150 WHERE name='2025-2026';
   UPDATE public.school_years SET starts_on=current_date-100,ends_on=current_date+100 WHERE name='2026-2027';
   UPDATE public.school_years SET starts_on=current_date+150,ends_on=current_date+500 WHERE name='2027-2028';
 END IF;
END $$;
UPDATE public.profiles SET class_name='6e B' WHERE id='22222222-2222-4222-8222-222222222222';
INSERT INTO public.profiles(id,role,full_name,class_name) VALUES
 ('33333333-3333-4333-8333-333333333333','student','Eleve de recette officiel','6e A'),
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','teacher','Enseignant de recette',NULL),
 ('dddddddd-dddd-4ddd-8ddd-dddddddddddd','school_admin','Responsable de recette',NULL);
INSERT INTO public.classes(id,level_id,name,school_year,school_year_id,learning_context,school_id)
VALUES('c0990000-0000-4000-8000-000000000099',6,'6e A','2026-2027','20262026-2026-4026-8026-202620262026',
 'school','99999999-9999-4999-8999-999999999999');
INSERT INTO public.schoolnet_school_student_class_assignments
 (school_year_id,school_id,class_id,student_id) VALUES
 ('20262026-2026-4026-8026-202620262026','99999999-9999-4999-8999-999999999999',
 'c0990000-0000-4000-8000-000000000099','33333333-3333-4333-8333-333333333333');
INSERT INTO public.student_enrollments(student_id,school_year_id,class_id,status)
VALUES('22222222-2222-4222-8222-222222222222','20262026-2026-4026-8026-202620262026','c0260000-0000-4000-8000-000000000026','active');
INSERT INTO public.class_students(class_id,student_id)
VALUES('c0260000-0000-4000-8000-000000000026','22222222-2222-4222-8222-222222222222');
