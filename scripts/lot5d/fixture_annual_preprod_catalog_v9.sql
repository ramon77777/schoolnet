-- DDL-only overlay, audited against the production catalog on 2027-01-01.
-- Selected columns, constraints, indexes and triggers used by 5.D; not a dump.
-- Never install outside the exact disposable Auth CI database.
BEGIN;
SET LOCAL search_path=public,pg_catalog;
DO $$ BEGIN IF current_database()<>'schoolnet_lot5d_ci' OR to_regclass('auth.sessions') IS NULL THEN RAISE EXCEPTION 'Recette authentifiée jetable uniquement'; END IF; END $$;
-- Minimal FK supports for records used only by the synthetic seed.
CREATE TABLE public.public_enrollment_requests(id uuid PRIMARY KEY);
CREATE TABLE public.schoolnet_student_no_email_requests(request_id uuid PRIMARY KEY,student_auth_user_id uuid,parent_id uuid,status text,activated_at timestamptz);
CREATE SCHEMA schoolnet_student_private;
ALTER TABLE public.academic_subjects ADD COLUMN school_id uuid;
CREATE TABLE public.schoolnet_school_academic_catalog(school_id uuid NOT NULL,subject_id uuid NOT NULL,PRIMARY KEY(school_id,subject_id));
-- Existing baseline profiles are synthetic; satisfy auth FK before adding it.
INSERT INTO auth.users(id,email,email_confirmed_at,last_sign_in_at) SELECT id,id::text||'@example.test',now(),now() FROM public.profiles ON CONFLICT(id) DO NOTHING;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.class_students'::regclass AND conname='class_students_class_id_fkey') THEN ALTER TABLE public.class_students ADD CONSTRAINT class_students_class_id_fkey FOREIGN KEY (class_id) REFERENCES public.classes(id) ON DELETE CASCADE; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.class_students'::regclass AND conname='class_students_student_id_fkey') THEN ALTER TABLE public.class_students ADD CONSTRAINT class_students_student_id_fkey FOREIGN KEY (student_id) REFERENCES public.profiles(id) ON DELETE CASCADE; END IF; END $$;
ALTER TABLE public.classes ADD COLUMN created_at timestamp with time zone DEFAULT now() NOT NULL;
ALTER TABLE public.classes ADD COLUMN updated_at timestamp with time zone DEFAULT now() NOT NULL;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.classes'::regclass AND conname='classes_learning_context_chk') THEN ALTER TABLE public.classes ADD CONSTRAINT classes_learning_context_chk CHECK (((learning_context = ANY (ARRAY['legacy_unclassified'::text, 'school'::text, 'free_group'::text])) AND (((learning_context = 'school'::text) AND (school_id IS NOT NULL) AND (school_year_id IS NOT NULL)) OR ((learning_context <> 'school'::text) AND (school_id IS NULL))))); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.classes'::regclass AND conname='classes_level_id_fkey') THEN ALTER TABLE public.classes ADD CONSTRAINT classes_level_id_fkey FOREIGN KEY (level_id) REFERENCES public.levels(id) ON DELETE RESTRICT; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.classes'::regclass AND conname='classes_school_id_fkey') THEN ALTER TABLE public.classes ADD CONSTRAINT classes_school_id_fkey FOREIGN KEY (school_id) REFERENCES public.schoolnet_schools(id) ON DELETE RESTRICT; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.classes'::regclass AND conname='classes_school_year_chk') THEN ALTER TABLE public.classes ADD CONSTRAINT classes_school_year_chk CHECK ((char_length(TRIM(BOTH FROM school_year)) >= 4)); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.classes'::regclass AND conname='classes_school_year_id_fkey') THEN ALTER TABLE public.classes ADD CONSTRAINT classes_school_year_id_fkey FOREIGN KEY (school_year_id) REFERENCES public.school_years(id) ON DELETE RESTRICT; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.classes'::regclass AND conname='sg_free_capacity_check') THEN ALTER TABLE public.classes ADD CONSTRAINT sg_free_capacity_check CHECK ((((learning_context = 'free_group'::text) AND (school_year_id IS NOT NULL) AND ((max_students >= 1) AND (max_students <= 100)) AND (max_students IS NOT NULL)) OR ((learning_context <> 'free_group'::text) AND (max_students IS NULL)))); END IF; END $$;
ALTER TABLE public.levels ADD COLUMN created_at timestamp with time zone DEFAULT now() NOT NULL;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.levels'::regclass AND conname='levels_name_key') THEN ALTER TABLE public.levels ADD CONSTRAINT levels_name_key UNIQUE (name); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.levels'::regclass AND conname='levels_order_index_check') THEN ALTER TABLE public.levels ADD CONSTRAINT levels_order_index_check CHECK ((order_index >= 0)); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.levels'::regclass AND conname='levels_order_index_key') THEN ALTER TABLE public.levels ADD CONSTRAINT levels_order_index_key UNIQUE (order_index); END IF; END $$;
ALTER TABLE public.parent_links ADD COLUMN id uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE public.parent_links ADD COLUMN created_at timestamp with time zone DEFAULT now() NOT NULL;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.parent_links'::regclass AND conname='parent_links_distinct_chk') THEN ALTER TABLE public.parent_links ADD CONSTRAINT parent_links_distinct_chk CHECK ((parent_id <> student_id)); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.parent_links'::regclass AND conname='parent_links_parent_id_fkey') THEN ALTER TABLE public.parent_links ADD CONSTRAINT parent_links_parent_id_fkey FOREIGN KEY (parent_id) REFERENCES public.profiles(id) ON DELETE CASCADE; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.parent_links'::regclass AND conname='parent_links_student_id_fkey') THEN ALTER TABLE public.parent_links ADD CONSTRAINT parent_links_student_id_fkey FOREIGN KEY (student_id) REFERENCES public.profiles(id) ON DELETE CASCADE; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.parent_links'::regclass AND conname='parent_links_unique') THEN ALTER TABLE public.parent_links ADD CONSTRAINT parent_links_unique UNIQUE (parent_id, student_id); END IF; END $$;
ALTER TABLE public.profiles ADD COLUMN phone text;
ALTER TABLE public.profiles ADD COLUMN created_at timestamp with time zone DEFAULT now() NOT NULL;
ALTER TABLE public.profiles ADD COLUMN avatar_url text;
ALTER TABLE public.profiles ADD COLUMN gender text;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.profiles'::regclass AND conname='profiles_id_fkey') THEN ALTER TABLE public.profiles ADD CONSTRAINT profiles_id_fkey FOREIGN KEY (id) REFERENCES auth.users(id) ON DELETE CASCADE; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.profiles'::regclass AND conname='profiles_role_check') THEN ALTER TABLE public.profiles ADD CONSTRAINT profiles_role_check CHECK ((role = ANY (ARRAY['student'::user_role, 'teacher'::user_role, 'parent'::user_role, 'admin'::user_role, 'school_admin'::user_role]))); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.public_enrollment_request_resolutions'::regclass AND conname='public_enrollment_request_resolutions_enrollment_id_fkey') THEN ALTER TABLE public.public_enrollment_request_resolutions ADD CONSTRAINT public_enrollment_request_resolutions_enrollment_id_fkey FOREIGN KEY (enrollment_id) REFERENCES public.student_enrollments(id) ON DELETE RESTRICT; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.public_enrollment_request_resolutions'::regclass AND conname='public_enrollment_request_resolutions_parent_id_fkey') THEN ALTER TABLE public.public_enrollment_request_resolutions ADD CONSTRAINT public_enrollment_request_resolutions_parent_id_fkey FOREIGN KEY (parent_id) REFERENCES public.profiles(id) ON DELETE RESTRICT; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.public_enrollment_request_resolutions'::regclass AND conname='public_enrollment_request_resolutions_request_id_fkey') THEN ALTER TABLE public.public_enrollment_request_resolutions ADD CONSTRAINT public_enrollment_request_resolutions_request_id_fkey FOREIGN KEY (request_id) REFERENCES public.public_enrollment_requests(id) ON DELETE RESTRICT; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.public_enrollment_request_resolutions'::regclass AND conname='public_enrollment_request_resolutions_student_id_fkey') THEN ALTER TABLE public.public_enrollment_request_resolutions ADD CONSTRAINT public_enrollment_request_resolutions_student_id_fkey FOREIGN KEY (student_id) REFERENCES public.profiles(id) ON DELETE RESTRICT; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.public_enrollment_request_resolutions'::regclass AND conname='public_enrollment_request_resolutions_verified_by_fkey') THEN ALTER TABLE public.public_enrollment_request_resolutions ADD CONSTRAINT public_enrollment_request_resolutions_verified_by_fkey FOREIGN KEY (verified_by) REFERENCES public.profiles(id) ON DELETE RESTRICT; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.public_enrollment_request_resolutions'::regclass AND conname='schoolnet_request_resolutions_distinct_chk') THEN ALTER TABLE public.public_enrollment_request_resolutions ADD CONSTRAINT schoolnet_request_resolutions_distinct_chk CHECK ((parent_id <> student_id)); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.public_enrollment_request_resolutions'::regclass AND conname='schoolnet_request_resolutions_note_chk') THEN ALTER TABLE public.public_enrollment_request_resolutions ADD CONSTRAINT schoolnet_request_resolutions_note_chk CHECK (((char_length(btrim(verification_note)) >= 10) AND (char_length(btrim(verification_note)) <= 1000))); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.public_enrollment_request_resolutions'::regclass AND conname='schoolnet_request_resolutions_type_chk') THEN ALTER TABLE public.public_enrollment_request_resolutions ADD CONSTRAINT schoolnet_request_resolutions_type_chk CHECK ((((request_type = 'student_enrollment'::text) AND (enrollment_id IS NOT NULL)) OR ((request_type = 'parent_access'::text) AND (enrollment_id IS NULL)))); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.school_years'::regclass AND conname='school_years_dates_check') THEN ALTER TABLE public.school_years ADD CONSTRAINT school_years_dates_check CHECK ((ends_on > starts_on)); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.school_years'::regclass AND conname='school_years_name_key') THEN ALTER TABLE public.school_years ADD CONSTRAINT school_years_name_key UNIQUE (name); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_school_assignment_events'::regclass AND conname='schoolnet_s3c_events_subject_consistent') THEN ALTER TABLE public.schoolnet_school_assignment_events ADD CONSTRAINT schoolnet_s3c_events_subject_consistent CHECK ((((assignment_kind = 'student_class'::text) AND (subject_id IS NULL)) OR ((assignment_kind = 'teacher_subject'::text) AND (subject_id IS NOT NULL)))); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_school_assignment_events'::regclass AND conname='schoolnet_school_assignment_events_action_check') THEN ALTER TABLE public.schoolnet_school_assignment_events ADD CONSTRAINT schoolnet_school_assignment_events_action_check CHECK ((action = ANY (ARRAY['assigned'::text, 'revoked'::text, 'reactivated'::text]))); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_school_assignment_events'::regclass AND conname='schoolnet_school_assignment_events_actor_id_fkey') THEN ALTER TABLE public.schoolnet_school_assignment_events ADD CONSTRAINT schoolnet_school_assignment_events_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES public.profiles(id) ON DELETE RESTRICT; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_school_assignment_events'::regclass AND conname='schoolnet_school_assignment_events_assignment_kind_check') THEN ALTER TABLE public.schoolnet_school_assignment_events ADD CONSTRAINT schoolnet_school_assignment_events_assignment_kind_check CHECK ((assignment_kind = ANY (ARRAY['student_class'::text, 'teacher_subject'::text]))); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_school_assignment_events'::regclass AND conname='schoolnet_school_assignment_events_class_id_fkey') THEN ALTER TABLE public.schoolnet_school_assignment_events ADD CONSTRAINT schoolnet_school_assignment_events_class_id_fkey FOREIGN KEY (class_id) REFERENCES public.classes(id) ON DELETE RESTRICT; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_school_assignment_events'::regclass AND conname='schoolnet_school_assignment_events_person_id_fkey') THEN ALTER TABLE public.schoolnet_school_assignment_events ADD CONSTRAINT schoolnet_school_assignment_events_person_id_fkey FOREIGN KEY (person_id) REFERENCES public.profiles(id) ON DELETE RESTRICT; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_school_assignment_events'::regclass AND conname='schoolnet_school_assignment_events_school_id_fkey') THEN ALTER TABLE public.schoolnet_school_assignment_events ADD CONSTRAINT schoolnet_school_assignment_events_school_id_fkey FOREIGN KEY (school_id) REFERENCES public.schoolnet_schools(id) ON DELETE RESTRICT; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_school_assignment_events'::regclass AND conname='schoolnet_school_assignment_events_school_year_id_fkey') THEN ALTER TABLE public.schoolnet_school_assignment_events ADD CONSTRAINT schoolnet_school_assignment_events_school_year_id_fkey FOREIGN KEY (school_year_id) REFERENCES public.school_years(id) ON DELETE RESTRICT; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_school_assignment_events'::regclass AND conname='schoolnet_school_assignment_events_subject_id_fkey') THEN ALTER TABLE public.schoolnet_school_assignment_events ADD CONSTRAINT schoolnet_school_assignment_events_subject_id_fkey FOREIGN KEY (subject_id) REFERENCES public.academic_subjects(id) ON DELETE RESTRICT; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_school_audit'::regclass AND conname='schoolnet_school_audit_action_check') THEN ALTER TABLE public.schoolnet_school_audit ADD CONSTRAINT schoolnet_school_audit_action_check CHECK ((action = ANY (ARRAY['school_created'::text, 'school_admin_assigned'::text, 'school_admin_reactivated'::text, 'school_admin_invitation_prepared'::text, 'school_admin_invitation_sent_declared'::text, 'school_class_created'::text, 'school_teacher_linked'::text, 'school_teacher_revoked'::text, 'school_teacher_reactivated'::text, 'school_student_linked'::text, 'school_student_revoked'::text, 'school_student_reactivated'::text, 'school_student_class_assigned'::text, 'school_student_class_revoked'::text, 'school_student_class_reactivated'::text, 'school_teacher_subject_assigned'::text, 'school_teacher_subject_revoked'::text, 'school_teacher_subject_reactivated'::text]))); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_school_audit'::regclass AND conname='schoolnet_school_audit_actor_id_fkey') THEN ALTER TABLE public.schoolnet_school_audit ADD CONSTRAINT schoolnet_school_audit_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES public.profiles(id) ON DELETE RESTRICT; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_school_audit'::regclass AND conname='schoolnet_school_audit_school_id_fkey') THEN ALTER TABLE public.schoolnet_school_audit ADD CONSTRAINT schoolnet_school_audit_school_id_fkey FOREIGN KEY (school_id) REFERENCES public.schoolnet_schools(id) ON DELETE RESTRICT; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_school_audit'::regclass AND conname='schoolnet_school_audit_target_user_id_fkey') THEN ALTER TABLE public.schoolnet_school_audit ADD CONSTRAINT schoolnet_school_audit_target_user_id_fkey FOREIGN KEY (target_user_id) REFERENCES public.profiles(id) ON DELETE RESTRICT; END IF; END $$;
ALTER TABLE public.schoolnet_school_memberships ADD COLUMN id uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE public.schoolnet_school_memberships ADD COLUMN assigned_by uuid NOT NULL;
ALTER TABLE public.schoolnet_school_memberships ADD COLUMN assigned_at timestamp with time zone DEFAULT now() NOT NULL;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_school_memberships'::regclass AND conname='schoolnet_school_membership_revocation_consistent') THEN ALTER TABLE public.schoolnet_school_memberships ADD CONSTRAINT schoolnet_school_membership_revocation_consistent CHECK ((((status = 'active'::text) AND (revoked_at IS NULL)) OR ((status = 'revoked'::text) AND (revoked_at IS NOT NULL)))); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_school_memberships'::regclass AND conname='schoolnet_school_membership_unique') THEN ALTER TABLE public.schoolnet_school_memberships ADD CONSTRAINT schoolnet_school_membership_unique UNIQUE (school_id, user_id); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_school_memberships'::regclass AND conname='schoolnet_school_memberships_assigned_by_fkey') THEN ALTER TABLE public.schoolnet_school_memberships ADD CONSTRAINT schoolnet_school_memberships_assigned_by_fkey FOREIGN KEY (assigned_by) REFERENCES public.profiles(id) ON DELETE RESTRICT; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_school_memberships'::regclass AND conname='schoolnet_school_memberships_member_role_check') THEN ALTER TABLE public.schoolnet_school_memberships ADD CONSTRAINT schoolnet_school_memberships_member_role_check CHECK ((member_role = ANY (ARRAY['school_admin'::text, 'teacher'::text, 'student'::text, 'parent'::text]))); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_school_memberships'::regclass AND conname='schoolnet_school_memberships_school_id_fkey') THEN ALTER TABLE public.schoolnet_school_memberships ADD CONSTRAINT schoolnet_school_memberships_school_id_fkey FOREIGN KEY (school_id) REFERENCES public.schoolnet_schools(id) ON DELETE RESTRICT; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_school_memberships'::regclass AND conname='schoolnet_school_memberships_status_check') THEN ALTER TABLE public.schoolnet_school_memberships ADD CONSTRAINT schoolnet_school_memberships_status_check CHECK ((status = ANY (ARRAY['active'::text, 'revoked'::text]))); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_school_memberships'::regclass AND conname='schoolnet_school_memberships_user_id_fkey') THEN ALTER TABLE public.schoolnet_school_memberships ADD CONSTRAINT schoolnet_school_memberships_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE RESTRICT; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_school_student_class_assignments'::regclass AND conname='schoolnet_s3c_student_same_class_unique') THEN ALTER TABLE public.schoolnet_school_student_class_assignments ADD CONSTRAINT schoolnet_s3c_student_same_class_unique UNIQUE (class_id, student_id); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_school_student_class_assignments'::regclass AND conname='schoolnet_s3c_student_status_consistent') THEN ALTER TABLE public.schoolnet_school_student_class_assignments ADD CONSTRAINT schoolnet_s3c_student_status_consistent CHECK ((((status = 'active'::text) AND (revoked_at IS NULL)) OR ((status = 'revoked'::text) AND (revoked_at IS NOT NULL)))); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_school_student_class_assignments'::regclass AND conname='schoolnet_school_student_class_assignments_assigned_by_fkey') THEN ALTER TABLE public.schoolnet_school_student_class_assignments ADD CONSTRAINT schoolnet_school_student_class_assignments_assigned_by_fkey FOREIGN KEY (assigned_by) REFERENCES public.profiles(id) ON DELETE RESTRICT; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_school_student_class_assignments'::regclass AND conname='schoolnet_school_student_class_assignments_class_id_fkey') THEN ALTER TABLE public.schoolnet_school_student_class_assignments ADD CONSTRAINT schoolnet_school_student_class_assignments_class_id_fkey FOREIGN KEY (class_id) REFERENCES public.classes(id) ON DELETE RESTRICT; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_school_student_class_assignments'::regclass AND conname='schoolnet_school_student_class_assignments_school_id_fkey') THEN ALTER TABLE public.schoolnet_school_student_class_assignments ADD CONSTRAINT schoolnet_school_student_class_assignments_school_id_fkey FOREIGN KEY (school_id) REFERENCES public.schoolnet_schools(id) ON DELETE RESTRICT; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_school_student_class_assignments'::regclass AND conname='schoolnet_school_student_class_assignments_school_year_id_fkey') THEN ALTER TABLE public.schoolnet_school_student_class_assignments ADD CONSTRAINT schoolnet_school_student_class_assignments_school_year_id_fkey FOREIGN KEY (school_year_id) REFERENCES public.school_years(id) ON DELETE RESTRICT; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_school_student_class_assignments'::regclass AND conname='schoolnet_school_student_class_assignments_status_check') THEN ALTER TABLE public.schoolnet_school_student_class_assignments ADD CONSTRAINT schoolnet_school_student_class_assignments_status_check CHECK ((status = ANY (ARRAY['active'::text, 'revoked'::text]))); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_school_student_class_assignments'::regclass AND conname='schoolnet_school_student_class_assignments_student_id_fkey') THEN ALTER TABLE public.schoolnet_school_student_class_assignments ADD CONSTRAINT schoolnet_school_student_class_assignments_student_id_fkey FOREIGN KEY (student_id) REFERENCES public.profiles(id) ON DELETE RESTRICT; END IF; END $$;
ALTER TABLE public.schoolnet_school_teacher_subject_assignments ADD COLUMN assigned_by uuid NOT NULL;
ALTER TABLE public.schoolnet_school_teacher_subject_assignments ADD COLUMN assigned_at timestamp with time zone DEFAULT now() NOT NULL;
ALTER TABLE public.schoolnet_school_teacher_subject_assignments ADD COLUMN revoked_at timestamp with time zone;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_school_teacher_subject_assignments'::regclass AND conname='schoolnet_s3c_teacher_status_consistent') THEN ALTER TABLE public.schoolnet_school_teacher_subject_assignments ADD CONSTRAINT schoolnet_s3c_teacher_status_consistent CHECK ((((status = 'active'::text) AND (revoked_at IS NULL)) OR ((status = 'revoked'::text) AND (revoked_at IS NOT NULL)))); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_school_teacher_subject_assignments'::regclass AND conname='schoolnet_s3c_teacher_subject_unique') THEN ALTER TABLE public.schoolnet_school_teacher_subject_assignments ADD CONSTRAINT schoolnet_s3c_teacher_subject_unique UNIQUE (class_id, teacher_id, subject_id); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_school_teacher_subject_assignments'::regclass AND conname='schoolnet_school_teacher_subject_assignment_school_year_id_fkey') THEN ALTER TABLE public.schoolnet_school_teacher_subject_assignments ADD CONSTRAINT schoolnet_school_teacher_subject_assignment_school_year_id_fkey FOREIGN KEY (school_year_id) REFERENCES public.school_years(id) ON DELETE RESTRICT; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_school_teacher_subject_assignments'::regclass AND conname='schoolnet_school_teacher_subject_assignments_assigned_by_fkey') THEN ALTER TABLE public.schoolnet_school_teacher_subject_assignments ADD CONSTRAINT schoolnet_school_teacher_subject_assignments_assigned_by_fkey FOREIGN KEY (assigned_by) REFERENCES public.profiles(id) ON DELETE RESTRICT; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_school_teacher_subject_assignments'::regclass AND conname='schoolnet_school_teacher_subject_assignments_class_id_fkey') THEN ALTER TABLE public.schoolnet_school_teacher_subject_assignments ADD CONSTRAINT schoolnet_school_teacher_subject_assignments_class_id_fkey FOREIGN KEY (class_id) REFERENCES public.classes(id) ON DELETE RESTRICT; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_school_teacher_subject_assignments'::regclass AND conname='schoolnet_school_teacher_subject_assignments_school_id_fkey') THEN ALTER TABLE public.schoolnet_school_teacher_subject_assignments ADD CONSTRAINT schoolnet_school_teacher_subject_assignments_school_id_fkey FOREIGN KEY (school_id) REFERENCES public.schoolnet_schools(id) ON DELETE RESTRICT; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_school_teacher_subject_assignments'::regclass AND conname='schoolnet_school_teacher_subject_assignments_status_check') THEN ALTER TABLE public.schoolnet_school_teacher_subject_assignments ADD CONSTRAINT schoolnet_school_teacher_subject_assignments_status_check CHECK ((status = ANY (ARRAY['active'::text, 'revoked'::text]))); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_school_teacher_subject_assignments'::regclass AND conname='schoolnet_school_teacher_subject_assignments_subject_id_fkey') THEN ALTER TABLE public.schoolnet_school_teacher_subject_assignments ADD CONSTRAINT schoolnet_school_teacher_subject_assignments_subject_id_fkey FOREIGN KEY (subject_id) REFERENCES public.academic_subjects(id) ON DELETE RESTRICT; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_school_teacher_subject_assignments'::regclass AND conname='schoolnet_school_teacher_subject_assignments_teacher_id_fkey') THEN ALTER TABLE public.schoolnet_school_teacher_subject_assignments ADD CONSTRAINT schoolnet_school_teacher_subject_assignments_teacher_id_fkey FOREIGN KEY (teacher_id) REFERENCES public.profiles(id) ON DELETE RESTRICT; END IF; END $$;
ALTER TABLE public.schoolnet_schools ADD COLUMN code text NOT NULL;
ALTER TABLE public.schoolnet_schools ADD COLUMN name text NOT NULL;
ALTER TABLE public.schoolnet_schools ADD COLUMN contact_email text;
ALTER TABLE public.schoolnet_schools ADD COLUMN created_by uuid NOT NULL;
ALTER TABLE public.schoolnet_schools ADD COLUMN created_at timestamp with time zone DEFAULT now() NOT NULL;
ALTER TABLE public.schoolnet_schools ADD COLUMN updated_at timestamp with time zone DEFAULT now() NOT NULL;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_schools'::regclass AND conname='schoolnet_school_code_format') THEN ALTER TABLE public.schoolnet_schools ADD CONSTRAINT schoolnet_school_code_format CHECK ((code ~ '^[A-Z0-9-]{3,24}$'::text)); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_schools'::regclass AND conname='schoolnet_school_email_length') THEN ALTER TABLE public.schoolnet_schools ADD CONSTRAINT schoolnet_school_email_length CHECK (((contact_email IS NULL) OR (char_length(contact_email) <= 254))); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_schools'::regclass AND conname='schoolnet_school_name_length') THEN ALTER TABLE public.schoolnet_schools ADD CONSTRAINT schoolnet_school_name_length CHECK (((char_length(btrim(name)) >= 3) AND (char_length(btrim(name)) <= 160))); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_schools'::regclass AND conname='schoolnet_schools_code_key') THEN ALTER TABLE public.schoolnet_schools ADD CONSTRAINT schoolnet_schools_code_key UNIQUE (code); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_schools'::regclass AND conname='schoolnet_schools_created_by_fkey') THEN ALTER TABLE public.schoolnet_schools ADD CONSTRAINT schoolnet_schools_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE RESTRICT; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.schoolnet_schools'::regclass AND conname='schoolnet_schools_status_check') THEN ALTER TABLE public.schoolnet_schools ADD CONSTRAINT schoolnet_schools_status_check CHECK ((status = ANY (ARRAY['active'::text, 'suspended'::text]))); END IF; END $$;
ALTER TABLE public.student_enrollment_events ADD COLUMN note text;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.student_enrollment_events'::regclass AND conname='student_enrollment_events_actor_id_fkey') THEN ALTER TABLE public.student_enrollment_events ADD CONSTRAINT student_enrollment_events_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES public.profiles(id) ON DELETE SET NULL; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.student_enrollment_events'::regclass AND conname='student_enrollment_events_enrollment_id_fkey') THEN ALTER TABLE public.student_enrollment_events ADD CONSTRAINT student_enrollment_events_enrollment_id_fkey FOREIGN KEY (enrollment_id) REFERENCES public.student_enrollments(id) ON DELETE CASCADE; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.student_enrollment_events'::regclass AND conname='student_enrollment_events_from_class_id_fkey') THEN ALTER TABLE public.student_enrollment_events ADD CONSTRAINT student_enrollment_events_from_class_id_fkey FOREIGN KEY (from_class_id) REFERENCES public.classes(id) ON DELETE SET NULL; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.student_enrollment_events'::regclass AND conname='student_enrollment_events_to_class_id_fkey') THEN ALTER TABLE public.student_enrollment_events ADD CONSTRAINT student_enrollment_events_to_class_id_fkey FOREIGN KEY (to_class_id) REFERENCES public.classes(id) ON DELETE SET NULL; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.student_enrollment_events'::regclass AND conname='student_enrollment_events_type_check') THEN ALTER TABLE public.student_enrollment_events ADD CONSTRAINT student_enrollment_events_type_check CHECK ((event_type = ANY (ARRAY['created'::text, 'class_changed'::text, 'status_changed'::text]))); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.student_enrollments'::regclass AND conname='student_enrollments_admission_type_check') THEN ALTER TABLE public.student_enrollments ADD CONSTRAINT student_enrollments_admission_type_check CHECK ((admission_type = ANY (ARRAY['new'::text, 'continuing'::text, 'transfer'::text, 'reentry'::text]))); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.student_enrollments'::regclass AND conname='student_enrollments_class_id_fkey') THEN ALTER TABLE public.student_enrollments ADD CONSTRAINT student_enrollments_class_id_fkey FOREIGN KEY (class_id) REFERENCES public.classes(id) ON DELETE RESTRICT; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.student_enrollments'::regclass AND conname='student_enrollments_created_by_fkey') THEN ALTER TABLE public.student_enrollments ADD CONSTRAINT student_enrollments_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.student_enrollments'::regclass AND conname='student_enrollments_enrollment_number_key') THEN ALTER TABLE public.student_enrollments ADD CONSTRAINT student_enrollments_enrollment_number_key UNIQUE (enrollment_number); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.student_enrollments'::regclass AND conname='student_enrollments_school_year_id_fkey') THEN ALTER TABLE public.student_enrollments ADD CONSTRAINT student_enrollments_school_year_id_fkey FOREIGN KEY (school_year_id) REFERENCES public.school_years(id) ON DELETE RESTRICT; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.student_enrollments'::regclass AND conname='student_enrollments_student_id_fkey') THEN ALTER TABLE public.student_enrollments ADD CONSTRAINT student_enrollments_student_id_fkey FOREIGN KEY (student_id) REFERENCES public.profiles(id) ON DELETE CASCADE; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.student_enrollments'::regclass AND conname='student_enrollments_student_year_key') THEN ALTER TABLE public.student_enrollments ADD CONSTRAINT student_enrollments_student_year_key UNIQUE (student_id, school_year_id); END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.student_enrollments'::regclass AND conname='student_enrollments_updated_by_fkey') THEN ALTER TABLE public.student_enrollments ADD CONSTRAINT student_enrollments_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.profiles(id) ON DELETE SET NULL; END IF; END $$;
CREATE INDEX IF NOT EXISTS idx_class_students_class_id ON public.class_students USING btree (class_id);
CREATE INDEX IF NOT EXISTS idx_class_students_student_id ON public.class_students USING btree (student_id);
CREATE UNIQUE INDEX IF NOT EXISTS classes_legacy_level_name_year_idx ON public.classes USING btree (level_id, name, school_year) WHERE (learning_context = 'legacy_unclassified'::text);
CREATE UNIQUE INDEX IF NOT EXISTS classes_legacy_name_year_id_idx ON public.classes USING btree (lower(name), school_year_id) WHERE ((learning_context = 'legacy_unclassified'::text) AND (school_year_id IS NOT NULL));
CREATE INDEX IF NOT EXISTS classes_school_filter_idx ON public.classes USING btree (school_id, school_year_id, level_id) WHERE (learning_context = 'school'::text);
CREATE UNIQUE INDEX IF NOT EXISTS classes_school_unique_name_year_idx ON public.classes USING btree (school_id, lower(name), school_year_id) WHERE (learning_context = 'school'::text);
CREATE INDEX IF NOT EXISTS idx_classes_level_id ON public.classes USING btree (level_id);
CREATE INDEX IF NOT EXISTS idx_classes_name_school_year ON public.classes USING btree (name, school_year);
CREATE INDEX IF NOT EXISTS idx_classes_school_year ON public.classes USING btree (school_year);
CREATE INDEX IF NOT EXISTS idx_classes_school_year_id ON public.classes USING btree (school_year_id);
CREATE INDEX IF NOT EXISTS sg_free_group_level_year_idx ON public.classes USING btree (school_year_id, level_id) WHERE (learning_context = 'free_group'::text);
CREATE UNIQUE INDEX IF NOT EXISTS sg_free_group_name_year_idx ON public.classes USING btree (school_year_id, lower(name)) WHERE (learning_context = 'free_group'::text);
CREATE UNIQUE INDEX IF NOT EXISTS levels_name_key ON public.levels USING btree (name);
CREATE UNIQUE INDEX IF NOT EXISTS levels_order_index_key ON public.levels USING btree (order_index);
CREATE INDEX IF NOT EXISTS idx_parent_links_parent_id ON public.parent_links USING btree (parent_id);
CREATE INDEX IF NOT EXISTS idx_parent_links_student_id ON public.parent_links USING btree (student_id);
CREATE UNIQUE INDEX IF NOT EXISTS parent_links_unique ON public.parent_links USING btree (parent_id, student_id);
CREATE INDEX IF NOT EXISTS idx_profiles_role ON public.profiles USING btree (role);
CREATE UNIQUE INDEX IF NOT EXISTS schoolnet_request_resolutions_one_enrollment ON public.public_enrollment_request_resolutions USING btree (enrollment_id) WHERE (enrollment_id IS NOT NULL);
CREATE INDEX IF NOT EXISTS schoolnet_request_resolutions_parent_student ON public.public_enrollment_request_resolutions USING btree (parent_id, student_id);
CREATE INDEX IF NOT EXISTS idx_school_years_is_current ON public.school_years USING btree (is_current);
CREATE UNIQUE INDEX IF NOT EXISTS idx_school_years_only_one_current ON public.school_years USING btree (is_current) WHERE (is_current = true);
CREATE UNIQUE INDEX IF NOT EXISTS school_years_name_key ON public.school_years USING btree (name);
CREATE INDEX IF NOT EXISTS schoolnet_s3c_events_school_class_recent ON public.schoolnet_school_assignment_events USING btree (school_id, class_id, created_at DESC);
CREATE INDEX IF NOT EXISTS schoolnet_school_audit_by_school ON public.schoolnet_school_audit USING btree (school_id, created_at DESC);
CREATE UNIQUE INDEX IF NOT EXISTS schoolnet_school_membership_unique ON public.schoolnet_school_memberships USING btree (school_id, user_id);
CREATE INDEX IF NOT EXISTS schoolnet_school_memberships_by_school_role ON public.schoolnet_school_memberships USING btree (school_id, member_role) WHERE (status = 'active'::text);
CREATE INDEX IF NOT EXISTS schoolnet_school_memberships_by_user ON public.schoolnet_school_memberships USING btree (user_id, school_id) WHERE (status = 'active'::text);
CREATE INDEX IF NOT EXISTS schoolnet_s3c_student_class_list ON public.schoolnet_school_student_class_assignments USING btree (school_id, class_id);
CREATE UNIQUE INDEX IF NOT EXISTS schoolnet_s3c_student_one_class_per_school_year ON public.schoolnet_school_student_class_assignments USING btree (school_id, school_year_id, student_id) WHERE (status = 'active'::text);
CREATE UNIQUE INDEX IF NOT EXISTS schoolnet_s3c_student_same_class_unique ON public.schoolnet_school_student_class_assignments USING btree (class_id, student_id);
CREATE INDEX IF NOT EXISTS schoolnet_s3c_teacher_class_list ON public.schoolnet_school_teacher_subject_assignments USING btree (school_id, class_id);
CREATE UNIQUE INDEX IF NOT EXISTS schoolnet_s3c_teacher_subject_unique ON public.schoolnet_school_teacher_subject_assignments USING btree (class_id, teacher_id, subject_id);
CREATE UNIQUE INDEX IF NOT EXISTS schoolnet_schools_code_key ON public.schoolnet_schools USING btree (code);
CREATE INDEX IF NOT EXISTS idx_student_enrollment_events_enrollment ON public.student_enrollment_events USING btree (enrollment_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_student_enrollments_class ON public.student_enrollments USING btree (class_id);
CREATE INDEX IF NOT EXISTS idx_student_enrollments_school_year ON public.student_enrollments USING btree (school_year_id);
CREATE INDEX IF NOT EXISTS idx_student_enrollments_status ON public.student_enrollments USING btree (status);
CREATE INDEX IF NOT EXISTS idx_student_enrollments_student ON public.student_enrollments USING btree (student_id);
CREATE INDEX IF NOT EXISTS idx_student_enrollments_year_class_status ON public.student_enrollments USING btree (school_year_id, class_id, status);
CREATE UNIQUE INDEX IF NOT EXISTS student_enrollments_enrollment_number_key ON public.student_enrollments USING btree (enrollment_number);
CREATE UNIQUE INDEX IF NOT EXISTS student_enrollments_student_year_key ON public.student_enrollments USING btree (student_id, school_year_id);

-- Exact trigger function definitions of the audited live catalog.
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
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
begin
  new.updated_at = now();
  return new;
end;
$function$;
CREATE OR REPLACE FUNCTION public.validate_class_student_role()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'pg_temp'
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
CREATE OR REPLACE FUNCTION public.validate_parent_link_roles()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
declare
  v_parent_role public.user_role;
  v_student_role public.user_role;
begin
  select role into v_parent_role from public.profiles where id = new.parent_id;
  select role into v_student_role from public.profiles where id = new.student_id;

  if v_parent_role is distinct from 'parent'::public.user_role then
    raise exception 'parent_links.parent_id must reference a profile with role=parent';
  end if;

  if v_student_role is distinct from 'student'::public.user_role then
    raise exception 'parent_links.student_id must reference a profile with role=student';
  end if;

  return new;
end;
$function$;
CREATE OR REPLACE FUNCTION schoolnet_private.c3c_subject_fk_scope_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
DECLARE v_owner uuid; v_school uuid; v_active boolean;
BEGIN
  IF NEW.subject_id IS NULL THEN RETURN NEW; END IF;
  SELECT school_id, is_active INTO v_owner,v_active
  FROM public.academic_subjects WHERE id=NEW.subject_id FOR SHARE;
  IF NOT FOUND THEN RETURN NEW; END IF;
  IF v_owner IS NOT NULL AND v_active IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'C3C_LOCAL_SUBJECT_INACTIVE' USING ERRCODE='42501';
  END IF;

  CASE TG_TABLE_SCHEMA||'.'||TG_TABLE_NAME
    WHEN 'public.schoolnet_school_teacher_subject_assignments'
      THEN v_school:=NEW.school_id;
    WHEN 'schoolnet_private.school_course_links'
      THEN v_school:=NEW.school_id;
    WHEN 'public.schoolnet_school_assignment_events'
      THEN v_school:=NEW.school_id;
    WHEN 'schoolnet_private.school_teacher_coefficient_events'
      THEN v_school:=NEW.school_id;
    WHEN 'schoolnet_private.school_official_curriculum_subjects' THEN
      SELECT school_id INTO v_school
      FROM schoolnet_private.school_official_curricula WHERE id=NEW.curriculum_id;
    WHEN 'schoolnet_private.school_period_subject_coefficients' THEN
      SELECT school_id INTO v_school
      FROM schoolnet_private.school_grading_periods WHERE id=NEW.period_id;
      IF NOT EXISTS (
        SELECT 1 FROM public.classes cl
        WHERE cl.id=NEW.class_id AND cl.school_id=v_school
      ) THEN
        RAISE EXCEPTION 'C3C_LOCAL_PERIOD_CLASS_MISMATCH' USING ERRCODE='42501';
      END IF;
    WHEN 'public.class_subject_settings' THEN
      SELECT school_id INTO v_school FROM public.classes WHERE id=NEW.class_id;
    WHEN 'public.course_subjects' THEN
      SELECT cl.school_id INTO v_school
      FROM public.courses c LEFT JOIN public.classes cl ON cl.id=c.class_id
      WHERE c.id=NEW.course_id;
    ELSE
      RAISE EXCEPTION 'C3C_LOCAL_UNKNOWN_SUBJECT_RELATION' USING ERRCODE='42501';
  END CASE;


 IF v_owner IS NULL THEN
  IF v_school IS NULL THEN RETURN NEW; END IF;
  PERFORM 1 FROM public.schoolnet_school_academic_catalog c
   WHERE c.school_id=v_school AND c.subject_id=NEW.subject_id FOR KEY SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'C3C_CATALOG_SUBJECT_NOT_SELECTED' USING ERRCODE='42501'; END IF;
  RETURN NEW;
 END IF;
 IF v_school IS DISTINCT FROM v_owner THEN

    RAISE EXCEPTION 'C3C_LOCAL_SUBJECT_OUTSIDE_SCHOOL' USING ERRCODE='42501';
  END IF;
  RETURN NEW;
END $function$;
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
CREATE OR REPLACE FUNCTION schoolnet_student_private.require_activated_before_parent_link()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
BEGIN
 IF EXISTS (
   SELECT 1 FROM public.schoolnet_student_no_email_requests i
   WHERE (i.request_id=NEW.request_id OR i.student_auth_user_id=NEW.student_id)
     AND (
       i.status<>'enabled' OR i.activated_at IS NULL
       OR (i.request_id=NEW.request_id AND
          (i.student_auth_user_id IS DISTINCT FROM NEW.student_id
           OR i.parent_id IS DISTINCT FROM NEW.parent_id))
     )
 ) THEN
   RAISE EXCEPTION 'Student must complete password login before family finalization'
     USING ERRCODE='23514';
 END IF;
 RETURN NEW;
END;
$function$;

-- Keep the existing SG guard extension and S3-C/epoch functions; install audited triggers on touched/fixture tables.
DROP TRIGGER IF EXISTS trg_class_students_set_updated_at ON public.class_students;
CREATE TRIGGER trg_class_students_set_updated_at BEFORE UPDATE ON public.class_students FOR EACH ROW EXECUTE FUNCTION set_updated_at();
DROP TRIGGER IF EXISTS trg_class_students_single_class_per_year ON public.class_students;
CREATE TRIGGER trg_class_students_single_class_per_year BEFORE INSERT OR UPDATE OF class_id, student_id ON public.class_students FOR EACH ROW EXECUTE FUNCTION ensure_student_single_class_per_school_year();
DROP TRIGGER IF EXISTS trg_validate_class_student_role ON public.class_students;
CREATE TRIGGER trg_validate_class_student_role BEFORE INSERT OR UPDATE ON public.class_students FOR EACH ROW EXECUTE FUNCTION validate_class_student_role();
DROP TRIGGER IF EXISTS trg_classes_set_updated_at ON public.classes;
CREATE TRIGGER trg_classes_set_updated_at BEFORE UPDATE ON public.classes FOR EACH ROW EXECUTE FUNCTION set_updated_at();
DROP TRIGGER IF EXISTS trg_s4e1_epoch_class ON public.classes;
CREATE TRIGGER trg_s4e1_epoch_class AFTER DELETE OR UPDATE OF id, school_id, school_year_id, learning_context ON public.classes FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4e1_authority_changed('class', 'id', 'school_id', 'school_year_id', 'learning_context');
DROP TRIGGER IF EXISTS schoolnet_student_no_email_parent_links_guard ON public.parent_links;
CREATE TRIGGER schoolnet_student_no_email_parent_links_guard BEFORE INSERT OR UPDATE ON public.parent_links FOR EACH ROW EXECUTE FUNCTION schoolnet_student_private.guard_no_email_parent_links();
DROP TRIGGER IF EXISTS trg_validate_parent_link_roles ON public.parent_links;
CREATE TRIGGER trg_validate_parent_link_roles BEFORE INSERT OR UPDATE ON public.parent_links FOR EACH ROW EXECUTE FUNCTION validate_parent_link_roles();
DROP TRIGGER IF EXISTS schoolnet_student_no_email_child_ids_guard ON public.profiles;
CREATE TRIGGER schoolnet_student_no_email_child_ids_guard BEFORE UPDATE OF child_ids ON public.profiles FOR EACH ROW EXECUTE FUNCTION schoolnet_student_private.guard_no_email_child_ids();
DROP TRIGGER IF EXISTS trg_profiles_set_updated_at ON public.profiles;
CREATE TRIGGER trg_profiles_set_updated_at BEFORE UPDATE ON public.profiles FOR EACH ROW EXECUTE FUNCTION set_updated_at();
DROP TRIGGER IF EXISTS trg_protect_profile_sensitive_fields ON public.profiles;
CREATE TRIGGER trg_protect_profile_sensitive_fields BEFORE UPDATE ON public.profiles FOR EACH ROW EXECUTE FUNCTION protect_profile_sensitive_fields();
DROP TRIGGER IF EXISTS trg_s4e1_epoch_teacher ON public.profiles;
CREATE TRIGGER trg_s4e1_epoch_teacher AFTER DELETE OR UPDATE OF id, role ON public.profiles FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4e1_authority_changed('teacher', 'id', 'role');
DROP TRIGGER IF EXISTS schoolnet_student_no_email_resolution_guard ON public.public_enrollment_request_resolutions;
CREATE TRIGGER schoolnet_student_no_email_resolution_guard BEFORE INSERT OR UPDATE ON public.public_enrollment_request_resolutions FOR EACH ROW EXECUTE FUNCTION schoolnet_student_private.require_activated_before_parent_link();
DROP TRIGGER IF EXISTS trg_s4e1_epoch_year ON public.school_years;
CREATE TRIGGER trg_s4e1_epoch_year AFTER DELETE OR UPDATE OF id, is_current, starts_on, ends_on ON public.school_years FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4e1_authority_changed('year', 'id', 'is_current', 'starts_on', 'ends_on');
DROP TRIGGER IF EXISTS trg_school_years_set_updated_at ON public.school_years;
CREATE TRIGGER trg_school_years_set_updated_at BEFORE UPDATE ON public.school_years FOR EACH ROW EXECUTE FUNCTION set_updated_at();
DROP TRIGGER IF EXISTS c3c_local_fk_scope_guard ON public.schoolnet_school_assignment_events;
CREATE TRIGGER c3c_local_fk_scope_guard BEFORE INSERT OR UPDATE ON public.schoolnet_school_assignment_events FOR EACH ROW EXECUTE FUNCTION schoolnet_private.c3c_subject_fk_scope_guard();
DROP TRIGGER IF EXISTS trg_s4e1_epoch_membership ON public.schoolnet_school_memberships;
CREATE TRIGGER trg_s4e1_epoch_membership AFTER DELETE OR UPDATE OF id, school_id, user_id, member_role, status, revoked_at ON public.schoolnet_school_memberships FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4e1_authority_changed('membership', 'id', 'school_id', 'user_id', 'member_role', 'status', 'revoked_at');
DROP TRIGGER IF EXISTS trg_schoolnet_school_membership_role ON public.schoolnet_school_memberships;
CREATE TRIGGER trg_schoolnet_school_membership_role BEFORE INSERT OR UPDATE OF user_id, member_role ON public.schoolnet_school_memberships FOR EACH ROW EXECUTE FUNCTION schoolnet_private.validate_school_membership();
DROP TRIGGER IF EXISTS trg_schoolnet_s3c_student_integrity ON public.schoolnet_school_student_class_assignments;
CREATE TRIGGER trg_schoolnet_s3c_student_integrity BEFORE INSERT OR UPDATE ON public.schoolnet_school_student_class_assignments FOR EACH ROW EXECUTE FUNCTION schoolnet_private.validate_s3c_assignment();
DROP TRIGGER IF EXISTS c3c_local_fk_scope_guard ON public.schoolnet_school_teacher_subject_assignments;
CREATE TRIGGER c3c_local_fk_scope_guard BEFORE INSERT OR UPDATE ON public.schoolnet_school_teacher_subject_assignments FOR EACH ROW EXECUTE FUNCTION schoolnet_private.c3c_subject_fk_scope_guard();
DROP TRIGGER IF EXISTS trg_s4e1_epoch_assignment ON public.schoolnet_school_teacher_subject_assignments;
CREATE TRIGGER trg_s4e1_epoch_assignment AFTER DELETE OR UPDATE OF id, school_id, school_year_id, class_id, teacher_id, subject_id, status, revoked_at ON public.schoolnet_school_teacher_subject_assignments FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4e1_authority_changed('assignment', 'id', 'school_id', 'school_year_id', 'class_id', 'teacher_id', 'subject_id', 'status', 'revoked_at');
DROP TRIGGER IF EXISTS trg_schoolnet_s3c_teacher_integrity ON public.schoolnet_school_teacher_subject_assignments;
CREATE TRIGGER trg_schoolnet_s3c_teacher_integrity BEFORE INSERT OR UPDATE ON public.schoolnet_school_teacher_subject_assignments FOR EACH ROW EXECUTE FUNCTION schoolnet_private.validate_s3c_assignment();
DROP TRIGGER IF EXISTS trg_s4e1_epoch_school ON public.schoolnet_schools;
CREATE TRIGGER trg_s4e1_epoch_school AFTER DELETE OR UPDATE OF id, status ON public.schoolnet_schools FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4e1_authority_changed('school', 'id', 'status');
DROP TRIGGER IF EXISTS trg_log_student_enrollment_event ON public.student_enrollments;
CREATE TRIGGER trg_log_student_enrollment_event AFTER INSERT OR UPDATE ON public.student_enrollments FOR EACH ROW EXECUTE FUNCTION log_student_enrollment_event();
DROP TRIGGER IF EXISTS trg_prepare_student_enrollment ON public.student_enrollments;
CREATE TRIGGER trg_prepare_student_enrollment BEFORE INSERT OR UPDATE ON public.student_enrollments FOR EACH ROW EXECUTE FUNCTION prepare_student_enrollment();
-- Restrict private trigger helpers and actual table metadata from API roles.
REVOKE ALL ON SCHEMA schoolnet_student_private FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA schoolnet_student_private FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION schoolnet_private.c3c_subject_fk_scope_guard(),schoolnet_private.validate_school_membership() FROM PUBLIC,anon,authenticated,service_role;
COMMIT;
