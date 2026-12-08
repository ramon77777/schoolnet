-- E.1.1 / baseline read-only. Run before any E.1 migration, not afterwards.
-- Aggregate metadata only; no user names, identifiers or credentials.
BEGIN READ ONLY;
SELECT current_setting('server_version') AS postgres_version,
 (SELECT count(*) FROM public.schoolnet_schools WHERE status='active') AS active_schools,
 (SELECT count(*) FROM public.schoolnet_school_teacher_subject_assignments WHERE status='active' AND revoked_at IS NULL) AS active_teacher_assignments,
 (SELECT count(*) FROM public.schoolnet_school_student_class_assignments WHERE status='active' AND revoked_at IS NULL) AS active_student_assignments,
 (SELECT count(*) FROM schoolnet_private.school_course_links WHERE status='active' AND revoked_at IS NULL) AS active_school_course_links,
 (SELECT count(*) FROM public.school_years WHERE is_current) AS current_years,
 (SELECT count(*) FROM public.school_years a JOIN public.school_years b ON a.id<b.id AND a.starts_on<=b.ends_on AND b.starts_on<=a.ends_on) AS overlapping_year_pairs,
 (SELECT count(*) FROM public.rooms) AS historical_rooms,
 (SELECT count(*) FROM public.timetable_slots) AS historical_slots,
 (SELECT count(*) FROM public.timetable_slots t JOIN public.classes c ON c.id=t.class_id WHERE c.school_id IS NOT NULL OR c.learning_context='school') AS school_slots_in_legacy_table,
 (SELECT count(*) FROM public.timetable_slots t JOIN public.classes c ON c.id=t.class_id WHERE t.school_year_id IS DISTINCT FROM c.school_year_id) AS slot_year_mismatches,
 (SELECT count(*) FROM pg_constraint WHERE conrelid='public.timetable_slots'::regclass AND contype='x' AND conname IN ('timetable_slots_no_class_overlap','timetable_slots_no_teacher_overlap','timetable_slots_no_room_overlap') AND convalidated) AS exclusion_constraints,
 (SELECT count(*) FROM pg_index i JOIN pg_constraint k ON k.conindid=i.indexrelid WHERE k.conrelid='public.timetable_slots'::regclass AND k.contype='x' AND i.indisvalid AND i.indisready) AS valid_exclusion_indexes,
 (SELECT count(*) FROM pg_class WHERE oid IN ('public.rooms'::regclass,'public.timetable_slots'::regclass) AND relrowsecurity) AS rls_tables,
 (SELECT count(*) FROM pg_trigger WHERE tgrelid='public.rooms'::regclass AND tgname='trg_rooms_assign_code' AND tgenabled IN ('O','A') AND NOT tgisinternal) AS room_code_trigger,
 (SELECT count(*) FROM pg_trigger WHERE tgrelid='public.timetable_slots'::regclass AND tgname='trg_notify_timetable_changes' AND tgenabled IN ('O','A') AND NOT tgisinternal) AS legacy_notification_trigger,
 (SELECT count(*) FROM information_schema.columns WHERE table_schema='public' AND table_name IN ('rooms','timetable_slots') AND column_name='school_id') AS scope_columns_present;
COMMIT;
