BEGIN;
-- Phase 1: the present year inconsistency blocks enrollment but not reference/rule work.
SET LOCAL ROLE authenticated;
DO $qa$
DECLARE s uuid:='00000000-0000-4000-8000-000000000001';p uuid:='00000000-0000-4000-8000-000000000002';c uuid:='00000000-0000-4000-8000-000000000003';st uuid; a uuid:='00000000-0000-4000-8000-000000000010';t uuid:='00000000-0000-4000-8000-000000000011';sa uuid:='00000000-0000-4000-8000-000000000020';ts uuid:='00000000-0000-4000-8000-000000000021';cl jsonb;policy jsonb;v jsonb;pv text;dossier text;refs text[]:=ARRAY[]::text[];ids uuid[]:=ARRAY['00000000-0000-4000-8000-000000000004'::uuid,'00000000-0000-4000-8000-000000000030'::uuid,'00000000-0000-4000-8000-000000000031'::uuid];ev uuid;denied boolean;proposals jsonb:='{}'::jsonb;
BEGIN
 cl:=jsonb_build_object('sub',a,'role','authenticated','session_id',sa,'exp',floor(extract(epoch FROM now()+interval '15 minutes'))::bigint);
 PERFORM set_config('qa.actor',a::text,true);PERFORM set_config('qa.role','school_admin',true);PERFORM set_config('qa.grant','yes',true);PERFORM set_config('qa.claims',cl::text,true);
 policy:='{"bands":[{"min":0,"text":"A"},{"min":8,"text":"B"},{"min":10,"text":"C"},{"min":12,"text":"D"},{"min":14,"text":"E"},{"min":16,"text":"F"}],"distinctions":{"enabled":true,"honorRoll":12,"encouragement":14,"congratulations":16}}';
 v:=public.schoolnet_bulletin_v2_pilot_suggestion_rules(s,p,c,ids[1],'save',0,policy);
 IF v->>'version'<>'1' THEN RAISE EXCEPTION 'RULE_SAVE';END IF;
 FOREACH st IN ARRAY ids LOOP
  v:=public.schoolnet_bulletin_v2_pilot_suggestion_rules(s,p,c,st,'read',NULL,NULL);
  IF v->'policy' IS DISTINCT FROM policy OR v->>'version'<>'1' THEN RAISE EXCEPTION 'CLASS_RULE_SHARING';END IF;
  v:=public.schoolnet_bulletin_v2_pilot_identity_save_auto(s,p,c,st,NULL,'{"sourceReference":"AUTO","nationalMatricule":null}'::jsonb,'keep',NULL);
  dossier:=v->'identity'->>'sourceReference';ev:=(v->>'eventId')::uuid;
  IF dossier !~ '^SN-DOS-[0-9a-f]{32}-[0-9a-f]{32}-[0-9a-f]{32}$' OR dossier=ANY(refs) OR v->'identity'->'nationalMatricule' IS DISTINCT FROM 'null'::jsonb THEN RAISE EXCEPTION 'IDENTITY_UNIQUE';END IF;
  refs:=array_append(refs,dossier);
  v:=public.schoolnet_bulletin_v2_pilot_identity_save_auto(s,p,c,st,ev,'{"sourceReference":"AUTO","nationalMatricule":null}'::jsonb,'keep',NULL);
  IF v->'identity'->>'sourceReference' IS DISTINCT FROM dossier THEN RAISE EXCEPTION 'IDENTITY_REUSE';END IF;
  v:=public.schoolnet_bulletin_v2_pilot_enrollment(s,p,c,st,'read',NULL,NULL);
  IF v->>'blocker'<>'year_alignment_required' OR v->'enrollmentNumber' IS DISTINCT FROM 'null'::jsonb THEN RAISE EXCEPTION 'YEAR_BLOCK';END IF;
 END LOOP;
 PERFORM set_config('qa.actor',t::text,true);PERFORM set_config('qa.role','teacher',true);PERFORM set_config('qa.claims',(cl||jsonb_build_object('sub',t,'session_id',ts))::text,true);
 FOREACH st IN ARRAY ids LOOP
  v:=public.schoolnet_bulletin_v2_pilot_suggestion_rules(s,p,c,st,'read',NULL,NULL);
  IF v->'canEdit' IS DISTINCT FROM 'false'::jsonb OR v->'policy' IS DISTINCT FROM policy THEN RAISE EXCEPTION 'TEACHER_POLICY';END IF;
  v:=public.schoolnet_bulletin_v2_pilot_council_action_auto(s,p,c,st,'proposed',NULL,'qa-digest',jsonb_build_object('reference','AUTO','councilDate',current_date,'appreciation','QA '||right(st::text,2),'distinction','none','workSanction','none','attendanceSanction','none'),NULL);
  proposals:=proposals||jsonb_build_object(st::text,v);
  IF pv IS NULL THEN pv:=v->'decision'->>'reference';END IF;
  IF v->'decision'->>'reference' IS DISTINCT FROM pv OR pv !~ '^SN-PV-[0-9a-f]{32}-[0-9a-f]{32}-[0-9]{8}$' THEN RAISE EXCEPTION 'SHARED_PV';END IF;
 END LOOP;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_suggestion_rules(s,p,c,ids[1],'save',1,policy);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;IF NOT denied THEN RAISE EXCEPTION 'TEACHER_EDIT';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_suggestion_rules(s,p,c,a,'read',NULL,NULL);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;IF NOT denied THEN RAISE EXCEPTION 'OUTSIDE_ROSTER';END IF;
 PERFORM set_config('qa.proposals',proposals::text,true);
 PERFORM set_config('qa.actor',a::text,true);PERFORM set_config('qa.role','school_admin',true);PERFORM set_config('qa.claims',cl::text,true);
