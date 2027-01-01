-- Read-only publication and enrollment-preservation evidence. No personal rows returned.
SELECT jsonb_build_object(
  'information_pages',(SELECT jsonb_agg(jsonb_build_object('slug',slug,'visible',is_visible,'body_present',nullif(btrim(body),'') IS NOT NULL) ORDER BY slug) FROM public.public_pages WHERE slug IN ('aide-inscription','confidentialite','conditions-utilisation')),
  'example_contacts',(SELECT jsonb_agg(jsonb_build_object('key',item_key,'value',value,'href',href,'visible',is_visible) ORDER BY item_key) FROM public.public_contact_items WHERE item_key IN ('email','phone')),
  'footer_links',(SELECT jsonb_agg(jsonb_build_object('path',path,'visible',is_visible) ORDER BY path) FROM public.public_footer_links WHERE path IN ('/aide-inscription','/confidentialite','/conditions-utilisation')),
  'enrollments',(SELECT jsonb_build_object('count',count(*),'hash',md5(coalesce(string_agg(to_jsonb(t)::text,'' ORDER BY id),''))) FROM public.student_enrollments t),
  'events',(SELECT jsonb_build_object('count',count(*),'hash',md5(coalesce(string_agg(to_jsonb(t)::text,'' ORDER BY id),''))) FROM public.student_enrollment_events t),
  'assignments_hash',(SELECT md5(coalesce(string_agg(to_jsonb(t)::text,'' ORDER BY class_id,student_id),'')) FROM public.class_students t)
) AS opening_audit;
