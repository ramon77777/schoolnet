-- Recette navigateur uniquement : structure (et non données) relevée le 17/12/2026.
-- 19 tables de dépendances, pas un dump exhaustif de la production.
BEGIN;
DO $$ BEGIN IF current_database()<>'schoolnet_lot5d_recovery_ci' OR to_regclass('auth.users') IS NULL THEN RAISE EXCEPTION 'Base Auth jetable requise'; END IF; END $$;
SET LOCAL search_path=public,auth,pg_catalog;
SET LOCAL check_function_bodies=false;
CREATE SCHEMA schoolnet_private;
CREATE SCHEMA schoolnet_student_private;
CREATE OR REPLACE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $uid$
SELECT COALESCE(NULLIF(current_setting('request.jwt.claim.sub',true),''), NULLIF(current_setting('request.jwt.claims',true),'')::jsonb->>'sub')::uuid
$uid$;
GRANT USAGE ON SCHEMA public,auth,schoolnet_private TO anon,authenticated,service_role;


CREATE TYPE public.assessment_status AS ENUM ('draft', 'published', 'closed');

CREATE TYPE public.assessment_type AS ENUM ('quiz', 'assignment', 'exam');

CREATE TYPE public.attendance_justification_status AS ENUM ('pending', 'approved', 'rejected');

CREATE TYPE public.attendance_session_status AS ENUM ('draft', 'open', 'closed', 'cancelled');

CREATE TYPE public.attendance_status AS ENUM ('present', 'absent', 'late');

CREATE TYPE public.course_status AS ENUM ('active', 'archived');

CREATE TYPE public.notification_type AS ENUM ('info', 'warning', 'success', 'error');

CREATE TYPE public.question_type AS ENUM ('mcq', 'true_false', 'short_text');

CREATE TYPE public.resource_type AS ENUM ('pdf', 'video', 'link', 'file', 'word', 'powerpoint');

CREATE TYPE public.resource_visibility AS ENUM ('public_to_course', 'hidden');

CREATE TYPE public.student_enrollment_status AS ENUM ('draft', 'active', 'withdrawn', 'completed', 'cancelled');

CREATE TYPE public.submission_status AS ENUM ('in_progress', 'submitted', 'graded', 'published');

CREATE TYPE public.teacher_assignment_role AS ENUM ('main', 'assistant');

CREATE TYPE public.user_role AS ENUM ('admin', 'teacher', 'student', 'parent', 'school_admin');

CREATE SEQUENCE public.levels_id_seq;

CREATE SEQUENCE public.public_enrollment_request_events_id_seq;

CREATE SEQUENCE public.student_enrollment_number_seq;

CREATE TABLE public.assessments (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "course_id" uuid NOT NULL,
  "section_id" uuid,
  "type" assessment_type NOT NULL,
  "title" text NOT NULL,
  "description" text,
  "due_at" timestamp with time zone,
  "time_limit_minutes" integer,
  "max_score" numeric(8,2),
  "status" assessment_status DEFAULT 'draft'::assessment_status NOT NULL,
  "created_by" uuid NOT NULL,
  "created_at" timestamp with time zone DEFAULT now() NOT NULL,
  "updated_at" timestamp with time zone DEFAULT now() NOT NULL,
  "submission_mode" text DEFAULT 'online'::text,
  "instruction_file_url" text,
  "instruction_file_name" text,
  "exam_content_mode" text,
  "exam_window_minutes" integer,
  "shuffle_questions" boolean,
  "exam_file_max_score" numeric(10,2)
);

ALTER TABLE public.assessments ENABLE ROW LEVEL SECURITY;

CREATE TABLE public.class_students (
  "class_id" uuid NOT NULL,
  "student_id" uuid NOT NULL,
  "created_at" timestamp with time zone DEFAULT now() NOT NULL
);

ALTER TABLE public.class_students ENABLE ROW LEVEL SECURITY;

CREATE TABLE public.class_teachers (
  "class_id" uuid NOT NULL,
  "teacher_id" uuid NOT NULL,
  "assignment_role" teacher_assignment_role DEFAULT 'main'::teacher_assignment_role NOT NULL,
  "created_at" timestamp with time zone DEFAULT now() NOT NULL
);

ALTER TABLE public.class_teachers ENABLE ROW LEVEL SECURITY;

CREATE TABLE public.classes (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "level_id" bigint NOT NULL,
  "name" text NOT NULL,
  "school_year" text NOT NULL,
  "created_at" timestamp with time zone DEFAULT now() NOT NULL,
  "updated_at" timestamp with time zone DEFAULT now() NOT NULL,
  "school_year_id" uuid,
  "learning_context" text DEFAULT 'legacy_unclassified'::text NOT NULL,
  "school_id" uuid
);

ALTER TABLE public.classes ENABLE ROW LEVEL SECURITY;

CREATE TABLE public.course_sections (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "course_id" uuid NOT NULL,
  "title" text NOT NULL,
  "order_index" integer NOT NULL,
  "created_at" timestamp with time zone DEFAULT now() NOT NULL,
  "updated_at" timestamp with time zone DEFAULT now() NOT NULL
);

ALTER TABLE public.course_sections ENABLE ROW LEVEL SECURITY;

CREATE TABLE public.courses (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "title" text NOT NULL,
  "description" text,
  "level_id" bigint,
  "class_id" uuid,
  "status" course_status DEFAULT 'active'::course_status NOT NULL,
  "join_code" text,
  "created_by" uuid NOT NULL,
  "created_at" timestamp with time zone DEFAULT now() NOT NULL,
  "updated_at" timestamp with time zone DEFAULT now() NOT NULL
);

ALTER TABLE public.courses ENABLE ROW LEVEL SECURITY;

CREATE TABLE public.levels (
  "id" bigint DEFAULT nextval('levels_id_seq'::regclass) NOT NULL,
  "name" text NOT NULL,
  "order_index" integer NOT NULL,
  "created_at" timestamp with time zone DEFAULT now() NOT NULL
);

ALTER TABLE public.levels ENABLE ROW LEVEL SECURITY;

CREATE TABLE public.parent_links (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "parent_id" uuid NOT NULL,
  "student_id" uuid NOT NULL,
  "relation_type" text,
  "created_at" timestamp with time zone DEFAULT now() NOT NULL
);

ALTER TABLE public.parent_links ENABLE ROW LEVEL SECURITY;

CREATE TABLE public.profiles (
  "id" uuid NOT NULL,
  "role" user_role DEFAULT 'student'::user_role NOT NULL,
  "full_name" text,
  "phone" text,
  "class_name" text,
  "child_ids" uuid[] DEFAULT '{}'::uuid[],
  "created_at" timestamp with time zone DEFAULT now() NOT NULL,
  "updated_at" timestamp with time zone DEFAULT now() NOT NULL,
  "avatar_url" text,
  "gender" text
);

ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;

CREATE TABLE public.public_enrollment_requests (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "reference" text DEFAULT ('DEM-'::text || upper(substr(replace((gen_random_uuid())::text, '-'::text, ''::text), 1, 12))) NOT NULL,
  "student_full_name" text NOT NULL,
  "student_gender" text,
  "requested_level" text,
  "guardian_full_name" text NOT NULL,
  "guardian_relationship" text NOT NULL,
  "guardian_phone" text NOT NULL,
  "guardian_email" text,
  "message" text,
  "status" text DEFAULT 'new'::text NOT NULL,
  "review_note" text,
  "reviewed_by" uuid,
  "reviewed_at" timestamp with time zone,
  "submitted_at" timestamp with time zone DEFAULT now() NOT NULL,
  "updated_at" timestamp with time zone DEFAULT now() NOT NULL,
  "request_type" text DEFAULT 'student_enrollment'::text NOT NULL,
  "student_email" text
);

ALTER TABLE public.public_enrollment_requests ENABLE ROW LEVEL SECURITY;

CREATE TABLE public.school_years (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "name" text NOT NULL,
  "starts_on" date NOT NULL,
  "ends_on" date NOT NULL,
  "is_current" boolean DEFAULT false NOT NULL,
  "created_at" timestamp with time zone DEFAULT now() NOT NULL,
  "updated_at" timestamp with time zone DEFAULT now() NOT NULL
);

ALTER TABLE public.school_years ENABLE ROW LEVEL SECURITY;

CREATE TABLE public.schoolnet_school_memberships (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "school_id" uuid NOT NULL,
  "user_id" uuid NOT NULL,
  "member_role" text NOT NULL,
  "status" text DEFAULT 'active'::text NOT NULL,
  "assigned_by" uuid NOT NULL,
  "assigned_at" timestamp with time zone DEFAULT now() NOT NULL,
  "revoked_at" timestamp with time zone
);

ALTER TABLE public.schoolnet_school_memberships ENABLE ROW LEVEL SECURITY;

CREATE TABLE public.schoolnet_school_student_class_assignments (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "school_id" uuid NOT NULL,
  "class_id" uuid NOT NULL,
  "school_year_id" uuid NOT NULL,
  "student_id" uuid NOT NULL,
  "status" text DEFAULT 'active'::text NOT NULL,
  "assigned_by" uuid NOT NULL,
  "assigned_at" timestamp with time zone DEFAULT now() NOT NULL,
  "revoked_at" timestamp with time zone
);

ALTER TABLE public.schoolnet_school_student_class_assignments ENABLE ROW LEVEL SECURITY;

CREATE TABLE public.schoolnet_schools (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "code" text NOT NULL,
  "name" text NOT NULL,
  "contact_email" text,
  "status" text DEFAULT 'active'::text NOT NULL,
  "created_by" uuid NOT NULL,
  "created_at" timestamp with time zone DEFAULT now() NOT NULL,
  "updated_at" timestamp with time zone DEFAULT now() NOT NULL
);

ALTER TABLE public.schoolnet_schools ENABLE ROW LEVEL SECURITY;

CREATE TABLE public.schoolnet_student_no_email_requests (
  "request_id" uuid NOT NULL,
  "parent_id" uuid NOT NULL,
  "student_auth_user_id" uuid,
  "technical_email" text NOT NULL,
  "family_phone_e164" text NOT NULL,
  "student_code_hmac" text,
  "status" text DEFAULT 'reserved'::text NOT NULL,
  "verification_note" text NOT NULL,
  "prepared_by" uuid NOT NULL,
  "last_action_by" uuid NOT NULL,
  "sent_at" timestamp with time zone,
  "activated_at" timestamp with time zone,
  "created_at" timestamp with time zone DEFAULT now() NOT NULL,
  "updated_at" timestamp with time zone DEFAULT now() NOT NULL
);

ALTER TABLE public.schoolnet_student_no_email_requests ENABLE ROW LEVEL SECURITY;

CREATE TABLE public.student_enrollment_documents (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "enrollment_id" uuid NOT NULL,
  "document_type" text NOT NULL,
  "original_filename" text NOT NULL,
  "storage_path" text NOT NULL,
  "mime_type" text NOT NULL,
  "size_bytes" bigint NOT NULL,
  "uploaded_by" uuid DEFAULT auth.uid() NOT NULL,
  "created_at" timestamp with time zone DEFAULT now() NOT NULL
);

