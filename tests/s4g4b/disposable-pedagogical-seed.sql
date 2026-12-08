-- Only the fresh dedicated pedagogical lab, not the original family publication lab.
DO $guard$
BEGIN
 IF (SELECT count(*) FROM public.schoolnet_schools)<>2
 OR NOT EXISTS(SELECT 1 FROM public.schoolnet_schools WHERE id='00000000-0000-4000-8000-000000000010')
 OR (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_cases)<>0
 OR (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_policy_versions)<>0
 OR (SELECT count(*) FROM schoolnet_private.school_class_principal_mandates)<>0
 OR (SELECT count(*) FROM schoolnet_private.school_bulletin_pedagogical_draft_events)<>0
 THEN RAISE EXCEPTION 'S4G4B_SEED_FRESH_LOCAL_ONLY'; END IF;
END $guard$;
INSERT INTO public.profiles(id,role,full_name) VALUES(:'approver_a'::uuid,'school_admin','Décideur A fictif'),(:'visa_a'::uuid,'school_admin','Responsable visa A fictif'),(:'publisher_a'::uuid,'school_admin','Responsable diffusion A fictif');
INSERT INTO public.schoolnet_school_memberships(school_id,user_id,member_role,status)
VALUES('00000000-0000-4000-8000-000000000010',:'approver_a'::uuid,'school_admin','active'),('00000000-0000-4000-8000-000000000010',:'visa_a'::uuid,'school_admin','active'),('00000000-0000-4000-8000-000000000010',:'publisher_a'::uuid,'school_admin','active');
INSERT INTO schoolnet_private.school_bulletin_v2_policy_versions(school_id,school_year_id,class_id,period_id,revision,required_fields,status,approved_at)
VALUES('00000000-0000-4000-8000-000000000010','00000000-0000-4000-8000-000000000020','00000000-0000-4000-8000-000000000030','00000000-0000-4000-8000-000000000040',
'fictitious-pedagogical-v1','["subject_appreciations","general_appreciation"]','approved',now());
INSERT INTO schoolnet_private.school_bulletin_v2_grants(school_id,user_id,capability,valid_from,valid_until,mandate_verified)
VALUES('00000000-0000-4000-8000-000000000010',:'teacher_a'::uuid,'submit',now()-interval '1 day',now()+interval '30 days',true),
('00000000-0000-4000-8000-000000000010',:'approver_a'::uuid,'decide',now()-interval '1 day',now()+interval '30 days',true),
('00000000-0000-4000-8000-000000000010',:'visa_a'::uuid,'authorize_publication',now()-interval '1 day',now()+interval '30 days',true),
('00000000-0000-4000-8000-000000000010',:'publisher_a'::uuid,'execute_publication',now()-interval '1 day',now()+interval '30 days',true),
('00000000-0000-4000-8000-000000000010',:'publisher_a'::uuid,'withdraw',now()-interval '1 day',now()+interval '30 days',true);
INSERT INTO public.parent_links(parent_id,student_id) VALUES(:'parent_a'::uuid,:'student_a1'::uuid);
INSERT INTO schoolnet_private.school_class_principal_mandates(school_id,class_id,school_year_id,teacher_id,membership_id,membership_assigned_at,assignment_snapshot,granted_by,grant_reason)
SELECT m.school_id,'00000000-0000-4000-8000-000000000030','00000000-0000-4000-8000-000000000020',m.user_id,m.id,m.assigned_at,
 (SELECT jsonb_object_agg(a.id::text,to_jsonb(a.assigned_at)) FROM public.schoolnet_school_teacher_subject_assignments a
 WHERE a.school_id=m.school_id AND a.class_id='00000000-0000-4000-8000-000000000030' AND a.teacher_id=m.user_id AND a.status='active'),
 :'admin_a'::uuid,'Fictitious local lab designation'
FROM public.schoolnet_school_memberships m WHERE m.school_id='00000000-0000-4000-8000-000000000010' AND m.user_id=:'teacher_a'::uuid AND m.status='active';
SELECT 'S4G4B_PEDAGOGICAL_FIXTURE_READY' AS verdict;
