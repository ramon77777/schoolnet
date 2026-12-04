-- S4-G.6-B2.4 CANDIDATE ONLY. Read-only projection; not a migration.
-- Do not execute before distinct SQL GO and transactional QA.
BEGIN;
SET LOCAL lock_timeout='4s';
SET LOCAL statement_timeout='60s';
DO $guard$
BEGIN
 IF to_regprocedure('schoolnet_private.s4g6b24_read(uuid,uuid,uuid,uuid)') IS NOT NULL
 OR to_regprocedure('public.schoolnet_bulletin_v2_pilot_identity_attendance(uuid,uuid,uuid,uuid)') IS NOT NULL
 OR to_regclass('schoolnet_private.school_bulletin_v2_council_events') IS NULL
 OR to_regclass('schoolnet_private.school_bulletin_v2_publications') IS NOT NULL
 THEN RAISE EXCEPTION 'S4G6B24_PREFLIGHT';END IF;
END $guard$;
CREATE FUNCTION schoolnet_private.s4g6b24_read(p_school uuid,p_period uuid,p_class uuid,p_student uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE yr uuid; actor uuid:=auth.uid(); claims jsonb:=auth.jwt(); identity_data jsonb; attendance_data jsonb; start_day date; end_day date; as_of date;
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
 SELECT jsonb_build_object('fullName',NULLIF(btrim(pr.full_name),''),'schoolName',sc.name,'className',c.name,'schoolYearName',y.name,'periodName',g.name,
 'declaredGender',NULLIF(btrim(pr.gender),''),
 'photoState',CASE WHEN NULLIF(btrim(pr.avatar_url),'') IS NULL THEN 'not_provided' ELSE 'verification_required' END,
 'internalEnrollmentNumber',(SELECT CASE WHEN count(*)=1 THEN min(NULLIF(btrim(e.enrollment_number),'')) END FROM public.student_enrollments e
 WHERE e.student_id=p_student AND e.class_id=p_class AND e.school_year_id=yr AND e.status::text='active'),
 'nationalMatricule',NULL,'birthDate',NULL,'birthPlace',NULL,'repeatingStatus',NULL)
 INTO STRICT identity_data FROM public.profiles pr JOIN public.classes c ON c.id=p_class AND c.school_id=p_school AND c.school_year_id=yr
 JOIN public.schoolnet_schools sc ON sc.id=p_school JOIN public.school_years y ON y.id=yr
 JOIN schoolnet_private.school_grading_periods g ON g.id=p_period AND g.school_id=p_school AND g.school_year_id=yr WHERE pr.id=p_student;
 WITH session_rows AS (
 SELECT s.id,s.session_date,s.starts_at,s.ends_at,s.status::text AS session_status,
 EXISTS(SELECT 1 FROM schoolnet_private.school_course_links l WHERE l.course_id=s.course_id AND l.school_id=p_school
 AND l.class_id=p_class AND l.school_year_id=yr AND l.teacher_id=s.teacher_id AND l.linked_at<=s.created_at
 AND (l.revoked_at IS NULL OR l.revoked_at>s.created_at)) AS linked,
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
NOTIFY pgrst,'reload schema';
COMMIT;
