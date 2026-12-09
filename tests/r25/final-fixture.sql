-- QA-only fresh synthetic dossiers, not the real R2 schema.
INSERT INTO public.schoolnet_schools VALUES ('10000000-0000-4000-8000-000000000006','active'),('10000000-0000-4000-8000-000000000007','active');
INSERT INTO public.schoolnet_school_memberships(id,school_id,user_id,member_role,status,revoked_at)
 SELECT gen_random_uuid(),s.id,p.id,'school_admin','active',NULL FROM public.schoolnet_schools s CROSS JOIN public.profiles p
 WHERE s.id IN ('10000000-0000-4000-8000-000000000006','10000000-0000-4000-8000-000000000007') AND p.id IN ('20000000-0000-4000-8000-000000000002','20000000-0000-4000-8000-000000000009','20000000-0000-4000-8000-000000000010');
INSERT INTO schoolnet_private.school_bulletin_v2_snapshots(id,school_id,school_year_id,class_id,period_id,student_id,document_revision,source_projection,source_digest)
 SELECT ('40000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid,('10000000-0000-4000-8000-'||lpad((n-1)::text,12,'0'))::uuid,'50000000-0000-4000-8000-000000000001','50000000-0000-4000-8000-000000000002','50000000-0000-4000-8000-000000000003','20000000-0000-4000-8000-000000000005',3,'{"fixture":"c2b1","professional":{"format":"SCHOOLNET_PROFESSIONAL_A4_V1"}}'::jsonb,encode(sha256(convert_to('{"fixture":"c2b1","professional":{"format":"SCHOOLNET_PROFESSIONAL_A4_V1"}}'::jsonb::text,'UTF8')),'hex') FROM generate_series(7,8) n;
INSERT INTO schoolnet_private.school_bulletin_v2_cases(id,school_id,school_year_id,class_id,period_id,student_id,snapshot_id,state,requester_id,approver_id,row_version,document_revision)
 SELECT ('60000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid,s.school_id,s.school_year_id,s.class_id,s.period_id,s.student_id,s.id,'approved','20000000-0000-4000-8000-000000000006','20000000-0000-4000-8000-000000000002',11,3 FROM generate_series(7,8) n JOIN schoolnet_private.school_bulletin_v2_snapshots s ON s.id=('40000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid;
INSERT INTO schoolnet_private.school_bulletin_v2_events(school_id,case_id,actor_id,action,to_version)
 SELECT school_id,id,approver_id,'approval_granted',row_version FROM schoolnet_private.school_bulletin_v2_cases WHERE id IN ('60000000-0000-4000-8000-000000000007','60000000-0000-4000-8000-000000000008');
INSERT INTO storage.objects(id,bucket_id,name,version,updated_at,metadata,is_delete_marker)
 SELECT gen_random_uuid(),'schoolnet-v2-pilot-private-pdf','qa-c2b/'||id::text,'fixture',clock_timestamp(),'{"size":1000,"mimetype":"application/pdf"}',false FROM schoolnet_private.school_bulletin_v2_cases WHERE id IN ('60000000-0000-4000-8000-000000000007','60000000-0000-4000-8000-000000000008');
-- Deliberate synthetic live-source adapter; never included in a hosted package.
CREATE TABLE schoolnet_private.qa_r25_live_source(case_id uuid PRIMARY KEY,projection jsonb NOT NULL);
INSERT INTO schoolnet_private.qa_r25_live_source SELECT c.id,s.source_projection FROM schoolnet_private.school_bulletin_v2_cases c JOIN schoolnet_private.school_bulletin_v2_snapshots s ON s.id=c.snapshot_id WHERE c.id IN ('60000000-0000-4000-8000-000000000007','60000000-0000-4000-8000-000000000008');
CREATE FUNCTION schoolnet_private.s4g6b25_lock_sources() RETURNS void LANGUAGE plpgsql AS $$BEGIN LOCK TABLE schoolnet_private.qa_r25_live_source IN SHARE MODE NOWAIT; END$$;
CREATE FUNCTION public.get_my_role() RETURNS text LANGUAGE sql STABLE AS $$SELECT role FROM public.profiles WHERE id=auth.uid()$$;
