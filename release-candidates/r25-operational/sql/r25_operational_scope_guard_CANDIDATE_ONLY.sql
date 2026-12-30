-- R2.5 REAL foundation, candidate only. No privileges or active year inserted.
-- Never run as an activation migration on its own. Existing R2 and R25 untouched.
CREATE TABLE schoolnet_private.r25_operational_years (
 school_id uuid NOT NULL REFERENCES public.schoolnet_schools(id) ON DELETE RESTRICT,
 school_year_id uuid NOT NULL REFERENCES public.school_years(id) ON DELETE RESTRICT,
 enabled boolean NOT NULL DEFAULT false,
 authorized_by uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 authorized_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 reason text NOT NULL CHECK(char_length(btrim(reason)) BETWEEN 5 AND 500),
 PRIMARY KEY(school_id,school_year_id)
);
ALTER TABLE schoolnet_private.r25_operational_years ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON schoolnet_private.r25_operational_years FROM PUBLIC,anon,authenticated,service_role;

-- Private preliminary check for a NEW operational dossier. The calling
-- transaction must still hold the school lock and independently validate
-- session, principal, approver, current source and every subject's visa.
-- Historical published data and corrections use their existing distinct flow.
CREATE FUNCTION schoolnet_private.r25_operational_open_guard(p_school uuid,p_year uuid,p_class uuid,p_period uuid,p_student uuid)
RETURNS text LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
DECLARE v_curriculum uuid; v_subjects integer;
BEGIN
 IF p_school IS NULL OR p_year IS NULL OR p_class IS NULL OR p_period IS NULL OR p_student IS NULL THEN RETURN 'INVALID_SCOPE'; END IF;
 IF NOT EXISTS(SELECT 1 FROM schoolnet_private.r25_operational_years o JOIN public.schoolnet_schools s ON s.id=o.school_id AND s.status='active'
 JOIN public.school_years y ON y.id=o.school_year_id AND y.is_current
 WHERE o.school_id=p_school AND o.school_year_id=p_year AND o.enabled) THEN RETURN 'YEAR_NOT_OPEN'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.classes c JOIN schoolnet_private.school_grading_periods p ON p.school_id=c.school_id AND p.school_year_id=c.school_year_id
 WHERE c.id=p_class AND c.school_id=p_school AND c.school_year_id=p_year AND c.learning_context='school' AND p.id=p_period) THEN RETURN 'INVALID_SCOPE'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.student_enrollments e JOIN schoolnet_private.school_grading_periods p ON p.id=p_period AND p.school_id=p_school AND p.school_year_id=p_year
 JOIN public.profiles pr ON pr.id=e.student_id AND pr.role::text='student'
 JOIN auth.users u ON u.id=pr.id AND u.deleted_at IS NULL AND (u.banned_until IS NULL OR u.banned_until<=statement_timestamp()) AND NOT coalesce(u.is_anonymous,false) AND u.email_confirmed_at IS NOT NULL
 WHERE e.student_id=p_student AND e.school_year_id=p_year AND e.class_id=p_class AND e.status::text='active'
 AND char_length(btrim(e.enrollment_number))>0 AND e.enrolled_on<=p.ends_on
 AND EXISTS(SELECT 1 FROM public.schoolnet_school_student_class_assignments a WHERE a.school_id=p_school AND a.school_year_id=p_year AND a.class_id=p_class AND a.student_id=p_student AND a.status='active' AND a.revoked_at IS NULL)
 AND EXISTS(SELECT 1 FROM public.schoolnet_school_memberships m WHERE m.school_id=p_school AND m.user_id=p_student AND m.member_role='student' AND m.status='active' AND m.revoked_at IS NULL)) THEN RETURN 'NO_CURRENT_OFFICIAL_ENROLLMENT'; END IF;
 -- Never reinterpret the original R2 dossier as R25; avoid every duplicate,
 -- including R25 dossiers. An existing dossier must be read via its own flow.
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_cases x WHERE x.school_id=p_school AND x.school_year_id=p_year AND x.class_id=p_class AND x.period_id=p_period AND x.student_id=p_student) THEN RETURN 'DOSSIER_ALREADY_EXISTS'; END IF;
 SELECT cu.id INTO v_curriculum FROM schoolnet_private.school_official_curricula cu
 WHERE cu.school_id=p_school AND cu.school_year_id=p_year AND cu.class_id=p_class AND cu.period_id=p_period AND cu.status='approved';
 IF NOT FOUND THEN RETURN 'CURRICULUM_NOT_APPROVED'; END IF;
 SELECT count(*) INTO v_subjects FROM schoolnet_private.school_official_curriculum_subjects cs WHERE cs.curriculum_id=v_curriculum;
 -- Match the current official curriculum cap, not the former 1–2 limit.
 IF v_subjects NOT BETWEEN 1 AND 80 THEN RETURN 'SUBJECTS_INVALID'; END IF;
 -- Each subject has one currently active assignment and actual teacher
 -- membership/account. The teacher need not be the principal or the same person
 -- across subjects. Visa-writing ownership must be checked separately.
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_official_curriculum_subjects cs
 WHERE cs.curriculum_id=v_curriculum AND (
 NOT EXISTS(SELECT 1 FROM public.academic_subjects sub WHERE sub.id=cs.subject_id AND sub.is_active AND (sub.school_id IS NULL OR sub.school_id=p_school))
 OR (SELECT count(*) FROM public.schoolnet_school_teacher_subject_assignments a WHERE a.school_id=p_school AND a.school_year_id=p_year AND a.class_id=p_class AND a.subject_id=cs.subject_id AND a.status='active' AND a.revoked_at IS NULL)<>1
 OR NOT EXISTS(SELECT 1 FROM public.schoolnet_school_teacher_subject_assignments a JOIN public.profiles pr ON pr.id=a.teacher_id AND pr.role::text='teacher'
 JOIN auth.users u ON u.id=pr.id AND u.deleted_at IS NULL AND (u.banned_until IS NULL OR u.banned_until<=statement_timestamp()) AND NOT coalesce(u.is_anonymous,false) AND u.email_confirmed_at IS NOT NULL
 JOIN public.schoolnet_school_memberships m ON m.school_id=a.school_id AND m.user_id=a.teacher_id AND m.member_role='teacher' AND m.status='active' AND m.revoked_at IS NULL
 WHERE a.school_id=p_school AND a.school_year_id=p_year AND a.class_id=p_class AND a.subject_id=cs.subject_id AND a.status='active' AND a.revoked_at IS NULL)
 )) THEN RETURN 'TEACHING_ASSIGNMENT_INVALID'; END IF;
 RETURN 'READY_FOR_ROLE_CHECKS';
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_operational_open_guard(uuid,uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
