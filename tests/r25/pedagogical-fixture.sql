-- CI-only extension of the original official-averages disposable schema.
ALTER TABLE public.schoolnet_schools ADD COLUMN code text;
ALTER TABLE public.school_years ADD COLUMN starts_on date,ADD COLUMN ends_on date,ADD COLUMN is_current boolean NOT NULL DEFAULT false;
ALTER TABLE public.classes ADD COLUMN school_year text;
ALTER TABLE public.profiles ADD COLUMN gender text,ADD COLUMN avatar_url text;
ALTER TABLE public.schoolnet_school_student_class_assignments ADD COLUMN assigned_at timestamptz NOT NULL DEFAULT now();
ALTER TABLE schoolnet_private.school_course_links ADD COLUMN linked_at timestamptz NOT NULL DEFAULT now();
ALTER TABLE schoolnet_private.school_assessment_links ADD COLUMN linked_at timestamptz NOT NULL DEFAULT now();
ALTER TABLE schoolnet_private.school_grading_periods ADD COLUMN name text,ADD COLUMN code text,ADD COLUMN starts_on date,ADD COLUMN ends_on date;
ALTER TABLE public.assessments ADD COLUMN updated_at timestamptz NOT NULL DEFAULT now();
ALTER TABLE public.assessment_submissions ADD COLUMN updated_at timestamptz NOT NULL DEFAULT now();
ALTER TABLE schoolnet_private.school_official_assessment_coefficients ADD COLUMN updated_at timestamptz NOT NULL DEFAULT now();
ALTER TABLE schoolnet_private.school_period_subject_coefficients ADD COLUMN updated_at timestamptz NOT NULL DEFAULT now();
CREATE TABLE public.student_enrollments(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),student_id uuid,school_year_id uuid,class_id uuid,status text,enrollment_number text);
CREATE TABLE public.attendance_sessions(id uuid PRIMARY KEY,class_id uuid,course_id uuid,teacher_id uuid,session_date date,starts_at time,ends_at time,status text,created_at timestamptz);
CREATE TABLE public.attendance_records(id uuid PRIMARY KEY,session_id uuid,student_id uuid,status text,minutes_late integer);
CREATE TABLE public.attendance_justifications(id uuid PRIMARY KEY,attendance_record_id uuid,status text,updated_at timestamptz);
