-- Reuse the EXT-B seed; caller owns the transaction.
\ir seed_scoped_annual_decisions_v9.sql
INSERT INTO public.classes(id,level_id,name,school_year,school_year_id,learning_context,school_id,max_students)
 VALUES('a1000000-0000-4000-8000-000000000005',6,'6e B bis','2026-2027','20262026-2026-4026-8026-202620262026','school','88888888-8888-4888-8888-888888888888',NULL);
DO $$
DECLARE sy uuid:='20252025-2025-4025-8025-202520252025'; ty uuid:='20262026-2026-4026-8026-202620262026';
 a uuid:='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'; le uuid:=current_setting('fixture.legacy_en')::uuid;
 ea uuid:='b1000000-0000-4000-8000-000000000001'; eb uuid:='b1000000-0000-4000-8000-000000000002';
 ef uuid:='b1000000-0000-4000-8000-000000000003'; ef2 uuid:='b1000000-0000-4000-8000-000000000004';
BEGIN
 PERFORM set_config('request.jwt.claim.sub',a::text,true);
 BEGIN PERFORM schoolnet_private.annual_execution_plan_v9(sy,ty); RAISE EXCEPTION 'Plan incomplet accepté'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 PERFORM set_config('request.jwt.claim.sub','a0010000-0000-4000-8000-000000000001',true);
 PERFORM schoolnet_private.annual_rollover_action_v9(ea,ty,'propose',0,'re_enroll','a1000000-0000-4000-8000-000000000002');
 PERFORM schoolnet_private.annual_rollover_action_v9(ea,ty,'approve',1);
 PERFORM set_config('request.jwt.claim.sub','a0010000-0000-4000-8000-000000000002',true);
 PERFORM schoolnet_private.annual_rollover_action_v9(eb,ty,'propose',0,'repeat','a1000000-0000-4000-8000-000000000005');
 PERFORM schoolnet_private.annual_rollover_action_v9(eb,ty,'approve',1);
 PERFORM set_config('request.jwt.claim.sub',a::text,true);
 PERFORM schoolnet_private.annual_rollover_action_v9(le,ty,'propose',0,'repeat','c0260000-0000-4000-8000-000000000026');
 PERFORM schoolnet_private.annual_rollover_action_v9(le,ty,'approve',1);
 PERFORM schoolnet_private.annual_rollover_action_v9(ef,ty,'propose',0,'re_enroll','a2000000-0000-4000-8000-000000000002');
 PERFORM schoolnet_private.annual_rollover_action_v9(ef2,ty,'propose',0,'leave');
 PERFORM set_config('request.jwt.claim.sub','a0020000-0000-4000-8000-000000000001',true);
 PERFORM schoolnet_private.annual_rollover_action_v9(ef,ty,'confirm',1);
 PERFORM set_config('request.jwt.claim.sub','a0020000-0000-4000-8000-000000000002',true);
 PERFORM schoolnet_private.annual_rollover_action_v9(ef2,ty,'confirm',1);
 PERFORM set_config('request.jwt.claim.sub',a::text,true);
 PERFORM schoolnet_private.annual_rollover_action_v9(ef,ty,'verify',2,NULL,NULL,'Vérification familiale fictive');
 PERFORM schoolnet_private.annual_rollover_action_v9(ef2,ty,'verify',2,NULL,NULL,'Vérification familiale fictive');
END $$;
