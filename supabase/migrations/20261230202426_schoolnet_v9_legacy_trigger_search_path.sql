-- SCHOOLNET V9 — fix mutable search_path on 14 legacy triggers.
-- Existing function logic, ownership, grants and trigger bindings remain unchanged.
alter function public.attendance_touch_updated_at() set search_path = pg_catalog, pg_temp;
alter function public.handle_new_user() set search_path = pg_catalog, pg_temp;
alter function public.prevent_invalid_submission_status_regression() set search_path = pg_catalog, pg_temp;
alter function public.set_submission_question_grades_updated_at() set search_path = pg_catalog, pg_temp;
alter function public.set_updated_at() set search_path = pg_catalog, pg_temp;
alter function public.validate_assessment_creator_role() set search_path = pg_catalog, pg_temp;
alter function public.validate_class_student_role() set search_path = pg_catalog, pg_temp;
alter function public.validate_class_teacher_role() set search_path = pg_catalog, pg_temp;
alter function public.validate_course_creator_role() set search_path = pg_catalog, pg_temp;
alter function public.validate_course_enrollment_role() set search_path = pg_catalog, pg_temp;
alter function public.validate_course_teacher_role() set search_path = pg_catalog, pg_temp;
alter function public.validate_parent_link_roles() set search_path = pg_catalog, pg_temp;
alter function public.validate_resource_creator_role() set search_path = pg_catalog, pg_temp;
alter function public.validate_submission_student_role() set search_path = pg_catalog, pg_temp;
