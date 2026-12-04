-- S4-G.6-B2.1: hosted pilot ranking preview. No alteration of approved snapshots.
BEGIN;
SET LOCAL lock_timeout='4s';
SET LOCAL statement_timeout='60s';
DO $guard$
BEGIN
 IF to_regprocedure('schoolnet_private.s4g6a_scope(uuid,uuid,uuid,uuid)') IS NULL
 OR to_regprocedure('schoolnet_private.s4g4_student_projection(uuid,uuid,uuid,uuid)') IS NULL
 OR to_regclass('schoolnet_private.school_bulletin_v2_publications') IS NOT NULL
 THEN RAISE EXCEPTION 'S4G6B21_PREFLIGHT'; END IF;
END $guard$;

-- Private numerical kernel, independently testable. Input only comes from
-- the existing official averages projection, not from the browser.
-- All ranks use the rounded displayed average (competition ranking).
CREATE FUNCTION schoolnet_private.s4g6b21_rank(p_rows jsonb,p_student uuid)
RETURNS jsonb LANGUAGE plpgsql IMMUTABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
DECLARE r jsonb; s jsonb; own jsonb; n integer; ready_count integer:=0;
 expected jsonb; ids jsonb; value numeric; result jsonb; subject_ranks jsonb;
BEGIN
 IF p_student IS NULL OR jsonb_typeof(p_rows) IS DISTINCT FROM 'array'
 THEN RAISE EXCEPTION 'S4G6B21_INVALID_INPUT' USING ERRCODE='22023';END IF;
 n:=jsonb_array_length(p_rows);
 IF n NOT BETWEEN 1 AND 250 THEN RAISE EXCEPTION 'S4G6B21_COHORT_SIZE' USING ERRCODE='22023';END IF;
 IF (SELECT count(DISTINCT (x->>'studentId')::uuid) FROM jsonb_array_elements(p_rows) x)<>n
 THEN RAISE EXCEPTION 'S4G6B21_DUPLICATE_STUDENT' USING ERRCODE='22023';END IF;
 SELECT x INTO own FROM jsonb_array_elements(p_rows) x WHERE (x->>'studentId')::uuid=p_student;
 IF NOT FOUND THEN RAISE EXCEPTION 'S4G6B21_STUDENT_MISSING' USING ERRCODE='22023';END IF;
 IF jsonb_typeof(own->'subjects') IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'S4G6B21_SUBJECTS' USING ERRCODE='22023';END IF;
 SELECT jsonb_agg((x->>'subjectId')::uuid ORDER BY (x->>'subjectId')::uuid)
 INTO expected FROM jsonb_array_elements(own->'subjects') x;
 IF expected IS NULL OR jsonb_array_length(expected) NOT BETWEEN 1 AND 60
 OR (SELECT count(DISTINCT x) FROM jsonb_array_elements(expected) x)<>jsonb_array_length(expected)
 OR expected @> '[null]'::jsonb
 THEN RAISE EXCEPTION 'S4G6B21_SUBJECTS' USING ERRCODE='22023';END IF;
 FOR r IN SELECT x FROM jsonb_array_elements(p_rows) x LOOP
  IF jsonb_typeof(r->'subjects') IS DISTINCT FROM 'array'
  THEN RAISE EXCEPTION 'S4G6B21_SUBJECTS' USING ERRCODE='22023';END IF;
  SELECT jsonb_agg((x->>'subjectId')::uuid ORDER BY (x->>'subjectId')::uuid) INTO ids FROM jsonb_array_elements(r->'subjects') x;
  IF ids IS DISTINCT FROM expected THEN RAISE EXCEPTION 'S4G6B21_SUBJECT_MISMATCH' USING ERRCODE='22023';END IF;
  IF r->>'state' IS DISTINCT FROM 'ready' THEN CONTINUE;END IF;
  IF jsonb_typeof(r->'averageOn20') IS DISTINCT FROM 'number' THEN RAISE EXCEPTION 'S4G6B21_AVERAGE' USING ERRCODE='22023';END IF;
  value:=(r->>'averageOn20')::numeric;
  IF value NOT BETWEEN 0 AND 20 THEN RAISE EXCEPTION 'S4G6B21_AVERAGE' USING ERRCODE='22023';END IF;
  FOR s IN SELECT x FROM jsonb_array_elements(r->'subjects') x LOOP
   IF s->>'state' IS DISTINCT FROM 'ready' OR jsonb_typeof(s->'averageOn20') IS DISTINCT FROM 'number'
   THEN RAISE EXCEPTION 'S4G6B21_SUBJECT_AVERAGE' USING ERRCODE='22023';END IF;
   value:=(s->>'averageOn20')::numeric;
   IF value NOT BETWEEN 0 AND 20 THEN RAISE EXCEPTION 'S4G6B21_SUBJECT_AVERAGE' USING ERRCODE='22023';END IF;
  END LOOP;
  ready_count:=ready_count+1;
 END LOOP;
 IF ready_count<>n THEN
  RETURN jsonb_build_object('state','incomplete','studentCount',n,'readyCount',ready_count,'rank',NULL,'tied',NULL,
   'classAverage',NULL,'classMin',NULL,'classMax',NULL,'subjects','[]'::jsonb);
 END IF;
 WITH averages AS (
  SELECT (x->>'studentId')::uuid AS id,round((x->>'averageOn20')::numeric,2) AS score FROM jsonb_array_elements(p_rows) x
 ), ranked AS (
  SELECT id,rank() OVER(ORDER BY score DESC) AS position,count(*) OVER(PARTITION BY score)>1 AS tied,
   round(avg(score) OVER(),2) AS class_average,min(score) OVER() AS class_min,max(score) OVER() AS class_max FROM averages
 )
 SELECT jsonb_build_object('state','ready','studentCount',n,'readyCount',n,'rank',position,'tied',tied,
 'classAverage',class_average,'classMin',class_min,'classMax',class_max) INTO result FROM ranked WHERE id=p_student;
 WITH scores AS (
  SELECT (r0->>'studentId')::uuid AS id,(s0->>'subjectId')::uuid AS subject_id,round((s0->>'averageOn20')::numeric,2) AS score
  FROM jsonb_array_elements(p_rows) r0 CROSS JOIN LATERAL jsonb_array_elements(r0->'subjects') s0
 ), ranked AS (
  SELECT id,subject_id,rank() OVER(PARTITION BY subject_id ORDER BY score DESC) AS position,
  count(*) OVER(PARTITION BY subject_id,score)>1 AS tied FROM scores
 )
 SELECT jsonb_agg(jsonb_build_object('subjectId',subject_id,'rank',position,'tied',tied) ORDER BY subject_id)
 INTO subject_ranks FROM ranked WHERE id=p_student;
 RETURN result||jsonb_build_object('subjects',subject_ranks);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g6b21_rank(jsonb,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Existing exact pilot scope and admin/principal mandate; no new access to
-- another pupil's grades. Check all active assignments, even if the existing
-- roster would omit an invalid membership. Historical transfers fail closed.
CREATE FUNCTION schoolnet_private.s4g6b21_ranking_preview(p_school uuid,p_period uuid,p_class uuid,p_student uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE yr uuid; n integer; distinct_n integer; roster jsonb; rows jsonb; context jsonb; blocked jsonb;
BEGIN
 PERFORM schoolnet_private.s4g6a_scope(p_school,p_period,p_class,p_student);
 yr:=schoolnet_private.s4g4_read_scope(p_school,p_period,p_class);
 context:=jsonb_build_object('schoolId',p_school,'schoolYearId',yr,'classId',p_class,'periodId',p_period,
 'studentId',p_student,'previewOnly',true,'rule','COMPETITION_ROUNDED_2_V1');
 SELECT count(*),count(DISTINCT a.student_id) INTO n,distinct_n FROM public.schoolnet_school_student_class_assignments a
 WHERE a.school_id=p_school AND a.class_id=p_class AND a.school_year_id=yr AND a.status='active' AND a.revoked_at IS NULL;
 IF n>250 THEN RAISE EXCEPTION 'S4G6B21_COHORT_LIMIT' USING ERRCODE='54000';END IF;
 blocked:=jsonb_build_object('state','cohort_review','studentCount',distinct_n,'readyCount',NULL,'rank',NULL,'tied',NULL,
 'classAverage',NULL,'classMin',NULL,'classMax',NULL,'subjects','[]'::jsonb);
 roster:=schoolnet_private.s4g4_roster(p_school,p_period,p_class)->'students';
 IF n=0 OR n<>distinct_n OR jsonb_array_length(roster)<>n OR EXISTS(
 SELECT 1 FROM jsonb_array_elements(roster) x WHERE
 NOT schoolnet_private.s4g4_student_current(p_school,p_class,yr,(x->>'studentId')::uuid)
 OR EXISTS(SELECT 1 FROM public.schoolnet_school_student_class_assignments h WHERE h.student_id=(x->>'studentId')::uuid
 AND h.school_year_id=yr AND (h.school_id<>p_school OR h.class_id<>p_class))
 ) THEN RETURN context||blocked;END IF;
 BEGIN
  SELECT jsonb_agg(schoolnet_private.s4g4_student_projection(p_school,p_period,p_class,(x->>'studentId')::uuid)
    ORDER BY x->>'studentId') INTO rows FROM jsonb_array_elements(roster) x;
 EXCEPTION WHEN insufficient_privilege THEN
  IF SQLERRM='S4D3B_CURRICULUM_NOT_APPROVED' OR SQLERRM='S4D3B_INACTIVE_EXPECTED_SUBJECT'
  THEN RETURN context||(blocked||jsonb_build_object('state','not_configured'));END IF;
  RAISE;
 END;
 RETURN context||schoolnet_private.s4g6b21_rank(rows,p_student);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g6b21_ranking_preview(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4g6b21_ranking_preview(uuid,uuid,uuid,uuid) TO authenticated;
CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_ranking(p_school_id uuid,p_period_id uuid,p_class_id uuid,p_student_id uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g6b21_ranking_preview(p_school_id,p_period_id,p_class_id,p_student_id);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_v2_pilot_ranking(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.schoolnet_bulletin_v2_pilot_ranking(uuid,uuid,uuid,uuid) TO authenticated;
NOTIFY pgrst,'reload schema';
COMMIT;
