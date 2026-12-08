-- Additional synthetic schema for E.1.3; loaded before legacy timetable SQL.
ALTER TABLE public.school_years ADD COLUMN starts_on date NOT NULL DEFAULT '2026-09-01',ADD COLUMN ends_on date NOT NULL DEFAULT '2027-07-31';
ALTER TABLE public.classes ADD COLUMN name text NOT NULL DEFAULT '6e A';
ALTER TABLE public.courses ADD COLUMN title text NOT NULL DEFAULT 'Cours fictif';
CREATE TABLE public.academic_subjects(id uuid PRIMARY KEY,name text NOT NULL,is_active boolean NOT NULL,school_id uuid REFERENCES public.schoolnet_schools);
CREATE TABLE public.schoolnet_school_teacher_subject_assignments(
 id uuid PRIMARY KEY,school_id uuid REFERENCES public.schoolnet_schools,school_year_id uuid REFERENCES public.school_years,
 class_id uuid REFERENCES public.classes,teacher_id uuid REFERENCES public.profiles,subject_id uuid REFERENCES public.academic_subjects,
 status text NOT NULL,revoked_at timestamptz
);
ALTER TABLE schoolnet_private.school_course_links ADD COLUMN school_id uuid REFERENCES public.schoolnet_schools,
 ADD COLUMN class_id uuid REFERENCES public.classes,ADD COLUMN school_year_id uuid REFERENCES public.school_years,
 ADD COLUMN teacher_assignment_id uuid REFERENCES public.schoolnet_school_teacher_subject_assignments,
 ADD COLUMN teacher_id uuid REFERENCES public.profiles,ADD COLUMN subject_id uuid REFERENCES public.academic_subjects,
 ADD COLUMN status text NOT NULL DEFAULT 'active',ADD COLUMN revoked_at timestamptz;
ALTER TABLE schoolnet_private.school_course_links ADD CONSTRAINT fixture_unique_course UNIQUE(course_id);
INSERT INTO auth.users(id) VALUES(public.qa_id(7));
INSERT INTO public.profiles VALUES(public.qa_id(7),'teacher','Fixture B');
INSERT INTO auth.sessions VALUES(public.qa_id(17),public.qa_id(7),NULL);
INSERT INTO public.schoolnet_school_memberships(school_id,user_id,member_role,status) VALUES(public.qa_id(102),public.qa_id(7),'teacher','active'),(public.qa_id(102),public.qa_id(4),'teacher','active');
INSERT INTO public.classes(id,school_id,school_year_id,learning_context) VALUES(public.qa_id(303),public.qa_id(102),public.qa_id(201),'school'),(public.qa_id(304),public.qa_id(101),public.qa_id(201),'school');
-- Official course may have NULL legacy class_id and no legacy teacher association.
UPDATE public.courses SET class_id=NULL WHERE id=public.qa_id(402);
DELETE FROM public.course_teachers WHERE course_id=public.qa_id(402);
DELETE FROM public.class_teachers WHERE class_id=public.qa_id(302);
INSERT INTO public.courses(id,class_id,status) VALUES(public.qa_id(403),NULL,'active'),(public.qa_id(404),NULL,'active'),(public.qa_id(405),NULL,'active');
INSERT INTO public.academic_subjects VALUES(public.qa_id(701),'Mathématiques',true,NULL);
INSERT INTO public.schoolnet_school_teacher_subject_assignments VALUES
 (public.qa_id(801),public.qa_id(101),public.qa_id(201),public.qa_id(302),public.qa_id(4),public.qa_id(701),'active',NULL),
 (public.qa_id(802),public.qa_id(102),public.qa_id(201),public.qa_id(303),public.qa_id(7),public.qa_id(701),'active',NULL),
 (public.qa_id(803),public.qa_id(102),public.qa_id(201),public.qa_id(303),public.qa_id(4),public.qa_id(701),'active',NULL),
 (public.qa_id(804),public.qa_id(101),public.qa_id(201),public.qa_id(304),public.qa_id(4),public.qa_id(701),'active',NULL);
UPDATE schoolnet_private.school_course_links SET id=public.qa_id(901),school_id=public.qa_id(101),class_id=public.qa_id(302),school_year_id=public.qa_id(201),teacher_assignment_id=public.qa_id(801),teacher_id=public.qa_id(4),subject_id=public.qa_id(701) WHERE course_id=public.qa_id(402);
INSERT INTO schoolnet_private.school_course_links(id,course_id,school_id,class_id,school_year_id,teacher_assignment_id,teacher_id,subject_id) VALUES
 (public.qa_id(902),public.qa_id(403),public.qa_id(102),public.qa_id(303),public.qa_id(201),public.qa_id(802),public.qa_id(7),public.qa_id(701)),
 (public.qa_id(903),public.qa_id(404),public.qa_id(102),public.qa_id(303),public.qa_id(201),public.qa_id(803),public.qa_id(4),public.qa_id(701)),
 (public.qa_id(904),public.qa_id(405),public.qa_id(101),public.qa_id(304),public.qa_id(201),public.qa_id(804),public.qa_id(4),public.qa_id(701));
CREATE TYPE public.notification_type AS ENUM('info','warning');
CREATE TABLE public.notifications(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),user_id uuid,title text,body text,type public.notification_type,is_read boolean,event_key text,related_id uuid,action_url text);
CREATE UNIQUE INDEX idx_notifications_event_unique ON public.notifications(user_id,event_key,related_id);
