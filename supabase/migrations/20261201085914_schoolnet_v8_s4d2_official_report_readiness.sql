-- SCHOOLNET V8 / S4-D.2 : CANDIDATE ONLY — NOT INSTALLED.
-- Pure read-only, aggregate bulletin readiness. No V1 report_cards,
-- snapshots, grade edits, ranking, child visibility, storage or publication.
-- Source of truth: existing, isolated C.3-C official general-average preview.
BEGIN;
SET LOCAL lock_timeout='10s';
SET LOCAL statement_timeout='90s';
DO $preflight$
BEGIN
  IF to_regprocedure('schoolnet_private.school_official_general_averages(uuid,uuid,uuid)') IS NULL
    OR to_regprocedure('schoolnet_private.is_school_admin_for(uuid)') IS NULL
  THEN RAISE EXCEPTION 'S4D2_MISSING_OFFICIAL_AVERAGES' USING ERRCODE='42883'; END IF;
  IF to_regprocedure('public.schoolnet_school_official_report_readiness(uuid,uuid,uuid)') IS NOT NULL
  THEN RAISE EXCEPTION 'S4D2_ALREADY_INSTALLED' USING ERRCODE='42723'; END IF;
END $preflight$;

-- INVOKER: preserves the authenticated caller; private official source
-- performs its own stronger authorization, class/year/period checks.
CREATE FUNCTION public.schoolnet_school_official_report_readiness(
  p_school_id uuid, p_period_id uuid, p_class_id uuid
) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY INVOKER
SET search_path=pg_catalog
AS $fn$
DECLARE
  v_preview jsonb;
  v_rows jsonb;
  v_row jsonb;
  v_state text;
  v_expected integer;
  v_count integer;
  v_ready integer:=0;
  v_incomplete integer:=0;
  v_not_configured integer:=0;
  v_year uuid;
BEGIN
  IF auth.uid() IS NULL OR p_school_id IS NULL OR
    p_period_id IS NULL OR p_class_id IS NULL OR
    schoolnet_private.is_school_admin_for(p_school_id) IS DISTINCT FROM true
  THEN RAISE EXCEPTION 'S4D2_ACCESS_DENIED' USING ERRCODE='42501'; END IF;

  -- Internal function may see student names/averages, but the client NEVER does.
  v_preview:=schoolnet_private.school_official_general_averages(
    p_school_id,p_period_id,p_class_id
  );
  IF jsonb_typeof(v_preview) IS DISTINCT FROM 'object'
    OR v_preview->>'schoolId' IS DISTINCT FROM p_school_id::text
    OR v_preview->>'periodId' IS DISTINCT FROM p_period_id::text
    OR v_preview->>'classId' IS DISTINCT FROM p_class_id::text
    OR v_preview->'previewOnly' IS DISTINCT FROM 'true'::jsonb
    OR v_preview->'schoolAdminScoped' IS DISTINCT FROM 'true'::jsonb
    OR v_preview->>'state' NOT IN ('preview','not_configured')
    OR jsonb_typeof(v_preview->'students') IS DISTINCT FROM 'array'
    OR jsonb_typeof(v_preview->'studentCount') IS DISTINCT FROM 'number'
    OR jsonb_typeof(v_preview->'expectedSubjects') IS DISTINCT FROM 'number'
  THEN RAISE EXCEPTION 'S4D2_INVALID_SOURCE_CONTRACT' USING ERRCODE='22023'; END IF;

  BEGIN
    v_year:=(v_preview->>'schoolYearId')::uuid;
    v_count:=(v_preview->>'studentCount')::integer;
    v_expected:=(v_preview->>'expectedSubjects')::integer;
  EXCEPTION WHEN invalid_text_representation OR numeric_value_out_of_range
    THEN RAISE EXCEPTION 'S4D2_INVALID_COUNTS' USING ERRCODE='22023';
  END;
  v_state:=v_preview->>'state';
  v_rows:=v_preview->'students';
  IF v_year IS NULL OR v_count NOT BETWEEN 0 AND 250
    OR v_expected NOT BETWEEN 0 AND 60
    OR jsonb_array_length(v_rows)<>v_count
    OR (v_state='not_configured' AND v_count<>0)
    OR (v_state='preview' AND v_expected=0)
  THEN RAISE EXCEPTION 'S4D2_INCONSISTENT_PREVIEW' USING ERRCODE='22023'; END IF;

  FOR v_row IN SELECT value FROM jsonb_array_elements(v_rows) LOOP
    IF jsonb_typeof(v_row) IS DISTINCT FROM 'object'
    THEN RAISE EXCEPTION 'S4D2_INVALID_STUDENT_STATE' USING ERRCODE='22023'; END IF;
    CASE v_row->>'state'
      WHEN 'ready' THEN v_ready:=v_ready+1;
      WHEN 'incomplete' THEN v_incomplete:=v_incomplete+1;
      WHEN 'not_configured' THEN v_not_configured:=v_not_configured+1;
      ELSE RAISE EXCEPTION 'S4D2_INVALID_STUDENT_STATE' USING ERRCODE='22023';
    END CASE;
  END LOOP;
  IF v_ready+v_incomplete+v_not_configured<>v_count
  THEN RAISE EXCEPTION 'S4D2_MISSING_STUDENT_STATE' USING ERRCODE='22023'; END IF;

  RETURN jsonb_build_object(
    'schoolId',p_school_id,'schoolYearId',v_year,
    'classId',p_class_id,'periodId',p_period_id,
    'previewOnly',true,'state',v_state,
    'expectedSubjects',v_expected,'studentCount',v_count,
    'readyCount',v_ready,'incompleteCount',v_incomplete,
    'notConfiguredCount',v_not_configured,
    'canGenerate',false,'canPublish',false
  );
END;
$fn$;
REVOKE ALL ON FUNCTION public.schoolnet_school_official_report_readiness(uuid,uuid,uuid)
 FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.schoolnet_school_official_report_readiness(uuid,uuid,uuid)
 TO authenticated;
NOTIFY pgrst, 'reload schema';
COMMIT;
