-- Minimal S3-C journal/constraint contracts, no real records.
BEGIN;
DO $$ BEGIN IF current_database()<>'schoolnet_lot5d_ci' THEN RAISE EXCEPTION 'Recette jetable uniquement'; END IF; END $$;
ALTER TABLE public.schoolnet_school_student_class_assignments
 ADD COLUMN assigned_by uuid NOT NULL DEFAULT 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa' REFERENCES public.profiles(id),
 ADD COLUMN assigned_at timestamptz NOT NULL DEFAULT now(),
 ADD CONSTRAINT extd_assignment_status CHECK ((status='active' AND revoked_at IS NULL) OR (status='revoked' AND revoked_at IS NOT NULL)),
 ADD CONSTRAINT extd_assignment_unique UNIQUE(class_id,student_id);
CREATE UNIQUE INDEX extd_assignment_one_class ON public.schoolnet_school_student_class_assignments(school_id,school_year_id,student_id) WHERE status='active';
CREATE TABLE public.academic_subjects(id uuid PRIMARY KEY,is_active boolean NOT NULL);
CREATE TABLE public.schoolnet_school_assignment_events(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),school_id uuid NOT NULL REFERENCES public.schoolnet_schools(id),
 assignment_kind text NOT NULL CHECK(assignment_kind IN('student_class','teacher_subject')),
 assignment_id uuid NOT NULL,class_id uuid NOT NULL REFERENCES public.classes(id),school_year_id uuid NOT NULL REFERENCES public.school_years(id),
 person_id uuid NOT NULL REFERENCES public.profiles(id),subject_id uuid REFERENCES public.academic_subjects(id),
 action text NOT NULL CHECK(action IN('assigned','revoked','reactivated')),actor_id uuid NOT NULL REFERENCES public.profiles(id),
 created_at timestamptz NOT NULL DEFAULT now(),
 CHECK((assignment_kind='student_class' AND subject_id IS NULL) OR (assignment_kind='teacher_subject' AND subject_id IS NOT NULL))
);
CREATE TABLE public.schoolnet_school_audit(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),school_id uuid NOT NULL REFERENCES public.schoolnet_schools(id),
 action text NOT NULL CHECK(action IN('school_student_class_assigned','school_student_class_revoked','school_student_class_reactivated')),
 actor_id uuid NOT NULL REFERENCES public.profiles(id),target_user_id uuid REFERENCES public.profiles(id),created_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.schoolnet_school_assignment_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.schoolnet_school_audit ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.schoolnet_school_assignment_events,public.schoolnet_school_audit FROM PUBLIC,anon,authenticated,service_role;
COMMIT;
