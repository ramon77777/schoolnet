-- C.2-A fixture runs only after isolated B and C.1 tests. Synthetic scopes.
ALTER TABLE schoolnet_private.school_bulletin_v2_snapshots ADD COLUMN source_projection jsonb, ADD COLUMN source_digest text;
CREATE SCHEMA storage;
CREATE TABLE storage.buckets(id text PRIMARY KEY,public boolean NOT NULL);
CREATE TABLE storage.objects(id uuid PRIMARY KEY,bucket_id text REFERENCES storage.buckets(id),name text,version text,updated_at timestamptz,metadata jsonb,archived_at timestamptz,is_delete_marker boolean,UNIQUE(bucket_id,name));
CREATE TABLE schoolnet_private.school_bulletin_v2_pdf_artifacts(id uuid PRIMARY KEY, school_id uuid,case_id uuid,snapshot_id uuid,document_revision integer,bucket_id text,object_path text,pdf_sha256 text,source_digest text,bytes integer,object_fingerprint text,prepared_by uuid,prepared_case_version integer,status text);
CREATE TABLE schoolnet_private.school_bulletin_v2_pilot_visas(id uuid PRIMARY KEY,artifact_id uuid REFERENCES schoolnet_private.school_bulletin_v2_pdf_artifacts(id),actor_id uuid,case_version integer,pdf_sha256 text);
INSERT INTO public.schoolnet_schools VALUES ('10000000-0000-4000-8000-000000000004','active'),('10000000-0000-4000-8000-000000000005','active');
INSERT INTO public.schoolnet_school_memberships(id,school_id,user_id,member_role,status,revoked_at)
 SELECT gen_random_uuid(),s.id,p.id,'school_admin','active',NULL FROM public.schoolnet_schools s CROSS JOIN public.profiles p
 WHERE s.id IN ('10000000-0000-4000-8000-000000000004','10000000-0000-4000-8000-000000000005') AND p.id IN ('20000000-0000-4000-8000-000000000002','20000000-0000-4000-8000-000000000008','20000000-0000-4000-8000-000000000009');
INSERT INTO schoolnet_private.school_bulletin_v2_snapshots(id,school_id,school_year_id,class_id,period_id,student_id,document_revision,source_projection,source_digest)
 SELECT ('40000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid,('10000000-0000-4000-8000-'||lpad((n-1)::text,12,'0'))::uuid,'50000000-0000-4000-8000-000000000001','50000000-0000-4000-8000-000000000002','50000000-0000-4000-8000-000000000003','20000000-0000-4000-8000-000000000005',3,'{"fixture":true}'::jsonb,encode(sha256(convert_to('{"fixture":true}'::jsonb::text,'UTF8')),'hex') FROM generate_series(5,6) n;
INSERT INTO schoolnet_private.school_bulletin_v2_cases(id,school_id,school_year_id,class_id,period_id,student_id,snapshot_id,state,requester_id,approver_id,row_version,document_revision)
 SELECT ('60000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid,s.school_id,s.school_year_id,s.class_id,s.period_id,s.student_id,s.id,'approved','20000000-0000-4000-8000-000000000006','20000000-0000-4000-8000-000000000002',11,3 FROM generate_series(5,6) n JOIN schoolnet_private.school_bulletin_v2_snapshots s ON s.id=('40000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid;
INSERT INTO schoolnet_private.school_bulletin_v2_events(school_id,case_id,actor_id,action,to_version)
 SELECT school_id,id,approver_id,'approval_granted',row_version FROM schoolnet_private.school_bulletin_v2_cases WHERE id IN ('60000000-0000-4000-8000-000000000005','60000000-0000-4000-8000-000000000006');
INSERT INTO storage.buckets VALUES('schoolnet-v2-pilot-private-pdf',false);
INSERT INTO storage.objects(id,bucket_id,name,version,updated_at,metadata,is_delete_marker)
 SELECT gen_random_uuid(),'schoolnet-v2-pilot-private-pdf','qa-c2a/'||id::text,'fixture',clock_timestamp(),'{"size":1000,"mimetype":"application/pdf"}',false FROM schoolnet_private.school_bulletin_v2_cases WHERE id IN ('60000000-0000-4000-8000-000000000005','60000000-0000-4000-8000-000000000006');
