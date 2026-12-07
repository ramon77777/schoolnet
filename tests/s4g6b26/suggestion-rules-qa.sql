BEGIN;
DO $acl$ BEGIN
 IF has_table_privilege('authenticated','schoolnet_private.school_bulletin_v2_suggestion_versions','SELECT') OR has_table_privilege('service_role','schoolnet_private.school_bulletin_v2_suggestion_versions','INSERT') OR has_function_privilege('anon','public.schoolnet_bulletin_v2_pilot_suggestion_rules(uuid,uuid,uuid,uuid,text,integer,jsonb)','EXECUTE') OR has_function_privilege('service_role','public.schoolnet_bulletin_v2_pilot_suggestion_rules(uuid,uuid,uuid,uuid,text,integer,jsonb)','EXECUTE') OR NOT (SELECT relrowsecurity FROM pg_class WHERE oid='schoolnet_private.school_bulletin_v2_suggestion_versions'::regclass) THEN RAISE EXCEPTION 'SUGGESTION_ACL';END IF;
END $acl$;
SET LOCAL ROLE authenticated;
DO $qa$
DECLARE s uuid:='00000000-0000-4000-8000-000000000001';p uuid:='00000000-0000-4000-8000-000000000002';c uuid:='00000000-0000-4000-8000-000000000003';st uuid:='00000000-0000-4000-8000-000000000004';a uuid:='00000000-0000-4000-8000-000000000010';t uuid:='00000000-0000-4000-8000-000000000011';sa uuid:='00000000-0000-4000-8000-000000000020';ts uuid:='00000000-0000-4000-8000-000000000021';expired uuid:='00000000-0000-4000-8000-000000000022';claims jsonb;policy jsonb;changed jsonb;result jsonb;denied boolean;
BEGIN
 policy:='{"bands":[{"min":0,"text":"A"},{"min":8,"text":"B"},{"min":10,"text":"C"},{"min":12,"text":"D"},{"min":14,"text":"E"},{"min":16,"text":"F"}],"distinctions":{"enabled":false,"honorRoll":12,"encouragement":14,"congratulations":16}}'::jsonb;
 claims:=jsonb_build_object('sub',a,'role','authenticated','session_id',sa,'exp',floor(extract(epoch FROM now()+interval '15 minutes'))::bigint);
 PERFORM set_config('qa.actor',a::text,true);PERFORM set_config('qa.role','school_admin',true);PERFORM set_config('qa.grant','yes',true);PERFORM set_config('qa.claims',claims::text,true);
 result:=public.schoolnet_bulletin_v2_pilot_suggestion_rules(s,p,c,st,'read',NULL,NULL);
 IF result->>'version'<>'0' OR result->'policy' IS DISTINCT FROM 'null'::jsonb OR result->'canEdit' IS DISTINCT FROM 'true'::jsonb THEN RAISE EXCEPTION 'EMPTY_VERSION';END IF;
 result:=public.schoolnet_bulletin_v2_pilot_suggestion_rules(s,p,c,st,'save',0,policy);
 IF result->>'version'<>'1' OR result->'policy' IS DISTINCT FROM policy THEN RAISE EXCEPTION 'SAVE_VERSION';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_suggestion_rules(s,p,c,st,'save',0,policy);EXCEPTION WHEN SQLSTATE 'PT409' THEN denied:=true;END;IF NOT denied THEN RAISE EXCEPTION 'STALE_SAVE';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_suggestion_rules(s,p,c,st,'save',1,policy);EXCEPTION WHEN SQLSTATE 'PT422' THEN denied:=true;END;IF NOT denied THEN RAISE EXCEPTION 'NOOP_SAVE';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_suggestion_rules(s,p,c,st,'save',1,jsonb_set(policy,'{bands,2,min}','8'));EXCEPTION WHEN invalid_parameter_value THEN denied:=true;END;IF NOT denied THEN RAISE EXCEPTION 'DUPLICATE_THRESHOLD';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_suggestion_rules(s,p,c,st,'save',1,policy||'{"sanctions":"warning"}');EXCEPTION WHEN invalid_parameter_value THEN denied:=true;END;IF NOT denied THEN RAISE EXCEPTION 'SANCTION_CONFIG';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_suggestion_rules(s,p,c,st,'save',1,NULL);EXCEPTION WHEN invalid_parameter_value THEN denied:=true;END;IF NOT denied THEN RAISE EXCEPTION 'NULL_POLICY';END IF;
 changed:=jsonb_set(jsonb_set(policy,'{distinctions,enabled}','true'),'{bands,5,text}','"Modèle personnalisé"');
 result:=public.schoolnet_bulletin_v2_pilot_suggestion_rules(s,p,c,st,'save',1,changed);
 IF result->>'version'<>'2' OR result->'policy' IS DISTINCT FROM changed THEN RAISE EXCEPTION 'SECOND_VERSION';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_suggestion_rules(s,p,c,sa,'read',NULL,NULL);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;IF NOT denied THEN RAISE EXCEPTION 'WRONG_SCOPE';END IF;
 PERFORM set_config('qa.claims',jsonb_set(claims,'{session_id}',to_jsonb(expired))::text,true);
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_suggestion_rules(s,p,c,st,'read',NULL,NULL);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;IF NOT denied THEN RAISE EXCEPTION 'EXPIRED_SESSION';END IF;
 PERFORM set_config('qa.actor',t::text,true);PERFORM set_config('qa.role','teacher',true);PERFORM set_config('qa.claims',(claims||jsonb_build_object('sub',t,'session_id',ts))::text,true);
 result:=public.schoolnet_bulletin_v2_pilot_suggestion_rules(s,p,c,st,'read',NULL,NULL);
 IF result->>'version'<>'2' OR result->'canEdit' IS DISTINCT FROM 'false'::jsonb OR result->'policy' IS DISTINCT FROM changed THEN RAISE EXCEPTION 'TEACHER_READ';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_suggestion_rules(s,p,c,st,'save',2,policy);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;IF NOT denied THEN RAISE EXCEPTION 'TEACHER_WRITE';END IF;
 PERFORM set_config('qa.grant','no',true);
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_suggestion_rules(s,p,c,st,'read',NULL,NULL);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;IF NOT denied THEN RAISE EXCEPTION 'REVOKED_GRANT';END IF;
END $qa$;
RESET ROLE;
DO $history$ DECLARE denied boolean:=false; BEGIN
 IF (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_suggestion_versions)<>2 OR (SELECT policy->'distinctions'->>'enabled' FROM schoolnet_private.school_bulletin_v2_suggestion_versions WHERE version=1)<>'false' THEN RAISE EXCEPTION 'VERSION_HISTORY';END IF;
 BEGIN UPDATE schoolnet_private.school_bulletin_v2_suggestion_versions SET policy='{}' WHERE version=1;EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;IF NOT denied THEN RAISE EXCEPTION 'MUTABLE_HISTORY';END IF;
END $history$;
ROLLBACK;
SELECT 'B2.6-D SUGGESTION RULES QA PASS' AS verification;
