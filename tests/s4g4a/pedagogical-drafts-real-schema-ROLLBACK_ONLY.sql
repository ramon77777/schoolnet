DO $qa$
DECLARE a uuid;c uuid;yr uuid;per uuid;u uuid;t uuid;student uuid;outsider uuid;math uuid;fr uuid;old_id uuid;new_id uuid;mandate uuid;v jsonb;denied boolean;
BEGIN
 SELECT cl.school_id,cl.id,cl.school_year_id INTO STRICT a,c,yr FROM public.classes cl JOIN public.schoolnet_schools s ON s.id=cl.school_id JOIN public.school_years y ON y.id=cl.school_year_id
 WHERE s.code='SCH-000001' AND s.name='Collège Test Code Auto' AND cl.name='6e A' AND cl.learning_context='school' AND y.name='2026-2027';
 SELECT id INTO STRICT per FROM schoolnet_private.school_grading_periods WHERE school_id=a AND school_year_id=yr AND code='T1';
 SELECT user_id INTO STRICT u FROM public.schoolnet_school_memberships WHERE school_id=a AND member_role='school_admin' AND status='active' AND revoked_at IS NULL;
 SELECT user_id INTO STRICT t FROM public.schoolnet_school_memberships WHERE school_id=a AND member_role='teacher' AND status='active' AND revoked_at IS NULL;
 SELECT student_id INTO STRICT student FROM public.schoolnet_school_student_class_assignments WHERE class_id=c AND status='active' AND revoked_at IS NULL;
 SELECT id INTO STRICT outsider FROM public.profiles WHERE role::text='teacher' AND id<>t LIMIT 1;
 SELECT id INTO STRICT math FROM public.academic_subjects WHERE code='MATH' AND school_id IS NULL AND is_active;
 SELECT id INTO STRICT fr FROM public.academic_subjects WHERE code='MAT-00006' AND school_id IS NULL AND is_active;
 IF has_table_privilege('authenticated','schoolnet_private.school_bulletin_pedagogical_draft_events','SELECT')
 OR has_table_privilege('authenticated','schoolnet_private.school_bulletin_pedagogical_draft_events','INSERT')
 OR has_function_privilege('anon','public.schoolnet_bulletin_save_draft(uuid,uuid,uuid,uuid,uuid,uuid,text)','EXECUTE') THEN RAISE EXCEPTION 'QA_GRANTS'; END IF;
 PERFORM set_config('request.jwt.claim.sub',t::text,true); EXECUTE 'SET LOCAL ROLE authenticated';
 v:=public.schoolnet_bulletin_draft_current(a,per,c,student,fr);
 IF v->'draft' IS DISTINCT FROM 'null'::jsonb THEN RAISE EXCEPTION 'QA_INITIAL'; END IF;
 v:=public.schoolnet_bulletin_save_draft(a,per,c,student,fr,NULL,'QA fictif - appréciation 1');
 old_id:=(v->>'id')::uuid;
 v:=public.schoolnet_bulletin_save_draft(a,per,c,student,fr,old_id,'QA fictif - appréciation 2');
 new_id:=(v->>'id')::uuid;
 v:=public.schoolnet_bulletin_draft_current(a,per,c,student,fr);
 IF v->'draft'->>'id'<>new_id::text OR v->'draft'->>'body'<>'QA fictif - appréciation 2' THEN RAISE EXCEPTION 'QA_CURRENT'; END IF;
 denied:=false; BEGIN PERFORM public.schoolnet_bulletin_save_draft(a,per,c,student,fr,old_id,'QA stale'); EXCEPTION WHEN serialization_failure THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_STALE'; END IF;
 denied:=false; BEGIN PERFORM public.schoolnet_bulletin_save_draft(a,per,c,student,NULL,NULL,'QA no mandate'); EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_NO_MANDATE_WRITE'; END IF;
 denied:=false; BEGIN PERFORM public.schoolnet_bulletin_coordination_preview(a,per,c,student); EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_NO_MANDATE_READ'; END IF;
 PERFORM set_config('request.jwt.claim.sub',outsider::text,true);
 denied:=false; BEGIN PERFORM public.schoolnet_bulletin_save_draft(a,per,c,student,fr,NULL,'QA outsider'); EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_OUTSIDER'; END IF;
 PERFORM set_config('request.jwt.claim.sub',student::text,true);
 denied:=false; BEGIN PERFORM public.schoolnet_bulletin_coordination_roster(a,per,c); EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_STUDENT'; END IF;
 PERFORM set_config('request.jwt.claim.sub',u::text,true);
 v:=public.schoolnet_bulletin_coordination_preview(a,per,c,student);
 IF v->>'state'<>'ready' OR (v->>'averageOn20')::numeric<>20 OR jsonb_array_length(v->'subjects')<>2 OR jsonb_array_length(v->'comments')<>1 OR v->'canEditGeneral'<>'false'::jsonb THEN RAISE EXCEPTION 'QA_ADMIN_READ'; END IF;
 denied:=false; BEGIN PERFORM public.schoolnet_bulletin_save_draft(a,per,c,student,fr,new_id,'QA admin'); EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_ADMIN_WRITE'; END IF;
 PERFORM set_config('request.headers','{"origin":"https://schoolnet-snowy.vercel.app"}',true);
 v:=public.schoolnet_school_set_class_principal(a,c,t,NULL,'QA temporaire rollback');
 mandate:=(v->>'mandateId')::uuid;
 PERFORM set_config('request.jwt.claim.sub',t::text,true);
 v:=public.schoolnet_bulletin_coordination_roster(a,per,c);
 IF v->'canEditGeneral'<>'true'::jsonb OR jsonb_array_length(v->'students')<>1 THEN RAISE EXCEPTION 'QA_PRINCIPAL_ROSTER'; END IF;
 v:=public.schoolnet_bulletin_save_draft(a,per,c,student,NULL,NULL,'QA fictif - synthèse générale');
 v:=public.schoolnet_bulletin_coordination_preview(a,per,c,student);
 IF v->'canEditGeneral'<>'true'::jsonb OR jsonb_array_length(v->'comments')<>2 OR (v->>'averageOn20')::numeric<>20 THEN RAISE EXCEPTION 'QA_PRINCIPAL'; END IF;
 EXECUTE 'RESET ROLE';
 IF (SELECT count(*) FROM schoolnet_private.school_bulletin_pedagogical_draft_events)<>3 THEN RAISE EXCEPTION 'QA_HISTORY'; END IF;
 denied:=false; BEGIN UPDATE schoolnet_private.school_bulletin_pedagogical_draft_events SET body='QA overwrite' WHERE id=old_id; EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_HISTORY_MUTABLE'; END IF;
 -- Revoking a teaching assignment invalidates its contribution but not its historical event.
 UPDATE public.schoolnet_school_teacher_subject_assignments SET status='revoked',revoked_at=clock_timestamp()
 WHERE class_id=c AND teacher_id=t AND subject_id=fr AND status='active' AND revoked_at IS NULL;
 EXECUTE 'SET LOCAL ROLE authenticated';
 denied:=false; BEGIN PERFORM public.schoolnet_bulletin_save_draft(a,per,c,student,fr,new_id,'QA revoked'); EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_REVOKED_SUBJECT'; END IF;
 PERFORM set_config('request.jwt.claim.sub',u::text,true);
 v:=public.schoolnet_bulletin_coordination_preview(a,per,c,student);
 IF EXISTS(SELECT 1 FROM jsonb_array_elements(v->'comments') r WHERE r->>'subjectId'=fr::text) THEN RAISE EXCEPTION 'QA_REVOKED_COMMENT'; END IF;
 PERFORM public.schoolnet_school_set_class_principal(a,c,NULL,mandate,'QA revoke temporary');
 PERFORM set_config('request.jwt.claim.sub',t::text,true);
 denied:=false; BEGIN PERFORM public.schoolnet_bulletin_coordination_preview(a,per,c,student); EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'QA_REVOKED_MANDATE'; END IF;
 EXECUTE 'RESET ROLE';
END $qa$;
SELECT 'PASS' AS own_subject_draft_and_history,'PASS' AS admin_read_only,'PASS' AS principal_scope_and_synthesis,'PASS' AS stale_and_revoked_access,'PASS' AS immutable_draft_history;
ROLLBACK;
