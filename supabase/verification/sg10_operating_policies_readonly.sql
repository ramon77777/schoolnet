-- Content status and preservation fingerprints only. Never returns personal rows.
SELECT jsonb_build_object(
 'pages',(SELECT jsonb_agg(jsonb_build_object('slug',slug,'title',title,'intro',intro,'visible',is_visible,'body_hash',md5(coalesce(body,''))) ORDER BY slug) FROM public.public_pages WHERE slug IN ('aide-inscription','conditions-utilisation','confidentialite','tarifs')),
 'enrollments',(SELECT jsonb_build_object('count',count(*),'hash',md5(coalesce(string_agg(to_jsonb(t)::text,'' ORDER BY id),''))) FROM public.student_enrollments t),
 'events',(SELECT jsonb_build_object('count',count(*),'hash',md5(coalesce(string_agg(to_jsonb(t)::text,'' ORDER BY id),''))) FROM public.student_enrollment_events t),
 'assignments_hash',(SELECT md5(coalesce(string_agg(to_jsonb(t)::text,'' ORDER BY class_id,student_id),'')) FROM public.class_students t),
 'requests_hash',(SELECT md5(coalesce(string_agg(to_jsonb(t)::text,'' ORDER BY id),'')) FROM public.public_enrollment_requests t),
 'offers_hash',(SELECT md5(coalesce(string_agg(to_jsonb(t)::text,'' ORDER BY id),'')) FROM public.public_pricing_plans t),
 'subscriptions_hash',(SELECT md5(coalesce(string_agg(to_jsonb(t)::text,'' ORDER BY id),'')) FROM schoolnet_private.sg_subscriptions t),
 'contacts_hash',(SELECT md5(coalesce(string_agg(to_jsonb(t)::text,'' ORDER BY id),'')) FROM public.public_contact_items t)
) AS sg10_audit;
