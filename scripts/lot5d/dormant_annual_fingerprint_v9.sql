-- Used only in the dedicated synthetic dormant installation recipe.
BEGIN READ ONLY;
SELECT md5(jsonb_build_object(
 'data',jsonb_build_array(
 (SELECT jsonb_agg(to_jsonb(t) ORDER BY id) FROM public.student_enrollments t),
 (SELECT jsonb_agg(to_jsonb(t) ORDER BY id) FROM public.student_enrollment_events t),
 (SELECT jsonb_agg(to_jsonb(t) ORDER BY id) FROM public.school_years t),
 (SELECT jsonb_agg(to_jsonb(t) ORDER BY id) FROM public.classes t),
 (SELECT jsonb_agg(to_jsonb(t) ORDER BY id) FROM public.profiles t),
 (SELECT jsonb_agg(to_jsonb(t) ORDER BY class_id,student_id) FROM public.class_students t),
 (SELECT jsonb_agg(to_jsonb(t) ORDER BY id) FROM public.schoolnet_school_student_class_assignments t),
 (SELECT jsonb_agg(to_jsonb(t) ORDER BY id) FROM public.schoolnet_school_teacher_subject_assignments t),
 (SELECT jsonb_agg(to_jsonb(t)) FROM schoolnet_private.r25_annual_ci_scope t),
 (SELECT jsonb_agg(to_jsonb(t) ORDER BY event_id) FROM schoolnet_private.s4e1_authority_events t)),
 'public_private_functions',(SELECT jsonb_agg(jsonb_build_array(p.oid::regprocedure::text,pg_get_functiondef(p.oid),p.proacl::text) ORDER BY p.oid::regprocedure::text)
  FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
  WHERE n.nspname IN ('public','schoolnet_private','auth') AND p.prokind='f' AND p.proname NOT LIKE 'annual_%' AND p.proname NOT IN ('review_lot5d_scoped_annual','finalize_lot5d_scoped_annual_v9','reject_lot5d_immutable_change')),
 'relation_acl',(SELECT jsonb_agg(jsonb_build_array(n.nspname,c.relname,c.relacl::text,c.relrowsecurity) ORDER BY n.nspname,c.relname) FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
 WHERE n.nspname IN ('public','schoolnet_private','auth') AND c.relkind='r' AND c.relname NOT LIKE 'annual_%' AND c.relname NOT LIKE 'school_year_rollover_%' AND c.relname<>'lot5d_year_switch_permits'),
 'triggers',(SELECT jsonb_agg(pg_get_triggerdef(t.oid) ORDER BY t.tgrelid::regclass::text,t.tgname) FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid JOIN pg_namespace n ON n.oid=c.relnamespace
 WHERE n.nspname IN ('public','schoolnet_private','auth') AND NOT t.tgisinternal AND c.relname NOT LIKE 'annual_%' AND c.relname NOT LIKE 'school_year_rollover_%'),
 'schemas',(SELECT jsonb_agg(jsonb_build_array(nspname,nspacl::text) ORDER BY nspname) FROM pg_namespace WHERE nspname IN('public','schoolnet_private','auth'))
)::text);
COMMIT;
