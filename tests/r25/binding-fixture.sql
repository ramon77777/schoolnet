-- Minimal synthetic dependency schema for C.1 only; matches the column
-- types/keys used by the kernel. Does not remove or emulate R2's full constraints.
ALTER TABLE public.schoolnet_school_memberships ADD COLUMN assigned_at timestamptz NOT NULL DEFAULT clock_timestamp();
INSERT INTO auth.users(id,email_confirmed_at) SELECT ('20000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid,clock_timestamp() FROM generate_series(8,10) n;
INSERT INTO auth.sessions SELECT ('30000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid,('20000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid,clock_timestamp()+interval '1 hour' FROM generate_series(8,10) n;
INSERT INTO public.profiles SELECT ('20000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid,'school_admin' FROM generate_series(8,10) n;
INSERT INTO public.schoolnet_school_memberships(id,school_id,user_id,member_role,status,revoked_at) SELECT gen_random_uuid(),'10000000-0000-4000-8000-000000000001',('20000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid,'school_admin','active',NULL FROM generate_series(8,10) n;
CREATE TABLE schoolnet_private.school_bulletin_v2_snapshots(id uuid PRIMARY KEY, school_id uuid NOT NULL, school_year_id uuid NOT NULL,class_id uuid NOT NULL,period_id uuid NOT NULL,student_id uuid NOT NULL,document_revision integer NOT NULL,UNIQUE(school_id,id));
CREATE TABLE schoolnet_private.school_bulletin_v2_cases(id uuid PRIMARY KEY,school_id uuid NOT NULL,school_year_id uuid NOT NULL,class_id uuid NOT NULL,period_id uuid NOT NULL,student_id uuid NOT NULL,snapshot_id uuid NOT NULL,state text NOT NULL,requester_id uuid,approver_id uuid,row_version integer NOT NULL,document_revision integer NOT NULL,UNIQUE(school_id,id),FOREIGN KEY(school_id,snapshot_id) REFERENCES schoolnet_private.school_bulletin_v2_snapshots(school_id,id));
CREATE TABLE schoolnet_private.school_bulletin_v2_events(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),school_id uuid NOT NULL,case_id uuid NOT NULL,actor_id uuid NOT NULL,action text NOT NULL,to_version integer NOT NULL);
CREATE TABLE schoolnet_private.school_bulletin_v2_publication_mandates(case_id uuid NOT NULL);
CREATE TABLE schoolnet_private.school_bulletin_v2_publication_authorization_events(case_id uuid NOT NULL);
CREATE TABLE schoolnet_private.school_bulletin_v2_publication_requests(case_id uuid NOT NULL);
CREATE TABLE schoolnet_private.school_bulletin_v2_publication_events(case_id uuid NOT NULL,action text NOT NULL);
CREATE TABLE schoolnet_private.school_bulletin_v2_publication_file_receipts(case_id uuid NOT NULL);
CREATE TABLE schoolnet_private.school_bulletin_v2_publication_receipt_uses(case_id uuid NOT NULL);
CREATE TABLE schoolnet_private.school_bulletin_v2_family_test_access(case_id uuid NOT NULL);
-- One new synthetic approved case for each mode plus a historical case and a
-- case missing approval evidence. These are not hosted IDs or real people.
INSERT INTO schoolnet_private.school_bulletin_v2_snapshots
 SELECT ('40000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid,
 CASE WHEN n=2 THEN '10000000-0000-4000-8000-000000000002'::uuid ELSE '10000000-0000-4000-8000-000000000001'::uuid END,
 '50000000-0000-4000-8000-000000000001','50000000-0000-4000-8000-000000000002','50000000-0000-4000-8000-000000000003','20000000-0000-4000-8000-000000000005',3
 FROM generate_series(1,4) n;
INSERT INTO schoolnet_private.school_bulletin_v2_cases
 SELECT ('60000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid,s.school_id,s.school_year_id,s.class_id,s.period_id,s.student_id,s.id,'approved','20000000-0000-4000-8000-000000000006',CASE WHEN n=2 THEN '20000000-0000-4000-8000-000000000003'::uuid ELSE '20000000-0000-4000-8000-000000000002'::uuid END,11,3
 FROM generate_series(1,4) n JOIN schoolnet_private.school_bulletin_v2_snapshots s ON s.id=('40000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid;
INSERT INTO schoolnet_private.school_bulletin_v2_events(school_id,case_id,actor_id,action,to_version)
 SELECT school_id,id,approver_id,'approval_granted',row_version FROM schoolnet_private.school_bulletin_v2_cases WHERE id<>'60000000-0000-4000-8000-000000000004';
INSERT INTO schoolnet_private.school_bulletin_v2_publication_events VALUES
 ('60000000-0000-4000-8000-000000000003','published_specimen'),('60000000-0000-4000-8000-000000000003','withdrawn_specimen');
