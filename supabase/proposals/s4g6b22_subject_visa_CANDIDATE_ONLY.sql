-- S4-G.6-B2.2: per-subject pilot identification and explicit visas.
-- Independent of the historic G6-A/B snapshot/PDF; not an official signature.
BEGIN;
SET LOCAL lock_timeout='4s';
SET LOCAL statement_timeout='60s';
DO $guard$
BEGIN
 IF to_regclass('schoolnet_private.school_bulletin_v2_subject_visa_events') IS NOT NULL
 OR to_regprocedure('schoolnet_private.s4g6b21_ranking_preview(uuid,uuid,uuid,uuid)') IS NULL
 OR to_regclass('schoolnet_private.school_bulletin_v2_publications') IS NOT NULL
 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_cases WHERE school_id='815e981c-b28a-4007-8f1a-7c5d53b7923e' AND class_id='87c9efab-0a3d-4926-b713-cea0e35c0e32' AND student_id='3610b265-040c-48b8-8a52-15da7d2185be' AND period_id='1908827c-7349-442c-9ff8-8ff33835636e' AND state='approved' AND document_revision=1 AND row_version=3)
 THEN RAISE EXCEPTION 'S4G6B22_PREFLIGHT';END IF;
END $guard$;
CREATE TABLE schoolnet_private.school_bulletin_v2_subject_visa_events(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 school_id uuid NOT NULL REFERENCES public.schoolnet_schools(id) CHECK(school_id='815e981c-b28a-4007-8f1a-7c5d53b7923e'),
 school_year_id uuid NOT NULL REFERENCES public.school_years(id) CHECK(school_year_id='9583e1c8-528e-42f8-ac43-197da5a988d0'),
 class_id uuid NOT NULL REFERENCES public.classes(id) CHECK(class_id='87c9efab-0a3d-4926-b713-cea0e35c0e32'),
 period_id uuid NOT NULL REFERENCES schoolnet_private.school_grading_periods(id) CHECK(period_id='1908827c-7349-442c-9ff8-8ff33835636e'),
 student_id uuid NOT NULL REFERENCES public.profiles(id) CHECK(student_id='3610b265-040c-48b8-8a52-15da7d2185be'),
 subject_id uuid NOT NULL REFERENCES public.academic_subjects(id) CHECK(subject_id IN ('b1b1bf50-7a05-4d24-b0f6-296d603703f8','4fd42dc1-7cfd-4a80-b20c-4b673a2dcf7d')),
 teacher_id uuid NOT NULL REFERENCES public.profiles(id) CHECK(teacher_id='d93e36b4-c161-4855-a825-8978ecd7b744'),
 teacher_assignment_id uuid NOT NULL REFERENCES public.schoolnet_school_teacher_subject_assignments(id),
 draft_id uuid NOT NULL REFERENCES schoolnet_private.school_bulletin_pedagogical_draft_events(id),
 authority_stamp text NOT NULL CHECK(authority_stamp ~ '^[0-9a-f]{32}$'),
 source_digest text NOT NULL CHECK(source_digest ~ '^[0-9a-f]{64}$'),
 teacher_name text NOT NULL CHECK(char_length(btrim(teacher_name)) BETWEEN 1 AND 500),
 sequence_no integer NOT NULL CHECK(sequence_no BETWEEN 1 AND 1000),
 action text NOT NULL CHECK(action IN ('signed','revoked')),
 previous_id uuid UNIQUE REFERENCES schoolnet_private.school_bulletin_v2_subject_visa_events(id),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK((sequence_no=1 AND previous_id IS NULL AND action='signed') OR (sequence_no>1 AND previous_id IS NOT NULL)),
 UNIQUE(school_id,school_year_id,class_id,period_id,student_id,subject_id,sequence_no)
);
ALTER TABLE schoolnet_private.school_bulletin_v2_subject_visa_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE schoolnet_private.school_bulletin_v2_subject_visa_events FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER s4g6b22_immutable BEFORE UPDATE OR DELETE ON schoolnet_private.school_bulletin_v2_subject_visa_events
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4d3k_immutable();

