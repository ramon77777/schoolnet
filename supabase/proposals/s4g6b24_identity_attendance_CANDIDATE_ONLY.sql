-- S4-G.6-B2.4 CANDIDATE ONLY. Annual identity registry and private attendance projection.
-- Do not execute before distinct SQL GO and transactional QA.
BEGIN;
SET LOCAL lock_timeout='4s';
SET LOCAL statement_timeout='60s';
DO $guard$
BEGIN
 IF to_regprocedure('schoolnet_private.s4g6b24_read(uuid,uuid,uuid,uuid)') IS NOT NULL
 OR to_regprocedure('public.schoolnet_bulletin_v2_pilot_identity_attendance(uuid,uuid,uuid,uuid)') IS NOT NULL
 OR to_regclass('schoolnet_private.school_student_identity_events') IS NOT NULL
 OR to_regclass('schoolnet_private.school_bulletin_v2_council_events') IS NULL
 OR to_regclass('schoolnet_private.school_bulletin_v2_publications') IS NOT NULL
 THEN RAISE EXCEPTION 'S4G6B24_PREFLIGHT';END IF;
END $guard$;
-- Pilot-only immutable annual administrative identity; never modifies the self-service profile.
CREATE TABLE schoolnet_private.school_student_identity_events(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 school_id uuid NOT NULL REFERENCES public.schoolnet_schools(id) CHECK(school_id='815e981c-b28a-4007-8f1a-7c5d53b7923e'),
 school_year_id uuid NOT NULL REFERENCES public.school_years(id) CHECK(school_year_id='9583e1c8-528e-42f8-ac43-197da5a988d0'),
 class_id uuid NOT NULL REFERENCES public.classes(id) CHECK(class_id='87c9efab-0a3d-4926-b713-cea0e35c0e32'),
 student_id uuid NOT NULL REFERENCES public.profiles(id) CHECK(student_id='3610b265-040c-48b8-8a52-15da7d2185be'),
 actor_id uuid NOT NULL REFERENCES public.profiles(id) CHECK(actor_id='616cd60a-5d06-4451-8e85-9fcc583f2774'),
 sequence_no integer NOT NULL CHECK(sequence_no BETWEEN 1 AND 100),
 previous_id uuid UNIQUE REFERENCES schoolnet_private.school_student_identity_events(id),
 official_name text NOT NULL CHECK(char_length(btrim(official_name)) BETWEEN 1 AND 150),
 national_matricule text CHECK(char_length(btrim(national_matricule)) BETWEEN 1 AND 64),
 birth_date date CHECK(birth_date>=DATE '1900-01-01'),
 birth_place text CHECK(char_length(btrim(birth_place)) BETWEEN 1 AND 150),
 school_gender text CHECK(school_gender IN ('female','male')),
 repeating_status text CHECK(repeating_status IN ('yes','no')),
 source_reference text NOT NULL CHECK(char_length(btrim(source_reference)) BETWEEN 3 AND 120),
 correction_reason text,
 photo_bytes bytea CHECK(photo_bytes IS NULL OR (octet_length(photo_bytes) BETWEEN 64 AND 131072 AND substring(photo_bytes from 1 for 3)=decode('ffd8ff','hex') AND substring(photo_bytes from octet_length(photo_bytes)-1 for 2)=decode('ffd9','hex'))),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK((sequence_no=1 AND previous_id IS NULL AND correction_reason IS NULL) OR (sequence_no>1 AND previous_id IS NOT NULL AND char_length(btrim(COALESCE(correction_reason,''))) BETWEEN 5 AND 500)),
 UNIQUE(school_id,school_year_id,student_id,sequence_no)
);
ALTER TABLE schoolnet_private.school_student_identity_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE schoolnet_private.school_student_identity_events FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER s4g6b24_identity_immutable BEFORE UPDATE OR DELETE ON schoolnet_private.school_student_identity_events FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4d3k_immutable();

