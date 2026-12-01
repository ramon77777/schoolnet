-- SCHOOLNET V8 S4-G.1 — Candidate: class principal mandate, no bulletin rights activated.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='60s';

CREATE TABLE schoolnet_private.school_class_principal_mandates (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 school_id uuid NOT NULL REFERENCES public.schoolnet_schools(id) ON DELETE RESTRICT,
 class_id uuid NOT NULL REFERENCES public.classes(id) ON DELETE RESTRICT,
 school_year_id uuid NOT NULL REFERENCES public.school_years(id) ON DELETE RESTRICT,
 teacher_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 membership_id uuid NOT NULL REFERENCES public.schoolnet_school_memberships(id) ON DELETE RESTRICT,
 membership_assigned_at timestamptz NOT NULL,
 assignment_snapshot jsonb NOT NULL CHECK (jsonb_typeof(assignment_snapshot)='object' AND assignment_snapshot<>'{}'::jsonb),
 granted_by uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
 granted_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 grant_reason text NOT NULL CHECK (char_length(btrim(grant_reason)) BETWEEN 3 AND 500),
 revoked_at timestamptz,
 revoked_by uuid REFERENCES public.profiles(id) ON DELETE RESTRICT,
 revoke_reason text,
 CHECK ((revoked_at IS NULL AND revoked_by IS NULL AND revoke_reason IS NULL)
  OR (revoked_at IS NOT NULL AND revoked_by IS NOT NULL AND revoke_reason IS NOT NULL
      AND char_length(btrim(revoke_reason)) BETWEEN 3 AND 500))
);
CREATE UNIQUE INDEX school_class_principal_one_current
 ON schoolnet_private.school_class_principal_mandates(school_id,class_id,school_year_id) WHERE revoked_at IS NULL;
CREATE INDEX school_class_principal_teacher
 ON schoolnet_private.school_class_principal_mandates(teacher_id,school_id,school_year_id);
ALTER TABLE schoolnet_private.school_class_principal_mandates ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON schoolnet_private.school_class_principal_mandates FROM PUBLIC,anon,authenticated;

