-- SCHOOLNET V9 — remove unused public enrollment-membership oracle.
-- No row in courses, course_enrollments or official registrations is changed.
-- Owner and trusted service-role execution remain available.
revoke execute on function public.is_student_enrolled_in_course(uuid,uuid) from public, anon, authenticated;