CREATE FUNCTION schoolnet_private.s4g6b24_read(p_school uuid,p_period uuid,p_class uuid,p_student uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE yr uuid; actor uuid:=auth.uid(); claims jsonb:=auth.jwt(); identity_data jsonb; attendance_data jsonb; start_day date; end_day date; as_of date; e schoolnet_private.school_student_identity_events%ROWTYPE; can_edit boolean;
BEGIN
 PERFORM schoolnet_private.s4g6a_scope(p_school,p_period,p_class,p_student);
 yr:=schoolnet_private.s4g4_read_scope(p_school,p_period,p_class);
 IF ((schoolnet_private.s4g1_is_class_principal(p_school,p_class,yr) AND schoolnet_private.s4g4b_has_grant(p_school,actor,'submit'))
 OR (public.get_my_role()::text='school_admin' AND schoolnet_private.s4g4b_has_grant(p_school,actor,'decide'))) IS NOT TRUE
 OR claims->>'sub' IS DISTINCT FROM actor::text OR claims->>'role' IS DISTINCT FROM 'authenticated'
 OR NOT (CASE WHEN COALESCE(claims->>'exp','') ~ '^[0-9]{1,12}$' THEN (claims->>'exp')::bigint>extract(epoch FROM now()) ELSE false END)
 OR NOT EXISTS(SELECT 1 FROM auth.sessions s JOIN auth.users u ON u.id=s.user_id WHERE s.id::text=claims->>'session_id' AND s.user_id=actor
 AND (s.not_after IS NULL OR s.not_after>now()) AND (u.banned_until IS NULL OR u.banned_until<now()) AND u.deleted_at IS NULL)
 THEN RAISE EXCEPTION 'S4G6B24_DENIED' USING ERRCODE='42501';END IF;
 SELECT g.starts_on,g.ends_on INTO STRICT start_day,end_day FROM schoolnet_private.school_grading_periods g WHERE g.id=p_period AND g.school_id=p_school AND g.school_year_id=yr;
 as_of:=least(current_date,end_day);
 can_edit:=COALESCE(actor='616cd60a-5d06-4451-8e85-9fcc583f2774'::uuid AND public.get_my_role()::text='school_admin' AND schoolnet_private.s4g4b_has_grant(p_school,actor,'decide'),false);
 SELECT * INTO e FROM schoolnet_private.school_student_identity_events x WHERE x.school_id=p_school AND x.school_year_id=yr AND x.student_id=p_student ORDER BY x.sequence_no DESC LIMIT 1;
 SELECT jsonb_build_object('fullName',NULLIF(btrim(pr.full_name),''),'schoolName',sc.name,'className',c.name,'schoolYearName',y.name,'periodName',g.name,
 'declaredGender',NULLIF(btrim(pr.gender),''),
 'photoState',CASE WHEN e.photo_bytes IS NOT NULL THEN 'recorded' WHEN NULLIF(btrim(pr.avatar_url),'') IS NULL THEN 'not_provided' ELSE 'verification_required' END,
 'photoSha256',CASE WHEN e.photo_bytes IS NOT NULL THEN encode(sha256(e.photo_bytes),'hex') END,
 'internalEnrollmentNumber',(SELECT CASE WHEN count(*)=1 THEN min(NULLIF(btrim(enr.enrollment_number),'')) END FROM public.student_enrollments enr
 WHERE enr.student_id=p_student AND enr.class_id=p_class AND enr.school_year_id=yr AND enr.status::text='active'),
 'nationalMatricule',e.national_matricule,'birthDate',e.birth_date,'birthPlace',e.birth_place,'repeatingStatus',e.repeating_status,
 'officialName',e.official_name,'schoolGender',e.school_gender,'recordId',e.id,'recordVersion',COALESCE(e.sequence_no,0),'recordedAt',e.created_at,
 'sourceReference',CASE WHEN can_edit THEN e.source_reference END,'canEdit',can_edit AND COALESCE(e.sequence_no,0)<100)
 INTO STRICT identity_data FROM public.profiles pr JOIN public.classes c ON c.id=p_class AND c.school_id=p_school AND c.school_year_id=yr
 JOIN public.schoolnet_schools sc ON sc.id=p_school JOIN public.school_years y ON y.id=yr
 JOIN schoolnet_private.school_grading_periods g ON g.id=p_period AND g.school_id=p_school AND g.school_year_id=yr WHERE pr.id=p_student;
 WITH session_rows AS (
 SELECT s.id,s.session_date,s.starts_at,s.ends_at,s.status::text AS session_status,
 EXISTS(SELECT 1 FROM schoolnet_private.school_course_links l WHERE l.course_id=s.course_id AND l.school_id=p_school
 AND l.class_id=p_class AND l.school_year_id=yr AND l.teacher_id=s.teacher_id AND l.linked_at<=s.created_at
 AND (l.revoked_at IS NULL OR l.revoked_at>s.created_at))
 AND EXISTS(SELECT 1 FROM public.schoolnet_school_student_class_assignments x WHERE x.school_id=p_school AND x.school_year_id=yr AND x.class_id=p_class AND x.student_id=p_student AND x.assigned_at::date<=s.session_date AND x.assigned_at<=s.created_at AND (x.revoked_at IS NULL OR x.revoked_at>s.created_at))
 AND EXISTS(SELECT 1 FROM public.schoolnet_school_memberships m WHERE m.school_id=p_school AND m.user_id=p_student AND m.member_role='student' AND m.assigned_at::date<=s.session_date AND m.assigned_at<=s.created_at AND (m.revoked_at IS NULL OR m.revoked_at>s.created_at)) AS linked,
 r.status::text AS mark,r.minutes_late,j.status::text AS justification
 FROM public.attendance_sessions s LEFT JOIN public.attendance_records r ON r.session_id=s.id AND r.student_id=p_student
 LEFT JOIN public.attendance_justifications j ON j.attendance_record_id=r.id
 WHERE s.class_id=p_class AND s.session_date BETWEEN start_day AND as_of
 )
, marked AS (
 SELECT *, floor(extract(epoch FROM (ends_at-starts_at))/60)::integer AS duration_minutes
 FROM session_rows
 WHERE session_status='closed' AND linked AND starts_at IS NOT NULL AND ends_at>starts_at
), valid AS (
 SELECT * FROM marked WHERE duration_minutes>0 AND mark IN ('present','absent','late')
 AND (mark<>'late' OR (minutes_late>0 AND minutes_late<=duration_minutes))
), totals AS (
 SELECT count(*) FILTER (WHERE session_status='closed') AS closed_count,
 count(*) FILTER (WHERE session_status IN ('open','draft')) AS unfinished_count,
 count(*) FILTER (WHERE session_status='cancelled') AS cancelled_count,
 count(*) FILTER (WHERE session_status<>'cancelled' AND NOT linked) AS unlinked_count
 FROM session_rows
), measured AS (
 SELECT count(*) AS observed_count,
 count(*) FILTER (WHERE mark='present') AS present_count,
 count(*) FILTER (WHERE mark='absent' AND justification='approved') AS justified_count,
 count(*) FILTER (WHERE mark='absent' AND justification='pending') AS pending_count,
 count(*) FILTER (WHERE mark='absent' AND (justification IS NULL OR justification='rejected')) AS unjustified_count,
 count(*) FILTER (WHERE mark='late') AS late_count,
 count(*) FILTER (WHERE mark='late' AND justification='pending') AS pending_late_count,
 COALESCE(sum(duration_minutes) FILTER (WHERE mark='absent' AND justification='approved'),0) AS justified_minutes,
 COALESCE(sum(duration_minutes) FILTER (WHERE mark='absent' AND (justification IS NULL OR justification='rejected')),0) AS unjustified_minutes,
 COALESCE(sum(duration_minutes) FILTER (WHERE mark='absent' AND justification='pending'),0) AS pending_minutes,
 COALESCE(sum(minutes_late) FILTER (WHERE mark='late'),0) AS late_minutes
 FROM valid
), overlap_check AS (
 SELECT EXISTS(SELECT 1 FROM valid a JOIN valid b ON a.id<b.id AND a.session_date=b.session_date
 AND a.starts_at<b.ends_at AND b.starts_at<a.ends_at) AS overlapping
)
SELECT jsonb_build_object(
 'state',CASE WHEN closed_count+unfinished_count=0 THEN 'no_sessions'
 WHEN observed_count<>closed_count OR unfinished_count>0 OR unlinked_count>0 OR pending_count+pending_late_count>0 OR overlapping THEN 'partial'
 ELSE 'observed' END,
 'closedSessions',closed_count,'unfinishedSessions',unfinished_count,'cancelledSessions',cancelled_count,
 'observedSessions',observed_count,'unusableClosedSessions',closed_count-observed_count,'unlinkedSessions',unlinked_count,'overlap',overlapping,
 'present',CASE WHEN observed_count>0 THEN present_count END,
 'justifiedAbsences',CASE WHEN observed_count>0 THEN justified_count END,
 'unjustifiedAbsences',CASE WHEN observed_count>0 THEN unjustified_count END,
 'pendingAbsences',CASE WHEN observed_count>0 THEN pending_count END,
 'late',CASE WHEN observed_count>0 THEN late_count END,
 'pendingLateJustifications',CASE WHEN observed_count>0 THEN pending_late_count END,
 'justifiedMinutes',CASE WHEN observed_count>0 AND NOT overlapping THEN justified_minutes END,
 'unjustifiedMinutes',CASE WHEN observed_count>0 AND NOT overlapping THEN unjustified_minutes END,
 'pendingMinutes',CASE WHEN observed_count>0 AND NOT overlapping THEN pending_minutes END,
 'lateMinutes',CASE WHEN observed_count>0 AND NOT overlapping THEN late_minutes END
) INTO attendance_data FROM totals CROSS JOIN measured CROSS JOIN overlap_check;
 RETURN jsonb_build_object('schoolId',p_school,'schoolYearId',yr,'classId',p_class,'periodId',p_period,'studentId',p_student,
 'previewOnly',true,'rule','OBSERVED_SESSIONS_V1','asOf',as_of,'identity',identity_data,'attendance',attendance_data);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g6b24_read(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4g6b24_read(uuid,uuid,uuid,uuid) TO authenticated;
CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_identity_attendance(p_school_id uuid,p_period_id uuid,p_class_id uuid,p_student_id uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g6b24_read(p_school_id,p_period_id,p_class_id,p_student_id);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_v2_pilot_identity_attendance(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.schoolnet_bulletin_v2_pilot_identity_attendance(uuid,uuid,uuid,uuid) TO authenticated;
CREATE FUNCTION schoolnet_private.s4g6b24_identity_write(p_school uuid,p_period uuid,p_class uuid,p_student uuid,p_expected uuid,p_data jsonb,p_photo_action text,p_photo_base64 text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE actor uuid:=auth.uid(); yr uuid; controls jsonb; e schoolnet_private.school_student_identity_events%ROWTYPE; birthday date; pic bytea; new_id uuid; next_version integer; claims jsonb:=auth.jwt();
BEGIN
 IF actor IS DISTINCT FROM '616cd60a-5d06-4451-8e85-9fcc583f2774'::uuid OR current_setting('transaction_isolation')<>'read committed'
 THEN RAISE EXCEPTION 'S4G6B24_IDENTITY_WRITE_DENIED' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.s4g6a_scope(p_school,p_period,p_class,p_student);
 yr:=schoolnet_private.s4g4_read_scope(p_school,p_period,p_class);
 PERFORM pg_advisory_xact_lock(hashtextextended(p_school::text||':'||yr::text||':'||p_student::text,84624));
 PERFORM 1 FROM auth.sessions s JOIN auth.users u ON u.id=s.user_id WHERE s.id::text=claims->>'session_id' AND s.user_id=actor
 AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) AND (u.banned_until IS NULL OR u.banned_until<clock_timestamp()) AND u.deleted_at IS NULL FOR SHARE OF s,u;
 IF NOT FOUND THEN RAISE EXCEPTION 'S4G6B24_SESSION_DENIED' USING ERRCODE='42501';END IF;
 controls:=schoolnet_private.s4g6b24_read(p_school,p_period,p_class,p_student);
 IF controls->'identity'->'canEdit' IS DISTINCT FROM 'true'::jsonb THEN RAISE EXCEPTION 'S4G6B24_IDENTITY_WRITE_DENIED' USING ERRCODE='42501';END IF;
 SELECT * INTO e FROM schoolnet_private.school_student_identity_events x WHERE x.school_id=p_school AND x.school_year_id=yr AND x.student_id=p_student ORDER BY x.sequence_no DESC LIMIT 1;
 IF e.id IS DISTINCT FROM p_expected THEN RAISE EXCEPTION 'S4G6B24_IDENTITY_CHANGED' USING ERRCODE='PT409';END IF;
 IF jsonb_typeof(p_data) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'S4G6B24_IDENTITY_FIELDS' USING ERRCODE='22023';END IF;
 IF NOT (p_data ?& ARRAY['officialName','nationalMatricule','birthDate','birthPlace','schoolGender','repeatingStatus','sourceReference','correctionReason'])
 OR (SELECT count(*) FROM jsonb_object_keys(p_data))<>8
 OR EXISTS(SELECT 1 FROM jsonb_each(p_data) j WHERE jsonb_typeof(j.value) NOT IN ('string','null') OR (jsonb_typeof(j.value)='string' AND (j.value#>>'{}' ~ '[[:cntrl:]]' OR btrim(j.value#>>'{}')='')))
 OR COALESCE(char_length(btrim(p_data->>'officialName')),0) NOT BETWEEN 1 AND 150
 OR COALESCE(char_length(btrim(p_data->>'sourceReference')),0) NOT BETWEEN 3 AND 120
 OR char_length(btrim(p_data->>'nationalMatricule'))>64 OR char_length(btrim(p_data->>'birthPlace'))>150
 OR COALESCE(p_data->>'schoolGender','female') NOT IN ('female','male') OR COALESCE(p_data->>'repeatingStatus','no') NOT IN ('yes','no')
 OR (e.id IS NULL AND p_data->>'correctionReason' IS NOT NULL)
 OR (e.id IS NOT NULL AND COALESCE(char_length(btrim(p_data->>'correctionReason')),0) NOT BETWEEN 5 AND 500)
 THEN RAISE EXCEPTION 'S4G6B24_IDENTITY_FIELDS' USING ERRCODE='22023';END IF;
 IF p_data->>'birthDate' IS NOT NULL THEN
  IF p_data->>'birthDate' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN RAISE EXCEPTION 'S4G6B24_BIRTH_DATE' USING ERRCODE='22023';END IF;
  BEGIN birthday:=(p_data->>'birthDate')::date;
  EXCEPTION WHEN datetime_field_overflow OR invalid_datetime_format THEN RAISE EXCEPTION 'S4G6B24_BIRTH_DATE' USING ERRCODE='22023';END;
  IF birthday<DATE '1900-01-01' OR birthday>current_date THEN RAISE EXCEPTION 'S4G6B24_BIRTH_DATE' USING ERRCODE='22023';END IF;
 END IF;
 IF p_photo_action IS NULL OR p_photo_action NOT IN ('keep','remove','replace') OR (p_photo_action<>'replace' AND p_photo_base64 IS NOT NULL) THEN RAISE EXCEPTION 'S4G6B24_PHOTO' USING ERRCODE='22023';END IF;
 IF p_photo_action='replace' THEN
  IF p_photo_base64 IS NULL OR char_length(p_photo_base64)>174764 OR p_photo_base64 !~ '^[A-Za-z0-9+/]+={0,2}$' THEN RAISE EXCEPTION 'S4G6B24_PHOTO' USING ERRCODE='22023';END IF;
  pic:=decode(p_photo_base64,'base64');
  IF octet_length(pic) NOT BETWEEN 64 AND 131072 OR substring(pic from 1 for 3)<>decode('ffd8ff','hex') OR substring(pic from octet_length(pic)-1 for 2)<>decode('ffd9','hex') THEN RAISE EXCEPTION 'S4G6B24_PHOTO' USING ERRCODE='22023';END IF;
 ELSIF p_photo_action='keep' THEN pic:=e.photo_bytes;
 END IF;
 next_version:=COALESCE(e.sequence_no,0)+1;
 IF next_version>100 THEN RAISE EXCEPTION 'S4G6B24_REVISION_LIMIT' USING ERRCODE='PT409';END IF;
 INSERT INTO schoolnet_private.school_student_identity_events(school_id,school_year_id,class_id,student_id,actor_id,sequence_no,previous_id,official_name,national_matricule,birth_date,birth_place,school_gender,repeating_status,source_reference,correction_reason,photo_bytes)
 VALUES(p_school,yr,p_class,p_student,actor,next_version,e.id,btrim(p_data->>'officialName'),btrim(p_data->>'nationalMatricule'),birthday,btrim(p_data->>'birthPlace'),p_data->>'schoolGender',p_data->>'repeatingStatus',btrim(p_data->>'sourceReference'),btrim(p_data->>'correctionReason'),pic)
 RETURNING id INTO new_id;
 RETURN jsonb_build_object('eventId',new_id,'version',next_version);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g6b24_identity_write(uuid,uuid,uuid,uuid,uuid,jsonb,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4g6b24_identity_write(uuid,uuid,uuid,uuid,uuid,jsonb,text,text) TO authenticated;
CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_identity_save(p_school_id uuid,p_period_id uuid,p_class_id uuid,p_student_id uuid,p_expected_event_id uuid,p_identity jsonb,p_photo_action text,p_photo_base64 text)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g6b24_identity_write(p_school_id,p_period_id,p_class_id,p_student_id,p_expected_event_id,p_identity,p_photo_action,p_photo_base64);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_v2_pilot_identity_save(uuid,uuid,uuid,uuid,uuid,jsonb,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.schoolnet_bulletin_v2_pilot_identity_save(uuid,uuid,uuid,uuid,uuid,jsonb,text,text) TO authenticated;

CREATE FUNCTION schoolnet_private.s4g6b24_photo_read(p_school uuid,p_period uuid,p_class uuid,p_student uuid,p_event uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE v jsonb; pic bytea;
BEGIN
 v:=schoolnet_private.s4g6b24_read(p_school,p_period,p_class,p_student);
 IF p_event IS NULL OR v->'identity'->>'recordId' IS DISTINCT FROM p_event::text OR v->'identity'->>'photoState' IS DISTINCT FROM 'recorded' THEN RAISE EXCEPTION 'S4G6B24_PHOTO_UNAVAILABLE' USING ERRCODE='42501';END IF;
 SELECT e.photo_bytes INTO STRICT pic FROM schoolnet_private.school_student_identity_events e WHERE e.id=p_event AND e.school_id=p_school AND e.student_id=p_student;
 RETURN jsonb_build_object('eventId',p_event,'sha256',encode(sha256(pic),'hex'),'base64',replace(encode(pic,'base64'),chr(10),''));
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g6b24_photo_read(uuid,uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4g6b24_photo_read(uuid,uuid,uuid,uuid,uuid) TO authenticated;
CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_identity_photo(p_school_id uuid,p_period_id uuid,p_class_id uuid,p_student_id uuid,p_event_id uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g6b24_photo_read(p_school_id,p_period_id,p_class_id,p_student_id,p_event_id);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_v2_pilot_identity_photo(uuid,uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.schoolnet_bulletin_v2_pilot_identity_photo(uuid,uuid,uuid,uuid,uuid) TO authenticated;

NOTIFY pgrst,'reload schema';
COMMIT;
