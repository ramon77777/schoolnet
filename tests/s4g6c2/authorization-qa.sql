-- All values are fictional fixtures. Existing scope literals identify only the
-- disposable analogue of the single Schoolnet pilot, not real Auth accounts.
CREATE FUNCTION pg_temp.qa_expect(p_sql text,p_code text) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE got text;
BEGIN
 BEGIN EXECUTE p_sql; EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS got=RETURNED_SQLSTATE;END;
 IF got IS DISTINCT FROM p_code THEN RAISE EXCEPTION 'Expected SQLSTATE %, got % in %',p_code,got,p_sql;END IF;
END $f$;
CREATE FUNCTION pg_temp.qa_session(p_actor uuid,p_sid uuid,p_exp bigint) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
 PERFORM set_config('qa.actor',p_actor::text,true);
 PERFORM set_config('qa.claims',jsonb_build_object('sub',p_actor,'role','authenticated','session_id',p_sid,'exp',p_exp)::text,true);
END $f$;
DO $qa$
DECLARE
 sc uuid:='815e981c-b28a-4007-8f1a-7c5d53b7923e';yr uuid:='9583e1c8-528e-42f8-ac43-197da5a988d0';cl uuid:='87c9efab-0a3d-4926-b713-cea0e35c0e32';
 pe uuid:='1908827c-7349-442c-9ff8-8ff33835636e';stu uuid:='3610b265-040c-48b8-8a52-15da7d2185be';
 teacher uuid:='d93e36b4-c161-4855-a825-8978ecd7b744';approver uuid:='616cd60a-5d06-4451-8e85-9fcc583f2774';
 tm uuid:='f1e17723-8b9f-464a-8a62-7d16fb7e948c';am uuid:='09b47a6f-388b-4392-9f1c-6951f59a5f90';
 authorizer uuid:=gen_random_uuid();publisher uuid:=gen_random_uuid();stranger uuid:=gen_random_uuid();
 authorizer_mem uuid:=gen_random_uuid();publisher_mem uuid:=gen_random_uuid();student_mem uuid:=gen_random_uuid();
 au_session uuid:=gen_random_uuid();pu_session uuid:=gen_random_uuid();ap_session uuid:=gen_random_uuid();stranger_session uuid:=gen_random_uuid();
 case_id_value uuid:=gen_random_uuid();policy_id_value uuid:=gen_random_uuid();snapshot_id_value uuid:=gen_random_uuid();old_snapshot uuid:=gen_random_uuid();
 art uuid:=gen_random_uuid();old_art uuid:=gen_random_uuid();visa uuid:=gen_random_uuid();mandate uuid:=gen_random_uuid();publisher_mandate uuid:=gen_random_uuid();
 principal uuid:=gen_random_uuid();sub uuid:=gen_random_uuid();assignment uuid:=gen_random_uuid();stamp timestamptz:=clock_timestamp();
 projection jsonb;old_projection jsonb;digest text;old_digest text;sha text:=repeat('a',64);old_sha text:=repeat('b',64);
 path text:='qa/private/fictitious-school/student/period/revision-3.pdf';old_path text:='qa/private/fictitious-school/student/period/revision-2.pdf';
 fp text;old_fp text;exp bigint:=floor(extract(epoch FROM clock_timestamp()+interval '1 hour'))::bigint;
 key1 uuid:=gen_random_uuid();key2 uuid:=gen_random_uuid();key3 uuid:=gen_random_uuid();event1 uuid;event2 uuid;v jsonb;call text;before_proofs text;after_proofs text;