ALTER TABLE public.student_enrollment_documents ENABLE ROW LEVEL SECURITY;

CREATE TABLE public.student_enrollment_events (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "enrollment_id" uuid NOT NULL,
  "event_type" text NOT NULL,
  "from_class_id" uuid,
  "to_class_id" uuid,
  "from_status" student_enrollment_status,
  "to_status" student_enrollment_status,
  "note" text,
  "actor_id" uuid,
  "created_at" timestamp with time zone DEFAULT now() NOT NULL
);

ALTER TABLE public.student_enrollment_events ENABLE ROW LEVEL SECURITY;

CREATE TABLE public.student_enrollments (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "enrollment_number" text NOT NULL,
  "student_id" uuid NOT NULL,
  "school_year_id" uuid NOT NULL,
  "class_id" uuid NOT NULL,
  "status" student_enrollment_status DEFAULT 'active'::student_enrollment_status NOT NULL,
  "enrolled_on" date DEFAULT CURRENT_DATE NOT NULL,
  "admission_type" text DEFAULT 'continuing'::text NOT NULL,
  "previous_school" text,
  "notes" text,
  "created_at" timestamp with time zone DEFAULT now() NOT NULL,
  "updated_at" timestamp with time zone DEFAULT now() NOT NULL,
  "created_by" uuid,
  "updated_by" uuid
);

ALTER TABLE public.student_enrollments ENABLE ROW LEVEL SECURITY;

CREATE TABLE public.submissions (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "assessment_id" uuid NOT NULL,
  "student_id" uuid NOT NULL,
  "submitted_at" timestamp with time zone,
  "status" submission_status DEFAULT 'in_progress'::submission_status NOT NULL,
  "score" numeric(8,2),
  "feedback" text,
  "created_at" timestamp with time zone DEFAULT now() NOT NULL,
  "updated_at" timestamp with time zone DEFAULT now() NOT NULL
);

ALTER TABLE public.submissions ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.assessments ADD CONSTRAINT "assessments_exam_content_mode_check" CHECK (type = 'exam'::assessment_type AND (exam_content_mode = ANY (ARRAY['online_questions'::text, 'file_and_questions'::text, 'file_only'::text])) OR type <> 'exam'::assessment_type AND exam_content_mode IS NULL);

ALTER TABLE public.assessments ADD CONSTRAINT "assessments_exam_file_max_score_check" CHECK (exam_file_max_score IS NULL OR exam_file_max_score >= 0::numeric AND (max_score IS NULL OR exam_file_max_score <= max_score));

ALTER TABLE public.assessments ADD CONSTRAINT "assessments_exam_window_minutes_check" CHECK (type = 'exam'::assessment_type AND exam_window_minutes IS NOT NULL AND exam_window_minutes > 0 OR type <> 'exam'::assessment_type AND exam_window_minutes IS NULL);

ALTER TABLE public.assessments ADD CONSTRAINT "assessments_max_score_check" CHECK (max_score IS NULL OR max_score >= 0::numeric);

ALTER TABLE public.assessments ADD CONSTRAINT "assessments_shuffle_questions_check" CHECK (type = 'exam'::assessment_type AND shuffle_questions IS NOT NULL OR type <> 'exam'::assessment_type AND shuffle_questions IS NULL);

ALTER TABLE public.assessments ADD CONSTRAINT "assessments_submission_mode_check" CHECK (submission_mode = ANY (ARRAY['online'::text, 'file_upload'::text]));

ALTER TABLE public.assessments ADD CONSTRAINT "assessments_time_limit_minutes_check" CHECK (time_limit_minutes IS NULL OR time_limit_minutes > 0);

ALTER TABLE public.assessments ADD CONSTRAINT "assessments_title_chk" CHECK (char_length(TRIM(BOTH FROM title)) >= 2);

ALTER TABLE public.assessments ADD CONSTRAINT "assessments_pkey" PRIMARY KEY (id);

ALTER TABLE public.class_students ADD CONSTRAINT "class_students_pkey" PRIMARY KEY (class_id, student_id);

ALTER TABLE public.class_teachers ADD CONSTRAINT "class_teachers_pkey" PRIMARY KEY (class_id, teacher_id);

ALTER TABLE public.classes ADD CONSTRAINT "classes_learning_context_chk" CHECK ((learning_context = ANY (ARRAY['legacy_unclassified'::text, 'school'::text, 'free_group'::text])) AND (learning_context = 'school'::text AND school_id IS NOT NULL AND school_year_id IS NOT NULL OR learning_context <> 'school'::text AND school_id IS NULL));

ALTER TABLE public.classes ADD CONSTRAINT "classes_school_year_chk" CHECK (char_length(TRIM(BOTH FROM school_year)) >= 4);

ALTER TABLE public.classes ADD CONSTRAINT "classes_pkey" PRIMARY KEY (id);

ALTER TABLE public.course_sections ADD CONSTRAINT "course_sections_order_index_check" CHECK (order_index >= 0);

ALTER TABLE public.course_sections ADD CONSTRAINT "course_sections_pkey" PRIMARY KEY (id);

ALTER TABLE public.course_sections ADD CONSTRAINT "course_sections_unique_order" UNIQUE (course_id, order_index);

ALTER TABLE public.courses ADD CONSTRAINT "courses_title_chk" CHECK (char_length(TRIM(BOTH FROM title)) >= 2);

ALTER TABLE public.courses ADD CONSTRAINT "courses_pkey" PRIMARY KEY (id);

ALTER TABLE public.courses ADD CONSTRAINT "courses_join_code_key" UNIQUE (join_code);

ALTER TABLE public.levels ADD CONSTRAINT "levels_order_index_check" CHECK (order_index >= 0);

ALTER TABLE public.levels ADD CONSTRAINT "levels_pkey" PRIMARY KEY (id);

ALTER TABLE public.levels ADD CONSTRAINT "levels_name_key" UNIQUE (name);

ALTER TABLE public.levels ADD CONSTRAINT "levels_order_index_key" UNIQUE (order_index);

ALTER TABLE public.parent_links ADD CONSTRAINT "parent_links_distinct_chk" CHECK (parent_id <> student_id);

ALTER TABLE public.parent_links ADD CONSTRAINT "parent_links_pkey" PRIMARY KEY (id);

ALTER TABLE public.parent_links ADD CONSTRAINT "parent_links_unique" UNIQUE (parent_id, student_id);

ALTER TABLE public.profiles ADD CONSTRAINT "profiles_role_check" CHECK (role = ANY (ARRAY['student'::user_role, 'teacher'::user_role, 'parent'::user_role, 'admin'::user_role, 'school_admin'::user_role]));

ALTER TABLE public.profiles ADD CONSTRAINT "profiles_pkey" PRIMARY KEY (id);

ALTER TABLE public.public_enrollment_requests ADD CONSTRAINT "public_enrollment_request_type_valid" CHECK ((request_type = ANY (ARRAY['student_enrollment'::text, 'parent_access'::text])) AND (request_type = 'parent_access'::text OR (student_gender = ANY (ARRAY['male'::text, 'female'::text])) AND requested_level IS NOT NULL AND char_length(btrim(requested_level)) >= 2 AND char_length(btrim(requested_level)) <= 80));

ALTER TABLE public.public_enrollment_requests ADD CONSTRAINT "public_enrollment_requests_guardian_email_check" CHECK (guardian_email IS NULL OR char_length(guardian_email) <= 254);

ALTER TABLE public.public_enrollment_requests ADD CONSTRAINT "public_enrollment_requests_guardian_full_name_check" CHECK (char_length(btrim(guardian_full_name)) >= 3 AND char_length(btrim(guardian_full_name)) <= 160);

ALTER TABLE public.public_enrollment_requests ADD CONSTRAINT "public_enrollment_requests_guardian_phone_check" CHECK (char_length(btrim(guardian_phone)) >= 8 AND char_length(btrim(guardian_phone)) <= 30);

ALTER TABLE public.public_enrollment_requests ADD CONSTRAINT "public_enrollment_requests_guardian_relationship_check" CHECK (guardian_relationship = ANY (ARRAY['father'::text, 'mother'::text, 'guardian'::text]));

ALTER TABLE public.public_enrollment_requests ADD CONSTRAINT "public_enrollment_requests_message_check" CHECK (message IS NULL OR char_length(message) <= 1000);

ALTER TABLE public.public_enrollment_requests ADD CONSTRAINT "public_enrollment_requests_requested_level_check" CHECK (char_length(btrim(requested_level)) >= 2 AND char_length(btrim(requested_level)) <= 80);

ALTER TABLE public.public_enrollment_requests ADD CONSTRAINT "public_enrollment_requests_status_check" CHECK (status = ANY (ARRAY['new'::text, 'contacted'::text, 'processed'::text, 'rejected'::text]));

ALTER TABLE public.public_enrollment_requests ADD CONSTRAINT "public_enrollment_requests_student_full_name_check" CHECK (char_length(btrim(student_full_name)) >= 3 AND char_length(btrim(student_full_name)) <= 160);

ALTER TABLE public.public_enrollment_requests ADD CONSTRAINT "public_enrollment_requests_student_gender_check" CHECK (student_gender = ANY (ARRAY['male'::text, 'female'::text]));

ALTER TABLE public.public_enrollment_requests ADD CONSTRAINT "public_enrollment_student_email_valid" CHECK (student_email IS NULL OR char_length(student_email) <= 254 AND student_email ~* '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'::text);

ALTER TABLE public.public_enrollment_requests ADD CONSTRAINT "public_enrollment_requests_pkey" PRIMARY KEY (id);

ALTER TABLE public.public_enrollment_requests ADD CONSTRAINT "public_enrollment_requests_reference_key" UNIQUE (reference);

ALTER TABLE public.school_years ADD CONSTRAINT "school_years_dates_check" CHECK (ends_on > starts_on);

ALTER TABLE public.school_years ADD CONSTRAINT "school_years_pkey" PRIMARY KEY (id);

ALTER TABLE public.school_years ADD CONSTRAINT "school_years_name_key" UNIQUE (name);

ALTER TABLE public.schoolnet_school_memberships ADD CONSTRAINT "schoolnet_school_membership_revocation_consistent" CHECK (status = 'active'::text AND revoked_at IS NULL OR status = 'revoked'::text AND revoked_at IS NOT NULL);

ALTER TABLE public.schoolnet_school_memberships ADD CONSTRAINT "schoolnet_school_memberships_member_role_check" CHECK (member_role = ANY (ARRAY['school_admin'::text, 'teacher'::text, 'student'::text, 'parent'::text]));

ALTER TABLE public.schoolnet_school_memberships ADD CONSTRAINT "schoolnet_school_memberships_status_check" CHECK (status = ANY (ARRAY['active'::text, 'revoked'::text]));

