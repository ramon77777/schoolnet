BEGIN;
DO $acl$ BEGIN
 IF has_function_privilege('anon','public.schoolnet_bulletin_v2_pilot_enrollment(uuid,uuid,uuid,uuid,text,date,text)','EXECUTE') OR has_function_privilege('service_role','public.schoolnet_bulletin_v2_pilot_enrollment(uuid,uuid,uuid,uuid,text,date,text)','EXECUTE') THEN RAISE EXCEPTION 'B26_ENROLLMENT_ACL';END IF;
END $acl$;
SET LOCAL ROLE authenticated;
DO $qa$
DECLARE s uuid:='00000000-0000-4000-8000-000000000001';p uuid:='00000000-0000-4000-8000-000000000002';c uuid:='00000000-0000-4000-8000-000000000003';st uuid:='00000000-0000-4000-8000-000000000004';a uuid:='00000000-0000-4000-8000-000000000010';sa uuid:='00000000-0000-4000-8000-000000000020';t uuid:='00000000-0000-4000-8000-000000000011';ts uuid:='00000000-0000-4000-8000-000000000021';claims jsonb;v jsonb;denied boolean;
BEGIN
 claims:=jsonb_build_object('sub',a,'role','authenticated','session_id',sa,'exp',floor(extract(epoch FROM now()+interval '15 minutes'))::bigint);
 PERFORM set_config('qa.actor',a::text,true);PERFORM set_config('qa.role','school_admin',true);PERFORM set_config('qa.grant','yes',true);PERFORM set_config('qa.identity','yes',true);PERFORM set_config('qa.claims',claims::text,true);
 v:=public.schoolnet_bulletin_v2_pilot_enrollment(s,p,c,st,'read',NULL,NULL);
 IF v->>'state'<>'blocked' OR v->>'blocker'<>'year_alignment_required' OR v->'enrollmentNumber' IS DISTINCT FROM 'null'::jsonb THEN RAISE EXCEPTION 'YEAR_GUARD';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_enrollment(s,p,c,st,'create',current_date,'new');EXCEPTION WHEN SQLSTATE 'PT409' THEN denied:=true;END;IF NOT denied THEN RAISE EXCEPTION 'YEAR_CREATE';END IF;
 PERFORM set_config('qa.actor',t::text,true);PERFORM set_config('qa.role','teacher',true);PERFORM set_config('qa.claims',(claims||jsonb_build_object('sub',t,'session_id',ts))::text,true);
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_enrollment(s,p,c,st,'read',NULL,NULL);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;IF NOT denied THEN RAISE EXCEPTION 'TEACHER_READ';END IF;
 PERFORM set_config('qa.actor',a::text,true);PERFORM set_config('qa.role','school_admin',true);PERFORM set_config('qa.claims',claims::text,true);
END $qa$;
RESET ROLE;
-- Fixture only: model a separately approved and completed annual transition.
UPDATE public.student_enrollments SET status='completed' WHERE school_year_id='00000000-0000-4000-8000-000000000006';
UPDATE public.school_years SET is_current=(id='00000000-0000-4000-8000-000000000005');
SET LOCAL ROLE authenticated;
DO $qa$ DECLARE v jsonb; BEGIN
 v:=public.schoolnet_bulletin_v2_pilot_enrollment('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000002','00000000-0000-4000-8000-000000000003','00000000-0000-4000-8000-000000000004','read',NULL,NULL);
 IF v->>'blocker'<>'rollover_not_installed' THEN RAISE EXCEPTION 'ROLLOVER_GUARD';END IF;
END $qa$;
RESET ROLE;
-- Presence fixtures only, not a test of the actual annual transition.
CREATE TABLE public.school_year_rollover_decisions(id uuid);
CREATE TABLE public.school_year_rollover_runs(id uuid);
CREATE FUNCTION public.admin_finalize_school_year_rollover(uuid,uuid,text) RETURNS jsonb LANGUAGE sql AS $$ SELECT '{}'::jsonb $$;
CREATE FUNCTION public.qa_year_guard() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RETURN NEW;END $$;
CREATE TRIGGER trg_schoolnet_guard_school_year_rollover BEFORE UPDATE OF is_current ON public.school_years FOR EACH ROW EXECUTE FUNCTION public.qa_year_guard();
SET LOCAL ROLE authenticated;
DO $qa$
DECLARE s uuid:='00000000-0000-4000-8000-000000000001';p uuid:='00000000-0000-4000-8000-000000000002';c uuid:='00000000-0000-4000-8000-000000000003';st uuid:='00000000-0000-4000-8000-000000000004';v jsonb;denied boolean;
BEGIN
 PERFORM set_config('qa.identity','no',true);
 v:=public.schoolnet_bulletin_v2_pilot_enrollment(s,p,c,st,'read',NULL,NULL);
 IF v->>'blocker'<>'identity_required' THEN RAISE EXCEPTION 'IDENTITY_GUARD';END IF;
 PERFORM set_config('qa.identity','yes',true);
 v:=public.schoolnet_bulletin_v2_pilot_enrollment(s,p,c,st,'read',NULL,NULL);
 IF v->>'state'<>'missing' OR v->'canCreate' IS DISTINCT FROM 'true'::jsonb THEN RAISE EXCEPTION 'MISSING_STATE';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_enrollment(s,p,c,st,'create',current_date+1,'new');EXCEPTION WHEN invalid_parameter_value THEN denied:=true;END;IF NOT denied THEN RAISE EXCEPTION 'FUTURE_DATE';END IF;
 v:=public.schoolnet_bulletin_v2_pilot_enrollment(s,p,c,st,'create',current_date,'new');
 IF v->>'state'<>'registered' OR v->>'enrollmentNumber'<>'INS-2026-000002' OR v->'canCreate' IS DISTINCT FROM 'false'::jsonb THEN RAISE EXCEPTION 'TRIGGER_NUMBER';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_enrollment(s,p,c,st,'create',current_date,'new');EXCEPTION WHEN SQLSTATE 'PT409' THEN denied:=true;END;IF NOT denied THEN RAISE EXCEPTION 'DUPLICATE';END IF;
 v:=public.schoolnet_bulletin_v2_pilot_enrollment(s,p,c,st,'read',NULL,NULL);
 IF v->>'enrollmentNumber'<>'INS-2026-000002' THEN RAISE EXCEPTION 'NUMBER_REUSE';END IF;
END $qa$;
RESET ROLE;
DO $qa$ BEGIN
 IF (SELECT count(*) FROM public.student_enrollments)<>2 OR (SELECT count(*) FROM public.student_enrollment_events WHERE event_type='created')<>2 OR (SELECT count(*) FROM public.class_students)<>0 OR (SELECT count(*) FROM public.profiles)<>2 OR (SELECT count(*) FROM public.student_enrollments WHERE enrollment_number='INS-2025-000001' AND status='completed')<>1 THEN RAISE EXCEPTION 'HISTORY';END IF;
END $qa$;
ROLLBACK;
SELECT 'B2.6-B CANONICAL ENROLLMENT BRIDGE QA PASS' AS verification;
