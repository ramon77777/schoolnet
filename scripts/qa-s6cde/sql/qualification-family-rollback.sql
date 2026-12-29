-- Run only in SCHOOLNET sandbox transaction; always ROLLBACK after this script.
-- Synthetic subjects/users in the existing active-year/level/catalog, no enrollment writes.
create temporary table s6d_qa_result(label text primary key,checks integer not null);
do $qa$
declare
 u uuid[]:=array(select ('6d010000-0000-4000-8000-'||lpad(i::text,12,'0'))::uuid from generate_series(1,13) i);
 ss uuid[]:=array(select ('6d010001-0000-4000-8000-'||lpad(i::text,12,'0'))::uuid from generate_series(1,13) i);
 sch uuid[]:=array['6d010002-0000-4000-8000-000000000001'::uuid,'6d010002-0000-4000-8000-000000000002'::uuid];
 cl uuid[]:=array['6d010003-0000-4000-8000-000000000001'::uuid,'6d010003-0000-4000-8000-000000000002'::uuid];
 sa uuid[]:=array['6d010004-0000-4000-8000-000000000001'::uuid,'6d010004-0000-4000-8000-000000000002'::uuid];
 inc uuid:='6d010005-0000-4000-8000-000000000001';
 inc2 uuid:='6d010005-0000-4000-8000-000000000002';
 roles text[]:=array['teacher','teacher','school_admin','school_admin','student','student','parent','admin','teacher','school_admin','school_admin','parent','parent'];
 y public.school_years%rowtype; lvl bigint; subj uuid[]:=array['6d010006-0000-4000-8000-000000000001'::uuid,'6d010006-0000-4000-8000-000000000002'::uuid]; d date; i int; n int:=0; j jsonb; status_text text;
 op uuid[]:=array(select ('6d010007-0000-4000-8000-'||lpad(k::text,12,'0'))::uuid from generate_series(1,60) k);
 ev uuid[]:=array(select ('6d010008-0000-4000-8000-'||lpad(k::text,12,'0'))::uuid from generate_series(1,3) k);
 fact_hash text; original_hash text; decision_hash text; decision_event_hash text;
 inc3 uuid:='6d010005-0000-4000-8000-000000000003';
 inc4 uuid:='6d010005-0000-4000-8000-000000000004';
 inc5 uuid:='6d010005-0000-4000-8000-000000000005';
 inc6 uuid:='6d010005-0000-4000-8000-000000000006';
 pol uuid[]:=array(select ('6d010009-0000-4000-8000-'||lpad(k::text,12,'0'))::uuid from generate_series(1,3) k);
 measures jsonb:=jsonb_build_array(jsonb_build_object('code','TEST_MEASURE','label','Mesure de recette','authority_label','Autorité de recette','allow_self_decision',true));
 delegates jsonb; other_delegates jsonb; case_id uuid;
 link1 uuid:='6d010010-0000-4000-8000-000000000001'; link2 uuid:='6d010010-0000-4000-8000-000000000002'; link3 uuid:='6d010010-0000-4000-8000-000000000003'; newlink uuid:='6d010010-0000-4000-8000-000000000004';
 n1 uuid:='6d010011-0000-4000-8000-000000000001'; n2 uuid:='6d010011-0000-4000-8000-000000000002'; n3 uuid:='6d010011-0000-4000-8000-000000000003'; n4 uuid:='6d010011-0000-4000-8000-000000000004'; n5 uuid:='6d010011-0000-4000-8000-000000000005';
 begin
 select * into strict y from public.school_years where is_current;
 select id into strict lvl from public.levels order by id limit 1;
 d:=greatest(y.starts_on,least(current_date,y.ends_on));
 for i in 1..13 loop
  insert into auth.users(id,email,email_confirmed_at,role,aud,created_at,updated_at) values(u[i],'s6d-qa-'||i||'@example.invalid',now(),'authenticated','authenticated',now(),now());
  insert into public.profiles(id,role,full_name) values(u[i],roles[i]::public.user_role,'S6D SYNTHETIQUE '||i) on conflict(id) do update set role=excluded.role,full_name=excluded.full_name;
  insert into auth.sessions(id,user_id,created_at,updated_at,not_after) values(ss[i],u[i],now(),now(),now()+interval '1 day');
 end loop;
 insert into public.schoolnet_schools(id,code,name,status,created_by) values(sch[1],'S6D-QA-A','S6D QA Ecole A','active',u[8]),(sch[2],'S6D-QA-B','S6D QA Ecole B','active',u[8]);
 insert into public.academic_subjects(id,code,name,school_id,created_by) values(subj[1],'S6DQA-A','QA matière A',sch[1],u[8]),(subj[2],'S6DQA-B','QA matière B',sch[2],u[8]);
 insert into public.classes(id,level_id,name,school_year,school_year_id,learning_context,school_id)
 values(cl[1],lvl,'S6D QA Classe A',y.name,y.id,'school',sch[1]),(cl[2],lvl,'S6D QA Classe B',y.name,y.id,'school',sch[2]);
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
 -- Schema / role surface and exact, synthetic family links. No inscriptions.
 insert into public.parent_links(id,parent_id,student_id,relation_type) values(link1,u[7],u[5],'TEST'),(link2,u[12],u[5],'TEST'),(link3,u[13],u[6],'TEST');
 if (select count(*) from pg_class c join pg_namespace ns on ns.oid=c.relnamespace where ns.nspname='schoolnet_private' and c.relname in ('s6d_policy_permissions','s6d_notices','s6d_notice_events') and c.relrowsecurity)<>3 then raise exception 'RLS';end if;n:=n+1;
 if exists(select 1 from (values('authenticated'),('anon'),('service_role')) r(role) cross join (values('schoolnet_private.s6d_policy_permissions'),('schoolnet_private.s6d_notices'),('schoolnet_private.s6d_notice_events')) t(tbl) where has_table_privilege(r.role,t.tbl,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')) then raise exception 'Private ACL';end if;n:=n+1;
 if (select count(*) from pg_proc p join pg_namespace ns on ns.oid=p.pronamespace where ns.nspname='public' and p.proname in ('schoolnet_s6d_staff_get','schoolnet_s6d_publish','schoolnet_s6d_withdraw','schoolnet_s6d_parent_list','schoolnet_s6d_parent_open') and p.prosecdef and 'search_path=pg_catalog'=any(p.proconfig) and not has_function_privilege('anon',p.oid,'EXECUTE') and not has_function_privilege('service_role',p.oid,'EXECUTE') and has_function_privilege('authenticated',p.oid,'EXECUTE'))<>5 then raise exception 'RPC ACL';end if;n:=n+1;
 if (select count(*) from pg_policies where schemaname='public' and tablename='notifications' and policyname like 's6d_notification_%' and permissive='RESTRICTIVE')<>4 then raise exception 'Notification fences';end if;n:=n+1;
 execute 'set local role authenticated';
 j:=public.schoolnet_s6d_staff_get(inc);
 if j->>'enabled'<>'false' or j->'parents'<>'[]'::jsonb then raise exception 'Unapproved communication';end if;n:=n+1;
 begin perform public.schoolnet_s6d_publish(inc,n1,2,link1,'Résumé de recette');raise exception 'Unapproved publish';exception when insufficient_privilege then n:=n+1;end;
 execute 'reset role';
 insert into schoolnet_private.s6d_policy_permissions(policy_id,approval_ref) values(pol[1],'TEST communication nominative'),(pol[2],'TEST autre école');
 execute 'set local role authenticated';
 j:=public.schoolnet_s6d_staff_get(inc);
 if j->>'enabled'<>'true' or jsonb_array_length(j->'parents')<>2 or j::text like '%'||u[13]::text||'%' then raise exception 'Family roster';end if;n:=n+1;
 begin perform public.schoolnet_s6d_staff_get(inc2);raise exception 'Cross school';exception when insufficient_privilege then n:=n+1;end;
 if public.schoolnet_s6d_staff_get(inc4)->>'enabled'<>'false' then raise exception 'Nonfinal';end if;n:=n+1;
 begin perform public.schoolnet_s6d_publish(inc4,n1,1,link1,'Résumé TEST');raise exception 'Nonfinal publish';exception when insufficient_privilege then n:=n+1;end;
 begin perform public.schoolnet_s6d_publish(inc,n1,1,link1,'Résumé TEST');raise exception 'Wrong version';exception when insufficient_privilege then n:=n+1;end;
 begin perform public.schoolnet_s6d_publish(inc,n1,2,link3,'Résumé TEST');raise exception 'Wrong child';exception when insufficient_privilege then n:=n+1;end;
 begin perform public.schoolnet_s6d_publish(inc,n1,2,link1,' ');raise exception 'Blank summary';exception when invalid_parameter_value then n:=n+1;end;
 j:=public.schoolnet_s6d_publish(inc,n1,2,link1,'Résumé familial TEST');
 if j->>'state'<>'published' or j->>'replayed'<>'false' then raise exception 'Publish';end if;n:=n+1;
 if public.schoolnet_s6d_publish(inc,n1,2,link1,'Résumé familial TEST')->>'replayed'<>'true' then raise exception 'Replay';end if;n:=n+1;
 begin perform public.schoolnet_s6d_publish(inc,n1,2,link1,'Résumé modifié TEST');raise exception 'Replay mismatch';exception when sqlstate 'PT409' then n:=n+1;end;
 begin perform public.schoolnet_s6d_publish(inc,n2,2,link1,'Résumé TEST');raise exception 'Duplicate active';exception when sqlstate 'PT409' then n:=n+1;end;
 execute 'reset role';
 if (select count(*) from public.notifications where related_id=n1 and event_key='schoolnet_s6d:published')<>1 then raise exception 'Notification duplication';end if;n:=n+1;
 if not exists(select 1 from public.notifications where related_id=n1 and user_id=u[7] and title='Nouvelle information scolaire' and body='Consultez votre espace sécurisé.' and action_url='/app/parent/school-information' and not is_read) then raise exception 'Generic only';end if;n:=n+1;
 -- A second eligible parent receives no implicit notification and cannot guess ID.
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[12],'role','authenticated','session_id',ss[12])::text,true);perform set_config('request.jwt.claim.sub',u[12]::text,true);
 execute 'set local role authenticated';
 if public.schoolnet_s6d_parent_list()<>'[]'::jsonb then raise exception 'Implicit fanout';end if;n:=n+1;
 begin perform public.schoolnet_s6d_parent_open(n1);raise exception 'Other parent';exception when insufficient_privilege then n:=n+1;end;
 if exists(select 1 from public.notifications where related_id=n1) then raise exception 'Notice leaked';end if;n:=n+1;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[7],'role','authenticated','session_id',ss[7])::text,true);perform set_config('request.jwt.claim.sub',u[7]::text,true);
 j:=public.schoolnet_s6d_parent_list();
 if jsonb_array_length(j)<>1 or j::text like '%Résumé%' or j::text like '%incident_id%' or j::text like '%NOTE PRIVEE%' then raise exception 'List privacy';end if;n:=n+1;
 if not exists(select 1 from public.notifications where related_id=n1 and not is_read) then raise exception 'Authorized notice';end if;n:=n+1;
 j:=public.schoolnet_s6d_parent_open(n1);
 if j->>'summary'<>'Résumé familial TEST' or j->>'read_at' is null or j::text like '%NOTE PRIVEE%' or j::text like '%Fait synthétique%' or j::text like '%Décision motivée TEST%' or j::text like '%incident_id%' then raise exception 'Minimal open projection';end if;n:=n+1;
 if public.schoolnet_s6d_parent_open(n1)->>'read_at' is distinct from j->>'read_at' then raise exception 'Read replay';end if;n:=n+1;
 if not exists(select 1 from public.notifications where related_id=n1 and is_read) then raise exception 'Read notice sync';end if;n:=n+1;
 begin perform public.schoolnet_s6c_get(inc);raise exception 'Parent instruction leak';exception when insufficient_privilege then n:=n+1;end;
 begin perform public.schoolnet_s6d_staff_get(inc);raise exception 'Parent staff access';exception when insufficient_privilege then n:=n+1;end;
 begin perform public.schoolnet_s6d_withdraw(inc,n1,'Parent withdraw');raise exception 'Parent withdraw';exception when insufficient_privilege then n:=n+1;end;
 begin perform public.schoolnet_s6d_parent_list(51);raise exception 'Pagination';exception when invalid_parameter_value then n:=n+1;end;
 execute 'reset role';
 if (select count(*) from schoolnet_private.s6d_notice_events where notice_id=n1 and action='read')<>1 then raise exception 'Read trace';end if;n:=n+1;
 -- Global admin cannot use legacy OR admin policy; no parent API role.
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[8],'role','authenticated','session_id',ss[8])::text,true);perform set_config('request.jwt.claim.sub',u[8]::text,true);
 execute 'set local role authenticated';
 if exists(select 1 from public.notifications where related_id=n1) then raise exception 'Global admin leak';end if;n:=n+1;
 begin perform public.schoolnet_s6d_parent_open(n1);raise exception 'Admin direct';exception when insufficient_privilege then n:=n+1;end;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[10],'role','authenticated','session_id',ss[10])::text,true);perform set_config('request.jwt.claim.sub',u[10]::text,true);
 begin perform public.schoolnet_s6d_staff_get(inc);raise exception 'Other staff leak';exception when insufficient_privilege then n:=n+1;end;
 -- Unlink/relink same family: original link identity must never reactivate.
 execute 'reset role';
 delete from public.parent_links where id=link1;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[7],'role','authenticated','session_id',ss[7])::text,true);perform set_config('request.jwt.claim.sub',u[7]::text,true);
 execute 'set local role authenticated';
 if public.schoolnet_s6d_parent_list()<>'[]'::jsonb or exists(select 1 from public.notifications where related_id=n1) then raise exception 'Unlink visibility';end if;n:=n+1;
 begin perform public.schoolnet_s6d_parent_open(n1);raise exception 'Unlink direct';exception when insufficient_privilege then n:=n+1;end;
 execute 'reset role';
 insert into public.parent_links(id,parent_id,student_id,relation_type) values(newlink,u[7],u[5],'TEST');
 execute 'set local role authenticated';
 if public.schoolnet_s6d_parent_list()<>'[]'::jsonb then raise exception 'Relink resurrected';end if;n:=n+1;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[3],'role','authenticated','session_id',ss[3])::text,true);perform set_config('request.jwt.claim.sub',u[3]::text,true);
 j:=public.schoolnet_s6d_staff_get(inc);
 if j->'notices'->0->>'access_active'<>'false' or j->'notices'->0->>'read_at' is null then raise exception 'Staff revoke trace';end if;n:=n+1;
 if public.schoolnet_s6d_withdraw(inc,n1,'Retrait TEST')->>'state'<>'withdrawn' then raise exception 'Withdraw';end if;n:=n+1;
 if public.schoolnet_s6d_withdraw(inc,n1,'Retrait TEST')->>'replayed'<>'true' then raise exception 'Withdraw retry';end if;n:=n+1;
 perform public.schoolnet_s6d_publish(inc,n2,2,newlink,'Nouveau résumé TEST');
 perform public.schoolnet_s6d_publish(inc,n3,2,link2,'Autre résumé TEST');
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[12],'role','authenticated','session_id',ss[12])::text,true);perform set_config('request.jwt.claim.sub',u[12]::text,true);
 if jsonb_array_length(public.schoolnet_s6d_parent_list())<>1 then raise exception 'Explicit second parent';end if;n:=n+1;
 begin perform public.schoolnet_s6d_parent_open(n2);raise exception 'Other named recipient';exception when insufficient_privilege then n:=n+1;end;
 execute 'reset role';
 update schoolnet_private.s6d_policy_permissions set revoked_at=now(),revocation_ref='Retrait politique TEST' where policy_id=pol[1];
 execute 'set local role authenticated';
 if public.schoolnet_s6d_parent_list()<>'[]'::jsonb or exists(select 1 from public.notifications where related_id=n3) then raise exception 'Policy revoked';end if;n:=n+1;
 begin perform public.schoolnet_s6d_parent_open(n3);raise exception 'Policy revoked direct';exception when insufficient_privilege then n:=n+1;end;
 execute 'reset role';
 -- Core incident and initial decision immutable. Three publish rows, only one read, only one explicit withdrawal.
 if (select count(*) from schoolnet_private.s6d_notice_events where notice_id in (n1,n2,n3))<>5 then raise exception 'Audit journal';end if;n:=n+1;
 if (select md5(to_jsonb(t)::text) from schoolnet_private.s6b_incidents t where id=inc) is distinct from fact_hash then raise exception 'Incident changed';end if;n:=n+1;
 if (select md5(string_agg(to_jsonb(t)::text,'|' order by t.incident_id)) from schoolnet_private.s6c_decisions t where t.incident_id in (inc,inc2,inc3,inc4,inc5,inc6)) is distinct from decision_hash then raise exception 'Decision changed';end if;n:=n+1;
 insert into s6d_qa_result values('6.D SQL sandbox — rollback only',n);
end $qa$;
select * from s6d_qa_result;
