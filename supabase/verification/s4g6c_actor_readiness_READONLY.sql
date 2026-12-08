-- S4-G.6-C: pilot actor readiness, aggregate counts only. No assignments.
BEGIN READ ONLY;
WITH c AS (
 SELECT * FROM schoolnet_private.school_bulletin_v2_cases
 WHERE school_id='815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid
 AND school_year_id='9583e1c8-528e-42f8-ac43-197da5a988d0'::uuid
 AND class_id='87c9efab-0a3d-4926-b713-cea0e35c0e32'::uuid
 AND period_id='1908827c-7349-442c-9ff8-8ff33835636e'::uuid
 AND student_id='3610b265-040c-48b8-8a52-15da7d2185be'::uuid
), admins AS (
 SELECT DISTINCT m.user_id FROM c JOIN public.schoolnet_school_memberships m
 ON m.school_id=c.school_id AND m.member_role='school_admin' AND m.status='active' AND m.revoked_at IS NULL
 JOIN public.profiles p ON p.id=m.user_id AND p.role::text='school_admin'
 JOIN auth.users u ON u.id=m.user_id AND u.deleted_at IS NULL AND (u.banned_until IS NULL OR u.banned_until<now())
), extra AS (
 SELECT a.user_id FROM admins a CROSS JOIN c
 WHERE a.user_id NOT IN(c.requester_id,c.approver_id,c.student_id)
 AND NOT EXISTS(SELECT 1 FROM public.schoolnet_school_memberships m WHERE m.user_id=a.user_id AND m.school_id<>c.school_id AND m.status='active' AND m.revoked_at IS NULL)
), parents AS (
 SELECT DISTINCT l.parent_id FROM c JOIN public.parent_links l ON l.student_id=c.student_id
 JOIN public.profiles p ON p.id=l.parent_id AND p.role::text='parent'
 JOIN auth.users u ON u.id=l.parent_id AND u.deleted_at IS NULL AND (u.banned_until IS NULL OR u.banned_until<now())
), student AS (
 SELECT c.student_id FROM c JOIN public.profiles p ON p.id=c.student_id AND p.role::text='student'
 JOIN auth.users u ON u.id=p.id AND u.deleted_at IS NULL AND (u.banned_until IS NULL OR u.banned_until<now())
 WHERE schoolnet_private.s4g4_student_current(c.school_id,c.class_id,c.school_year_id,c.student_id)
 AND (coalesce(u.raw_app_meta_data->'schoolnet_no_email_student','false'::jsonb)<>'true'::jsonb OR EXISTS(
 SELECT 1 FROM public.schoolnet_student_no_email_requests i WHERE i.student_auth_user_id=u.id AND i.status='enabled' AND i.activated_at IS NOT NULL))
), proof AS (
 SELECT a.id FROM c JOIN schoolnet_private.school_bulletin_v2_pdf_artifacts a
 ON a.case_id=c.id AND a.school_id=c.school_id AND a.snapshot_id=c.snapshot_id
 AND a.document_revision=c.document_revision AND a.prepared_case_version=c.row_version AND a.prepared_by=c.approver_id AND a.status='prepared'
 JOIN schoolnet_private.school_bulletin_v2_pilot_visas v ON v.artifact_id=a.id AND v.actor_id=c.approver_id AND v.case_version=c.row_version AND v.pdf_sha256=a.pdf_sha256
 JOIN storage.buckets b ON b.id=a.bucket_id AND NOT b.public
 WHERE a.bucket_id='schoolnet-v2-pilot-private-pdf' AND schoolnet_private.s4g6b_object_fingerprint(a.object_path,a.bytes)=a.object_fingerprint
)
SELECT (SELECT count(*) FROM c) AS pilot_cases,
 (SELECT count(*) FROM c WHERE state='approved' AND document_revision=3 AND row_version=11) AS expected_approved_r3_v11,
 (SELECT count(*) FROM proof) AS matching_current_pdf_visa_metadata,
 (SELECT count(*) FROM admins) AS active_school_admins,
 (SELECT count(*) FROM extra) AS additional_admin_candidates_single_school,
 greatest(0,2-(SELECT count(*) FROM extra)) AS missing_admin_candidates,
 (SELECT count(*) FROM parents) AS eligible_linked_parent_candidates,
 (SELECT count(*) FROM student) AS eligible_student_candidates,
 (SELECT count(*) FROM pg_class t JOIN pg_namespace n ON n.oid=t.relnamespace WHERE n.nspname='schoolnet_private' AND t.relkind='r'
 AND (t.relname LIKE 'school_bulletin_v2_publication%' OR t.relname='school_bulletin_v2_family_test_access')) AS publication_tables_present;
COMMIT;