ALTER TABLE public.schoolnet_school_memberships ADD CONSTRAINT "schoolnet_school_memberships_pkey" PRIMARY KEY (id);

ALTER TABLE public.schoolnet_school_memberships ADD CONSTRAINT "schoolnet_school_membership_unique" UNIQUE (school_id, user_id);

ALTER TABLE public.schoolnet_school_student_class_assignments ADD CONSTRAINT "schoolnet_s3c_student_status_consistent" CHECK (status = 'active'::text AND revoked_at IS NULL OR status = 'revoked'::text AND revoked_at IS NOT NULL);

ALTER TABLE public.schoolnet_school_student_class_assignments ADD CONSTRAINT "schoolnet_school_student_class_assignments_status_check" CHECK (status = ANY (ARRAY['active'::text, 'revoked'::text]));

ALTER TABLE public.schoolnet_school_student_class_assignments ADD CONSTRAINT "schoolnet_school_student_class_assignments_pkey" PRIMARY KEY (id);

ALTER TABLE public.schoolnet_school_student_class_assignments ADD CONSTRAINT "schoolnet_s3c_student_same_class_unique" UNIQUE (class_id, student_id);

ALTER TABLE public.schoolnet_schools ADD CONSTRAINT "schoolnet_school_code_format" CHECK (code ~ '^[A-Z0-9-]{3,24}$'::text);

ALTER TABLE public.schoolnet_schools ADD CONSTRAINT "schoolnet_school_email_length" CHECK (contact_email IS NULL OR char_length(contact_email) <= 254);

ALTER TABLE public.schoolnet_schools ADD CONSTRAINT "schoolnet_school_name_length" CHECK (char_length(btrim(name)) >= 3 AND char_length(btrim(name)) <= 160);

ALTER TABLE public.schoolnet_schools ADD CONSTRAINT "schoolnet_schools_status_check" CHECK (status = ANY (ARRAY['active'::text, 'suspended'::text]));

ALTER TABLE public.schoolnet_schools ADD CONSTRAINT "schoolnet_schools_pkey" PRIMARY KEY (id);

ALTER TABLE public.schoolnet_schools ADD CONSTRAINT "schoolnet_schools_code_key" UNIQUE (code);

ALTER TABLE public.schoolnet_student_no_email_requests ADD CONSTRAINT "no_email_activation_status_chk" CHECK (status <> 'enabled'::text OR activated_at IS NOT NULL);

ALTER TABLE public.schoolnet_student_no_email_requests ADD CONSTRAINT "no_email_complete_preparation_chk" CHECK ((status = ANY (ARRAY['reserved'::text, 'auth_created'::text, 'requires_review'::text])) OR student_auth_user_id IS NOT NULL AND student_code_hmac IS NOT NULL);

ALTER TABLE public.schoolnet_student_no_email_requests ADD CONSTRAINT "no_email_delivery_status_chk" CHECK ((status <> ALL (ARRAY['sent_declared'::text, 'enabled'::text])) OR sent_at IS NOT NULL);

ALTER TABLE public.schoolnet_student_no_email_requests ADD CONSTRAINT "no_email_technical_alias_format_chk" CHECK (technical_email = lower(btrim(technical_email)) AND length(technical_email) >= 15 AND length(technical_email) <= 254);

ALTER TABLE public.schoolnet_student_no_email_requests ADD CONSTRAINT "schoolnet_student_no_email_requests_family_phone_e164_check" CHECK (family_phone_e164 ~ '^[+][1-9][0-9]{7,14}$'::text);

ALTER TABLE public.schoolnet_student_no_email_requests ADD CONSTRAINT "schoolnet_student_no_email_requests_status_check" CHECK (status = ANY (ARRAY['reserved'::text, 'auth_created'::text, 'prepared'::text, 'sent_declared'::text, 'enabled'::text, 'requires_review'::text, 'revoked'::text]));

ALTER TABLE public.schoolnet_student_no_email_requests ADD CONSTRAINT "schoolnet_student_no_email_requests_student_code_hmac_check" CHECK (student_code_hmac IS NULL OR student_code_hmac ~ '^[0-9a-f]{64}$'::text);

ALTER TABLE public.schoolnet_student_no_email_requests ADD CONSTRAINT "schoolnet_student_no_email_requests_verification_note_check" CHECK (length(btrim(verification_note)) >= 10 AND length(btrim(verification_note)) <= 1000);

ALTER TABLE public.schoolnet_student_no_email_requests ADD CONSTRAINT "schoolnet_student_no_email_requests_pkey" PRIMARY KEY (request_id);

ALTER TABLE public.schoolnet_student_no_email_requests ADD CONSTRAINT "schoolnet_student_no_email_requests_student_auth_user_id_key" UNIQUE (student_auth_user_id);

ALTER TABLE public.schoolnet_student_no_email_requests ADD CONSTRAINT "schoolnet_student_no_email_requests_student_code_hmac_key" UNIQUE (student_code_hmac);

ALTER TABLE public.schoolnet_student_no_email_requests ADD CONSTRAINT "schoolnet_student_no_email_requests_technical_email_key" UNIQUE (technical_email);

ALTER TABLE public.student_enrollment_documents ADD CONSTRAINT "schoolnet_enrollment_docs_filename_check" CHECK (length(btrim(original_filename)) >= 1 AND length(btrim(original_filename)) <= 255);

ALTER TABLE public.student_enrollment_documents ADD CONSTRAINT "schoolnet_enrollment_docs_mime_check" CHECK (mime_type = ANY (ARRAY['application/pdf'::text, 'image/png'::text, 'image/jpeg'::text, 'image/webp'::text]));

ALTER TABLE public.student_enrollment_documents ADD CONSTRAINT "schoolnet_enrollment_docs_path_check" CHECK (split_part(storage_path, '/'::text, 1) = enrollment_id::text AND split_part(storage_path, '/'::text, 2) <> ''::text AND split_part(storage_path, '/'::text, 3) = ''::text);

ALTER TABLE public.student_enrollment_documents ADD CONSTRAINT "schoolnet_enrollment_docs_size_check" CHECK (size_bytes >= 1 AND size_bytes <= 10485760);

ALTER TABLE public.student_enrollment_documents ADD CONSTRAINT "schoolnet_enrollment_docs_type_check" CHECK (document_type = ANY (ARRAY['birth_certificate'::text, 'previous_report'::text, 'transfer_certificate'::text, 'identity_photo'::text, 'other'::text]));

ALTER TABLE public.student_enrollment_documents ADD CONSTRAINT "student_enrollment_documents_pkey" PRIMARY KEY (id);

ALTER TABLE public.student_enrollment_documents ADD CONSTRAINT "student_enrollment_documents_storage_path_key" UNIQUE (storage_path);

ALTER TABLE public.student_enrollment_events ADD CONSTRAINT "student_enrollment_events_type_check" CHECK (event_type = ANY (ARRAY['created'::text, 'class_changed'::text, 'status_changed'::text]));

ALTER TABLE public.student_enrollment_events ADD CONSTRAINT "student_enrollment_events_pkey" PRIMARY KEY (id);

ALTER TABLE public.student_enrollments ADD CONSTRAINT "student_enrollments_admission_type_check" CHECK (admission_type = ANY (ARRAY['new'::text, 'continuing'::text, 'transfer'::text, 'reentry'::text]));

ALTER TABLE public.student_enrollments ADD CONSTRAINT "student_enrollments_pkey" PRIMARY KEY (id);

ALTER TABLE public.student_enrollments ADD CONSTRAINT "student_enrollments_enrollment_number_key" UNIQUE (enrollment_number);

ALTER TABLE public.student_enrollments ADD CONSTRAINT "student_enrollments_student_year_key" UNIQUE (student_id, school_year_id);

ALTER TABLE public.submissions ADD CONSTRAINT "submissions_score_non_negative" CHECK (score IS NULL OR score >= 0::numeric);

ALTER TABLE public.submissions ADD CONSTRAINT "submissions_pkey" PRIMARY KEY (id);

ALTER TABLE public.submissions ADD CONSTRAINT "submissions_unique_attempt" UNIQUE (assessment_id, student_id);

ALTER TABLE public.assessments ADD CONSTRAINT "assessments_course_id_fkey" FOREIGN KEY (course_id) REFERENCES courses(id) ON DELETE CASCADE;

ALTER TABLE public.assessments ADD CONSTRAINT "assessments_created_by_fkey" FOREIGN KEY (created_by) REFERENCES profiles(id) ON DELETE RESTRICT;

ALTER TABLE public.assessments ADD CONSTRAINT "assessments_section_id_fkey" FOREIGN KEY (section_id) REFERENCES course_sections(id) ON DELETE SET NULL;

ALTER TABLE public.class_students ADD CONSTRAINT "class_students_class_id_fkey" FOREIGN KEY (class_id) REFERENCES classes(id) ON DELETE CASCADE;

ALTER TABLE public.class_students ADD CONSTRAINT "class_students_student_id_fkey" FOREIGN KEY (student_id) REFERENCES profiles(id) ON DELETE CASCADE;

ALTER TABLE public.class_teachers ADD CONSTRAINT "class_teachers_class_id_fkey" FOREIGN KEY (class_id) REFERENCES classes(id) ON DELETE CASCADE;

ALTER TABLE public.class_teachers ADD CONSTRAINT "class_teachers_teacher_id_fkey" FOREIGN KEY (teacher_id) REFERENCES profiles(id) ON DELETE CASCADE;

ALTER TABLE public.classes ADD CONSTRAINT "classes_level_id_fkey" FOREIGN KEY (level_id) REFERENCES levels(id) ON DELETE RESTRICT;

ALTER TABLE public.classes ADD CONSTRAINT "classes_school_id_fkey" FOREIGN KEY (school_id) REFERENCES schoolnet_schools(id) ON DELETE RESTRICT;

ALTER TABLE public.classes ADD CONSTRAINT "classes_school_year_id_fkey" FOREIGN KEY (school_year_id) REFERENCES school_years(id) ON DELETE RESTRICT;

ALTER TABLE public.course_sections ADD CONSTRAINT "course_sections_course_id_fkey" FOREIGN KEY (course_id) REFERENCES courses(id) ON DELETE CASCADE;

ALTER TABLE public.courses ADD CONSTRAINT "courses_class_id_fkey" FOREIGN KEY (class_id) REFERENCES classes(id) ON DELETE SET NULL;

ALTER TABLE public.courses ADD CONSTRAINT "courses_created_by_fkey" FOREIGN KEY (created_by) REFERENCES profiles(id) ON DELETE RESTRICT;

ALTER TABLE public.courses ADD CONSTRAINT "courses_level_id_fkey" FOREIGN KEY (level_id) REFERENCES levels(id) ON DELETE SET NULL;

ALTER TABLE public.parent_links ADD CONSTRAINT "parent_links_parent_id_fkey" FOREIGN KEY (parent_id) REFERENCES profiles(id) ON DELETE CASCADE;

