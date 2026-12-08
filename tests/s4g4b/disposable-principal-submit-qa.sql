-- Fictitious fixture only; setup runner encloses all DDL and data in ROLLBACK.
DO $qa$
DECLARE a uuid:='00000000-0000-4000-8000-000000000010'; b uuid:='00000000-0000-4000-8000-000000000011';
 c uuid:='00000000-0000-4000-8000-000000000030'; per uuid:='00000000-0000-4000-8000-000000000040'; yr uuid:='00000000-0000-4000-8000-000000000020';
 math uuid:='00000000-0000-4000-8000-000000000050'; fr uuid:='00000000-0000-4000-8000-000000000051';
 t uuid; other_teacher uuid; u uuid; approver uuid; st uuid; incomplete uuid; parent_user uuid; d uuid; m uuid; ma timestamptz; assigns jsonb; r jsonb; cid uuid; old_comment uuid; snapshot jsonb; denied boolean;
BEGIN
 SELECT id INTO STRICT t FROM public.profiles WHERE full_name='Enseignant A fictif';
 SELECT id INTO STRICT other_teacher FROM public.profiles WHERE full_name='Enseignant B fictif';
 SELECT id INTO STRICT u FROM public.profiles WHERE full_name='Admin A fictif';
 -- Approver fixture profile is installed temporarily here from a different existing school-admin account,
 -- with a distinct A membership; all changes roll back before original seed.
 SELECT id INTO STRICT approver FROM public.profiles WHERE full_name='Admin B fictif';
 SELECT id INTO STRICT st FROM public.profiles WHERE full_name='Élève fictif A1';
 SELECT id INTO STRICT incomplete FROM public.profiles WHERE full_name='Élève fictif A2';
 SELECT id INTO STRICT parent_user FROM public.profiles WHERE full_name='Parent fictif';
 INSERT INTO public.schoolnet_school_memberships(school_id,user_id,member_role,status) VALUES(a,approver,'school_admin','active');
 INSERT INTO schoolnet_private.school_bulletin_v2_policy_versions(school_id,school_year_id,class_id,period_id,revision,required_fields,status,approved_at)
 VALUES(a,yr,c,per,'fictitious-pedagogical-v1','["subject_appreciations","general_appreciation"]','approved',now());
 INSERT INTO schoolnet_private.school_bulletin_v2_grants(school_id,user_id,capability,valid_from,valid_until,mandate_verified)
 VALUES(a,t,'submit',now()-interval '1 day',now()+interval '1 day',true),
 (a,u,'submit',now()-interval '1 day',now()+interval '1 day',true),
 (a,approver,'decide',now()-interval '1 day',now()+interval '1 day',true);
 IF has_function_privilege('anon','public.schoolnet_bulletin_v2_prototype_principal_submit(uuid,uuid,uuid,uuid,text)','EXECUTE') THEN RAISE EXCEPTION 'QA_ANON'; END IF;
 PERFORM set_config('request.jwt.claim.sub',t::text,true); EXECUTE 'SET LOCAL ROLE authenticated';
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_prototype_principal_submit(a,per,c,st,'qa-no-mandate');EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_MANDATE_REQUIRED';END IF;
 EXECUTE 'RESET ROLE';
 -- Fixture-owner nomination. Never invoke or bypass hosted origin controls.
 SELECT id,assigned_at INTO STRICT m,ma FROM public.schoolnet_school_memberships WHERE school_id=a AND user_id=t;
 SELECT jsonb_object_agg(id::text,to_jsonb(assigned_at)) INTO assigns FROM public.schoolnet_school_teacher_subject_assignments WHERE school_id=a AND class_id=c AND teacher_id=t AND status='active';
 INSERT INTO schoolnet_private.school_class_principal_mandates(school_id,class_id,school_year_id,teacher_id,membership_id,membership_assigned_at,assignment_snapshot,granted_by,grant_reason)
 VALUES(a,c,yr,t,m,ma,assigns,u,'Fictitious isolated CI nomination') RETURNING id INTO d;
 IF NOT schoolnet_private.s4g1_principal_effective(d) THEN RAISE EXCEPTION 'QA_MANDATE_FIXTURE'; END IF;
 UPDATE schoolnet_private.school_bulletin_v2_grants SET revoked_at=now() WHERE school_id=a AND user_id=t AND capability='submit';
 EXECUTE 'SET LOCAL ROLE authenticated';
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_prototype_principal_submit(a,per,c,st,'qa-no-submit-grant');EXCEPTION WHEN insufficient_privilege THEN denied:=SQLERRM='S4G4B_SUBMIT_GRANT_REQUIRED';END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_SUBMIT_GRANT';END IF;
 EXECUTE 'RESET ROLE';
 UPDATE schoolnet_private.school_bulletin_v2_grants SET revoked_at=NULL WHERE school_id=a AND user_id=t AND capability='submit';
 EXECUTE 'SET LOCAL ROLE authenticated';
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_prototype_principal_submit(a,per,c,st,'qa-missing-comments');EXCEPTION WHEN insufficient_privilege THEN denied:=SQLERRM='S4G4B_APPRECIATIONS_REQUIRED';END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_REQUIRE_COMMENTS';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_prototype_principal_submit(a,per,c,incomplete,'qa-incomplete');EXCEPTION WHEN insufficient_privilege THEN denied:=SQLERRM='S4G4B_INCOMPLETE_RESULTS';END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_REQUIRE_COMPLETE';END IF;
 r:=public.schoolnet_bulletin_save_draft(a,per,c,st,math,NULL,'Fictitious math appreciation');
 old_comment:=(r->>'id')::uuid;
 PERFORM public.schoolnet_bulletin_save_draft(a,per,c,st,fr,NULL,'Fictitious French appreciation');
 PERFORM public.schoolnet_bulletin_save_draft(a,per,c,st,NULL,NULL,'Fictitious principal synthesis');
 PERFORM set_config('request.jwt.claim.sub',u::text,true);
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_prototype_principal_submit(a,per,c,st,'qa-admin-denied');EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_ADMIN_SUBMIT';END IF;
 -- The previous admin workflow must not bypass the new required-field policy.
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_prototype_open_case(a,per,c,st,'qa-old-open');EXCEPTION WHEN insufficient_privilege THEN denied:=SQLERRM='S4D3K_MENTIONS_NOT_YET_IMPLEMENTED';END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_OLD_OPEN_BYPASS';END IF;
 PERFORM set_config('request.jwt.claim.sub',other_teacher::text,true);
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_prototype_principal_submit(a,per,c,st,'qa-foreign-teacher');EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_FOREIGN_TEACHER';END IF;
 PERFORM set_config('request.jwt.claim.sub',parent_user::text,true);
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_prototype_principal_submit(a,per,c,st,'qa-parent-denied');EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_PARENT';END IF;
 PERFORM set_config('request.jwt.claim.sub',t::text,true);
 r:=public.schoolnet_bulletin_v2_prototype_principal_submit(a,per,c,st,'qa-submit-complete');
 cid:=(r->>'caseId')::uuid;
 IF r->>'state'<>'submitted' OR (r->>'version')::int<>2 OR r->'replayed'<>'false'::jsonb THEN RAISE EXCEPTION 'QA_SUBMIT';END IF;
 r:=public.schoolnet_bulletin_v2_prototype_principal_submit(a,per,c,st,'qa-submit-complete');
 IF r->>'caseId'<>cid::text OR r->'replayed'<>'true'::jsonb THEN RAISE EXCEPTION 'QA_REPLAY';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_prototype_principal_submit(a,per,c,st,'qa-different-submit-key');EXCEPTION WHEN unique_violation THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_DUPLICATE_CASE';END IF;
 PERFORM public.schoolnet_bulletin_save_draft(a,per,c,st,math,old_comment,'Fictitious correction after freeze');
 PERFORM set_config('request.jwt.claim.sub',approver::text,true);
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_prototype_transition(cid,'approval_granted',2,'qa-no-approval');EXCEPTION WHEN insufficient_privilege THEN denied:=SQLERRM='S4D3K_POLICY_OR_SNAPSHOT_REVOKED';END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_APPROVAL_MUST_REMAIN_DISABLED';END IF;
 EXECUTE 'RESET ROLE';
 SELECT s.source_projection INTO STRICT snapshot FROM schoolnet_private.school_bulletin_v2_snapshots s JOIN schoolnet_private.school_bulletin_v2_cases c0 ON c0.snapshot_id=s.id WHERE c0.id=cid;
 IF jsonb_array_length(snapshot->'comments')<>3 OR snapshot->>'principalMandateId'<>d::text
 OR snapshot?'canEditGeneral' OR NOT EXISTS(SELECT 1 FROM jsonb_array_elements(snapshot->'comments') x WHERE x->>'id'=old_comment::text AND x->>'body'='Fictitious math appreciation')
 OR (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_snapshots)<>1
 OR (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=cid)<>2
 OR (SELECT array_agg(action ORDER BY created_at,id) FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=cid) IS DISTINCT FROM ARRAY['case_opened','review_submitted']::text[]
 OR (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_publications)<>0
 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_snapshots s JOIN schoolnet_private.school_bulletin_v2_cases c0 ON c0.snapshot_id=s.id WHERE c0.id=cid AND s.source_digest=encode(sha256(convert_to(s.source_projection::text,'UTF8')),'hex'))
 THEN RAISE EXCEPTION 'QA_SNAPSHOT_INTEGRITY';END IF;
 denied:=false;BEGIN UPDATE schoolnet_private.school_bulletin_v2_snapshots SET source_projection='{}'::jsonb;EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_IMMUTABILITY';END IF;
 UPDATE schoolnet_private.school_class_principal_mandates SET revoked_at=now(),revoked_by=u,revoke_reason='Fictitious QA revoke' WHERE id=d;
 PERFORM set_config('request.jwt.claim.sub',t::text,true); EXECUTE 'SET LOCAL ROLE authenticated';
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_prototype_principal_submit(a,per,c,st,'qa-submit-complete');EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_REVOKED_REPLAY';END IF;
 EXECUTE 'RESET ROLE';
END $qa$;
SELECT 'S4G4B_PASS' AS verdict;
