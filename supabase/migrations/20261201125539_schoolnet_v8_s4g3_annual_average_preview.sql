-- S4-G.3: annual preview only, secondary general three-term formula confirmed by owner.
-- No changes to term calculation, grades, curricula, period locks or reports.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='60s';

CREATE FUNCTION schoolnet_private.s4g3_annual_weighted_average(t1 numeric,t2 numeric,t3 numeric)
RETURNS numeric LANGUAGE sql IMMUTABLE STRICT SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT CASE WHEN t1 BETWEEN 0 AND 20 AND t2 BETWEEN 0 AND 20 AND t3 BETWEEN 0 AND 20
 THEN round((t1+2*t2+2*t3)/5,2) ELSE NULL END;
$f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g3_annual_weighted_average(numeric,numeric,numeric) FROM PUBLIC,anon,authenticated;

CREATE FUNCTION schoolnet_private.s4g3_annual_general_preview(p_school uuid,p_year uuid,p_class uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE
 v_level text; v_start date; v_end date; v_base jsonb; v_periods jsonb:='[]'::jsonb;
 v_results jsonb[]:=ARRAY['[]'::jsonb,'[]'::jsonb,'[]'::jsonb]; v_students jsonb;
 v_period schoolnet_private.school_grading_periods%ROWTYPE; v_preview jsonb;
 v_i integer; v_code text; v_count integer; v_previous_end date;
BEGIN
 PERFORM schoolnet_private.c3c3_require_school_admin(p_school);
 SELECT l.name,y.starts_on,y.ends_on INTO v_level,v_start,v_end
 FROM public.classes c JOIN public.levels l ON l.id=c.level_id JOIN public.school_years y ON y.id=c.school_year_id
 WHERE c.id=p_class AND c.school_id=p_school AND c.school_year_id=p_year AND c.learning_context='school';
 IF NOT FOUND THEN RAISE EXCEPTION 'S4G3_SCOPE_DENIED' USING ERRCODE='42501'; END IF;
 v_base:=jsonb_build_object('schoolId',p_school,'schoolYearId',p_year,'classId',p_class,
  'previewOnly',true,'formula','CI_SECONDARY_TRIMESTER_1_2_2','periods','[]'::jsonb,'students','[]'::jsonb);
 -- The existing level catalogue has no programme/series regime field. This is a named preview,
 -- never certification of applicability to all schools or other programmes.
 IF v_level NOT IN ('6e','5e','4e','3e','2nde','1re','Tle') THEN
  RETURN v_base||jsonb_build_object('state','unsupported_level');
 END IF;
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_grading_periods p WHERE p.school_id=p_school AND p.school_year_id=p_year
  AND (p.code NOT IN ('T1','T2','T3') OR p.starts_on<v_start OR p.ends_on>v_end OR p.starts_on>p.ends_on))
 THEN RETURN v_base||jsonb_build_object('state','unsupported_schedule'); END IF;
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_grading_periods p WHERE p.school_id=p_school AND p.school_year_id=p_year
  GROUP BY p.code HAVING count(*)>1)
 THEN RETURN v_base||jsonb_build_object('state','unsupported_schedule'); END IF;
 FOR v_i IN 1..3 LOOP
  v_code:='T'||v_i;
  SELECT * INTO v_period FROM schoolnet_private.school_grading_periods p
   WHERE p.school_id=p_school AND p.school_year_id=p_year AND p.code=v_code;
  IF NOT FOUND THEN
   v_periods:=v_periods||jsonb_build_array(jsonb_build_object('code',v_code,'weight',CASE WHEN v_i=1 THEN 1 ELSE 2 END,
    'periodId',NULL,'locked',NULL,'state','missing'));
   CONTINUE;
  END IF;
  IF v_previous_end IS NOT NULL AND v_period.starts_on<=v_previous_end THEN
   RETURN v_base||jsonb_build_object('state','unsupported_schedule');
  END IF;
  v_previous_end:=v_period.ends_on;
  v_preview:=schoolnet_private.school_official_general_averages(p_school,v_period.id,p_class);
  IF v_preview->>'schoolId' IS DISTINCT FROM p_school::text OR v_preview->>'schoolYearId' IS DISTINCT FROM p_year::text
   OR v_preview->>'classId' IS DISTINCT FROM p_class::text OR v_preview->>'periodId' IS DISTINCT FROM v_period.id::text
   OR v_preview->'previewOnly' IS DISTINCT FROM 'true'::jsonb OR v_preview->'schoolAdminScoped' IS DISTINCT FROM 'true'::jsonb
   OR COALESCE(v_preview->>'state','') NOT IN ('preview','not_configured')
   OR jsonb_typeof(v_preview->'students') IS DISTINCT FROM 'array'
   OR jsonb_array_length(v_preview->'students')>250
   OR EXISTS(SELECT 1 FROM jsonb_array_elements(v_preview->'students') e
     GROUP BY e->>'studentId' HAVING count(*)>1)
  THEN RAISE EXCEPTION 'S4G3_INVALID_TERM_PREVIEW' USING ERRCODE='22023'; END IF;
  v_results[v_i]:=v_preview->'students';
  v_periods:=v_periods||jsonb_build_array(jsonb_build_object('code',v_code,'weight',CASE WHEN v_i=1 THEN 1 ELSE 2 END,
   'periodId',v_period.id,'locked',v_period.is_locked,'state',v_preview->>'state'));
 END LOOP;
 SELECT count(DISTINCT a.student_id) INTO v_count
 FROM public.schoolnet_school_student_class_assignments a
 JOIN public.schoolnet_school_memberships m ON m.school_id=a.school_id AND m.user_id=a.student_id
  AND m.member_role='student' AND m.status='active' AND m.revoked_at IS NULL
 JOIN public.profiles p ON p.id=a.student_id AND p.role::text='student'
 WHERE a.school_id=p_school AND a.school_year_id=p_year AND a.class_id=p_class AND a.status='active' AND a.revoked_at IS NULL;
 IF v_count>250 THEN RAISE EXCEPTION 'S4G3_TOO_MANY_STUDENTS' USING ERRCODE='54000'; END IF;
 WITH roster AS (
  SELECT DISTINCT a.student_id,COALESCE(NULLIF(btrim(p.full_name),''),'Élève') AS student_name
  FROM public.schoolnet_school_student_class_assignments a
  JOIN public.schoolnet_school_memberships m ON m.school_id=a.school_id AND m.user_id=a.student_id
   AND m.member_role='student' AND m.status='active' AND m.revoked_at IS NULL
  JOIN public.profiles p ON p.id=a.student_id AND p.role::text='student'
  WHERE a.school_id=p_school AND a.school_year_id=p_year AND a.class_id=p_class AND a.status='active' AND a.revoked_at IS NULL
 ), terms AS (
  SELECT r.*,
   EXISTS(SELECT 1 FROM public.schoolnet_school_student_class_assignments old
    WHERE old.student_id=r.student_id AND old.school_year_id=p_year
    AND (old.class_id<>p_class OR old.school_id<>p_school))
   OR (SELECT count(*) FROM public.schoolnet_school_student_class_assignments a
     WHERE a.student_id=r.student_id AND a.school_year_id=p_year AND a.status='active' AND a.revoked_at IS NULL)<>1 AS transfer_review,
   (SELECT (e->>'averageOn20')::numeric FROM jsonb_array_elements(v_results[1]) e
     WHERE e->>'studentId'=r.student_id::text AND e->>'state'='ready' AND jsonb_typeof(e->'averageOn20')='number') AS t1,
   (SELECT (e->>'averageOn20')::numeric FROM jsonb_array_elements(v_results[2]) e
     WHERE e->>'studentId'=r.student_id::text AND e->>'state'='ready' AND jsonb_typeof(e->'averageOn20')='number') AS t2,
   (SELECT (e->>'averageOn20')::numeric FROM jsonb_array_elements(v_results[3]) e
     WHERE e->>'studentId'=r.student_id::text AND e->>'state'='ready' AND jsonb_typeof(e->'averageOn20')='number') AS t3
  FROM roster r
 ), calculated AS (
  SELECT *,CASE WHEN NOT transfer_review THEN schoolnet_private.s4g3_annual_weighted_average(t1,t2,t3) ELSE NULL END AS annual
  FROM terms
 )
 SELECT COALESCE(jsonb_agg(jsonb_build_object('studentId',student_id,'studentName',student_name,
   't1',t1,'t2',t2,'t3',t3,'averageOn20',annual,
   'state',CASE WHEN transfer_review THEN 'transfer_review' WHEN annual IS NOT NULL THEN 'ready' ELSE 'incomplete' END)
   ORDER BY student_name,student_id),'[]'::jsonb) INTO v_students FROM calculated;
 RETURN v_base||jsonb_build_object('state','preview','periods',v_periods,'students',v_students);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g3_annual_general_preview(uuid,uuid,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4g3_annual_general_preview(uuid,uuid,uuid) TO authenticated;
CREATE FUNCTION public.schoolnet_school_annual_general_preview(p_school_id uuid,p_school_year_id uuid,p_class_id uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g3_annual_general_preview(p_school_id,p_school_year_id,p_class_id);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_school_annual_general_preview(uuid,uuid,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.schoolnet_school_annual_general_preview(uuid,uuid,uuid) TO authenticated;
NOTIFY pgrst,'reload schema';
COMMIT;
