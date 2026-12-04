-- ROLLBACK ONLY, exact existing fictitious student.
DO $qa$
DECLARE a uuid:='815e981c-b28a-4007-8f1a-7c5d53b7923e';c uuid:='87c9efab-0a3d-4926-b713-cea0e35c0e32';y uuid:='9583e1c8-528e-42f8-ac43-197da5a988d0';p uuid:='1908827c-7349-442c-9ff8-8ff33835636e';st uuid:='3610b265-040c-48b8-8a52-15da7d2185be';t uuid:='d93e36b4-c161-4855-a825-8978ecd7b744';u uuid:='616cd60a-5d06-4451-8e85-9fcc583f2774';
 math uuid:='4fd42dc1-7cfd-4a80-b20c-4b673a2dcf7d'; fr uuid:='b1b1bf50-7a05-4d24-b0f6-296d603703f8';r jsonb;cid uuid;d uuid;denied boolean;
 parent_user uuid; old uuid; first_snapshot uuid; first_digest text;
BEGIN
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_cases) OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_grants) THEN RAISE EXCEPTION 'QA_NOT_FRESH';END IF;
 SELECT id INTO STRICT parent_user FROM public.profiles WHERE role::text='parent' LIMIT 1;
 IF has_table_privilege('authenticated','schoolnet_private.school_bulletin_v2_snapshots','SELECT')
 OR has_function_privilege('anon','public.schoolnet_bulletin_v2_pilot_principal_submit(uuid,uuid,uuid,uuid,text)','EXECUTE')
 OR to_regclass('schoolnet_private.school_bulletin_v2_publications') IS NOT NULL THEN RAISE EXCEPTION 'QA_GRANTS';END IF;
 PERFORM set_config('request.jwt.claim.sub',u::text,true); EXECUTE 'SET LOCAL ROLE authenticated';
 r:=public.schoolnet_bulletin_v2_pilot_pedagogical_case(a,p,c,st);
 IF r->'canDecide'<>'false'::jsonb OR r->'case'<>'null'::jsonb THEN RAISE EXCEPTION 'QA_INITIAL';END IF;
 r:=public.schoolnet_bulletin_v2_pilot_activate(a,p,c,st);d:=(r->>'mandateId')::uuid;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_activate(a,p,c,st);EXCEPTION WHEN SQLSTATE 'PT409' THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_REPEAT_ACTIVATION';END IF;
 PERFORM set_config('request.jwt.claim.sub',t::text,true);
 r:=public.schoolnet_bulletin_v2_pilot_pedagogical_case(a,p,c,st);
 IF r->'canSubmit'<>'true'::jsonb OR r->'canDecide'<>'false'::jsonb THEN RAISE EXCEPTION 'QA_TEACHER_SCOPE';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_principal_submit(a,p,c,st,'g6a-incomplete');EXCEPTION WHEN insufficient_privilege THEN denied:=SQLERRM='S4G4B_APPRECIATIONS_REQUIRED';END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_INCOMPLETE';END IF;
 r:=public.schoolnet_bulletin_save_draft(a,p,c,st,math,NULL,'QA rollback math');old:=(r->>'id')::uuid;
 PERFORM public.schoolnet_bulletin_save_draft(a,p,c,st,NULL,NULL,'QA rollback general');
 r:=public.schoolnet_bulletin_v2_pilot_principal_submit(a,p,c,st,'g6a-submit-0001');cid:=(r->>'caseId')::uuid;
 IF r->>'state'<>'submitted' OR r->>'version'<>'2' THEN RAISE EXCEPTION 'QA_SUBMIT';END IF;
 r:=public.schoolnet_bulletin_v2_pilot_principal_submit(a,p,c,st,'g6a-submit-0001');
 IF r->'replayed'<>'true'::jsonb THEN RAISE EXCEPTION 'QA_REPLAY';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_pedagogical_decide(cid,'approval_granted',2,'g6a-self-approval',NULL);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_SELF_APPROVAL';END IF;
 EXECUTE 'RESET ROLE';
 SELECT snapshot_id INTO STRICT first_snapshot FROM schoolnet_private.school_bulletin_v2_cases WHERE id=cid;
 SELECT source_digest INTO STRICT first_digest FROM schoolnet_private.school_bulletin_v2_snapshots WHERE id=first_snapshot;
 PERFORM set_config('request.jwt.claim.sub',u::text,true); EXECUTE 'SET LOCAL ROLE authenticated';
 r:=public.schoolnet_bulletin_v2_pilot_pedagogical_case(a,p,c,st);
 IF r->'canDecide'<>'true'::jsonb OR r->'case'->'snapshot'->>'averageOn20' IS DISTINCT FROM '20.00' AND (r->'case'->'snapshot'->>'averageOn20')::numeric IS DISTINCT FROM 20::numeric THEN RAISE EXCEPTION 'QA_ADMIN_READ';END IF;
 r:=public.schoolnet_bulletin_v2_pilot_pedagogical_decide(cid,'correction_requested',2,'g6a-correct-0001','QA rollback correction');
 IF r->>'version'<>'3' THEN RAISE EXCEPTION 'QA_CORRECTION';END IF;
 PERFORM set_config('request.jwt.claim.sub',t::text,true);
 PERFORM public.schoolnet_bulletin_save_draft(a,p,c,st,math,old,'QA rollback math revised');
 r:=public.schoolnet_bulletin_v2_pilot_principal_resubmit(cid,3,'g6a-resubmit-0001');
 IF r->>'version'<>'5' OR r->>'caseId'<>cid::text THEN RAISE EXCEPTION 'QA_REVISION';END IF;
 PERFORM set_config('request.jwt.claim.sub',u::text,true);
 r:=public.schoolnet_bulletin_v2_pilot_pedagogical_decide(cid,'approval_granted',5,'g6a-approve-0001',NULL);
 IF r->>'state'<>'approved' OR r->>'version'<>'6' THEN RAISE EXCEPTION 'QA_APPROVAL';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_pedagogical_decide(cid,'publication_authorized',6,'g6a-no-publication',NULL);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_PUBLICATION';END IF;
 PERFORM set_config('request.jwt.claim.sub',parent_user::text,true);
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_pedagogical_case(a,p,c,st);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_FAMILY';END IF;
 PERFORM set_config('request.jwt.claim.sub',u::text,true);
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_pedagogical_case(a,'d8eb5e25-7fa8-4ab3-a76d-90409963c6fa',c,st);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_OUTSIDE_PERIOD';END IF;
 EXECUTE 'RESET ROLE';
 IF (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_snapshots)<>2 OR (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=cid)<>6
 OR (SELECT source_digest FROM schoolnet_private.school_bulletin_v2_snapshots WHERE id=first_snapshot)<>first_digest THEN RAISE EXCEPTION 'QA_HISTORY';END IF;
 UPDATE schoolnet_private.school_class_principal_mandates SET revoked_at=now(),revoked_by=u,revoke_reason='QA rollback revocation' WHERE id=d;
 PERFORM set_config('request.jwt.claim.sub',t::text,true);EXECUTE 'SET LOCAL ROLE authenticated';
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_pilot_pedagogical_case(a,p,c,st);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_REVOKED';END IF;
 EXECUTE 'RESET ROLE';
END $qa$;
SELECT 'PASS' AS pilot_activation,'PASS' AS submission_revision_approval,'PASS' AS scope_and_immutability,'PASS' AS no_publication;
ROLLBACK;
