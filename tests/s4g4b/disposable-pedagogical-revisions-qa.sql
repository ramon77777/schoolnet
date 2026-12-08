
-- Run following B1 QA in the same disposable transaction; B1 intentionally
-- left one submitted snapshot, changed appreciation, revoked principal.
DO $qa$
DECLARE a uuid:='00000000-0000-4000-8000-000000000010'; c uuid:='00000000-0000-4000-8000-000000000030';
 per uuid:='00000000-0000-4000-8000-000000000040';yr uuid:='00000000-0000-4000-8000-000000000020';
 math uuid:='00000000-0000-4000-8000-000000000050'; t uuid; u uuid; dec uuid; st uuid; parent_user uuid;
 cid uuid; m uuid; ma timestamptz; assigns jsonb; mandate uuid; original uuid; rev2 uuid; r jsonb; denied boolean; old_digest text; old_evidence text;
BEGIN
 SELECT id INTO STRICT t FROM public.profiles WHERE full_name='Enseignant A fictif';
 SELECT id INTO STRICT u FROM public.profiles WHERE full_name='Admin A fictif';
 SELECT id INTO STRICT dec FROM public.profiles WHERE full_name='Admin B fictif';
 SELECT id INTO STRICT st FROM public.profiles WHERE full_name='Élève fictif A1';
 SELECT id INTO STRICT parent_user FROM public.profiles WHERE full_name='Parent fictif';
 SELECT id,snapshot_id INTO STRICT cid,original FROM schoolnet_private.school_bulletin_v2_cases WHERE school_id=a AND student_id=st;
 SELECT source_digest,source_projection->>'sourceEvidenceDigest' INTO STRICT old_digest,old_evidence FROM schoolnet_private.school_bulletin_v2_snapshots WHERE id=original;
 IF old_evidence IS NULL OR old_evidence !~ '^[0-9a-f]{64}$' THEN RAISE EXCEPTION 'QA_EVIDENCE'; END IF;
 PERFORM set_config('request.jwt.claim.sub',dec::text,true); EXECUTE 'SET LOCAL ROLE authenticated';
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_prototype_pedagogical_decide(cid,'approval_granted',2,'qa-revoked-principal',NULL);EXCEPTION WHEN insufficient_privilege THEN denied:=SQLERRM='S4G4B2_REQUESTER_REVOKED';END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_REVOKED_PRINCIPAL_APPROVAL';END IF;
 PERFORM set_config('request.jwt.claim.sub',u::text,true);
 r:=public.schoolnet_bulletin_v2_prototype_pedagogical_case(a,per,c,st);
 IF r->'canDecide'<>'false'::jsonb OR r->'canSubmit'<>'false'::jsonb OR r->'case'->>'state'<>'submitted' THEN RAISE EXCEPTION 'QA_ADMIN_READ_ONLY';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_prototype_pedagogical_decide(cid,'correction_requested',2,'qa-admin-no-grant','Fictitious correction');EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_ADMIN_NO_GRANT';END IF;
 PERFORM set_config('request.jwt.claim.sub',parent_user::text,true);
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_prototype_pedagogical_case(a,per,c,st);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_FAMILY_READ';END IF;
 PERFORM set_config('request.jwt.claim.sub',dec::text,true);
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_prototype_pedagogical_decide(cid,'correction_requested',2,'qa-no-reason',NULL);EXCEPTION WHEN invalid_parameter_value THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_REASON';END IF;
 r:=public.schoolnet_bulletin_v2_prototype_pedagogical_decide(cid,'correction_requested',2,'qa-correction-one','Corriger la synthèse fictive');
 IF r->>'state'<>'correction_requested' OR r->>'version'<>'3' THEN RAISE EXCEPTION 'QA_CORRECTION';END IF;
 r:=public.schoolnet_bulletin_v2_prototype_pedagogical_decide(cid,'correction_requested',2,'qa-correction-one','Corriger la synthèse fictive');
 IF r->'replayed'<>'true'::jsonb THEN RAISE EXCEPTION 'QA_DECIDE_REPLAY';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_prototype_pedagogical_decide(cid,'correction_requested',2,'qa-correction-one','Motif différent');EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_REASON_REPLAY';END IF;
 EXECUTE 'RESET ROLE';
 -- Nominate a new effective test mandate (do not resurrect revoked authority).
 SELECT id,assigned_at INTO STRICT m,ma FROM public.schoolnet_school_memberships WHERE school_id=a AND user_id=t;
 SELECT jsonb_object_agg(id::text,to_jsonb(assigned_at)) INTO assigns FROM public.schoolnet_school_teacher_subject_assignments WHERE school_id=a AND class_id=c AND teacher_id=t AND status='active';
 INSERT INTO schoolnet_private.school_class_principal_mandates(school_id,class_id,school_year_id,teacher_id,membership_id,membership_assigned_at,assignment_snapshot,granted_by,grant_reason)
 VALUES(a,c,yr,t,m,ma,assigns,u,'New fictitious test mandate') RETURNING id INTO mandate;
 PERFORM set_config('request.jwt.claim.sub',t::text,true); EXECUTE 'SET LOCAL ROLE authenticated';
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_prototype_principal_resubmit(cid,3,'qa-no-new-synthesis');EXCEPTION WHEN insufficient_privilege THEN denied:=SQLERRM='S4G4B_APPRECIATIONS_REQUIRED';END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_NEW_SYNTHESIS_REQUIRED';END IF;
 PERFORM public.schoolnet_bulletin_save_draft(a,per,c,st,NULL,NULL,'Nouvelle synthèse fictive');
 r:=public.schoolnet_bulletin_v2_prototype_principal_resubmit(cid,3,'qa-resubmit-two');
 IF r->>'caseId'<>cid::text OR r->>'version'<>'5' OR r->>'state'<>'submitted' THEN RAISE EXCEPTION 'QA_RESUBMIT';END IF;
 r:=public.schoolnet_bulletin_v2_prototype_principal_resubmit(cid,3,'qa-resubmit-two');
 IF r->'replayed'<>'true'::jsonb THEN RAISE EXCEPTION 'QA_RESUBMIT_REPLAY';END IF;
 r:=public.schoolnet_bulletin_v2_prototype_pedagogical_case(a,per,c,st);
 IF r->'case'->>'documentRevision'<>'2' OR r->'canSubmit'<>'true'::jsonb OR r->'canDecide'<>'false'::jsonb OR jsonb_array_length(r->'case'->'history')<>5
 OR r->'case'->'snapshot'?'sourceEvidenceDigest' OR r->'case'->'snapshot'?'principalMandateId'
 THEN RAISE EXCEPTION 'QA_PRINCIPAL_CASE_READ';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_prototype_pedagogical_decide(cid,'approval_granted',5,'qa-self-approval',NULL);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_SELF_APPROVAL';END IF;
 EXECUTE 'RESET ROLE';
 SELECT snapshot_id INTO STRICT rev2 FROM schoolnet_private.school_bulletin_v2_cases WHERE id=cid;
 IF rev2=original OR (SELECT source_digest FROM schoolnet_private.school_bulletin_v2_snapshots WHERE id=original)<>old_digest
 OR (SELECT source_projection->>'sourceEvidenceDigest' FROM schoolnet_private.school_bulletin_v2_snapshots WHERE id=rev2)<>old_evidence
 THEN RAISE EXCEPTION 'QA_PRIOR_SNAPSHOT';END IF;
 -- A source publication timestamp changes but the displayed average does not.
 UPDATE public.assessment_submissions SET published_at=published_at+interval '1 second'
 WHERE student_id=st AND assessment_id='00000000-0000-4000-8000-0000000000b0' AND status='published';
 IF NOT FOUND THEN RAISE EXCEPTION 'QA_SOURCE_FIXTURE';END IF;
 PERFORM set_config('request.jwt.claim.sub',dec::text,true); EXECUTE 'SET LOCAL ROLE authenticated';
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_prototype_pedagogical_decide(cid,'approval_granted',5,'qa-obsolete-evidence',NULL);EXCEPTION WHEN insufficient_privilege THEN denied:=SQLERRM='S4G4B2_OBSOLETE_SOURCE';END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_SOURCE_EVIDENCE_CHANGE';END IF;
 r:=public.schoolnet_bulletin_v2_prototype_pedagogical_decide(cid,'correction_requested',5,'qa-correction-two','Source fictive republiée');
 IF r->>'version'<>'6' THEN RAISE EXCEPTION 'QA_SECOND_CORRECTION'; END IF;
 PERFORM set_config('request.jwt.claim.sub',t::text,true);
 r:=public.schoolnet_bulletin_v2_prototype_principal_resubmit(cid,6,'qa-resubmit-three');
 IF r->>'version'<>'8' THEN RAISE EXCEPTION 'QA_THIRD_REVISION'; END IF;
 PERFORM set_config('request.jwt.claim.sub',dec::text,true);
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_prototype_pedagogical_decide(cid,'approval_granted',5,'qa-stale-decision',NULL);EXCEPTION WHEN SQLSTATE 'PT409' THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_STALE_DECISION';END IF;
 r:=public.schoolnet_bulletin_v2_prototype_pedagogical_decide(cid,'approval_granted',8,'qa-final-approval',NULL);
 IF r->>'version'<>'9' OR r->>'state'<>'approved' THEN RAISE EXCEPTION 'QA_APPROVAL';END IF;
 denied:=false;BEGIN PERFORM public.schoolnet_bulletin_v2_prototype_pedagogical_decide(cid,'publication_authorized',9,'qa-block-publication',NULL);EXCEPTION WHEN insufficient_privilege THEN denied:=true;END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_PUBLICATION';END IF;
 EXECUTE 'RESET ROLE';
 IF (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_cases)<>1
 OR (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_snapshots)<>3
 OR (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=cid)<>9
 OR (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_publications)<>0
 OR (SELECT source_projection->>'averageOn20' FROM schoolnet_private.school_bulletin_v2_snapshots WHERE id=rev2) IS DISTINCT FROM
 (SELECT s.source_projection->>'averageOn20' FROM schoolnet_private.school_bulletin_v2_snapshots s JOIN schoolnet_private.school_bulletin_v2_cases c0 ON c0.snapshot_id=s.id WHERE c0.id=cid)
 THEN RAISE EXCEPTION 'QA_FINAL_INTEGRITY';END IF;
END $qa$;
SELECT 'S4G4B2_PASS' AS verdict;