END $qa$;
RESET ROLE;
DO $qa$ BEGIN
 IF (SELECT count(*) FROM schoolnet_private.qa_b26_identity)<>3 OR (SELECT count(DISTINCT reference) FROM schoolnet_private.qa_b26_identity)<>3 OR (SELECT count(*) FROM public.student_enrollments)<>1 OR (SELECT count(DISTINCT decision->>'reference') FROM schoolnet_private.qa_b26_council)<>1 OR (SELECT count(*) FROM schoolnet_private.qa_b26_council)<>3 THEN RAISE EXCEPTION 'PHASE1';END IF;
END $qa$;
-- Phase 2: simulate a separately reconciled calendar ONLY in the fixture.
UPDATE public.student_enrollments SET status='completed' WHERE school_year_id='00000000-0000-4000-8000-000000000006';
UPDATE public.school_years SET is_current=(id='00000000-0000-4000-8000-000000000005');
CREATE TABLE public.school_year_rollover_decisions(id uuid);
CREATE TABLE public.school_year_rollover_runs(id uuid);
CREATE FUNCTION public.admin_finalize_school_year_rollover(uuid,uuid,text) RETURNS jsonb LANGUAGE sql AS $$ SELECT '{}'::jsonb $$;
CREATE FUNCTION public.qa_year_guard() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RETURN NEW;END $$;
CREATE TRIGGER trg_schoolnet_guard_school_year_rollover BEFORE UPDATE OF is_current ON public.school_years FOR EACH ROW EXECUTE FUNCTION public.qa_year_guard();
-- Deliberately one conflicting historical class link, to be excluded from creation.
INSERT INTO public.class_students VALUES('00000000-0000-4000-8000-000000000003','00000000-0000-4000-8000-000000000031');
SET LOCAL ROLE authenticated;
DO $qa$
DECLARE s uuid:='00000000-0000-4000-8000-000000000001';p uuid:='00000000-0000-4000-8000-000000000002';c uuid:='00000000-0000-4000-8000-000000000003';a uuid:='00000000-0000-4000-8000-000000000004';b uuid:='00000000-0000-4000-8000-000000000030';x uuid:='00000000-0000-4000-8000-000000000031';st uuid;v jsonb;numbers text[]:=ARRAY[]::text[];n text;denied boolean;
BEGIN
 FOREACH st IN ARRAY ARRAY[a,b] LOOP
  v:=public.schoolnet_bulletin_v2_pilot_enrollment(s,p,c,st,'create',current_date,'new');
  n:=v->>'enrollmentNumber';
  IF v->>'state'<>'registered' OR n !~ '^INS-2026-[0-9]{6}$' OR n=ANY(numbers) THEN RAISE EXCEPTION 'REGISTRATION_NUMBER';END IF;
  numbers:=array_append(numbers,n);
  v:=public.schoolnet_bulletin_v2_pilot_enrollment(s,p,c,st,'read',NULL,NULL);
  IF v->>'enrollmentNumber' IS DISTINCT FROM n THEN RAISE EXCEPTION 'REGISTRATION_REUSE';END IF;
  denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_enrollment(s,p,c,st,'create',current_date,'new');EXCEPTION WHEN SQLSTATE 'PT409' THEN denied:=true;END;IF NOT denied THEN RAISE EXCEPTION 'DUPLICATE';END IF;
 END LOOP;
 v:=public.schoolnet_bulletin_v2_pilot_enrollment(s,p,c,x,'read',NULL,NULL);
 IF v->>'state'<>'conflict' OR v->'canCreate' IS DISTINCT FROM 'false'::jsonb THEN RAISE EXCEPTION 'V1_CONFLICT';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_enrollment(s,p,c,x,'create',current_date,'new');EXCEPTION WHEN SQLSTATE 'PT409' THEN denied:=true;END;IF NOT denied THEN RAISE EXCEPTION 'V1_CONFLICT_WRITE';END IF;
END $qa$;
DO $qa$
DECLARE rec record;v jsonb;expected jsonb;
BEGIN
 -- Confirm with the authenticated administrative role, not postgres.
 FOR rec IN SELECT * FROM jsonb_each(current_setting('qa.proposals')::jsonb) LOOP
  expected:=rec.value->'decision';
  v:=public.schoolnet_bulletin_v2_pilot_council_action_auto('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000002','00000000-0000-4000-8000-000000000003',rec.key::uuid,'confirmed',(rec.value->>'eventId')::uuid,'qa-digest',NULL,NULL);
  IF v->'decision' IS DISTINCT FROM expected THEN RAISE EXCEPTION 'COUNCIL_CONTENT';END IF;
 END LOOP;
END $qa$;
RESET ROLE;
DO $qa$ BEGIN
 IF (SELECT count(*) FROM public.student_enrollments)<>3 OR (SELECT count(DISTINCT enrollment_number) FROM public.student_enrollments)<>3 OR (SELECT count(*) FROM public.student_enrollment_events WHERE event_type='created')<>3 OR (SELECT count(*) FROM public.class_students)<>1 OR (SELECT count(*) FROM schoolnet_private.qa_b26_council WHERE confirmed)<>3 OR (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_suggestion_versions)<>1 OR (SELECT jsonb_agg(jsonb_build_array(id,revision,sha) ORDER BY id) FROM schoolnet_private.qa_b26_history) IS DISTINCT FROM jsonb_build_array(jsonb_build_array(1,1,repeat('a',64)),jsonb_build_array(2,2,repeat('b',64))) THEN RAISE EXCEPTION 'FINAL_STATE';END IF;
END $qa$;
ROLLBACK;
SELECT 'B2.6 INTEGRATED THREE-STUDENT SQL QA PASS' AS verification;
