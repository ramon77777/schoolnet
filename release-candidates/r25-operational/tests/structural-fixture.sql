-- Isolated transaction only: actual period/curriculum definitions, with an intentionally
-- minimal case stub for testing the duplicate guard (not an R25 full-stack fixture).
CREATE TABLE schoolnet_private.school_grading_periods (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 school_id uuid NOT NULL REFERENCES public.schoolnet_schools(id) ON DELETE RESTRICT,
 school_year_id uuid NOT NULL REFERENCES public.school_years(id) ON DELETE RESTRICT,
 code text NOT NULL CHECK (code ~ '^[A-Z0-9][A-Z0-9_-]{0,15}$'),
 name text NOT NULL CHECK (length(btrim(name)) BETWEEN 2 AND 90),
 starts_on date NOT NULL,
 ends_on date NOT NULL,
 is_locked boolean NOT NULL DEFAULT false,
 locked_at timestamptz,
 locked_by uuid REFERENCES public.profiles(id) ON DELETE RESTRICT,
 created_by uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 updated_by uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 created_at timestamptz NOT NULL DEFAULT now(),
 updated_at timestamptz NOT NULL DEFAULT now(),
 CONSTRAINT s4c3a_period_dates CHECK (starts_on<=ends_on),
 CONSTRAINT s4c3a_period_lock CHECK (
   (NOT is_locked AND locked_at IS NULL AND locked_by IS NULL) OR
   (is_locked AND locked_at IS NOT NULL AND locked_by IS NOT NULL)
 ),
 CONSTRAINT s4c3a_period_school_year_code UNIQUE (school_id,school_year_id,code)
);
CREATE TABLE schoolnet_private.school_official_curricula (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 school_id uuid NOT NULL REFERENCES public.schoolnet_schools(id) ON DELETE RESTRICT,
 school_year_id uuid NOT NULL REFERENCES public.school_years(id) ON DELETE RESTRICT,
 class_id uuid NOT NULL REFERENCES public.classes(id) ON DELETE RESTRICT,
 period_id uuid NOT NULL REFERENCES schoolnet_private.school_grading_periods(id) ON DELETE RESTRICT,
 status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft','approved')),
 approved_at timestamptz,
 approved_by uuid REFERENCES public.profiles(id) ON DELETE RESTRICT,
 created_at timestamptz NOT NULL DEFAULT now(),
 updated_at timestamptz NOT NULL DEFAULT now(),
 CONSTRAINT c3c3_approval_consistent CHECK (
   (status='draft' AND approved_at IS NULL AND approved_by IS NULL)
   OR (status='approved' AND approved_at IS NOT NULL AND approved_by IS NOT NULL)
 ),
 CONSTRAINT c3c3_unique_class_period UNIQUE (period_id,class_id)
);
CREATE INDEX c3c3_curricula_school_year
 ON schoolnet_private.school_official_curricula(school_id,school_year_id,class_id);

CREATE TABLE schoolnet_private.school_official_curriculum_subjects (
 curriculum_id uuid NOT NULL REFERENCES schoolnet_private.school_official_curricula(id) ON DELETE RESTRICT,
 subject_id uuid NOT NULL REFERENCES public.academic_subjects(id) ON DELETE RESTRICT,
 added_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY (curriculum_id,subject_id)
);
CREATE TABLE schoolnet_private.school_bulletin_v2_cases (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 school_id uuid NOT NULL,school_year_id uuid NOT NULL,class_id uuid NOT NULL,
 period_id uuid NOT NULL,student_id uuid NOT NULL,r25_scope_id uuid,
 UNIQUE(school_id,school_year_id,class_id,period_id,student_id)
);
