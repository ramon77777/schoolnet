-- Run only in SCHOOLNET sandbox transaction; always ROLLBACK after this script.
-- Synthetic subjects/users in the existing active-year/level/catalog, no enrollment writes.
create temporary table s6e_qa_result(label text primary key,checks integer not null);
do $qa$
declare
 u uuid[]:=array(select ('6e010000-0000-4000-8000-'||lpad(i::text,12,'0'))::uuid from generate_series(1,13) i);
 ss uuid[]:=array(select ('6e010001-0000-4000-8000-'||lpad(i::text,12,'0'))::uuid from generate_series(1,13) i);
 sch uuid[]:=array['6e010002-0000-4000-8000-000000000001'::uuid,'6e010002-0000-4000-8000-000000000002'::uuid];
 cl uuid[]:=array['6e010003-0000-4000-8000-000000000001'::uuid,'6e010003-0000-4000-8000-000000000002'::uuid];
 sa uuid[]:=array['6e010004-0000-4000-8000-000000000001'::uuid,'6e010004-0000-4000-8000-000000000002'::uuid];
 inc uuid:='6e010005-0000-4000-8000-000000000001';
 inc2 uuid:='6e010005-0000-4000-8000-000000000002';
 roles text[]:=array['teacher','teacher','school_admin','school_admin','student','student','parent','admin','teacher','school_admin','school_admin','parent','parent'];
 y public.school_years%rowtype; lvl bigint; subj uuid[]:=array['6e010006-0000-4000-8000-000000000001'::uuid,'6e010006-0000-4000-8000-000000000002'::uuid]; d date; i int; n int:=0; j jsonb; status_text text;
 op uuid[]:=array(select ('6e010007-0000-4000-8000-'||lpad(k::text,12,'0'))::uuid from generate_series(1,60) k);
 ev uuid[]:=array(select ('6e010008-0000-4000-8000-'||lpad(k::text,12,'0'))::uuid from generate_series(1,3) k);
 fact_hash text; original_hash text; decision_hash text; decision_event_hash text;
 inc3 uuid:='6e010005-0000-4000-8000-000000000003';
 inc4 uuid:='6e010005-0000-4000-8000-000000000004';
 inc5 uuid:='6e010005-0000-4000-8000-000000000005';
 inc6 uuid:='6e010005-0000-4000-8000-000000000006';
 pol uuid[]:=array(select ('6e010009-0000-4000-8000-'||lpad(k::text,12,'0'))::uuid from generate_series(1,3) k);
 measures jsonb:=jsonb_build_array(jsonb_build_object('code','TEST_MEASURE','label','Mesure de recette','authority_label','Autorité de recette','allow_self_decision',true));
 delegates jsonb; other_delegates jsonb; case_id uuid;
 link1 uuid:='6e010010-0000-4000-8000-000000000001'; link2 uuid:='6e010010-0000-4000-8000-000000000002'; link3 uuid:='6e010010-0000-4000-8000-000000000003'; newlink uuid:='6e010010-0000-4000-8000-000000000004';
 n1 uuid:='6e010011-0000-4000-8000-000000000001'; n2 uuid:='6e010011-0000-4000-8000-000000000002'; n3 uuid:='6e010011-0000-4000-8000-000000000003'; n4 uuid:='6e010011-0000-4000-8000-000000000004'; n5 uuid:='6e010011-0000-4000-8000-000000000005';
 inc7 uuid:='6e010005-0000-4000-8000-000000000007';
 task1 uuid:='6e010012-0000-4000-8000-000000000001'; task2 uuid:='6e010012-0000-4000-8000-000000000002'; task3 uuid:='6e010012-0000-4000-8000-000000000003'; task4 uuid:='6e010012-0000-4000-8000-000000000004';
 tomorrow date;
 begin
 select * into strict y from public.school_years where is_current;
 select id into strict lvl from public.levels order by id limit 1;
 d:=greatest(y.starts_on,least(current_date,y.ends_on));
 for i in 1..13 loop
  insert into auth.users(id,email,email_confirmed_at,role,aud,created_at,updated_at) values(u[i],'s6e-qa-'||i||'@example.invalid',now(),'authenticated','authenticated',now(),now());
  insert into public.profiles(id,role,full_name) values(u[i],roles[i]::public.user_role,'S6E SYNTHETIQUE '||i) on conflict(id) do update set role=excluded.role,full_name=excluded.full_name;
  insert into auth.sessions(id,user_id,created_at,updated_at,not_after) values(ss[i],u[i],now(),now(),now()+interval '1 day');
 end loop;
 insert into public.schoolnet_schools(id,code,name,status,created_by) values(sch[1],'S6E-QA-A','S6E QA Ecole A','active',u[8]),(sch[2],'S6E-QA-B','S6E QA Ecole B','active',u[8]);
 insert into public.academic_subjects(id,code,name,school_id,created_by) values(subj[1],'S6EQA-A','QA matière A',sch[1],u[8]),(subj[2],'S6EQA-B','QA matière B',sch[2],u[8]);
 insert into public.classes(id,level_id,name,school_year,school_year_id,learning_context,school_id)
 values(cl[1],lvl,'S6E QA Classe A',y.name,y.id,'school',sch[1]),(cl[2],lvl,'S6E QA Classe B',y.name,y.id,'school',sch[2]);
 insert into public.schoolnet_school_memberships(school_id,user_id,member_role,assigned_by) values
 (sch[1],u[1],'teacher',u[8]),(sch[1],u[2],'teacher',u[8]),(sch[1],u[3],'school_admin',u[8]),(sch[2],u[4],'school_admin',u[8]),(sch[1],u[5],'student',u[8]),(sch[2],u[6],'student',u[8]),(sch[2],u[9],'teacher',u[8]),(sch[1],u[10],'school_admin',u[8]),(sch[1],u[11],'school_admin',u[8]);
 insert into public.schoolnet_school_student_class_assignments(id,school_id,class_id,school_year_id,student_id,assigned_by) values
 (sa[1],sch[1],cl[1],y.id,u[5],u[8]),(sa[2],sch[2],cl[2],y.id,u[6],u[8]);
 insert into public.schoolnet_school_teacher_subject_assignments(school_id,class_id,school_year_id,teacher_id,subject_id,assigned_by) values
 (sch[1],cl[1],y.id,u[1],subj[1],u[8]),(sch[1],cl[1],y.id,u[2],subj[1],u[8]),(sch[2],cl[2],y.id,u[9],subj[2],u[8]);
 delegates:=jsonb_build_array(
  jsonb_build_object('measure_code','TEST_MEASURE','authority_id',u[3],'delegation_ref','TEST A','valid_from',y.starts_on,'valid_to',y.ends_on),
  jsonb_build_object('measure_code','TEST_MEASURE','authority_id',u[10],'delegation_ref','TEST B','valid_from',y.starts_on,'valid_to',y.ends_on),
  jsonb_build_object('measure_code','TEST_MEASURE','authority_id',u[11],'delegation_ref','TEST C','valid_from',y.starts_on,'valid_to',y.ends_on));
 other_delegates:=jsonb_build_array(jsonb_build_object('measure_code','TEST_MEASURE','authority_id',u[4],'delegation_ref','TEST autre école','valid_from',y.starts_on,'valid_to',y.ends_on));
 perform schoolnet_private.s6c_catalog_draft(pol[1],sch[1],y.id,'TEST règlement A',measures,delegates);
 perform schoolnet_private.s6c_catalog_draft(pol[2],sch[2],y.id,'TEST règlement B',measures,other_delegates);
 perform schoolnet_private.s6c_catalog_control(pol[1],'approve','TEST validation A');
 perform schoolnet_private.s6c_catalog_control(pol[2],'approve','TEST validation B');
 -- Exact prior 6.B/6.C.1/6.C.2 command chain, no direct mutation of decisions.
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[1],'role','authenticated','session_id',ss[1])::text,true);perform set_config('request.jwt.claim.sub',u[1]::text,true);
 execute 'set local role authenticated';
 foreach case_id in array array[inc,inc3,inc4,inc5,inc6] loop
  perform public.schoolnet_s6b_command('create',case_id,null,sa[1],d,'Fait synthétique A');
  perform public.schoolnet_s6b_command('submit',case_id,1);
 end loop;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[9],'role','authenticated','session_id',ss[9])::text,true);perform set_config('request.jwt.claim.sub',u[9]::text,true);
 perform public.schoolnet_s6b_command('create',inc2,null,sa[2],d,'Fait synthétique B');
 perform public.schoolnet_s6b_command('submit',inc2,1);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[4],'role','authenticated','session_id',ss[4])::text,true);perform set_config('request.jwt.claim.sub',u[4]::text,true);
 perform public.schoolnet_s6b_command('take_charge',inc2,2,null,null,null,null,'low');
 perform public.schoolnet_s6c_command(inc2,'open',op[1],0);
 perform public.schoolnet_s6c_command(inc2,'add_element',op[2],1,'account','Source TEST',d,'NOTE PRIVEE B');
 perform public.schoolnet_s6c_command(inc2,'mark_ready',op[3],2);
 perform public.schoolnet_s6c_decision_command(inc2,'propose',op[4],0,'Proposition TEST B',pol[2],'TEST_MEASURE',u[4],3);
 perform public.schoolnet_s6c_decision_command(inc2,'accept',op[5],1,'Décision motivée TEST B');
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[3],'role','authenticated','session_id',ss[3])::text,true);perform set_config('request.jwt.claim.sub',u[3]::text,true);
 foreach case_id in array array[inc,inc3,inc4,inc5,inc6] loop
  perform public.schoolnet_s6b_command('take_charge',case_id,2,null,null,null,null,'moderate');
  perform public.schoolnet_s6c_command(case_id,'open',op[1],0);
  perform public.schoolnet_s6c_command(case_id,'add_element',op[2],1,'account','Source TEST',d,'NOTE PRIVEE A');
  perform public.schoolnet_s6c_command(case_id,'mark_ready',op[3],2);
  perform public.schoolnet_s6c_decision_command(case_id,'propose',op[4],0,'Proposition TEST A',pol[1],'TEST_MEASURE',u[3],3);
  if case_id<>inc4 then perform public.schoolnet_s6c_decision_command(case_id,case when case_id=inc3 then 'reject' else 'accept' end,op[5],1,'Décision motivée TEST A');end if;
 end loop;
 execute 'reset role';
 select md5(to_jsonb(t)::text) into fact_hash from schoolnet_private.s6b_incidents t where id=inc;
 select md5(to_jsonb(t)::text) into original_hash from schoolnet_private.s6c_instructions t where incident_id=inc;
 select md5(string_agg(to_jsonb(t)::text,'|' order by t.incident_id)) into decision_hash from schoolnet_private.s6c_decisions t where t.incident_id in (inc,inc2,inc3,inc4,inc5,inc6);
 select md5(string_agg(to_jsonb(t)::text,'|' order by t.incident_id,t.row_version)) into decision_event_hash from schoolnet_private.s6c_decision_events t where t.incident_id in (inc,inc2,inc3,inc4,inc5,inc6);
 -- Additional synthetic case awaiting charge, real appeal and family publication.
 tomorrow:=least(current_date+1,y.ends_on);
 insert into public.parent_links(id,parent_id,student_id,relation_type) values(link1,u[7],u[5],'TEST');
 insert into schoolnet_private.s6d_policy_permissions(policy_id,approval_ref) values(pol[1],'TEST communication');
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[1],'role','authenticated','session_id',ss[1])::text,true);perform set_config('request.jwt.claim.sub',u[1]::text,true);
 execute 'set local role authenticated';
 perform public.schoolnet_s6b_command('create',inc7,null,sa[1],d,'Fait synthétique à traiter');
 perform public.schoolnet_s6b_command('submit',inc7,1);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[3],'role','authenticated','session_id',ss[3])::text,true);perform set_config('request.jwt.claim.sub',u[3]::text,true);
 perform public.schoolnet_s6c_appeal_command(inc3,'register',op[10],0,'Contestation TEST',2,current_date,'Source TEST','Réf TEST');
 perform public.schoolnet_s6d_publish(inc,n1,2,link1,'Résumé familial TEST');
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[7],'role','authenticated','session_id',ss[7])::text,true);perform set_config('request.jwt.claim.sub',u[7]::text,true);
 perform public.schoolnet_s6d_parent_open(n1);
 execute 'reset role';
 -- Private ACL, no app direct table access; three exact RPCs.
 if (select count(*) from pg_class c join pg_namespace ns on ns.oid=c.relnamespace where ns.nspname='schoolnet_private' and c.relname in ('s6e_tasks','s6e_task_events') and c.relrowsecurity)<>2 then raise exception 'RLS';end if;n:=n+1;
 if exists(select 1 from (values('authenticated'),('anon'),('service_role')) r(role) cross join (values('schoolnet_private.s6e_tasks'),('schoolnet_private.s6e_task_events')) t(tbl) where has_table_privilege(r.role,t.tbl,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')) then raise exception 'ACL';end if;n:=n+1;
 if (select count(*) from pg_proc p join pg_namespace ns on ns.oid=p.pronamespace where ns.nspname='public' and p.proname in ('schoolnet_s6e_dashboard','schoolnet_s6e_task_get','schoolnet_s6e_task_command') and p.prosecdef and 'search_path=pg_catalog'=any(p.proconfig) and not has_function_privilege('anon',p.oid,'EXECUTE') and not has_function_privilege('service_role',p.oid,'EXECUTE') and has_function_privilege('authenticated',p.oid,'EXECUTE'))<>3 then raise exception 'RPC ACL';end if;n:=n+1;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[3],'role','authenticated','session_id',ss[3])::text,true);perform set_config('request.jwt.claim.sub',u[3]::text,true);
 execute 'set local role authenticated';
 j:=public.schoolnet_s6e_dashboard(null,null,'all',1,0);
 if (j->'metrics'->>'dossiers')::int<>6 or (j->'metrics'->>'submitted')::int<>1 or (j->'metrics'->>'owned')::int<>5 or jsonb_array_length(j->'rows')<>1 then raise exception 'Dashboard scope/page %',j;end if;n:=n+1;
 if (j->'metrics'->>'accepted')::int<>3 or (j->'metrics'->>'rejected')::int<>1 or (j->'metrics'->>'proposed')::int<>1 or (j->'metrics'->>'appeals_pending')::int<>1 then raise exception 'Decision and appeal totals';end if;n:=n+1;
 if (j->'metrics'->>'notifications_published')::int<>1 or (j->'metrics'->>'notifications_read')::int<>1 or (j->'metrics'->>'journal_anomalies')::int<>0 then raise exception 'Family and journal totals';end if;n:=n+1;
 if jsonb_array_length(public.schoolnet_s6e_dashboard(null,null,'all',1,1)->'rows')<>1 then raise exception 'Pagination';end if;n:=n+1;
 j:=public.schoolnet_s6e_dashboard(null,null,'appeal');
 if (j->'metrics'->>'dossiers')::int<>1 or j->'rows'->0->>'incident_id'<>inc3::text then raise exception 'Appeal filter';end if;n:=n+1;
 j:=public.schoolnet_s6e_dashboard(null,null,'all');
 if j::text like '%NOTE PRIVEE%' or j::text like '%Fait synthétique%' or j::text like '%Décision motivée TEST%' or j::text like '%Résumé familial TEST%' or j::text like '%parent_id%' then raise exception 'Private projection leaked';end if;n:=n+1;
 if (public.schoolnet_s6e_dashboard(sch[2],null,'all')->'metrics'->>'dossiers')::int<>0 or (public.schoolnet_s6e_dashboard(null,cl[2],'all')->'metrics'->>'dossiers')::int<>0 then raise exception 'Cross school filter';end if;n:=n+1;
 begin perform public.schoolnet_s6e_dashboard(null,null,'all',51);raise exception 'Invalid limit';exception when invalid_parameter_value then n:=n+1;end;
 begin perform public.schoolnet_s6e_dashboard(null,null,'fake');raise exception 'Invalid stage';exception when invalid_parameter_value then n:=n+1;end;
 begin perform public.schoolnet_s6e_task_get(inc2);raise exception 'Cross school task';exception when insufficient_privilege then n:=n+1;end;
 begin perform public.schoolnet_s6e_task_get(inc7);raise exception 'Unassigned task';exception when insufficient_privilege then n:=n+1;end;
 j:=public.schoolnet_s6e_task_get(inc);
 if not (j->'allowed_kinds' ? 'measure' and j->'allowed_kinds' ? 'family') or j->'allowed_kinds' ? 'instruction' or jsonb_array_length(j->'tasks')<>0 then raise exception 'Kind eligibility %',j;end if;n:=n+1;
 if not (public.schoolnet_s6e_task_get(inc3)->'allowed_kinds' ? 'appeal') or public.schoolnet_s6e_task_get(inc3)->'allowed_kinds' ? 'measure' then raise exception 'Appeal eligibility';end if;n:=n+1;
 begin perform public.schoolnet_s6e_task_command(inc3,task1,op[11],'create',0,'measure',current_date);raise exception 'Rejected measure task';exception when insufficient_privilege then n:=n+1;end;
 begin perform public.schoolnet_s6e_task_command(inc7,task1,op[11],'create',0,'instruction',current_date);raise exception 'Unassigned create';exception when insufficient_privilege then n:=n+1;end;
 begin perform public.schoolnet_s6e_task_command(inc,task1,op[11],'create',0,'measure',current_date-1);raise exception 'Past date';exception when invalid_parameter_value then n:=n+1;end;
 begin perform public.schoolnet_s6e_task_command(inc,task1,op[11],'create',0,'measure',y.ends_on+1);raise exception 'Outside school year';exception when invalid_parameter_value then n:=n+1;end;
 j:=public.schoolnet_s6e_task_command(inc,task1,op[11],'create',0,'measure',current_date);
 if j->>'state'<>'open' or j->>'row_version'<>'1' or j->>'replayed'<>'false' then raise exception 'Create task';end if;n:=n+1;
 if public.schoolnet_s6e_task_command(inc,task1,op[11],'create',0,'measure',current_date)->>'replayed'<>'true' then raise exception 'Replay';end if;n:=n+1;
 begin perform public.schoolnet_s6e_task_command(inc,task1,op[11],'create',0,'family',current_date);raise exception 'Replay mismatch';exception when sqlstate 'PT409' then n:=n+1;end;
 begin perform public.schoolnet_s6e_task_command(inc,task2,op[12],'create',0,'measure',current_date);raise exception 'Duplicate open kind';exception when sqlstate 'PT409' then n:=n+1;end;
 begin perform public.schoolnet_s6e_task_command(inc,task1,op[12],'reschedule',0,null,tomorrow,'Report TEST');raise exception 'Stale version';exception when sqlstate 'PT409' then n:=n+1;end;
 begin perform public.schoolnet_s6e_task_command(inc,task1,op[12],'reschedule',1,null,tomorrow,' ');raise exception 'Blank reason';exception when invalid_parameter_value then n:=n+1;end;
 perform public.schoolnet_s6e_task_command(inc,task1,op[12],'reschedule',1,null,tomorrow,'Report TEST');
 perform public.schoolnet_s6e_task_command(inc3,task2,op[13],'create',0,'appeal',current_date);
 perform public.schoolnet_s6e_task_command(inc,task3,op[14],'create',0,'family',current_date);
 j:=public.schoolnet_s6e_dashboard();
 if (j->'metrics'->>'tasks_open')::int<>3 or (j->'metrics'->>'tasks_today')::int<>(2+(tomorrow=current_date)::int) or (j->'metrics'->>'tasks_overdue')::int<>0 or (j->'metrics'->>'journal_anomalies')::int<>0 then raise exception 'Task counts %',j->'metrics';end if;n:=n+1;
 j:=public.schoolnet_s6e_task_get(inc);
 if (j->>'total')::int<>2 or not(j->'open_kinds' ? 'measure') then raise exception 'Task list';end if;n:=n+1;
 -- Historical reason and dates remain. Completing a task does not touch incident/decision.
 perform public.schoolnet_s6e_task_command(inc,task1,op[15],'complete',2,null,null,'Suivi administratif terminé');
 perform public.schoolnet_s6e_task_command(inc,task3,op[16],'cancel',1,null,null,'Retrait du rappel');
 j:=public.schoolnet_s6e_dashboard();
 if (j->'metrics'->>'tasks_open')::int<>1 or (j->'metrics'->>'tasks_done')::int<>1 or (j->'metrics'->>'tasks_cancelled')::int<>1 then raise exception 'Terminal counts';end if;n:=n+1;
 begin perform public.schoolnet_s6e_task_command(inc,task1,op[17],'reschedule',3,null,tomorrow,'Encore');raise exception 'Closed task modified';exception when invalid_parameter_value then n:=n+1;end;
 -- Test elapsed time by advancing synthetic fixture date only inside rollback.
 execute 'reset role';
 update schoolnet_private.s6e_tasks set due_on=current_date-1 where id=task2;
 update schoolnet_private.s6e_task_events set due_on=current_date-1 where task_id=task2 and row_version=1;
 execute 'set local role authenticated';
 if (public.schoolnet_s6e_dashboard()->'metrics'->>'tasks_overdue')::int<>1 then raise exception 'Overdue calculation';end if;n:=n+1;
 execute 'reset role';
 update schoolnet_private.s6e_task_events set state_after='done' where task_id=task2 and row_version=1;
 execute 'set local role authenticated';
 if (public.schoolnet_s6e_dashboard()->'metrics'->>'journal_anomalies')::int<>1 then raise exception 'Task journal mismatch not detected';end if;n:=n+1;
 execute 'reset role';
 update schoolnet_private.s6e_task_events set state_after='open' where task_id=task2 and row_version=1;
 update schoolnet_private.s6b_incident_events set state_after='returned' where incident_id=inc7 and row_version=2;
 execute 'set local role authenticated';
 if (public.schoolnet_s6e_dashboard()->'metrics'->>'journal_anomalies')::int<>1 then raise exception '6B mismatch not detected';end if;n:=n+1;
 execute 'reset role';
 update schoolnet_private.s6b_incident_events set state_after='submitted' where incident_id=inc7 and row_version=2;
 -- Same-school manager sees submitted case but no owned records or tasks.
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[10],'role','authenticated','session_id',ss[10])::text,true);perform set_config('request.jwt.claim.sub',u[10]::text,true);
 execute 'set local role authenticated';
 j:=public.schoolnet_s6e_dashboard();
 if (j->'metrics'->>'dossiers')::int<>1 or (j->'metrics'->>'owned')::int<>0 or (j->'metrics'->>'tasks_open')::int<>0 then raise exception 'Other staff scope';end if;n:=n+1;
 begin perform public.schoolnet_s6e_task_get(inc);raise exception 'Other manager task read';exception when insufficient_privilege then n:=n+1;end;
 begin perform public.schoolnet_s6e_task_command(inc3,task2,op[17],'complete',1,null,null,'Interdit');raise exception 'Other manager command';exception when insufficient_privilege then n:=n+1;end;
 -- Staff outside school and all non-school_admin roles.
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[4],'role','authenticated','session_id',ss[4])::text,true);perform set_config('request.jwt.claim.sub',u[4]::text,true);
 if (public.schoolnet_s6e_dashboard()->'metrics'->>'dossiers')::int<>1 then raise exception 'Other school count';end if;n:=n+1;
 foreach i in array array[1,5,7,8] loop
  perform set_config('request.jwt.claims',jsonb_build_object('sub',u[i],'role','authenticated','session_id',ss[i])::text,true);perform set_config('request.jwt.claim.sub',u[i]::text,true);
  begin perform public.schoolnet_s6e_dashboard();raise exception 'Nonlocal role dashboard';exception when insufficient_privilege then n:=n+1;end;
  begin perform public.schoolnet_s6e_task_get(inc);raise exception 'Nonlocal role detail';exception when insufficient_privilege then n:=n+1;end;
 end loop;
 execute 'reset role';
 if (select md5(to_jsonb(t)::text) from schoolnet_private.s6b_incidents t where id=inc) is distinct from fact_hash then raise exception 'Incident changed';end if;n:=n+1;
 if (select md5(string_agg(to_jsonb(t)::text,'|' order by t.incident_id)) from schoolnet_private.s6c_decisions t where t.incident_id in (inc,inc2,inc3,inc4,inc5,inc6)) is distinct from decision_hash then raise exception 'Decision changed';end if;n:=n+1;
 -- Revoke live membership; same JWT can no longer read scoped rows or command.
 update public.schoolnet_school_memberships set status='revoked',revoked_at=now() where school_id=sch[1] and user_id=u[3];
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[3],'role','authenticated','session_id',ss[3])::text,true);perform set_config('request.jwt.claim.sub',u[3]::text,true);
 execute 'set local role authenticated';
 if (public.schoolnet_s6e_dashboard()->'metrics'->>'dossiers')::int<>0 then raise exception 'Revoked membership rows';end if;n:=n+1;
 begin perform public.schoolnet_s6e_task_get(inc);raise exception 'Revoked read';exception when insufficient_privilege then n:=n+1;end;
 begin perform public.schoolnet_s6e_task_command(inc3,task2,op[17],'complete',1,null,null,'Interdit');raise exception 'Revoked command';exception when insufficient_privilege then n:=n+1;end;
 execute 'reset role';
 insert into s6e_qa_result values('6.E SQL sandbox — rollback only',n);
end $qa$;
select * from s6e_qa_result;
