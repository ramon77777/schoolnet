-- Read-only fingerprint (including all rows in the synthetic fixture);
-- independent of database name, used to compare the restored clone.
SELECT encode(sha256(convert_to(jsonb_build_object(
 'years',(SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM public.school_years x),
 'enrollments',(SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM public.student_enrollments x),
 'enrollment_events',(SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM public.student_enrollment_events x),
 'roster',(SELECT jsonb_agg(to_jsonb(x) ORDER BY class_id,student_id) FROM public.class_students x),
 'assignments',(SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM public.schoolnet_school_student_class_assignments x),
 'assignment_events',(SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM public.schoolnet_school_assignment_events x),
 'school_audit',(SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM public.schoolnet_school_audit x),
 'profiles',(SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM public.profiles x),
 'classes',(SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM public.classes x),
 'memberships',(SELECT jsonb_agg(to_jsonb(x) ORDER BY school_id,user_id) FROM public.schoolnet_school_memberships x),
 'links',(SELECT jsonb_agg(to_jsonb(x) ORDER BY parent_id,student_id) FROM public.parent_links x),
 'resolutions',(SELECT jsonb_agg(to_jsonb(x) ORDER BY request_id) FROM public.public_enrollment_request_resolutions x),
 'decisions',(SELECT jsonb_agg(to_jsonb(x) ORDER BY source_enrollment_id,target_year_id) FROM schoolnet_private.annual_rollover_decisions_v9 x),
 'decision_events',(SELECT jsonb_agg(to_jsonb(x) ORDER BY source_enrollment_id,target_year_id,version) FROM schoolnet_private.annual_rollover_decision_events_v9 x),
 'runs',(SELECT jsonb_agg(to_jsonb(x) ORDER BY source_year_id) FROM public.school_year_rollover_runs x),
 'audit',(SELECT jsonb_agg(to_jsonb(x) ORDER BY source_year_id,student_id) FROM public.school_year_rollover_audit x),
 'receipts',(SELECT jsonb_agg(to_jsonb(x) ORDER BY source_year_id) FROM schoolnet_private.annual_execution_receipts_v9 x),
 'sg_intents',(SELECT jsonb_agg(to_jsonb(x) ORDER BY transaction_id) FROM schoolnet_private.sg_admission_intents x),
 'sg_permits',(SELECT jsonb_agg(to_jsonb(x) ORDER BY transaction_id) FROM schoolnet_private.annual_sg_permits_v9 x),
 'year_permits',(SELECT jsonb_agg(to_jsonb(x) ORDER BY tx_id) FROM schoolnet_private.lot5d_year_switch_permits x),
 'pedagogical_epoch',(SELECT jsonb_agg(to_jsonb(x) ORDER BY event_id) FROM schoolnet_private.s4e1_authority_events x),
 'teachers',(SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM public.schoolnet_school_teacher_subject_assignments x),
 'auth',(SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM auth.users x)
)::text,'UTF8')),'hex');