-- Internal single-subject projection. Same eligibility and numeric kernel as G4-A.
-- The raw grade evidence remains entirely within this inaccessible helper.
-- Only the explicit pilot subject, not the entire report, is signed.
CREATE FUNCTION schoolnet_private.s4g6b22_source(p_school uuid,p_period uuid,p_class uuid,p_student uuid,p_subject uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE yr uuid; curriculum uuid; curriculum_stamp timestamptz; subject_name text;
 names jsonb; n integer; n_valid integer; a_id uuid; teacher_id uuid; teacher_name text; authority text;
 expected jsonb; evaluations jsonb; avg_result jsonb; draft schoolnet_private.school_bulletin_pedagogical_draft_events%ROWTYPE;
 enrol jsonb; base jsonb; digest text;
BEGIN
 PERFORM schoolnet_private.s4g6a_scope(p_school,p_period,p_class,p_student);
 IF p_subject IS NULL OR p_subject NOT IN ('b1b1bf50-7a05-4d24-b0f6-296d603703f8'::uuid,'4fd42dc1-7cfd-4a80-b20c-4b673a2dcf7d'::uuid) THEN RAISE EXCEPTION 'S4G6B22_SUBJECT_DENIED' USING ERRCODE='42501';END IF;
 SELECT gp.school_year_id INTO STRICT yr FROM schoolnet_private.school_grading_periods gp WHERE gp.id=p_period AND gp.school_id=p_school;
 SELECT cu.id,cu.updated_at,s.name INTO curriculum,curriculum_stamp,subject_name
 FROM schoolnet_private.school_official_curricula cu
 JOIN schoolnet_private.school_official_curriculum_subjects cs ON cs.curriculum_id=cu.id AND cs.subject_id=p_subject
 JOIN public.academic_subjects s ON s.id=cs.subject_id AND s.is_active AND (s.school_id IS NULL OR s.school_id=p_school)
 WHERE cu.school_id=p_school AND cu.school_year_id=yr AND cu.class_id=p_class AND cu.period_id=p_period AND cu.status='approved';
 IF curriculum IS NULL THEN RAISE EXCEPTION 'S4G6B22_CURRICULUM_REQUIRED' USING ERRCODE='42501';END IF;
 SELECT count(*) INTO n FROM public.schoolnet_school_teacher_subject_assignments a
 WHERE a.school_id=p_school AND a.class_id=p_class AND a.school_year_id=yr AND a.subject_id=p_subject AND a.status='active' AND a.revoked_at IS NULL;
 IF n>20 THEN RAISE EXCEPTION 'S4G6B22_ASSIGNMENT_LIMIT' USING ERRCODE='54000';END IF;
 SELECT count(*),COALESCE(jsonb_agg(q.name ORDER BY q.name,q.id),'[]'::jsonb)
 INTO n_valid,names FROM (
  SELECT a.id,NULLIF(btrim(p.full_name),'') AS name
  FROM public.schoolnet_school_teacher_subject_assignments a
  JOIN public.schoolnet_school_memberships m ON m.school_id=a.school_id AND m.user_id=a.teacher_id AND m.member_role='teacher' AND m.status='active' AND m.revoked_at IS NULL
  JOIN public.profiles p ON p.id=a.teacher_id AND p.role::text='teacher'
  WHERE a.school_id=p_school AND a.class_id=p_class AND a.school_year_id=yr AND a.subject_id=p_subject AND a.status='active' AND a.revoked_at IS NULL
  AND char_length(btrim(p.full_name)) BETWEEN 1 AND 500
 ) q;
 base:=jsonb_build_object('subjectId',p_subject,'subjectName',subject_name,'teachers',names,'averageOn20',NULL,'coefficient',NULL,
 'appreciation',NULL,'draftId',NULL,'teacherId',NULL,'assignmentId',NULL,'authorityStamp',NULL,'digest',NULL);
 IF n=0 THEN RETURN base||jsonb_build_object('state','unassigned');END IF;
 IF n<>1 OR n_valid<>1 THEN RETURN base||jsonb_build_object('state','assignment_review');END IF;
 SELECT a.id,a.teacher_id,btrim(p.full_name),
 md5(a.id::text||':'||extract(epoch from a.assigned_at)::text||':'||m.id::text||':'||extract(epoch from m.assigned_at)::text)
 INTO STRICT a_id,teacher_id,teacher_name,authority
 FROM public.schoolnet_school_teacher_subject_assignments a
 JOIN public.schoolnet_school_memberships m ON m.school_id=a.school_id AND m.user_id=a.teacher_id AND m.member_role='teacher' AND m.status='active' AND m.revoked_at IS NULL
 JOIN public.profiles p ON p.id=a.teacher_id AND p.role::text='teacher'
 WHERE a.school_id=p_school AND a.class_id=p_class AND a.school_year_id=yr AND a.subject_id=p_subject AND a.status='active' AND a.revoked_at IS NULL;
 -- Current enrollment version also belongs to the signature evidence.
 SELECT jsonb_build_object('assignment',a.id,'assignedAt',a.assigned_at,'membership',m.id,'membershipAt',m.assigned_at)
 INTO STRICT enrol FROM public.schoolnet_school_student_class_assignments a
 JOIN public.schoolnet_school_memberships m ON m.school_id=a.school_id AND m.user_id=a.student_id AND m.member_role='student' AND m.status='active' AND m.revoked_at IS NULL
 WHERE a.school_id=p_school AND a.class_id=p_class AND a.school_year_id=yr AND a.student_id=p_student AND a.status='active' AND a.revoked_at IS NULL;
 SELECT jsonb_build_array(jsonb_build_object('subjectId',p_subject,'coefficient',co.coefficient,'participation','required','coefficientUpdatedAt',co.updated_at))
 INTO expected FROM (SELECT 1) anchor LEFT JOIN schoolnet_private.school_period_subject_coefficients co ON co.period_id=p_period AND co.class_id=p_class AND co.subject_id=p_subject;
 WITH eligible AS (
 SELECT DISTINCT a.id AS assessment_id,cl.subject_id,setting.coefficient,a.max_score,
 a.updated_at AS assessment_updated,setting.updated_at AS setting_updated,al.id AS assessment_link,al.linked_at AS assessment_link_at,
 cl.id AS course_link,cl.linked_at AS course_link_at
 FROM schoolnet_private.school_official_assessment_coefficients setting
 JOIN public.assessments a ON a.id=setting.assessment_id AND a.status::text IN ('published','closed')
 JOIN schoolnet_private.school_assessment_links al ON al.assessment_id=a.id AND al.status='active' AND al.revoked_at IS NULL
 JOIN schoolnet_private.school_course_links cl ON cl.id=al.school_course_link_id AND cl.course_id=a.course_id AND cl.school_id=p_school
 AND cl.school_year_id=yr AND cl.class_id=p_class AND cl.subject_id=p_subject AND cl.status='active' AND cl.revoked_at IS NULL AND cl.teacher_id=a.created_by
 JOIN public.courses course ON course.id=cl.course_id AND course.created_by=cl.teacher_id AND course.status::text='active'
 JOIN public.schoolnet_school_teacher_subject_assignments ta ON ta.id=cl.teacher_assignment_id AND ta.school_id=cl.school_id
 AND ta.school_year_id=cl.school_year_id AND ta.class_id=cl.class_id AND ta.subject_id=cl.subject_id AND ta.teacher_id=cl.teacher_id AND ta.status='active' AND ta.revoked_at IS NULL
 JOIN public.schoolnet_school_memberships tm ON tm.school_id=p_school AND tm.user_id=cl.teacher_id AND tm.member_role='teacher' AND tm.status='active' AND tm.revoked_at IS NULL
 JOIN public.profiles t ON t.id=cl.teacher_id AND t.role::text='teacher'
 JOIN schoolnet_private.school_official_curriculum_subjects cs ON cs.curriculum_id=curriculum AND cs.subject_id=cl.subject_id
 WHERE setting.period_id=p_period AND setting.include_in_average=true
 ), evaluated AS (
 SELECT e.*,sub.id AS submission_id,sub.updated_at AS submission_updated,sub.status::text='published' AND sub.published_at IS NOT NULL
 AND sub.score IS NOT NULL AND e.max_score>0 AND sub.score>=0 AND sub.score<=e.max_score AS valid,sub.score,sub.published_at
 FROM eligible e LEFT JOIN public.assessment_submissions sub ON sub.assessment_id=e.assessment_id AND sub.student_id=p_student
 )
 SELECT COALESCE(jsonb_agg(jsonb_build_object('assessmentId',e.assessment_id,'subjectId',e.subject_id,'coefficient',e.coefficient,
 'includeInAverage',true,'status',CASE WHEN e.valid THEN 'published' ELSE 'unpublished' END,
 'score',CASE WHEN e.valid THEN e.score ELSE NULL END,'maxScore',CASE WHEN e.max_score>0 THEN e.max_score ELSE NULL END,
 'publishedAt',CASE WHEN e.valid THEN e.published_at ELSE NULL END,
 'submissionId',e.submission_id,'submissionUpdatedAt',e.submission_updated,'assessmentUpdatedAt',e.assessment_updated,
 'settingUpdatedAt',e.setting_updated,'assessmentLink',e.assessment_link,'assessmentLinkAt',e.assessment_link_at,
 'courseLink',e.course_link,'courseLinkAt',e.course_link_at) ORDER BY e.assessment_id,e.assessment_link,e.course_link,e.submission_id),'[]'::jsonb)
 INTO evaluations FROM evaluated e;
 IF jsonb_array_length(evaluations)>500 THEN RAISE EXCEPTION 'S4G6B22_EVALUATION_LIMIT' USING ERRCODE='54000';END IF;
 avg_result:=schoolnet_private.compute_official_general_average_preview(expected,evaluations,true,'active');
 SELECT * INTO draft FROM schoolnet_private.school_bulletin_pedagogical_draft_events d
 WHERE d.school_id=p_school AND d.school_year_id=yr AND d.class_id=p_class AND d.period_id=p_period AND d.student_id=p_student
 AND d.subject_id=p_subject AND d.actor_id=teacher_id AND d.teacher_assignment_id=a_id AND d.authority_stamp=authority
 ORDER BY d.created_at DESC,d.id DESC LIMIT 1;
 base:=base||jsonb_build_object('teacherId',teacher_id,'assignmentId',a_id,'authorityStamp',authority,
 'averageOn20',avg_result->'subjects'->0->'averageOn20','coefficient',expected->0->'coefficient',
 'appreciation',draft.body,'draftId',draft.id);
 IF avg_result->>'state'<>'ready' THEN RETURN base||jsonb_build_object('state','results_incomplete');END IF;
 IF draft.id IS NULL OR char_length(btrim(draft.body)) NOT BETWEEN 1 AND 1000 THEN RETURN base||jsonb_build_object('state','appreciation_missing');END IF;
 digest:=encode(sha256(convert_to(jsonb_build_object('rule','PILOT_SUBJECT_VISA_V1','school',p_school,'year',yr,'class',p_class,'period',p_period,
 'student',p_student,'enrollment',enrol,'subject',p_subject,'subjectName',subject_name,'teacher',teacher_id,'teacherName',teacher_name,
 'assignment',a_id,'authority',authority,'curriculum',curriculum,'curriculumUpdatedAt',curriculum_stamp,'expected',expected,
 'evaluations',evaluations,'draft',draft.id,'appreciation',draft.body,'average',avg_result->'subjects'->0->'averageOn20')::text,'UTF8')),'hex');
 RETURN base||jsonb_build_object('state','ready','digest',digest);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g6b22_source(uuid,uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.s4g6b22_read(p_school uuid,p_period uuid,p_class uuid,p_student uuid,p_subject uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE yr uuid; source jsonb; sub uuid; rows jsonb:='[]'; status text; last_event schoolnet_private.school_bulletin_v2_subject_visa_events%ROWTYPE; own boolean:=p_subject IS NOT NULL;
BEGIN
 PERFORM schoolnet_private.s4g6a_scope(p_school,p_period,p_class,p_student);
 IF own THEN
  SELECT a.yr INTO STRICT yr FROM schoolnet_private.s4g4_draft_authority(p_school,p_period,p_class,p_student,p_subject) a;
 ELSE yr:=schoolnet_private.s4g4_read_scope(p_school,p_period,p_class);END IF;
 FOR sub IN SELECT cs.subject_id FROM schoolnet_private.school_official_curricula cu JOIN schoolnet_private.school_official_curriculum_subjects cs ON cs.curriculum_id=cu.id
 WHERE cu.school_id=p_school AND cu.school_year_id=yr AND cu.class_id=p_class AND cu.period_id=p_period AND cu.status='approved'
 AND (NOT own OR cs.subject_id=p_subject) ORDER BY cs.subject_id
 LOOP
  source:=schoolnet_private.s4g6b22_source(p_school,p_period,p_class,p_student,sub);
  SELECT * INTO last_event FROM schoolnet_private.school_bulletin_v2_subject_visa_events e
  WHERE e.school_id=p_school AND e.school_year_id=yr AND e.class_id=p_class AND e.period_id=p_period AND e.student_id=p_student AND e.subject_id=sub
  ORDER BY e.sequence_no DESC LIMIT 1;
  status:=CASE WHEN last_event.id IS NULL THEN 'pending' WHEN last_event.action='revoked' THEN 'revoked'
   WHEN source->>'state'='ready' AND last_event.source_digest=source->>'digest' AND last_event.teacher_id::text=source->>'teacherId' THEN 'valid' ELSE 'stale' END;
  rows:=rows||jsonb_build_array(jsonb_build_object('subjectId',sub,'subjectName',source->'subjectName','teachers',source->'teachers',
   'state',source->'state','visaState',status,'visaAt',CASE WHEN status='valid' THEN last_event.created_at ELSE NULL END,
   'averageOn20',source->'averageOn20','coefficient',source->'coefficient','appreciation',CASE WHEN own THEN source->'appreciation' ELSE 'null'::jsonb END,
   'expectedDigest',CASE WHEN own AND source->>'teacherId'=auth.uid()::text THEN source->'digest' ELSE 'null'::jsonb END,
   'lastEventId',CASE WHEN own AND source->>'teacherId'=auth.uid()::text THEN last_event.id ELSE NULL END,
   'canSign',COALESCE(own AND source->>'teacherId'=auth.uid()::text AND source->>'state'='ready' AND status<>'valid',false),
   'canRevoke',COALESCE(own AND source->>'teacherId'=auth.uid()::text AND status='valid',false)));
 END LOOP;
 IF jsonb_array_length(rows) NOT BETWEEN 1 AND 2 OR (own AND jsonb_array_length(rows)<>1) THEN RAISE EXCEPTION 'S4G6B22_SCOPE' USING ERRCODE='42501';END IF;
 RETURN jsonb_build_object('schoolId',p_school,'schoolYearId',yr,'classId',p_class,'periodId',p_period,'studentId',p_student,
 'subjectId',p_subject,'previewOnly',true,'subjects',rows);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g6b22_read(uuid,uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4g6b22_read(uuid,uuid,uuid,uuid,uuid) TO authenticated;
CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_subject_visas(p_school_id uuid,p_period_id uuid,p_class_id uuid,p_student_id uuid,p_subject_id uuid DEFAULT NULL)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g6b22_read(p_school_id,p_period_id,p_class_id,p_student_id,p_subject_id);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_v2_pilot_subject_visas(uuid,uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.schoolnet_bulletin_v2_pilot_subject_visas(uuid,uuid,uuid,uuid,uuid) TO authenticated;

CREATE FUNCTION schoolnet_private.s4g6b22_write(p_school uuid,p_period uuid,p_class uuid,p_student uuid,p_subject uuid,p_action text,p_digest text,p_previous uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE actor uuid:=auth.uid(); claims jsonb:=auth.jwt(); sess uuid; expires bigint; a record; src jsonb; e schoolnet_private.school_bulletin_v2_subject_visa_events%ROWTYPE; new_event uuid;
BEGIN
 IF actor IS DISTINCT FROM 'd93e36b4-c161-4855-a825-8978ecd7b744'::uuid OR public.get_my_role()::text IS DISTINCT FROM 'teacher'
 OR p_subject IS NULL OR p_action IS NULL OR p_action NOT IN ('signed','revoked') OR p_digest IS NULL OR p_digest !~ '^[0-9a-f]{64}$'
 OR claims->>'sub' IS DISTINCT FROM actor::text OR claims->>'role' IS DISTINCT FROM 'authenticated'
 OR COALESCE(claims->>'session_id','') !~ '^[0-9a-fA-F-]{36}$' OR COALESCE(claims->>'exp','') !~ '^[0-9]{1,12}$'
 THEN RAISE EXCEPTION 'S4G6B22_WRITE_DENIED' USING ERRCODE='42501';END IF;
 sess:=(claims->>'session_id')::uuid;expires:=(claims->>'exp')::bigint;
 IF expires<=extract(epoch FROM clock_timestamp()) OR current_setting('transaction_isolation')<>'read committed'
 THEN RAISE EXCEPTION 'S4G6B22_SESSION_EXPIRED' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.s4g6a_scope(p_school,p_period,p_class,p_student);
 SELECT * INTO STRICT a FROM schoolnet_private.s4g4_draft_authority(p_school,p_period,p_class,p_student,p_subject);
 -- Same lock as saving this teacher's appreciation. No global locks.
 PERFORM pg_advisory_xact_lock(hashtextextended(p_school::text||':'||p_period::text||':'||p_class::text||':'||p_student::text||':'||p_subject::text||':'||actor::text,84004));
 PERFORM schoolnet_private.s4g6a_scope(p_school,p_period,p_class,p_student);
 SELECT * INTO STRICT a FROM schoolnet_private.s4g4_draft_authority(p_school,p_period,p_class,p_student,p_subject);
 PERFORM 1 FROM auth.sessions s JOIN auth.users u ON u.id=s.user_id WHERE s.id=sess AND s.user_id=actor
 AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) AND (u.banned_until IS NULL OR u.banned_until<clock_timestamp()) AND u.deleted_at IS NULL FOR SHARE OF s,u;
 IF NOT FOUND OR expires<=extract(epoch FROM clock_timestamp()) THEN RAISE EXCEPTION 'S4G6B22_SESSION_DENIED' USING ERRCODE='42501';END IF;
 src:=schoolnet_private.s4g6b22_source(p_school,p_period,p_class,p_student,p_subject);
 IF src->>'state' IS DISTINCT FROM 'ready' OR src->>'teacherId' IS DISTINCT FROM actor::text OR src->>'assignmentId' IS DISTINCT FROM a.assignment_id::text
 OR src->>'authorityStamp' IS DISTINCT FROM a.stamp THEN RAISE EXCEPTION 'S4G6B22_SOURCE_NOT_READY' USING ERRCODE='42501';END IF;
 IF src->>'digest' IS DISTINCT FROM p_digest THEN RAISE EXCEPTION 'S4G6B22_SOURCE_CHANGED' USING ERRCODE='PT409';END IF;
 SELECT * INTO e FROM schoolnet_private.school_bulletin_v2_subject_visa_events x
 WHERE x.school_id=p_school AND x.school_year_id=a.yr AND x.class_id=p_class AND x.period_id=p_period AND x.student_id=p_student AND x.subject_id=p_subject
 ORDER BY x.sequence_no DESC LIMIT 1;
 IF e.id IS DISTINCT FROM p_previous THEN RAISE EXCEPTION 'S4G6B22_EVENT_CHANGED' USING ERRCODE='PT409';END IF;
 IF p_action='signed' AND e.action='signed' AND e.source_digest=p_digest
 OR p_action='revoked' AND (e.id IS NULL OR e.action<>'signed' OR e.source_digest<>p_digest OR e.teacher_id<>actor)
 THEN RAISE EXCEPTION 'S4G6B22_TRANSITION' USING ERRCODE='PT409';END IF;
 INSERT INTO schoolnet_private.school_bulletin_v2_subject_visa_events(school_id,school_year_id,class_id,period_id,student_id,subject_id,teacher_id,teacher_assignment_id,
 draft_id,authority_stamp,source_digest,teacher_name,sequence_no,action,previous_id)
 VALUES(p_school,a.yr,p_class,p_period,p_student,p_subject,actor,a.assignment_id,(src->>'draftId')::uuid,a.stamp,p_digest,src->'teachers'->>0,COALESCE(e.sequence_no,0)+1,p_action,e.id)
 RETURNING id INTO new_event;
 RETURN jsonb_build_object('eventId',new_event,'action',p_action);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g6b22_write(uuid,uuid,uuid,uuid,uuid,text,text,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4g6b22_write(uuid,uuid,uuid,uuid,uuid,text,text,uuid) TO authenticated;
CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_subject_visa_action(p_school_id uuid,p_period_id uuid,p_class_id uuid,p_student_id uuid,p_subject_id uuid,p_action text,p_expected_digest text,p_expected_event_id uuid)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g6b22_write(p_school_id,p_period_id,p_class_id,p_student_id,p_subject_id,p_action,p_expected_digest,p_expected_event_id);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_v2_pilot_subject_visa_action(uuid,uuid,uuid,uuid,uuid,text,text,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.schoolnet_bulletin_v2_pilot_subject_visa_action(uuid,uuid,uuid,uuid,uuid,text,text,uuid) TO authenticated;
NOTIFY pgrst,'reload schema';
COMMIT;
