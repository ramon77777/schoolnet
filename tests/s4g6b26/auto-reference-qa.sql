BEGIN;
DO $check$
BEGIN
 IF has_function_privilege('anon','public.schoolnet_bulletin_v2_pilot_identity_save_auto(uuid,uuid,uuid,uuid,uuid,jsonb,text,text)','EXECUTE') OR has_function_privilege('service_role','public.schoolnet_bulletin_v2_pilot_council_action_auto(uuid,uuid,uuid,uuid,text,uuid,text,jsonb,text)','EXECUTE') THEN RAISE EXCEPTION 'NEW_RPC_GRANT';END IF;
END $check$;
SET LOCAL ROLE authenticated;
DO $qa$
DECLARE a uuid:='00000000-0000-4000-8000-000000000001';p uuid:='00000000-0000-4000-8000-000000000003';c uuid:='00000000-0000-4000-8000-000000000004';st uuid:='00000000-0000-4000-8000-000000000005';st2 uuid:='00000000-0000-4000-8000-000000000006';rec uuid:='00000000-0000-4000-8000-000000000007';v jsonb;d jsonb;ref1 text;ref2 text;pv text;denied boolean;
BEGIN
 PERFORM set_config('qa.actor','admin',true);PERFORM set_config('qa.record','',true);PERFORM set_config('qa.ref','',true);
 d:='{"officialName":"QA","nationalMatricule":null,"sourceReference":"AUTO"}';
 v:=public.schoolnet_bulletin_v2_pilot_identity_save_auto(a,p,c,st,NULL,d,'keep',NULL);
 ref1:=v->'identity'->>'sourceReference';
 IF ref1 !~ '^SN-DOS-[0-9a-f]{32}-[0-9a-f]{32}-[0-9a-f]{32}$' OR v->'identity'->'nationalMatricule' IS DISTINCT FROM 'null'::jsonb OR v->>'photo'<>'keep' THEN RAISE EXCEPTION 'DOSSIER_REF';END IF;
 v:=public.schoolnet_bulletin_v2_pilot_identity_save_auto(a,p,c,st,NULL,d,'keep',NULL);
 IF v->'identity'->>'sourceReference' IS DISTINCT FROM ref1 THEN RAISE EXCEPTION 'DOSSIER_STABILITY';END IF;
 v:=public.schoolnet_bulletin_v2_pilot_identity_save_auto(a,p,c,st2,NULL,d,'keep',NULL);
 IF v->'identity'->>'sourceReference' IS NOT DISTINCT FROM ref1 THEN RAISE EXCEPTION 'DOSSIER_UNIQUENESS';END IF;
 PERFORM set_config('qa.record',rec::text,true);PERFORM set_config('qa.ref','EXTERNAL-OLD',true);
 v:=public.schoolnet_bulletin_v2_pilot_identity_save_auto(a,p,c,st,rec,d,'keep',NULL);
 IF v->'identity'->>'sourceReference' IS DISTINCT FROM 'EXTERNAL-OLD' THEN RAISE EXCEPTION 'DOSSIER_KEEP';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_identity_save_auto(a,p,c,st,NULL,d,'keep',NULL);EXCEPTION WHEN SQLSTATE 'PT409' THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'STALE_IDENTITY';END IF;
 PERFORM set_config('qa.actor','teacher',true);
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_identity_save_auto(a,p,c,st,rec,d,'keep',NULL);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'TEACHER_IDENTITY';END IF;
 d:='{"councilDate":"2026-12-07","reference":"AUTO","distinction":"none","workSanction":"none","attendanceSanction":"none"}';
 v:=public.schoolnet_bulletin_v2_pilot_council_action_auto(a,p,c,st,'proposed',NULL,'qa',d,NULL);
 pv:=v->'decision'->>'reference';
 IF pv !~ '^SN-PV-[0-9a-f]{32}-[0-9a-f]{32}-[0-9]{8}$' OR v->'decision'->>'distinction'<>'none' OR v->>'digest'<>'qa' THEN RAISE EXCEPTION 'COUNCIL_REF';END IF;
 v:=public.schoolnet_bulletin_v2_pilot_council_action_auto(a,p,c,st2,'proposed',NULL,'qa',d,NULL);
 IF v->'decision'->>'reference' IS DISTINCT FROM pv THEN RAISE EXCEPTION 'COUNCIL_SHARED';END IF;
 v:=public.schoolnet_bulletin_v2_pilot_council_action_auto(a,p,c,st,'proposed',NULL,'qa',d||'{"councilDate":"2026-12-08"}',NULL);
 IF v->'decision'->>'reference' IS NOT DISTINCT FROM pv THEN RAISE EXCEPTION 'COUNCIL_DATE';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_council_action_auto(a,p,c,st,'proposed',NULL,'qa',d||'{"reference":"FORGED"}',NULL);EXCEPTION WHEN invalid_parameter_value THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'FORGED_REF';END IF;
 PERFORM set_config('qa.actor','admin',true);
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_council_action_auto(a,p,c,st,'proposed',NULL,'qa',d,NULL);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'ADMIN_PROPOSAL';END IF;
 v:=public.schoolnet_bulletin_v2_pilot_council_action_auto(a,p,c,st,'confirmed',rec,'qa',NULL,NULL);
 IF v->>'action'<>'confirmed' OR v->'decision' IS DISTINCT FROM 'null'::jsonb OR v->>'expected'<>rec::text THEN RAISE EXCEPTION 'CONFIRMATION_CHANGED';END IF;
END $qa$;
ROLLBACK;
SELECT 'B2.6-A SYNTHETIC AUTO REFERENCE WRAPPER QA PASS' AS verification;