ALTER TABLE public.parent_links ADD CONSTRAINT "parent_links_student_id_fkey" FOREIGN KEY (student_id) REFERENCES profiles(id) ON DELETE CASCADE;

ALTER TABLE public.profiles ADD CONSTRAINT "profiles_id_fkey" FOREIGN KEY (id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE public.public_enrollment_requests ADD CONSTRAINT "public_enrollment_requests_reviewed_by_fkey" FOREIGN KEY (reviewed_by) REFERENCES profiles(id);

ALTER TABLE public.schoolnet_school_memberships ADD CONSTRAINT "schoolnet_school_memberships_assigned_by_fkey" FOREIGN KEY (assigned_by) REFERENCES profiles(id) ON DELETE RESTRICT;

ALTER TABLE public.schoolnet_school_memberships ADD CONSTRAINT "schoolnet_school_memberships_school_id_fkey" FOREIGN KEY (school_id) REFERENCES schoolnet_schools(id) ON DELETE RESTRICT;

ALTER TABLE public.schoolnet_school_memberships ADD CONSTRAINT "schoolnet_school_memberships_user_id_fkey" FOREIGN KEY (user_id) REFERENCES profiles(id) ON DELETE RESTRICT;

ALTER TABLE public.schoolnet_school_student_class_assignments ADD CONSTRAINT "schoolnet_school_student_class_assignments_assigned_by_fkey" FOREIGN KEY (assigned_by) REFERENCES profiles(id) ON DELETE RESTRICT;

ALTER TABLE public.schoolnet_school_student_class_assignments ADD CONSTRAINT "schoolnet_school_student_class_assignments_class_id_fkey" FOREIGN KEY (class_id) REFERENCES classes(id) ON DELETE RESTRICT;

ALTER TABLE public.schoolnet_school_student_class_assignments ADD CONSTRAINT "schoolnet_school_student_class_assignments_school_id_fkey" FOREIGN KEY (school_id) REFERENCES schoolnet_schools(id) ON DELETE RESTRICT;

ALTER TABLE public.schoolnet_school_student_class_assignments ADD CONSTRAINT "schoolnet_school_student_class_assignments_school_year_id_fkey" FOREIGN KEY (school_year_id) REFERENCES school_years(id) ON DELETE RESTRICT;

ALTER TABLE public.schoolnet_school_student_class_assignments ADD CONSTRAINT "schoolnet_school_student_class_assignments_student_id_fkey" FOREIGN KEY (student_id) REFERENCES profiles(id) ON DELETE RESTRICT;

ALTER TABLE public.schoolnet_schools ADD CONSTRAINT "schoolnet_schools_created_by_fkey" FOREIGN KEY (created_by) REFERENCES profiles(id) ON DELETE RESTRICT;

ALTER TABLE public.schoolnet_student_no_email_requests ADD CONSTRAINT "schoolnet_student_no_email_requests_last_action_by_fkey" FOREIGN KEY (last_action_by) REFERENCES profiles(id) ON DELETE RESTRICT;

ALTER TABLE public.schoolnet_student_no_email_requests ADD CONSTRAINT "schoolnet_student_no_email_requests_parent_id_fkey" FOREIGN KEY (parent_id) REFERENCES profiles(id) ON DELETE RESTRICT;

ALTER TABLE public.schoolnet_student_no_email_requests ADD CONSTRAINT "schoolnet_student_no_email_requests_prepared_by_fkey" FOREIGN KEY (prepared_by) REFERENCES profiles(id) ON DELETE RESTRICT;

ALTER TABLE public.schoolnet_student_no_email_requests ADD CONSTRAINT "schoolnet_student_no_email_requests_request_id_fkey" FOREIGN KEY (request_id) REFERENCES public_enrollment_requests(id) ON DELETE RESTRICT;

ALTER TABLE public.schoolnet_student_no_email_requests ADD CONSTRAINT "schoolnet_student_no_email_requests_student_auth_user_id_fkey" FOREIGN KEY (student_auth_user_id) REFERENCES auth.users(id) ON DELETE RESTRICT;

ALTER TABLE public.student_enrollment_documents ADD CONSTRAINT "student_enrollment_documents_enrollment_id_fkey" FOREIGN KEY (enrollment_id) REFERENCES student_enrollments(id) ON DELETE RESTRICT;

ALTER TABLE public.student_enrollment_documents ADD CONSTRAINT "student_enrollment_documents_uploaded_by_fkey" FOREIGN KEY (uploaded_by) REFERENCES auth.users(id);

ALTER TABLE public.student_enrollment_events ADD CONSTRAINT "student_enrollment_events_actor_id_fkey" FOREIGN KEY (actor_id) REFERENCES profiles(id) ON DELETE SET NULL;

ALTER TABLE public.student_enrollment_events ADD CONSTRAINT "student_enrollment_events_enrollment_id_fkey" FOREIGN KEY (enrollment_id) REFERENCES student_enrollments(id) ON DELETE CASCADE;

ALTER TABLE public.student_enrollment_events ADD CONSTRAINT "student_enrollment_events_from_class_id_fkey" FOREIGN KEY (from_class_id) REFERENCES classes(id) ON DELETE SET NULL;

ALTER TABLE public.student_enrollment_events ADD CONSTRAINT "student_enrollment_events_to_class_id_fkey" FOREIGN KEY (to_class_id) REFERENCES classes(id) ON DELETE SET NULL;

ALTER TABLE public.student_enrollments ADD CONSTRAINT "student_enrollments_class_id_fkey" FOREIGN KEY (class_id) REFERENCES classes(id) ON DELETE RESTRICT;

ALTER TABLE public.student_enrollments ADD CONSTRAINT "student_enrollments_created_by_fkey" FOREIGN KEY (created_by) REFERENCES profiles(id) ON DELETE SET NULL;

ALTER TABLE public.student_enrollments ADD CONSTRAINT "student_enrollments_school_year_id_fkey" FOREIGN KEY (school_year_id) REFERENCES school_years(id) ON DELETE RESTRICT;

ALTER TABLE public.student_enrollments ADD CONSTRAINT "student_enrollments_student_id_fkey" FOREIGN KEY (student_id) REFERENCES profiles(id) ON DELETE CASCADE;

ALTER TABLE public.student_enrollments ADD CONSTRAINT "student_enrollments_updated_by_fkey" FOREIGN KEY (updated_by) REFERENCES profiles(id) ON DELETE SET NULL;

ALTER TABLE public.submissions ADD CONSTRAINT "submissions_assessment_id_fkey" FOREIGN KEY (assessment_id) REFERENCES assessments(id) ON DELETE CASCADE;

ALTER TABLE public.submissions ADD CONSTRAINT "submissions_student_id_fkey" FOREIGN KEY (student_id) REFERENCES profiles(id) ON DELETE CASCADE;

CREATE INDEX idx_assessments_course_id ON public.assessments USING btree (course_id);

CREATE INDEX idx_assessments_created_by ON public.assessments USING btree (created_by);

CREATE INDEX idx_assessments_section_id ON public.assessments USING btree (section_id);

CREATE INDEX idx_assessments_status ON public.assessments USING btree (status);

CREATE INDEX idx_assessments_type ON public.assessments USING btree (type);

CREATE INDEX idx_class_students_class_id ON public.class_students USING btree (class_id);

CREATE INDEX idx_class_students_student_id ON public.class_students USING btree (student_id);

CREATE INDEX idx_class_teachers_teacher_id ON public.class_teachers USING btree (teacher_id);

CREATE UNIQUE INDEX classes_legacy_level_name_year_idx ON public.classes USING btree (level_id, name, school_year) WHERE (learning_context = 'legacy_unclassified'::text);

CREATE UNIQUE INDEX classes_legacy_name_year_id_idx ON public.classes USING btree (lower(name), school_year_id) WHERE ((learning_context = 'legacy_unclassified'::text) AND (school_year_id IS NOT NULL));

CREATE INDEX classes_school_filter_idx ON public.classes USING btree (school_id, school_year_id, level_id) WHERE (learning_context = 'school'::text);

CREATE UNIQUE INDEX classes_school_unique_name_year_idx ON public.classes USING btree (school_id, lower(name), school_year_id) WHERE (learning_context = 'school'::text);

CREATE INDEX idx_classes_level_id ON public.classes USING btree (level_id);

CREATE INDEX idx_classes_name_school_year ON public.classes USING btree (name, school_year);

CREATE INDEX idx_classes_school_year ON public.classes USING btree (school_year);

CREATE INDEX idx_classes_school_year_id ON public.classes USING btree (school_year_id);

CREATE INDEX idx_course_sections_course_id ON public.course_sections USING btree (course_id);

CREATE INDEX idx_courses_class_id ON public.courses USING btree (class_id);

CREATE INDEX idx_courses_created_by ON public.courses USING btree (created_by);

CREATE INDEX idx_courses_level_id ON public.courses USING btree (level_id);

CREATE INDEX idx_courses_status ON public.courses USING btree (status);

CREATE INDEX idx_parent_links_parent_id ON public.parent_links USING btree (parent_id);

CREATE INDEX idx_parent_links_student_id ON public.parent_links USING btree (student_id);

CREATE INDEX idx_profiles_role ON public.profiles USING btree (role);

CREATE INDEX public_enrollment_requests_date_idx ON public.public_enrollment_requests USING btree (submitted_at DESC);

CREATE INDEX public_enrollment_requests_status_idx ON public.public_enrollment_requests USING btree (status, submitted_at DESC);

CREATE INDEX idx_school_years_is_current ON public.school_years USING btree (is_current);

CREATE UNIQUE INDEX idx_school_years_only_one_current ON public.school_years USING btree (is_current) WHERE (is_current = true);

CREATE INDEX schoolnet_school_memberships_by_school_role ON public.schoolnet_school_memberships USING btree (school_id, member_role) WHERE (status = 'active'::text);

CREATE INDEX schoolnet_school_memberships_by_user ON public.schoolnet_school_memberships USING btree (user_id, school_id) WHERE (status = 'active'::text);

CREATE INDEX schoolnet_s3c_student_class_list ON public.schoolnet_school_student_class_assignments USING btree (school_id, class_id);

CREATE UNIQUE INDEX schoolnet_s3c_student_one_class_per_school_year ON public.schoolnet_school_student_class_assignments USING btree (school_id, school_year_id, student_id) WHERE (status = 'active'::text);

CREATE INDEX schoolnet_student_no_email_parent_idx ON public.schoolnet_student_no_email_requests USING btree (parent_id);

CREATE INDEX idx_student_enrollment_documents_enrollment ON public.student_enrollment_documents USING btree (enrollment_id, created_at DESC);

CREATE INDEX idx_student_enrollment_events_enrollment ON public.student_enrollment_events USING btree (enrollment_id, created_at DESC);

CREATE INDEX idx_student_enrollments_class ON public.student_enrollments USING btree (class_id);

CREATE INDEX idx_student_enrollments_school_year ON public.student_enrollments USING btree (school_year_id);

CREATE INDEX idx_student_enrollments_status ON public.student_enrollments USING btree (status);

CREATE INDEX idx_student_enrollments_student ON public.student_enrollments USING btree (student_id);

CREATE INDEX idx_student_enrollments_year_class_status ON public.student_enrollments USING btree (school_year_id, class_id, status);

CREATE INDEX idx_submissions_assessment_id ON public.submissions USING btree (assessment_id);

CREATE INDEX idx_submissions_student_id ON public.submissions USING btree (student_id);

CREATE OR REPLACE FUNCTION public.admin_set_current_school_year(p_school_year_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_year_name text;
  v_already_current boolean;
begin
  -- Sécurité : seuls les administrateurs authentifiés peuvent agir.
  if auth.uid() is null then
    raise exception 'Vous devez être authentifié.';
  end if;

  if not public.is_admin() then
    raise exception 'Cette opération est réservée aux administrateurs.';
  end if;

  -- Verrouille la table pendant le changement d'année active.
  -- Cela évite deux activations concurrentes.
  lock table public.school_years
    in share row exclusive mode;

  -- Vérifie que l'année demandée existe.
  select
    sy.name,
    sy.is_current
  into
    v_year_name,
    v_already_current
  from public.school_years sy
  where sy.id = p_school_year_id;

  if not found then
    raise exception 'Année scolaire introuvable.';
  end if;

  -- Si elle est déjà active, aucune modification inutile.
  if v_already_current then
    return jsonb_build_object(
      'school_year_id', p_school_year_id,
      'school_year_name', v_year_name,
      'is_current', true,
      'changed', false
    );
  end if;

  -- Les deux modifications font partie de la même transaction.
  update public.school_years
  set is_current = false
  where is_current = true
    and id <> p_school_year_id;

  update public.school_years
  set is_current = true
  where id = p_school_year_id;

  return jsonb_build_object(
    'school_year_id', p_school_year_id,
    'school_year_name', v_year_name,
    'is_current', true,
    'changed', true
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_set_student_enrollment_status(p_enrollment_id uuid, p_status text, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_student_id uuid;
  v_class_id uuid;
  v_school_year_id uuid;
  v_is_current_year boolean := false;
  v_admission_type text;
  v_previous_school text;
  v_notes text;
  v_current_class_name text;
  v_status public.student_enrollment_status;
begin
  if not public.is_admin() then
    raise exception 'Accès refusé.';
  end if;

  if p_status is null or p_status not in (
    'draft', 'active', 'withdrawn', 'completed', 'cancelled'
  ) then
    raise exception 'Statut d''inscription invalide.';
  end if;

  v_status := p_status::public.student_enrollment_status;

  select
    se.student_id,
    se.class_id,
    se.school_year_id,
    sy.is_current,
    se.admission_type,
    se.previous_school,
    se.notes
  into
    v_student_id,
    v_class_id,
    v_school_year_id,
    v_is_current_year,
    v_admission_type,
    v_previous_school,
    v_notes
  from public.student_enrollments se
  join public.school_years sy
    on sy.id = se.school_year_id
  where se.id = p_enrollment_id
  for update of se;

  if not found then
    raise exception 'Dossier d''inscription introuvable.';
  end if;

  if v_status = 'active' and not coalesce(v_is_current_year, false) then
    raise exception
      'Impossible d''activer une inscription d''une année scolaire non courante.';
  end if;

  -- Ne pas effacer une note existante lorsque p_note est absent.
  if p_note is not null then
    v_notes := p_note;
  end if;

  update public.student_enrollments se
  set
    status = v_status,
    notes = v_notes
  where se.id = p_enrollment_id;

  if v_status = 'active' then
    -- L'upsert synchronise la table historique class_students,
    -- sans remplacer la date d'inscription preexistante.
    perform public.admin_upsert_student_enrollment(
      p_student_id => v_student_id,
      p_class_id => v_class_id,
      p_enrolled_on => current_date,
      p_admission_type => coalesce(v_admission_type, 'continuing'),
      p_previous_school => v_previous_school,
      p_notes => v_notes
    );
  elsif v_status in ('draft', 'withdrawn', 'cancelled') then
    -- Un statut inactif ne doit plus constituer une affectation de classe.
    delete from public.class_students
    where student_id = v_student_id
      and class_id = v_class_id;
  end if;

  -- Si l'annee scolaire est courante, ne pas effacer arbitrairement
  -- le profil lorsqu'une autre affectation courante subsiste.
  if coalesce(v_is_current_year, false) then
    select c.name
    into v_current_class_name
    from public.class_students cs
    join public.classes c
      on c.id = cs.class_id
    join public.school_years sy
      on (
        sy.id = c.school_year_id
        or (
          c.school_year_id is null
          and sy.name = c.school_year
        )
      )
    where cs.student_id = v_student_id
      and sy.is_current = true
    order by cs.created_at desc, c.name
    limit 1;

    update public.profiles
    set class_name = v_current_class_name
    where id = v_student_id;
  end if;

  return jsonb_build_object(
    'enrollment_id', p_enrollment_id,
    'student_id', v_student_id,
    'class_id', v_class_id,
    'status', v_status::text
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_upsert_student_enrollment(p_student_id uuid, p_class_id uuid, p_enrolled_on date DEFAULT CURRENT_DATE, p_admission_type text DEFAULT 'continuing'::text, p_previous_school text DEFAULT NULL::text, p_notes text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_student_name text;

  v_class_name text;

  v_school_year_id uuid;
  v_school_year_name text;
  v_is_current_year boolean;

  v_enrollment_id uuid;
  v_enrollment_number text;

  v_previous_class_id uuid;
  v_previous_class_name text;

  v_target_status
    public.student_enrollment_status;
begin

  if not public.is_admin() then
    raise exception
      'Accès refusé.';
  end if;


  if p_admission_type not in (
    'new',
    'continuing',
    'transfer',
    'reentry'
  ) then
    raise exception
      'Type d''admission invalide.';
  end if;


  -- ----------------------------------------------------------
  -- Apprenant
  -- ----------------------------------------------------------

  select p.full_name
  into v_student_name
  from public.profiles p
  where p.id = p_student_id
    and p.role::text = 'student';

  if not found then
    raise exception
      'Apprenant introuvable.';
  end if;


  -- ----------------------------------------------------------
  -- Classe + année scolaire
  -- ----------------------------------------------------------

  select
    c.name,
    sy.id,
    sy.name,
    sy.is_current
  into
    v_class_name,
    v_school_year_id,
    v_school_year_name,
    v_is_current_year
  from public.classes c

  join public.school_years sy
    on (
      sy.id = c.school_year_id
      or (
        c.school_year_id is null
        and sy.name = c.school_year
      )
    )

  where c.id = p_class_id;

  if not found then
    raise exception
      'Classe ou année scolaire introuvable.';
  end if;


  v_target_status :=
    case
      when v_is_current_year
        then 'active'
          ::public.student_enrollment_status
      else 'completed'
          ::public.student_enrollment_status
    end;


  -- ----------------------------------------------------------
  -- Dossier existant ?
  -- ----------------------------------------------------------

  select
    se.id,
    se.class_id
  into
    v_enrollment_id,
    v_previous_class_id
  from public.student_enrollments se
  where se.student_id = p_student_id
    and se.school_year_id = v_school_year_id;


  if found then

    if v_previous_class_id
       is distinct from
       p_class_id
    then

      select c.name
      into v_previous_class_name
      from public.classes c
      where c.id = v_previous_class_id;

    end if;


    update public.student_enrollments se
    set
      class_id = p_class_id,
      status = v_target_status,
      admission_type = p_admission_type,
      previous_school = p_previous_school,
      notes = p_notes
    where se.id = v_enrollment_id
    returning
      se.enrollment_number
    into
      v_enrollment_number;

  else

    insert into public.student_enrollments (
      student_id,
      school_year_id,
      class_id,
      status,
      enrolled_on,
      admission_type,
      previous_school,
      notes
    )
    values (
      p_student_id,
      v_school_year_id,
      p_class_id,
      v_target_status,
      coalesce(
        p_enrolled_on,
        current_date
      ),
      p_admission_type,
      p_previous_school,
      p_notes
    )
    returning
      id,
      enrollment_number
    into
      v_enrollment_id,
      v_enrollment_number;

  end if;


  -- ----------------------------------------------------------
  -- Synchronisation class_students
  -- Une seule classe par apprenant / année
  -- ----------------------------------------------------------

  delete from public.class_students cs
  using public.classes c
  where cs.class_id = c.id
    and cs.student_id = p_student_id
    and (
      c.school_year_id = v_school_year_id
      or (
        c.school_year_id is null
        and c.school_year = v_school_year_name
      )
    )
    and cs.class_id <> p_class_id;


  insert into public.class_students (
    class_id,
    student_id
  )
  values (
    p_class_id,
    p_student_id
  )
  on conflict do nothing;


  -- ----------------------------------------------------------
  -- Classe courante du profil
  -- ----------------------------------------------------------

  if v_is_current_year then

    update public.profiles
    set class_name = v_class_name
    where id = p_student_id;

  end if;


  return jsonb_build_object(
    'enrollment_id',
      v_enrollment_id,

    'enrollment_number',
      v_enrollment_number,

    'student_id',
      p_student_id,

    'student_name',
      coalesce(
        v_student_name,
        'Apprenant'
      ),

    'class_id',
      p_class_id,

    'class_name',
      v_class_name,

    'school_year_id',
      v_school_year_id,

    'school_year',
      v_school_year_name,

    'previous_class',
      v_previous_class_name,

    'transferred',
      v_previous_class_id is not null
      and v_previous_class_id <> p_class_id,

    'status',
      v_target_status::text
  );

end;
$function$;

CREATE OR REPLACE FUNCTION public.ensure_student_single_class_per_school_year()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_school_year text;
  v_role text;
  v_has_conflict boolean;
begin
  select c.school_year
  into v_school_year
  from public.classes c
  where c.id = new.class_id;

  if v_school_year is null then
    raise exception 'Classe introuvable.';
  end if;

  select p.role::text
  into v_role
  from public.profiles p
  where p.id = new.student_id;

  if v_role is null then
    raise exception 'Profil apprenant introuvable.';
  end if;

  if v_role <> 'student' then
    raise exception 'Seul un profil apprenant peut être affecté à une classe.';
  end if;

  if tg_op = 'UPDATE' then
    select exists (
      select 1
      from public.class_students cs
      join public.classes c
        on c.id = cs.class_id
      where cs.student_id = new.student_id
        and c.school_year = v_school_year
        and cs.class_id <> new.class_id
        and not (
          cs.class_id = old.class_id
          and cs.student_id = old.student_id
        )
    )
    into v_has_conflict;
  else
    select exists (
      select 1
      from public.class_students cs
      join public.classes c
        on c.id = cs.class_id
      where cs.student_id = new.student_id
        and c.school_year = v_school_year
        and cs.class_id <> new.class_id
    )
    into v_has_conflict;
  end if;

  if v_has_conflict then
    raise exception
      'Cet apprenant est déjà affecté à une autre classe pour l''année scolaire %.',
      v_school_year;
  end if;

  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_admin_student_enrollments(p_school_year_id uuid DEFAULT NULL::uuid, p_class_id uuid DEFAULT NULL::uuid, p_status text DEFAULT NULL::text, p_search text DEFAULT NULL::text)
 RETURNS TABLE(enrollment_id uuid, enrollment_number text, student_id uuid, student_name text, school_year_id uuid, school_year_name text, class_id uuid, class_name text, status text, enrolled_on date, admission_type text, previous_school text, notes text, created_at timestamp with time zone, updated_at timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin

  if not public.is_admin() then
    raise exception
      'Accès refusé.';
  end if;


  return query

  select
    se.id,
    se.enrollment_number,

    se.student_id,
    p.full_name,

    se.school_year_id,
    sy.name,

    se.class_id,
    c.name,

    se.status::text,

    se.enrolled_on,
    se.admission_type,
    se.previous_school,
    se.notes,

    se.created_at,
    se.updated_at

  from public.student_enrollments se

  join public.profiles p
    on p.id = se.student_id

  join public.school_years sy
    on sy.id = se.school_year_id

  join public.classes c
    on c.id = se.class_id

  where
    (
      p_school_year_id is null
      or se.school_year_id =
         p_school_year_id
    )

    and (
      p_class_id is null
      or se.class_id =
         p_class_id
    )

    and (
      p_status is null
      or se.status::text =
         p_status
    )

    and (
      p_search is null
      or btrim(p_search) = ''
      or p.full_name ilike
         '%' || btrim(p_search) || '%'
      or se.enrollment_number ilike
         '%' || btrim(p_search) || '%'
      or c.name ilike
         '%' || btrim(p_search) || '%'
    )

  order by
    sy.starts_on desc,
    c.name,
    p.full_name;

end;
$function$;

CREATE OR REPLACE FUNCTION public.is_admin()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(public.get_my_role() = 'admin'::public.user_role, false)
$function$;

CREATE OR REPLACE FUNCTION public.log_student_enrollment_event()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin

  if tg_op = 'INSERT' then

    insert into
      public.student_enrollment_events (
        enrollment_id,
        event_type,
        to_class_id,
        to_status,
        actor_id
      )
    values (
      new.id,
      'created',
      new.class_id,
      new.status,
      auth.uid()
    );

    return new;

  end if;


  if old.class_id
     is distinct from
     new.class_id
  then

    insert into
      public.student_enrollment_events (
        enrollment_id,
        event_type,
        from_class_id,
        to_class_id,
        from_status,
        to_status,
        actor_id
      )
    values (
      new.id,
      'class_changed',
      old.class_id,
      new.class_id,
      old.status,
      new.status,
      auth.uid()
    );

  end if;


  if old.status
     is distinct from
     new.status
  then

    insert into
      public.student_enrollment_events (
        enrollment_id,
        event_type,
        from_class_id,
        to_class_id,
        from_status,
        to_status,
        actor_id
      )
    values (
      new.id,
      'status_changed',
      old.class_id,
      new.class_id,
      old.status,
      new.status,
      auth.uid()
    );

  end if;


  return new;

end;
$function$;

CREATE OR REPLACE FUNCTION public.prepare_student_enrollment()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_student_role text;

  v_class_school_year_id uuid;
  v_class_school_year_name text;

  v_school_year_name text;
  v_year_code text;
begin

  -- ----------------------------------------------------------
  -- Vérifier que le profil est bien un apprenant
  -- ----------------------------------------------------------

  select p.role::text
  into v_student_role
  from public.profiles p
  where p.id = new.student_id;

  if not found
     or v_student_role <> 'student'
  then
    raise exception
      'Le profil sélectionné n''est pas un apprenant.';
  end if;


  -- ----------------------------------------------------------
  -- Année scolaire cible
  -- ----------------------------------------------------------

  select sy.name
  into v_school_year_name
  from public.school_years sy
  where sy.id = new.school_year_id;

  if not found then
    raise exception
      'Année scolaire introuvable.';
  end if;


  -- ----------------------------------------------------------
  -- Classe cible
  -- ----------------------------------------------------------

  select
    c.school_year_id,
    c.school_year
  into
    v_class_school_year_id,
    v_class_school_year_name
  from public.classes c
  where c.id = new.class_id;

  if not found then
    raise exception
      'Classe introuvable.';
  end if;


  -- ----------------------------------------------------------
  -- Cohérence classe / année scolaire
  -- ----------------------------------------------------------

  if v_class_school_year_id is not null then

    if v_class_school_year_id <> new.school_year_id then
      raise exception
        'La classe sélectionnée ne correspond pas à l''année scolaire du dossier.';
    end if;

  else

    if v_class_school_year_name
       is distinct from
       v_school_year_name
    then
      raise exception
        'La classe sélectionnée ne correspond pas à l''année scolaire du dossier.';
    end if;

  end if;


  -- ----------------------------------------------------------
  -- Numéro d'inscription automatique
  -- Exemple : INS-2026-000001
  -- ----------------------------------------------------------

  if new.enrollment_number is null
     or btrim(new.enrollment_number) = ''
  then

    v_year_code :=
      substring(
        v_school_year_name
        from '([0-9]{4})'
      );

    if v_year_code is null then
      v_year_code :=
        to_char(current_date, 'YYYY');
    end if;

    new.enrollment_number :=
      'INS-' ||
      v_year_code ||
      '-' ||
      lpad(
        nextval(
          'public.student_enrollment_number_seq'::regclass
        )::text,
        6,
        '0'
      );

  end if;


  -- ----------------------------------------------------------
  -- Métadonnées
  -- ----------------------------------------------------------

  if tg_op = 'INSERT' then

    new.created_at :=
      coalesce(
        new.created_at,
        now()
      );

    if new.created_by is null then
      new.created_by := auth.uid();
    end if;

  end if;

  new.updated_at := now();

  if auth.uid() is not null then
    new.updated_by := auth.uid();
  end if;


  return new;

end;
$function$;

CREATE OR REPLACE FUNCTION public.protect_profile_sensitive_fields()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin

  /*
   * La restriction concerne les modifications réalisées
   * par un utilisateur authentifié sur son propre profil.
   *
   * Les opérations administratives exécutées côté serveur /
   * SQL restent possibles.
   */

  if auth.uid() is not null
     and auth.uid() = old.id then

    if new.role is distinct from old.role then
      raise exception
        'Le rôle du profil ne peut pas être modifié par cet utilisateur.';
    end if;

    if new.child_ids is distinct from old.child_ids then
      raise exception
        'Les enfants liés au compte parent ne peuvent pas être modifiés par cet utilisateur.';
    end if;

  end if;

  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.set_updated_at()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
begin
  new.updated_at = now();
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.validate_class_student_role()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
declare
  v_role public.user_role;
begin
  select role into v_role from public.profiles where id = new.student_id;
  if v_role is distinct from 'student'::public.user_role then
    raise exception 'class_students.student_id must reference a profile with role=student';
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.validate_class_teacher_role()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
declare
  v_role public.user_role;
begin
  select role into v_role from public.profiles where id = new.teacher_id;
  if v_role is distinct from 'teacher'::public.user_role then
    raise exception 'class_teachers.teacher_id must reference a profile with role=teacher';
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION schoolnet_private.validate_s3c_assignment()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
DECLARE v_user uuid;v_role text;
BEGIN
  IF TG_TABLE_NAME='schoolnet_school_student_class_assignments' THEN
    v_user:=NEW.student_id; v_role:='student';
    IF TG_OP='UPDATE' AND (
      NEW.school_id IS DISTINCT FROM OLD.school_id OR
      NEW.class_id IS DISTINCT FROM OLD.class_id OR
      NEW.school_year_id IS DISTINCT FROM OLD.school_year_id OR
      NEW.student_id IS DISTINCT FROM OLD.student_id
    ) THEN
      RAISE EXCEPTION 'S3-C : identite de l''affectation eleve immuable.' USING ERRCODE='22023';
    END IF;
  ELSIF TG_TABLE_NAME='schoolnet_school_teacher_subject_assignments' THEN
    v_user:=NEW.teacher_id;v_role:='teacher';
    IF TG_OP='UPDATE' AND (
      NEW.school_id IS DISTINCT FROM OLD.school_id OR
      NEW.class_id IS DISTINCT FROM OLD.class_id OR
      NEW.school_year_id IS DISTINCT FROM OLD.school_year_id OR
      NEW.teacher_id IS DISTINCT FROM OLD.teacher_id OR
      NEW.subject_id IS DISTINCT FROM OLD.subject_id
    ) THEN
      RAISE EXCEPTION 'S3-C : identite de l''affectation enseignant immuable.' USING ERRCODE='22023';
    END IF;
    IF (TG_OP='INSERT' OR (TG_OP='UPDATE' AND NEW.status='active' AND OLD.status<>'active'))
      AND NOT EXISTS (
        SELECT 1 FROM public.academic_subjects
        WHERE id=NEW.subject_id AND is_active=true
      ) THEN
      RAISE EXCEPTION 'S3-C : matiere inactive.' USING ERRCODE='22023';
    END IF;
  ELSE
    RAISE EXCEPTION 'S3-C : table d''affectation inconnue.' USING ERRCODE='42501';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.classes c
    JOIN public.schoolnet_schools s ON s.id=c.school_id AND s.status='active'
    WHERE c.id=NEW.class_id AND c.school_id=NEW.school_id
      AND c.school_year_id=NEW.school_year_id AND c.learning_context='school'
  ) THEN
    RAISE EXCEPTION 'S3-C : classe officielle et annee incompatibles.'
      USING ERRCODE='22023';
  END IF;

  IF TG_OP='INSERT' OR (TG_OP='UPDATE' AND NEW.status='active' AND OLD.status<>'active') THEN
    IF NOT EXISTS (
      SELECT 1 FROM public.schoolnet_school_memberships m
      JOIN public.profiles p ON p.id=m.user_id AND p.role::text=v_role
      WHERE m.school_id=NEW.school_id AND m.user_id=v_user
        AND m.member_role=v_role AND m.status='active'
    ) THEN
      RAISE EXCEPTION 'S3-C : affiliation de membre inactive ou non autorisee.'
        USING ERRCODE='42501';
    END IF;
  END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION schoolnet_student_private.guard_no_email_child_ids()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
BEGIN
 IF NEW.child_ids IS DISTINCT FROM OLD.child_ids
    AND EXISTS (
      SELECT 1 FROM public.schoolnet_student_no_email_requests i
      WHERE i.student_auth_user_id=ANY(COALESCE(NEW.child_ids, ARRAY[]::uuid[]))
        AND NOT (i.student_auth_user_id=ANY(COALESCE(OLD.child_ids, ARRAY[]::uuid[])))
        AND (i.status<>'enabled' OR i.activated_at IS NULL)
    )
 THEN
   RAISE EXCEPTION 'Unactivated no-email student cannot be added to child_ids'
     USING ERRCODE='23514';
 END IF;
 RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_upsert_student_enrollment_with_gender(p_student_id uuid, p_class_id uuid, p_enrolled_on date, p_admission_type text, p_previous_school text, p_notes text, p_gender text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_gender text;
  v_result jsonb;
begin
  if not public.is_admin() then
    raise exception 'Acces refuse.';
  end if;

  v_gender := lower(btrim(coalesce(p_gender, '')));
  if v_gender not in ('male', 'female') then
    raise exception 'Genre invalide : choisissez Masculin ou Feminin.';
  end if;

  -- L'appel au backend existant preserve le dossier, sa numerotation,
  -- les controles de classe/annee, les affectations et l'historique.
  v_result := public.admin_upsert_student_enrollment(
    p_student_id => p_student_id,
    p_class_id => p_class_id,
    p_enrolled_on => p_enrolled_on,
    p_admission_type => p_admission_type,
    p_previous_school => p_previous_school,
    p_notes => p_notes
  );

  update public.profiles
  set gender = v_gender
  where id = p_student_id
    and role::text = 'student';

  if not found then
    raise exception 'Profil apprenant introuvable.';
  end if;

  return v_result || jsonb_build_object('gender', v_gender);
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_admin_student_enrollment_history(p_enrollment_id uuid)
 RETURNS TABLE(event_id uuid, event_type text, from_class_id uuid, from_class_name text, to_class_id uuid, to_class_name text, from_status text, to_status text, note text, actor_id uuid, actor_name text, created_at timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin

  if not public.is_admin() then
    raise exception
      'Accès refusé.';
  end if;


  return query

  select
    e.id,
    e.event_type,

    e.from_class_id,
    fc.name,

    e.to_class_id,
    tc.name,

    e.from_status::text,
    e.to_status::text,

    e.note,

    e.actor_id,
    p.full_name,

    e.created_at

  from public.student_enrollment_events e

  left join public.classes fc
    on fc.id = e.from_class_id

  left join public.classes tc
    on tc.id = e.to_class_id

  left join public.profiles p
    on p.id = e.actor_id

  where e.enrollment_id =
    p_enrollment_id

  order by
    e.created_at desc;

end;
$function$;

CREATE OR REPLACE FUNCTION public.get_my_role()
 RETURNS user_role
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select p.role
  from public.profiles p
  where p.id = auth.uid()
$function$;

CREATE OR REPLACE FUNCTION public.is_linked_parent_of(student_uuid uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select
    public.is_parent()
    and exists (
      select 1
      from public.parent_links pl
      where pl.parent_id = auth.uid()
        and pl.student_id = student_uuid
    );
$function$;

CREATE OR REPLACE FUNCTION public.parent_can_read_child(p_child_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select public.is_linked_parent_of(p_child_id);
$function$;

CREATE OR REPLACE FUNCTION public.teacher_can_read_student_profile(p_student_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select
    public.is_teacher()
    and exists (
      select 1
      from public.class_students cs
      join public.class_teachers ct
        on ct.class_id = cs.class_id
      where cs.student_id = p_student_id
        and ct.teacher_id = auth.uid()
    );
$function$;

CREATE OR REPLACE FUNCTION schoolnet_private.is_school_admin_for(p_school_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
  SELECT COALESCE(
    EXISTS(
      SELECT 1 FROM public.schoolnet_school_memberships m
      JOIN public.schoolnet_schools s ON s.id=m.school_id
      JOIN public.profiles p ON p.id=m.user_id
      WHERE m.user_id=auth.uid()
        AND m.school_id=p_school_id
        AND m.member_role='school_admin'
        AND m.status='active' AND s.status='active'
        AND p.role::text='school_admin'
    ),false
  );
$function$;

CREATE OR REPLACE FUNCTION public.handle_new_user()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
AS $function$
begin
  insert into public.profiles (id, role, full_name)
  values (new.id, 'student', null)
  on conflict (id) do nothing;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.is_parent()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(public.get_my_role() = 'parent'::public.user_role, false)
$function$;

CREATE OR REPLACE FUNCTION public.is_teacher()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(public.get_my_role() = 'teacher'::public.user_role, false)
$function$;

CREATE OR REPLACE FUNCTION schoolnet_private.is_active_school_member(p_school_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
  SELECT COALESCE(
    EXISTS(
      SELECT 1 FROM public.schoolnet_school_memberships m
      JOIN public.schoolnet_schools s ON s.id=m.school_id
      WHERE m.user_id=auth.uid()
        AND m.school_id=p_school_id
        AND m.status='active' AND s.status='active'
    ),false
  );
$function$;

CREATE OR REPLACE FUNCTION schoolnet_private.validate_school_membership()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
DECLARE v_role text;
BEGIN
  SELECT p.role::text INTO v_role FROM public.profiles p WHERE p.id=NEW.user_id;
  IF v_role IS NULL OR v_role<>NEW.member_role THEN
    RAISE EXCEPTION 'Le role dans l etablissement doit correspondre au role du compte.';
  END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION schoolnet_student_private.guard_no_email_parent_links()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
BEGIN
 IF EXISTS (
   SELECT 1 FROM public.schoolnet_student_no_email_requests i
   WHERE i.student_auth_user_id=NEW.student_id
     AND (i.status<>'enabled' OR i.activated_at IS NULL)
 ) THEN
   RAISE EXCEPTION 'Unactivated no-email student cannot be linked'
     USING ERRCODE='23514';
 END IF;
 RETURN NEW;
END;
$function$;

CREATE TRIGGER trg_assessments_set_updated_at BEFORE UPDATE ON assessments FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TRIGGER trg_class_students_set_updated_at BEFORE UPDATE ON class_students FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TRIGGER trg_class_students_single_class_per_year BEFORE INSERT OR UPDATE OF class_id, student_id ON class_students FOR EACH ROW EXECUTE FUNCTION ensure_student_single_class_per_school_year();

CREATE TRIGGER trg_validate_class_student_role BEFORE INSERT OR UPDATE ON class_students FOR EACH ROW EXECUTE FUNCTION validate_class_student_role();

CREATE TRIGGER trg_validate_class_teacher_role BEFORE INSERT OR UPDATE ON class_teachers FOR EACH ROW EXECUTE FUNCTION validate_class_teacher_role();

CREATE TRIGGER trg_classes_set_updated_at BEFORE UPDATE ON classes FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TRIGGER trg_course_sections_set_updated_at BEFORE UPDATE ON course_sections FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TRIGGER trg_courses_set_updated_at BEFORE UPDATE ON courses FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TRIGGER schoolnet_student_no_email_parent_links_guard BEFORE INSERT OR UPDATE ON parent_links FOR EACH ROW EXECUTE FUNCTION schoolnet_student_private.guard_no_email_parent_links();

CREATE TRIGGER schoolnet_student_no_email_child_ids_guard BEFORE UPDATE OF child_ids ON profiles FOR EACH ROW EXECUTE FUNCTION schoolnet_student_private.guard_no_email_child_ids();

CREATE TRIGGER trg_profiles_set_updated_at BEFORE UPDATE ON profiles FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TRIGGER trg_protect_profile_sensitive_fields BEFORE UPDATE ON profiles FOR EACH ROW EXECUTE FUNCTION protect_profile_sensitive_fields();

CREATE TRIGGER trg_school_years_set_updated_at BEFORE UPDATE ON school_years FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TRIGGER trg_schoolnet_school_membership_role BEFORE INSERT OR UPDATE OF user_id, member_role ON schoolnet_school_memberships FOR EACH ROW EXECUTE FUNCTION schoolnet_private.validate_school_membership();

CREATE TRIGGER trg_schoolnet_s3c_student_integrity BEFORE INSERT OR UPDATE ON schoolnet_school_student_class_assignments FOR EACH ROW EXECUTE FUNCTION schoolnet_private.validate_s3c_assignment();

CREATE TRIGGER trg_log_student_enrollment_event AFTER INSERT OR UPDATE ON student_enrollments FOR EACH ROW EXECUTE FUNCTION log_student_enrollment_event();

CREATE TRIGGER trg_prepare_student_enrollment BEFORE INSERT OR UPDATE ON student_enrollments FOR EACH ROW EXECUTE FUNCTION prepare_student_enrollment();

CREATE TRIGGER trg_submissions_set_updated_at BEFORE UPDATE ON submissions FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE POLICY "class_students_admin_all" ON public.class_students AS PERMISSIVE FOR ALL TO authenticated USING ((EXISTS ( SELECT 1
   FROM profiles p
  WHERE ((p.id = auth.uid()) AND (p.role = 'admin'::user_role))))) WITH CHECK ((EXISTS ( SELECT 1
   FROM profiles p
  WHERE ((p.id = auth.uid()) AND (p.role = 'admin'::user_role)))));

CREATE POLICY "class_students_admin_write" ON public.class_students AS PERMISSIVE FOR ALL TO authenticated USING (is_admin()) WITH CHECK (is_admin());

CREATE POLICY "class_students_select_admin_teacher_student_parent" ON public.class_students AS PERMISSIVE FOR SELECT TO authenticated USING ((is_admin() OR (student_id = auth.uid()) OR is_linked_parent_of(student_id) OR (EXISTS ( SELECT 1
   FROM class_teachers ct
  WHERE ((ct.class_id = class_students.class_id) AND (ct.teacher_id = auth.uid()))))));

CREATE POLICY "class_students_select_teacher_students_for_owned_assessments" ON public.class_students AS PERMISSIVE FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM (submissions s
     JOIN assessments a ON ((a.id = s.assessment_id)))
  WHERE ((s.student_id = class_students.student_id) AND (a.created_by = auth.uid())))));

CREATE POLICY "class_teachers_admin_write" ON public.class_teachers AS PERMISSIVE FOR ALL TO authenticated USING (is_admin()) WITH CHECK (is_admin());

CREATE POLICY "class_teachers_select_admin_or_own" ON public.class_teachers AS PERMISSIVE FOR SELECT TO authenticated USING ((is_admin() OR (teacher_id = auth.uid())));

CREATE POLICY "classes_admin_write" ON public.classes AS PERMISSIVE FOR ALL TO authenticated USING (is_admin()) WITH CHECK (is_admin());

CREATE POLICY "classes_select_authenticated" ON public.classes AS PERMISSIVE FOR SELECT TO authenticated USING ((( SELECT is_admin() AS is_admin) OR ((( SELECT get_my_role() AS get_my_role) = ANY (ARRAY['student'::user_role, 'teacher'::user_role, 'parent'::user_role])) AND (learning_context = 'legacy_unclassified'::text))));

CREATE POLICY "classes_select_school_admin_own_school" ON public.classes AS PERMISSIVE FOR SELECT TO authenticated USING (((learning_context = 'school'::text) AND (school_id IS NOT NULL) AND schoolnet_private.is_school_admin_for(school_id)));

CREATE POLICY "classes_select_teacher_classes_for_owned_assessments" ON public.classes AS PERMISSIVE FOR SELECT TO authenticated USING (((learning_context = 'legacy_unclassified'::text) AND (COALESCE(((( SELECT get_my_role() AS get_my_role))::text <> 'school_admin'::text), false) AND (EXISTS ( SELECT 1
   FROM ((class_students cs
     JOIN submissions s ON ((s.student_id = cs.student_id)))
     JOIN assessments a ON ((a.id = s.assessment_id)))
  WHERE ((cs.class_id = classes.id) AND (a.created_by = auth.uid())))))));

CREATE POLICY "course_sections_teacher_manage_own_course" ON public.course_sections AS PERMISSIVE FOR ALL TO authenticated USING ((EXISTS ( SELECT 1
   FROM courses c
  WHERE ((c.id = course_sections.course_id) AND (c.created_by = auth.uid()))))) WITH CHECK ((EXISTS ( SELECT 1
   FROM courses c
  WHERE ((c.id = course_sections.course_id) AND (c.created_by = auth.uid())))));

CREATE POLICY "courses_insert_admin_or_teacher" ON public.courses AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((is_admin() OR (is_teacher() AND (created_by = auth.uid()))));

CREATE POLICY "courses_student_read_class" ON public.courses AS PERMISSIVE FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM class_students cs
  WHERE ((cs.class_id = courses.class_id) AND (cs.student_id = auth.uid())))));

CREATE POLICY "levels_admin_write" ON public.levels AS PERMISSIVE FOR ALL TO authenticated USING (is_admin()) WITH CHECK (is_admin());

CREATE POLICY "levels_select_authenticated" ON public.levels AS PERMISSIVE FOR SELECT TO authenticated USING (true);

CREATE POLICY "parent_links_admin_write" ON public.parent_links AS PERMISSIVE FOR ALL TO authenticated USING (is_admin()) WITH CHECK (is_admin());

CREATE POLICY "parent_links_select_admin_parent_student" ON public.parent_links AS PERMISSIVE FOR SELECT TO authenticated USING ((is_admin() OR (parent_id = auth.uid()) OR (student_id = auth.uid())));

CREATE POLICY "profiles_select_admin" ON public.profiles AS PERMISSIVE FOR SELECT TO authenticated USING (is_admin());

CREATE POLICY "profiles_select_linked_children" ON public.profiles AS PERMISSIVE FOR SELECT TO authenticated USING (parent_can_read_child(id));

CREATE POLICY "profiles_select_self" ON public.profiles AS PERMISSIVE FOR SELECT TO authenticated USING ((id = auth.uid()));

CREATE POLICY "profiles_select_students_of_assigned_teacher" ON public.profiles AS PERMISSIVE FOR SELECT TO authenticated USING (teacher_can_read_student_profile(id));

CREATE POLICY "profiles_update_self" ON public.profiles AS PERMISSIVE FOR UPDATE TO authenticated USING ((id = auth.uid())) WITH CHECK ((id = auth.uid()));

CREATE POLICY "public_enrollment_requests_admin_read" ON public.public_enrollment_requests AS PERMISSIVE FOR SELECT TO authenticated USING (is_admin());

CREATE POLICY "school_years_admin_all" ON public.school_years AS PERMISSIVE FOR ALL TO authenticated USING ((EXISTS ( SELECT 1
   FROM profiles p
  WHERE ((p.id = auth.uid()) AND (p.role = 'admin'::user_role))))) WITH CHECK ((EXISTS ( SELECT 1
   FROM profiles p
  WHERE ((p.id = auth.uid()) AND (p.role = 'admin'::user_role)))));

CREATE POLICY "school_years_select_authenticated" ON public.school_years AS PERMISSIVE FOR SELECT TO authenticated USING ((COALESCE(((( SELECT get_my_role() AS get_my_role))::text <> 'school_admin'::text), false) AND true));

CREATE POLICY "schoolnet_school_memberships_select" ON public.schoolnet_school_memberships AS PERMISSIVE FOR SELECT TO authenticated USING ((is_admin() OR (user_id = ( SELECT auth.uid() AS uid)) OR schoolnet_private.is_school_admin_for(school_id)));

CREATE POLICY "schoolnet_schools_select" ON public.schoolnet_schools AS PERMISSIVE FOR SELECT TO authenticated USING ((is_admin() OR schoolnet_private.is_active_school_member(id)));

CREATE POLICY "schoolnet_enrollment_docs_admin_delete" ON public.student_enrollment_documents AS PERMISSIVE FOR DELETE TO authenticated USING (( SELECT is_admin() AS is_admin));

CREATE POLICY "schoolnet_enrollment_docs_admin_select" ON public.student_enrollment_documents AS PERMISSIVE FOR SELECT TO authenticated USING (( SELECT is_admin() AS is_admin));

CREATE POLICY "student_enrollment_events_admin_read" ON public.student_enrollment_events AS PERMISSIVE FOR SELECT TO authenticated USING (is_admin());

CREATE POLICY "student_enrollments_admin_all" ON public.student_enrollments AS PERMISSIVE FOR ALL TO authenticated USING (is_admin()) WITH CHECK (is_admin());

CREATE POLICY "student_enrollments_student_parent_read" ON public.student_enrollments AS PERMISSIVE FOR SELECT TO authenticated USING (((student_id = auth.uid()) OR is_linked_parent_of(student_id)));

CREATE POLICY "students_insert_own_submissions" ON public.submissions AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((student_id = auth.uid()));

CREATE POLICY "students_select_own_submissions" ON public.submissions AS PERMISSIVE FOR SELECT TO authenticated USING ((student_id = auth.uid()));

CREATE POLICY "students_update_own_in_progress_submissions" ON public.submissions AS PERMISSIVE FOR UPDATE TO authenticated USING (((student_id = auth.uid()) AND (status = ANY (ARRAY['in_progress'::submission_status, 'submitted'::submission_status])))) WITH CHECK (((student_id = auth.uid()) AND (status = ANY (ARRAY['in_progress'::submission_status, 'submitted'::submission_status]))));

CREATE POLICY "submissions_select_teacher_for_owned_assessments" ON public.submissions AS PERMISSIVE FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM assessments a
  WHERE ((a.id = submissions.assessment_id) AND (a.created_by = auth.uid())))));

CREATE POLICY "submissions_update_teacher_for_owned_assessments" ON public.submissions AS PERMISSIVE FOR UPDATE TO authenticated USING ((EXISTS ( SELECT 1
   FROM assessments a
  WHERE ((a.id = submissions.assessment_id) AND (a.created_by = auth.uid()))))) WITH CHECK ((EXISTS ( SELECT 1
   FROM assessments a
  WHERE ((a.id = submissions.assessment_id) AND (a.created_by = auth.uid())))));

GRANT SELECT,INSERT,UPDATE,DELETE ON public.assessments TO anon;

GRANT SELECT,INSERT,UPDATE,DELETE ON public.assessments TO authenticated;

GRANT SELECT,INSERT,UPDATE,DELETE ON public.assessments TO service_role;

GRANT SELECT,INSERT,UPDATE,DELETE ON public.class_students TO anon;

GRANT SELECT,INSERT,UPDATE,DELETE ON public.class_students TO authenticated;

GRANT SELECT,INSERT,UPDATE,DELETE ON public.class_students TO service_role;

GRANT SELECT,INSERT,UPDATE,DELETE ON public.class_teachers TO anon;

GRANT SELECT,INSERT,UPDATE,DELETE ON public.class_teachers TO authenticated;

GRANT SELECT,INSERT,UPDATE,DELETE ON public.class_teachers TO service_role;

GRANT SELECT,INSERT,UPDATE,DELETE ON public.classes TO anon;

GRANT SELECT,INSERT,UPDATE,DELETE ON public.classes TO authenticated;

GRANT SELECT,INSERT,UPDATE,DELETE ON public.classes TO service_role;

GRANT SELECT,INSERT,UPDATE,DELETE ON public.course_sections TO anon;

GRANT SELECT,INSERT,UPDATE,DELETE ON public.course_sections TO authenticated;

GRANT SELECT,INSERT,UPDATE,DELETE ON public.course_sections TO service_role;

GRANT SELECT,INSERT,UPDATE,DELETE ON public.courses TO anon;

GRANT SELECT,INSERT,UPDATE,DELETE ON public.courses TO authenticated;

GRANT SELECT,INSERT,UPDATE,DELETE ON public.courses TO service_role;

GRANT SELECT,INSERT,UPDATE,DELETE ON public.levels TO anon;

GRANT SELECT,INSERT,UPDATE,DELETE ON public.levels TO authenticated;

GRANT SELECT,INSERT,UPDATE,DELETE ON public.levels TO service_role;

GRANT SELECT,INSERT,UPDATE,DELETE ON public.parent_links TO authenticated;

GRANT SELECT,INSERT,UPDATE,DELETE ON public.parent_links TO service_role;

GRANT SELECT ON public.profiles TO anon;

GRANT SELECT ON public.profiles TO authenticated;

GRANT SELECT,INSERT,UPDATE,DELETE ON public.profiles TO service_role;

GRANT SELECT ON public.public_enrollment_requests TO authenticated;

GRANT SELECT,INSERT,UPDATE,DELETE ON public.public_enrollment_requests TO service_role;

GRANT SELECT,INSERT,UPDATE,DELETE ON public.school_years TO anon;

GRANT SELECT,INSERT,UPDATE,DELETE ON public.school_years TO authenticated;

GRANT SELECT,INSERT,UPDATE,DELETE ON public.school_years TO service_role;

GRANT SELECT ON public.schoolnet_school_memberships TO authenticated;

GRANT SELECT,INSERT,UPDATE,DELETE ON public.schoolnet_school_memberships TO service_role;

GRANT SELECT,INSERT,UPDATE,DELETE ON public.schoolnet_school_student_class_assignments TO service_role;

GRANT SELECT ON public.schoolnet_schools TO authenticated;

GRANT SELECT,INSERT,UPDATE,DELETE ON public.schoolnet_schools TO service_role;

GRANT SELECT,INSERT,UPDATE ON public.schoolnet_student_no_email_requests TO service_role;

GRANT SELECT,INSERT,DELETE ON public.student_enrollment_documents TO authenticated;

GRANT SELECT,INSERT,UPDATE,DELETE ON public.student_enrollment_documents TO service_role;

GRANT SELECT ON public.student_enrollment_events TO authenticated;

GRANT SELECT,INSERT,UPDATE,DELETE ON public.student_enrollment_events TO service_role;

GRANT SELECT,INSERT,UPDATE,DELETE ON public.student_enrollments TO service_role;

GRANT SELECT,INSERT,UPDATE,DELETE ON public.submissions TO anon;

GRANT SELECT,INSERT,UPDATE,DELETE ON public.submissions TO authenticated;

GRANT SELECT,INSERT,UPDATE,DELETE ON public.submissions TO service_role;

CREATE TRIGGER on_auth_user_created AFTER INSERT ON auth.users FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();

COMMIT;
