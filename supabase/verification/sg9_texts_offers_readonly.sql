-- Public content status and fingerprints only; no personal rows returned.
SELECT jsonb_build_object(
 'pages',(SELECT jsonb_agg(jsonb_build_object('slug',slug,'title',title,'visible',is_visible) ORDER BY slug) FROM public.public_pages WHERE slug IN ('aide-inscription','confidentialite','conditions-utilisation','tarifs','contact')),
 'offers',(SELECT jsonb_agg(jsonb_build_object('slug',slug,'price',price_amount,'currency',currency,'audience',audience,'max_learners',max_learners,'months',billing_months,'visible',is_visible) ORDER BY sort_order,slug) FROM public.public_pricing_plans),
 'legacy_prices_hash',(SELECT md5(jsonb_agg(jsonb_build_object('id',id,'slug',slug,'price',price_amount,'currency',currency,'max',max_learners,'months',billing_months,'visible',is_visible) ORDER BY slug)::text) FROM public.public_pricing_plans WHERE slug IN ('decouverte','famille','etablissement')),
 'enrollments',(SELECT jsonb_build_object('count',count(*),'hash',md5(coalesce(string_agg(to_jsonb(t)::text,'' ORDER BY id),''))) FROM public.student_enrollments t),
 'events',(SELECT jsonb_build_object('count',count(*),'hash',md5(coalesce(string_agg(to_jsonb(t)::text,'' ORDER BY id),''))) FROM public.student_enrollment_events t),
 'assignments_hash',(SELECT md5(coalesce(string_agg(to_jsonb(t)::text,'' ORDER BY class_id,student_id),'')) FROM public.class_students t),
 'requests_hash',(SELECT md5(coalesce(string_agg(to_jsonb(t)::text,'' ORDER BY id),'')) FROM public.public_enrollment_requests t),
 'subscriptions_hash',(SELECT md5(coalesce(string_agg(to_jsonb(t)::text,'' ORDER BY id),'')) FROM schoolnet_private.sg_subscriptions t),
 'contacts_hash',(SELECT md5(coalesce(string_agg(to_jsonb(t)::text,'' ORDER BY id),'')) FROM public.public_contact_items t)
) AS sg9_audit;
