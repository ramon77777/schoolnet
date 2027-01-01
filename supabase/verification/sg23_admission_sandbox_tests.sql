-- Rollback-only isolated recipe. The fixture includes the production core definitions.
CREATE TEMP TABLE sg_results(label text);
CREATE FUNCTION pg_temp.sg_check(ok boolean,label text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN IF ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'SG FAIL: %',label; END IF; INSERT INTO pg_temp.sg_results VALUES(label); END $$;
DO $test$
DECLARE
 a uuid:='b2320000-0000-4000-8000-000000000001';
 p uuid:='b2320000-0000-4000-8000-000000000002';
 s1 uuid:='b2320000-0000-4000-8000-000000000003';
 s2 uuid:='b2320000-0000-4000-8000-000000000004';
 s3 uuid:='b2320000-0000-4000-8000-000000000005';
 o uuid:='b2320000-0000-4000-8000-000000000006';
 s4 uuid:='b2320000-0000-4000-8000-000000000007';
 r1 uuid:='b2320000-0000-4000-8000-000000000011';
 r2 uuid:='b2320000-0000-4000-8000-000000000012';
 r3 uuid:='b2320000-0000-4000-8000-000000000013';
 r4 uuid:='b2320000-0000-4000-8000-000000000014';
 y uuid; yn text; l bigint; g1 uuid; g2 uuid; lg uuid; school_class uuid; v jsonb; rv jsonb; eid uuid; legacy_eid uuid; beforehash text; expected text;
BEGIN
 SELECT id,name INTO STRICT y,yn FROM public.school_years WHERE is_current;
 SELECT id INTO STRICT l FROM public.levels WHERE name='6e';
 INSERT INTO auth.users(id,aud,role,email,email_confirmed_at,last_sign_in_at,created_at,updated_at)
 SELECT x.id,'authenticated','authenticated','sg23-'||x.suffix||'@example.invalid',now(),now(),now(),now()
 FROM (VALUES(a,'admin'),(p,'parent'),(s1,'student1'),(s2,'student2'),(s3,'student3'),(o,'school'),(s4,'student4')) x(id,suffix);
 INSERT INTO public.profiles(id,role,full_name)
 VALUES(a,'admin','SG23 Admin'),(p,'parent','SG23 Parent'),(s1,'student','SG23 Student One'),
 (s2,'student','SG23 Student Two'),(s3,'student','SG23 Student Three'),(o,'school_admin','SG23 School'),(s4,'student','SG23 Student Four');
 PERFORM set_config('request.jwt.claim.sub',a::text,true);
 INSERT INTO public.classes(level_id,name,school_year,school_year_id,learning_context)
 VALUES(l,'6e B',yn,y,'legacy_unclassified') RETURNING id INTO lg;
 SELECT id INTO school_class FROM public.classes WHERE learning_context='school' AND school_year_id=y LIMIT 1;
 IF school_class IS NULL THEN
   INSERT INTO public.classes(level_id,name,school_year,school_year_id,learning_context,school_id)
   SELECT l,'SG23 6e school',yn,y,'school',id FROM public.schoolnet_schools LIMIT 1 RETURNING id INTO school_class;
 END IF;
 IF school_class IS NULL THEN RAISE EXCEPTION 'No school fixture'; END IF;
 v:=public.admin_upsert_student_enrollment(s3,school_class,current_date,'new',null,null);
 legacy_eid:=(v->>'enrollment_id')::uuid;
 SELECT md5(to_jsonb(e)::text) INTO beforehash FROM public.student_enrollments e WHERE e.id=legacy_eid;
 INSERT INTO public.public_enrollment_requests(id,reference,student_full_name,student_gender,requested_level,guardian_full_name,guardian_relationship,guardian_phone,guardian_email,request_type,student_email,status)
 VALUES(r1,'SG23-TEST-1','SG23 Student One','male','6e','SG23 Parent','mother','+2250700000000','sg23-parent@example.invalid','student_enrollment','sg23-student1@example.invalid','new'),
 (r2,'SG23-TEST-2','SG23 Student Two','female','6e','SG23 Parent','mother','+2250700000000','sg23-parent@example.invalid','student_enrollment',null,'contacted'),
 (r3,'SG23-TEST-3','SG23 Student Three','male','6e','SG23 Parent','mother','+2250700000000','sg23-parent@example.invalid','student_enrollment','sg23-student3@example.invalid','new'),
 (r4,'SG23-TEST-4','SG23 Student Four','female','6e','SG23 Parent','mother','+2250700000000','sg23-parent@example.invalid','student_enrollment','sg23-student4@example.invalid','new');
 INSERT INTO public.schoolnet_student_no_email_requests(request_id,parent_id,student_auth_user_id,technical_email,family_phone_e164,student_code_hmac,status,verification_note,prepared_by,last_action_by,sent_at,activated_at)
 VALUES(r2,p,s2,'sg23-student2@example.invalid','+2250700000000',repeat('a',64),'enabled','SG23 isolated verified access',a,a,now(),now());
 PERFORM pg_temp.sg_check(NOT has_function_privilege('anon','public.admin_sg_admit(uuid,uuid,uuid,uuid,text,boolean,text)','EXECUTE'),'01 anonymous execute denied');
 PERFORM pg_temp.sg_check(NOT has_table_privilege('authenticated','schoolnet_private.sg_admission_intents','INSERT'),'02 authorization table private');
 PERFORM set_config('request.jwt.claim.sub',o::text,true);
 BEGIN PERFORM public.admin_sg_groups(); RAISE EXCEPTION 'unexpected allowed'; EXCEPTION WHEN insufficient_privilege THEN INSERT INTO pg_temp.sg_results VALUES('03 school admin RPC denied'); END;
 PERFORM set_config('request.jwt.claim.sub',a::text,true);
 BEGIN PERFORM public.admin_sg_create_group(l,0); RAISE EXCEPTION 'unexpected allowed'; EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT LIKE 'Capacité :%' THEN RAISE; END IF; INSERT INTO pg_temp.sg_results VALUES('04 invalid capacity rejected'); END;
 expected:=schoolnet_private.sg_next_name(y,l);
 v:=public.admin_sg_create_group(l,1);g1:=(v->>'id')::uuid;
 PERFORM pg_temp.sg_check(v->>'name'=expected AND (v->>'capacity')::int=1,'05 deterministic new name and capacity');
 v:=public.admin_sg_admission_preview(r1);
 PERFORM pg_temp.sg_check((v->>'ready')::bool AND (v->>'parent_id')::uuid=p AND (v->>'student_id')::uuid=s1 AND (v->'proposal'->>'id')::uuid=g1,'06 activated identity and available class');
 BEGIN PERFORM public.admin_sg_admit(r1,p,s2,g1,null,true,'SG23 identity confirmed'); RAISE EXCEPTION 'unexpected allowed'; EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT LIKE 'Les comptes choisis%' THEN RAISE; END IF; INSERT INTO pg_temp.sg_results VALUES('07 wrong identity rejected'); END;
 BEGIN PERFORM public.admin_upsert_student_enrollment(s1,g1,current_date,'new',null,null); RAISE EXCEPTION 'unexpected allowed'; EXCEPTION WHEN insufficient_privilege THEN INSERT INTO pg_temp.sg_results VALUES('08 generic enrollment bypass denied'); END;
 BEGIN INSERT INTO public.class_students(class_id,student_id) VALUES(g1,s1); RAISE EXCEPTION 'unexpected allowed'; EXCEPTION WHEN insufficient_privilege THEN INSERT INTO pg_temp.sg_results VALUES('09 direct roster bypass denied'); END;
 BEGIN PERFORM public.admin_sg_admit(r1,p,s1,school_class,null,true,'SG23 identity confirmed'); RAISE EXCEPTION 'unexpected allowed'; EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT LIKE 'Classe libre%' THEN RAISE; END IF; INSERT INTO pg_temp.sg_results VALUES('10 school class rejected'); END;
 rv:=public.admin_sg_admit(r1,p,s1,g1,null,true,'SG23 identity confirmed');
 eid:=(rv->>'enrollment_id')::uuid;
 PERFORM pg_temp.sg_check(rv->>'status'='processed' AND rv->>'enrollment_number' LIKE 'INS-%' AND EXISTS(SELECT 1 FROM public.student_enrollments WHERE id=eid AND class_id=g1 AND status='active'),'11 official enrollment numbered');
 PERFORM pg_temp.sg_check(EXISTS(SELECT 1 FROM public.parent_links WHERE parent_id=p AND student_id=s1) AND EXISTS(SELECT 1 FROM public.class_students WHERE class_id=g1 AND student_id=s1),'12 link and roster synchronized');
 PERFORM pg_temp.sg_check(EXISTS(SELECT 1 FROM public.student_enrollment_events WHERE enrollment_id=eid) AND EXISTS(SELECT 1 FROM public.public_enrollment_request_resolutions WHERE request_id=r1 AND enrollment_id=eid),'13 audited and finalized');
 rv:=public.admin_sg_admit(r1,p,s1,g1,null,true,'SG23 identity confirmed');
 PERFORM pg_temp.sg_check((rv->>'already_finalized')::bool AND (rv->>'enrollment_id')::uuid=eid,'14 exact retry idempotent');
 v:=public.admin_sg_admission_preview(r2); expected:=v->'proposal'->>'name';
 PERFORM pg_temp.sg_check((v->>'ready')::bool AND v->>'access_mode'='no_email' AND (v->>'student_id')::uuid=s2 AND v->'proposal'->>'id' IS NULL AND expected<>'6e B','15 activated no-email and next class suggestion skips historical');
 BEGIN PERFORM public.admin_sg_admit(r2,p,s2,g1,null,true,'SG23 identity confirmed'); RAISE EXCEPTION 'unexpected allowed'; EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT LIKE 'Classe complète%' THEN RAISE; END IF; INSERT INTO pg_temp.sg_results VALUES('16 full class denied'); END;
 PERFORM pg_temp.sg_check(NOT EXISTS(SELECT 1 FROM public.student_enrollments WHERE student_id=s2) AND (SELECT status='contacted' FROM public.public_enrollment_requests WHERE id=r2),'17 failed admission atomic');
 BEGIN PERFORM public.admin_sg_admit(r2,p,s2,null,'wrong name',true,'SG23 identity confirmed'); RAISE EXCEPTION 'unexpected allowed'; EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT LIKE 'La proposition a changé%' THEN RAISE; END IF; INSERT INTO pg_temp.sg_results VALUES('18 stale proposal denied'); END;
 rv:=public.admin_sg_admit(r2,p,s2,null,expected,true,'SG23 identity confirmed');
 g2:=(rv->>'class_id')::uuid;
 PERFORM pg_temp.sg_check((SELECT c.max_students=15 AND c.learning_context='free_group' AND c.school_id IS NULL FROM public.classes c WHERE c.id=g2) AND rv->>'status'='processed','19 next class auto-created only on confirmation, 15 places');
 PERFORM public.admin_sg_set_capacity(g2,20);
 PERFORM pg_temp.sg_check((SELECT max_students=20 FROM public.classes WHERE id=g2),'20 capacity editable');
 BEGIN PERFORM public.admin_sg_set_capacity(g1,0); RAISE EXCEPTION 'unexpected allowed'; EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT LIKE 'Capacité :%' THEN RAISE; END IF; INSERT INTO pg_temp.sg_results VALUES('21 invalid reduction denied'); END;
 v:=public.admin_sg_admission_preview(r3);
 PERFORM pg_temp.sg_check(NOT (v->>'ready')::bool AND v->>'reason' LIKE 'Un dossier ou une affectation%','22 existing school enrollment blocked');
 BEGIN UPDATE public.student_enrollments SET class_id=g2 WHERE id=legacy_eid; RAISE EXCEPTION 'unexpected allowed'; EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT LIKE 'Aucun transfert%' THEN RAISE; END IF; INSERT INTO pg_temp.sg_results VALUES('23 existing enrollment transfer blocked'); END;
 PERFORM pg_temp.sg_check((SELECT md5(to_jsonb(e)::text)=beforehash FROM public.student_enrollments e WHERE e.id=legacy_eid),'24 school enrollment unchanged');
 BEGIN DELETE FROM public.class_students WHERE class_id=g1 AND student_id=s1; RAISE EXCEPTION 'unexpected allowed'; EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT LIKE 'Retirez d’abord%' THEN RAISE; END IF; INSERT INTO pg_temp.sg_results VALUES('25 active roster deletion blocked'); END;
 PERFORM pg_temp.sg_check(NOT EXISTS(SELECT 1 FROM schoolnet_private.sg_admission_intents),'26 transaction authorizations cleaned');
 PERFORM pg_temp.sg_check((SELECT jsonb_array_length(public.admin_sg_groups()->'groups'))=2,'27 catalog groups separated');
 PERFORM public.admin_sg_admit(r4,p,s4,g2,null,true,'SG23 identity confirmed');
 BEGIN PERFORM public.admin_sg_set_capacity(g2,1); RAISE EXCEPTION 'unexpected allowed'; EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT LIKE 'Capacité inférieure%' THEN RAISE; END IF; INSERT INTO pg_temp.sg_results VALUES('30 occupied capacity cannot be reduced'); END;
 PERFORM pg_temp.sg_check((SELECT max_students=20 FROM public.classes WHERE id=g2),'31 rejected reduction leaves capacity unchanged');
 PERFORM set_config('request.jwt.claim.sub',p::text,true);
 BEGIN PERFORM public.admin_sg_admission_preview(r1); RAISE EXCEPTION 'unexpected allowed'; EXCEPTION WHEN insufficient_privilege THEN INSERT INTO pg_temp.sg_results VALUES('28 family preview denied'); END;
 PERFORM set_config('request.jwt.claim.sub',s1::text,true);
 BEGIN PERFORM public.admin_sg_create_group(l,15); RAISE EXCEPTION 'unexpected allowed'; EXCEPTION WHEN insufficient_privilege THEN INSERT INTO pg_temp.sg_results VALUES('29 learner write denied'); END;
END $test$;
GRANT INSERT,SELECT ON sg_results TO authenticated;
SET LOCAL ROLE authenticated;
DO $rls$
BEGIN
 PERFORM set_config('request.jwt.claim.sub','b2320000-0000-4000-8000-000000000003',true);
 PERFORM pg_temp.sg_check((SELECT count(*) FROM public.classes WHERE learning_context='free_group')=1,'32 learner reads only own class');
 PERFORM set_config('request.jwt.claim.sub','b2320000-0000-4000-8000-000000000002',true);
 PERFORM pg_temp.sg_check((SELECT count(*) FROM public.classes WHERE learning_context='free_group')=2,'33 parent reads only linked classes');
 PERFORM set_config('request.jwt.claim.sub','b2320000-0000-4000-8000-000000000006',true);
 PERFORM pg_temp.sg_check((SELECT count(*) FROM public.classes WHERE learning_context='free_group')=0,'34 school admin cannot read free groups');
END $rls$;
RESET ROLE;
SELECT count(*) AS passed, array_agg(label ORDER BY label) AS checks FROM pg_temp.sg_results;