BEGIN
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_publication_mandates) OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_publication_authorization_events) THEN RAISE EXCEPTION 'NOT_EMPTY';END IF;
 IF EXISTS(SELECT 1 FROM unnest(array['anon','authenticated','service_role']) r
  CROSS JOIN unnest(array['school_bulletin_v2_publication_mandates','school_bulletin_v2_publication_authorization_events']) t
  CROSS JOIN unnest(array['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER']) a
  WHERE has_table_privilege(r,'schoolnet_private.'||t,a))
 OR EXISTS(SELECT 1 FROM unnest(array['anon','authenticated','service_role']) r WHERE
  has_function_privilege(r,'schoolnet_private.s4g6c_record_authorization(uuid,integer,text,text,uuid,uuid,text)','EXECUTE')
  OR has_function_privilege(r,'schoolnet_private.s4g6c_publication_mandate(uuid,text)','EXECUTE'))
 OR (SELECT count(*) FROM pg_class WHERE oid IN ('schoolnet_private.school_bulletin_v2_publication_mandates'::regclass,'schoolnet_private.school_bulletin_v2_publication_authorization_events'::regclass) AND relrowsecurity)<>2
 THEN RAISE EXCEPTION 'ACL_OR_RLS';END IF;
 INSERT INTO public.schoolnet_schools VALUES(sc,'SCH-000001','Collège Test Code Auto','active');
 INSERT INTO public.school_years VALUES(yr);
 INSERT INTO public.classes VALUES(cl,sc,yr,'6e A','school');
 INSERT INTO schoolnet_private.school_grading_periods VALUES(pe,sc,yr,'T1');
 INSERT INTO public.profiles VALUES(teacher,'teacher'),(approver,'school_admin'),(stu,'student'),(authorizer,'school_admin'),(publisher,'school_admin'),(stranger,'parent');
 INSERT INTO auth.users(id) VALUES(authorizer),(publisher),(approver),(stranger);
 INSERT INTO auth.sessions VALUES(au_session,authorizer,stamp+interval '2 hours'),(pu_session,publisher,stamp+interval '2 hours'),(ap_session,approver,stamp+interval '2 hours'),(stranger_session,stranger,stamp+interval '2 hours');
 INSERT INTO public.schoolnet_school_memberships VALUES(tm,sc,teacher,'teacher','active','2026-11-20T08:29:51.891837+00:00',NULL),(am,sc,approver,'school_admin','active','2026-11-10T13:09:34.471885+00:00',NULL),
 (authorizer_mem,sc,authorizer,'school_admin','active',stamp,NULL),(publisher_mem,sc,publisher,'school_admin','active',stamp,NULL),(student_mem,sc,stu,'student','active',stamp,NULL);
 INSERT INTO public.schoolnet_school_student_class_assignments VALUES(gen_random_uuid(),sc,cl,yr,stu,'active',NULL);
 INSERT INTO public.academic_subjects VALUES(sub,sc,true);
 INSERT INTO public.schoolnet_school_teacher_subject_assignments VALUES(assignment,sc,cl,yr,teacher,sub,'active',stamp,NULL);
 INSERT INTO schoolnet_private.school_class_principal_mandates(id,school_id,class_id,school_year_id,teacher_id,membership_id,membership_assigned_at,assignment_snapshot,granted_by,grant_reason)
 VALUES(principal,sc,cl,yr,teacher,tm,'2026-11-20T08:29:51.891837+00:00',jsonb_build_object(assignment::text,to_jsonb(stamp)),approver,'QA fictif');
 INSERT INTO schoolnet_private.school_bulletin_v2_grants(school_id,user_id,capability,valid_from,valid_until,mandate_verified)
 VALUES(sc,teacher,'submit',stamp-interval '1 day',stamp+interval '1 day',true),(sc,approver,'decide',stamp-interval '1 day',stamp+interval '1 day',true);
 INSERT INTO schoolnet_private.school_bulletin_v2_policy_versions(id,school_id,school_year_id,class_id,period_id,revision,required_fields,status,approved_at)
 VALUES(policy_id_value,sc,yr,cl,pe,'QA','["subject_appreciations","general_appreciation"]','approved',stamp);
 projection:=jsonb_build_object('projection','schoolnet_v2_pedagogical_draft_v1','principalMandateId',principal,'professional',jsonb_build_object('format','SCHOOLNET_PROFESSIONAL_A4_V1','pilotOnly',true),'marker','R3 fictional');
 old_projection:=projection||'{"marker":"R2 fictional"}'::jsonb;
 digest:=encode(sha256(convert_to(projection::text,'UTF8')),'hex');old_digest:=encode(sha256(convert_to(old_projection::text,'UTF8')),'hex');
 INSERT INTO schoolnet_private.school_bulletin_v2_snapshots(id,school_id,school_year_id,class_id,period_id,student_id,policy_id,source_projection,source_digest,document_revision)
 VALUES(old_snapshot,sc,yr,cl,pe,stu,policy_id_value,old_projection,old_digest,2),(snapshot_id_value,sc,yr,cl,pe,stu,policy_id_value,projection,digest,3);
 INSERT INTO schoolnet_private.school_bulletin_v2_cases(id,school_id,school_year_id,class_id,period_id,student_id,snapshot_id,state,requester_id,approver_id,row_version,open_key,document_revision)
 VALUES(case_id_value,sc,yr,cl,pe,stu,snapshot_id_value,'approved',teacher,approver,11,'qa-previous-case',3);
 INSERT INTO schoolnet_private.school_bulletin_v2_events(school_id,case_id,actor_id,action,from_state,to_state,from_version,to_version,idempotency_key)
 VALUES(sc,case_id_value,approver,'approval_granted','submitted','approved',6,7,'qa-old-approval'),(sc,case_id_value,approver,'approval_granted','submitted','approved',10,11,'qa-new-approval');
 INSERT INTO storage.buckets VALUES('schoolnet-v2-pilot-private-pdf',false);
 INSERT INTO storage.objects VALUES(gen_random_uuid(),'schoolnet-v2-pilot-private-pdf',path,'R3',stamp,'{"size":1000,"mimetype":"application/pdf"}',NULL,false),(gen_random_uuid(),'schoolnet-v2-pilot-private-pdf',old_path,'R2',stamp,'{"size":900,"mimetype":"application/pdf"}',NULL,false);
 fp:=schoolnet_private.s4g6b_object_fingerprint(path,1000);old_fp:=schoolnet_private.s4g6b_object_fingerprint(old_path,900);
 INSERT INTO schoolnet_private.school_bulletin_v2_pdf_artifacts(id,school_id,case_id,snapshot_id,document_revision,object_path,pdf_sha256,source_digest,bytes,object_fingerprint,prepared_by,prepared_case_version)
 VALUES(old_art,sc,case_id_value,old_snapshot,2,old_path,old_sha,old_digest,900,old_fp,approver,7),(art,sc,case_id_value,snapshot_id_value,3,path,sha,digest,1000,fp,approver,11);
 INSERT INTO schoolnet_private.school_bulletin_v2_pilot_visas(artifact_id,actor_id,case_version,pdf_sha256) VALUES(old_art,approver,7,old_sha);
 INSERT INTO schoolnet_private.school_bulletin_v2_publication_mandates(id,school_id,case_id,user_id,membership_id,membership_assigned_at,capability,decision_reference,valid_from,valid_until)
 VALUES(mandate,sc,case_id_value,authorizer,authorizer_mem,stamp,'authorize_publication','QA owner decision',stamp-interval '1 day',stamp+interval '1 day'),
 (publisher_mandate,sc,case_id_value,publisher,publisher_mem,stamp,'execute_publication','QA owner decision',stamp-interval '1 day',stamp+interval '1 day');
 call:=format('SELECT schoolnet_private.s4g6c_record_authorization(%L,11,%L,%L,NULL,%L,NULL)',case_id_value,sha,'authorize',key1);
 PERFORM pg_temp.qa_session(approver,ap_session,exp);PERFORM pg_temp.qa_expect(call,'42501');
 PERFORM pg_temp.qa_session(publisher,pu_session,exp);PERFORM pg_temp.qa_expect(call,'42501');
 PERFORM pg_temp.qa_session(stranger,stranger_session,exp);PERFORM pg_temp.qa_expect(call,'42501');
 PERFORM pg_temp.qa_session(authorizer,au_session,exp-7200);PERFORM pg_temp.qa_expect(call,'42501');
 PERFORM pg_temp.qa_session(authorizer,au_session,exp);PERFORM pg_temp.qa_expect(call,'42501'); -- missing exact R3 visa
 INSERT INTO schoolnet_private.school_bulletin_v2_pilot_visas(id,artifact_id,actor_id,case_version,pdf_sha256) VALUES(visa,art,approver,11,sha);
 SELECT md5(string_agg(to_jsonb(x)::text,'|' ORDER BY x.id)) INTO before_proofs FROM (SELECT id,to_jsonb(z) AS data FROM schoolnet_private.school_bulletin_v2_snapshots z UNION ALL SELECT id,to_jsonb(z) FROM schoolnet_private.school_bulletin_v2_pdf_artifacts z UNION ALL SELECT id,to_jsonb(z) FROM schoolnet_private.school_bulletin_v2_pilot_visas z) x;
 PERFORM pg_temp.qa_expect(format('SELECT schoolnet_private.s4g6c_record_authorization(%L,7,%L,%L,NULL,%L,NULL)',case_id_value,old_sha,'authorize',key1),'PT409');
 PERFORM pg_temp.qa_expect(format('SELECT schoolnet_private.s4g6c_record_authorization(%L,11,%L,%L,NULL,%L,NULL)',case_id_value,old_sha,'authorize',key1),'42501');
 UPDATE storage.buckets SET public=true;
 PERFORM pg_temp.qa_expect(call,'42501');UPDATE storage.buckets SET public=false;
 UPDATE storage.objects SET version='wrong' WHERE name=path;
 PERFORM pg_temp.qa_expect(call,'42501');UPDATE storage.objects SET version='R3' WHERE name=path;
 UPDATE public.schoolnet_school_memberships SET assigned_at=stamp+interval '1 second' WHERE id=authorizer_mem;
 PERFORM pg_temp.qa_expect(call,'42501');UPDATE public.schoolnet_school_memberships SET assigned_at=stamp WHERE id=authorizer_mem;
 UPDATE schoolnet_private.school_bulletin_v2_grants SET revoked_at=clock_timestamp() WHERE capability='submit';
 PERFORM pg_temp.qa_expect(call,'42501');UPDATE schoolnet_private.school_bulletin_v2_grants SET revoked_at=NULL WHERE capability='submit';
 v:=schoolnet_private.s4g6c_record_authorization(case_id_value,11,sha,'authorize',NULL,key1,NULL);
 event1:=(v->>'eventId')::uuid;
 IF v->>'status' IS DISTINCT FROM 'authorized_pending_checks' OR v->'publicationEnabled' IS DISTINCT FROM 'false'::jsonb OR v->'replayed' IS DISTINCT FROM 'false'::jsonb OR v ? 'path' THEN RAISE EXCEPTION 'AUTHORIZATION_RESULT';END IF;
 v:=schoolnet_private.s4g6c_record_authorization(case_id_value,11,sha,'authorize',NULL,key1,NULL);
 IF v->'replayed' IS DISTINCT FROM 'true'::jsonb OR v->>'eventId' IS DISTINCT FROM event1::text THEN RAISE EXCEPTION 'IDEMPOTENCY';END IF;
 PERFORM pg_temp.qa_expect(format('SELECT schoolnet_private.s4g6c_record_authorization(%L,11,%L,%L,%L,%L,NULL)',case_id_value,sha,'authorize',event1,key2),'PT409');
 -- Case remains pedagogically approved; authorization does not modify history.
 IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_cases WHERE id=case_id_value AND state='approved' AND row_version=11 AND publication_authorizer_id IS NULL)
 OR (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_events)<>2 THEN RAISE EXCEPTION 'CASE_MUTATED';END IF;
 -- Correction/changed Storage invalidates the old authorization replay but does not block cancellation.
 UPDATE schoolnet_private.school_bulletin_v2_cases SET state='correction_requested',row_version=12,approver_id=NULL WHERE id=case_id_value;
 UPDATE storage.buckets SET public=true;
 PERFORM pg_temp.qa_expect(call,'PT409');
 v:=schoolnet_private.s4g6c_record_authorization(case_id_value,11,sha,'cancel',event1,key2,'QA annulation après correction');
 event2:=(v->>'eventId')::uuid;
 IF v->>'status' IS DISTINCT FROM 'authorization_cancelled' OR v->'publicationEnabled' IS DISTINCT FROM 'false'::jsonb THEN RAISE EXCEPTION 'CANCEL';END IF;
 v:=schoolnet_private.s4g6c_record_authorization(case_id_value,11,sha,'cancel',event1,key2,'QA annulation après correction');
 IF v->>'eventId' IS DISTINCT FROM event2::text OR v->'replayed' IS DISTINCT FROM 'true'::jsonb THEN RAISE EXCEPTION 'CANCEL_REPLAY';END IF;
 PERFORM pg_temp.qa_expect(call,'PT409');
 PERFORM pg_temp.qa_expect(format('UPDATE schoolnet_private.school_bulletin_v2_publication_authorization_events SET reason=%L WHERE id=%L','tamper',event1),'42501');
 PERFORM pg_temp.qa_expect(format('DELETE FROM schoolnet_private.school_bulletin_v2_publication_authorization_events WHERE id=%L',event2),'42501');
 PERFORM pg_temp.qa_expect(format('UPDATE schoolnet_private.school_bulletin_v2_publication_mandates SET capability=%L WHERE id=%L','withdraw',mandate),'42501');
 UPDATE schoolnet_private.school_bulletin_v2_publication_mandates SET revoked_at=clock_timestamp(),revoke_reason='QA révocation' WHERE id=mandate;
 PERFORM pg_temp.qa_expect(format('UPDATE schoolnet_private.school_bulletin_v2_publication_mandates SET revoked_at=NULL,revoke_reason=NULL WHERE id=%L',mandate),'42501');
 PERFORM pg_temp.qa_expect(format('SELECT schoolnet_private.s4g6c_record_authorization(%L,11,%L,%L,%L,%L,%L)',case_id_value,sha,'cancel',event1,key2,'QA annulation après correction'),'42501');
 SELECT md5(string_agg(to_jsonb(x)::text,'|' ORDER BY x.id)) INTO after_proofs FROM (SELECT id,to_jsonb(z) AS data FROM schoolnet_private.school_bulletin_v2_snapshots z UNION ALL SELECT id,to_jsonb(z) FROM schoolnet_private.school_bulletin_v2_pdf_artifacts z UNION ALL SELECT id,to_jsonb(z) FROM schoolnet_private.school_bulletin_v2_pilot_visas z) x;
 IF before_proofs IS DISTINCT FROM after_proofs OR (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_publication_authorization_events)<>2 OR to_regclass('schoolnet_private.school_bulletin_v2_publications') IS NOT NULL THEN RAISE EXCEPTION 'HISTORY_OR_PUBLICATION';END IF;
END $qa$;
SELECT 'S4-G6-C2A AUTHORIZATION CONTRACT PASS';