-- Snapshot the membership and current assignments. A restored membership/assignment
-- is not silently accepted as the original authorization.
CREATE FUNCTION schoolnet_private.s4g1_principal_effective(p_mandate uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $fn$
 SELECT EXISTS(
  SELECT 1 FROM schoolnet_private.school_class_principal_mandates d
  JOIN public.classes c ON c.id=d.class_id AND c.school_id=d.school_id
   AND c.school_year_id=d.school_year_id AND c.learning_context='school'
  JOIN public.schoolnet_schools s ON s.id=d.school_id AND s.status='active'
  JOIN public.schoolnet_school_memberships m ON m.id=d.membership_id AND m.school_id=d.school_id
   AND m.user_id=d.teacher_id AND m.member_role='teacher' AND m.status='active'
   AND m.revoked_at IS NULL AND m.assigned_at=d.membership_assigned_at
  JOIN public.profiles p ON p.id=d.teacher_id AND p.role::text='teacher'
  WHERE d.id=p_mandate AND d.revoked_at IS NULL AND EXISTS(
    SELECT 1 FROM public.schoolnet_school_teacher_subject_assignments a
    JOIN public.academic_subjects sub ON sub.id=a.subject_id AND sub.is_active
    WHERE a.school_id=d.school_id AND a.class_id=d.class_id AND a.school_year_id=d.school_year_id
     AND a.teacher_id=d.teacher_id AND a.status='active' AND a.revoked_at IS NULL
     AND (sub.school_id IS NULL OR sub.school_id=d.school_id)
     AND (d.assignment_snapshot->>a.id::text)::timestamptz=a.assigned_at));
$fn$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g1_principal_effective(uuid) FROM PUBLIC,anon,authenticated;

CREATE FUNCTION schoolnet_private.s4g1_is_class_principal(p_school uuid,p_class uuid,p_year uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $fn$
 SELECT auth.uid() IS NOT NULL AND EXISTS(
  SELECT 1 FROM schoolnet_private.school_class_principal_mandates d
  WHERE d.school_id=p_school AND d.class_id=p_class AND d.school_year_id=p_year
   AND d.teacher_id=auth.uid() AND schoolnet_private.s4g1_principal_effective(d.id));
$fn$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g1_is_class_principal(uuid,uuid,uuid) FROM PUBLIC,anon,authenticated;

CREATE FUNCTION schoolnet_private.s4g1_class_principal_status(p_school uuid,p_class uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $fn$
DECLARE y uuid;
BEGIN
 IF schoolnet_private.c3c_catalog_admin(p_school) IS DISTINCT FROM true
 THEN RAISE EXCEPTION 'S4G1_ADMIN_DENIED' USING ERRCODE='42501'; END IF;
 SELECT c.school_year_id INTO y FROM public.classes c
 WHERE c.id=p_class AND c.school_id=p_school AND c.learning_context='school';
 IF NOT FOUND THEN RAISE EXCEPTION 'S4G1_CLASS_DENIED' USING ERRCODE='42501'; END IF;
 RETURN jsonb_build_object('schoolId',p_school,'classId',p_class,'schoolYearId',y,
  'eligibleTeachers',COALESCE((
    SELECT jsonb_agg(jsonb_build_object('id',q.id,'name',q.full_name) ORDER BY q.full_name,q.id)
    FROM (SELECT DISTINCT p.id,COALESCE(NULLIF(btrim(p.full_name),''),'Enseignant') AS full_name
     FROM public.schoolnet_school_teacher_subject_assignments a
     JOIN public.schoolnet_school_memberships m ON m.school_id=a.school_id AND m.user_id=a.teacher_id
      AND m.member_role='teacher' AND m.status='active' AND m.revoked_at IS NULL
     JOIN public.profiles p ON p.id=a.teacher_id AND p.role::text='teacher'
     JOIN public.academic_subjects sub ON sub.id=a.subject_id AND sub.is_active
     WHERE a.school_id=p_school AND a.class_id=p_class AND a.school_year_id=y
      AND a.status='active' AND a.revoked_at IS NULL AND (sub.school_id IS NULL OR sub.school_id=p_school)) q
   ),'[]'::jsonb),
  'current',(SELECT jsonb_build_object('id',d.id,'teacherId',d.teacher_id,'teacherName',COALESCE(NULLIF(btrim(p.full_name),''),'Enseignant'),
   'effective',schoolnet_private.s4g1_principal_effective(d.id),'grantedAt',d.granted_at)
   FROM schoolnet_private.school_class_principal_mandates d JOIN public.profiles p ON p.id=d.teacher_id
   WHERE d.school_id=p_school AND d.class_id=p_class AND d.school_year_id=y AND d.revoked_at IS NULL),
  'history',(SELECT COALESCE(jsonb_agg(to_jsonb(h) ORDER BY h."grantedAt" DESC,h.id),'[]'::jsonb)
    FROM (SELECT d.id,d.teacher_id AS "teacherId",COALESCE(NULLIF(btrim(p.full_name),''),'Enseignant') AS "teacherName",d.granted_at AS "grantedAt",
      d.grant_reason AS "grantReason",d.revoked_at AS "revokedAt",d.revoke_reason AS "revokeReason"
      FROM schoolnet_private.school_class_principal_mandates d JOIN public.profiles p ON p.id=d.teacher_id
      WHERE d.school_id=p_school AND d.class_id=p_class AND d.school_year_id=y
      ORDER BY d.granted_at DESC,d.id LIMIT 50) h));
END $fn$;

CREATE FUNCTION schoolnet_private.s4g1_set_class_principal(p_school uuid,p_class uuid,p_teacher uuid,p_expected uuid,p_reason text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $fn$
DECLARE y uuid; old_id uuid; mem uuid; mem_since timestamptz; snap jsonb; new_id uuid;
BEGIN
 PERFORM schoolnet_private.assert_s3c_access(p_school,true);
 IF schoolnet_private.c3c_catalog_admin(p_school) IS DISTINCT FROM true
 THEN RAISE EXCEPTION 'S4G1_ADMIN_DENIED' USING ERRCODE='42501'; END IF;
 IF p_reason IS NULL OR char_length(btrim(p_reason)) NOT BETWEEN 3 AND 500
 THEN RAISE EXCEPTION 'S4G1_REASON_REQUIRED' USING ERRCODE='22023'; END IF;
 IF current_setting('transaction_isolation')<>'read committed'
 THEN RAISE EXCEPTION 'S4G1_RETRY' USING ERRCODE='40001'; END IF;
 SELECT c.school_year_id INTO y FROM public.classes c
 WHERE c.id=p_class AND c.school_id=p_school AND c.learning_context='school' FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'S4G1_CLASS_DENIED' USING ERRCODE='42501'; END IF;
 SELECT d.id INTO old_id FROM schoolnet_private.school_class_principal_mandates d
 WHERE d.school_id=p_school AND d.class_id=p_class AND d.school_year_id=y AND d.revoked_at IS NULL FOR UPDATE;
 IF old_id IS DISTINCT FROM p_expected THEN RAISE EXCEPTION 'S4G1_STALE_MANDATE' USING ERRCODE='40001'; END IF;
 IF p_teacher IS NULL AND old_id IS NULL THEN RAISE EXCEPTION 'S4G1_NO_MANDATE' USING ERRCODE='22023'; END IF;
 IF p_teacher IS NOT NULL THEN
  SELECT m.id,m.assigned_at INTO STRICT mem,mem_since FROM public.schoolnet_school_memberships m
  JOIN public.profiles p ON p.id=m.user_id AND p.role::text='teacher'
  WHERE m.school_id=p_school AND m.user_id=p_teacher AND m.member_role='teacher'
   AND m.status='active' AND m.revoked_at IS NULL FOR SHARE OF m,p;
  PERFORM 1 FROM public.schoolnet_school_teacher_subject_assignments a
   JOIN public.academic_subjects sub ON sub.id=a.subject_id AND sub.is_active
   WHERE a.school_id=p_school AND a.class_id=p_class AND a.school_year_id=y AND a.teacher_id=p_teacher
     AND a.status='active' AND a.revoked_at IS NULL AND (sub.school_id IS NULL OR sub.school_id=p_school) FOR SHARE OF a,sub;
  SELECT jsonb_object_agg(a.id::text,to_jsonb(a.assigned_at)) INTO snap
   FROM public.schoolnet_school_teacher_subject_assignments a JOIN public.academic_subjects sub ON sub.id=a.subject_id AND sub.is_active
   WHERE a.school_id=p_school AND a.class_id=p_class AND a.school_year_id=y AND a.teacher_id=p_teacher
    AND a.status='active' AND a.revoked_at IS NULL AND (sub.school_id IS NULL OR sub.school_id=p_school);
  IF snap IS NULL THEN RAISE EXCEPTION 'S4G1_TEACHER_NOT_ASSIGNED' USING ERRCODE='42501'; END IF;
 END IF;
 IF old_id IS NOT NULL THEN
  UPDATE schoolnet_private.school_class_principal_mandates
   SET revoked_at=clock_timestamp(),revoked_by=auth.uid(),revoke_reason=btrim(p_reason) WHERE id=old_id;
 END IF;
 IF p_teacher IS NOT NULL THEN
  INSERT INTO schoolnet_private.school_class_principal_mandates(school_id,class_id,school_year_id,teacher_id,membership_id,membership_assigned_at,assignment_snapshot,granted_by,grant_reason)
   VALUES(p_school,p_class,y,p_teacher,mem,mem_since,snap,auth.uid(),btrim(p_reason)) RETURNING id INTO new_id;
  IF schoolnet_private.s4g1_principal_effective(new_id) IS DISTINCT FROM true THEN RAISE EXCEPTION 'S4G1_INEFFECTIVE_MANDATE' USING ERRCODE='42501'; END IF;
 END IF;
 RETURN jsonb_build_object('mandateId',new_id,'classId',p_class,'schoolYearId',y,'revokedMandateId',old_id);
EXCEPTION WHEN no_data_found OR too_many_rows THEN RAISE EXCEPTION 'S4G1_TEACHER_NOT_ELIGIBLE' USING ERRCODE='42501';
END $fn$;

CREATE FUNCTION schoolnet_private.s4g1_my_principal_classes()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $fn$
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS(SELECT 1 FROM public.profiles p WHERE p.id=auth.uid() AND p.role::text='teacher')
 THEN RAISE EXCEPTION 'S4G1_TEACHER_DENIED' USING ERRCODE='42501'; END IF;
 RETURN COALESCE((SELECT jsonb_agg(jsonb_build_object('id',d.id,'schoolId',d.school_id,'classId',d.class_id,
  'schoolYearId',d.school_year_id,'className',c.name,'schoolName',s.name,'schoolYear',y.name) ORDER BY s.name,y.name,c.name)
  FROM schoolnet_private.school_class_principal_mandates d JOIN public.classes c ON c.id=d.class_id
  JOIN public.schoolnet_schools s ON s.id=d.school_id JOIN public.school_years y ON y.id=d.school_year_id
  WHERE d.teacher_id=auth.uid() AND schoolnet_private.s4g1_principal_effective(d.id)),'[]'::jsonb);
END $fn$;

REVOKE ALL ON FUNCTION schoolnet_private.s4g1_class_principal_status(uuid,uuid),
 schoolnet_private.s4g1_set_class_principal(uuid,uuid,uuid,uuid,text),
 schoolnet_private.s4g1_my_principal_classes() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4g1_class_principal_status(uuid,uuid),
 schoolnet_private.s4g1_set_class_principal(uuid,uuid,uuid,uuid,text),
 schoolnet_private.s4g1_my_principal_classes() TO authenticated;

CREATE FUNCTION public.schoolnet_school_class_principal_status(p_school_id uuid,p_class_id uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $fn$
 SELECT schoolnet_private.s4g1_class_principal_status(p_school_id,p_class_id);
$fn$;
CREATE FUNCTION public.schoolnet_school_set_class_principal(p_school_id uuid,p_class_id uuid,p_teacher_id uuid,p_expected_mandate_id uuid,p_reason text)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $fn$
 SELECT schoolnet_private.s4g1_set_class_principal(p_school_id,p_class_id,p_teacher_id,p_expected_mandate_id,p_reason);
$fn$;
CREATE FUNCTION public.schoolnet_teacher_principal_classes()
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $fn$
 SELECT schoolnet_private.s4g1_my_principal_classes();
$fn$;
REVOKE ALL ON FUNCTION public.schoolnet_school_class_principal_status(uuid,uuid),
 public.schoolnet_school_set_class_principal(uuid,uuid,uuid,uuid,text),public.schoolnet_teacher_principal_classes() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.schoolnet_school_class_principal_status(uuid,uuid),
 public.schoolnet_school_set_class_principal(uuid,uuid,uuid,uuid,text),public.schoolnet_teacher_principal_classes() TO authenticated;

-- This migration intentionally does not modify coefficient or bulletin policies.
NOTIFY pgrst,'reload schema';
COMMIT;
