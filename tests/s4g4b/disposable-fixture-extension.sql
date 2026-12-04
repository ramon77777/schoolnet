-- Transactional extensions to the MINIMAL lab fixture only. No hosted schema changes.
ALTER TABLE public.schoolnet_school_memberships ADD COLUMN assigned_at timestamptz NOT NULL DEFAULT now();
ALTER TABLE public.schoolnet_school_teacher_subject_assignments ADD COLUMN assigned_at timestamptz NOT NULL DEFAULT now();
ALTER TABLE public.academic_subjects ADD COLUMN school_id uuid REFERENCES public.schoolnet_schools(id);
ALTER TABLE public.classes ADD COLUMN name text NOT NULL DEFAULT 'Classe fictive';
ALTER TABLE public.school_years ADD COLUMN name text NOT NULL DEFAULT 'Année fictive';
ALTER TABLE public.schoolnet_schools ADD COLUMN name text NOT NULL DEFAULT 'École fictive';
