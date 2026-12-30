-- Exact live ranking kernel + attendance evidence; no pilot access bypass exposed.
DO $pin$ BEGIN
 IF md5(pg_get_functiondef('schoolnet_private.s4g6b21_rank(jsonb,uuid)'::regprocedure)) <> 'c7f3adc6293ae09f27a31962a15afb86'
 OR md5(pg_get_functiondef('schoolnet_private.s4g6b24_read(uuid,uuid,uuid,uuid)'::regprocedure)) <> '272a25f41672bac8d6e9f35e78e7b6d7'
 OR md5(pg_get_functiondef('schoolnet_private.s4g6b25_attendance_evidence(uuid,uuid,uuid,uuid,uuid)'::regprocedure)) <> '6743bd3831dfabe47004005ab0d5c02b'
 THEN RAISE EXCEPTION 'R25_DOCUMENT_SOURCE_DRIFT'; END IF;
END $pin$;
CREATE FUNCTION schoolnet_private.r25_op_attendance(p_school uuid,yr uuid,p_period uuid,p_class uuid,p_student uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE start_day date; end_day date; as_of date; attendance_data jsonb;
BEGIN
 SELECT g.starts_on,g.ends_on INTO STRICT start_day,end_day FROM schoolnet_private.school_grading_periods g
 WHERE g.id=p_period AND g.school_id=p_school AND g.school_year_id=yr;
 as_of:=least(current_date,end_day);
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
 RETURN attendance_data;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_op_attendance(uuid,uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Ranking over ALL officially enrolled and assigned pupils of the class.
-- No per-student or client-selected subset; the existing ranking kernel
-- rejects incomplete averages and uses the established competition rule.
CREATE FUNCTION schoolnet_private.r25_op_cohort(p_school uuid,p_year uuid,p_class uuid,p_period uuid,p_student uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE roster uuid[]; registry uuid[]; pupil uuid; rows jsonb; evidence_digest text; rank_data jsonb;
BEGIN
 SELECT array_agg(a.student_id ORDER BY a.student_id) INTO roster
 FROM public.schoolnet_school_student_class_assignments a WHERE a.school_id=p_school AND a.school_year_id=p_year
  AND a.class_id=p_class AND a.status='active' AND a.revoked_at IS NULL;
 SELECT array_agg(e.student_id ORDER BY e.student_id) INTO registry FROM public.student_enrollments e
 JOIN schoolnet_private.school_grading_periods p ON p.id=p_period AND p.school_id=p_school AND p.school_year_id=p_year
 WHERE e.school_year_id=p_year AND e.class_id=p_class AND e.status::text='active' AND e.enrolled_on<=p.ends_on AND nullif(btrim(e.enrollment_number),'') IS NOT NULL;
 IF roster IS DISTINCT FROM registry OR coalesce(cardinality(roster),0) NOT BETWEEN 1 AND 250 OR NOT (p_student=ANY(roster))
 THEN RETURN jsonb_build_object('ranking',jsonb_build_object('state','cohort_review'),'cohortDigest',NULL);END IF;
 FOREACH pupil IN ARRAY roster LOOP
  IF NOT schoolnet_private.s4g4_student_current(p_school,p_class,p_year,pupil)
   OR EXISTS(SELECT 1 FROM public.schoolnet_school_student_class_assignments x WHERE x.student_id=pupil AND x.school_year_id=p_year
    AND (x.school_id<>p_school OR x.class_id<>p_class))
  THEN RETURN jsonb_build_object('ranking',jsonb_build_object('state','cohort_review'),'cohortDigest',NULL);END IF;
 END LOOP;
 SELECT jsonb_agg(schoolnet_private.r25_op_projection_internal(p_school,p_period,p_class,x,p_year) ORDER BY x) INTO rows FROM unnest(roster) x;
 evidence_digest:=schoolnet_private.r25_op_hash(rows);
 rank_data:=schoolnet_private.s4g6b21_rank(rows,p_student)||jsonb_build_object('schoolId',p_school,'schoolYearId',p_year,'classId',p_class,
  'periodId',p_period,'studentId',p_student,'rule','COMPETITION_ROUNDED_2_V1');
 RETURN jsonb_build_object('ranking',rank_data,'cohortDigest',evidence_digest);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_op_cohort(uuid,uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Annual identity comes from the official active inscription and existing
-- verified administrative record when present. Never infer sex, matricule,
-- birth, repeating status, or use a self-uploaded profile photo.
CREATE FUNCTION schoolnet_private.r25_op_identity(p_school uuid,p_year uuid,p_class uuid,p_period uuid,p_student uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE i record; v jsonb;
BEGIN
 SELECT x.* INTO i FROM schoolnet_private.school_student_identity_events x WHERE x.school_id=p_school AND x.school_year_id=p_year
 AND x.class_id=p_class AND x.student_id=p_student ORDER BY x.sequence_no DESC LIMIT 1;
 SELECT jsonb_build_object('recordId',i.id,'recordVersion',coalesce(i.sequence_no,1),'officialName',coalesce(i.official_name,nullif(btrim(pr.full_name),'')),
 'schoolName',s.name,'className',c.name,'schoolYearName',y.name,'periodName',btrim(g.name),
 'internalEnrollmentNumber',e.enrollment_number,'nationalMatricule',i.national_matricule,'birthDate',i.birth_date,
 'birthPlace',i.birth_place,'schoolGender',i.school_gender,'repeatingStatus',i.repeating_status,
 'photoState',CASE WHEN i.photo_bytes IS NOT NULL THEN 'recorded' WHEN nullif(btrim(pr.avatar_url),'') IS NOT NULL THEN 'verification_required' ELSE 'not_provided' END,
 'photoSha256',CASE WHEN i.photo_bytes IS NOT NULL THEN encode(sha256(i.photo_bytes),'hex') END,
 'enrollmentId',e.id,'enrollmentDigest',schoolnet_private.r25_op_hash(to_jsonb(e)),
 'identityRegistrySource',CASE WHEN i.id IS NOT NULL THEN 'administrative_record' ELSE 'official_enrollment_profile_to_confirm' END)
 INTO STRICT v FROM public.student_enrollments e JOIN public.profiles pr ON pr.id=e.student_id
 JOIN public.classes c ON c.id=e.class_id AND c.school_id=p_school AND c.school_year_id=p_year
 JOIN public.schoolnet_schools s ON s.id=c.school_id AND s.status='active'
 JOIN public.school_years y ON y.id=e.school_year_id JOIN schoolnet_private.school_grading_periods g
 ON g.id=p_period AND g.school_id=s.id AND g.school_year_id=y.id
 WHERE e.student_id=p_student AND e.school_year_id=p_year AND e.class_id=p_class AND e.status::text='active'
 AND nullif(btrim(e.enrollment_number),'') IS NOT NULL AND e.enrolled_on<=g.ends_on;
 IF v->>'officialName' IS NULL THEN RAISE EXCEPTION 'R25_IDENTITY_REQUIRED' USING ERRCODE='22023';END IF;
 RETURN v;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_op_identity(uuid,uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
